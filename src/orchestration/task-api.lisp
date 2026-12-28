(in-package #:ailh-orchestration)

;;; RFC-0011 coordinator task API over RFC-0010 task records

(defun %task-api-invalid (reason)
  (error 'invalid-coordination :reason reason))

(defparameter +task-api-create-keys+
  '(:id :task-id :title :objective :description :status :input :assigned-agent-id
    :parent-task-id :blocked-by :depends-on :owner :result :error :budget :deadline
    :created-at :write-scopes :metadata
    :required-capabilities :capabilities :priority :role :type :task-type
    :resource-requirements :optional :aggregation-policy))

(defparameter +task-api-metadata-spec-keys+
  '(:required-capabilities :capabilities :priority :role :type :task-type
    :resource-requirements :optional :aggregation-policy))

(defun %task-api-spec-plist (spec)
  (cond
    ((typep spec 'task-record) (task-record-to-plist spec))
    ((%plist-p spec) (%copy-data spec))
    (t (%task-api-invalid
        (format nil "Task specification must be a TASK-RECORD or plist, got ~S." spec)))))

(defun %task-api-normalize-spec (spec)
  (let ((copy (%task-api-spec-plist spec)))
    (when (and (getf copy :task-id) (getf copy :id)
               (not (equal (getf copy :task-id) (getf copy :id))))
      (%task-api-invalid "Task specification has conflicting :ID and :TASK-ID."))
    (when (getf copy :task-id)
      (setf (getf copy :id) (getf copy :task-id)))
    (remf copy :task-id)
    (when (and (getf copy :objective) (getf copy :title)
               (not (equal (getf copy :objective) (getf copy :title))))
      (if (null (getf copy :title))
          (setf (getf copy :title) (getf copy :objective))
          (%task-api-invalid "Task specification has conflicting :TITLE and :OBJECTIVE.")))
    (when (getf copy :objective)
      (setf (getf copy :title) (getf copy :objective))
      (remf copy :objective))
    (when (getf copy :depends-on)
      (setf (getf copy :blocked-by) (getf copy :depends-on))
      (remf copy :depends-on))
    (let ((metadata (getf copy :metadata nil)))
      (dolist (key +task-api-metadata-spec-keys+)
        (when (%plist-has-key-p copy key)
          (let ((value (getf copy key)))
            (when (eq key :resource-requirements)
              (setf value
                    (cond
                      ((null value) nil)
                      ((typep value 'task-resource-requirements)
                       (task-resource-requirements-data value))
                      ((%plist-p value)
                       (task-resource-requirements-data
                        (task-resource-requirements-from-data value)))
                      (t (%task-api-invalid
                          "Task :RESOURCE-REQUIREMENTS must be NIL, a TASK-RESOURCE-REQUIREMENTS, or a plist.")))))
            (unless (%plist-has-key-p metadata key)
              (setf metadata (append metadata (list key value)))))
          (remf copy key)))
      (when metadata
        (setf (getf copy :metadata) metadata)))
    copy))

(defun %task-store-create-from-spec (store spec)
  (let ((plist (%task-api-normalize-spec spec))
        (arguments '()))
    (loop for (key value) on plist by #'cddr
          do (unless (member key +task-api-create-keys+ :test #'eq)
               (%task-api-invalid
                (format nil "Unknown task specification key ~S." key)))
             (when (and (not (eq key :id)) (not (eq key :task-id)))
               ;; Non-metadata keys were normalized into :METADATA above.
               (unless (member key +task-api-metadata-spec-keys+ :test #'eq)
                 (setf arguments (append arguments (list key value))))))
    (let ((id (getf plist :id)))
      (unless id
        (%task-api-invalid "Task specification requires :ID or :TASK-ID."))
      (apply #'task-store-create store :id id arguments))))

(defun %task-api-coordinator-sync-create (coordinator record)
  (let ((service (coordinator-task-service coordinator)))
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

(defun %task-api-coordinator-sync-state (coordinator task-id)
  (let ((service (and (typep coordinator 'orchestration-coordinator)
                      (coordinator-task-service coordinator))))
    (when service
      (let ((record (task-store-find (coordinator-task-store coordinator) task-id)))
        (when record
          (handler-case
              (let* ((current (ailh-task:get-task service task-id))
                     (current-state (ailh-task:task-state current))
                     (result (task-result-of record)))
                (case (task-status record)
                  (:completed
                   (when (eq current-state :running)
                     (ailh-task:task-complete
                      service task-id
                      (if result
                          (task-result-content result)
                          (list :orchestration-task-id task-id)))))
                  (:failed
                   (when (member current-state '(:running :blocked) :test #'eq)
                     (ailh-task:task-fail
                      service task-id
                      (or (getf (task-error record) :message) "Task failed."))))
                  (:cancelled
                   (unless (ailh-task:task-terminal-state-p current-state)
                     (ailh-task:task-cancel
                      service task-id
                      (or (getf (task-error record) :message) "Task cancelled."))))))
            (error () nil)))))))

(defgeneric create-task (coordinator specification &optional context)
  (:documentation "Create a task from SPECIFICATION in COORDINATOR or TASK-STORE."))

(defmethod create-task ((coordinator orchestration-coordinator) specification
                        &optional context)
  (declare (ignore context))
  (let ((record (%task-store-create-from-spec
                 (coordinator-task-store coordinator) specification)))
    (%task-api-coordinator-sync-create coordinator record)
    (%coordinator-publish
     coordinator
     (make-orchestration-message
      :sender (coordinator-id coordinator)
      :recipient :all
      :kind :task
      :task-id (task-id record)
      :payload (list :action :created :task-id (task-id record)
                     :status (task-status record))))
    record))

(defmethod create-task ((store task-store) specification &optional context)
  (declare (ignore context))
  (%task-store-create-from-spec store specification))

(defun %task-api-find-task (coordinator task)
  (let ((store (coordinator-task-store coordinator)))
    (cond
      ((typep task 'task-record) task)
      ((and task (or (%orchestration-non-empty-string-p task)
                     (and (symbolp task) task)))
       (or (task-store-find store (if (stringp task)
                                      task
                                      (string-downcase (symbol-name task))))
           (error 'unknown-task :task-id task)))
      (t (error 'unknown-task :task-id task)))))

(defgeneric submit-task (coordinator task &optional agent-id)
  (:documentation "Submit TASK to the coordinator ready queue, optionally assigning AGENT-ID."))

(defmethod submit-task ((coordinator orchestration-coordinator) task
                        &optional agent-id)
  (let* ((record (if (or (typep task 'task-record) (%plist-p task))
                     (create-task coordinator task)
                     (%task-api-find-task coordinator task)))
         (id (task-id record)))
    (when (eq (task-status record) :created)
      (setf record (task-store-queue (coordinator-task-store coordinator) id
                                     :reason "task-submitted")))
    (when agent-id
      (let ((assignment (assign-task coordinator id agent-id)))
        (declare (ignore assignment))))
    (%task-api-coordinator-sync-state coordinator id)
    (task-store-find (coordinator-task-store coordinator) id)))

(defmethod submit-task ((store task-store) task &optional agent-id)
  (declare (ignore agent-id))
  (let* ((record (if (typep task 'task-record)
                     task
                     (%task-store-create-from-spec store task)))
         (id (task-id record)))
    (if (eq (task-status record) :created)
        (task-store-queue store id :reason "task-submitted")
        record)))

(defgeneric assign-task (coordinator task agent-id &key capability-grants
                                                       deadline budget idempotency-key)
  (:documentation "Assign TASK to AGENT-ID and return the TASK-ASSIGNMENT."))

(defmethod assign-task ((coordinator orchestration-coordinator) task agent-id
                        &key capability-grants deadline budget idempotency-key)
  (let* ((record (%task-api-find-task coordinator task))
         (task-id (task-id record))
         (registry (coordinator-agent-registry coordinator))
         (descriptor (find-agent-descriptor registry agent-id))
         (metadata (task-metadata record))
         (required (or (getf metadata :required-capabilities)
                       (getf metadata :capabilities))))
    (unless descriptor
      (error 'agent-not-registered
             :id agent-id
             :reason (format nil "No agent descriptor is registered for ~S." agent-id)))
    (dolist (capability required)
      (unless (member capability (agent-descriptor-capabilities descriptor) :test #'eq)
        (error 'task-assignment-failed
               :task-id task-id :agent-id agent-id
               :reason (format nil "Agent ~S lacks required capability ~S."
                               agent-id capability))))
    (when (coordinator-security-manager coordinator)
      (authorize-agent-selection
       agent-id record
       :security-manager (coordinator-security-manager coordinator)
       :principal (coordinator-principal coordinator)
       :context (list :coordinator-id (coordinator-id coordinator))))
    (let ((assignment (make-task-assignment
                       :task-id task-id
                       :agent-id agent-id
                       :deadline deadline
                       :capability-grants (or capability-grants
                                              (agent-descriptor-capabilities descriptor))
                       :budget budget
                       :status :assigned
                       :idempotency-key idempotency-key
                       :metadata (list :plan-id (getf metadata :plan-id)))))
      (with-lock ((%coordinator-lock coordinator))
        (unless (nth-value 1 (gethash task-id (slot-value coordinator 'assignments)))
          (setf (slot-value coordinator 'assignment-order)
                (append (slot-value coordinator 'assignment-order) (list task-id))))
        (setf (gethash task-id (slot-value coordinator 'assignments)) assignment))
      (let ((store (coordinator-task-store coordinator)))
        (let* ((current (task-store-find store task-id))
               (arguments (list :expected-revision (task-revision current)
                                :assigned-agent-id agent-id
                                :reason "task-assigned")))
          (when (member (task-status current) '(:created :queued) :test #'eq)
            (setf arguments (append arguments (list :status :assigned))))
          (apply #'task-store-update store task-id arguments)))
      (%coordinator-sync-task-service-assignment coordinator task-id agent-id
                                                  idempotency-key)
      (%task-api-coordinator-sync-state coordinator task-id)
      assignment)))

(defgeneric execute-task (coordinator task-id &key executor agent-id
                                          required-capabilities context budget)
  (:documentation "Dispatch TASK-ID and optionally execute it with EXECUTOR."))

(defun %task-api-start-task-for-execution (store task-id agent-id)
  (let ((current (task-store-find store task-id)))
    (unless current
      (error 'unknown-task :task-id task-id))
    (when (eq (task-status current) :blocked)
      (error 'task-dependency-error
             :task-id task-id
             :reason "Blocked task cannot be executed."))
    (when (eq (task-status current) :created)
      (setf current (task-store-queue store task-id :reason "task-execute")))
    (when (eq (task-status current) :queued)
      (setf current (task-store-assign
                     store task-id
                     :agent-id (or (task-assigned-agent-id current) agent-id)
                     :reason "task-execute")))
    (when (eq (task-status current) :assigned)
      (setf current (task-store-start store task-id :reason "task-execute")))
    (when (member (task-status current) '(:waiting :paused) :test #'eq)
      (setf current (task-store-resume store task-id :reason "task-execute")))
    current))

(defun %task-api-fail-running-task (coordinator task-id condition)
  (let* ((store (coordinator-task-store coordinator))
         (current (task-store-find store task-id)))
    (when (and current (not (task-terminal-status-p (task-status current))))
      (handler-case
          (task-store-fail store task-id
                           (list :type (type-of condition)
                                 :message (princ-to-string condition))
                           :reason "task-execute-error")
        (error () nil)))
    (%task-api-coordinator-sync-state coordinator task-id)))

(defun %task-api-execute-run-manager-task (coordinator task-id handoff context)
  (let* ((manager (coordinator-run-manager coordinator))
         (store (coordinator-task-store coordinator))
         (run-id (handoff-run-id handoff)))
    (unless (and manager run-id)
      (return-from %task-api-execute-run-manager-task nil))
    (%task-api-start-task-for-execution
     store task-id (handoff-to-agent handoff))
    (let* ((run-result
             (handler-case
                 (execute-orchestration-run
                  manager run-id
                  :context (and (%plist-p context)
                                (getf context :kernel-context)))
               (error (condition)
                 (%task-api-fail-running-task coordinator task-id condition)
                 (return-from %task-api-execute-run-manager-task
                   (list :handoff handoff
                         :task (task-store-find store task-id)
                         :error (princ-to-string condition)))))))
      (let ((current (task-store-find store task-id))
            (outcome (and run-result
                          (ailh-agent-runtime:run-result-outcome run-result))))
        (when (and current (not (task-terminal-status-p (task-status current))))
          (cond
            ((eq outcome :completed)
             (task-store-complete
              store task-id
              (ailh-agent-runtime:run-result-value run-result)
              :reason "task-executed"))
            ((eq outcome :cancelled)
             (task-store-cancel
              store task-id
              :reason (or (ailh-agent-runtime:run-result-reason run-result)
                          "Task execution cancelled.")))
            (t
             (task-store-fail
              store task-id
              (list :type :agent-run-failed
                    :run-id run-id
                    :message (or (ailh-agent-runtime:run-result-reason run-result)
                                 "Agent Run failed.")
                    :run-error (ailh-agent-runtime:run-result-error run-result))
              :reason "task-executed-failed"))))
        (%task-api-coordinator-sync-state coordinator task-id)
        (list :handoff handoff
              :run-result run-result
              :task (task-store-find store task-id))))))

(defmethod execute-task ((coordinator orchestration-coordinator) task-id
                         &key executor agent-id required-capabilities context budget)
  (let ((handoff (coordinator-dispatch-task
                  coordinator task-id
                  :agent-id agent-id
                  :required-capabilities required-capabilities
                  :context context
                  :budget budget)))
    (cond
      (executor
       (let ((summary (scheduler-run-wave
                       (coordinator-scheduler coordinator)
                       (coordinator-task-store coordinator)
                       (lambda (task task-context)
                         (funcall executor task
                                  (append task-context handoff)))
                       :budget (or budget (coordinator-budget coordinator))
                       :cancellation-token (coordinator-cancellation-token coordinator))))
         (%task-api-coordinator-sync-state coordinator task-id)
         (list :handoff handoff :summary summary)))
      ((and (coordinator-run-manager coordinator)
            (handoff-run-id handoff))
       (%task-api-execute-run-manager-task coordinator task-id handoff context))
      (t handoff))))

(defgeneric cancel-task (coordinator task-id &optional reason)
  (:documentation "Cancel TASK-ID and its dependent closure."))

(defmethod cancel-task ((coordinator orchestration-coordinator) task-id
                        &optional reason)
  (let ((cancelled (coordinator-cancel-task coordinator task-id :reason reason)))
    (dolist (id cancelled)
      (%task-api-coordinator-sync-state coordinator id))
    cancelled))

(defun %task-api-reopen (store task-id &key reason agent-id)
  (let* ((current (or (task-store-find store task-id)
                      (error 'unknown-task :task-id task-id)))
         (status (task-status current)))
    (cond
      ((member status '(:failed :cancelled) :test #'eq)
       (let* ((plist (task-record-to-plist current))
              (new-plist (copy-list plist)))
         (setf (getf new-plist :status) :queued
               (getf new-plist :result) nil
               (getf new-plist :error) nil
               (getf new-plist :revision) (1+ (task-revision current)))
         (let ((record (%task-append-record
                        store :updated (task-record-from-plist new-plist)
                        :previous-status status :reason (or reason "task-retried"))))
           (if agent-id
               (task-store-assign store task-id :agent-id agent-id
                                  :reason "task-retried")
               record))))
      ((eq status :blocked)
       (task-store-requeue store task-id :reason (or reason "task-retried")))
      ((eq status :created)
       (task-store-queue store task-id :reason (or reason "task-retried")))
      (t current))))

(defgeneric retry-task (coordinator task-id &key reason agent-id)
  (:documentation "Retry a failed, cancelled, blocked, or unsubmitted task."))

(defmethod retry-task ((coordinator orchestration-coordinator) task-id
                       &key reason agent-id)
  (let* ((record (%task-api-reopen (coordinator-task-store coordinator)
                                   task-id :reason reason :agent-id agent-id)))
    (when (and agent-id (not (eq (task-assigned-agent-id record) agent-id)))
      (setf record (task-store-assign (coordinator-task-store coordinator)
                                      task-id :agent-id agent-id
                                      :reason "task-retried")))
    (%task-api-coordinator-sync-state coordinator task-id)
    record))

(defgeneric get-task (coordinator task-id)
  (:documentation "Return the current TASK-RECORD for TASK-ID, or NIL."))

(defmethod get-task ((coordinator orchestration-coordinator) task-id)
  (task-store-find (coordinator-task-store coordinator) task-id))

(defmethod get-task ((store task-store) task-id)
  (task-store-find store task-id))

(defgeneric get-task-result (coordinator task-id)
  (:documentation "Return the TASK-RESULT for TASK-ID, or NIL."))

(defmethod get-task-result ((coordinator orchestration-coordinator) task-id)
  (let ((record (task-store-find (coordinator-task-store coordinator) task-id)))
    (and record (task-result-of record))))

(defmethod get-task-result ((store task-store) task-id)
  (let ((record (task-store-find store task-id)))
    (and record (task-result-of record))))
