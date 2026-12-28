(in-package #:ailh-agent-runtime)

(defclass agent ()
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
   (scope :initarg :scope
          :initform nil
          :reader agent-scope)
   (owns-scope-p :initarg :owns-scope-p
                 :initform nil
                 :reader agent-owns-scope-p)
   (owns-context-p :initarg :owns-context-p
                   :initform nil
                   :reader agent-owns-context-p)
   (disposed-p :initform nil
               :accessor %agent-disposed-p)
   (dispose-lock :initform (make-lock :name "agent-dispose")
                 :reader %agent-dispose-lock)
   (tool-registry :initarg :tool-registry
                  :initform nil
                  :reader agent-tool-registry)
   (tool-executor :initarg :tool-executor
                  :initform nil
                  :reader agent-tool-executor)
   (trace :initarg :trace
          :initform nil
          :reader agent-trace)
   (event-log :initarg :event-log
              :initform nil
              :reader agent-event-log)
   (inbox :initarg :inbox
          :initform nil
          :reader agent-inbox)
   (hooks :initarg :hooks
          :initform nil
          :reader agent-hooks)
   (streaming-p :initarg :streaming-p
                :initform nil
                :reader agent-streaming-p)
   (sleep-function :initarg :sleep-function
                   :initform #'sleep
                   :reader agent-sleep-function)
   (checkpoint-function :initarg :checkpoint-function
                        :initform nil
                        :reader agent-checkpoint-function)
   (pause-check :initarg :pause-check
                :initform nil
                :reader agent-pause-check)
   (context-controller :initarg :context-controller
                       :initform nil
                       :reader agent-context-controller)
   (max-context-recoveries :initarg :max-context-recoveries
                           :initform 2
                           :reader agent-max-context-recoveries)
   (parallel-tool-execution-p :initarg :parallel-tool-execution-p
                              :initform t
                              :reader agent-parallel-tool-execution-p)
   (cancellation-token :initarg :cancellation-token
                       :initform nil
                       :reader %agent-cancellation-token-slot)
   (last-run-state :initform nil
                   :accessor agent-last-run-state)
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

(defmethod initialize-instance :after ((agent agent) &key)
  (flet ((invalid (reason)
           (error 'invalid-agent-configuration :reason reason)))
    (let ((context (agent-context agent))
          (provider-id (agent-provider-id agent))
          (model (agent-model agent))
          (conversation (agent-conversation agent))
          (scope (agent-scope agent))
          (owns-scope-p (agent-owns-scope-p agent))
          (owns-context-p (agent-owns-context-p agent))
          (tool-registry (agent-tool-registry agent))
          (tool-executor (agent-tool-executor agent))
          (trace (agent-trace agent))
          (event-log (agent-event-log agent))
          (inbox (agent-inbox agent))
          (hooks (agent-hooks agent))
          (streaming-p (agent-streaming-p agent))
          (sleep-function (agent-sleep-function agent))
          (checkpoint-function (agent-checkpoint-function agent))
          (pause-check (agent-pause-check agent))
          (context-controller (agent-context-controller agent))
          (max-context-recoveries (agent-max-context-recoveries agent))
          (parallel-tool-execution-p (agent-parallel-tool-execution-p agent))
          (cancellation-token (%agent-cancellation-token-slot agent))
          (max-turns (agent-max-turns agent))
          (temperature (agent-temperature agent))
          (max-tokens (agent-max-tokens agent))
          (retry-policy (agent-retry-policy agent))
          (timeout (agent-timeout agent)))
      (unless (typep context 'context)
        (invalid (format nil "Context must be a CONTEXT, got ~S." context)))
      (unless (and provider-id (symbolp provider-id))
        (invalid (format nil "Provider id must be a non-nil symbol, got ~S." provider-id)))
      (unless (and (stringp model) (plusp (length model)))
        (invalid (format nil "Model must be a non-empty string, got ~S." model)))
      (unless (typep conversation 'conversation)
        (invalid (format nil "Conversation must be a CONVERSATION, got ~S." conversation)))
      (when scope
        (unless (and (typep scope 'scope) (not (scope-disposed-p scope)))
          (invalid (format nil "Scope must be a live SCOPE, got ~S." scope))))
      (unless (member owns-scope-p '(t nil))
        (invalid (format nil "Owns-scope flag must be T or NIL, got ~S." owns-scope-p)))
      (unless (member owns-context-p '(t nil))
        (invalid (format nil "Owns-context flag must be T or NIL, got ~S." owns-context-p)))
      (unless (typep tool-registry 'tool-registry)
        (invalid (format nil "Tool registry must be a TOOL-REGISTRY, got ~S." tool-registry)))
      (unless (typep tool-executor 'tool-executor)
        (invalid (format nil "Tool executor must be a TOOL-EXECUTOR, got ~S." tool-executor)))
      (unless (typep trace 'agent-trace-log)
        (invalid (format nil "Trace must be an AGENT-TRACE-LOG, got ~S." trace)))
      (unless (typep event-log 'session-log)
        (invalid (format nil "Event log must be a SESSION-LOG, got ~S." event-log)))
      (unless (typep inbox 'agent-inbox-queue)
        (invalid (format nil "Inbox must be an AGENT-INBOX-QUEUE, got ~S." inbox)))
      (unless (typep hooks 'agent-hook-set)
        (invalid (format nil "Hooks must be an AGENT-HOOK-SET, got ~S." hooks)))
      (unless (member streaming-p '(t nil))
        (invalid (format nil "Streaming flag must be T or NIL, got ~S." streaming-p)))
      (unless (functionp sleep-function)
        (invalid (format nil "Sleep function must be a function, got ~S." sleep-function)))
      (unless (or (null checkpoint-function)
                  (functionp checkpoint-function))
        (invalid (format nil "Checkpoint function must be NIL or a function, got ~S."
                         checkpoint-function)))
      (unless (or (null pause-check) (functionp pause-check))
        (invalid (format nil "Pause check must be NIL or a function, got ~S."
                         pause-check)))
      (unless (or (null context-controller)
                  (typep context-controller 'context-controller))
        (invalid (format nil "Context controller must be NIL or an CONTEXT-CONTROLLER, got ~S."
                         context-controller)))
      (unless (and (integerp max-context-recoveries)
                   (>= max-context-recoveries 0))
        (invalid (format nil "Max context recoveries must be a non-negative integer, got ~S."
                         max-context-recoveries)))
      (unless (member parallel-tool-execution-p '(t nil))
        (invalid (format nil "Parallel tool execution flag must be T or NIL, got ~S."
                         parallel-tool-execution-p)))
      (unless (typep cancellation-token 'cancellation-token)
        (invalid (format nil "Cancellation token must be a CANCELLATION-TOKEN, got ~S."
                         cancellation-token)))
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
      (unless (typep retry-policy 'retry-policy)
        (invalid (format nil "Retry policy must be a RETRY-POLICY, got ~S." retry-policy)))
      (unless (or (null timeout)
                  (and (realp timeout) (plusp timeout)))
        (invalid (format nil "Timeout must be NIL or a positive real, got ~S." timeout))))))

(defun %data-equal-p (left right)
  (cond
    ((and (stringp left) (stringp right)) (string= left right))
    ((and (numberp left) (numberp right)) (= left right))
    ((and (consp left) (consp right))
     (and (%data-equal-p (car left) (car right))
          (%data-equal-p (cdr left) (cdr right))))
    (t (equal left right))))

(defun %tool-calls-equivalent-p (left right)
  (and (= (length left) (length right))
       (every (lambda (first second)
                (and (string= (tool-call-id first) (tool-call-id second))
                     (eq (tool-call-name first) (tool-call-name second))
                     (%data-equal-p (tool-call-arguments first)
                                    (tool-call-arguments second))))
              left right)))

(defun %messages-equivalent-p (left right)
  (and (= (length left) (length right))
       (every (lambda (first second)
                (and (eq (message-role first) (message-role second))
                     (string= (message-content first) (message-content second))
                     (%tool-calls-equivalent-p (message-tool-calls first)
                                               (message-tool-calls second))
                     (equal (message-tool-call-id first) (message-tool-call-id second))
                     (eq (message-tool-name first) (message-tool-name second))))
              left right)))

(defun make-agent (&key context provider-id model conversation system-prompt
                        scope owns-scope-p owns-context-p
                        tool-registry
                        tool-executor
                        event-log
                        (inbox (make-agent-inbox))
                        (hooks (make-agent-hooks))
                        (streaming-p nil)
                        (sleep-function #'sleep)
                        checkpoint-function
                        pause-check
                        context-controller
                        (max-context-recoveries 2)
                        (parallel-tool-execution-p t)
                        cancellation-token
                        (max-turns 24) temperature max-tokens
                        (retry-policy (make-retry-policy)) timeout)
  "Create and validate an AGENT.

CONTEXT and PROVIDER-ID resolve the LLM provider at run time. TOOL-REGISTRY and
TOOL-EXECUTOR are required injected collaborators. When CONVERSATION is NIL a
new CONVERSATION is created, optionally seeded with SYSTEM-PROMPT. Supplying
both CONVERSATION and SYSTEM-PROMPT signals INVALID-AGENT-CONFIGURATION.

EVENT-LOG, when supplied, resumes an existing append-only event log. A fresh
conversation is attached to the log and its messages are derived from events;
an existing non-empty conversation must match the log's derived messages.
INBOX, HOOKS, STREAMING-P, SLEEP-FUNCTION, CHECKPOINT-FUNCTION, and
CANCELLATION-TOKEN configure runtime controls. CHECKPOINT-FUNCTION, when
non-NIL, is called with checkpoint info plists before model requests and tool
side effects. CONTEXT-CONTROLLER, when non-NIL, is an
CONTEXT-CONTROLLER consulted before model requests, after model
responses, for context-overflow recovery, and before logging tool outputs.
MAX-CONTEXT-RECOVERIES bounds context-overflow recovery retries per run.
PARALLEL-TOOL-EXECUTION-P schedules consecutive :PARALLEL-SAFE tool calls
concurrently while keeping deterministic event/result order; :EXCLUSIVE tools
always run sequentially."
  (when (and conversation system-prompt)
    (error 'invalid-agent-configuration
           :reason "Specify either :CONVERSATION or :SYSTEM-PROMPT, not both."))
  (when scope
    (unless (and (typep scope 'scope) (not (scope-disposed-p scope)))
      (error 'invalid-agent-configuration
             :reason (format nil "Scope must be a live SCOPE, got ~S." scope))))
  (let* ((log (or event-log (make-session-log)))
         (effective-conversation
           (or conversation (make-conversation :system-prompt system-prompt)))
         (conversation-messages (conversation-messages effective-conversation))
         (log-messages (session-log-model-messages log)))
    (cond
      ((zerop (session-log-length log))
       (dolist (message conversation-messages)
         (session-log-append log
                             (make-message-event :message message
                                                 :delivery :normal))))
      ((and conversation-messages
            (not (%messages-equivalent-p conversation-messages log-messages)))
       (error 'invalid-agent-configuration
              :reason "Conversation messages do not match the supplied event log.")))
    (%attach-conversation-log effective-conversation log)
    (make-instance 'agent
                   :context context
                   :provider-id provider-id
                   :model model
                   :conversation effective-conversation
                   :scope scope
                   :owns-scope-p owns-scope-p
                   :owns-context-p owns-context-p
                   :tool-registry tool-registry
                   :tool-executor tool-executor
                   :trace (make-agent-trace :event-log log)
                   :event-log log
                   :inbox inbox
                   :hooks hooks
                   :streaming-p streaming-p
                   :sleep-function sleep-function
                   :checkpoint-function checkpoint-function
                   :pause-check pause-check
                   :context-controller context-controller
                   :max-context-recoveries max-context-recoveries
                   :parallel-tool-execution-p parallel-tool-execution-p
                   :cancellation-token (or cancellation-token
                                           (make-cancellation-token))
                   :max-turns max-turns
                   :temperature temperature
                   :max-tokens max-tokens
                   :retry-policy retry-policy
                   :timeout timeout)))

(defun agent-attach-scope (agent scope &key (owns-scope-p t))
  "Attach SCOPE to AGENT when it has no scope yet and return AGENT.

OWN-SCOPE-P controls whether DISPOSE-AGENT disposes the attached scope.
This is used by host/control composition to attach per-agent service registry
overlays without replacing the agent context."
  (check-type agent agent)
  (check-type scope scope)
  (unless (member owns-scope-p '(t nil) :test #'eq)
    (error 'invalid-agent-configuration
           :reason (format nil "Owns-scope flag must be T or NIL, got ~S."
                           owns-scope-p)))
  (when (scope-disposed-p scope)
    (error 'invalid-agent-configuration
           :reason "Cannot attach a disposed scope to an agent."))
  (when (or (agent-scope agent) (agent-owns-scope-p agent))
    (error 'invalid-agent-configuration
           :reason "Agent already has an attached scope."))
  (setf (slot-value agent 'scope) scope
        (slot-value agent 'owns-scope-p) owns-scope-p)
  agent)

(defun agent-set-pause-check (agent function)
  "Install FUNCTION as AGENT's cooperative pause-check callback and return it."
  (check-type agent agent)
  (unless (or (null function) (functionp function))
    (error 'invalid-agent-configuration
           :reason (format nil "Pause check must be NIL or a function, got ~S."
                           function)))
  (setf (slot-value agent 'pause-check) function)
  function)

(defun agent-cancellation-token (agent)
  "Return AGENT's current cancellation token."
  (check-type agent agent)
  (%agent-cancellation-token-slot agent))

(defun agent-cancel (agent &optional reason)
  "Cancel AGENT's current run cooperatively and return its cancellation token."
  (check-type agent agent)
  (cancel-cancellation-token (agent-cancellation-token agent) reason))

(defun agent-reset-cancellation (agent)
  "Install a fresh uncancelled token on AGENT and return it."
  (check-type agent agent)
  (let ((token (make-cancellation-token)))
    (setf (slot-value agent 'cancellation-token) token)
    token))

(defun agent-disposed-p (agent)
  "Return true when AGENT has been disposed."
  (check-type agent agent)
  (with-lock ((%agent-dispose-lock agent))
    (%agent-disposed-p agent)))

(defgeneric dispose-agent (agent)
  (:documentation "Release resources owned by AGENT and mark it disposed.

Disposal cancels AGENT's current cancellation token, disposes any owned child
scope/context, and is idempotent. Persistent session history and the event log
are not deleted."))

(defmethod dispose-agent ((agent agent))
  (check-type agent agent)
  (with-lock ((%agent-dispose-lock agent))
    (unless (%agent-disposed-p agent)
      (setf (%agent-disposed-p agent) t)
      (handler-case
          (cancel-cancellation-token (agent-cancellation-token agent)
                                     "Agent disposed.")
        (error () nil))
      (let ((scope (agent-scope agent))
            (context (agent-context agent)))
        (when (and (agent-owns-scope-p agent)
                   scope
                   (not (scope-disposed-p scope)))
          (handler-case
              (scope-dispose scope :signal-errors nil)
            (error () nil)))
        (when (and (agent-owns-context-p agent)
                   context
                   (not (context-disposed-p context)))
          (handler-case
              (context-dispose context)
            (error () nil))))))
  agent)

(defun %coerce-control-message (agent value)
  (declare (ignore agent))
  (cond
    ((stringp value) (make-user-message value))
    ((and (typep value 'message)
          (eq (message-role value) :user))
     value)
    (t
     (error 'invalid-agent-configuration
            :reason (format nil "Control message must be a user message or string, got ~S."
                            value)))))

(defun agent-inject-message (agent message)
  "Immediately log MESSAGE as an injected user message and return it.

MESSAGE may be a string or a :USER MESSAGE. The message is visible to the
next model request and to conversation inspection immediately."
  (check-type agent agent)
  (let ((message (%coerce-control-message agent message)))
    (session-log-append (agent-event-log agent)
                        (make-message-event :message message :delivery :inject))
    message))

(defun agent-steer-message (agent message)
  "Queue MESSAGE for delivery at the next model-step boundary and return it."
  (check-type agent agent)
  (let ((message (%coerce-control-message agent message)))
    (agent-inbox-enqueue (agent-inbox agent) :steer message)))

(defun agent-followup-message (agent message)
  "Queue MESSAGE for delivery after the active turn completes and return it."
  (check-type agent agent)
  (let ((message (%coerce-control-message agent message)))
    (agent-inbox-enqueue (agent-inbox agent) :followup message)))

(defun agent-running-p (agent)
  "Return true when AGENT is currently executing RUN-AGENT."
  (check-type agent agent)
  (%agent-running-p agent))

(defclass agent-run-result ()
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
