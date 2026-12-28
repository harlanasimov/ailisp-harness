(in-package #:ailh-orchestration)

;;; Coordinator task dispatch, execution, cancellation, and reporting

(defun coordinator-dispatch-task (coordinator task-id &key agent-id
                                                   required-capabilities
                                                   context budget)
  "Create a handoff for TASK-ID to an explicit or discovered agent descriptor."
  (check-type coordinator orchestration-coordinator)
  (let* ((store (coordinator-task-store coordinator))
         (task (task-store-find store task-id)))
    (unless task
      (error 'unknown-task :task-id task-id))
    (when (task-terminal-status-p (task-status task))
      (%coordinator-invalid
       (format nil "Cannot dispatch terminal task ~S (~S)."
               task-id (task-status task))))
    (let* ((descriptor
             (%coordinator-select-descriptor coordinator task agent-id
                                             required-capabilities))
           (effective-context
             (%require-safe-data
              (append (list :task-id (task-id task)
                            :task-title (task-title task)
                            :task-description (task-description task)
                            :task-status (task-status task)
                            :task-revision (task-revision task))
                      (when (coordinator-tenant-id coordinator)
                        (list :tenant-id (coordinator-tenant-id coordinator)))
                      (copy-list context))
              "Coordinator handoff context"
              (lambda (reason)
                (error 'invalid-coordinator :reason reason))))
           (effective-budget
             (or budget
                 (and (coordinator-budget coordinator)
                      (budget-child
                       (coordinator-budget coordinator)
                       :id (format nil "coordinator-task-~A" task-id)
                       :name (format nil "Coordinator task ~A" task-id)))))
           (run (let ((manager (coordinator-run-manager coordinator)))
                  (when manager
                    (create-orchestration-run
                     manager (agent-descriptor-id descriptor)
                     (format nil "~A: ~A" (task-title task) (task-description task))
                     :descriptor descriptor
                     :task-id task-id
                     :session-id (getf effective-context :session-id)
                     :parent-run-id (getf effective-context :parent-run-id)
                     :metadata (append (list :coordinator-id (coordinator-id coordinator)
                                             :task-id task-id)
                                       (getf effective-context :metadata nil))))))
           (handoff
             (request-handoff
              (coordinator-agent-registry coordinator)
              (or (getf (task-metadata task) :from-agent) :coordinator)
              descriptor
              (format nil "~A: ~A" (task-title task) (task-description task))
              :run-id (and run (ailh-agent-runtime:run-id run))
              :context effective-context
              :budget effective-budget
              :max-depth (supervisor-max-depth (coordinator-supervisor coordinator))
              :required-capabilities required-capabilities
              :metadata (list :task-id task-id)
              :target (supervisor-target (coordinator-supervisor coordinator))
              :message-router (coordinator-message-router coordinator))))
      (%coordinator-register-handoff coordinator handoff)
      (when (member (task-status task) '(:created :queued) :test #'eq)
        (task-store-update store task-id
                           :expected-revision (task-revision task)
                           :status :assigned
                           :assigned-agent-id (agent-descriptor-id descriptor)
                           :reason "coordinator-dispatch"))
      (%coordinator-sync-task-service-assignment
       coordinator task-id (agent-descriptor-id descriptor)
       (or (and run (ailh-agent-runtime:run-id run)) (handoff-id handoff)))
      handoff)))

(defun %coordinator-broadcast-results (coordinator summary)
  (dolist (result (getf summary :results))
    (%coordinator-publish
     coordinator
     (make-orchestration-message
      :sender (coordinator-id coordinator)
      :recipient :all
      :kind :task
      :correlation-id (getf result :task-id)
      :payload (list :action :settled
                     :task-id (getf result :task-id)
                     :status (getf result :status)
                     :condition-text (getf result :condition-text)))))
  summary)

(defun coordinator-run-ready-tasks (coordinator function
                                    &key budget (update-tasks t))
  "Run one scheduler wave of ready tasks and broadcast settlement messages."
  (check-type coordinator orchestration-coordinator)
  (let ((summary
          (scheduler-run-wave
           (coordinator-scheduler coordinator)
           (coordinator-task-store coordinator)
           function
           :budget (or budget (coordinator-budget coordinator))
           :cancellation-token (coordinator-cancellation-token coordinator)
           :update-tasks update-tasks)))
    (dolist (result (getf summary :results))
      (%coordinator-sync-task-service-state coordinator (getf result :task-id)))
    (%coordinator-broadcast-results coordinator summary)))

(defun coordinator-run-task-graph (coordinator function
                                   &key budget max-waves (update-tasks t))
  "Run ready task waves until COORDINATOR's task graph settles."
  (check-type coordinator orchestration-coordinator)
  (let ((summary
          (scheduler-run-task-graph
           (coordinator-scheduler coordinator)
           (coordinator-task-store coordinator)
           function
           :budget (or budget (coordinator-budget coordinator))
           :cancellation-token (coordinator-cancellation-token coordinator)
           :max-waves max-waves
           :update-tasks update-tasks)))
    (dolist (result (getf summary :results))
      (%coordinator-sync-task-service-state coordinator (getf result :task-id)))
    (%coordinator-broadcast-results coordinator summary)))

(defun %coordinator-task-dependent-closure (store task-id)
  (let ((cancelled (list task-id))
        (changed t))
    (loop while changed
          do (setf changed nil)
             (dolist (task (task-store-tasks store))
               (unless (member (task-id task) cancelled :test #'equal)
                 (when (some (lambda (dependency)
                               (member dependency cancelled :test #'equal))
                             (task-blocked-by task))
                   (setf cancelled (append cancelled (list (task-id task)))
                         changed t)))))
    cancelled))

(defun coordinator-cancel-task (coordinator task-id &key reason)
  "Cancel TASK-ID and every task that transitively depends on it."
  (check-type coordinator orchestration-coordinator)
  (let* ((store (coordinator-task-store coordinator))
         (task (task-store-find store task-id)))
    (unless task
      (error 'unknown-task :task-id task-id))
    (let ((cancelled-ids (%coordinator-task-dependent-closure store task-id))
          (effective-reason (or reason "Task cancelled.")))
      (dolist (id cancelled-ids)
        (let ((current (task-store-find store id)))
          (when (and current
                     (not (task-terminal-status-p (task-status current))))
            (task-store-cancel store id
                               :expected-revision (task-revision current)
                               :reason effective-reason))
          (when current
            (%coordinator-sync-task-service-state coordinator id))))
      (dolist (handoff (coordinator-handoffs coordinator))
        (when (and (member (handoff-status handoff) '(:requested :accepted) :test #'eq)
                   (let ((task-ref (getf (handoff-context handoff) :task-id)))
                     (and task-ref (member task-ref cancelled-ids :test #'equal))))
          (handler-case
              (cancel-handoff handoff :reason effective-reason
                              :target (supervisor-target
                                       (coordinator-supervisor coordinator)))
            (error () nil))))
      (dolist (id cancelled-ids)
        (%coordinator-publish
         coordinator
         (make-orchestration-message
          :sender (coordinator-id coordinator)
          :recipient :all
          :kind :task
          :correlation-id id
          :payload (list :action :cancelled :task-id id
                         :reason effective-reason))))
      cancelled-ids)))

(defun coordinator-cancel (coordinator &key reason)
  "Cancel the coordinator, its supervisor subtree, unfinished tasks, and handoffs."
  (check-type coordinator orchestration-coordinator)
  (let* ((effective-reason (or reason "Coordinator cancelled."))
         (store (coordinator-task-store coordinator))
         (cancelled-tasks '()))
    (cancel-cancellation-token (coordinator-cancellation-token coordinator)
                               effective-reason)
    (supervisor-cancel (coordinator-supervisor coordinator)
                       :reason effective-reason)
    (dolist (task (task-store-tasks store))
      (when (not (task-terminal-status-p (task-status task)))
        (handler-case
            (progn
              (task-store-cancel store (task-id task)
                                 :expected-revision (task-revision task)
                                 :reason effective-reason)
              (push (task-id task) cancelled-tasks))
          (error () nil))))
    (dolist (handoff (coordinator-handoffs coordinator))
      (when (member (handoff-status handoff) '(:requested :accepted) :test #'eq)
        (handler-case
            (cancel-handoff handoff :reason effective-reason
                            :target (supervisor-target
                                     (coordinator-supervisor coordinator)))
          (error () nil))))
    (%coordinator-publish
     coordinator
     (make-orchestration-message
      :sender (coordinator-id coordinator)
      :recipient :all
      :kind :task
      :payload (list :action :coordinator-cancelled
                     :reason effective-reason
                     :cancelled-tasks (nreverse cancelled-tasks))))
    (list :status :cancelled
          :reason effective-reason
          :cancelled-tasks (nreverse cancelled-tasks)
          :supervisor (supervisor-report (coordinator-supervisor coordinator)))))

(defun coordinator-report (coordinator)
  "Return a deterministic status report for COORDINATOR."
  (check-type coordinator orchestration-coordinator)
  (let ((store (coordinator-task-store coordinator)))
    (list :id (coordinator-id coordinator)
          :tasks (mapcar (lambda (task)
                           (list :id (task-id task)
                                 :status (task-status task)
                                 :revision (task-revision task)))
                         (task-store-tasks store))
          :agent-ids (agent-descriptor-registry-ids
                      (coordinator-agent-registry coordinator))
          :handoffs (mapcar (lambda (handoff)
                              (list :id (handoff-id handoff)
                                    :from-agent (handoff-from-agent handoff)
                                    :to-agent (handoff-to-agent handoff)
                                    :status (handoff-status handoff)))
                            (coordinator-handoffs coordinator))
          :supervisor (supervisor-report (coordinator-supervisor coordinator))
          :scheduler-history-count
          (length (scheduler-history (coordinator-scheduler coordinator)))
          :budget (and (coordinator-budget coordinator)
                       (budget-data (coordinator-budget coordinator)))
          :security-manager (and (coordinator-security-manager coordinator)
                                 (security-manager-name
                                  (coordinator-security-manager coordinator)))
          :budget-feedback
          (coordination-budget-feedback-snapshot
           (coordinator-budget-feedback coordinator))
          :execution-ledger
          (let ((ledger (coordinator-execution-ledger coordinator)))
            (and ledger (execution-usage-ledger-snapshot ledger))))))
