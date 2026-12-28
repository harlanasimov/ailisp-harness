(in-package #:ailh-kernel)

(declaim (ftype (function (t t) t) kernel-find-plugin))
(declaim (ftype (function (t t &rest t) t) kernel-authorize))
(declaim (ftype (function (&rest t) t) %record-effect-result))

(defparameter +default-effect-audit-limit+ 1000
  "Default maximum number of retained Effect audit records.")

(defparameter +default-effect-audit-sink-error-limit+ 100
  "Default maximum number of retained Effect audit-sink error records.")

(defparameter +effect-side-effect-classifications+ '(:pure :external)
  "Valid Effect side-effect classifications.")

(defparameter +effect-type-service-call+ :service/call
  "Reserved Effect type for service invocation handler contracts.")

(defparameter +effect-type-event-publish+ :event/publish
  "Reserved Effect type for event publication handler contracts.")

(defparameter +effect-type-tool-execute+ :tool/execute
  "Reserved Effect type for tool execution handler contracts.")
(defparameter +effect-type-execution-submit+ :execution/submit
  "Reserved Effect type for execution submission handler contracts.")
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
   (side-effect :initarg :side-effect
                :initform :external
                :reader effect-side-effect)
   (created-at :initarg :created-at
               :reader effect-created-at))
  (:documentation "Declarative controlled operation descriptor.

Constructing an EFFECT never executes it. Execution requires submission to an
EFFECT-PIPELINE with context resolution, policy/authorization checks, a
registered handler, and audit/trace recording."))

(defun make-effect (type &key payload context scope cancellation-token deadline metadata
                                      (side-effect :external))
  "Create and return a declarative EFFECT of TYPE without executing it.

TYPE is a non-nil symbol such as :SERVICE/CALL, :EVENT/PUBLISH, :TOOL/EXECUTE,
or a custom handler contract keyword. DEADLINE is NIL, a non-negative number of
seconds, or a platform deadline object. SIDE-EFFECT is :EXTERNAL (default,
fail-safe) or :PURE."
  (unless (and type (symbolp type))
    (error 'invalid-effect
           :reason (format nil "Effect type must be a non-nil symbol, got ~S." type)))
  (unless (member side-effect +effect-side-effect-classifications+ :test #'eq)
    (error 'invalid-effect
           :reason (format nil "Effect side-effect must be one of ~S, got ~S."
                           +effect-side-effect-classifications+ side-effect)))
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
                 :side-effect side-effect
                 :created-at (ailh-platform:platform-universal-time)))

(defun make-service-call-effect (service-id &key operation payload context scope
                                             cancellation-token deadline metadata
                                             (side-effect :external))
  "Create a reserved :SERVICE/CALL Effect descriptor without executing it."
  (make-effect +effect-type-service-call+
               :payload (list :service-id service-id
                              :operation operation
                              :payload payload)
               :context context
               :scope scope
               :cancellation-token cancellation-token
               :deadline deadline
               :metadata metadata
               :side-effect side-effect))

(defun make-event-publish-effect (event-type &key payload context scope
                                             cancellation-token deadline metadata
                                             (side-effect :external))
  "Create a reserved :EVENT/PUBLISH Effect descriptor without executing it."
  (make-effect +effect-type-event-publish+
               :payload (list :event-type event-type
                              :payload payload)
               :context context
               :scope scope
               :cancellation-token cancellation-token
               :deadline deadline
               :metadata metadata
               :side-effect side-effect))

(defun make-tool-execution-effect (tool-id &key arguments context scope
                                              cancellation-token deadline metadata
                                              (side-effect :external))
  "Create a reserved :TOOL/EXECUTE Effect descriptor without executing it."
  (make-effect +effect-type-tool-execute+
               :payload (list :tool-id tool-id
                              :arguments arguments)
               :context context
               :scope scope
               :cancellation-token cancellation-token
               :deadline deadline
               :metadata metadata
               :side-effect side-effect))

(defun make-execution-submit-effect (request &key context scope
                                               cancellation-token deadline metadata
                                               (side-effect :external))
  "Create a reserved :EXECUTION/SUBMIT Effect descriptor without executing it."
  (make-effect +effect-type-execution-submit+
               :payload (list :request request
                              :execution-request request)
               :context context
               :scope scope
               :cancellation-token cancellation-token
               :deadline deadline
               :metadata metadata
               :side-effect side-effect))
(defclass effect-handler ()
  ((id :initarg :id
       :initform nil
       :accessor %effect-handler-id)
   (type :initarg :type
         :reader effect-handler-type)
   (description :initarg :description
                :initform nil
                :reader effect-handler-description)
   (owner :initarg :owner
          :initform nil
          :accessor %effect-handler-owner)
   (capabilities :initarg :capabilities
                 :initform nil
                 :accessor %effect-handler-capabilities)
   (execution-requirements :initarg :execution-requirements
                           :initform nil
                           :accessor %effect-handler-execution-requirements)
   (result-semantics :initarg :result-semantics
                     :initform nil
                     :accessor %effect-handler-result-semantics)
   (error-semantics :initarg :error-semantics
                    :initform nil
                    :accessor %effect-handler-error-semantics)
   (resource-ownership :initarg :resource-ownership
                       :initform nil
                       :accessor %effect-handler-resource-ownership)
   (retry-policy :initarg :retry-policy
                 :initform nil
                 :accessor %effect-handler-retry-policy))
  (:documentation "Base class for registered Effect handlers.

A handler declares its type, identity, owner, required capabilities, execution
requirements, result/error semantics, and resource-ownership requirements so
registration can be scope-owned and audited."))

(defun %effect-handler-proper-plist-p (value)
  (and (listp value)
       (handler-case (evenp (length value)) (error () nil))))

(defun %effect-handler-semantics-p (value)
  (or (null value)
      (keywordp value)
      (stringp value)
      (%effect-handler-proper-plist-p value)))

(defun %effect-handler-capabilities-p (value)
  (and (listp value)
       (every (lambda (item)
                (or (and item (symbolp item))
                    (and (stringp item) (plusp (length item)))))
              value)))

(defun %copy-effect-handler-semantics (value)
  (if (and (listp value) value)
      (copy-tree value)
      value))

(defun %effect-handler-retry-policy-p (value)
  (or (null value)
      (and (%effect-handler-proper-plist-p value)
           (let ((seen '()) (valid-p t))
             (loop for (key item) on value by #'cddr
                   do (cond
                        ((or (member key seen :test #'eq)
                             (not (member key
                                          '(:retryable-p :idempotent-p
                                            :max-attempts :backoff-seconds)
                                          :test #'eq)))
                         (setf valid-p nil))
                        ((and (member key '(:retryable-p :idempotent-p) :test #'eq)
                              (not (member item '(t nil) :test #'eq)))
                         (setf valid-p nil))
                        ((and (eq key :max-attempts)
                              (not (and (integerp item) (plusp item))))
                         (setf valid-p nil))
                        ((and (eq key :backoff-seconds)
                              (not (and (realp item) (>= item 0))))
                         (setf valid-p nil)))
                      (push key seen))
             valid-p))))

(defun effect-handler-retry-policy (handler)
  "Return a copy of HANDLER's declared per-type retry/idempotency policy."
  (check-type handler effect-handler)
  (copy-tree (%effect-handler-retry-policy handler)))

(defun effect-handler-id (handler)
  "Return HANDLER's identity, defaulting to its Effect type."
  (check-type handler effect-handler)
  (or (%effect-handler-id handler)
      (effect-handler-type handler)))

(defun effect-handler-owner (handler)
  "Return the owner metadata declared by HANDLER, or NIL."
  (check-type handler effect-handler)
  (%effect-handler-owner handler))

(defun effect-handler-capabilities (handler)
  "Return a copy of HANDLER's declared required capability list."
  (check-type handler effect-handler)
  (copy-list (%effect-handler-capabilities handler)))

(defun effect-handler-execution-requirements (handler)
  "Return HANDLER's declared execution requirements."
  (check-type handler effect-handler)
  (copy-tree (%effect-handler-execution-requirements handler)))

(defun effect-handler-result-semantics (handler)
  "Return HANDLER's declared result semantics."
  (check-type handler effect-handler)
  (%copy-effect-handler-semantics
   (%effect-handler-result-semantics handler)))

(defun effect-handler-error-semantics (handler)
  "Return HANDLER's declared error semantics."
  (check-type handler effect-handler)
  (%copy-effect-handler-semantics
   (%effect-handler-error-semantics handler)))

(defun effect-handler-resource-ownership (handler)
  "Return HANDLER's declared resource-ownership requirements."
  (check-type handler effect-handler)
  (%copy-effect-handler-semantics
   (%effect-handler-resource-ownership handler)))

(defmethod initialize-instance :after ((handler effect-handler) &key)
  (let ((owner (%effect-handler-owner handler))
        (capabilities (%effect-handler-capabilities handler))
        (requirements (%effect-handler-execution-requirements handler))
        (result-semantics (%effect-handler-result-semantics handler))
        (error-semantics (%effect-handler-error-semantics handler))
        (resource-ownership (%effect-handler-resource-ownership handler))
        (retry-policy (%effect-handler-retry-policy handler)))
    (when (and owner (not (%valid-scope-key-p owner)))
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler owner must be NIL, a symbol, or a non-empty string, got ~S."
                             owner)))
    (unless (%effect-handler-capabilities-p capabilities)
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler capabilities must be a list of symbols or non-empty strings, got ~S."
                             capabilities)))
    (unless (%effect-handler-proper-plist-p requirements)
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler execution requirements must be NIL or a property list, got ~S."
                             requirements)))
    (unless (%effect-handler-semantics-p result-semantics)
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler result semantics must be NIL, a keyword, string, or property list, got ~S."
                             result-semantics)))
    (unless (%effect-handler-semantics-p error-semantics)
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler error semantics must be NIL, a keyword, string, or property list, got ~S."
                             error-semantics)))
    (unless (%effect-handler-semantics-p resource-ownership)
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler resource ownership must be NIL, a keyword, string, or property list, got ~S."
                             resource-ownership)))
    (unless (%effect-handler-retry-policy-p retry-policy)
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler retry policy must be NIL or a valid plist over :RETRYABLE-P, :IDEMPOTENT-P, :MAX-ATTEMPTS, and :BACKOFF-SECONDS, got ~S."
                             retry-policy)))
    (setf (%effect-handler-capabilities handler) (copy-list capabilities)
          (%effect-handler-execution-requirements handler)
          (copy-tree requirements)
          (%effect-handler-result-semantics handler)
          (%copy-effect-handler-semantics result-semantics)
          (%effect-handler-error-semantics handler)
          (%copy-effect-handler-semantics error-semantics)
          (%effect-handler-resource-ownership handler)
          (%copy-effect-handler-semantics resource-ownership)
          (%effect-handler-retry-policy handler)
          (copy-tree retry-policy)))
  handler)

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

(defun make-effect-handler (type function &key id description owner
                                           capabilities execution-requirements
                                           result-semantics error-semantics
                                           resource-ownership retry-policy)
  "Create an EFFECT-HANDLER for TYPE invoking FUNCTION with (EFFECT CONTEXT).

Optional metadata declares handler identity, owner, required capabilities,
execution requirements, result/error semantics, resource ownership, and
per-type retry/idempotency policy."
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
                   :id id
                   :type type
                   :description description
                   :owner owner
                   :capabilities capabilities
                   :execution-requirements execution-requirements
                   :result-semantics result-semantics
                   :error-semantics error-semantics
                   :resource-ownership resource-ownership
                   :retry-policy retry-policy
                   :function fn)))

(defvar *current-effect-cancellation-token* nil
  "Execution cancellation token bound while an Effect handler runs.")

(defun current-effect-cancellation-token ()
  "Return the active Effect execution cancellation token, or NIL."
  *current-effect-cancellation-token*)

(defstruct (effect-execution (:constructor %make-effect-execution))
  effect
  handler
  context
  scope
  plugin-id
  token
  started-at)

(defclass effect-pipeline ()
  ((handlers :initform (make-hash-table :test #'eq)
             :reader %effect-pipeline-handlers)
   (handler-resources :initform (make-hash-table :test #'eq)
                      :reader %effect-pipeline-handler-resources)
   (active-effects :initform (make-hash-table :test #'equal)
                   :reader %effect-pipeline-active-table)
   (active-order :initform '()
                 :accessor %effect-pipeline-active-order)
   (lock :initform (make-lock :name "effect-pipeline")
         :reader %effect-pipeline-lock)
   (kernel :initarg :kernel
           :initform nil
           :accessor %effect-pipeline-kernel)
   (policy-checker :initarg :policy-checker
                   :initform nil
                   :reader effect-pipeline-policy-checker)
   (authorization-checker :initarg :authorization-checker
                          :initform nil
                          :reader effect-pipeline-authorization-checker)
   (audit-sink :initarg :audit-sink
               :initform nil
               :reader effect-pipeline-audit-sink)
   (audit-limit :initarg :audit-limit
                :initform +default-effect-audit-limit+
                :reader effect-pipeline-audit-limit)
   (audit-dropped-count :initform 0
                        :accessor %effect-pipeline-audit-dropped-count)
   (audit-sink-errors :initform '()
                      :accessor %effect-pipeline-audit-sink-errors)
   (audit-records :initform '()
                  :accessor %effect-pipeline-audit-records))
  (:documentation "Controlled execution pipeline for declarative Effects."))

(defun make-effect-pipeline (&key policy-checker authorization-checker audit-sink
                                  (audit-limit +default-effect-audit-limit+)
                                  kernel)
  "Create an EFFECT-PIPELINE with optional policy, authorization, and audit hooks.

AUDIT-LIMIT bounds retained audit records (default
+default-effect-audit-limit+; NIL disables the bound). KERNEL, when supplied,
binds lifecycle ownership checks to that Kernel."
  (dolist (checker (list policy-checker authorization-checker))
    (when checker (check-type checker function)))
  (when audit-sink (check-type audit-sink function))
  (unless (or (null audit-limit)
              (and (integerp audit-limit) (plusp audit-limit)))
    (error 'invalid-effect
           :reason (format nil "Effect audit limit must be NIL or a positive integer, got ~S."
                           audit-limit)))
  (make-instance 'effect-pipeline
                 :policy-checker policy-checker
                 :authorization-checker authorization-checker
                 :audit-sink audit-sink
                 :audit-limit audit-limit
                 :kernel kernel))

(defun %effect-scope-plugin-id (scope)
  (loop for current = scope then (scope-parent current)
        while current
        for name = (scope-name current)
        when (and (consp name)
                  (eq (first name) :plugin)
                  (second name))
          return (second name)))

(defun %effect-owner-plugin-id (context scope)
  (or (context-plugin-id context)
      (and scope (%effect-scope-plugin-id scope))
      *current-plugin-id*))

(defun %effect-plugin-lifecycle-denial (pipeline plugin-id)
  (let ((kernel (%effect-pipeline-kernel pipeline)))
    (when (and kernel plugin-id)
      (let ((plugin (kernel-find-plugin kernel plugin-id)))
        (cond
          ((null plugin) "unknown-plugin")
          ((not (eq (plugin-state plugin) :activated)) "plugin-not-active"))))))

(defun %effect-kernel-authorize (pipeline effect context scope plugin-id)
  "Evaluate Kernel governance for EFFECT and return (VALUES ALLOWED-P REASON)."
  (let ((kernel (%effect-pipeline-kernel pipeline)))
    (if (null kernel)
        (values t nil)
        (handler-case
            (progn
              (kernel-authorize kernel :effect/execute
                                :effect effect
                                :effect-id (effect-id effect)
                                :effect-type (effect-type effect)
                                :plugin-id plugin-id
                                :context context
                                :scope scope
                                :reason "Effect submission.")
              (values t nil))
          (kernel-governance-denied (condition)
            (values nil (or (kernel-governance-denied-reason condition)
                            "Kernel governance denied the Effect.")))))))

(defun %effect-execution-matches-p (execution plugin-id scope)
  (and (or (null plugin-id)
           (eq plugin-id (effect-execution-plugin-id execution)))
       (or (null scope)
           (eq scope (effect-execution-scope execution)))))

(defun %effect-execution-summary (execution)
  (let* ((effect (effect-execution-effect execution))
         (handler (effect-execution-handler execution))
         (context (effect-execution-context execution))
         (scope (effect-execution-scope execution)))
    (list :effect-id (effect-id effect)
          :effect-type (effect-type effect)
          :plugin-id (effect-execution-plugin-id execution)
          :scope-id (and scope (scope-id scope))
          :context-id (and context (context-id context))
          :handler-type (and handler (effect-handler-type handler))
          :handler-id (and handler (effect-handler-id handler))
          :token (effect-execution-token execution)
          :status :running
          :started-at (effect-execution-started-at execution))))

(defun %effect-register-active (pipeline execution)
  (let ((effect-id (effect-id (effect-execution-effect execution))))
    (with-lock ((%effect-pipeline-lock pipeline))
      (setf (gethash effect-id (%effect-pipeline-active-table pipeline))
            execution)
      (unless (member execution (%effect-pipeline-active-order pipeline)
                      :test #'eq)
        (setf (%effect-pipeline-active-order pipeline)
              (append (%effect-pipeline-active-order pipeline)
                      (list execution))))))
  execution)

(defun %effect-unregister-active (pipeline execution)
  (let ((effect-id (effect-id (effect-execution-effect execution))))
    (with-lock ((%effect-pipeline-lock pipeline))
      (when (eq (gethash effect-id (%effect-pipeline-active-table pipeline))
                execution)
        (remhash effect-id (%effect-pipeline-active-table pipeline)))
      (setf (%effect-pipeline-active-order pipeline)
            (remove execution (%effect-pipeline-active-order pipeline)
                    :test #'eq))))
  execution)

(defun %effect-active-executions (pipeline &key plugin-id scope)
  (with-lock ((%effect-pipeline-lock pipeline))
    (loop for execution in (%effect-pipeline-active-order pipeline)
          when (%effect-execution-matches-p execution plugin-id scope)
            collect execution)))

(defun effect-pipeline-active-effects (pipeline &key plugin-id scope)
  "Return detached summaries of in-flight Effects in PIPELINE.

PLUGIN-ID and SCOPE optionally restrict the result."
  (check-type pipeline effect-pipeline)
  (mapcar #'%effect-execution-summary
          (%effect-active-executions pipeline
                                     :plugin-id plugin-id
                                     :scope scope)))

(defun effect-pipeline-active-effect-count (pipeline &key plugin-id scope)
  "Return the number of in-flight Effects in PIPELINE."
  (length (%effect-active-executions pipeline
                                     :plugin-id plugin-id
                                     :scope scope)))

(defun effect-pipeline-cancel (pipeline &key plugin-id scope effect-id reason)
  "Request cancellation of matching in-flight Effects and return the count.

PLUGIN-ID, SCOPE, and EFFECT-ID optionally restrict matching Effects."
  (check-type pipeline effect-pipeline)
  (when (and reason (not (stringp reason)))
    (error 'invalid-effect
           :reason (format nil "Effect cancellation reason must be a string, got ~S."
                           reason)))
  (let ((executions
          (remove-if-not
           (lambda (execution)
             (or (null effect-id)
                 (equal effect-id
                        (effect-id (effect-execution-effect execution)))))
           (%effect-active-executions pipeline
                                      :plugin-id plugin-id
                                      :scope scope)))
        (reason (or reason "Effect was cancelled.")))
    (dolist (execution executions)
      (ailh-platform:cancel-cancellation-token
       (effect-execution-token execution) reason))
    (length executions)))

(defun %validate-effect-drain-timeout (timeout)
  (unless (or (null timeout)
              (and (realp timeout) (>= timeout 0)))
    (error 'invalid-effect
           :reason (format nil
                           "Effect drain timeout must be NIL or a non-negative real, got ~S."
                           timeout)))
  timeout)

(defun effect-pipeline-drain (pipeline &key plugin-id scope timeout (cancel t))
  "Wait for matching in-flight Effects to finish within TIMEOUT.

When CANCEL is true, matching execution tokens are cancelled before waiting.
Returns (VALUES DRAINED-P REMAINING-SUMMARIES)."
  (check-type pipeline effect-pipeline)
  (%validate-effect-drain-timeout timeout)
  (when cancel
    (effect-pipeline-cancel pipeline
                            :plugin-id plugin-id
                            :scope scope
                            :reason "Effect pipeline drain."))
  (let ((deadline (and timeout
                       (ailh-platform:make-platform-deadline timeout))))
    (loop
      (let ((remaining (effect-pipeline-active-effects
                        pipeline :plugin-id plugin-id :scope scope)))
        (cond
          ((null remaining)
           (return (values t nil)))
          ((and deadline
                (<= (ailh-platform:deadline-remaining deadline) 0))
           (return (values nil remaining)))
          (t
           (ailh-platform:platform-sleep
            (if deadline
                (min 0.005
                     (max 0.001
                          (ailh-platform:deadline-remaining deadline)))
                0.005))))))))

(defun %remove-effect-handler (pipeline type handler)
  (check-type pipeline effect-pipeline)
  (with-lock ((%effect-pipeline-lock pipeline))
    (let ((current (gethash type (%effect-pipeline-handlers pipeline))))
      (when (and current (or (null handler) (eq current handler)))
        (remhash type (%effect-pipeline-handlers pipeline))
        (remhash type (%effect-pipeline-handler-resources pipeline))
        t))))

(defun effect-pipeline-register-handler (pipeline handler &key scope owner replace)
  "Register HANDLER for its effect type and return HANDLER.

When SCOPE is supplied, the registration is owned by SCOPE and removed when it
closes. When no SCOPE is supplied but a resource owner is active, the
registration resource follows that owner. Duplicate handler types signal
EFFECT-HANDLER-CONFLICT unless REPLACE is true."
  (check-type pipeline effect-pipeline)
  (check-type handler effect-handler)
  (when scope
    (check-type scope scope)
    (%require-live-scope scope 'effect-pipeline-register-handler))
  (when owner
    (unless (%valid-scope-key-p owner)
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler registration owner must be NIL, a symbol, or a non-empty string, got ~S."
                             owner))))
  (let* ((type (effect-handler-type handler))
         (effective-owner (or owner
                              (effect-handler-owner handler)
                              *current-plugin-id*))
         (resource nil)
         (old-resource nil))
    (when (and owner (null (%effect-handler-owner handler)))
      (setf (%effect-handler-owner handler) owner))
    (with-lock ((%effect-pipeline-lock pipeline))
      (let ((existing (gethash type (%effect-pipeline-handlers pipeline))))
        (when (and existing (not replace))
          (error 'effect-handler-conflict
                 :effect-type type
                 :existing-handler existing
                 :handler handler)))
      (setf old-resource
            (gethash type (%effect-pipeline-handler-resources pipeline))
            resource
            (make-scope-resource
             (lambda () (%remove-effect-handler pipeline type handler))
             :description (format nil "effect handler ~S" type)
             :owner effective-owner)
            (gethash type (%effect-pipeline-handlers pipeline))
            handler
            (gethash type (%effect-pipeline-handler-resources pipeline))
            resource))
    (when old-resource
      (handler-case
          (scope-resource-dispose old-resource)
        (error () nil)))
    (handler-case
        (progn
          (when scope (scope-add-resource scope resource))
          (own-resource-in-current-owner resource :exclude-scope scope))
      (error (condition)
        (%remove-effect-handler pipeline type handler)
        (handler-case
            (scope-resource-dispose resource)
          (error () nil))
        (error condition)))
    handler))

(defun effect-pipeline-unregister-handler (pipeline handler-or-type)
  "Unregister an Effect handler by HANDLER or TYPE and return true when removed.

The handler's registration resource is detached/disposed. A mismatched handler
object does not remove a different handler registered for the same type."
  (check-type pipeline effect-pipeline)
  (let* ((handler (and (typep handler-or-type 'effect-handler)
                       handler-or-type))
         (type (if handler
                   (effect-handler-type handler)
                   handler-or-type)))
    (unless (and type (symbolp type))
      (error 'invalid-effect
             :reason (format nil
                             "Effect handler unregister key must be an effect handler or non-nil symbol, got ~S."
                             handler-or-type)))
    (let ((removed nil)
          (resource nil))
      (with-lock ((%effect-pipeline-lock pipeline))
        (let ((current (gethash type (%effect-pipeline-handlers pipeline))))
          (when (and current (or (null handler) (eq current handler)))
            (setf removed current
                  resource (gethash type
                                    (%effect-pipeline-handler-resources
                                     pipeline)))
            (remhash type (%effect-pipeline-handlers pipeline))
            (remhash type (%effect-pipeline-handler-resources pipeline)))))
      (when resource
        (handler-case
            (scope-resource-dispose resource)
          (error () nil)))
      (not (null removed)))))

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

(defun submit-effect (pipeline effect &key context)
  "Submit EFFECT through PIPELINE and return an EFFECT-RESULT.

The controlled pipeline resolves Context from the explicit argument, Effect,
current Context/Fiber/Kernel, or a fresh Context; inherits the active Scope when
the Effect does not declare one; rejects disposed Context/Scope, inactive
owning plugins, and cancelled or expired work; evaluates policy/authorization
hooks; resolves a scope-owned handler; tracks the Effect as in-flight while
executing it with CURRENT-CONTEXT and CURRENT-EFFECT-CANCELLATION-TOKEN bound;
and records an audit/trace record with the Effect's owner and final status.
Construction alone never executes the Effect."
  (check-type pipeline effect-pipeline)
  (check-type effect effect)
  (let* ((explicit-context (or context (effect-context effect)))
         (inherited-context (or *current-context*
                                (and *current-fiber*
                                     (fiber-context *current-fiber*))
                                (and *current-kernel*
                                     (kernel-context *current-kernel*))))
         (owned-context-p (and (null explicit-context)
                               (null inherited-context)))
         (effective-context (or explicit-context
                                inherited-context
                                (make-context))))
    (unwind-protect
        (let* ((effective-scope
                 (or (effect-scope effect)
                     (context-active-scope effective-context)))
         (effective-plugin-id
           (%effect-owner-plugin-id effective-context effective-scope))
         (plugin-denial
           (%effect-plugin-lifecycle-denial pipeline effective-plugin-id))
         (token (or (effect-cancellation-token effect)
                    (context-cancellation-token effective-context)))
         (deadline (%effect-deadline (effect-deadline effect)))
         (started-at (ailh-platform:platform-universal-time)))
    (flet ((finish (status &key value condition reason handler)
             (%record-effect-result
              pipeline effect effective-context effective-scope handler
              effective-plugin-id status
              :value value :condition condition :reason reason
              :started-at started-at)))
      (cond
        ((context-disposed-p effective-context)
         (finish :denied
                 :condition (make-condition 'effect-denied
                                            :effect effect
                                            :reason "context-disposed")
                 :reason "context-disposed"))
        ((not (null plugin-denial))
         (finish :denied
                 :condition (make-condition 'effect-denied
                                            :effect effect
                                            :reason plugin-denial)
                 :reason plugin-denial))
        ((and effective-scope (scope-disposed-p effective-scope))
         (finish :denied
                 :condition (make-condition 'effect-denied
                                            :effect effect
                                            :reason "scope-disposed")
                 :reason "scope-disposed"))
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
                     (multiple-value-bind (kernel-authorized kernel-reason)
                         (%effect-kernel-authorize pipeline effect effective-context
                                                   effective-scope effective-plugin-id)
                       (if (not kernel-authorized)
                           (finish :unauthorized
                                   :condition (make-condition 'effect-unauthorized
                                                              :effect effect
                                                              :reason kernel-reason)
                                   :reason (or kernel-reason "governance-denied"))
                           (let ((handler (effect-pipeline-handler pipeline
                                                                   (effect-type effect))))
                             (if (null handler)
                                 (finish :no-handler
                                         :condition (make-condition
                                                     'unknown-effect-handler
                                                     :effect-type (effect-type effect))
                                         :reason "no-handler")
                                 (let* ((execution-token
                                    (ailh-platform:make-cancellation-token
                                     :parent token))
                                  (execution
                                    (%make-effect-execution
                                     :effect effect
                                     :handler handler
                                     :context effective-context
                                     :scope effective-scope
                                     :plugin-id effective-plugin-id
                                     :token execution-token
                                     :started-at started-at)))
                             (unwind-protect
                                  (progn
                                    (%effect-register-active pipeline execution)
                                    (handler-case
                                        (let* ((invoke
                                                 (lambda ()
                                                   (let ((*current-context*
                                                           effective-context)
                                                         (*current-effect-cancellation-token*
                                                           execution-token))
                                                     (effect-handler-execute
                                                      handler effect
                                                      effective-context))))
                                               (value
                                                 (if deadline
                                                     (let ((remaining
                                                             (ailh-platform:deadline-remaining
                                                              deadline)))
                                                       (if (<= remaining 0)
                                                           (error
                                                            (make-condition
                                                             'effect-timeout
                                                             :effect effect
                                                             :seconds 0))
                                                           (ailh-platform:call-with-platform-timeout
                                                            remaining invoke)))
                                                     (funcall invoke))))
                                          (cond
                                            ((ailh-platform:cancellation-token-cancelled-p
                                              execution-token)
                                             (finish :cancelled
                                                     :condition
                                                     (make-condition
                                                      'effect-cancelled
                                                      :effect effect
                                                      :reason
                                                      (ailh-platform:cancellation-token-reason
                                                       execution-token))
                                                     :reason "cancelled"
                                                     :handler handler))
                                            ((%effect-deadline-expired-p deadline)
                                             (finish :timed-out
                                                     :condition
                                                     (make-condition
                                                      'effect-timeout
                                                      :effect effect :seconds 0)
                                                     :reason "deadline-expired"
                                                     :handler handler))
                                            (t
                                             (finish :succeeded
                                                     :value value
                                                     :handler handler))))
                                      (ailh-platform:platform-cancelled
                                          (condition)
                                        (finish :cancelled
                                                :condition condition
                                                :reason "cancelled"
                                                :handler handler))
                                      (ailh-platform:platform-timeout
                                          (condition)
                                        (finish :timed-out
                                                :condition
                                                (make-condition
                                                 'effect-timeout
                                                 :effect effect
                                                 :seconds
                                                 (ailh-platform:platform-timeout-seconds
                                                  condition))
                                                :reason "deadline-expired"
                                                :handler handler))
                                      (error (condition)
                                        (if (ailh-platform:cancellation-token-cancelled-p
                                             execution-token)
                                            (finish :cancelled
                                                    :condition
                                                    (make-condition
                                                     'effect-cancelled
                                                     :effect effect
                                                     :reason
                                                     (ailh-platform:cancellation-token-reason
                                                      execution-token))
                                                    :reason "cancelled"
                                                    :handler handler)
                                            (finish :failed
                                                    :condition condition
                                                    :reason "handler-failed"
                                                    :handler handler)))))
                                (%effect-unregister-active pipeline execution)))))))))))))))
          (when owned-context-p
            (context-dispose effective-context)))))
