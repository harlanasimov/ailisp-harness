(in-package #:ailh-llm-providers)

(defclass deepseek-provider (http-llm-provider)
  ((api-version :initarg :api-version
                :initform "2023-06-01"
                :reader deepseek-provider-api-version))
  (:documentation "DeepSeek Messages (Anthropic-compatible) HTTP/SSE provider adapter."))

(defmethod initialize-instance :after ((provider deepseek-provider) &key)
  (let ((version (deepseek-provider-api-version provider)))
    (unless (and (stringp version) (plusp (length version))
                 (not (%contains-control-char-p version))
                 (not (position #\Space version)))
      (error 'invalid-provider-config
             :reason "DeepSeek anthropic-version must be a non-empty single-line string."))))

(defmethod %provider-kind ((provider deepseek-provider))
  (declare (ignore provider))
  :deepseek)

(defmethod %provider-models-url ((provider deepseek-provider))
  (let* ((base (string-right-trim "/" (http-provider-base-url provider)))
         (suffix "/anthropic"))
    (if (and (>= (length base) (length suffix))
             (string= suffix base :start2 (- (length base) (length suffix))))
        (concatenate 'string
                     (subseq base 0 (- (length base) (length suffix)))
                     "/models")
        (call-next-method))))

(defmethod %provider-models-headers ((provider deepseek-provider) secret)
  (let ((headers (%provider-http-headers provider secret :accept "application/json")))
    (if (find "Authorization" headers :key #'car :test #'string-equal)
        headers
        (append headers
                (list (cons "Authorization"
                            (concatenate 'string "Bearer " secret)))))))

(defmethod %provider-extra-http-headers ((provider deepseek-provider))
  (list (cons "anthropic-version" (deepseek-provider-api-version provider))))

(defun make-deepseek-provider (&key
                                 (id :deepseek)
                                 (base-url "https://api.deepseek.com/anthropic")
                                 (endpoint "/v1/messages")
                                 (model "deepseek-chat")
                                 (credential-reference
                                  (make-environment-credential-reference
                                   :variable "DEEPSEEK_API_KEY"))
                                 (credential-provider (make-environment-credential-provider))
                                 (transport (make-curl-http-transport))
                                 (timeout 60)
                                 (idle-timeout 30)
                                 headers
                                 attribution-headers
                                 (model-capabilities (deepseek-default-model-capabilities))
                                 diagnostics
                                 (auth-header-name "x-api-key")
                                 (auth-prefix "")
                                 (default-max-tokens 4096)
                                 (api-version "2023-06-01"))
  "Create a DeepSeek Messages provider adapter.

Only credential references (not raw secrets) are accepted. The default
environment reference is DEEPSEEK_API_KEY."
  (make-instance 'deepseek-provider
                 :id id
                 :base-url base-url
                 :endpoint endpoint
                 :model model
                 :credential-reference credential-reference
                 :credential-provider credential-provider
                 :transport transport
                 :timeout timeout
                 :idle-timeout idle-timeout
                 :headers headers
                 :attribution-headers attribution-headers
                 :model-capabilities model-capabilities
                 :diagnostics diagnostics
                 :auth-header-name auth-header-name
                 :auth-prefix auth-prefix
                 :default-max-tokens default-max-tokens
                 :api-version api-version))

;;; Request encoding

(defun %deepseek-system-text (messages)
  (let ((parts '()))
    (dolist (message messages)
      (when (member (message-role message) '(:system :developer) :test #'eq)
        (let ((content (%message-text-for-wire message)))
          (when (plusp (length content))
            (push content parts)))))
    (when parts
      (format nil "~{~A~^~%~%~}" (nreverse parts)))))

(defun %deepseek-tool-use-block (call)
  (make-json-object
   (list (cons "type" "tool_use")
         (cons "id" (tool-call-id call))
         (cons "name" (string-downcase (symbol-name (tool-call-name call))))
         (cons "input" (%tool-arguments-to-json (tool-call-arguments call))))))

(defun %deepseek-media-source (uri media-type data &key (default-media-type "application/octet-stream"))
  (if data
      (make-json-object
       (list (cons "type" "base64")
             (cons "media_type" (or media-type default-media-type))
             (cons "data" data)))
      (make-json-object
       (list (cons "type" "url")
             (cons "url" uri)))))

(defun %deepseek-image-content-block (block)
  (make-json-object
   (list (cons "type" "image")
         (cons "source" (%deepseek-media-source
                         (image-block-uri block)
                         (image-block-media-type block)
                         (image-block-data block)
                         :default-media-type "image/png")))))

(defun %deepseek-file-content-block (block)
  (make-json-object
   (append
    (list (cons "type" "document")
          (cons "source" (%deepseek-media-source
                          (file-block-uri block)
                          (file-block-media-type block)
                          (file-block-data block))))
    (when (file-block-media-type block)
      (list (cons "media_type" (file-block-media-type block))))
    (when (file-block-name block)
      (list (cons "title" (file-block-name block)))))))

(defun %deepseek-document-content-block (block)
  (make-json-object
   (append
    (list (cons "type" "document")
          (cons "source" (%deepseek-media-source
                          (document-block-uri block)
                          (document-block-media-type block)
                          (document-block-data block))))
    (when (document-block-media-type block)
      (list (cons "media_type" (document-block-media-type block))))
    (when (document-block-filename block)
      (list (cons "title" (document-block-filename block)))))))

(defun %deepseek-text-content-block (text)
  (make-json-object (list (cons "type" "text")
                          (cons "text" text))))

(defun %deepseek-json-content-block (block)
  (%deepseek-text-content-block (%json-block-wire-text block)))

(defun %deepseek-assistant-content-block (provider block)
  (cond
    ((typep block 'text-block)
     (%deepseek-text-content-block (text-block-text block)))
    ((typep block 'tool-call-block)
     (%deepseek-tool-use-block (tool-call-block-tool-call block)))
    ((typep block 'image-block)
     (%deepseek-image-content-block block))
    ((typep block 'file-block)
     (%deepseek-file-content-block block))
    ((typep block 'document-block)
     (%deepseek-document-content-block block))
    ((typep block 'json-block)
     (%deepseek-json-content-block block))
    ((typep block 'refusal-block)
     (%deepseek-text-content-block (refusal-block-text block)))
    ((typep block 'untrusted-text-block)
     (%deepseek-text-content-block (untrusted-text-block-text block)))
    ((typep block 'reasoning-block)
     nil)
    (t
     (%unsupported-content-block-error provider block))))

(defun %deepseek-user-content-block (provider block)
  (cond
    ((typep block 'text-block)
     (%deepseek-text-content-block (text-block-text block)))
    ((typep block 'image-block)
     (%deepseek-image-content-block block))
    ((typep block 'file-block)
     (%deepseek-file-content-block block))
    ((typep block 'document-block)
     (%deepseek-document-content-block block))
    ((typep block 'json-block)
     (%deepseek-json-content-block block))
    ((typep block 'refusal-block)
     (%deepseek-text-content-block (refusal-block-text block)))
    ((typep block 'untrusted-text-block)
     (%deepseek-text-content-block (untrusted-text-block-text block)))
    (t
     (%unsupported-content-block-error provider block))))

(defun %deepseek-user-message-json (provider message)
  (let* ((blocks (message-content-blocks message))
         (text (%message-text-for-wire message)))
    (if blocks
        (let ((encoded '())
              (has-text-block
                (some (lambda (block) (typep block 'text-block)) blocks)))
          (when (and (plusp (length text)) (not has-text-block))
            (push (%deepseek-user-content-block
                   provider (make-text-block text))
                  encoded))
          (dolist (block blocks)
            (push (%deepseek-user-content-block provider block) encoded))
          (make-json-object
           (list (cons "role" "user")
                 (cons "content" (make-json-array (nreverse encoded))))))
        (make-json-object
         (list (cons "role" "user")
               (cons "content" text))))))

(defun %deepseek-assistant-message-json (provider message)
  (let* ((blocks (message-content-blocks message))
         (tool-calls (message-tool-calls message)))
    (if (or blocks tool-calls)
        (let ((encoded '()))
          (if blocks
              (dolist (block blocks)
                (let ((value (%deepseek-assistant-content-block provider block)))
                  (when value (push value encoded))))
              (progn
                (let ((content (%message-text-for-wire message)))
                  (when (plusp (length content))
                    (push (%deepseek-text-content-block content)
                          encoded)))
                (dolist (call tool-calls)
                  (push (%deepseek-tool-use-block call) encoded))))
          (make-json-object
           (list (cons "role" "assistant")
                 (cons "content" (make-json-array (nreverse encoded))))))
        (make-json-object
         (list (cons "role" "assistant")
               (cons "content" (%message-text-for-wire message)))))))

(defun %deepseek-messages-json (provider request)
  (let ((messages (completion-request-messages request))
        (encoded '()))
    (loop while messages
          for message = (pop messages)
          do (cond
               ((member (message-role message) '(:system :developer) :test #'eq)
                nil)
               ((eq (message-role message) :user)
                (push (%deepseek-user-message-json provider message) encoded))
               ((eq (message-role message) :assistant)
                (push (%deepseek-assistant-message-json provider message)
                      encoded))
               ((eq (message-role message) :tool)
                (let ((tool-messages (list message)))
                  (loop while (and messages (eq (message-role (first messages)) :tool))
                        do (push (pop messages) tool-messages))
                  (let ((blocks (mapcar
                                 (lambda (tool-message)
                                   (let ((id (%require-tool-call-id tool-message provider)))
                                     (make-json-object
                                      (list (cons "type" "tool_result")
                                            (cons "tool_use_id" id)
                                            (cons "content"
                                                  (%message-block-text-for-wire
                                                   provider tool-message))))))
                                 (nreverse tool-messages))))
                    (push (make-json-object
                           (list (cons "role" "user")
                                 (cons "content" (make-json-array blocks))))
                          encoded))))
               (t
                (error 'provider-invalid-request-error
                       :provider-id (provider-id provider)
                       :kind :invalid-request
                       :code :invalid-message-role
                       :message (format nil "Unsupported message role ~S." (message-role message))))))
    (unless encoded
      (error 'provider-invalid-request-error
             :provider-id (provider-id provider)
             :kind :invalid-request
             :code :missing-conversation-messages
             :message "DeepSeek request requires at least one non-system message."))
    (make-json-array (nreverse encoded))))

(defun %deepseek-tools-json (request)
  (let ((tools (completion-request-tools request)))
    (when tools
      (make-json-array
       (mapcar (lambda (definition)
                 (make-json-object
                  (list (cons "name" (%tool-definition-wire-name definition))
                        (cons "description" (or (tool-definition-description definition) ""))
                        (cons "input_schema" (%tool-definition-json-schema definition)))))
               tools)))))

(defun %deepseek-request-body (provider request stream-p)
  (let ((entries (list (cons "model" (completion-request-model request))
                       (cons "max_tokens"
                             (or (completion-request-max-tokens request)
                                 (%http-provider-default-max-tokens provider)))
                       (cons "stream" (if stream-p :true :false)))))
    (let ((system (%deepseek-system-text (completion-request-messages request))))
      (when system
        (push (cons "system" system) entries)))
    (push (cons "messages" (%deepseek-messages-json provider request)) entries)
    (when (completion-request-temperature request)
      (push (cons "temperature" (completion-request-temperature request)) entries))
    (let ((tools (%deepseek-tools-json request)))
      (when tools
        (push (cons "tools" tools) entries)))
    (json-encode (make-json-object (nreverse entries)))))

;;; Response decoding

(defun %deepseek-decode-json (provider body secret)
  (let ((decoded (handler-case (json-decode body)
                   (json-error (condition)
                     (%provider-unexpected-response
                      provider
                      (format nil "Invalid JSON response: ~A" (json-error-message condition))
                      :code :malformed-response
                      :secret secret)))))
    (unless (json-object-p decoded)
      (%provider-unexpected-response provider
                                     "Provider response JSON must be an object."
                                     :code :malformed-response
                                     :secret secret))
    decoded))

(defun %deepseek-usage-from-object (object &key base-prompt base-completion)
  (let ((prompt (and (json-object-p object)
                     (let ((value (json-object-get object "input_tokens")))
                       (if (integerp value) value base-prompt))))
        (completion (and (json-object-p object)
                         (let ((value (json-object-get object "output_tokens")))
                           (if (integerp value) value base-completion)))))
    (when (or prompt completion)
      (handler-case (make-token-usage :prompt-tokens prompt :completion-tokens completion)
        (error () nil)))))

(defun %deepseek-tool-call-name-symbol (request provider name)
  (%tool-name-symbol request name provider))

(defun %deepseek-input-to-plist (provider request name object)
  (cond
    ((null object) nil)
    ((and (eq object :null)) nil)
    ((json-object-p object)
     (let ((definition (%find-tool-definition request name)))
       (%json-object-to-plist object provider :tool-definition definition)))
    (t
     (error 'provider-response-error
            :provider-id (provider-id provider)
            :kind :response
            :code :malformed-tool-arguments
            :message "DeepSeek tool_use input must be a JSON object."))))

(defun %deepseek-content-block-to-content (provider request content)
  (unless (json-object-p content)
    (%provider-unexpected-response provider
                                   "DeepSeek content block must be an object."
                                   :code :malformed-response))
  (let ((type (json-object-get content "type")))
    (unless (stringp type)
      (%provider-unexpected-response provider
                                     "DeepSeek content block is missing its type."
                                     :code :malformed-response))
    (cond
      ((string= type "text")
       (let ((text (json-object-get content "text")))
         (unless (stringp text)
           (%provider-unexpected-response provider
                                          "DeepSeek text block is missing text."
                                          :code :malformed-response))
         (make-text-block text)))
      ((or (string= type "thinking") (string= type "reasoning"))
       (let ((text (or (json-object-get content "thinking")
                       (json-object-get content "text")
                       (json-object-get content "reasoning"))))
         (unless (stringp text)
           (%provider-unexpected-response provider
                                          "DeepSeek thinking block is missing text."
                                          :code :malformed-response))
         (make-reasoning-block text)))
      ((string= type "tool_use")
       (let ((id (json-object-get content "id"))
             (name (json-object-get content "name")))
         (unless (and (stringp id) (plusp (length id)))
           (%provider-unexpected-response provider
                                          "DeepSeek tool_use block is missing id."
                                          :code :malformed-response))
         (unless (and (stringp name) (plusp (length name)))
           (%provider-unexpected-response provider
                                          "DeepSeek tool_use block is missing name."
                                          :code :malformed-response))
         (let* ((symbol (%deepseek-tool-call-name-symbol request provider name))
                (arguments (%deepseek-input-to-plist provider request name
                                                     (json-object-get content "input" nil))))
           (make-tool-call-block
            :tool-call (make-tool-call :id id :name symbol :arguments arguments)))))
      ((string= type "redacted_thinking")
       nil)
      (t
       (%provider-unexpected-response provider
                                      (format nil "Unknown DeepSeek content block type ~S." type)
                                      :code :malformed-response)))))

(defun %deepseek-parse-stop-reason (provider stop-reason has-tool-call)
  (when (%json-null-p stop-reason)
    (return-from %deepseek-parse-stop-reason (if has-tool-call :tool-calls :stop)))
  (cond
    ((not (stringp stop-reason))
     (%provider-unexpected-response provider
                                    "DeepSeek stop_reason must be a string."
                                    :code :malformed-response))
    ((member stop-reason '("end_turn" "stop_sequence" "pause_turn") :test #'string=)
     :stop)
    ((string= stop-reason "refusal") :refusal)
    ((string= stop-reason "tool_use") :tool-calls)
    ((string= stop-reason "max_tokens") :length)
    (t :unknown)))

(defun %deepseek-response-error-condition (provider object secret)
  (let* ((error-object (json-object-get object "error"))
         (type-string (and (json-object-p error-object)
                           (let ((value (or (json-object-get error-object "type")
                                            (json-object-get error-object "code"))))
                             (and value (format nil "~A" value)))))
         (message (%sanitize-provider-text
                   (or (%json-object-message error-object)
                       "DeepSeek returned an error response.")
                   secret))
         (kind (cond
                 ((and type-string (search "rate" (string-downcase type-string))) :rate-limit)
                 ((and type-string (or (search "auth" (string-downcase type-string))
                                       (search "permission" (string-downcase type-string))))
                  :authentication)
                 ((and type-string (or (search "overload" (string-downcase type-string))
                                       (search "api_error" (string-downcase type-string))))
                  :transient)
                 ((and type-string (or (search "invalid" (string-downcase type-string))
                                       (search "request" (string-downcase type-string))))
                  (if (%context-overflow-message-p message) :context-overflow :invalid-request))
                 (t :response))))
    (make-provider-error kind (provider-id provider)
                         :message message
                         :code (%keywordify-code type-string))))

(defun %deepseek-check-error-object (provider object secret)
  (when (json-object-p object)
    (let ((type (json-object-get object "type"))
          (error-object (json-object-get object "error")))
      (when (or (and (stringp type) (string= type "error"))
                (and error-object
                     (not (%json-null-p error-object))
                     (not (stringp error-object))))
        (error (%deepseek-response-error-condition provider object secret)))))
  object)

(defun %deepseek-parse-completion-response (provider request body secret)
  (let* ((decoded (%deepseek-decode-json provider body secret)))
    (%deepseek-check-error-object provider decoded secret)
    (let ((content (json-object-get decoded "content")))
      (unless (json-array-p content)
        (%provider-unexpected-response provider
                                       "DeepSeek response is missing content array."
                                       :code :malformed-response
                                       :secret secret))
      (let ((blocks '())
            (has-tool-call nil))
        (dolist (item (json-array-items content))
          (let ((block (%deepseek-content-block-to-content provider request item)))
            (when block
              (when (typep block 'tool-call-block)
                (setf has-tool-call t))
              (push block blocks))))
        (setf blocks (nreverse blocks))
        (let* ((message (if blocks
                            (make-assistant-message-from-blocks blocks)
                            (make-assistant-message "")))
               (finish (%deepseek-parse-stop-reason
                        provider (json-object-get decoded "stop_reason") has-tool-call))
               (model (let ((value (json-object-get decoded "model")))
                        (if (and (stringp value) (plusp (length value)))
                            value
                            (completion-request-model request))))
               (usage (%deepseek-usage-from-object (json-object-get decoded "usage"))))
          (let ((response-id (let ((value (json-object-get decoded "id")))
                               (and (stringp value) (plusp (length value)) value)))
                (raw-stop (let ((value (json-object-get decoded "stop_reason")))
                            (and (not (%json-null-p value))
                                 (if (stringp value) value (princ-to-string value))))))
            (make-completion-response
             :response-id response-id
             :message message
             :finish-reason finish
             :model model
             :provider-id (provider-id provider)
             :usage usage
             :extensions (when raw-stop (list :provider-finish-reason raw-stop)))))))))

(defmethod provider-complete ((provider deepseek-provider) request)
  (check-type request completion-request)
  (%provider-diagnostic-request provider :complete)
  (let* ((secret (%provider-resolve-secret provider))
         (body (%deepseek-request-body provider request nil))
         (response (%provider-send-request provider body :secret secret)))
    (unless (<= 200 (http-response-status response) 299)
      (error (%map-http-provider-error provider response
                                       (http-response-body response)
                                       :secret secret)))
    (%provider-diagnostic-response provider :complete (http-response-status response))
    (%deepseek-parse-completion-response provider request
                                         (http-response-body response)
                                         secret)))

;;; Streaming translation

(defstruct (deepseek-block-state
            (:constructor %make-deepseek-block-state
                (&key index type tool-call-id tool-call-name start-input partial-json)))
  index
  type
  (tool-call-id nil)
  (tool-call-name nil)
  (start-input nil)
  (partial-json "")
  (open-p t))

(defclass deepseek-stream (sse-http-stream)
  ((blocks :initform (make-hash-table :test #'eql)
           :accessor %deepseek-stream-blocks)
  (model :initform nil
         :accessor %deepseek-stream-model)
  (prompt-tokens :initform nil
                 :accessor %deepseek-stream-prompt-tokens)
  (completion-tokens :initform nil
                     :accessor %deepseek-stream-completion-tokens)
  (stop-reason :initform nil
               :accessor %deepseek-stream-stop-reason)
  (saw-message-start-p :initform nil
                       :accessor %deepseek-stream-saw-message-start-p)
  (saw-message-stop-p :initform nil
                      :accessor %deepseek-stream-saw-message-stop-p)
  (tool-call-seen-p :initform nil
                    :accessor %deepseek-stream-tool-call-seen-p)))

(defun %deepseek-require-object (stream object description &key code)
  (unless (json-object-p object)
    (%sse-fail stream (format nil "DeepSeek stream ~A must be a JSON object." description)
               :code (or code :malformed-stream)))
  object)

(defun %deepseek-stream-require-block (stream index)
  (let ((state (gethash index (%deepseek-stream-blocks stream))))
    (unless state
      (%sse-fail stream (format nil "DeepSeek stream references unknown block index ~S." index)
                 :code :malformed-stream))
    state))

(defun %deepseek-handle-message-start (stream data)
  (let ((message (json-object-get data "message")))
    (%deepseek-require-object stream message "message_start.message")
    (let ((model (json-object-get message "model"))
          (usage (json-object-get message "usage")))
      (when (and (stringp model) (plusp (length model)))
        (setf (%deepseek-stream-model stream) model))
      (when (json-object-p usage)
        (let ((input (json-object-get usage "input_tokens"))
              (output (json-object-get usage "output_tokens")))
          (when (integerp input)
            (setf (%deepseek-stream-prompt-tokens stream) input))
          (when (integerp output)
            (setf (%deepseek-stream-completion-tokens stream) output)))))
    (setf (%deepseek-stream-saw-message-start-p stream) t)
    nil))

(defun %deepseek-handle-content-block-start (stream data)
  (let* ((index (json-object-get data "index"))
         (content-block (json-object-get data "content_block"))
         (type (and (json-object-p content-block)
                    (json-object-get content-block "type"))))
    (unless (and (integerp index) (>= index 0))
      (%sse-fail stream "DeepSeek content_block_start requires a non-negative index."
                 :code :malformed-stream))
    (when (gethash index (%deepseek-stream-blocks stream))
      (%sse-fail stream (format nil "DeepSeek reused content block index ~D." index)
                 :code :malformed-stream))
    (%deepseek-require-object stream content-block "content_block")
    (unless (stringp type)
      (%sse-fail stream "DeepSeek content_block is missing type." :code :malformed-stream))
    (cond
      ((string= type "text")
       (let ((state (%make-deepseek-block-state :index index :type :text)))
         (setf (gethash index (%deepseek-stream-blocks stream)) state)
         (let ((initial (json-object-get content-block "text")))
           (unless (%json-null-p initial)
             (unless (stringp initial)
               (%sse-fail stream "DeepSeek text block text must be a string."
                          :code :malformed-stream)))
           (let ((events (list (make-block-start index :text))))
             (when (and (stringp initial) (plusp (length initial)))
               (setf events (append events
                                    (list (make-text-delta initial :block-index index)))))
             events))))
      ((string= type "thinking")
       (let ((state (%make-deepseek-block-state :index index :type :reasoning)))
         (setf (gethash index (%deepseek-stream-blocks stream)) state)
         (let ((initial (json-object-get content-block "thinking")))
           (unless (%json-null-p initial)
             (unless (stringp initial)
               (%sse-fail stream "DeepSeek thinking block thinking must be a string."
                          :code :malformed-stream)))
           (let ((events (list (make-block-start index :reasoning))))
             (when (and (stringp initial) (plusp (length initial)))
               (setf events (append events
                                    (list (make-reasoning-delta initial :block-index index)))))
             events))))
      ((string= type "tool_use")
       (let ((id (json-object-get content-block "id"))
             (name (json-object-get content-block "name"))
             (input (json-object-get content-block "input" :null)))
         (unless (and (stringp id) (plusp (length id)))
           (%sse-fail stream "DeepSeek tool_use block requires a non-empty id."
                      :code :malformed-stream))
         (unless (and (stringp name) (plusp (length name)))
           (%sse-fail stream "DeepSeek tool_use block requires a non-empty name."
                      :code :malformed-stream))
         (let* ((request (%sse-stream-request stream))
                (symbol (%tool-name-symbol request name (%sse-stream-provider stream)))
                (state (%make-deepseek-block-state :index index :type :tool-call
                                                   :tool-call-id id
                                                   :tool-call-name symbol
                                                   :start-input input)))
           (setf (gethash index (%deepseek-stream-blocks stream)) state)
           (setf (%deepseek-stream-tool-call-seen-p stream) t)
           (list (make-block-start index :tool-call
                                   :metadata (list :tool-call-id id
                                                   :tool-call-name symbol))
                 (make-tool-call-delta :block-index index
                                       :tool-call-id id
                                       :tool-call-name symbol)))))
      (t
       (%sse-fail stream (format nil "Unknown DeepSeek content block type ~S." type)
                  :code :malformed-stream)))))

(defun %deepseek-handle-content-block-delta (stream data)
  (let* ((index (json-object-get data "index"))
         (delta (json-object-get data "delta"))
         (delta-type (and (json-object-p delta)
                          (json-object-get delta "type"))))
    (unless (integerp index)
      (%sse-fail stream "DeepSeek content_block_delta requires an index."
                 :code :malformed-stream))
    (%deepseek-require-object stream delta "content_block_delta.delta")
    (unless (stringp delta-type)
      (%sse-fail stream "DeepSeek delta is missing type." :code :malformed-stream))
    (let ((state (%deepseek-stream-require-block stream index)))
      (unless (slot-value state 'open-p)
        (%sse-fail stream (format nil "DeepSeek delta targets closed block ~D." index)
                   :code :malformed-stream))
      (cond
        ((string= delta-type "text_delta")
         (unless (eq (slot-value state 'type) :text)
           (%sse-fail stream "DeepSeek text_delta targets a non-text block."
                      :code :malformed-stream))
         (let ((text (json-object-get delta "text")))
           (unless (stringp text)
             (%sse-fail stream "DeepSeek text_delta text must be a string."
                        :code :malformed-stream))
           (list (make-text-delta text :block-index index))))
        ((or (string= delta-type "thinking_delta") (string= delta-type "reasoning_delta"))
         (unless (eq (slot-value state 'type) :reasoning)
           (%sse-fail stream "DeepSeek thinking_delta targets a non-reasoning block."
                      :code :malformed-stream))
         (let ((text (or (json-object-get delta "thinking")
                         (json-object-get delta "text"))))
           (unless (stringp text)
             (%sse-fail stream "DeepSeek thinking_delta text must be a string."
                        :code :malformed-stream))
           (list (make-reasoning-delta text :block-index index))))
        ((string= delta-type "input_json_delta")
         (unless (eq (slot-value state 'type) :tool-call)
           (%sse-fail stream "DeepSeek input_json_delta targets a non-tool block."
                      :code :malformed-stream))
         (let ((partial (json-object-get delta "partial_json")))
           (unless (stringp partial)
             (%sse-fail stream "DeepSeek input_json_delta partial_json must be a string."
                        :code :malformed-stream))
           (setf (slot-value state 'partial-json)
                 (concatenate 'string
                              (slot-value state 'partial-json)
                              partial)))
         nil)
        ((string= delta-type "signature_delta")
         nil)
        (t
         (%sse-fail stream (format nil "Unknown DeepSeek delta type ~S." delta-type)
                    :code :malformed-stream))))))

(defun %deepseek-parse-accumulated-tool-input (stream state)
  (let* ((partial (slot-value state 'partial-json))
         (start-input (slot-value state 'start-input))
         (provider (%sse-stream-provider stream))
         (request (%sse-stream-request stream))
         (name-string nil))
    (setf name-string (string-downcase (symbol-name (slot-value state 'tool-call-name))))
    (cond
      ((plusp (length partial))
       (let ((decoded (handler-case (json-decode partial)
                        (json-error (condition)
                          (%sse-fail stream
                                     (format nil "Malformed streamed tool arguments JSON: ~A"
                                             (json-error-message condition))
                                     :code :malformed-tool-arguments)))))
         (%deepseek-input-to-plist provider request name-string decoded)))
      ((json-object-p start-input)
       (%deepseek-input-to-plist provider request name-string start-input))
      ((or (null start-input) (eq start-input :null))
       nil)
      (t
       (%sse-fail stream "DeepSeek tool_use input must be a JSON object."
                  :code :malformed-tool-arguments)))))

(defun %deepseek-handle-content-block-stop (stream data)
  (let ((index (json-object-get data "index")))
    (unless (integerp index)
      (%sse-fail stream "DeepSeek content_block_stop requires an index."
                 :code :malformed-stream))
    (let ((state (%deepseek-stream-require-block stream index)))
      (when (not (slot-value state 'open-p))
        (%sse-fail stream (format nil "DeepSeek content block ~D was stopped twice." index)
                   :code :malformed-stream))
      (setf (slot-value state 'open-p) nil)
      (let ((type (slot-value state 'type)))
        (cond
          ((eq type :text)
           (list (make-block-end index :text)))
          ((eq type :reasoning)
           (list (make-block-end index :reasoning)))
          ((eq type :tool-call)
           (let ((arguments (%deepseek-parse-accumulated-tool-input stream state)))
             (list (make-tool-call-delta :block-index index
                                         :arguments-delta arguments)
                   (make-block-end index :tool-call))))
          (t
           (%sse-fail stream "DeepSeek content block has invalid state."
                      :code :malformed-stream)))))))

(defun %deepseek-handle-message-delta (stream data)
  (let* ((delta (json-object-get data "delta"))
         (usage (json-object-get data "usage")))
    (when delta
      (%deepseek-require-object stream delta "message_delta.delta")
      (let ((stop-reason (json-object-get delta "stop_reason")))
        (when (not (%json-null-p stop-reason))
          (setf (%deepseek-stream-stop-reason stream)
                (%deepseek-parse-stop-reason
                 (%sse-stream-provider stream) stop-reason
                 (%deepseek-stream-tool-call-seen-p stream))))))
    (when (json-object-p usage)
      (let ((input (json-object-get usage "input_tokens"))
            (output (json-object-get usage "output_tokens")))
        (when (integerp input)
          (setf (%deepseek-stream-prompt-tokens stream) input))
        (when (integerp output)
          (setf (%deepseek-stream-completion-tokens stream) output))))
    nil))

(defun %deepseek-handle-message-stop (stream data)
  (declare (ignore data))
  (maphash (lambda (index state)
             (declare (ignore index))
             (when (slot-value state 'open-p)
               (%sse-fail stream "DeepSeek message_stop arrived with an open content block."
                          :code :malformed-stream)))
           (%deepseek-stream-blocks stream))
  (let* ((prompt (%deepseek-stream-prompt-tokens stream))
         (completion (%deepseek-stream-completion-tokens stream))
         (usage (when (or prompt completion)
                  (handler-case (make-token-usage :prompt-tokens prompt
                                                  :completion-tokens completion)
                    (error () nil))))
         (finish (or (%deepseek-stream-stop-reason stream)
                     (if (%deepseek-stream-tool-call-seen-p stream) :tool-calls :stop)))
         (events '()))
    (when usage
      (push (make-usage-event usage) events))
    (push (make-stream-finish :finish-reason finish :usage usage) events)
    (setf (%deepseek-stream-saw-message-stop-p stream) t)
    (%sse-stream-mark-terminal stream)
    (nreverse events)))

(defun %deepseek-handle-error-event (stream data)
  (let* ((provider (%sse-stream-provider stream))
         (secret (%sse-stream-secret stream))
         (condition (%deepseek-response-error-condition provider data secret)))
    (error condition)))

(defun %deepseek-event-type (stream data)
  (let ((type (json-object-get data "type")))
    (unless (and (stringp type) (plusp (length type)))
      (%sse-fail stream "DeepSeek SSE data object is missing its type."
                 :code :malformed-stream))
    type))

(defmethod %sse-dispatch-event ((stream deepseek-stream) event-name data)
  (declare (ignore event-name))
  (let* ((decoded (%sse-decode-json stream data))
         (data (%deepseek-require-object stream decoded "event payload")))
    (let ((type (%deepseek-event-type stream data)))
      (cond
        ((string= type "ping") nil)
        ((string= type "message_start") (%deepseek-handle-message-start stream data))
        ((string= type "content_block_start") (%deepseek-handle-content-block-start stream data))
        ((string= type "content_block_delta") (%deepseek-handle-content-block-delta stream data))
        ((string= type "content_block_stop") (%deepseek-handle-content-block-stop stream data))
        ((string= type "message_delta") (%deepseek-handle-message-delta stream data))
        ((string= type "message_stop") (%deepseek-handle-message-stop stream data))
        ((string= type "error") (%deepseek-handle-error-event stream data))
        (t
         (%sse-fail stream (format nil "Unknown DeepSeek SSE event type ~S." type)
                    :code :malformed-stream))))))

(defmethod provider-stream ((provider deepseek-provider) request)
  (check-type request completion-request)
  (%provider-diagnostic-request provider :stream)
  (let* ((secret (%provider-resolve-secret provider))
         (body (%deepseek-request-body provider request t))
         (http-stream (%provider-open-request-stream provider body :secret secret))
         (status (http-stream-status http-stream)))
    (unless (<= 200 status 299)
      (let* ((headers (http-stream-headers http-stream))
             (url (http-stream-url http-stream))
             (response-body
               (handler-case
                   (let ((lines '()))
                     (loop for line = (http-stream-next-line http-stream)
                           while line do (push line lines))
                     (join-response-lines (nreverse lines)))
                 (error () ""))))
        (ailh-kernel:with-cleanup-errors-ignored
       (http-stream-close http-stream))
        (error (%map-http-provider-error provider
                                         (make-instance 'http-response
                                                        :status status
                                                        :headers headers
                                                        :body response-body
                                                        :url url)
                                         response-body
                                         :secret secret))))
    (%provider-diagnostic-response provider :stream status)
    (make-instance 'deepseek-stream
                   :provider provider
                   :http-stream http-stream
                   :request request
                   :secret secret)))
