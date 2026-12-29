(in-package #:ailh-workflow)

;;; RFC-0021 workflow and step state machines, instance, and step-instance models

(defparameter +workflow-states+
  '(:created :validating :ready :running :waiting :paused :compensating
    :completed :failed :cancelled :timed-out :compensated
    :manual-intervention-required)
  "Runtime states for an RFC-0021 workflow instance.")

(defparameter +workflow-terminal-states+
  '(:completed :failed :cancelled :timed-out :compensated
    :manual-intervention-required)
  "Terminal workflow instance states.")

(defparameter +workflow-step-states+
  '(:pending :ready :scheduled :running :waiting :completed :retry-wait
    :failed :cancelled :timed-out :indeterminate :skipped)
  "Runtime states for an RFC-0021 workflow step instance.")

(defparameter +workflow-step-terminal-states+
  '(:completed :failed :cancelled :timed-out :skipped)
  "Terminal workflow step states.")

(defparameter +workflow-state-transition-table+
  '((:created :validating :ready :cancelled)
    (:validating :ready :failed :cancelled)
    (:ready :running :cancelled)
    (:running :waiting :paused :compensating :completed :failed :cancelled
     :timed-out :manual-intervention-required)
    (:waiting :running :paused :cancelled :failed :timed-out
     :manual-intervention-required)
    (:paused :running :cancelled :failed)
    (:compensating :compensated :failed :manual-intervention-required)
    (:failed :running :compensating :cancelled)
    (:cancelled :compensating))
  "Allowed workflow instance state transitions.")

(defparameter +workflow-step-state-transition-table+
  '((:pending :ready :cancelled :skipped)
    (:ready :scheduled :cancelled :skipped)
    (:scheduled :running :cancelled :failed :retry-wait)
    (:running :waiting :completed :failed :cancelled :timed-out
     :indeterminate :retry-wait)
    (:waiting :running :ready :failed :cancelled :timed-out :retry-wait)
    (:retry-wait :ready :running :cancelled :failed)
    (:indeterminate :completed :failed :cancelled :manual-intervention-required)
    (:failed :manual-intervention-required))
  "Allowed workflow step state transitions.")

(defun workflow-state-p (state)
  "Return true when STATE is a defined RFC-0021 workflow state."
  (member state +workflow-states+ :test #'eq))

(defun workflow-terminal-state-p (state)
  "Return true when STATE is a terminal RFC-0021 workflow state."
  (member state +workflow-terminal-states+ :test #'eq))

(defun workflow-step-state-p (state)
  "Return true when STATE is a defined RFC-0021 workflow step state."
  (member state +workflow-step-states+ :test #'eq))

(defun workflow-step-terminal-state-p (state)
  "Return true when STATE is a terminal RFC-0021 workflow step state."
  (member state +workflow-step-terminal-states+ :test #'eq))

(defun valid-workflow-state-transition-p (from to &optional allowed)
  "Return true when FROM may transition to TO.

ALLOWED optionally overrides the default transition table."
  (let ((from (if (symbolp from) from (and from (getf from :status))))
        (to (if (symbolp to) to (and to (getf to :status)))))
    (and (workflow-state-p from)
         (workflow-state-p to)
         (or (member to (cdr (assoc from (or allowed
                                              +workflow-state-transition-table+)
                                     :test #'eq))
                     :test #'eq)
             (eq from to)))))

(defun valid-workflow-step-state-transition-p (from to)
  "Return true when step state FROM may transition to TO."
  (and (workflow-step-state-p from)
       (workflow-step-state-p to)
       (or (member to (cdr (assoc from +workflow-step-state-transition-table+
                                  :test #'eq))
                   :test #'eq)
           (eq from to))))

(defclass workflow-instance ()
  ((id :initarg :id
       :reader workflow-id
       :reader workflow-instance-id)
   (definition-id :initarg :definition-id
                  :reader workflow-definition-id-of)
   (definition-version :initarg :definition-version
                       :reader workflow-version-of)
   (definition-hash :initarg :definition-hash
                    :reader workflow-definition-hash)
   (status :initarg :status :initform :created
           :accessor workflow-status)
   (input :initarg :input :initform nil
          :reader workflow-input)
   (output :initarg :output :initform nil
           :accessor workflow-output)
   (current-state :initarg :current-state :initform :created
                  :accessor workflow-current-state)
   (deadline :initarg :deadline :initform nil
             :accessor workflow-deadline)
   (started-at :initarg :started-at :initform nil
               :reader workflow-started-at)
   (completed-at :initarg :completed-at :initform nil
                 :accessor workflow-completed-at)
   (correlation-id :initarg :correlation-id :initform nil
                   :reader workflow-correlation-id)
   (metadata :initarg :metadata :initform nil
             :reader workflow-metadata)
   (state-version :initarg :state-version :initform 1
                  :accessor workflow-state-version)
   (created-at :initarg :created-at :initform nil
               :reader workflow-created-at)
   (waiting-kind :initarg :waiting-kind :initform nil
                 :accessor workflow-waiting-kind)
   (waiting-for :initarg :waiting-for :initform nil
                :accessor workflow-waiting-for)
   (resume-at :initarg :resume-at :initform nil
              :accessor workflow-resume-at)
   (condition-text :initarg :condition-text :initform nil
                   :accessor workflow-condition-text)
   (initiating-principal :initarg :initiating-principal :initform nil
                         :reader workflow-initiating-principal)
   (execution-principal :initarg :execution-principal :initform nil
                        :accessor workflow-execution-principal)
   (delegation-chain :initarg :delegation-chain :initform nil
                     :reader workflow-delegation-chain)
   (tenant-id :initarg :tenant-id :initform nil
              :reader workflow-tenant-id)
   (step-instances :initarg :step-instances :initform nil
                   :accessor %workflow-instance-step-instances)
   (result :initarg :result :initform nil
           :accessor workflow-instance-result)
   (definition :initarg :definition :initform nil
               :accessor workflow-instance-definition))
  (:documentation "Durable RFC-0021 workflow instance bound to an immutable definition version."))

(defun make-workflow-instance (&key id definition-id definition-version
                                    definition-hash (status :created)
                                    input output (current-state :created)
                                    deadline started-at completed-at
                                    correlation-id metadata (state-version 1)
                                    created-at waiting-kind waiting-for
                                    resume-at condition-text
                                    initiating-principal execution-principal
                                    delegation-chain tenant-id step-instances
                                    result definition)
  "Create and validate a WORKFLOW-INSTANCE."
  (unless (or (and id (symbolp id))
              (%orchestration-non-empty-string-p id))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow instance id must be a symbol or non-empty string, got ~S."
                           id)))
  (unless definition-id
    (error 'workflow-definition-invalid
           :reason "Workflow instance requires a definition id."))
  (unless (and (stringp definition-version) (plusp (length definition-version)))
    (error 'workflow-definition-invalid
           :reason (format nil "Workflow instance definition version must be a non-empty string, got ~S."
                           definition-version)))
  (unless (workflow-state-p status)
    (error 'invalid-workflow-execution
           :reason (format nil "Unknown workflow status ~S." status)))
  (unless (workflow-state-p current-state)
    (error 'invalid-workflow-execution
           :reason (format nil "Unknown workflow current state ~S." current-state)))
  (unless (eq status current-state)
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow status ~S and current state ~S must agree."
                           status current-state)))
  (unless (and (integerp state-version) (plusp state-version))
    (error 'invalid-workflow-execution
           :reason (format nil "Workflow state version must be a positive integer, got ~S."
                           state-version)))
  (make-instance 'workflow-instance
                 :id (if (stringp id) (copy-seq id) id)
                 :definition-id definition-id
                 :definition-version (copy-seq definition-version)
                 :definition-hash definition-hash
                 :status status
                 :input (%require-safe-data input "Workflow input"
                                            (lambda (reason)
                                              (error 'invalid-workflow-execution
                                                     :reason reason)))
                 :output (%require-safe-data output "Workflow output"
                                             (lambda (reason)
                                               (error 'invalid-workflow-execution
                                                      :reason reason)))
                 :current-state current-state
                 :deadline deadline
                 :started-at started-at
                 :completed-at completed-at
                 :correlation-id correlation-id
                 :metadata (%require-safe-data metadata "Workflow instance metadata"
                                               (lambda (reason)
                                                 (error 'invalid-workflow-execution
                                                        :reason reason)))
                 :state-version state-version
                 :created-at created-at
                 :waiting-kind waiting-kind
                 :waiting-for waiting-for
                 :resume-at resume-at
                 :condition-text condition-text
                 :initiating-principal initiating-principal
                 :execution-principal execution-principal
                 :delegation-chain (copy-list delegation-chain)
                 :tenant-id tenant-id
                 :step-instances (copy-list step-instances)
                 :result result
                 :definition definition))

(defclass workflow-step-instance ()
  ((id :initarg :id :reader step-instance-id)
   (workflow-id :initarg :workflow-id :reader step-instance-workflow-id)
   (definition-step-id :initarg :definition-step-id
                       :reader step-instance-definition-step-id)
   (status :initarg :status :initform :pending
           :accessor step-instance-status)
   (attempt :initarg :attempt :initform 0
            :accessor step-instance-attempt)
   (input :initarg :input :initform nil
          :accessor step-instance-input)
   (output :initarg :output :initform nil
           :accessor step-instance-output)
   (error :initarg :error :initform nil
          :accessor step-instance-error)
   (started-at :initarg :started-at :initform nil
               :accessor step-instance-started-at)
   (completed-at :initarg :completed-at :initform nil
                 :accessor step-instance-completed-at)
   (execution-reference :initarg :execution-reference :initform nil
                        :accessor step-instance-execution-reference)
   (state-version :initarg :state-version :initform 1
                  :accessor step-instance-state-version)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader step-instance-idempotency-key)
   (waiting-kind :initarg :waiting-kind :initform nil
                 :accessor step-instance-waiting-kind)
   (waiting-for :initarg :waiting-for :initform nil
                :accessor step-instance-waiting-for)
   (resume-at :initarg :resume-at :initform nil
              :accessor step-instance-resume-at)
   (metadata :initarg :metadata :initform nil
             :reader step-instance-metadata))
  (:documentation "Durable persisted record of one concrete workflow step execution."))

(defun make-workflow-step-instance
    (&key id workflow-id definition-step-id (status :pending) (attempt 0)
          input output error started-at completed-at execution-reference
          (state-version 1) idempotency-key waiting-kind waiting-for resume-at
          metadata)
  "Create and validate a WORKFLOW-STEP-INSTANCE."
  (unless (%orchestration-non-empty-string-p id)
    (error 'invalid-workflow-execution
           :reason (format nil "Step instance id must be a non-empty string, got ~S." id)))
  (unless workflow-id
    (error 'invalid-workflow-execution
           :reason "Step instance requires a workflow id."))
  (unless definition-step-id
    (error 'invalid-workflow-execution
           :reason "Step instance requires a definition step id."))
  (unless (workflow-step-state-p status)
    (error 'invalid-workflow-execution
           :reason (format nil "Unknown workflow step status ~S." status)))
  (unless (and (integerp attempt) (>= attempt 0))
    (error 'invalid-workflow-execution
           :reason (format nil "Step attempt must be a non-negative integer, got ~S."
                           attempt)))
  (make-instance 'workflow-step-instance
                 :id (copy-seq id)
                 :workflow-id workflow-id
                 :definition-step-id definition-step-id
                 :status status
                 :attempt attempt
                 :input (%require-safe-data input "Step input"
                                            (lambda (reason)
                                              (error 'invalid-workflow-execution
                                                     :reason reason)))
                 :output (%require-safe-data output "Step output"
                                             (lambda (reason)
                                               (error 'invalid-workflow-execution
                                                      :reason reason)))
                 :error error
                 :started-at started-at
                 :completed-at completed-at
                 :execution-reference execution-reference
                 :state-version state-version
                 :idempotency-key idempotency-key
                 :waiting-kind waiting-kind
                 :waiting-for waiting-for
                 :resume-at resume-at
                 :metadata (%require-safe-data metadata "Step instance metadata"
                                               (lambda (reason)
                                                 (error 'invalid-workflow-execution
                                                        :reason reason)))))

(defun workflow-step-instances (instance)
  "Return a fresh copy of INSTANCE's step instances."
  (check-type instance workflow-instance)
  (copy-list (%workflow-instance-step-instances instance)))

(defun workflow-step-instance (instance definition-step-id)
  "Return INSTANCE's step instance for DEFINITION-STEP-ID, or NIL."
  (check-type instance workflow-instance)
  (find definition-step-id (%workflow-instance-step-instances instance)
        :key #'step-instance-definition-step-id :test #'equal))

(defun (setf workflow-step-instance) (value instance definition-step-id)
  (check-type instance workflow-instance)
  (let ((entries (%workflow-instance-step-instances instance)))
    (setf (%workflow-instance-step-instances instance)
          (if (find definition-step-id entries
                    :key #'step-instance-definition-step-id :test #'equal)
              (mapcar (lambda (entry)
                        (if (equal definition-step-id
                                   (step-instance-definition-step-id entry))
                            value entry))
                      entries)
              (append entries (list value))))))

(defgeneric workflow-transition-state
    (workflow to-state &key reason expected-version context)
  (:documentation "Validate and persist a workflow instance state transition."))

(defmethod workflow-transition-state ((workflow workflow-instance) to-state
                                      &key reason expected-version context)
  (declare (ignore context))
  (let ((from (workflow-status workflow)))
    (when (and expected-version
               (/= expected-version (workflow-state-version workflow)))
      (error 'workflow-state-conflict
             :workflow-id (workflow-id workflow)
             :expected-version expected-version
             :actual-version (workflow-state-version workflow)
             :from from :to to-state
             :reason (or reason "Optimistic concurrency version mismatch.")))
    (unless (workflow-state-p to-state)
      (error 'workflow-state-conflict
             :workflow-id (workflow-id workflow)
             :from from :to to-state
             :reason (format nil "Unknown workflow target state ~S." to-state)))
    (unless (valid-workflow-state-transition-p from to-state)
      (error 'workflow-state-conflict
             :workflow-id (workflow-id workflow)
             :expected-version expected-version
             :actual-version (workflow-state-version workflow)
             :from from :to to-state
             :reason (or reason
                         (format nil "Workflow cannot transition from ~S to ~S."
                                 from to-state))))
    (unless (eq from to-state)
      (setf (workflow-status workflow) to-state
            (workflow-current-state workflow) to-state
            (workflow-state-version workflow) (1+ (workflow-state-version workflow)))
      (when (workflow-terminal-state-p to-state)
        (unless (workflow-completed-at workflow)
          (setf (workflow-completed-at workflow) (platform-monotonic-seconds))))
      (when reason
        (setf (workflow-condition-text workflow) reason)))
    workflow))

(defgeneric workflow-transition-step-state
    (step to-state &key reason expected-version context)
  (:documentation "Validate and persist a workflow step instance state transition."))

(defmethod workflow-transition-step-state ((step workflow-step-instance) to-state
                                           &key reason expected-version context)
  (declare (ignore context))
  (let ((from (step-instance-status step)))
    (when (and expected-version
               (/= expected-version (step-instance-state-version step)))
      (error 'workflow-state-conflict
             :workflow-id (step-instance-workflow-id step)
             :expected-version expected-version
             :actual-version (step-instance-state-version step)
             :from from :to to-state
             :reason (or reason "Step optimistic concurrency version mismatch.")))
    (unless (workflow-step-state-p to-state)
      (error 'workflow-state-conflict
             :workflow-id (step-instance-workflow-id step)
             :from from :to to-state
             :reason (format nil "Unknown workflow step target state ~S." to-state)))
    (unless (valid-workflow-step-state-transition-p from to-state)
      (error 'workflow-state-conflict
             :workflow-id (step-instance-workflow-id step)
             :expected-version expected-version
             :actual-version (step-instance-state-version step)
             :from from :to to-state
             :reason (or reason
                         (format nil "Workflow step ~S cannot transition from ~S to ~S."
                                 (step-instance-definition-step-id step)
                                 from to-state))))
    (unless (eq from to-state)
      (setf (step-instance-status step) to-state
            (step-instance-state-version step)
            (1+ (step-instance-state-version step)))
      (when (workflow-step-terminal-state-p to-state)
        (unless (step-instance-completed-at step)
          (setf (step-instance-completed-at step) (platform-monotonic-seconds))))
      (when (and reason
                 (member to-state '(:failed :cancelled :timed-out :indeterminate)
                         :test #'eq))
        (setf (step-instance-error step) reason)))
    step))
