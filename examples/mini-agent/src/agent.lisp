(in-package #:mini-agent)

(defclass mini-agent ()
  ((context :initarg :context
            :reader mini-agent-context)
   (provider-id :initarg :provider-id
                :reader mini-agent-provider-id)
   (model :initarg :model
          :reader mini-agent-model)
   (system-prompt :initarg :system-prompt
                  :initform nil
                  :reader mini-agent-system-prompt)
   (max-turns :initarg :max-turns
              :initform 4
              :reader mini-agent-max-turns)
   (tools :initarg :tools
          :initform nil
          :reader mini-agent-tools))
  (:documentation "Minimal custom agent state and configuration.

CONTEXT resolves the AILH-LLM model gateway through the Kernel service
registry; PROVIDER-ID selects the provider registered in its provider
registry. TOOLS is a list of MINI-AGENT-TOOL definitions and local handlers.
Subclass MINI-AGENT and specialize MINI-AGENT-RUN or
MINI-AGENT-EXECUTE-TOOL to customize agent logic."))

(defmethod initialize-instance :after ((agent mini-agent) &key)
  (flet ((invalid (reason)
           (error 'mini-agent-error :reason reason)))
    (unless (typep (mini-agent-context agent) 'context)
      (invalid (format nil "Context must be a CONTEXT, got ~S."
                       (mini-agent-context agent))))
    (unless (and (mini-agent-provider-id agent)
                 (symbolp (mini-agent-provider-id agent)))
      (invalid (format nil "Provider id must be a non-nil symbol, got ~S."
                       (mini-agent-provider-id agent))))
    (let ((model (mini-agent-model agent)))
      (unless (and (stringp model) (plusp (length model)))
        (invalid (format nil "Model must be a non-empty string, got ~S." model))))
    (let ((max-turns (mini-agent-max-turns agent)))
      (unless (and (integerp max-turns) (plusp max-turns))
        (invalid (format nil "Max turns must be a positive integer, got ~S."
                         max-turns))))
    (let ((tools (mini-agent-tools agent)))
      (unless (and (listp tools)
                   (every (lambda (tool) (typep tool 'mini-agent-tool)) tools))
        (invalid "Tools must be a list of MINI-AGENT-TOOL instances."))
      (unless (= (length tools)
                 (length (remove-duplicates tools
                                            :key #'mini-agent-tool-id
                                            :test #'eq)))
        (invalid "Tools must have unique tool ids.")))))

(defun make-mini-agent (&key context
                               (provider-id +mini-agent-provider-id+)
                               model
                               system-prompt
                               (max-turns 4)
                               (tools nil))
  "Create a validated MINI-AGENT with CONTEXT, MODEL, TOOLS, and options."
  (make-instance 'mini-agent
                 :context context
                 :provider-id provider-id
                 :model model
                 :system-prompt system-prompt
                 :max-turns max-turns
                 :tools (copy-list tools)))

(defclass mini-agent-result ()
  ((final-message :initarg :final-message
                  :reader mini-agent-result-final-message)
   (stop-reason :initarg :stop-reason
                :reader mini-agent-result-stop-reason)
   (turns :initarg :turns
          :reader mini-agent-result-turns)
   (messages :initarg :messages
             :initform nil
             :reader mini-agent-result-messages))
  (:documentation "Result of MINI-AGENT-RUN with the final message, stop reason,
turn count, and chronological message history."))

(defgeneric mini-agent-execute-tool (agent call)
  (:documentation "Execute TOOL-CALL CALL for AGENT and return an observation string.

Specialize this generic to customize tool dispatch, argument validation, or
sandboxing in your own agent."))

(defmethod mini-agent-execute-tool ((agent mini-agent) (call tool-call))
  (let* ((tool-id (tool-call-name call))
         (tool (find tool-id (mini-agent-tools agent)
                     :key #'mini-agent-tool-id :test #'eq)))
    (unless tool
      (error 'mini-agent-error
             :reason (format nil "No handler registered for tool ~S." tool-id)))
    (let ((observation (funcall (mini-agent-tool-handler tool)
                                (tool-call-arguments call))))
      (if (stringp observation)
          observation
          (format nil "~A" observation)))))

(defun %mini-agent-result (stop-reason turns messages final-message)
  (make-instance 'mini-agent-result
                 :final-message final-message
                 :stop-reason stop-reason
                 :turns turns
                 :messages (reverse messages)))

(defgeneric mini-agent-run (agent input)
  (:documentation "Run AGENT on user INPUT and return a MINI-AGENT-RESULT.

The default method implements a bounded custom tool-calling loop using
COMPLETE-ONCE-WITH-CONTEXT and MINI-AGENT-EXECUTE-TOOL."))

(defmethod mini-agent-run ((agent mini-agent) input)
  (unless (stringp input)
    (error 'mini-agent-error
           :reason (format nil "Agent input must be a string, got ~S." input)))
  (let* ((tool-definitions
           (mapcar #'mini-agent-tool-definition (mini-agent-tools agent)))
         (messages
           (let ((system (mini-agent-system-prompt agent)))
             ;; Messages are stored newest-first; requests use REVERSE order.
             (append (list (make-user-message input))
                     (when system (list (make-system-message system))))))
         (turn 0)
         (last-assistant nil))
    (loop
      (when (>= turn (mini-agent-max-turns agent))
        (return (%mini-agent-result
                 :max-turns turn messages
                 (and last-assistant
                      (message-content last-assistant)))))
      (incf turn)
      (let* ((request (make-completion-request
                       :model (mini-agent-model agent)
                       :messages (reverse messages)
                       :tools tool-definitions))
             (response (complete-once-with-context
                        (mini-agent-context agent)
                        (mini-agent-provider-id agent)
                        request))
             (message (completion-response-message response))
             (tool-calls (message-tool-calls message)))
        (setf messages (cons message messages)
              last-assistant message)
        (if (null tool-calls)
            (return (%mini-agent-result
                     (completion-response-finish-reason response)
                     turn
                     messages
                     (message-content message)))
            (dolist (call tool-calls)
              (setf messages
                    (cons (make-tool-message
                           (mini-agent-execute-tool agent call)
                           :tool-call-id (tool-call-id call)
                           :tool-name (tool-call-name call))
                          messages))))))))
