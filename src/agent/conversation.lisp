(in-package #:ailh-agent-runtime)

(defclass conversation ()
  ((event-log :initform (make-session-log)
              :accessor %conversation-event-log))
  (:documentation "Mutable append-only message history owned by an agent.

Conversation history is always event-sourced through its SESSION-LOG and
CONVERSATION-MESSAGES derives model-visible history from MESSAGE-EVENT records."))

(defun %attach-conversation-log (conversation log)
  (check-type conversation conversation)
  (check-type log session-log)
  (setf (%conversation-event-log conversation) log)
  conversation)

(defun make-conversation (&key messages system-prompt)
  "Create a CONVERSATION.

MESSAGES is an optional initial chronological list of MESSAGE instances.
When SYSTEM-PROMPT is non-NIL it is prepended as a :system message before
MESSAGES."
  (check-type messages list)
  (when (and system-prompt (not (stringp system-prompt)))
    (error 'invalid-agent-configuration
           :reason (format nil "System prompt must be a string, got ~S." system-prompt)))
  (let ((conversation (make-instance 'conversation)))
    (when system-prompt
      (conversation-append-message conversation (make-system-message system-prompt)))
    (dolist (message messages conversation)
      (conversation-append-message conversation message))))

(defun conversation-append-message (conversation message)
  "Append MESSAGE to CONVERSATION and return MESSAGE.

Appends a normal MESSAGE-EVENT to the conversation's session log so
model-visible history is always logged."
  (check-type conversation conversation)
  (check-type message message)
  (session-log-append (%conversation-event-log conversation)
                      (make-message-event :message message :delivery :normal))
  message)

(defun conversation-append-messages (conversation messages)
  "Append MESSAGES to CONVERSATION in order and return CONVERSATION."
  (check-type conversation conversation)
  (check-type messages list)
  (dolist (message messages conversation)
    (conversation-append-message conversation message)))

(defun conversation-messages (conversation)
  "Return CONVERSATION's messages in chronological order as a fresh list."
  (check-type conversation conversation)
  (session-log-model-messages (%conversation-event-log conversation)))

(defun conversation-length (conversation)
  "Return the number of messages in CONVERSATION."
  (check-type conversation conversation)
  (length (conversation-messages conversation)))

(defun conversation-last-message (conversation)
  "Return the most recently appended message in CONVERSATION, or NIL."
  (check-type conversation conversation)
  (let ((messages (conversation-messages conversation)))
    (when messages
      (car (last messages)))))
