(in-package #:lisp-harness.agent)

(defclass <agent> ()
  ((context :initarg :context
            :initform nil
            :reader agent-context)
   (provider-id :initarg :provider-id
                :initform nil
                :reader agent-provider-id)
   (model :initarg :model
          :initform nil
          :reader agent-model)
   (conversation :initarg :conversation
                 :initform nil
                 :reader agent-conversation)
   (tool-registry :initarg :tool-registry
                  :initform nil
                  :reader agent-tool-registry)
   (tool-executor :initarg :tool-executor
                  :initform nil
                  :reader agent-tool-executor)
   (trace :initarg :trace
          :initform nil
          :reader agent-trace)
   (max-turns :initarg :max-turns
              :initform 8
              :reader agent-max-turns)
   (temperature :initarg :temperature
                :initform nil
                :reader agent-temperature)
   (max-tokens :initarg :max-tokens
               :initform nil
               :reader agent-max-tokens)
   (retry-policy :initarg :retry-policy
                 :initform nil
                 :reader agent-retry-policy)
   (timeout :initarg :timeout
            :initform nil
            :reader agent-timeout)
   (running-p :initform nil
              :accessor %agent-running-p))
  (:documentation "Agent state and configuration for a bounded tool-calling loop."))

(defmethod initialize-instance :after ((agent <agent>) &key)
  (flet ((invalid (reason)
           (error 'invalid-agent-configuration :reason reason)))
    (let ((context (agent-context agent))
          (provider-id (agent-provider-id agent))
          (model (agent-model agent))
          (conversation (agent-conversation agent))
          (tool-registry (agent-tool-registry agent))
          (tool-executor (agent-tool-executor agent))
          (trace (agent-trace agent))
          (max-turns (agent-max-turns agent))
          (temperature (agent-temperature agent))
          (max-tokens (agent-max-tokens agent))
          (retry-policy (agent-retry-policy agent))
          (timeout (agent-timeout agent)))
      (unless (typep context '<context>)
        (invalid (format nil "Context must be a <CONTEXT>, got ~S." context)))
      (unless (and provider-id (symbolp provider-id))
        (invalid (format nil "Provider id must be a non-nil symbol, got ~S." provider-id)))
      (unless (and (stringp model) (plusp (length model)))
        (invalid (format nil "Model must be a non-empty string, got ~S." model)))
      (unless (typep conversation '<conversation>)
        (invalid (format nil "Conversation must be a <CONVERSATION>, got ~S." conversation)))
      (unless (typep tool-registry '<tool-registry>)
        (invalid (format nil "Tool registry must be a <TOOL-REGISTRY>, got ~S." tool-registry)))
      (unless (typep tool-executor '<tool-executor>)
        (invalid (format nil "Tool executor must be a <TOOL-EXECUTOR>, got ~S." tool-executor)))
      (unless (typep trace '<agent-trace>)
        (invalid (format nil "Trace must be an <AGENT-TRACE>, got ~S." trace)))
      (unless (and (integerp max-turns) (plusp max-turns))
        (invalid (format nil "Max turns must be a positive integer, got ~S." max-turns)))
      (unless (or (null temperature)
                  (and (realp temperature) (>= temperature 0)))
        (invalid (format nil "Temperature must be NIL or a non-negative real, got ~S."
                         temperature)))
      (unless (or (null max-tokens)
                  (and (integerp max-tokens) (plusp max-tokens)))
        (invalid (format nil "Max tokens must be NIL or a positive integer, got ~S."
                         max-tokens)))
      (unless (typep retry-policy '<retry-policy>)
        (invalid (format nil "Retry policy must be a <RETRY-POLICY>, got ~S." retry-policy)))
      (unless (or (null timeout)
                  (and (realp timeout) (plusp timeout)))
        (invalid (format nil "Timeout must be NIL or a positive real, got ~S." timeout))))))

(defun make-agent (&key context provider-id model conversation system-prompt
                        (tool-registry (make-tool-registry))
                        (tool-executor (make-tool-executor))
                        (max-turns 8) temperature max-tokens
                        (retry-policy (make-retry-policy)) timeout)
  "Create and validate an <AGENT>.

CONTEXT and PROVIDER-ID resolve the LLM provider at run time. When CONVERSATION
is NIL a new <CONVERSATION> is created, optionally seeded with SYSTEM-PROMPT.
Supplying both CONVERSATION and SYSTEM-PROMPT signals
INVALID-AGENT-CONFIGURATION."
  (when (and conversation system-prompt)
    (error 'invalid-agent-configuration
           :reason "Specify either :CONVERSATION or :SYSTEM-PROMPT, not both."))
  (make-instance '<agent>
                 :context context
                 :provider-id provider-id
                 :model model
                 :conversation (or conversation
                                   (make-conversation :system-prompt system-prompt))
                 :tool-registry tool-registry
                 :tool-executor tool-executor
                 :trace (make-agent-trace)
                 :max-turns max-turns
                 :temperature temperature
                 :max-tokens max-tokens
                 :retry-policy retry-policy
                 :timeout timeout))

(defun agent-running-p (agent)
  "Return true when AGENT is currently executing RUN-AGENT."
  (check-type agent <agent>)
  (%agent-running-p agent))

(defclass <agent-run-result> ()
  ((final-message :initarg :final-message
                  :initform nil
                  :reader agent-run-result-final-message)
   (stop-reason :initarg :stop-reason
                :reader agent-run-result-stop-reason)
   (turns :initarg :turns
          :reader agent-run-result-turns)
   (last-response :initarg :last-response
                  :initform nil
                  :reader agent-run-result-last-response))
  (:documentation "Result of RUN-AGENT: final message, stop reason, turns, and last response."))
