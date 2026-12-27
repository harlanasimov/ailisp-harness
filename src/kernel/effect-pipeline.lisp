(in-package #:ailh-kernel)

(defparameter +effect-type-service-call+ :service/call
  "Reserved Effect type for service invocation handler contracts.")

(defparameter +effect-type-event-publish+ :event/publish
  "Reserved Effect type for event publication handler contracts.")

(defparameter +effect-type-tool-execute+ :tool/execute
  "Reserved Effect type for tool execution handler contracts.")

(defclass effect ()
  ((id :initarg :id
       :reader effect-id)
   (type :initarg :type
         :reader effect-type)
   (payload :initarg :payload
            :initform nil
            :reader effect-payload)
   (context :initarg :context
            :initform nil
            :reader effect-context)
   (scope :initarg :scope
          :initform nil
          :reader effect-scope)
   (cancellation-token :initarg :cancellation-token
                       :initform nil
                       :reader effect-cancellation-token)
   (deadline :initarg :deadline
             :initform nil
             :reader effect-deadline)
   (metadata :initarg :metadata
             :initform nil
             :reader effect-metadata)
   (created-at :initarg :created-at
               :reader effect-created-at))
  (:documentation "Declarative controlled operation descriptor.

Constructing an EFFECT never executes it. Execution requires submission to an
EFFECT-PIPELINE with context resolution, policy/authorization checks, a
registered handler, and audit/trace recording."))

(defun make-effect (type &key payload context scope cancellation-token deadline metadata)
  "Create and return a declarative EFFECT of TYPE without executing it.

TYPE is a non-nil symbol such as :SERVICE/CALL, :EVENT/PUBLISH, :TOOL/EXECUTE,
or a custom handler contract keyword. DEADLINE is NIL, a non-negative number of
seconds, or a platform deadline object."
  (unless (and type (symbolp type))
    (error 'invalid-effect
           :reason (format nil "Effect type must be a non-nil symbol, got ~S." type)))
  (when (and deadline
             (not (typep deadline 'ailh-platform:deadline))
             (not (and (realp deadline) (>= deadline 0))))
    (error 'invalid-effect
           :reason (format nil "Effect deadline must be NIL, a non-negative real, or a platform deadline, got ~S."
                           deadline)))
  (make-instance 'effect
                 :id (%next-object-id "effect")
                 :type type
                 :payload payload
                 :context context
                 :scope scope
                 :cancellation-token cancellation-token
                 :deadline deadline
                 :metadata metadata
                 :created-at (ailh-platform:platform-universal-time)))

(defun make-service-call-effect (service-id &key operation payload context scope
                                             cancellation-token deadline metadata)
  "Create a reserved :SERVICE/CALL Effect descriptor without executing it."
  (make-effect +effect-type-service-call+
               :payload (list :service-id service-id
                              :operation operation
                              :payload payload)
               :context context
               :scope scope
               :cancellation-token cancellation-token
               :deadline deadline
               :metadata metadata))

(defun make-event-publish-effect (event-type &key payload context scope
                                             cancellation-token deadline metadata)
  "Create a reserved :EVENT/PUBLISH Effect descriptor without executing it."
  (make-effect +effect-type-event-publish+
               :payload (list :event-type event-type
                              :payload payload)
               :context context
               :scope scope
               :cancellation-token cancellation-token
               :deadline deadline
               :metadata metadata))

(defun make-tool-execution-effect (tool-id &key arguments context scope
                                              cancellation-token deadline metadata)
  "Create a reserved :TOOL/EXECUTE Effect descriptor without executing it."
  (make-effect +effect-type-tool-execute+
               :payload (list :tool-id tool-id
                              :arguments arguments)
               :context context
               :scope scope
               :cancellation-token cancellation-token
               :deadline deadline
               :metadata metadata))

(defclass effect-handler ()
  ((type :initarg :type
         :reader effect-handler-type)
   (description :initarg :description
                :initform nil
                :reader effect-handler-description))
  (:documentation "Base class for registered Effect handlers."))

(defgeneric effect-handler-execute (handler effect context)
  (:documentation "Execute EFFECT within CONTEXT using HANDLER and return its value.

Handlers must observe cancellation tokens and remain bounded by any deadline
supplied through the Effect pipeline."))

(defclass function-effect-handler (effect-handler)
  ((function :initarg :function
             :reader %function-effect-handler-function))
  (:documentation "Effect handler backed by a callable receiving (EFFECT CONTEXT)."))

(defmethod effect-handler-execute ((handler function-effect-handler) effect context)
  (funcall (%function-effect-handler-function handler) effect context))

(defun make-effect-handler (type function &key description)
  "Create an EFFECT-HANDLER for TYPE invoking FUNCTION with (EFFECT CONTEXT)."
  (unless (and type (symbolp type))
    (error 'invalid-effect
           :reason (format nil "Effect handler type must be a non-nil symbol, got ~S." type)))
  (let ((fn (cond
              ((functionp function) function)
              ((and function (symbolp function) (fboundp function))
               (symbol-function function))
              (t nil))))
    (unless fn
      (error 'invalid-effect
             :reason (format nil "Effect handler function must be a function or fbound symbol, got ~S."
                             function)))
    (make-instance 'function-effect-handler
                   :type type
                   :description description
                   :function fn)))

(defclass effect-pipeline ()
  ((handlers :initform (make-hash-table :test #'eq)
             :reader %effect-pipeline-handlers)
   (lock :initform (make-lock :name "effect-pipeline")
         :reader %effect-pipeline-lock)
   (policy-checker :initarg :policy-checker
                   :initform nil
                   :reader effect-pipeline-policy-checker)
   (authorization-checker :initarg :authorization-checker
                          :initform nil
                          :reader effect-pipeline-authorization-checker)
   (audit-sink :initarg :audit-sink
               :initform nil
               :reader effect-pipeline-audit-sink)
   (audit-records :initform '()
                  :accessor %effect-pipeline-audit-records))
  (:documentation "Controlled execution pipeline for declarative Effects."))

(defun make-effect-pipeline (&key policy-checker authorization-checker audit-sink)
  "Create an EFFECT-PIPELINE with optional policy, authorization, and audit hooks."
  (dolist (checker (list policy-checker authorization-checker))
    (when checker (check-type checker function)))
  (when audit-sink (check-type audit-sink function))
  (make-instance 'effect-pipeline
                 :policy-checker policy-checker
                 :authorization-checker authorization-checker
                 :audit-sink audit-sink))

(defun effect-pipeline-register-handler (pipeline handler)
  "Register HANDLER for its effect type and return HANDLER."
  (check-type pipeline effect-pipeline)
  (check-type handler effect-handler)
  (with-lock ((%effect-pipeline-lock pipeline))
    (setf (gethash (effect-handler-type handler)
                   (%effect-pipeline-handlers pipeline))
          handler))
  handler)

(defun effect-pipeline-handler (pipeline type)
  "Return the registered handler for TYPE in PIPELINE, or NIL."
  (check-type pipeline effect-pipeline)
  (with-lock ((%effect-pipeline-lock pipeline))
    (gethash type (%effect-pipeline-handlers pipeline))))

(defun effect-pipeline-handlers (pipeline)
  "Return registered handlers in PIPELINE."
  (check-type pipeline effect-pipeline)
  (with-lock ((%effect-pipeline-lock pipeline))
    (loop for handler being the hash-values of (%effect-pipeline-handlers pipeline)
          collect handler)))

(defun effect-pipeline-audit-records (pipeline)
  "Return detached audit records recorded by PIPELINE in chronological order."
  (check-type pipeline effect-pipeline)
  (with-lock ((%effect-pipeline-lock pipeline))
    (mapcar #'copy-list (reverse (copy-list (%effect-pipeline-audit-records pipeline))))))

(defgeneric effect-pipeline-check-policy (pipeline effect context)
  (:documentation "Return (VALUES ALLOWED-P REASON) for EFFECT policy checks."))

(defmethod effect-pipeline-check-policy ((pipeline effect-pipeline) effect context)
  (let ((checker (effect-pipeline-policy-checker pipeline)))
    (if checker
        (multiple-value-bind (allowed reason) (funcall checker effect context)
          (values (and allowed t) reason))
        (values t nil))))

(defgeneric effect-pipeline-check-authorization (pipeline effect context)
  (:documentation "Return (VALUES ALLOWED-P REASON) for EFFECT authorization checks."))

(defmethod effect-pipeline-check-authorization ((pipeline effect-pipeline) effect context)
  (let ((checker (effect-pipeline-authorization-checker pipeline)))
    (if checker
        (multiple-value-bind (allowed reason) (funcall checker effect context)
          (values (and allowed t) reason))
        (values t nil))))

(defclass effect-result ()
  ((effect :initarg :effect
           :reader effect-result-effect)
   (status :initarg :status
           :reader effect-result-status)
   (value :initarg :value
          :initform nil
          :reader effect-result-value)
   (condition :initarg :condition
              :initform nil
              :reader effect-result-condition)
   (handler :initarg :handler
            :initform nil
            :reader effect-result-handler)
   (context :initarg :context
            :reader effect-result-context)
   (audit-record :initarg :audit-record
                 :reader effect-result-audit-record))
  (:documentation "Outcome of submitting an Effect through a pipeline."))

(defun effect-result-succeeded-p (result)
  "Return true when RESULT status is :SUCCEEDED."
  (check-type result effect-result)
  (eq (effect-result-status result) :succeeded))

(defun %effect-deadline (value)
  (cond
    ((null value) nil)
    ((typep value 'ailh-platform:deadline) value)
    (t (ailh-platform:make-platform-deadline value))))

(defun %effect-deadline-expired-p (deadline)
  (and deadline (ailh-platform:deadline-expired-p deadline)))

(defun %effect-audit-record (effect context handler status condition reason started-at finished-at)
  (list :effect-id (effect-id effect)
        :effect-type (effect-type effect)
        :status status
        :reason reason
        :condition condition
        :handler-type (and handler (effect-handler-type handler))
        :context-id (context-id context)
        :runtime-id (context-runtime-id context)
        :execution-id (context-execution-id context)
        :plugin-id (context-plugin-id context)
        :trace-id (context-trace-id context)
        :correlation-id (context-correlation-id context)
        :scope-id (and (effect-scope effect) (scope-id (effect-scope effect)))
        :metadata (copy-tree (effect-metadata effect))
        :started-at started-at
        :finished-at finished-at))

(defun %record-effect-result (pipeline effect context handler status
                              &key value condition reason started-at)
  (let* ((finished-at (ailh-platform:platform-universal-time))
         (audit-record (%effect-audit-record effect context handler status
                                            condition reason started-at finished-at))
         (result (make-instance 'effect-result
                                :effect effect
                                :status status
                                :value value
                                :condition condition
                                :handler handler
                                :context context
                                :audit-record audit-record)))
    (with-lock ((%effect-pipeline-lock pipeline))
      (setf (%effect-pipeline-audit-records pipeline)
            (cons audit-record (%effect-pipeline-audit-records pipeline))))
    (let ((sink (effect-pipeline-audit-sink pipeline)))
      (when sink
        (handler-case
            (funcall sink audit-record)
          (error () nil))))
    result))

(defun submit-effect (pipeline effect &key context)
  "Submit EFFECT through PIPELINE and return an EFFECT-RESULT.

The controlled pipeline resolves Context, checks cancellation/deadline,
policy, and authorization, resolves a registered handler, executes it, and
records an audit/trace record for every outcome. Construction alone never
executes the Effect."
  (check-type pipeline effect-pipeline)
  (check-type effect effect)
  (let* ((effective-context (or context (effect-context effect) (make-context)))
         (token (or (effect-cancellation-token effect)
                    (context-cancellation-token effective-context)))
         (deadline (%effect-deadline (effect-deadline effect)))
         (started-at (ailh-platform:platform-universal-time)))
    (flet ((finish (status &key value condition reason handler)
             (%record-effect-result pipeline effect effective-context handler status
                                    :value value :condition condition :reason reason
                                    :started-at started-at)))
      (cond
        ((and token (ailh-platform:cancellation-token-cancelled-p token))
         (finish :cancelled
                 :condition (make-condition
                             'effect-cancelled
                             :effect effect
                             :reason (ailh-platform:cancellation-token-reason token))
                 :reason "cancelled"))
        ((%effect-deadline-expired-p deadline)
         (finish :timed-out
                 :condition (make-condition 'effect-timeout :effect effect :seconds 0)
                 :reason "deadline-expired"))
        (t
         (multiple-value-bind (allowed reason)
             (effect-pipeline-check-policy pipeline effect effective-context)
           (if (not allowed)
               (finish :denied
                       :condition (make-condition 'effect-denied
                                                  :effect effect :reason reason)
                       :reason (or reason "policy-denied"))
               (multiple-value-bind (authorized auth-reason)
                   (effect-pipeline-check-authorization pipeline effect effective-context)
                 (if (not authorized)
                     (finish :unauthorized
                             :condition (make-condition 'effect-unauthorized
                                                        :effect effect
                                                        :reason auth-reason)
                             :reason (or auth-reason "unauthorized"))
                     (let ((handler (effect-pipeline-handler pipeline
                                                             (effect-type effect))))
                       (if (null handler)
                           (finish :no-handler
                                   :condition (make-condition
                                               'unknown-effect-handler
                                               :effect-type (effect-type effect))
                                   :reason "no-handler")
                           (handler-case
                               (let* ((value
                                        (if deadline
                                            (let ((remaining
                                                    (ailh-platform:deadline-remaining deadline)))
                                              (if (<= remaining 0)
                                                  (error (make-condition
                                                          'effect-timeout
                                                          :effect effect
                                                          :seconds 0))
                                                  (ailh-platform:call-with-platform-timeout
                                                   remaining
                                                   (lambda ()
                                                     (effect-handler-execute
                                                      handler effect effective-context)))))
                                            (effect-handler-execute
                                             handler effect effective-context))))
                                 (cond
                                   ((and token
                                         (ailh-platform:cancellation-token-cancelled-p token))
                                    (finish :cancelled
                                            :condition (make-condition
                                                        'effect-cancelled
                                                        :effect effect
                                                        :reason
                                                        (ailh-platform:cancellation-token-reason
                                                         token))
                                            :reason "cancelled"
                                            :handler handler))
                                   ((%effect-deadline-expired-p deadline)
                                    (finish :timed-out
                                            :condition (make-condition
                                                        'effect-timeout
                                                        :effect effect :seconds 0)
                                            :reason "deadline-expired"
                                            :handler handler))
                                   (t
                                    (finish :succeeded
                                            :value value
                                            :handler handler))))
                             (ailh-platform:platform-cancelled (condition)
                               (finish :cancelled
                                       :condition condition
                                       :reason "cancelled"
                                       :handler handler))
                             (ailh-platform:platform-timeout (condition)
                               (finish :timed-out
                                       :condition (make-condition
                                                   'effect-timeout
                                                   :effect effect
                                                   :seconds
                                                   (ailh-platform:platform-timeout-seconds
                                                    condition))
                                       :reason "deadline-expired"
                                       :handler handler))
                             (error (condition)
                               (finish :failed
                                       :condition condition
                                       :reason "handler-failed"
                                       :handler handler))))))))))))))
