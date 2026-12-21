(in-package #:lisp-harness.llm)

;;; Messages

(defclass <message> ()
  ((role :initarg :role
         :reader message-role)
   (content :initarg :content
            :reader message-content)
   (tool-calls :initarg :tool-calls
               :initform nil
               :reader message-tool-calls)
   (tool-call-id :initarg :tool-call-id
                 :initform nil
                 :reader message-tool-call-id)
   (tool-name :initarg :tool-name
              :initform nil
              :reader message-tool-name))
  (:documentation "One chat message with a role keyword and string content.

Assistant messages may carry TOOL-CALLS. Tool result messages may carry
TOOL-CALL-ID and TOOL-NAME correlating the observation with its invocation."))

(defmethod initialize-instance :after ((message <message>) &key)
  (let ((role (message-role message))
        (content (message-content message))
        (tool-calls (message-tool-calls message))
        (tool-call-id (message-tool-call-id message))
        (tool-name (message-tool-name message)))
    (unless (member role '(:system :developer :user :assistant :tool) :test #'eq)
      (error 'invalid-llm-message
             :reason (format nil "Invalid role ~S (expected :system, :developer, :user, :assistant, or :tool)."
                             role)))
    (unless (stringp content)
      (error 'invalid-llm-message
             :reason (format nil "Content must be a string, got ~S." content)))
    (unless (and (listp tool-calls)
                 (every (lambda (call) (typep call '<tool-call>)) tool-calls))
      (error 'invalid-llm-message
             :reason "Message tool calls must be a list of <TOOL-CALL> instances."))
    (unless (or (null tool-calls) (eq role :assistant))
      (error 'invalid-llm-message
             :reason "Only :assistant messages may carry tool calls."))
    (unless (or (null tool-call-id)
                (and (eq role :tool)
                     (stringp tool-call-id)
                     (plusp (length tool-call-id))))
      (error 'invalid-llm-message
             :reason "Tool call id must be a non-empty string on a :tool message."))
    (unless (or (null tool-name)
                (and (eq role :tool) tool-name (symbolp tool-name)))
      (error 'invalid-llm-message
             :reason "Tool name must be a non-nil symbol on a :tool message."))
    (setf (slot-value message 'tool-calls) (copy-list tool-calls))))

(defun make-message (role content &key (tool-calls nil) (tool-call-id nil) (tool-name nil))
  "Create a <MESSAGE> with ROLE, CONTENT, and optional tool metadata."
  (make-instance '<message>
                 :role role
                 :content content
                 :tool-calls tool-calls
                 :tool-call-id tool-call-id
                 :tool-name tool-name))

(defun make-system-message (content)
  "Create a :system <MESSAGE> with CONTENT."
  (make-message :system content))

(defun make-developer-message (content)
  "Create a :developer <MESSAGE> with CONTENT."
  (make-message :developer content))

(defun make-user-message (content)
  "Create a :user <MESSAGE> with CONTENT."
  (make-message :user content))

(defun make-assistant-message (content &key (tool-calls nil))
  "Create an :assistant <MESSAGE> with CONTENT and optional TOOL-CALLS."
  (make-message :assistant content :tool-calls tool-calls))

(defun make-tool-message (content &key (tool-call-id nil) (tool-name nil))
  "Create a :tool <MESSAGE> with CONTENT and optional correlation metadata."
  (make-message :tool content :tool-call-id tool-call-id :tool-name tool-name))

;;; Token usage

(defclass <token-usage> ()
  ((prompt-tokens :initarg :prompt-tokens
                  :reader token-usage-prompt-tokens)
   (completion-tokens :initarg :completion-tokens
                      :reader token-usage-completion-tokens)
   (total-tokens :initarg :total-tokens
                 :reader token-usage-total-tokens))
  (:documentation "Optional token accounting attached to responses and stream finishes."))

(defun make-token-usage (&key prompt-tokens completion-tokens (total-tokens nil total-supplied-p))
  "Create a <TOKEN-USAGE>.

PROMPT-TOKENS, COMPLETION-TOKENS, and TOTAL-TOKENS must be NIL or non-negative
integers. When TOTAL-TOKENS is not supplied it is computed from the other two
counts when both are known."
  (flet ((check-count (name value)
           (unless (or (null value) (and (integerp value) (>= value 0)))
             (error 'invalid-completion-response
                    :reason (format nil "~A must be NIL or a non-negative integer, got ~S."
                                    name value)))))
    (check-count "Prompt tokens" prompt-tokens)
    (check-count "Completion tokens" completion-tokens)
    (when total-supplied-p
      (check-count "Total tokens" total-tokens))
    (let ((total (cond (total-supplied-p total-tokens)
                       ((and (integerp prompt-tokens) (integerp completion-tokens))
                        (+ prompt-tokens completion-tokens))
                       (t nil))))
      (make-instance '<token-usage>
                     :prompt-tokens prompt-tokens
                     :completion-tokens completion-tokens
                     :total-tokens total))))

;;; Requests

(defclass <completion-request> ()
  ((model :initarg :model
          :reader completion-request-model)
   (messages :initarg :messages
             :reader completion-request-messages)
   (temperature :initarg :temperature
                :initform nil
                :reader completion-request-temperature)
   (max-tokens :initarg :max-tokens
               :initform nil
               :reader completion-request-max-tokens)
   (tools :initarg :tools
          :initform nil
          :reader completion-request-tools))
  (:documentation "Provider-independent chat completion request.

TOOLS is an optional list of <TOOL-DEFINITION> metadata objects made available
to the model."))

(defmethod initialize-instance :after ((request <completion-request>) &key)
  (let ((model (completion-request-model request))
        (messages (completion-request-messages request))
        (temperature (completion-request-temperature request))
        (max-tokens (completion-request-max-tokens request))
        (tools (completion-request-tools request)))
    (unless (and (stringp model) (plusp (length model)))
      (error 'invalid-completion-request
             :reason (format nil "Model must be a non-empty string, got ~S." model)))
    (unless (and (listp messages)
                 (not (null messages))
                 (every (lambda (message) (typep message '<message>)) messages))
      (error 'invalid-completion-request
             :reason "Messages must be a non-empty list of <MESSAGE> instances."))
    (unless (or (null temperature)
                (and (realp temperature) (>= temperature 0)))
      (error 'invalid-completion-request
             :reason (format nil "Temperature must be NIL or a non-negative real, got ~S."
                             temperature)))
    (unless (or (null max-tokens)
                (and (integerp max-tokens) (plusp max-tokens)))
      (error 'invalid-completion-request
             :reason (format nil "Max tokens must be NIL or a positive integer, got ~S."
                             max-tokens)))
    (unless (and (listp tools)
                 (every (lambda (tool) (typep tool '<tool-definition>)) tools))
      (error 'invalid-completion-request
             :reason "Tools must be a list of <TOOL-DEFINITION> instances."))
    (setf (slot-value request 'messages) (copy-list messages)
          (slot-value request 'tools) (copy-list tools))))

(defun make-completion-request (&key model messages (temperature nil) (max-tokens nil)
                                     (tools nil))
  "Create a validated <COMPLETION-REQUEST>."
  (make-instance '<completion-request>
                 :model model
                 :messages messages
                 :temperature temperature
                 :max-tokens max-tokens
                 :tools tools))

;;; Responses

(defclass <completion-response> ()
  ((message :initarg :message
            :reader completion-response-message)
   (finish-reason :initarg :finish-reason
                  :initform :stop
                  :reader completion-response-finish-reason)
   (model :initarg :model
          :reader completion-response-model)
   (usage :initarg :usage
          :initform nil
          :reader completion-response-usage))
  (:documentation "Provider-independent chat completion response."))

(defmethod initialize-instance :after ((response <completion-response>) &key)
  (let ((message (completion-response-message response))
        (finish-reason (completion-response-finish-reason response))
        (model (completion-response-model response))
        (usage (completion-response-usage response)))
    (unless (typep message '<message>)
      (error 'invalid-completion-response
             :reason (format nil "Message must be a <MESSAGE>, got ~S." message)))
    (unless (eq (message-role message) :assistant)
      (error 'invalid-completion-response
             :reason (format nil "Response message role must be :assistant, got ~S."
                             (message-role message))))
    (unless (and (symbolp finish-reason) (not (null finish-reason)))
      (error 'invalid-completion-response
             :reason (format nil "Finish reason must be a non-nil symbol, got ~S."
                             finish-reason)))
    (unless (and (stringp model) (plusp (length model)))
      (error 'invalid-completion-response
             :reason (format nil "Model must be a non-empty string, got ~S." model)))
    (unless (or (null usage) (typep usage '<token-usage>))
      (error 'invalid-completion-response
             :reason (format nil "Usage must be NIL or a <TOKEN-USAGE>, got ~S." usage)))))

(defun make-completion-response (&key message (finish-reason :stop) model usage)
  "Create a validated <COMPLETION-RESPONSE>."
  (make-instance '<completion-response>
                 :message message
                 :finish-reason finish-reason
                 :model model
                 :usage usage))

;;; Streaming model and protocol

(defclass <stream-event> ()
  ()
  (:documentation "Base class for events produced by an <LLM-STREAM>."))

(defclass <text-delta> (<stream-event>)
  ((text :initarg :text
         :reader text-delta-text))
  (:documentation "A chunk of assistant text."))

(defun make-text-delta (text)
  "Create a <TEXT-DELTA> event containing TEXT."
  (unless (stringp text)
    (error 'invalid-stream-event
           :reason (format nil "Text delta must be a string, got ~S." text)))
  (make-instance '<text-delta> :text text))

(defclass <stream-finish> (<stream-event>)
  ((finish-reason :initarg :finish-reason
                  :initform :stop
                  :reader stream-finish-finish-reason)
   (usage :initarg :usage
          :initform nil
          :reader stream-finish-usage))
  (:documentation "Final event of a stream with finish reason and optional usage."))

(defun make-stream-finish (&key (finish-reason :stop) usage)
  "Create a <STREAM-FINISH> event."
  (unless (and (symbolp finish-reason) (not (null finish-reason)))
    (error 'invalid-stream-event
           :reason (format nil "Finish reason must be a non-nil symbol, got ~S."
                           finish-reason)))
  (unless (or (null usage) (typep usage '<token-usage>))
    (error 'invalid-stream-event
           :reason (format nil "Usage must be NIL or a <TOKEN-USAGE>, got ~S." usage)))
  (make-instance '<stream-finish> :finish-reason finish-reason :usage usage))

(defclass <llm-stream> ()
  ()
  (:documentation "Base class for provider streams consumed with LLM-STREAM-NEXT."))

(defmethod llm-stream-close ((stream <llm-stream>))
  (declare (ignore stream))
  nil)

(defun collect-llm-stream (stream &key (close t))
  "Drain STREAM and return (values text finish-reason usage events).

TEXT concatenates every <TEXT-DELTA>. FINISH-REASON and USAGE come from the
last <STREAM-FINISH> event, or NIL when absent. EVENTS is the chronological list
of all events. When CLOSE is true, LLM-STREAM-CLOSE is called even on error."
  (check-type stream <llm-stream>)
  (let ((pieces '())
        (events '())
        (finish-reason nil)
        (usage nil))
    (unwind-protect
         (loop for event = (llm-stream-next stream)
               while event
               do (push event events)
                  (cond
                    ((typep event '<text-delta>)
                     (push (text-delta-text event) pieces))
                    ((typep event '<stream-finish>)
                     (setf finish-reason (stream-finish-finish-reason event)
                           usage (stream-finish-usage event)))))
      (when close
        (llm-stream-close stream)))
    (values (with-output-to-string (output)
              (dolist (piece (nreverse pieces))
                (write-string piece output)))
            finish-reason
            usage
            (nreverse events))))
