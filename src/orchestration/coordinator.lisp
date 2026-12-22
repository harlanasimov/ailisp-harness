(in-package #:lisp-harness.orchestration)

;;; Orchestration coordinator

(defclass <orchestration-coordinator> ()
  ((id :initarg :id :reader coordinator-id)
   (target :initarg :target :reader %coordinator-target)
   (task-store :initarg :task-store :reader coordinator-task-store)
   (agent-registry :initarg :agent-registry :reader coordinator-agent-registry)
   (scheduler :initarg :scheduler :reader coordinator-scheduler)
   (message-router :initarg :message-router :reader coordinator-message-router)
   (supervisor :initarg :supervisor :reader coordinator-supervisor)
   (budget :initarg :budget :initform nil :reader coordinator-budget)
   (security-manager :initarg :security-manager :initform nil
                     :reader coordinator-security-manager)
   (principal :initarg :principal :initform nil
              :reader coordinator-principal)
   (budget-feedback :initarg :budget-feedback :initform nil
                    :reader coordinator-budget-feedback)
   (execution-ledger :initarg :execution-ledger :initform nil
                     :reader coordinator-execution-ledger)
   (cancellation-token :initarg :cancellation-token
                       :reader coordinator-cancellation-token)
   (handoffs :initform (make-hash-table :test #'equal))
   (handoff-order :initform '())
   (lock :initform (make-lock :name "orchestration-coordinator")
         :reader %coordinator-lock))
  (:documentation "Coordinator binding task graph, agent descriptors, scheduler, supervisor, budgets, and handoffs."))

(defun %coordinator-invalid (reason)
  (error 'invalid-coordinator :reason reason))

(defun make-orchestration-coordinator (&key id log handle agent-registry scheduler
                                            message-router supervisor budget max-depth
                                            security-manager principal budget-feedback
                                            execution-ledger cancellation-token)
  "Create an <ORCHESTRATION-COORDINATOR> over LOG/HANDLE or a fresh session log."
  (when (and log handle)
    (%coordinator-invalid "Specify at most one of :LOG or :HANDLE."))
  (let* ((provided-target (or log handle))
         (effective-target (or provided-target (make-session-log))))
    (unless (or (typep effective-target '<session-log>)
                (typep effective-target '<session-handle>))
      (%coordinator-invalid
       (format nil "Coordinator target must be a <SESSION-LOG> or <SESSION-HANDLE>, got ~S."
               effective-target)))
    (when (and agent-registry
               (not (typep agent-registry '<agent-descriptor-registry>)))
      (%coordinator-invalid
       (format nil "Coordinator agent registry must be NIL or <AGENT-DESCRIPTOR-REGISTRY>, got ~S."
               agent-registry)))
    (when (and scheduler (not (typep scheduler '<orchestration-scheduler>)))
      (%coordinator-invalid
       (format nil "Coordinator scheduler must be NIL or <ORCHESTRATION-SCHEDULER>, got ~S."
               scheduler)))
    (when (and message-router (not (typep message-router '<message-router>)))
      (%coordinator-invalid
       (format nil "Coordinator message router must be NIL or <MESSAGE-ROUTER>, got ~S."
               message-router)))
    (when (and supervisor (not (typep supervisor '<supervisor>)))
      (%coordinator-invalid
       (format nil "Coordinator supervisor must be NIL or <SUPERVISOR>, got ~S." supervisor)))
    (when (and budget (not (typep budget '<orchestration-budget>)))
      (%coordinator-invalid
       (format nil "Coordinator budget must be NIL or <ORCHESTRATION-BUDGET>, got ~S."
               budget)))
    (when (and security-manager
               (not (typep security-manager '<security-manager>)))
      (%coordinator-invalid
       (format nil "Coordinator security-manager must be NIL or <SECURITY-MANAGER>, got ~S."
               security-manager)))
    (when (and principal (not (typep principal '<security-principal>)))
      (%coordinator-invalid
       (format nil "Coordinator principal must be NIL or <SECURITY-PRINCIPAL>, got ~S."
               principal)))
    (when (and budget-feedback
               (not (typep budget-feedback '<coordination-budget-feedback>)))
      (%coordinator-invalid
       (format nil "Coordinator budget-feedback must be NIL or <COORDINATION-BUDGET-FEEDBACK>, got ~S."
               budget-feedback)))
    (when (and execution-ledger
               (not (typep execution-ledger '<execution-usage-ledger>)))
      (%coordinator-invalid
       (format nil "Coordinator execution-ledger must be NIL or <EXECUTION-USAGE-LEDGER>, got ~S."
               execution-ledger)))
    (when (and cancellation-token (not (typep cancellation-token '<cancellation-token>)))
      (%coordinator-invalid
       (format nil "Coordinator cancellation token must be NIL or <CANCELLATION-TOKEN>, got ~S."
               cancellation-token)))
    (let* ((effective-id (or id (format nil "coordinator-~A" (gensym "C-"))))
           (registry (or agent-registry (make-agent-descriptor-registry)))
           (scheduler (or scheduler (make-orchestration-scheduler)))
           (router (or message-router (make-message-router)))
           (effective-supervisor
             (or supervisor
                 (make-supervisor
                  :id (format nil "~A-supervisor" effective-id)
                  :target effective-target
                  :registry registry
                  :budget budget
                  :max-depth (or max-depth 2)
                  :message-router router)))
           (effective-store
             (if (and provided-target (typep provided-target '<session-handle>))
                 (make-task-store :handle provided-target)
                 (make-task-store :log effective-target))))
      (make-instance '<orchestration-coordinator>
                     :id effective-id
                     :target effective-target
                     :task-store effective-store
                     :agent-registry registry
                     :scheduler scheduler
                     :message-router router
                     :supervisor effective-supervisor
                     :budget budget
                     :security-manager security-manager
                     :principal principal
                     :budget-feedback
                     (or budget-feedback (make-coordination-budget-feedback))
                     :execution-ledger execution-ledger
                     :cancellation-token
                     (or cancellation-token
                         (supervisor-cancellation-token effective-supervisor))))))

(defun coordinator-handoffs (coordinator)
  "Return handoffs created by COORDINATOR in creation order."
  (check-type coordinator <orchestration-coordinator>)
  (with-lock ((%coordinator-lock coordinator))
    (mapcar (lambda (id) (gethash id (slot-value coordinator 'handoffs)))
            (slot-value coordinator 'handoff-order))))

(defun %coordinator-register-handoff (coordinator handoff)
  (with-lock ((%coordinator-lock coordinator))
    (setf (gethash (handoff-id handoff) (slot-value coordinator 'handoffs)) handoff)
    (setf (slot-value coordinator 'handoff-order)
          (append (slot-value coordinator 'handoff-order)
                  (list (handoff-id handoff)))))
  handoff)

(defun %coordinator-publish (coordinator message)
  (message-router-publish (coordinator-message-router coordinator) message))

(defun coordinator-submit-task (coordinator &key id title (description "")
                                            blocked-by owner write-scopes metadata)
  "Create a durable task in COORDINATOR's task store."
  (check-type coordinator <orchestration-coordinator>)
  (let ((record (task-store-create (coordinator-task-store coordinator)
                                   :id id :title title :description description
                                   :blocked-by blocked-by :owner owner
                                   :write-scopes write-scopes :metadata metadata)))
    (%coordinator-publish
     coordinator
     (make-orchestration-message
      :sender (coordinator-id coordinator)
      :recipient :all
      :kind :task
      :payload (list :action :created :task-id (task-id record)
                     :status (task-status record))))
    record))

(defun %coordinator-descriptor-load (coordinator agent-id)
  (coordination-budget-feedback-agent-load
   (coordinator-budget-feedback coordinator) agent-id))

(defun %coordinator-descriptor-exhausted-p (coordinator agent-id)
  (coordination-budget-feedback-exhausted-p
   (coordinator-budget-feedback coordinator) agent-id))

(defun %coordinator-authorize-descriptor (coordinator task descriptor)
  (authorize-agent-selection
   (agent-descriptor-id descriptor) task
   :security-manager (coordinator-security-manager coordinator)
   :principal (coordinator-principal coordinator)
   :context (list :coordinator-id (coordinator-id coordinator))))

(defun %coordinator-select-descriptor (coordinator task agent-id
                                                  required-capabilities)
  (%selection-assert-budget-available
   (list :budget (coordinator-budget coordinator)))
  (let ((registry (coordinator-agent-registry coordinator)))
    (if agent-id
        (let ((descriptor (or (find-agent-descriptor registry agent-id)
                              (error 'unknown-agent-descriptor :id agent-id))))
          (when (%coordinator-descriptor-exhausted-p coordinator agent-id)
            (error 'agent-selection-denied
                   :reason (format nil "Descriptor ~S exhausted execution budget feedback."
                                   agent-id)
                   :agent-id agent-id
                   :task-id (task-id task)
                   :denied-agent-ids (list agent-id)))
          (%coordinator-authorize-descriptor coordinator task descriptor)
          descriptor)
        (let ((candidates
                (discover-agent-descriptors
                 registry
                 :capabilities required-capabilities
                 :task-type (getf (task-metadata task) :task-type))))
          (unless candidates
            (error 'unknown-agent-descriptor
                   :id (or required-capabilities :auto)))
          (let ((allowed '())
                (denied '())
                (denied-decision nil)
                (exhausted '()))
            (dolist (descriptor candidates)
              (let ((descriptor-id (agent-descriptor-id descriptor)))
                (cond
                  ((%coordinator-descriptor-exhausted-p coordinator descriptor-id)
                   (setf exhausted (append exhausted (list descriptor-id))))
                  (t
                   (handler-case
                       (progn
                         (%coordinator-authorize-descriptor coordinator task descriptor)
                         (setf allowed (append allowed (list descriptor))))
                     (agent-selection-denied (condition)
                       (setf denied (append denied (list descriptor-id)))
                       (unless denied-decision
                         (setf denied-decision
                               (agent-selection-denied-decision condition)))))))))
            (unless allowed
              (cond
                (denied
                 (error 'agent-selection-denied
                        :reason (or (and denied-decision
                                         (policy-decision-reason denied-decision))
                                    "Security policy denied all candidate agent descriptors.")
                        :task-id (task-id task)
                        :decision denied-decision
                        :denied-agent-ids (append denied exhausted)))
                (exhausted
                 (error 'agent-selection-denied
                        :reason "All candidate agents exhausted execution budget feedback."
                        :task-id (task-id task)
                        :denied-agent-ids exhausted))
                (t
                 (error 'unknown-agent-descriptor
                        :id (or required-capabilities :auto)))))
            (let ((best (first allowed))
                  (best-load (%coordinator-descriptor-load
                              coordinator (agent-descriptor-id (first allowed)))))
              (dolist (descriptor (rest allowed))
                (let ((load (%coordinator-descriptor-load
                             coordinator (agent-descriptor-id descriptor))))
                  (when (< load best-load)
                    (setf best descriptor best-load load))))
              best))))))

(defun coordinator-record-agent-usage (coordinator agent-id usage &key (load-delta 1))
  "Record execution usage feedback for AGENT-ID used by subsequent descriptor selection."
  (check-type coordinator <orchestration-coordinator>)
  (coordination-budget-feedback-record-usage
   (coordinator-budget-feedback coordinator) agent-id usage
   :load-delta load-delta))

(defun coordinator-sync-execution-ledger (coordinator &rest options)
  "Sync execution ledger records into COORDINATOR's selection budget feedback.

Accepts `(coordinator ledger &key agent-id backend-id)` or
`(coordinator &key ledger agent-id backend-id)`. When AGENT-ID is NIL, every
agent entry in the ledger snapshot is synced."
  (check-type coordinator <orchestration-coordinator>)
  (let ((ledger nil)
        (agent-id nil)
        (backend-id nil))
    (when (and options (not (keywordp (first options))))
      (setf ledger (pop options)))
    (loop while options
          for key = (pop options)
          for value = (if options (pop options)
                           (%coordinator-invalid
                            (format nil "Missing value for coordinator sync option ~S." key)))
          do (case key
               (:ledger (setf ledger value))
               (:agent-id (setf agent-id value))
               (:backend-id (setf backend-id value))
               (otherwise
                (%coordinator-invalid
                 (format nil "Unknown coordinator sync option ~S." key)))))
    (let* ((effective-ledger (or ledger (coordinator-execution-ledger coordinator)))
           (feedback (coordinator-budget-feedback coordinator)))
      (unless effective-ledger
        (%coordinator-invalid
         "Coordinator sync-execution-ledger requires a ledger argument or coordinator execution-ledger."))
    (let ((agent-ids
            (if agent-id
                (list agent-id)
                (let ((seen '()))
                  (dolist (entry (getf (execution-usage-ledger-snapshot effective-ledger)
                                       :agents))
                    (let ((id (getf entry :agent-id)))
                      (when (and id (not (member id seen :test #'equal)))
                        (setf seen (append seen (list id))))))
                  seen))))
      (dolist (id agent-ids)
        (coordination-budget-feedback-sync-execution-ledger
         feedback effective-ledger id :backend-id backend-id))
      feedback))))

(defun coordinator-dispatch-task (coordinator task-id &key agent-id
                                                   required-capabilities
                                                   context budget)
  "Create a handoff for TASK-ID to an explicit or discovered agent descriptor."
  (check-type coordinator <orchestration-coordinator>)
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
           (handoff
             (request-handoff
              (coordinator-agent-registry coordinator)
              (or (getf (task-metadata task) :from-agent) :coordinator)
              descriptor
              (format nil "~A: ~A" (task-title task) (task-description task))
              :context effective-context
              :budget effective-budget
              :max-depth (supervisor-max-depth (coordinator-supervisor coordinator))
              :required-capabilities required-capabilities
              :metadata (list :task-id task-id)
              :target (supervisor-target (coordinator-supervisor coordinator))
              :message-router (coordinator-message-router coordinator))))
      (%coordinator-register-handoff coordinator handoff)
      (when (member (task-status task) '(:pending :created :queued) :test #'eq)
        (task-store-update store task-id
                           :expected-revision (task-revision task)
                           :status :assigned
                           :assigned-agent-id (agent-descriptor-id descriptor)
                           :reason "coordinator-dispatch"))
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
  (check-type coordinator <orchestration-coordinator>)
  (let ((summary
          (scheduler-run-wave
           (coordinator-scheduler coordinator)
           (coordinator-task-store coordinator)
           function
           :budget (or budget (coordinator-budget coordinator))
           :cancellation-token (coordinator-cancellation-token coordinator)
           :update-tasks update-tasks)))
    (%coordinator-broadcast-results coordinator summary)))

(defun coordinator-run-task-graph (coordinator function
                                   &key budget max-waves (update-tasks t))
  "Run ready task waves until COORDINATOR's task graph settles."
  (check-type coordinator <orchestration-coordinator>)
  (let ((summary
          (scheduler-run-task-graph
           (coordinator-scheduler coordinator)
           (coordinator-task-store coordinator)
           function
           :budget (or budget (coordinator-budget coordinator))
           :cancellation-token (coordinator-cancellation-token coordinator)
           :max-waves max-waves
           :update-tasks update-tasks)))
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
  (check-type coordinator <orchestration-coordinator>)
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
                               :reason effective-reason))))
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
  (check-type coordinator <orchestration-coordinator>)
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
  (check-type coordinator <orchestration-coordinator>)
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
