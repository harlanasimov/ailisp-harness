(in-package #:lisp-harness.llm)

;;; Messages

(defclass <message> ()
  ((role :initarg :role
         :reader message-role)
   (content :initarg :content
            :reader message-content)
   (content-blocks :initarg :content-blocks
                   :initform nil
                   :reader %message-content-blocks)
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

(defun %content-block-allowed-for-role-p (role block)
  (cond
    ((member role '(:system :developer) :test #'eq) nil)
    ((eq role :assistant) t)
    ((eq role :user)
     (not (or (typep block '<reasoning-block>)
              (typep block '<tool-call-block>)
              (typep block '<tool-result-block>))))
    ((eq role :tool)
     (not (or (typep block '<reasoning-block>)
              (typep block '<tool-call-block>))))
    (t nil)))

(defmethod initialize-instance :after ((message <message>) &key)
  (let ((role (message-role message))
        (content (message-content message))
        (blocks (%message-content-blocks message))
        (tool-calls (message-tool-calls message))
        (tool-call-id (message-tool-call-id message))
        (tool-name (message-tool-name message)))
    (unless (member role '(:system :developer :user :assistant :tool) :test #'eq)
      (error 'invalid-llm-message
             :reason (format nil "Invalid role ~S (expected :system, :developer, :user, :assistant, or :tool)."
                             role)))
    (unless (and (listp blocks)
                 (every (lambda (block) (typep block '<content-block>)) blocks))
      (error 'invalid-llm-message
             :reason "Message content blocks must be a list of <CONTENT-BLOCK> instances."))
    (unless (or (stringp content)
                (and (null content) blocks))
      (error 'invalid-llm-message
             :reason (format nil "Content must be a string, got ~S." content)))
    (when (null content)
      (setf content
            (with-output-to-string (output)
              (dolist (block blocks)
                (when (typep block '<text-block>)
                  (write-string (text-block-text block) output))))))
    (unless (and (listp tool-calls)
                 (every (lambda (call) (typep call '<tool-call>)) tool-calls))
      (error 'invalid-llm-message
             :reason "Message tool calls must be a list of <TOOL-CALL> instances."))
    (when (and (null tool-calls) blocks)
      (setf tool-calls
            (mapcar #'tool-call-block-tool-call
                    (remove-if-not (lambda (block) (typep block '<tool-call-block>))
                                   blocks))))
    (unless (or (null tool-calls) (eq role :assistant))
      (error 'invalid-llm-message
             :reason "Only :assistant messages may carry tool calls."))
    (when blocks
      (when (member role '(:system :developer) :test #'eq)
        (error 'invalid-llm-message
               :reason "System and developer messages may not carry content blocks."))
      (dolist (block blocks)
        (unless (%content-block-allowed-for-role-p role block)
          (error 'invalid-llm-message
                 :reason (format nil "Message role ~S does not allow ~S content blocks."
                                 role (content-block-kind block))))))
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
    (setf (slot-value message 'content) content
          (slot-value message 'content-blocks) (copy-list blocks)
          (slot-value message 'tool-calls) (copy-list tool-calls))))

(defun message-content-blocks (message)
  "Return a fresh list of MESSAGE's content blocks."
  (check-type message <message>)
  (copy-list (%message-content-blocks message)))

(defun make-message (role content &key (tool-calls nil) (tool-call-id nil)
                                      (tool-name nil) (content-blocks nil))
  "Create a <MESSAGE> with ROLE, CONTENT, and optional blocks/tool metadata.

CONTENT may be NIL when CONTENT-BLOCKS are supplied; text content is then
derived from text blocks. Tool calls are derived from tool-call blocks when no
explicit TOOL-CALLS are supplied."
  (make-instance '<message>
                 :role role
                 :content content
                 :content-blocks content-blocks
                 :tool-calls tool-calls
                 :tool-call-id tool-call-id
                 :tool-name tool-name))

(defun make-system-message (content)
  "Create a :system <MESSAGE> with CONTENT."
  (make-message :system content))

(defun make-developer-message (content)
  "Create a :developer <MESSAGE> with CONTENT."
  (make-message :developer content))

(defun make-user-message (content &key content-blocks)
  "Create a :user <MESSAGE> with CONTENT and optional image/file CONTENT-BLOCKS."
  (make-message :user content :content-blocks content-blocks))

(defun make-user-message-from-blocks (blocks)
  "Create a :user <MESSAGE> from ordered CONTENT-BLOCKS."
  (make-message :user nil :content-blocks blocks))

(defun make-assistant-message (content &key (tool-calls nil) content-blocks)
  "Create an :assistant <MESSAGE> with CONTENT and optional TOOL-CALLS/BLOCKS."
  (make-message :assistant content :tool-calls tool-calls :content-blocks content-blocks))

(defun make-assistant-message-from-blocks (blocks)
  "Create an :assistant <MESSAGE> from ordered content BLOCKS."
  (make-message :assistant nil :content-blocks blocks))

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
  ((index :initarg :index
          :initform nil
          :reader stream-event-index)
   (elapsed-seconds :initarg :elapsed-seconds
                    :initform nil
                    :reader stream-event-elapsed-seconds))
  (:documentation "Base class for events produced by an <LLM-STREAM>.

INDEX and ELAPSED-SECONDS are optional boundary/timing metadata preserved for
durable attempt recording and deterministic replay."))

(defmethod initialize-instance :after ((event <stream-event>) &key)
  (let ((index (stream-event-index event))
        (elapsed (stream-event-elapsed-seconds event)))
    (unless (or (null index) (and (integerp index) (>= index 0)))
      (error 'invalid-stream-event
             :reason (format nil "Stream event index must be NIL or a non-negative integer, got ~S."
                             index)))
    (unless (or (null elapsed) (and (realp elapsed) (>= elapsed 0)))
      (error 'invalid-stream-event
             :reason (format nil "Stream event elapsed time must be NIL or a non-negative real, got ~S."
                             elapsed)))))

(defclass <text-delta> (<stream-event>)
  ((text :initarg :text
         :reader text-delta-text)
   (block-index :initarg :block-index
                :initform nil
                :reader text-delta-block-index))
  (:documentation "A chunk of assistant text, optionally associated with BLOCK-INDEX."))

(defun make-text-delta (text &key block-index index elapsed-seconds)
  "Create a <TEXT-DELTA> event containing TEXT."
  (unless (stringp text)
    (error 'invalid-stream-event
           :reason (format nil "Text delta must be a string, got ~S." text)))
  (unless (or (null block-index) (and (integerp block-index) (>= block-index 0)))
    (error 'invalid-stream-event
           :reason (format nil "Text delta block index must be NIL or a non-negative integer, got ~S."
                           block-index)))
  (make-instance '<text-delta> :text text :block-index block-index
                               :index index :elapsed-seconds elapsed-seconds))

(defclass <stream-finish> (<stream-event>)
  ((finish-reason :initarg :finish-reason
                  :initform :stop
                  :reader stream-finish-finish-reason)
   (usage :initarg :usage
          :initform nil
          :reader stream-finish-usage)
   (error :initarg :error
          :initform nil
          :reader stream-finish-error))
  (:documentation "Final event of a stream with finish reason, optional usage, and
optional terminal error condition."))

(defparameter +stream-finish-reasons+
  '(:stop :tool-calls :max-tokens :length :error :aborted)
  "Closed set of terminal stream finish reasons (including legacy :LENGTH).")

(defun make-stream-finish (&key (finish-reason :stop) usage error index elapsed-seconds)
  "Create a <STREAM-FINISH> event."
  (unless (member finish-reason +stream-finish-reasons+ :test #'eq)
    (error 'invalid-stream-event
           :reason (format nil "Finish reason must be one of ~S, got ~S."
                           +stream-finish-reasons+ finish-reason)))
  (unless (or (null usage) (typep usage '<token-usage>))
    (error 'invalid-stream-event
           :reason (format nil "Usage must be NIL or a <TOKEN-USAGE>, got ~S." usage)))
  (unless (or (null error) (typep error 'error))
    (error 'invalid-stream-event
           :reason (format nil "Stream finish error must be NIL or an error condition, got ~S."
                           error)))
  (when (and error (not (eq finish-reason :error)))
    (error 'invalid-stream-event
           :reason "A stream finish error condition is only valid with :ERROR finish reason."))
  (make-instance '<stream-finish>
                 :finish-reason finish-reason
                 :usage usage
                 :error error
                 :index index
                 :elapsed-seconds elapsed-seconds))

(defclass <llm-stream> ()
  ()
  (:documentation "Base class for provider streams consumed with LLM-STREAM-NEXT."))

(defmethod llm-stream-close ((stream <llm-stream>))
  (declare (ignore stream))
  nil)

(defmethod llm-stream-cancel ((stream <llm-stream>))
  (llm-stream-close stream))


;;; Request freezing and deterministic digests

(defun %copy-tool-call-for-freeze (call)
  (make-tool-call :id (tool-call-id call)
                  :name (tool-call-name call)
                  :arguments (copy-list (tool-call-arguments call))))

(defun freeze-message (message)
  "Return an immutable-by-convention copy of MESSAGE including content blocks."
  (check-type message <message>)
  (make-message (message-role message)
                (message-content message)
                :tool-calls (mapcar #'%copy-tool-call-for-freeze
                                    (message-tool-calls message))
                :content-blocks (mapcar #'copy-content-block
                                        (%message-content-blocks message))
                :tool-call-id (message-tool-call-id message)
                :tool-name (message-tool-name message)))

(defun freeze-completion-request (request)
  "Return a deep copy of REQUEST suitable for immutable provider preparation.

Messages, content blocks, tool calls, argument plists, and tool definition
lists are copied so later caller mutation cannot affect the prepared call."
  (check-type request <completion-request>)
  (let ((tools
          (mapcar
           (lambda (definition)
             (make-tool-definition
              :id (tool-definition-id definition)
              :description (tool-definition-description definition)
              :parameters
              (mapcar (lambda (parameter)
                        (apply #'make-tool-parameter
                               (append
                                (list :name (tool-parameter-name parameter)
                                      :type (tool-parameter-type parameter)
                                      :description (tool-parameter-description parameter)
                                      :required-p (tool-parameter-required-p parameter))
                                (when (tool-parameter-default-supplied-p parameter)
                                  (list :default
                                        (tool-parameter-default parameter))))))
                      (tool-definition-parameters definition))
              :output-type (tool-definition-output-type definition)
              :output-validator (tool-definition-output-validator definition)
              :content-projector (tool-definition-content-projector definition)
              :timeout (tool-definition-timeout definition)
              :host-mode (tool-definition-host-mode definition)
              :concurrency-safety (tool-definition-concurrency-safety definition)
              :side-effect-p (tool-definition-side-effect-p definition)))
           (completion-request-tools request))))
    (make-completion-request
     :model (completion-request-model request)
     :messages (mapcar #'freeze-message (completion-request-messages request))
     :temperature (completion-request-temperature request)
     :max-tokens (completion-request-max-tokens request)
     :tools tools)))

(defun %content-block-digest-datum (block)
  (list (content-block-kind block)
        (content-block-text block)
        (cond
          ((typep block '<image-block>)
           (append (list (image-block-uri block)
                         (image-block-media-type block)
                         (image-block-alt-text block))
                   (when (image-block-data block)
                     (list (image-block-data block)))))
          ((typep block '<file-block>)
           (append (list (file-block-uri block)
                         (file-block-media-type block)
                         (file-block-name block)
                         (file-block-size block)
                         (file-block-digest block))
                   (when (file-block-data block)
                     (list (file-block-data block)))))
          ((typep block '<audio-block>)
           (append (list (audio-block-uri block)
                         (audio-block-media-type block)
                         (audio-block-format block)
                         (audio-block-mode block)
                         (audio-block-transcript block)
                         (audio-block-duration block)
                         (audio-block-speaker-id block))
                   (when (audio-block-data block)
                     (list (audio-block-data block)))))
          ((typep block '<video-block>)
           (list (video-block-uri block)
                 (video-block-duration block)
                 (mapcar (lambda (frame)
                           (list (video-frame-timestamp frame)
                                 (%content-block-digest-datum
                                  (video-frame-image frame))
                                 (video-frame-metadata frame)))
                         (video-block-frames block))))
          ((typep block '<document-block>)
           (append (list (document-block-uri block)
                         (document-block-media-type block)
                         (document-block-filename block)
                         (document-block-size block)
                         (document-block-digest block)
                         (document-block-text-extraction block))
                   (when (document-block-data block)
                     (list (document-block-data block)))))
          ((typep block '<json-block>)
           (list (json-block-value block)
                 (json-block-schema block)))
          ((typep block '<refusal-block>)
           (list (refusal-block-text block)))
          ((typep block '<untrusted-text-block>)
           (list (untrusted-text-block-text block)
                 (untrusted-text-block-source block)))
          ((typep block '<tool-result-block>)
           (let ((content (tool-result-block-content block)))
             (list (tool-result-block-tool-call-id block)
                   (tool-result-block-name block)
                   (if (stringp content)
                       content
                       (mapcar #'%content-block-digest-datum content))
                   (tool-result-block-error-p block)
                   (tool-result-block-metadata block))))
          ((typep block '<tool-call-block>)
           (let ((call (tool-call-block-tool-call block)))
             (list (tool-call-id call)
                   (tool-call-name call)
                   (copy-list (tool-call-arguments call)))))
          (t nil))))

(defun %message-digest-datum (message)
  (list :role (message-role message)
        :content (message-content message)
        :content-blocks (mapcar #'%content-block-digest-datum
                                (%message-content-blocks message))
        :tool-calls (mapcar (lambda (call)
                              (list (tool-call-id call)
                                    (tool-call-name call)
                                    (copy-list (tool-call-arguments call))))
                            (message-tool-calls message))
        :tool-call-id (message-tool-call-id message)
        :tool-name (message-tool-name message)))

(defun completion-request-digest (request)
  "Return a deterministic 64-bit FNV-1a digest hex string for REQUEST."
  (check-type request <completion-request>)
  (let* ((datum (list :model (completion-request-model request)
                      :temperature (completion-request-temperature request)
                      :max-tokens (completion-request-max-tokens request)
                      :messages (mapcar #'%message-digest-datum
                                        (completion-request-messages request))
                      :tools (mapcar #'tool-definition-id
                                     (completion-request-tools request))))
         (text (let ((*print-readably* t)
                     (*print-pretty* nil)
                     (*print-circle* nil)
                     (*print-length* nil)
                     (*print-level* nil))
                 (prin1-to-string datum)))
         (hash #xcbf29ce484222325)
         (prime #x100000001b3)
         (mask #xffffffffffffffff))
    (loop for character across text
          do (setf hash (logand mask (logxor hash (char-code character)))
                   hash (logand mask (* hash prime))))
    (format nil "~16,'0X" hash)))
