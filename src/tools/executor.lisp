(in-package #:ailh-tools)

(declaim (ftype (function (t) t) %ensure-tool-execution-effect-handler))

(defun %normalize-pipeline-callback (value description)
  (cond
    ((null value) nil)
    ((functionp value) value)
    ((and (symbolp value) (fboundp value)) (symbol-function value))
    (t
     (error 'invalid-tool-pipeline
            :reason (format nil "~A must be NIL, a function, or an fbound symbol, got ~S."
                            description value)))))

(defun %normalize-pipeline-callback-list (value description)
  (unless (listp value)
    (error 'invalid-tool-pipeline
           :reason (format nil "~A must be a list, got ~S." description value)))
  (mapcar (lambda (item)
            (or (%normalize-pipeline-callback item description)
                (error 'invalid-tool-pipeline
                       :reason (format nil "~A entries must be callable, got NIL."
                                       description))))
          value))

(defclass tool-executor ()
  ((handlers :initform (make-hash-table :test #'eq)
             :reader %tool-executor-handlers)
   (order :initform '()
          :accessor %tool-executor-order)
   (permissions :initform (make-hash-table :test #'eq)
                :reader %tool-executor-permissions)
   (permission-order :initform '()
                     :accessor %tool-executor-permission-order)
   (approval-hook :initarg :approval-hook
                  :initform nil
                  :accessor %tool-executor-approval-hook)
   (question-hook :initarg :question-hook
                  :initform nil
                  :accessor %tool-executor-question-hook)
   (event-bus :initarg :event-bus
                   :initform nil
                   :accessor %tool-executor-event-bus)
   (effect-pipeline :initarg :effect-pipeline
                    :initform nil
                    :accessor %tool-executor-effect-pipeline)
   (approval-policy :initarg :approval-policy
                    :initform :ask
                    :accessor %tool-executor-approval-policy)
   (pre-execute-hooks :initarg :pre-execute-hooks
                      :initform '()
                      :accessor %tool-executor-pre-execute-hooks)
   (guards :initarg :guards
           :initform '()
           :accessor %tool-executor-guards)
   (sandbox-policy :initarg :sandbox-policy
                   :initform nil
                   :accessor %tool-executor-sandbox-policy)
   (sandbox-backend :initarg :sandbox-backend
                    :initform nil
                    :accessor %tool-executor-sandbox-backend)
   (security-manager :initarg :security-manager
                     :initform nil
                     :accessor %tool-executor-security-manager)
   (execution-service :initarg :execution-service
                      :initform nil
                      :accessor %tool-executor-execution-service)
   (timeout :initarg :timeout
            :initform nil
            :accessor %tool-executor-timeout)
   (max-attempts :initarg :max-attempts
                 :initform 1
                 :accessor %tool-executor-max-attempts)
   (retry-p :initarg :retry-p
            :initform nil
            :accessor %tool-executor-retry-p)
   (execution-count :initform 0
                    :accessor %tool-executor-execution-count)
   (success-count :initform 0
                  :accessor %tool-executor-success-count)
   (error-count :initform 0
                :accessor %tool-executor-error-count)
   (denied-count :initform 0
                 :accessor %tool-executor-denied-count)
   (cancelled-count :initform 0
                    :accessor %tool-executor-cancelled-count)
   (timeout-count :initform 0
                  :accessor %tool-executor-timeout-count)
   (unknown-count :initform 0
                  :accessor %tool-executor-unknown-count)
   (retry-count :initform 0
                :accessor %tool-executor-retry-count))
  (:documentation "Execution layer mapping tool ids to handler functions.

Handlers are registered independently of TOOL-REGISTRY definitions. A handler
is called with (arguments execution-context), where ARGUMENTS is the validated,
frozen, and copied property list. Execution is always routed through
EXECUTE-TOOL-CALL and the centralized execution pipeline."))

(defun %ensure-tool-handler (tool-id handler)
  (cond
    ((functionp handler) handler)
    ((and (symbolp handler) (fboundp handler)) (symbol-function handler))
    (t
     (error 'invalid-tool-handler
            :tool-id tool-id
            :reason (format nil "Handler must be a function or fbound symbol, got ~S."
                            handler)))))

(defun make-tool-executor (&key handlers permissions approval-hook
                                question-hook (approval-policy :ask)
                                pre-execute-hooks guards
                                sandbox-policy sandbox-backend
                                security-manager execution-service
                                event-bus effect-pipeline
                                timeout (max-attempts 1) retry-p)
  "Create a tool executor and configure its centralized execution pipeline.

HANDLERS is a property list of tool ids to handler functions or fbound symbols.
PERMISSIONS is a list of TOOL-PERMISSION declarations. APPROVAL-HOOK may be
NIL, an APPROVAL-HOOK, or a function designator accepting an approval request.
APPROVAL-POLICY is :ASK (one-shot callback) or :NEVER (fail-closed without
asking). PRE-EXECUTE-HOOKS run in a waterfall before guards/approval and may
return NIL or a plist with replacement :ARGUMENTS. GUARDS are monotonic
deny-only functions receiving a pipeline info plist; returning NIL or signaling
denies the call. SANDBOX-POLICY/SANDBOX-BACKEND configure fail-closed sandbox
enforcement. SECURITY-MANAGER may be NIL when supplied per call or by the
execution context; the pipeline signals SECURITY-MANAGER-MISSING when none is
available. TIMEOUT bounds handler/process execution. MAX-ATTEMPTS and
RETRY-P configure handler retry wrappers (default single attempt)."
  (unless (and (listp handlers) (evenp (length handlers)))
    (error 'invalid-tool-handler
           :reason "Handlers must be a property list of tool ids to handlers."))
  (check-type permissions list)
  (unless (member approval-policy '(:ask :never) :test #'eq)
    (error 'invalid-tool-pipeline
           :reason (format nil "Approval policy must be :ASK or :NEVER, got ~S."
                           approval-policy)))
  (unless (or (null sandbox-policy) (typep sandbox-policy 'sandbox-policy))
    (error 'invalid-sandbox-policy
           :reason (format nil "Sandbox policy must be NIL or a SANDBOX-POLICY, got ~S."
                           sandbox-policy)))
  (let ((backend (%normalize-sandbox-backend sandbox-backend)))
    (when (and sandbox-policy (null backend))
      (setf backend (make-platform-sandbox-backend)))
    (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool timeout must be NIL or a positive real, got ~S."
                             timeout)))
    (unless (or (null security-manager) (typep security-manager 'security-manager))
      (error 'invalid-tool-pipeline
             :reason (format nil "Security manager must be NIL or a SECURITY-MANAGER, got ~S."
                             security-manager)))
    (unless (or (null execution-service) (typep execution-service 'execution-service))
      (error 'invalid-tool-pipeline
             :reason (format nil "Execution service must be NIL or an EXECUTION-SERVICE, got ~S."
                             execution-service)))
    (when (and event-bus (not (typep event-bus 'event-bus)))
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor event bus must be NIL or an EVENT-BUS, got ~S."
                             event-bus)))
    (when (and effect-pipeline (not (typep effect-pipeline 'effect-pipeline)))
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor effect pipeline must be NIL or an EFFECT-PIPELINE, got ~S."
                             effect-pipeline)))
    (let ((effective-security-manager security-manager))
    (unless (and (integerp max-attempts) (plusp max-attempts))
      (error 'invalid-tool-pipeline
             :reason (format nil "Max attempts must be a positive integer, got ~S."
                             max-attempts)))
    (let ((executor
            (make-instance 'tool-executor
                           :approval-hook (%normalize-approval-hook approval-hook)
                           :question-hook (%normalize-question-hook question-hook)
                           :approval-policy approval-policy
                           :pre-execute-hooks
                           (%normalize-pipeline-callback-list
                            pre-execute-hooks "Pre-execute hooks")
                           :guards (%normalize-pipeline-callback-list guards "Guards")
                           :sandbox-policy sandbox-policy
                           :sandbox-backend backend
                           :security-manager effective-security-manager
                           :execution-service execution-service
                           :event-bus event-bus
                           :effect-pipeline effect-pipeline
                           :timeout timeout
                           :max-attempts max-attempts
                           :retry-p (%normalize-pipeline-callback retry-p "Retry predicate"))))
        (when effect-pipeline
          (%ensure-tool-execution-effect-handler executor))
        (loop for (tool-id handler) on handlers by #'cddr
              do (tool-executor-register executor tool-id handler))
        (dolist (permission permissions executor)
          (tool-executor-register-permission executor permission))))))

(defun tool-executor-register (executor tool-id handler)
  "Register HANDLER for TOOL-ID in EXECUTOR and return the handler function.

Signals INVALID-TOOL-HANDLER for a bad id or handler and
DUPLICATE-TOOL-HANDLER when TOOL-ID is already handled. When a resource owner
is active, a reversible unregister resource is attached to it."
  (check-type executor tool-executor)
  (unless (and tool-id (symbolp tool-id))
    (error 'invalid-tool-handler
           :tool-id tool-id
           :reason (format nil "Tool id must be a non-nil symbol, got ~S." tool-id)))
  (let ((function (%ensure-tool-handler tool-id handler)))
    (when (nth-value 1 (gethash tool-id (%tool-executor-handlers executor)))
      (error 'duplicate-tool-handler :tool-id tool-id))
    (setf (gethash tool-id (%tool-executor-handlers executor)) function)
    (setf (%tool-executor-order executor)
          (append (%tool-executor-order executor) (list tool-id)))
    (when (current-resource-owner)
      (own-resource-in-current-owner
       (make-scope-resource
        (lambda ()
          (when (eq (gethash tool-id (%tool-executor-handlers executor)) function)
            (remhash tool-id (%tool-executor-handlers executor))
            (setf (%tool-executor-order executor)
                  (remove tool-id (%tool-executor-order executor) :test #'eq))))
        :description (format nil "tool handler ~S" tool-id))))
    function))

(defun tool-executor-find (executor tool-id)
  "Return the handler function for TOOL-ID in EXECUTOR, or NIL."
  (check-type executor tool-executor)
  (gethash tool-id (%tool-executor-handlers executor)))

(defun tool-executor-unregister (executor tool-id)
  "Remove TOOL-ID's handler from EXECUTOR.

Return true when a handler was removed, NIL otherwise."
  (check-type executor tool-executor)
  (when (nth-value 1 (gethash tool-id (%tool-executor-handlers executor)))
    (remhash tool-id (%tool-executor-handlers executor))
    (setf (%tool-executor-order executor)
          (remove tool-id (%tool-executor-order executor) :test #'eq))
    t))

(defun tool-executor-ids (executor)
  "Return EXECUTOR's tool ids in registration order."
  (check-type executor tool-executor)
  (copy-list (%tool-executor-order executor)))

(defun tool-executor-register-permission (executor permission)
  "Register permission declaration PERMISSION in EXECUTOR and return it.

Signals DUPLICATE-TOOL-PERMISSION when the tool id already has a declaration.
When a resource owner is active, a reversible removal resource is attached to it."
  (check-type executor tool-executor)
  (check-type permission tool-permission)
  (let ((tool-id (tool-permission-tool-id permission)))
    (when (nth-value 1 (gethash tool-id (%tool-executor-permissions executor)))
      (error 'duplicate-tool-permission :tool-id tool-id))
    (setf (gethash tool-id (%tool-executor-permissions executor)) permission)
    (setf (%tool-executor-permission-order executor)
          (append (%tool-executor-permission-order executor) (list tool-id)))
    (when (current-resource-owner)
      (own-resource-in-current-owner
       (make-scope-resource
        (lambda ()
          (when (eq (gethash tool-id (%tool-executor-permissions executor))
                    permission)
            (remhash tool-id (%tool-executor-permissions executor))
            (setf (%tool-executor-permission-order executor)
                  (remove tool-id (%tool-executor-permission-order executor)
                          :test #'eq))))
        :description (format nil "tool permission ~S" tool-id))))
    permission))

(defun tool-executor-find-permission (executor tool-id)
  "Return the permission declaration for TOOL-ID in EXECUTOR, or NIL."
  (check-type executor tool-executor)
  (gethash tool-id (%tool-executor-permissions executor)))

(defun tool-executor-remove-permission (executor tool-id)
  "Remove TOOL-ID's permission declaration from EXECUTOR.

Return true when a declaration was removed, NIL otherwise."
  (check-type executor tool-executor)
  (when (nth-value 1 (gethash tool-id (%tool-executor-permissions executor)))
    (remhash tool-id (%tool-executor-permissions executor))
    (setf (%tool-executor-permission-order executor)
          (remove tool-id (%tool-executor-permission-order executor) :test #'eq))
    t))

(defun tool-executor-permissions (executor)
  "Return EXECUTOR's permission declarations in registration order."
  (check-type executor tool-executor)
  (mapcar (lambda (tool-id)
            (gethash tool-id (%tool-executor-permissions executor)))
          (copy-list (%tool-executor-permission-order executor))))

(defun tool-executor-event-bus (executor)
  "Return EXECUTOR's kernel event bus used for interception chains, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-event-bus executor))

(defun tool-executor-effect-pipeline (executor)
  "Return EXECUTOR's controlled effect pipeline, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-effect-pipeline executor))

(defun tool-executor-approval-hook (executor)
  "Return EXECUTOR's approval hook object, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-approval-hook executor))

(defun tool-executor-set-approval-hook (executor approval-hook)
  "Set EXECUTOR's approval hook and return the normalized hook (or NIL).

Standalone/embedding helper only. Runtime, plugin, and control-host paths must
publish a scoped :TOOL-APPROVAL-PROVIDER service or context provider override
instead of mutating a shared executor; the All-Plugin compliance guard rejects
runtime calls to this mutator."
  (check-type executor tool-executor)
  (setf (%tool-executor-approval-hook executor)
        (%normalize-approval-hook approval-hook)))

(defun tool-executor-question-hook (executor)
  "Return EXECUTOR's question hook object, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-question-hook executor))

(defun tool-executor-set-question-hook (executor question-hook)
  "Set EXECUTOR's question hook and return the normalized hook (or NIL).

Standalone/embedding helper only. Runtime, plugin, and control-host paths must
publish a scoped :QUESTION-PROVIDER service or context provider override
instead of mutating a shared executor; the All-Plugin compliance guard rejects
runtime calls to this mutator."
  (check-type executor tool-executor)
  (setf (%tool-executor-question-hook executor)
        (%normalize-question-hook question-hook)))

(defun tool-executor-pre-execute-hooks (executor)
  "Return EXECUTOR's pre-execute waterfall hooks in order."
  (check-type executor tool-executor)
  (copy-list (%tool-executor-pre-execute-hooks executor)))

(defun tool-executor-guards (executor)
  "Return EXECUTOR's monotonic deny-only guards in order."
  (check-type executor tool-executor)
  (copy-list (%tool-executor-guards executor)))

(defun tool-executor-approval-policy (executor)
  "Return EXECUTOR's approval policy (:ASK or :NEVER)."
  (check-type executor tool-executor)
  (%tool-executor-approval-policy executor))

(defun tool-executor-sandbox-policy (executor)
  "Return EXECUTOR's sandbox policy, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-sandbox-policy executor))

(defun tool-executor-sandbox-backend (executor)
  "Return EXECUTOR's sandbox backend, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-sandbox-backend executor))

(defun tool-executor-security-manager (executor)
  "Return EXECUTOR's security manager."
  (check-type executor tool-executor)
  (%tool-executor-security-manager executor))

(defun tool-executor-set-security-manager (executor security-manager)
  "Set EXECUTOR's security manager and return it."
  (check-type executor tool-executor)
  (check-type security-manager security-manager)
  (setf (%tool-executor-security-manager executor) security-manager))

(defun tool-executor-execution-service (executor)
  "Return EXECUTOR's execution service, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-execution-service executor))

(defun tool-executor-set-execution-service (executor execution-service)
  "Set EXECUTOR's execution service (NIL or an EXECUTION-SERVICE) and return it."
  (check-type executor tool-executor)
  (unless (or (null execution-service) (typep execution-service 'execution-service))
    (error 'invalid-tool-pipeline
           :reason (format nil "Execution service must be NIL or an EXECUTION-SERVICE, got ~S."
                           execution-service)))
  (setf (%tool-executor-execution-service executor) execution-service))

(defun tool-executor-timeout (executor)
  "Return EXECUTOR's execution timeout, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-timeout executor))

(defun tool-executor-max-attempts (executor)
  "Return EXECUTOR's maximum handler attempts."
  (check-type executor tool-executor)
  (%tool-executor-max-attempts executor))

(defun tool-executor-retry-p (executor)
  "Return EXECUTOR's retry predicate, or NIL."
  (check-type executor tool-executor)
  (%tool-executor-retry-p executor))

(defun tool-executor-set-pre-execute-hooks (executor hooks)
  "Replace EXECUTOR's pre-execute hooks and return the normalized list."
  (check-type executor tool-executor)
  (setf (%tool-executor-pre-execute-hooks executor)
        (%normalize-pipeline-callback-list hooks "Pre-execute hooks")))

(defun tool-executor-set-guards (executor guards)
  "Replace EXECUTOR's guards and return the normalized list."
  (check-type executor tool-executor)
  (setf (%tool-executor-guards executor)
        (%normalize-pipeline-callback-list guards "Guards")))

(defun tool-executor-set-approval-policy (executor policy)
  "Set EXECUTOR's approval policy (:ASK or :NEVER) and return it."
  (check-type executor tool-executor)
  (unless (member policy '(:ask :never) :test #'eq)
    (error 'invalid-tool-pipeline
           :reason (format nil "Approval policy must be :ASK or :NEVER, got ~S." policy)))
  (setf (%tool-executor-approval-policy executor) policy))

(defun tool-executor-set-sandbox (executor policy backend)
  "Set EXECUTOR's sandbox POLICY and BACKEND and return the backend."
  (check-type executor tool-executor)
  (unless (or (null policy) (typep policy 'sandbox-policy))
    (error 'invalid-sandbox-policy
           :reason (format nil "Sandbox policy must be NIL or a SANDBOX-POLICY, got ~S."
                           policy)))
  (let ((normalized-backend (%normalize-sandbox-backend backend)))
    (when (and policy (null normalized-backend))
      (setf normalized-backend (make-platform-sandbox-backend)))
    (setf (%tool-executor-sandbox-policy executor) policy
          (%tool-executor-sandbox-backend executor) normalized-backend)))

(defun tool-executor-reset-metrics (executor)
  "Reset EXECUTOR's execution metrics and return EXECUTOR."
  (check-type executor tool-executor)
  (setf (%tool-executor-execution-count executor) 0
        (%tool-executor-success-count executor) 0
        (%tool-executor-error-count executor) 0
        (%tool-executor-denied-count executor) 0
        (%tool-executor-cancelled-count executor) 0
        (%tool-executor-timeout-count executor) 0
        (%tool-executor-unknown-count executor) 0
        (%tool-executor-retry-count executor) 0)
  executor)

(defun tool-executor-metrics (executor)
  "Return EXECUTOR's deterministic execution metrics plist."
  (check-type executor tool-executor)
  (list :executions (%tool-executor-execution-count executor)
        :successes (%tool-executor-success-count executor)
        :errors (%tool-executor-error-count executor)
        :denials (%tool-executor-denied-count executor)
        :cancellations (%tool-executor-cancelled-count executor)
        :timeouts (%tool-executor-timeout-count executor)
        :unknown-outcomes (%tool-executor-unknown-count executor)
        :retries (%tool-executor-retry-count executor)))

(defun %tool-executor-record-metric (executor metric)
  (check-type executor tool-executor)
  (case metric
    (:execution (incf (%tool-executor-execution-count executor)))
    (:success (incf (%tool-executor-success-count executor)))
    (:error (incf (%tool-executor-error-count executor)))
    (:denied (incf (%tool-executor-denied-count executor)))
    (:cancelled (incf (%tool-executor-cancelled-count executor)))
    (:timeout (incf (%tool-executor-timeout-count executor)))
    (:unknown (incf (%tool-executor-unknown-count executor)))
    (:retry (incf (%tool-executor-retry-count executor)))
    (otherwise
     (error 'invalid-tool-pipeline
            :reason (format nil "Unknown executor metric ~S." metric))))
  nil)

(defgeneric tool-executor-execute (executor tool-call &key context)
  (:documentation "Execute TOOL-CALL through the guarded executor with CONTEXT."))

(defmethod tool-executor-execute ((executor tool-executor) tool-call
                                 &key context)
  (execute-tool-call
   executor tool-call
   (if (typep context 'tool-execution-context)
       context
       (make-tool-execution-context :context context))))
