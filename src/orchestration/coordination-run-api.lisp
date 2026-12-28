(in-package #:ailh-orchestration)

;;; RFC-0011 coordination run API

(defun %coordination-api-now ()
  (platform-monotonic-seconds))

(defun %coordination-api-target (orchestrator context)
  (or (and (%plist-p context)
           (or (getf context :event-log) (getf context :target)
               (getf context :log) (getf context :handle)))
      (and (%plist-p orchestrator)
           (or (getf orchestrator :event-log) (getf orchestrator :target)
               (getf orchestrator :log) (getf orchestrator :handle)))
      (and (typep orchestrator 'agent-group)
           (%agent-group-target orchestrator))
      (and (typep orchestrator 'orchestration-coordinator)
           (%coordinator-target orchestrator))))

(defun %coordination-api-plan-p (value)
  (and (%plist-p value)
       (or (%plist-has-key-p value :assignments)
           (%plist-has-key-p value :kind))))

(defun %coordination-api-run-p (value)
  (and (%plist-p value)
       (or (%plist-has-key-p value :run-id)
           (and (%plist-has-key-p value :strategy)
                (or (%plist-has-key-p value :task)
                    (%plist-has-key-p value :context))))))

(defun %coordination-api-strategy (orchestrator)
  (cond
    ((typep orchestrator 'coordination-strategy) orchestrator)
    ((and (%plist-p orchestrator) (getf orchestrator :strategy))
     (%coordination-api-strategy (getf orchestrator :strategy)))
    ((and (%plist-p orchestrator) (getf orchestrator :kind))
     (make-coordination-strategy (getf orchestrator :kind)
                                 :policy (getf orchestrator :policy nil)))
    ((and orchestrator (symbolp orchestrator))
     (make-coordination-strategy orchestrator))
    (t
     (%coordination-invalid
      (format nil "Coordination orchestrator must be a strategy, run, or strategy kind, got ~S."
              orchestrator)))))

(defun validate-coordination-plan (orchestrator plan &optional context)
  "Validate a coordination plan's schema, assignments, security policy, and budget.

Returns a validated copy of PLAN or signals an invalid-coordination or security
condition."
  (let ((effective-context (or context
                               (and (%coordination-api-run-p orchestrator)
                                    (getf orchestrator :context))
                               '())))
    (%coordination-api-strategy orchestrator)
    (unless (%plist-p plan)
      (%coordination-invalid
       (format nil "Coordination plan must be a plist, got ~S." plan)))
    (let ((assignments (getf plan :assignments)))
      (unless (and (%proper-list-p assignments) assignments)
        (%coordination-invalid
         "Coordination plan requires a non-empty :ASSIGNMENTS list."))
      (let ((seen-ids (make-hash-table :test #'equal))
            (seen-tasks (make-hash-table :test #'equal)))
        (dolist (assignment assignments)
          (unless (%plist-p assignment)
            (%coordination-invalid
             (format nil "Coordination assignment must be a plist, got ~S." assignment)))
          (let ((assignment-id (or (getf assignment :assignment-id)
                                   (getf assignment :id)))
                (task-id (or (getf assignment :task-id)
                             (getf assignment :result-task-id)))
                (agent-id (getf assignment :agent-id)))
            (unless (%coordination-id-p task-id)
              (%coordination-invalid
               (format nil "Coordination assignment requires a task id, got ~S."
                       assignment)))
            (unless (%coordination-id-p agent-id)
              (%coordination-invalid
               (format nil "Coordination assignment requires an agent id, got ~S."
                       assignment)))
            (when assignment-id
              (when (nth-value 1 (gethash assignment-id seen-ids))
                (%coordination-invalid
                 (format nil "Duplicate coordination assignment id ~S." assignment-id)))
              (setf (gethash assignment-id seen-ids) t))
            (when (nth-value 1 (gethash task-id seen-tasks))
              (%coordination-invalid
               (format nil "Task ~S has multiple coordination assignments." task-id)))
            (setf (gethash task-id seen-tasks) t)
            (when (getf effective-context :security-manager)
              (authorize-agent-selection
               agent-id (getf assignment :task)
               :security-manager (getf effective-context :security-manager)
               :principal (getf effective-context :principal)
               :context effective-context))
            (when (%plist-has-key-p assignment :task)
              (let* ((task (getf assignment :task))
                     (members (%coordination-member-list effective-context))
                     (member-record (find agent-id members
                                          :key (lambda (item) (getf item :agent-id))
                                          :test #'equal)))
                (when (and member-record
                           (not (%coordination-member-assignable-p
                                 member-record task effective-context)))
                  (%coordination-invalid
                   (format nil "Agent ~S is not assignable or capable for task ~S."
                           agent-id task-id)))))))
        (when (getf effective-context :budget)
          (%selection-assert-budget-available effective-context)))
      (let ((validated (copy-list plan)))
        (setf (getf validated :validated-p) t
              (getf validated :status) :validated)
        validated))))

(defun create-coordination-run (orchestrator request)
  "Create a coordination run state from REQUEST without executing it."
  (unless (%plist-p request)
    (%coordination-invalid
     (format nil "Coordination run request must be a plist, got ~S." request)))
  (let* ((strategy (%coordination-api-strategy
                    (or (getf request :strategy) orchestrator)))
         (run-id (or (getf request :run-id) (getf request :id)
                     (format nil "coord-run-~A" (gensym "RUN-"))))
         (task (getf request :task (getf request :tasks)))
         (context (or (getf request :context) '()))
         (target (or (%coordination-api-target request context)
                     (%coordination-api-target orchestrator context)))
         (now (%coordination-api-now)))
    (unless (%coordination-id-p run-id)
      (%coordination-invalid
       (format nil "Coordination run id must be a symbol or non-empty string, got ~S."
               run-id)))
    (list :id run-id
          :run-id run-id
          :strategy strategy
          :task task
          :context context
          :event-log target
          :status :created
          :plan nil
          :results nil
          :aggregated nil
          :finalized nil
          :validated-p nil
          :suspended-p nil
          :cancelled-p nil
          :created-at now
          :updated-at now)))

(defun %coordination-api-status-from-aggregate (dispatched aggregate)
  (let ((waiting-approval-p (eq (getf dispatched :status) :waiting-approval))
        (budget-exceeded-p (and (getf dispatched :budget-exceeded-p) t)))
    (cond
      (waiting-approval-p :waiting-approval)
      (budget-exceeded-p :budget-exceeded)
      ((typep aggregate 'agent-result) (agent-result-status aggregate))
      (t :failed))))

(defun %coordination-api-execute-plan (strategy plan context run-id)
  (let* ((initial-context (or context '()))
         (effective-context
           (if (and run-id (not (%plist-has-key-p initial-context :run-id)))
               (append (list :run-id run-id) initial-context)
               initial-context))
         (kind (coordination-strategy-kind strategy))
         (name (coordination-strategy-name strategy)))
    (%persist-coordination-run-event
     effective-context run-id :planned
     :plan plan :task (getf effective-context :task) :status :planned
     :strategy-name name :kind kind)
    (let* ((dispatched (dispatch-coordination strategy plan effective-context))
           (results (collect-coordination-results strategy dispatched effective-context))
           (aggregation-context
             (%coordination-context-put
              (%coordination-context-put effective-context
                                         :coordination-plan dispatched)
              :coordination-results results))
           (aggregated (aggregate-coordination-results
                        strategy results aggregation-context))
           (finalized (finalize-coordination strategy aggregation-context))
           (status (%coordination-api-status-from-aggregate dispatched aggregated))
           (budget-exceeded-p (and (getf dispatched :budget-exceeded-p) t))
           (waiting-approval-p (eq (getf dispatched :status) :waiting-approval)))
      (%persist-coordination-run-event
       effective-context run-id :dispatched
       :plan dispatched :results results
       :status (or (getf dispatched :status) :dispatched)
       :task (getf effective-context :task)
       :strategy-name name :kind kind
       :budget-exceeded-p budget-exceeded-p
       :waiting-approval-p waiting-approval-p)
      (%persist-coordination-run-event
       effective-context run-id :finalized
       :plan dispatched :results results :aggregated aggregated
       :finalized finalized :status status
       :task (getf effective-context :task)
       :strategy-name name :kind kind
       :budget-exceeded-p budget-exceeded-p
       :waiting-approval-p waiting-approval-p)
      (list :id run-id
            :run-id run-id
            :strategy strategy
            :name name
            :kind kind
            :plan dispatched
            :results results
            :aggregated aggregated
            :finalized finalized
            :status status))))

(defun execute-coordination (orchestrator &optional plan-or-context context)
  "Execute a validated coordination plan and return a coordination run result.

ORCHESTRATOR is a COORDINATION-STRATEGY or a run plist created by
CREATE-COORDINATION-RUN. When PLAN-OR-CONTEXT is a plan plist it is used
directly; otherwise the plan is computed from the strategy and task."
  (let ((run-p (%coordination-api-run-p orchestrator)))
    (if run-p
        (let* ((strategy (%coordination-api-strategy orchestrator))
               (task (getf orchestrator :task))
               (effective-context
                 (cond
                   ((%coordination-api-plan-p plan-or-context)
                    (or context (getf orchestrator :context) '()))
                   ((and plan-or-context (%plist-p plan-or-context))
                    plan-or-context)
                   (t (or context (getf orchestrator :context) '()))))
               (run-id (or (getf orchestrator :run-id) (getf orchestrator :id)))
               (plan (cond
                       ((%coordination-api-plan-p plan-or-context)
                        (validate-coordination-plan strategy plan-or-context
                                                    effective-context))
                       ((getf orchestrator :plan)
                        (validate-coordination-plan
                         strategy (getf orchestrator :plan) effective-context))
                       (t
                        (validate-coordination-plan
                         strategy (plan-coordination strategy task effective-context)
                         effective-context))))
               (result (%coordination-api-execute-plan
                        strategy plan effective-context run-id)))
          (setf (getf orchestrator :plan) (getf result :plan)
                (getf orchestrator :results) (getf result :results)
                (getf orchestrator :aggregated) (getf result :aggregated)
                (getf orchestrator :finalized) (getf result :finalized)
                (getf orchestrator :status) (getf result :status)
                (getf orchestrator :validated-p) t
                (getf orchestrator :updated-at) (%coordination-api-now))
          orchestrator)
        (let* ((strategy (%coordination-api-strategy orchestrator))
               (plan (if (%coordination-api-plan-p plan-or-context)
                         (validate-coordination-plan strategy plan-or-context context)
                         (validate-coordination-plan
                          strategy
                          (plan-coordination strategy plan-or-context context)
                          context)))
               (effective-context (or context '()))
               (run-id (or (getf effective-context :run-id)
                           (format nil "coord-run-~A" (gensym "RUN-")))))
          (%coordination-api-execute-plan strategy plan effective-context run-id)))))

(defun %coordination-api-update-run-state (orchestrator run-id action status reason)
  (let ((run-p (%coordination-api-run-p orchestrator))
        (effective-id (or run-id
                          (and (%coordination-api-run-p orchestrator)
                               (or (getf orchestrator :run-id)
                                   (getf orchestrator :id)))
                          (and (or (and run-id (symbolp run-id))
                                   (%orchestration-non-empty-string-p run-id))
                               run-id))))
    (unless effective-id
      (%coordination-invalid "Coordination run id is required."))
    (if run-p
        (progn
          (setf (getf orchestrator :status) status
                (getf orchestrator :suspended-p) (eq status :suspended)
                (getf orchestrator :cancelled-p) (eq status :cancelled)
                (getf orchestrator :updated-at) (%coordination-api-now)
                (getf orchestrator :last-reason) reason)
          (let ((target (or (getf orchestrator :event-log)
                            (getf orchestrator :target)))
                (strategy (handler-case (%coordination-api-strategy orchestrator)
                            (error () nil))))
            (when target
              (%persist-coordination-run-event
               (list :event-log target) effective-id action
               :status status :task (getf orchestrator :task)
               :strategy-name (and strategy
                                   (coordination-strategy-name strategy))
               :kind (and strategy (coordination-strategy-kind strategy)))))
          (list :run-id effective-id :status status
                :reason reason :run orchestrator))
        (let ((target (%coordination-api-target orchestrator nil)))
          (when target
            (%persist-coordination-run-event
             (list :event-log target) effective-id action :status status))
          (list :run-id effective-id :status status :reason reason)))))

(defun suspend-coordination (orchestrator run-id &key reason context)
  "Suspend coordination run RUN-ID (or the run plist ORCHESTRATOR)."
  (declare (ignore context))
  (%coordination-api-update-run-state orchestrator run-id :suspended :suspended
                                      (or reason "Coordination suspended.")))

(defun resume-coordination (orchestrator run-id &key reason context)
  "Resume a suspended coordination run."
  (declare (ignore context))
  (%coordination-api-update-run-state orchestrator run-id :resumed :running
                                      (or reason "Coordination resumed.")))

(defun cancel-coordination (orchestrator run-id &key reason context)
  "Cancel coordination run RUN-ID and its cancellation token when supplied."
  (let ((token (and (%plist-p context) (getf context :cancellation-token))))
    (when token
      (handler-case (cancel-cancellation-token token (or reason "Coordination cancelled."))
        (error () nil)))
    (%coordination-api-update-run-state orchestrator run-id :cancelled :cancelled
                                        (or reason "Coordination cancelled."))))

(defun coordination-status (orchestrator run-id)
  "Return the current status plist for coordination run RUN-ID."
  (cond
    ((and (%coordination-api-run-p orchestrator)
          (or (null run-id)
              (equal run-id (or (getf orchestrator :run-id)
                                (getf orchestrator :id)))))
     (list :run-id (or (getf orchestrator :run-id) (getf orchestrator :id))
           :status (getf orchestrator :status)
           :suspended-p (getf orchestrator :suspended-p)
           :cancelled-p (getf orchestrator :cancelled-p)
           :validated-p (getf orchestrator :validated-p)
           :plan (getf orchestrator :plan)
           :results (getf orchestrator :results)
           :aggregated (getf orchestrator :aggregated)
           :finalized (getf orchestrator :finalized)))
    ((and (%plist-p orchestrator) (getf orchestrator :status))
     orchestrator)
    (t
     (let ((target (%coordination-api-target orchestrator nil)))
       (when (and target run-id)
         (project-coordination-run target run-id))))))
