(in-package #:lisp-harness.tools)

(defgeneric tool-cancellation-requested-p (token)
  (:documentation "Return true when TOKEN requests cooperative tool cancellation.

NIL means not cancelled. A function token is called with no arguments. Agent
cancellation tokens specialize this generic in the agent system."))

(defmethod tool-cancellation-requested-p ((token null))
  (declare (ignore token))
  nil)

(defmethod tool-cancellation-requested-p ((token function))
  (funcall token))

(defclass <tool-execution-context> ()
  ((context :initarg :context
            :initform nil
            :reader tool-execution-context-context)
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
          :reader tool-execution-context-agent))
  (:documentation "Per-call execution context passed to tool handlers.

CONTEXT is an optional kernel context (for services and diagnostics).
DEFINITION is the registered <TOOL-DEFINITION> used to validate arguments.
PERMISSION is the active permission declaration bound by the executor for the
duration of the call; boundary helpers read it to authorize capabilities.
OBSERVER, when non-NIL, is called with event plists for permission, guard,
sandbox, approval, and side-effect intent audit events.
SANDBOX-POLICY, SANDBOX-BACKEND, and SANDBOX-ENFORCEMENT describe the active
sandbox for the call. CANCELLATION-TOKEN and TIMEOUT bound cooperative
execution and process wrappers."))

(defmethod initialize-instance :after ((execution-context <tool-execution-context>) &key)
  (let ((context (tool-execution-context-context execution-context))
        (definition (tool-execution-context-definition execution-context))
        (permission (tool-execution-context-permission execution-context))
        (observer (tool-execution-context-observer execution-context))
        (timeout (tool-execution-context-timeout execution-context)))
    (check-type context (or null <context>))
    (check-type definition (or null <tool-definition>))
    (check-type permission (or null <tool-permission>))
    (check-type observer (or null function))
    (unless (or (null timeout) (and (realp timeout) (plusp timeout)))
      (error 'invalid-tool-pipeline
             :reason (format nil "Execution timeout must be NIL or a positive real, got ~S."
                             timeout)))))

(defun make-tool-execution-context (&key context definition permission observer
                                         sandbox-policy sandbox-backend
                                         sandbox-enforcement cancellation-token
                                         question-hook timeout agent)
  "Create a <TOOL-EXECUTION-CONTEXT>."
  (make-instance '<tool-execution-context>
                 :context context
                 :definition definition
                 :permission permission
                 :observer observer
                 :sandbox-policy sandbox-policy
                 :sandbox-backend sandbox-backend
                 :sandbox-enforcement sandbox-enforcement
                 :cancellation-token cancellation-token
                 :question-hook question-hook
                 :timeout timeout
                 :agent agent))

(defun tool-execution-cancelled-p (execution-context)
  "Return true when EXECUTION-CONTEXT's cancellation token requests cancellation."
  (check-type execution-context <tool-execution-context>)
  (let ((token (tool-execution-context-cancellation-token execution-context)))
    (and token
         (handler-case
             (not (null (tool-cancellation-requested-p token)))
           (error () t)))))
