(in-package #:ailh-workflow)

;;; RFC-0021 durable activity records, reconciliation, checkpoints, and step leases

(defparameter +workflow-activity-statuses+
  '(:intent :pending :claimed :starting :executing :result-recorded :committed
    :waiting :retry-wait :completed :skipped :failed :cancelled :timed-out
    :indeterminate :manual-review)
  "Durable activity execution statuses.")

(defparameter +workflow-reconciliation-results+
  '(:completed :not-started :running :failed :indeterminate :manual-review)
  "RFC-0021 activity reconciliation outcomes.")

(defclass workflow-activity-record ()
  ((id :initarg :id :reader activity-id)
   (workflow-id :initarg :workflow-id :reader activity-workflow-id)
   (step-id :initarg :step-id :reader activity-step-id)
   (attempt :initarg :attempt :initform 0 :accessor activity-attempt)
   (activity-type :initarg :activity-type :initform :function
                  :reader activity-type)
   (idempotency-key :initarg :idempotency-key :reader activity-idempotency-key)
   (status :initarg :status :initform :intent :accessor activity-status)
   (input-reference :initarg :input-reference :initform nil
                    :reader activity-input-reference)
   (result-reference :initarg :result-reference :initform nil
                     :accessor activity-result-reference)
   (external-reference :initarg :external-reference :initform nil
                       :accessor activity-external-reference)
   (started-at :initarg :started-at :initform nil
               :accessor activity-started-at)
   (completed-at :initarg :completed-at :initform nil
                 :accessor activity-completed-at)
   (metadata :initarg :metadata :initform nil :reader activity-metadata))
  (:documentation "Durable activity record with logical operation idempotency key and indeterminate state."))

(define-condition workflow-activity-invalid (workflow-error)
  ((reason :initarg :reason :reader workflow-activity-invalid-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid workflow activity: ~A"
                     (workflow-activity-invalid-reason condition))))
  (:documentation "Signaled when an activity record is invalid."))

(defun make-workflow-activity-record
    (&key id workflow-id step-id (attempt 0) (activity-type :function)
          idempotency-key (status :intent) input-reference result-reference
          external-reference started-at completed-at metadata)
  "Create and validate a WORKFLOW-ACTIVITY-RECORD."
  (unless (or id (%orchestration-non-empty-string-p workflow-id))
    (error 'workflow-activity-invalid
           :reason "Activity record requires a workflow id or id."))
  (unless (member status +workflow-activity-statuses+ :test #'eq)
    (error 'workflow-activity-invalid
           :reason (format nil "Unknown activity status ~S." status)))
  (unless (and (integerp attempt) (>= attempt 0))
    (error 'workflow-activity-invalid
           :reason (format nil "Activity attempt must be a non-negative integer, got ~S."
                           attempt)))
  (let* ((effective-workflow-id workflow-id)
         (effective-step-id (or step-id id))
         (effective-id (or id (workflow-idempotency-key
                              effective-workflow-id effective-step-id))))
    (make-instance 'workflow-activity-record
                   :id effective-id
                   :workflow-id effective-workflow-id
                   :step-id effective-step-id
                   :attempt attempt
                   :activity-type activity-type
                   :idempotency-key (or idempotency-key
                                        (workflow-idempotency-key
                                         effective-workflow-id
                                         effective-step-id))
                   :status status
                   :input-reference (%require-safe-data input-reference
                                                         "Activity input reference"
                                                         (lambda (reason)
                                                           (error 'workflow-activity-invalid
                                                                  :reason reason)))
                   :result-reference (%require-safe-data result-reference
                                                         "Activity result reference"
                                                         (lambda (reason)
                                                           (error 'workflow-activity-invalid
                                                                  :reason reason)))
                   :external-reference (%require-safe-data external-reference
                                                           "Activity external reference"
                                                           (lambda (reason)
                                                             (error 'workflow-activity-invalid
                                                                    :reason reason)))
                   :started-at started-at
                   :completed-at completed-at
                   :metadata (%require-safe-data metadata "Activity metadata"
                                                 (lambda (reason)
                                                   (error 'workflow-activity-invalid
                                                          :reason reason))))))

(defmethod activity-id ((activity workflow-activity))
  (workflow-activity-id activity))

(defmethod activity-workflow-id ((activity workflow-activity))
  (%workflow-activity-runtime-workflow-id activity))

(defmethod activity-step-id ((activity workflow-activity))
  (or (%workflow-activity-runtime-step-id activity)
      (workflow-activity-id activity)))

(defmethod activity-attempt ((activity workflow-activity))
  (%workflow-activity-attempt activity))

(defmethod activity-type ((activity workflow-activity))
  (workflow-activity-kind activity))

(defmethod activity-idempotency-key ((activity workflow-activity))
  (workflow-activity-idempotency-key activity))

(defmethod activity-status ((activity workflow-activity))
  (or (%workflow-activity-status activity)
      (case (workflow-activity-kind activity)
        ((:timer :signal :approval :human-task) :waiting)
        (otherwise :intent))))

(defmethod activity-input-reference ((activity workflow-activity))
  (%workflow-activity-input-reference activity))

(defmethod activity-result-reference ((activity workflow-activity))
  (%workflow-activity-result-reference activity))

(defmethod activity-external-reference ((activity workflow-activity))
  (%workflow-activity-external-reference activity))

(defmethod activity-started-at ((activity workflow-activity))
  (%workflow-activity-started-at activity))

(defmethod activity-completed-at ((activity workflow-activity))
  (%workflow-activity-completed-at activity))

(defmethod activity-metadata ((activity workflow-activity))
  (workflow-activity-metadata activity))

(defgeneric inspect-activity-status (activity external-context)
  (:documentation "Inspect ACTIVITY and return its current durable status."))

(defmethod inspect-activity-status ((activity workflow-activity-record)
                                    external-context)
  (declare (ignore external-context))
  (activity-status activity))

(defmethod inspect-activity-status ((activity workflow-activity) external-context)
  (declare (ignore external-context))
  (or (%workflow-activity-status activity)
      (case (workflow-activity-kind activity)
        (:timer :waiting)
        (:signal :waiting)
        (:approval :waiting)
        (otherwise :intent))))

(defgeneric reconcile-activity (activity external-context)
  (:documentation "Reconcile an activity's external outcome without blindly re-executing side effects."))

(defun %activity-reconcile-result (value)
  (let ((status (cond
                  ((member value +workflow-reconciliation-results+ :test #'eq) value)
                  ((%plist-p value) (getf value :status))
                  (t value))))
    (unless (member status +workflow-reconciliation-results+ :test #'eq)
      (error 'workflow-activity-invalid
             :reason (format nil "Reconciliation result must be one of ~S, got ~S."
                             +workflow-reconciliation-results+ value)))
    (if (%plist-p value)
        (list :status status
              :external-reference (getf value :external-reference)
              :result (getf value :result)
              :reason (getf value :reason)
              :evidence (getf value :evidence))
        (list :status status))))

(defmethod reconcile-activity ((activity workflow-activity-record)
                               external-context)
  (let* ((context (if (%plist-p external-context) external-context nil))
         (reconciler (or (getf context :reconcile)
                         (getf context :reconcile-activity)
                         (getf context :reconciler))))
    (if reconciler
        (%activity-reconcile-result (funcall reconciler activity context))
        (list :status :indeterminate
              :reason "No activity reconciler is available; outcome remains unknown."))))

(defmethod reconcile-activity ((activity workflow-activity) external-context)
  (let* ((context (if (%plist-p external-context) external-context nil))
         (reconciler (or (getf context :reconcile)
                         (getf context :reconcile-activity)
                         (getf context :reconciler))))
    (if reconciler
        (%activity-reconcile-result (funcall reconciler activity context))
        (list :status :indeterminate
              :reason "No activity reconciler is available; outcome remains unknown."))))

(defgeneric retry-activity (activity retry-context)
  (:documentation "Return a new activity attempt with the same logical idempotency key."))

(defmethod retry-activity ((activity workflow-activity-record) retry-context)
  (declare (ignore retry-context))
  (unless (member (activity-status activity)
                  '(:failed :retry-wait :not-started :indeterminate)
                  :test #'eq)
    (error 'workflow-activity-invalid
           :reason (format nil "Activity in status ~S cannot be retried."
                           (activity-status activity))))
  (let ((attempt (1+ (activity-attempt activity))))
    (make-workflow-activity-record
     :id (format nil "~A#attempt-~D" (activity-id activity) attempt)
     :workflow-id (activity-workflow-id activity)
     :step-id (activity-step-id activity)
     :attempt attempt
     :activity-type (activity-type activity)
     :idempotency-key (activity-idempotency-key activity)
     :status :pending
     :input-reference (activity-input-reference activity)
     :metadata (activity-metadata activity))))

(defgeneric terminate-activity (activity reason)
  (:documentation "Terminate an activity as cancelled or failed."))

(defmethod terminate-activity ((activity workflow-activity-record) reason)
  (setf (activity-status activity) :cancelled
        (activity-completed-at activity) (platform-monotonic-seconds))
  (setf (activity-result-reference activity)
        (list :terminated-p t :reason reason))
  activity)

(defun activity-record-data (activity)
  "Return a portable plist representation of ACTIVITY."
  (cond
    ((typep activity 'workflow-activity-record)
     (list :id (activity-id activity)
           :workflow-id (activity-workflow-id activity)
           :step-id (activity-step-id activity)
           :attempt (activity-attempt activity)
           :activity-type (activity-type activity)
           :idempotency-key (activity-idempotency-key activity)
           :status (activity-status activity)
           :input-reference (activity-input-reference activity)
           :result-reference (activity-result-reference activity)
           :external-reference (activity-external-reference activity)
           :started-at (activity-started-at activity)
           :completed-at (activity-completed-at activity)
           :metadata (%copy-data (activity-metadata activity))))
    ((typep activity 'workflow-activity)
     (list :id (workflow-activity-id activity)
           :kind (workflow-activity-kind activity)
           :status (%workflow-activity-status activity)
           :attempt (%workflow-activity-attempt activity)
           :idempotency-key (%workflow-activity-idempotency-key activity)))
    (t activity)))

;;; Checkpoints

(defclass workflow-checkpoint ()
  ((id :initarg :id :reader checkpoint-id)
   (workflow-id :initarg :workflow-id :reader checkpoint-workflow-id)
   (sequence :initarg :sequence :reader checkpoint-sequence)
   (state-reference :initarg :state-reference :reader checkpoint-state-reference)
   (definition-hash :initarg :definition-hash :reader checkpoint-definition-hash)
   (event-position :initarg :event-position :initform nil
                   :reader checkpoint-event-position)
   (created-at :initarg :created-at :reader checkpoint-created-at)
   (metadata :initarg :metadata :initform nil :reader checkpoint-metadata))
  (:documentation "RFC-0021 checkpoint asserting workflow/definition state, sequence, and event position."))

(defun make-workflow-checkpoint (&key id workflow-id sequence state-reference
                                      definition-hash event-position created-at
                                      metadata)
  "Create and validate a WORKFLOW-CHECKPOINT."
  (unless (or (and id (symbolp id))
              (%orchestration-non-empty-string-p id))
    (error 'invalid-workflow-execution
           :reason (format nil "Checkpoint id must be a symbol or non-empty string, got ~S."
                           id)))
  (unless workflow-id
    (error 'invalid-workflow-execution
           :reason "Checkpoint requires a workflow id."))
  (unless (and (integerp sequence) (plusp sequence))
    (error 'invalid-workflow-execution
           :reason (format nil "Checkpoint sequence must be a positive integer, got ~S."
                           sequence)))
  (unless state-reference
    (error 'invalid-workflow-execution
           :reason "Checkpoint requires a state reference."))
  (unless (and (stringp definition-hash) (plusp (length definition-hash)))
    (error 'invalid-workflow-execution
           :reason "Checkpoint requires a definition hash."))
  (make-instance 'workflow-checkpoint
                 :id (if (stringp id) (copy-seq id) id)
                 :workflow-id workflow-id
                 :sequence sequence
                 :state-reference (%require-safe-data state-reference
                                                      "Checkpoint state reference"
                                                      (lambda (reason)
                                                        (error 'invalid-workflow-execution
                                                               :reason reason)))
                 :definition-hash (copy-seq definition-hash)
                 :event-position event-position
                 :created-at (or created-at (platform-monotonic-seconds))
                 :metadata (%require-safe-data metadata "Checkpoint metadata"
                                               (lambda (reason)
                                                 (error 'invalid-workflow-execution
                                                        :reason reason)))))

(defun workflow-checkpoint-data (checkpoint)
  "Return a portable plist representation of CHECKPOINT."
  (check-type checkpoint workflow-checkpoint)
  (list :id (checkpoint-id checkpoint)
        :workflow-id (checkpoint-workflow-id checkpoint)
        :sequence (checkpoint-sequence checkpoint)
        :state-reference (%copy-data (checkpoint-state-reference checkpoint))
        :definition-hash (checkpoint-definition-hash checkpoint)
        :event-position (checkpoint-event-position checkpoint)
        :created-at (checkpoint-created-at checkpoint)
        :metadata (%copy-data (checkpoint-metadata checkpoint))))

(defun workflow-checkpoint-from-data (data)
  "Build a WORKFLOW-CHECKPOINT from portable DATA."
  (unless (%plist-p data)
    (error 'invalid-workflow-execution
           :reason "Workflow checkpoint data must be a property list."))
  (apply #'make-workflow-checkpoint data))

;;; Step leases and fencing tokens

(defclass workflow-step-lease ()
  ((workflow-id :initarg :workflow-id :reader workflow-step-lease-workflow-id)
   (step-id :initarg :step-id :reader workflow-step-lease-step-id)
   (owner :initarg :owner :reader workflow-step-lease-owner)
   (expires-at :initarg :expires-at :reader workflow-step-lease-expires-at)
   (epoch :initarg :epoch :initform 1 :reader workflow-step-lease-epoch)
   (fencing-token :initarg :fencing-token :reader workflow-step-lease-fencing-token)
   (heartbeat-at :initarg :heartbeat-at :initform nil
                 :reader workflow-step-lease-heartbeat-at))
  (:documentation "RFC-0021 step execution lease with owner, epoch, expiry, heartbeat, and fencing token."))

(defun make-workflow-step-lease
    (&key workflow-id step-id owner expires-at (epoch 1) fencing-token
          heartbeat-at)
  "Create and validate a WORKFLOW-STEP-LEASE."
  (unless workflow-id
    (error 'workflow-lease-lost :reason "Step lease requires a workflow id."))
  (unless step-id
    (error 'workflow-lease-lost :reason "Step lease requires a step id."))
  (unless owner
    (error 'workflow-lease-lost :reason "Step lease requires an owner."))
  (unless (and (realp expires-at) (>= expires-at 0))
    (error 'workflow-lease-lost
           :reason (format nil "Step lease expiry must be a non-negative real, got ~S."
                           expires-at)))
  (make-instance 'workflow-step-lease
                 :workflow-id workflow-id
                 :step-id step-id
                 :owner owner
                 :expires-at expires-at
                 :epoch epoch
                 :fencing-token (or fencing-token (platform-monotonic-seconds))
                 :heartbeat-at (or heartbeat-at (platform-monotonic-seconds))))

(defun workflow-step-lease-valid-p (lease now)
  "Return true when LEASE has not expired at NOW."
  (and (typep lease 'workflow-step-lease)
       (realp now)
       (< now (workflow-step-lease-expires-at lease))))

(defclass workflow-step-lease-store ()
  ((leases :initform (make-hash-table :test #'equal)
           :reader %step-lease-store-leases)
   (epochs :initform (make-hash-table :test #'equal)
           :reader %step-lease-store-epochs)
   (lock :initform (make-lock :name "workflow-step-lease-store")
         :reader %step-lease-store-lock))
  (:documentation "Step lease store enforcing one active owner per step and monotonic fencing tokens."))

(defun make-workflow-step-lease-store ()
  "Create a WORKFLOW-STEP-LEASE-STORE."
  (make-instance 'workflow-step-lease-store))

(defun %step-lease-key (workflow-id step-id)
  (list workflow-id step-id))

(defun acquire-workflow-step-lease (store workflow-id step-id owner
                                    &key ttl (now (platform-monotonic-seconds)))
  "Acquire or renew a step lease for OWNER; reject expired/stale fencing conflicts."
  (check-type store workflow-step-lease-store)
  (unless (and (realp ttl) (plusp ttl))
    (error 'workflow-lease-lost :reason "Step lease ttl must be a positive real."))
  (with-lock ((%step-lease-store-lock store))
    (let* ((key (%step-lease-key workflow-id step-id))
           (existing (gethash key (%step-lease-store-leases store)))
           (epoch (or (gethash key (%step-lease-store-epochs store)) 0)))
      (cond
        ((and existing
              (workflow-step-lease-valid-p existing now)
              (not (equal (workflow-step-lease-owner existing) owner)))
         (error 'workflow-lease-lost
                :workflow-id workflow-id
                :step-id step-id
                :owner owner
                :reason "Step is already leased to another owner."))
        (t
         (let* ((next-epoch (if (and existing
                                     (not (equal (workflow-step-lease-owner existing)
                                                 owner)))
                                (1+ epoch)
                                (max 1 epoch)))
                (lease (make-workflow-step-lease
                        :workflow-id workflow-id
                        :step-id step-id
                        :owner owner
                        :expires-at (+ now ttl)
                        :epoch next-epoch
                        :fencing-token (+ next-epoch 1)
                        :heartbeat-at now)))
           (setf (gethash key (%step-lease-store-leases store)) lease
                 (gethash key (%step-lease-store-epochs store)) next-epoch)
           lease))))))

(defun renew-workflow-step-lease (store lease &key ttl
                                             (now (platform-monotonic-seconds)))
  "Renew LEASE for its owner, rejecting stale fencing tokens."
  (check-type store workflow-step-lease-store)
  (let* ((key (%step-lease-key (workflow-step-lease-workflow-id lease)
                               (workflow-step-lease-step-id lease)))
         (current (with-lock ((%step-lease-store-lock store))
                    (gethash key (%step-lease-store-leases store)))))
    (unless current
      (error 'workflow-lease-lost
             :workflow-id (workflow-step-lease-workflow-id lease)
             :step-id (workflow-step-lease-step-id lease)
             :owner (workflow-step-lease-owner lease)
             :reason "Step lease is not held."))
    (unless (and (= (workflow-step-lease-epoch current)
                    (workflow-step-lease-epoch lease))
                 (equal (workflow-step-lease-owner current)
                        (workflow-step-lease-owner lease)))
      (error 'workflow-lease-lost
             :workflow-id (workflow-step-lease-workflow-id lease)
             :step-id (workflow-step-lease-step-id lease)
             :owner (workflow-step-lease-owner lease)
             :reason "Step lease fencing token is stale."))
    (setf (slot-value current 'expires-at) (+ now ttl)
          (slot-value current 'heartbeat-at) now)
    current))

(defun release-workflow-step-lease (store workflow-id step-id owner)
  "Release a step lease held by OWNER."
  (check-type store workflow-step-lease-store)
  (with-lock ((%step-lease-store-lock store))
    (let* ((key (%step-lease-key workflow-id step-id))
           (current (gethash key (%step-lease-store-leases store))))
      (when (and current (equal (workflow-step-lease-owner current) owner))
        (remhash key (%step-lease-store-leases store))
        t))))

(defun validate-workflow-step-lease (store lease
                                     &key (now (platform-monotonic-seconds)))
  "Validate LEASE at NOW, signaling WORKFLOW-LEASE-LOST when stale or expired."
  (check-type store workflow-step-lease-store)
  (let* ((key (%step-lease-key (workflow-step-lease-workflow-id lease)
                               (workflow-step-lease-step-id lease)))
         (current (with-lock ((%step-lease-store-lock store))
                    (gethash key (%step-lease-store-leases store)))))
    (unless (and current
                 (workflow-step-lease-valid-p current now)
                 (= (workflow-step-lease-epoch current)
                    (workflow-step-lease-epoch lease))
                 (equal (workflow-step-lease-owner current)
                        (workflow-step-lease-owner lease)))
      (error 'workflow-lease-lost
             :workflow-id (workflow-step-lease-workflow-id lease)
             :step-id (workflow-step-lease-step-id lease)
             :owner (workflow-step-lease-owner lease)
             :reason "Step lease expired or was superseded."))
    current))
