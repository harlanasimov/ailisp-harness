(in-package #:lisp-harness.agent)

(defclass <conversation> ()
  ((messages :initform '()
             :accessor %conversation-messages))
  (:documentation "Mutable append-only message history owned by an agent.

Messages are stored internally newest-first and returned chronologically as a
fresh list."))

(defun make-conversation (&key messages system-prompt)
  "Create a <CONVERSATION>.

MESSAGES is an optional initial chronological list of <MESSAGE> instances.
When SYSTEM-PROMPT is non-NIL it is prepended as a :system message before
MESSAGES."
  (check-type messages list)
  (when (and system-prompt (not (stringp system-prompt)))
    (error 'invalid-agent-configuration
           :reason (format nil "System prompt must be a string, got ~S." system-prompt)))
  (let ((conversation (make-instance '<conversation>)))
    (when system-prompt
      (conversation-append-message conversation (make-system-message system-prompt)))
    (dolist (message messages conversation)
      (conversation-append-message conversation message))))

(defun conversation-append-message (conversation message)
  "Append MESSAGE to CONVERSATION and return MESSAGE."
  (check-type conversation <conversation>)
  (check-type message <message>)
  (push message (%conversation-messages conversation))
  message)

(defun conversation-append-messages (conversation messages)
  "Append MESSAGES to CONVERSATION in order and return CONVERSATION."
  (check-type conversation <conversation>)
  (check-type messages list)
  (dolist (message messages conversation)
    (conversation-append-message conversation message)))

(defun conversation-messages (conversation)
  "Return CONVERSATION's messages in chronological order as a fresh list."
  (check-type conversation <conversation>)
  (reverse (%conversation-messages conversation)))

(defun conversation-length (conversation)
  "Return the number of messages in CONVERSATION."
  (check-type conversation <conversation>)
  (length (%conversation-messages conversation)))

(defun conversation-last-message (conversation)
  "Return the most recently appended message in CONVERSATION, or NIL."
  (check-type conversation <conversation>)
  (first (%conversation-messages conversation)))
