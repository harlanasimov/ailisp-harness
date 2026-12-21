(in-package #:lisp-harness.llm)

;;; Messages

(defclass <message> ()
  ((role :initarg :role
         :reader message-role)
   (content :initarg :content
            :reader message-content))
  (:documentation "One chat message with a role keyword and string content."))

(defmethod initialize-instance :after ((message <message>) &key)
  (let ((role (message-role message))
        (content (message-content message)))
    (unless (member role '(:system :user :assistant :tool) :test #'eq)
      (error 'invalid-llm-message
             :reason (format nil "Invalid role ~S (expected :system, :user, :assistant, or :tool)."
                             role)))
    (unless (stringp content)
      (error 'invalid-llm-message
             :reason (format nil "Content must be a string, got ~S." content)))))

(defun make-message (role content)
  "Create a <MESSAGE> with ROLE and CONTENT."
  (make-instance '<message> :role role :content content))

(defun make-system-message (content)
  "Create a :system <MESSAGE> with CONTENT."
  (make-message :system content))

(defun make-user-message (content)
  "Create a :user <MESSAGE> with CONTENT."
  (make-message :user content))

(defun make-assistant-message (content)
  "Create an :assistant <MESSAGE> with CONTENT."
  (make-message :assistant content))

(defun make-tool-message (content)
  "Create a :tool <MESSAGE> with CONTENT."
  (make-message :tool content))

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
               :reader completion-request-max-tokens))
  (:documentation "Provider-independent chat completion request."))

(defmethod initialize-instance :after ((request <completion-request>) &key)
  (let ((model (completion-request-model request))
        (messages (completion-request-messages request))
        (temperature (completion-request-temperature request))
        (max-tokens (completion-request-max-tokens request)))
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
    (setf (slot-value request 'messages) (copy-list messages))))

(defun make-completion-request (&key model messages (temperature nil) (max-tokens nil))
  "Create a validated <COMPLETION-REQUEST>."
  (make-instance '<completion-request>
                 :model model
                 :messages messages
                 :temperature temperature
                 :max-tokens max-tokens))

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
