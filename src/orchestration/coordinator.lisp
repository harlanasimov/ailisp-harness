(in-package #:ailh-orchestration)

;;; Orchestration coordinator

(defclass orchestration-coordinator ()
  ((id :initarg :id :reader coordinator-id)
   (target :initarg :target :reader %coordinator-target)
   (task-store :initarg :task-store :reader coordinator-task-store)
   (task-service :initarg :task-service :initform nil
                 :reader coordinator-task-service)
   (run-manager :initarg :run-manager :initform nil
                :reader coordinator-run-manager)
   (assignments :initform (make-hash-table :test #'equal))
   (assignment-order :initform '())
   (agent-registry :initarg :agent-registry :reader coordinator-agent-registry)
   (scheduler :initarg :scheduler :reader coordinator-scheduler)
   (message-router :initarg :message-router :reader coordinator-message-router)
   (supervisor :initarg :supervisor :reader coordinator-supervisor)
   (budget :initarg :budget :initform nil :reader coordinator-budget)
   (security-manager :initarg :security-manager :initform nil
                     :reader coordinator-security-manager)
   (principal :initarg :principal :initform nil
              :reader coordinator-principal)
   (tenant-id :initarg :tenant-id :initform nil
              :reader coordinator-tenant-id)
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
                                            execution-ledger cancellation-token
                                            task-service tenant-id run-manager)
  "Create an ORCHESTRATION-COORDINATOR over LOG/HANDLE or a fresh session log."
  (when (and log handle)
    (%coordinator-invalid "Specify at most one of :LOG or :HANDLE."))
  (let* ((provided-target (or log handle))
         (effective-target (or provided-target (make-session-log))))
    (unless (or (typep effective-target 'session-log)
                (typep effective-target 'session-handle))
      (%coordinator-invalid
       (format nil "Coordinator target must be a SESSION-LOG or SESSION-HANDLE, got ~S."
               effective-target)))
    (when (and agent-registry
               (not (typep agent-registry 'agent-descriptor-registry)))
      (%coordinator-invalid
       (format nil "Coordinator agent registry must be NIL or AGENT-DESCRIPTOR-REGISTRY, got ~S."
               agent-registry)))
    (when (and scheduler (not (typep scheduler 'orchestration-scheduler)))
      (%coordinator-invalid
       (format nil "Coordinator scheduler must be NIL or ORCHESTRATION-SCHEDULER, got ~S."
               scheduler)))
    (when (and message-router (not (typep message-router 'message-router)))
      (%coordinator-invalid
       (format nil "Coordinator message router must be NIL or MESSAGE-ROUTER, got ~S."
               message-router)))
    (when (and supervisor (not (typep supervisor 'supervisor)))
      (%coordinator-invalid
       (format nil "Coordinator supervisor must be NIL or SUPERVISOR, got ~S." supervisor)))
    (when (and budget (not (typep budget 'orchestration-budget)))
      (%coordinator-invalid
       (format nil "Coordinator budget must be NIL or ORCHESTRATION-BUDGET, got ~S."
               budget)))
    (when (and security-manager
               (not (typep security-manager 'security-manager)))
      (%coordinator-invalid
       (format nil "Coordinator security-manager must be NIL or SECURITY-MANAGER, got ~S."
               security-manager)))
    (when (and principal (not (typep principal 'security-principal)))
      (%coordinator-invalid
       (format nil "Coordinator principal must be NIL or SECURITY-PRINCIPAL, got ~S."
               principal)))
    (when (and budget-feedback
               (not (typep budget-feedback 'coordination-budget-feedback)))
      (%coordinator-invalid
       (format nil "Coordinator budget-feedback must be NIL or COORDINATION-BUDGET-FEEDBACK, got ~S."
               budget-feedback)))
    (when (and execution-ledger
               (not (typep execution-ledger 'execution-usage-ledger)))
      (%coordinator-invalid
       (format nil "Coordinator execution-ledger must be NIL or EXECUTION-USAGE-LEDGER, got ~S."
               execution-ledger)))
    (when (and cancellation-token (not (typep cancellation-token 'cancellation-token)))
      (%coordinator-invalid
       (format nil "Coordinator cancellation token must be NIL or CANCELLATION-TOKEN, got ~S."
               cancellation-token)))
    (when (and tenant-id (not (%tenant-id-p tenant-id)))
      (%coordinator-invalid
       (format nil "Coordinator tenant-id must be NIL, a symbol, or non-empty string, got ~S."
               tenant-id)))
    (when (and run-manager (not (typep run-manager 'ailh-agent-runtime:run-manager)))
      (%coordinator-invalid
       (format nil "Coordinator run-manager must be NIL or AILH-AGENT-RUNTIME:RUN-MANAGER, got ~S."
               run-manager)))
    (when (and task-service (not (typep task-service 'ailh-task:task-service)))
      (%coordinator-invalid
       (format nil "Coordinator task-service must be NIL or AILH-TASK:TASK-SERVICE, got ~S."
               task-service)))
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
             (if (and provided-target (typep provided-target 'session-handle))
                 (make-task-store :handle provided-target)
                 (make-task-store :log effective-target))))
      (make-instance 'orchestration-coordinator
                     :id effective-id
                     :target effective-target
                     :task-store effective-store
                     :task-service task-service
                     :run-manager run-manager
                     :agent-registry registry
                     :scheduler scheduler
                     :message-router router
                     :supervisor effective-supervisor
                     :budget budget
                     :security-manager security-manager
                     :principal principal
                     :tenant-id tenant-id
                     :budget-feedback
                     (or budget-feedback (make-coordination-budget-feedback))
                     :execution-ledger execution-ledger
                     :cancellation-token
                     (or cancellation-token
                         (supervisor-cancellation-token effective-supervisor))))))

(defun coordinator-handoffs (coordinator)
  "Return handoffs created by COORDINATOR in creation order."
  (check-type coordinator orchestration-coordinator)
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

(defun %coordinator-task-service (coordinator)
  (coordinator-task-service coordinator))

(defun %coordinator-sync-task-service-create (coordinator record)
  (let ((service (%coordinator-task-service coordinator)))
    (when service
      (unless (handler-case (ailh-task:get-task service (task-id record))
                (error () nil))
        (handler-case
            (ailh-task:create-task
             service
             (list :task-id (task-id record)
                   :objective (or (task-title record) (task-id record))
                   :description (or (task-description record) "")
                   :owner (task-owner record)
                   :assignee (task-assigned-agent-id record)
                   :depends-on (task-blocked-by record)
                   :retry-policy (getf (task-metadata record) :retry-policy)
                   :metadata (append (task-metadata record)
                                     (list :orchestration-task-id (task-id record)
                                           :title (task-title record)))))
          (error () nil))))))

(defun %coordinator-sync-task-service-assignment (coordinator task-id agent-id
                                                   &optional run-id)
  (let ((service (%coordinator-task-service coordinator)))
    (when service
      (handler-case
          (let* ((local (task-store-find (coordinator-task-store coordinator) task-id))
                 (current (or (handler-case (ailh-task:get-task service task-id)
                                (error () nil))
                              (and local
                                   (ailh-task:create-task
                                    service
                                    (list :task-id task-id
                                          :objective (or (task-title local) task-id)
                                          :description (or (task-description local) "")
                                          :owner (task-owner local)
                                          :metadata (append (task-metadata local)
                                                            (list :title
                                                                  (task-title local)))))))))
            (when current
              (when (member (ailh-task:task-state current) '(:created :pending) :test #'eq)
                (setf current (ailh-task:task-ready service task-id)))
              (when (member (ailh-task:task-state current) '(:ready :running) :test #'eq)
                (handler-case
                    (ailh-task:task-start
                     service task-id
                     (or run-id (format nil "task-~A" task-id))
                     nil)
                  (error () nil)))
              (when agent-id
                (handler-case
                    (ailh-task:update-task service task-id (list :assignee agent-id))
                  (error () nil)))))
        (error () nil)))))

(defun %coordinator-sync-task-service-state (coordinator task-id)
  (let ((service (%coordinator-task-service coordinator)))
    (when service
      (let ((local (task-store-find (coordinator-task-store coordinator) task-id)))
        (when local
          (handler-case
              (let* ((current (ailh-task:get-task service task-id))
                     (current-state (ailh-task:task-state current)))
                (case (task-status local)
                  (:completed
                   (when (eq current-state :running)
                     (ailh-task:task-complete
                      service task-id
                      (let ((result (task-result-of local)))
                        (if result
                            (task-result-content result)
                            (list :orchestration-task-id task-id))))))
                  (:failed
                   (when (member current-state '(:running :blocked) :test #'eq)
                     (ailh-task:task-fail
                      service task-id
                      (or (getf (task-error local) :message) "Task failed."))))
                  (:cancelled
                   (unless (ailh-task:task-terminal-state-p current-state)
                     (ailh-task:task-cancel
                      service task-id
                      (or (getf (task-error local) :message) "Task cancelled."))))))
            (error () nil)))))))

(defun %coordinator-publish (coordinator message)
  (message-router-publish (coordinator-message-router coordinator) message))

(defun coordinator-submit-task (coordinator &key id title (description "")
                                            blocked-by owner write-scopes metadata)
  "Create a durable task in COORDINATOR's task store."
  (check-type coordinator orchestration-coordinator)
  (let ((record (task-store-create (coordinator-task-store coordinator)
                                   :id id :title title :description description
                                   :blocked-by blocked-by :owner owner
                                   :write-scopes write-scopes :metadata metadata)))
    (%coordinator-sync-task-service-create coordinator record)
    (%coordinator-publish
     coordinator
     (make-orchestration-message
      :sender (coordinator-id coordinator)
      :recipient :all
      :kind :task
      :payload (list :action :created :task-id (task-id record)
                     :status (task-status record))))
    record))

(defun coordinator-record-agent-usage (coordinator agent-id usage &key (load-delta 1))
  "Record execution usage feedback for AGENT-ID used by subsequent descriptor selection."
  (check-type coordinator orchestration-coordinator)
  (coordination-budget-feedback-record-usage
   (coordinator-budget-feedback coordinator) agent-id usage
   :load-delta load-delta))

(defun coordinator-sync-execution-ledger (coordinator &rest options)
  "Sync execution ledger records into COORDINATOR's selection budget feedback.

Accepts `(coordinator ledger &key agent-id backend-id)` or
`(coordinator &key ledger agent-id backend-id)`. When AGENT-ID is NIL, every
agent entry in the ledger snapshot is synced."
  (check-type coordinator orchestration-coordinator)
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
