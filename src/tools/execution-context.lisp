(in-package #:ailh-tools)

(defgeneric tool-cancellation-requested-p (token)
  (:documentation "Return true when TOKEN requests cooperative tool cancellation.

NIL means not cancelled. A function token is called with no arguments. Agent
cancellation tokens specialize this generic in the agent system."))

(defmethod tool-cancellation-requested-p ((token null))
  (declare (ignore token))
  nil)

(defmethod tool-cancellation-requested-p ((token function))
  (funcall token))

(defclass tool-execution-context ()
  ((context :initarg :context
            :initform nil
            :reader tool-execution-context-context)
   (scope :initarg :scope
          :initform nil
          :reader tool-execution-context-scope)
   (definition :initarg :definition
               :initform nil
               :reader tool-execution-context-definition)
   (permission :initarg :permission
               :initform nil
               :reader tool-execution-context-permission)
   (observer :initarg :observer
             :initform nil
             :reader tool-execution-context-observer)
   (sandbox-policy :initarg :sandbox-policy
                   :initform nil
                   :reader tool-execution-context-sandbox-policy)
   (sandbox-backend :initarg :sandbox-backend
                    :initform nil
                    :reader tool-execution-context-sandbox-backend)
   (sandbox-enforcement :initarg :sandbox-enforcement
                        :initform nil
                        :reader tool-execution-context-sandbox-enforcement)
   (cancellation-token :initarg :cancellation-token
                       :initform nil
                       :reader tool-execution-context-cancellation-token)
   (question-hook :initarg :question-hook
                  :initform nil
                  :reader tool-execution-context-question-hook)
   (timeout :initarg :timeout
            :initform nil
            :reader tool-execution-context-timeout)
   (agent :initarg :agent
          :initform nil
          :reader tool-execution-context-agent)
   (security-manager :initarg :security-manager
                     :initform nil
                     :reader tool-execution-context-security-manager)
   (security-decision :initarg :security-decision
                      :initform nil
                      :reader tool-execution-context-security-decision)
   (execution-service :initarg :execution-service
                      :initform nil
                      :reader tool-execution-context-execution-service))
  (:documentation "Per-call execution context passed to tool handlers.

CONTEXT is an optional kernel context (for services and diagnostics).
DEFINITION is the registered TOOL-DEFINITION used to validate arguments.
PERMISSION is the active permission declaration bound by the executor for the
duration of the call; boundary helpers read it to authorize capabilities.
OBSERVER, when non-NIL, is called with event plists for permission, guard,
sandbox, approval, and side-effect intent audit events.
SANDBOX-POLICY, SANDBOX-BACKEND, and SANDBOX-ENFORCEMENT describe the active
sandbox for the call. CANCELLATION-TOKEN and TIMEOUT bound cooperative
execution and process wrappers."))

(defmethod initialize-instance :after ((execution-context tool-execution-context) &key)
  (let ((context (tool-execution-context-context execution-context))
        (scope (tool-execution-context-scope execution-context))
        (definition (tool-execution-context-definition execution-context))
        (permission (tool-execution-context-permission execution-context))
        (observer (tool-execution-context-observer execution-context))
        (timeout (tool-execution-context-timeout execution-context))
        (security-manager (tool-execution-context-security-manager execution-context))
        (security-decision (tool-execution-context-security-decision execution-context))
        (execution-service (tool-execution-context-execution-service execution-context)))
    (check-type context (or null context))
    (check-type scope (or null scope))
    (check-type definition (or null tool-definition))
    (check-type permission (or null tool-permission))
    (check-type observer (or null function))
    (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
      (error 'invalid-tool-pipeline
             :reason (format nil "Execution timeout must be NIL or a positive real, got ~S."
                             timeout)))
    (unless (or (null security-manager) (typep security-manager 'security-manager))
      (error 'invalid-tool-pipeline
             :reason (format nil "Execution security manager must be NIL or a SECURITY-MANAGER, got ~S."
                             security-manager)))
    (unless (or (null security-decision) (typep security-decision 'policy-decision))
      (error 'invalid-tool-pipeline
             :reason (format nil "Execution security decision must be NIL or a POLICY-DECISION, got ~S."
                             security-decision)))
    (unless (or (null execution-service) (typep execution-service 'execution-service))
      (error 'invalid-tool-pipeline
             :reason (format nil "Execution service must be NIL or an EXECUTION-SERVICE, got ~S."
                             execution-service)))))

(defun make-tool-execution-context (&key context scope definition permission observer
                                         sandbox-policy sandbox-backend
                                         sandbox-enforcement cancellation-token
                                         question-hook timeout agent
                                         security-manager security-decision
                                         execution-service)
  "Create a TOOL-EXECUTION-CONTEXT."
  (make-instance 'tool-execution-context
                 :context context
                 :scope scope
                 :definition definition
                 :permission permission
                 :observer observer
                 :sandbox-policy sandbox-policy
                 :sandbox-backend sandbox-backend
                 :sandbox-enforcement sandbox-enforcement
                 :cancellation-token cancellation-token
                 :question-hook question-hook
                 :timeout timeout
                 :agent agent
                 :security-manager security-manager
                 :security-decision security-decision
                 :execution-service execution-service))

(defun tool-execution-cancelled-p (execution-context)
  "Return true when EXECUTION-CONTEXT's cancellation token requests cancellation."
  (check-type execution-context tool-execution-context)
  (let ((token (tool-execution-context-cancellation-token execution-context)))
    (and token
         (handler-case
             (not (null (tool-cancellation-requested-p token)))
           (error () t)))))

;;; Execution context protocol methods

(defmethod ailh-execution-core:execution-context-context ((context tool-execution-context))
  (tool-execution-context-context context))

(defmethod ailh-execution-core:execution-context-scope ((context tool-execution-context))
  (tool-execution-context-scope context))

(defmethod ailh-execution-core:execution-context-timeout ((context tool-execution-context))
  (tool-execution-context-timeout context))

(defmethod ailh-execution-core:execution-context-cancellation-token
    ((context tool-execution-context))
  (tool-execution-context-cancellation-token context))

(defmethod ailh-execution-core:execution-context-agent ((context tool-execution-context))
  (tool-execution-context-agent context))

(defmethod ailh-execution-core:execution-context-definition
    ((context tool-execution-context))
  (tool-execution-context-definition context))

(defmethod ailh-execution-core:execution-context-permission
    ((context tool-execution-context))
  (tool-execution-context-permission context))

(defmethod ailh-execution-core:execution-context-sandbox-policy
    ((context tool-execution-context))
  (tool-execution-context-sandbox-policy context))

(defmethod ailh-execution-core:execution-context-sandbox-backend
    ((context tool-execution-context))
  (tool-execution-context-sandbox-backend context))

(defmethod ailh-execution-core:execution-context-security-manager
    ((context tool-execution-context))
  (tool-execution-context-security-manager context))

(defmethod ailh-execution-core:execution-context-security-decision
    ((context tool-execution-context))
  (tool-execution-context-security-decision context))

(defmethod ailh-execution-core:execution-context-execution-service
    ((context tool-execution-context))
  (tool-execution-context-execution-service context))

(defmethod ailh-execution-core:execution-context-tool-id
    ((context tool-execution-context))
  (or (let ((permission (tool-execution-context-permission context)))
        (and permission (tool-permission-tool-id permission)))
      (let ((definition (tool-execution-context-definition context)))
        (and definition (tool-definition-id definition)))))

(defmethod ailh-execution-core:execution-context-cancellation-requested-p
    ((context tool-execution-context))
  (tool-execution-cancelled-p context))
