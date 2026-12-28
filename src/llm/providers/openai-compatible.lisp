(in-package #:ailh-llm-providers)

(defclass openai-compatible-provider (http-llm-provider)
  ((include-stream-usage-p :initarg :include-stream-usage-p
                           :initform t
                           :reader %openai-provider-include-stream-usage-p)
   (reasoning-effort :initarg :reasoning-effort
                     :initform nil
                     :reader %openai-provider-reasoning-effort))
  (:documentation "OpenAI-compatible chat completions HTTP/SSE provider adapter."))

(defmethod initialize-instance :after ((provider openai-compatible-provider) &key)
  (unless (member (%openai-provider-include-stream-usage-p provider) '(t nil))
    (error 'invalid-provider-config
           :reason "OpenAI-compatible include-stream-usage must be T or NIL."))
  (let ((effort (%normalize-reasoning-effort (%openai-provider-reasoning-effort provider))))
    (setf (slot-value provider 'reasoning-effort) effort)))

(defmethod %provider-kind ((provider openai-compatible-provider))
  (declare (ignore provider))
  :openai-compatible)

(defmethod provider-adapter-features ((provider openai-compatible-provider))
  (if (%openai-provider-reasoning-effort provider)
      (append (call-next-method) (list :reasoning-effort))
      (call-next-method)))

(defmethod provider-config-summary ((provider openai-compatible-provider))
  (let ((effort (%openai-provider-reasoning-effort provider)))
    (append (call-next-method)
            (list :reasoning-effort (when effort
                                      (intern (string-upcase effort) :keyword))))))

(defun make-openai-compatible-provider (&key
                                          (id :openai-compatible)
                                          (base-url "https://api.openai.com/v1")
                                          (endpoint "/chat/completions")
                                          (model "gpt-4o-mini")
                                          (credential-reference
                                           (make-environment-credential-reference
                                            :variable "OPENAI_API_KEY"))
                                          (credential-provider
                                           (make-environment-credential-provider))
                                          (transport (make-curl-http-transport))
                                          (timeout 60)
                                          (idle-timeout 30)
                                          headers
                                          attribution-headers
                                          model-capabilities
                                          diagnostics
                                          (auth-header-name "Authorization")
                                          (auth-prefix "Bearer ")
                                          (default-max-tokens 4096)
                                          (include-stream-usage t)
                                          (reasoning-effort nil))
  "Create an OpenAI-compatible chat completions provider adapter.

BASE-URL, ENDPOINT, and MODEL are explicit configuration. Credentials are
always resolved from a credential reference, never from raw secret strings."
  (make-instance 'openai-compatible-provider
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
                 :include-stream-usage-p include-stream-usage
                 :reasoning-effort reasoning-effort))

;;; Request encoding

(defun %openai-tool-call-json (call)
  (make-json-object
   (list (cons "id" (tool-call-id call))
         (cons "type" "function")
         (cons "function"
               (make-json-object
                (list (cons "name" (string-downcase (symbol-name (tool-call-name call))))
                      (cons "arguments" (json-encode (%tool-arguments-to-json
                                                      (tool-call-arguments call))))))))))

(defun %openai-text-part (text)
  (make-json-object (list (cons "type" "text")
                          (cons "text" text))))

(defun %openai-image-part (block)
  (let ((url (if (image-block-data block)
                 (format nil "data:~A;base64,~A"
                         (or (image-block-media-type block) "image/png")
                         (image-block-data block))
                 (image-block-uri block))))
    (make-json-object
     (list (cons "type" "image_url")
           (cons "image_url"
                 (make-json-object (list (cons "url" url))))))))

(defun %openai-file-part (block)
  (if (file-block-data block)
      (make-json-object
       (list (cons "type" "file")
             (cons "file"
                   (make-json-object
                    (list (cons "filename"
                                (or (file-block-name block) "attachment.bin"))
                          (cons "file_data"
                                (format nil "data:~A;base64,~A"
                                        (or (file-block-media-type block)
                                            "application/octet-stream")
                                        (file-block-data block))))))))
      (%openai-text-part
       (format nil "[file attachment: ~A (~A, ~D bytes)]"
               (or (file-block-name block) "attachment")
               (or (file-block-media-type block) "application/octet-stream")
               (or (file-block-size block) 0)))))

(defun %openai-document-part (block)
  (if (document-block-data block)
      (make-json-object
       (list (cons "type" "file")
             (cons "file"
                   (make-json-object
                    (list (cons "filename"
                                (or (document-block-filename block) "document.bin"))
                          (cons "file_data"
                                (format nil "data:~A;base64,~A"
                                        (or (document-block-media-type block)
                                            "application/octet-stream")
                                        (document-block-data block))))))))
      (%openai-text-part
       (or (document-block-text-extraction block)
           (format nil "[document: ~A (~A, ~D bytes)]"
                   (or (document-block-filename block) "document")
                   (or (document-block-media-type block) "application/octet-stream")
                   (or (document-block-size block) 0))))))

(defun %openai-audio-format (block)
  (or (audio-block-format block)
      (let ((media-type (string-downcase (or (audio-block-media-type block) ""))))
        (cond
          ((search "wav" media-type) "wav")
          ((or (search "mpeg" media-type) (search "mp3" media-type)) "mp3")
          ((search "pcm" media-type) "pcm")
          ((search "opus" media-type) "opus")
          ((search "flac" media-type) "flac")
          (t nil)))))

(defun %openai-audio-part (provider block)
  (unless (and (audio-block-data block)
               (member (audio-block-mode block) '(:input :transcription) :test #'eq))
    (%unsupported-content-block-error provider block))
  (let ((format (%openai-audio-format block)))
    (unless format
      (%unsupported-content-block-error provider block))
    (make-json-object
     (list (cons "type" "input_audio")
           (cons "input_audio"
                 (make-json-object
                  (list (cons "data" (audio-block-data block))
                        (cons "format" format))))))))

(defun %openai-textual-block-part (block)
  (%openai-text-part
   (cond
     ((or (typep block 'refusal-block)
          (typep block 'untrusted-text-block))
      (content-block-text block))
     ((typep block 'json-block)
      (%json-block-wire-text block))
     (t (content-block-text block)))))

(defun %openai-user-content (provider message)
  (let ((blocks (message-content-blocks message))
        (text (%message-text-for-wire message)))
    (if blocks
        (let ((parts '())
              (has-text-block
                (some (lambda (block) (typep block 'text-block)) blocks)))
          (when (and (plusp (length text)) (not has-text-block))
            (push (%openai-text-part text) parts))
          (dolist (block blocks)
            (cond
              ((typep block 'text-block)
               (push (%openai-text-part (text-block-text block)) parts))
              ((typep block 'image-block)
               (push (%openai-image-part block) parts))
              ((typep block 'file-block)
               (push (%openai-file-part block) parts))
              ((typep block 'document-block)
               (push (%openai-document-part block) parts))
              ((typep block 'audio-block)
               (push (%openai-audio-part provider block) parts))
              ((or (typep block 'refusal-block)
                   (typep block 'untrusted-text-block)
                   (typep block 'json-block))
               (push (%openai-textual-block-part block) parts))
              (t
               (%unsupported-content-block-error provider block))))
          (make-json-array (nreverse parts)))
        text)))

(defun %openai-assistant-content-text (provider message)
  (let ((blocks (message-content-blocks message)))
    (if blocks
        (with-output-to-string (output)
          (dolist (block blocks)
            (cond
              ((typep block 'text-block)
               (write-string (text-block-text block) output))
              ((typep block 'reasoning-block)
               nil)
              ((typep block 'tool-call-block)
               nil)
              ((or (typep block 'refusal-block)
                   (typep block 'untrusted-text-block))
               (write-string (content-block-text block) output))
              ((typep block 'json-block)
               (write-string (%json-block-wire-text block) output))
              (t
               (%unsupported-content-block-error provider block)))))
        (%message-text-for-wire message))))

(defun %openai-assistant-tool-calls (message)
  (or (message-tool-calls message)
      (mapcar #'tool-call-block-tool-call
              (remove-if-not (lambda (block) (typep block 'tool-call-block))
                             (message-content-blocks message)))))

(defun %openai-message-json (provider request message)
  (declare (ignore request))
  (let ((role (message-role message)))
    (cond
      ((member role '(:system :developer) :test #'eq)
       (make-json-object (list (cons "role" "system")
                               (cons "content" (%message-text-for-wire message)))))
      ((eq role :user)
       (make-json-object (list (cons "role" "user")
                               (cons "content" (%openai-user-content provider message)))))
      ((eq role :assistant)
       (let* ((tool-calls (%openai-assistant-tool-calls message))
              (content (%openai-assistant-content-text provider message))
              (entries (list (cons "role" "assistant"))))
         (if (or (plusp (length content)) (null tool-calls))
             (push (cons "content" content) entries)
             (push (cons "content" :null) entries))
         (when tool-calls
           (push (cons "tool_calls"
                       (make-json-array (mapcar #'%openai-tool-call-json tool-calls)))
                 entries))
         (make-json-object (nreverse entries))))
      ((eq role :tool)
       (make-json-object
        (list (cons "role" "tool")
              (cons "tool_call_id" (%require-tool-call-id message provider))
              (cons "content" (%message-block-text-for-wire provider message)))))
      (t
       (error 'provider-invalid-request-error
              :provider-id (provider-id provider)
              :kind :invalid-request
              :code :invalid-message-role
              :message (format nil "Unsupported message role ~S." role))))))

(defun %openai-messages-json (provider request)
  (make-json-array (mapcar (lambda (message)
                             (%openai-message-json provider request message))
                           (completion-request-messages request))))

(defun %openai-tools-json (request)
  (let ((tools (completion-request-tools request)))
    (when tools
      (make-json-array
       (mapcar (lambda (definition)
                 (make-json-object
                  (list (cons "type" "function")
                        (cons "function"
                              (make-json-object
                               (list (cons "name" (%tool-definition-wire-name definition))
                                     (cons "description" (or (tool-definition-description definition) ""))
                                     (cons "parameters" (%tool-definition-json-schema definition))))))))
               tools)))))

(defun %openai-request-body (provider request stream-p)
  (let ((entries (list (cons "model" (completion-request-model request))
                       (cons "messages" (%openai-messages-json provider request))
                       (cons "stream" (if stream-p :true :false)))))
    (when (completion-request-temperature request)
      (push (cons "temperature" (completion-request-temperature request)) entries))
    (when (completion-request-max-tokens request)
      (push (cons "max_tokens" (completion-request-max-tokens request)) entries))
    (when (%openai-provider-reasoning-effort provider)
      (push (cons "reasoning_effort" (%openai-provider-reasoning-effort provider)) entries))
    (let ((tools (%openai-tools-json request)))
      (when tools
        (push (cons "tools" tools) entries)))
    (when (and stream-p (%openai-provider-include-stream-usage-p provider))
      (push (cons "stream_options"
                  (make-json-object (list (cons "include_usage" :true))))
            entries))
    (json-encode (make-json-object (nreverse entries)))))

;;; Shared response parsing

(defun %openai-decode-json (provider body secret)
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

(defun %openai-usage-from-object (provider object &key secret)
  (when (and object (not (%json-null-p object)))
    (unless (json-object-p object)
      (%provider-unexpected-response provider
                                     "Provider usage must be a JSON object."
                                     :code :malformed-response
                                     :secret secret))
    (let ((prompt (json-object-get object "prompt_tokens"))
          (completion (json-object-get object "completion_tokens"))
          (total (json-object-get object "total_tokens")))
      (dolist (entry (list (cons "prompt_tokens" prompt)
                           (cons "completion_tokens" completion)
                           (cons "total_tokens" total)))
        (unless (or (%json-null-p (cdr entry))
                    (and (integerp (cdr entry)) (>= (cdr entry) 0)))
          (%provider-unexpected-response provider
                                         (format nil "Provider usage ~A must be a non-negative integer."
                                                 (car entry))
                                         :code :malformed-response
                                         :secret secret)))
      (let ((prompt (unless (%json-null-p prompt) prompt))
            (completion (unless (%json-null-p completion) completion))
            (total (unless (%json-null-p total) total)))
        (when (or prompt completion total)
          (handler-case
              (if total
                  (make-token-usage :prompt-tokens prompt
                                    :completion-tokens completion
                                    :total-tokens total)
                  (make-token-usage :prompt-tokens prompt
                                    :completion-tokens completion))
            (error () nil)))))))

(defun %openai-error-kind (type-string code-string message)
  (let ((combined (string-downcase (format nil "~A ~A" (or type-string "") (or code-string "")))))
    (cond
      ((or (%context-overflow-message-p message)
           (and (or (search "context" combined) (search "token" combined))
                (or (search "length" combined) (search "limit" combined)
                    (search "exceed" combined))))
       :context-overflow)
      ((search "rate" combined) :rate-limit)
      ((or (search "auth" combined) (search "api_key" combined)
           (search "api-key" combined) (search "permission" combined))
       :authentication)
      ((or (search "invalid" combined) (search "bad_request" combined)
           (search "bad-request" combined))
       :invalid-request)
      ((search "timeout" combined) :timeout)
      ((or (search "overload" combined) (search "server" combined)
           (search "unavailable" combined) (search "internal" combined))
       :transient)
      (t :response))))

(defun %openai-response-error-condition (provider object secret &key status request-id retry-after)
  (let* ((error-object (json-object-get object "error"))
         (message-object (if (json-object-p error-object)
                             error-object
                             object))
         (type-raw (and (json-object-p error-object)
                        (or (json-object-get error-object "type")
                            (json-object-get error-object "code"))))
         (code-raw (and (json-object-p error-object)
                        (or (json-object-get error-object "code")
                            (json-object-get error-object "type"))))
         (type-string (and type-raw (if (stringp type-raw) type-raw (format nil "~A" type-raw))))
         (code-string (and code-raw (if (stringp code-raw) code-raw (format nil "~A" code-raw))))
         (message (%sanitize-provider-text
                   (or (%json-object-message error-object)
                       (%json-object-message message-object)
                       "OpenAI-compatible provider returned an error response.")
                   secret))
         (kind (%openai-error-kind type-string code-string message)))
    (make-provider-error kind (provider-id provider)
                         :message message
                         :status-code status
                         :retry-after retry-after
                         :code (or (%keywordify-code code-string)
                                   (%keywordify-code type-string)
                                   :provider-error)
                         :request-id request-id)))

(defun %openai-check-error-object (provider object secret &key status request-id retry-after)
  (when (json-object-p object)
    (let ((error-object (json-object-get object "error")))
      (when (and error-object (not (%json-null-p error-object)))
        (error (%openai-response-error-condition provider object secret
                                                 :status status
                                                 :request-id request-id
                                                 :retry-after retry-after)))))
  object)

(defun %openai-content-text (provider object &key secret)
  (cond
    ((%json-null-p object) nil)
    ((stringp object) object)
    ((json-array-p object)
     (with-output-to-string (output)
       (dolist (part (json-array-items object))
         (cond
           ((stringp part) (write-string part output))
           ((json-object-p part)
            (let ((type (json-object-get part "type"))
                  (text (json-object-get part "text")))
              (unless (stringp text)
                (setf text (json-object-get part "content")))
              (when (and (stringp type)
                         (member type '("text" "output_text" "input_text") :test #'string=))
                (unless (stringp text)
                  (%provider-unexpected-response provider
                                                 "Provider content part is missing text."
                                                 :code :malformed-response
                                                 :secret secret))
                (write-string text output))))
           (t
            (%provider-unexpected-response provider
                                           "Provider content part must be a string or object."
                                           :code :malformed-response
                                           :secret secret))))))
    (t
     (%provider-unexpected-response provider
                                    "Provider message content must be a string, array, or null."
                                    :code :malformed-response
                                    :secret secret))))

(defun %openai-parse-finish-reason (provider reason has-tool-call &key stream-p)
  (cond
    ((%json-null-p reason)
     (if stream-p nil (if has-tool-call :tool-calls :stop)))
    ((not (stringp reason))
     (%provider-unexpected-response provider
                                    "Provider finish_reason must be a string or null."
                                    :code :malformed-response))
    ((string= reason "stop") :stop)
    ((member reason '("tool_calls" "function_call") :test #'string=) :tool-calls)
    ((string= reason "length") :length)
    ((string= reason "content_filter") :content-filter)
    ((string= reason "refusal") :refusal)
    (t :unknown)))

(defun %openai-tool-calls-from-response (provider request tool-calls secret)
  (unless (%json-null-p tool-calls)
    (unless (json-array-p tool-calls)
      (%provider-unexpected-response provider
                                     "Provider tool_calls must be an array."
                                     :code :malformed-response
                                     :secret secret))
    (loop for item in (json-array-items tool-calls)
          collect
          (progn
            (unless (json-object-p item)
              (%provider-unexpected-response provider
                                             "Provider tool call must be an object."
                                             :code :malformed-response
                                             :secret secret))
            (let* ((id (json-object-get item "id"))
                   (function (json-object-get item "function"))
                   (name (and (json-object-p function)
                              (json-object-get function "name")))
                   (arguments (and (json-object-p function)
                                   (json-object-get function "arguments")))
                   (type (json-object-get item "type")))
              (unless (and (stringp id) (plusp (length id)))
                (%provider-unexpected-response provider
                                               "Provider tool call is missing id."
                                               :code :malformed-response
                                               :secret secret))
              (unless (or (%json-null-p type)
                          (and (stringp type) (string= type "function")))
                (%provider-unexpected-response provider
                                               (format nil "Unsupported provider tool call type ~S." type)
                                               :code :malformed-response
                                               :secret secret))
              (unless (and (json-object-p function)
                           (stringp name) (plusp (length name)))
                (%provider-unexpected-response provider
                                               "Provider tool call is missing function name."
                                               :code :malformed-response
                                               :secret secret))
              (unless (or (%json-null-p arguments) (stringp arguments))
                (%provider-unexpected-response provider
                                               "Provider tool call arguments must be a JSON string."
                                               :code :malformed-response
                                               :secret secret))
              (let* ((symbol (%tool-name-symbol request name provider))
                     (arguments-plist
                       (%tool-arguments-from-json-string
                        (if (%json-null-p arguments) "" arguments)
                        provider request symbol)))
                (make-tool-call :id id :name symbol :arguments arguments-plist)))))))

(defun %openai-parse-completion-response (provider request body secret)
  (let ((decoded (%openai-decode-json provider body secret)))
    (%openai-check-error-object provider decoded secret)
    (let ((choices (json-object-get decoded "choices")))
      (unless (and (json-array-p choices)
                   (plusp (length (json-array-items choices))))
        (%provider-unexpected-response provider
                                       "Provider response is missing choices."
                                       :code :malformed-response
                                       :secret secret))
      (let ((choice (first (json-array-items choices))))
        (unless (json-object-p choice)
          (%provider-unexpected-response provider
                                         "Provider choice must be an object."
                                         :code :malformed-response
                                         :secret secret))
        (let* ((message-object (json-object-get choice "message"))
               (delta-object (json-object-get choice "delta"))
               (payload (if (json-object-p message-object)
                            message-object
                            (if (json-object-p delta-object) delta-object nil)))
               (blocks '())
               (has-tool-call nil))
          (unless payload
            (%provider-unexpected-response provider
                                           "Provider choice is missing message."
                                           :code :malformed-response
                                           :secret secret))
          (let ((reasoning (or (json-object-get payload "reasoning_content")
                               (json-object-get payload "reasoning"))))
            (unless (%json-null-p reasoning)
              (unless (stringp reasoning)
                (%provider-unexpected-response provider
                                               "Provider reasoning content must be a string."
                                               :code :malformed-response
                                               :secret secret))
              (when (plusp (length reasoning))
                (push (make-reasoning-block reasoning) blocks))))
          (let ((refusal (json-object-get payload "refusal")))
            (unless (%json-null-p refusal)
              (unless (stringp refusal)
                (%provider-unexpected-response provider
                                               "Provider refusal content must be a string."
                                               :code :malformed-response
                                               :secret secret))
              (when (plusp (length refusal))
                (push (make-refusal-block refusal) blocks))))
          (let ((content (%openai-content-text provider
                                               (json-object-get payload "content")
                                               :secret secret)))
            (when (and content (plusp (length content)))
              (push (make-text-block content) blocks)))
          (let ((tool-calls (%openai-tool-calls-from-response
                             provider request (json-object-get payload "tool_calls") secret)))
            (when tool-calls
              (setf has-tool-call t)
              (dolist (call tool-calls)
                (push (make-tool-call-block :tool-call call) blocks))))
          (let* ((blocks (nreverse blocks))
                 (message (if blocks
                              (make-assistant-message-from-blocks blocks)
                              (make-assistant-message "")))
                 (finish (%openai-parse-finish-reason
                          provider (json-object-get choice "finish_reason")
                          has-tool-call))
                 (model (let ((value (json-object-get decoded "model")))
                          (if (and (stringp value) (plusp (length value)))
                              value
                              (completion-request-model request))))
                 (usage (%openai-usage-from-object
                         provider (json-object-get decoded "usage")
                         :secret secret)))
            (let ((response-id (let ((value (json-object-get decoded "id")))
                                 (and (stringp value) (plusp (length value)) value)))
                  (raw-finish (let ((value (json-object-get choice "finish_reason")))
                                (and (not (%json-null-p value))
                                     (if (stringp value) value (princ-to-string value))))))
              (make-completion-response
               :response-id response-id
               :message message
               :finish-reason finish
               :model model
               :provider-id (provider-id provider)
               :usage usage
               :extensions (when raw-finish
                             (list :provider-finish-reason raw-finish))))))))))

(defmethod provider-complete ((provider openai-compatible-provider) request)
  (check-type request completion-request)
  (%provider-diagnostic-request provider :complete)
  (let* ((secret (%provider-resolve-secret provider))
         (body (%openai-request-body provider request nil))
         (response (%provider-send-request provider body :secret secret)))
    (unless (<= 200 (http-response-status response) 299)
      (error (%map-http-provider-error provider response
                                       (http-response-body response)
                                       :secret secret)))
    (%provider-diagnostic-response provider :complete (http-response-status response))
    (%openai-parse-completion-response provider request
                                       (http-response-body response)
                                       secret)))

;;; Streaming translation

(defstruct (openai-tool-state
            (:constructor %make-openai-tool-state
                (&key openai-index block-index id name-string arguments-string open-p)))
  openai-index
  block-index
  (id nil)
  (name-string nil)
  (arguments-string "")
  (open-p t))

(defclass openai-compatible-stream (sse-http-stream)
  ((next-block-index :initform 0
                     :accessor %openai-stream-next-block-index)
  (tool-states :initform (make-hash-table :test #'eql)
               :accessor %openai-stream-tool-states)
  (tool-state-order :initform nil
                    :accessor %openai-stream-tool-state-order)
  (active-reasoning-index :initform nil
                          :accessor %openai-stream-active-reasoning-index)
  (active-text-index :initform nil
                     :accessor %openai-stream-active-text-index)
  (tool-call-seen-p :initform nil
                    :accessor %openai-stream-tool-call-seen-p)
  (finish-reason :initform nil
                 :accessor %openai-stream-finish-reason)
  (usage :initform nil
         :accessor %openai-stream-usage)
  (model :initform nil
         :accessor %openai-stream-model)))

(defun %openai-stream-allocate-block-index (stream)
  (prog1 (%openai-stream-next-block-index stream)
    (incf (%openai-stream-next-block-index stream))))

(defun %openai-stream-close-reasoning (stream)
  (when (%openai-stream-active-reasoning-index stream)
    (let ((index (%openai-stream-active-reasoning-index stream)))
      (setf (%openai-stream-active-reasoning-index stream) nil)
      (list (make-block-end index :reasoning)))))

(defun %openai-stream-close-text (stream)
  (when (%openai-stream-active-text-index stream)
    (let ((index (%openai-stream-active-text-index stream)))
      (setf (%openai-stream-active-text-index stream) nil)
      (list (make-block-end index :text)))))

(defun %openai-stream-close-content (stream)
  (append (%openai-stream-close-reasoning stream)
          (%openai-stream-close-text stream)))

(defun %openai-stream-finalize-tool (stream state)
  (when (slot-value state 'open-p)
    (setf (slot-value state 'open-p) nil)
    (let* ((provider (%sse-stream-provider stream))
           (request (%sse-stream-request stream))
           (id (slot-value state 'id))
           (name-string (slot-value state 'name-string))
           (arguments-string (slot-value state 'arguments-string)))
      (unless (and (stringp id) (plusp (length id)))
        (%sse-fail stream "OpenAI-compatible streamed tool call is missing id."
                   :code :malformed-stream))
      (unless (and (stringp name-string) (plusp (length name-string)))
        (%sse-fail stream "OpenAI-compatible streamed tool call is missing name."
                   :code :malformed-stream))
      (let* ((symbol (%tool-name-symbol request name-string provider))
             (arguments (%tool-arguments-from-json-string
                         arguments-string provider request symbol)))
        (list (make-tool-call-delta :block-index (slot-value state 'block-index)
                                    :tool-call-id id
                                    :tool-call-name symbol
                                    :arguments-delta arguments)
              (make-block-end (slot-value state 'block-index) :tool-call))))))

(defun %openai-stream-close-tools (stream)
  (let ((events '()))
    (dolist (state (%openai-stream-tool-state-order stream))
      (when (slot-value state 'open-p)
        (setf events (append events (%openai-stream-finalize-tool stream state)))))
    events))

(defun %openai-stream-close-all (stream)
  (append (%openai-stream-close-content stream)
          (%openai-stream-close-tools stream)))

(defun %openai-stream-append-tool-fragment (stream index id name arguments)
  (let* ((existing (gethash index (%openai-stream-tool-states stream)))
         (events '()))
    (unless (slot-value existing 'open-p)
      (%sse-fail stream (format nil "OpenAI-compatible tool call index ~D was closed." index)
                 :code :malformed-stream))
    (when (and (stringp id) (plusp (length id)))
      (let ((current (slot-value existing 'id)))
        (cond
          ((null current) (setf (slot-value existing 'id) id))
          ((not (string= current id))
           (%sse-fail stream "OpenAI-compatible tool call id changed mid-stream."
                      :code :malformed-stream)))))
    (when (and (stringp name) (plusp (length name)))
      (let ((current (slot-value existing 'name-string)))
        (cond
          ((null current) (setf (slot-value existing 'name-string) name))
          ((string= current name) nil)
          (t (setf (slot-value existing 'name-string)
                   (concatenate 'string current name))))))
    (when (stringp arguments)
      (setf (slot-value existing 'arguments-string)
            (concatenate 'string
                         (slot-value existing 'arguments-string)
                         arguments)))
    events))

(defun %openai-stream-ensure-tool-state (stream index)
  (let ((state (gethash index (%openai-stream-tool-states stream))))
    (if state
        (values state nil)
        (let* ((events (%openai-stream-close-content stream))
               (block-index (%openai-stream-allocate-block-index stream)))
          (setf state (%make-openai-tool-state :openai-index index
                                               :block-index block-index))
          (setf (gethash index (%openai-stream-tool-states stream)) state)
          (setf (%openai-stream-tool-state-order stream)
                (append (%openai-stream-tool-state-order stream) (list state)))
          (setf (%openai-stream-tool-call-seen-p stream) t)
          (setf events
                (append events
                        (list (make-block-start block-index :tool-call
                                                :metadata (list :tool-call-index index)))))
          (values state events)))))

(defun %openai-stream-process-tool-calls (stream tool-calls)
  (let ((events '()))
    (dolist (item (json-array-items tool-calls))
      (unless (json-object-p item)
        (%sse-fail stream "OpenAI-compatible tool call delta must be an object."
                   :code :malformed-stream))
      (let* ((index (json-object-get item "index"))
             (id (json-object-get item "id"))
             (function (json-object-get item "function"))
             (name (and (json-object-p function)
                        (json-object-get function "name")))
             (arguments (and (json-object-p function)
                             (json-object-get function "arguments"))))
        (unless (and (integerp index) (>= index 0))
          (%sse-fail stream "OpenAI-compatible tool call delta requires a non-negative index."
                     :code :malformed-stream))
        (unless (or (%json-null-p id) (stringp id))
          (%sse-fail stream "OpenAI-compatible tool call id must be a string."
                     :code :malformed-stream))
        (unless (or (%json-null-p name) (stringp name))
          (%sse-fail stream "OpenAI-compatible tool call name must be a string."
                     :code :malformed-stream))
        (unless (or (%json-null-p arguments) (stringp arguments))
          (%sse-fail stream "OpenAI-compatible tool call arguments must be a string."
                     :code :malformed-stream))
        (multiple-value-bind (state open-events)
            (%openai-stream-ensure-tool-state stream index)
          (declare (ignore state))
          (setf events (append events open-events))
          (%openai-stream-append-tool-fragment
           stream index
           (and (stringp id) id)
           (and (stringp name) name)
           (and (stringp arguments) arguments)))))
    events))

(defun %openai-stream-process-delta (stream delta)
  (let ((events '()))
    (let ((reasoning (or (json-object-get delta "reasoning_content")
                         (json-object-get delta "reasoning"))))
      (unless (%json-null-p reasoning)
        (unless (stringp reasoning)
          (%sse-fail stream "OpenAI-compatible reasoning delta must be a string."
                     :code :malformed-stream))
        (when (plusp (length reasoning))
          (setf events (append events (%openai-stream-close-text stream)))
          (unless (%openai-stream-active-reasoning-index stream)
            (let ((index (%openai-stream-allocate-block-index stream)))
              (setf (%openai-stream-active-reasoning-index stream) index)
              (setf events (append events (list (make-block-start index :reasoning))))))
          (setf events
                (append events
                        (list (make-reasoning-delta
                               reasoning
                               :block-index (%openai-stream-active-reasoning-index stream))))))))
    (let ((content (json-object-get delta "content")))
      (unless (%json-null-p content)
        (unless (stringp content)
          (%sse-fail stream "OpenAI-compatible content delta must be a string."
                     :code :malformed-stream))
        (when (plusp (length content))
          (setf events (append events (%openai-stream-close-reasoning stream)))
          (unless (%openai-stream-active-text-index stream)
            (let ((index (%openai-stream-allocate-block-index stream)))
              (setf (%openai-stream-active-text-index stream) index)
              (setf events (append events (list (make-block-start index :text))))))
          (setf events
                (append events
                        (list (make-text-delta
                               content
                               :block-index (%openai-stream-active-text-index stream))))))))
    (let ((tool-calls (json-object-get delta "tool_calls")))
      (unless (%json-null-p tool-calls)
        (unless (json-array-p tool-calls)
          (%sse-fail stream "OpenAI-compatible tool_calls delta must be an array."
                     :code :malformed-stream))
        (setf events (append events (%openai-stream-process-tool-calls stream tool-calls)))))
    events))

(defun %openai-stream-parse-choice (stream choice)
  (unless (json-object-p choice)
    (%sse-fail stream "OpenAI-compatible choice must be an object."
               :code :malformed-stream))
  (let ((events '()))
    (let ((delta (json-object-get choice "delta")))
      (unless (%json-null-p delta)
        (unless (json-object-p delta)
          (%sse-fail stream "OpenAI-compatible delta must be an object."
                     :code :malformed-stream))
        (setf events (append events (%openai-stream-process-delta stream delta)))))
    (let ((finish-raw (json-object-get choice "finish_reason")))
      (unless (%json-null-p finish-raw)
        (let ((finish (%openai-parse-finish-reason
                       (%sse-stream-provider stream)
                       finish-raw
                       (%openai-stream-tool-call-seen-p stream)
                       :stream-p t)))
          (when (and (%openai-stream-finish-reason stream)
                     (not (eq (%openai-stream-finish-reason stream) finish)))
            (%sse-fail stream "OpenAI-compatible finish_reason changed mid-stream."
                       :code :malformed-stream))
          (setf (%openai-stream-finish-reason stream) finish)
          (setf events (append events (%openai-stream-close-all stream))))))
    events))

(defun %openai-stream-handle-done (stream)
  (let* ((finish (or (%openai-stream-finish-reason stream)
                     (if (%openai-stream-tool-call-seen-p stream) :tool-calls :stop)))
         (events (%openai-stream-close-all stream))
         (usage (%openai-stream-usage stream)))
    (when usage
      (setf events (append events (list (make-usage-event usage)))))
    (setf events (append events
                         (list (make-stream-finish :finish-reason finish :usage usage))))
    (%sse-stream-mark-terminal stream)
    events))

(defmethod %sse-dispatch-event ((stream openai-compatible-stream) event-name data)
  (declare (ignore event-name))
  (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) data)))
    (if (string= trimmed "[DONE]")
        (%openai-stream-handle-done stream)
        (let* ((provider (%sse-stream-provider stream))
               (secret (%sse-stream-secret stream))
               (decoded (%sse-decode-json stream data)))
          (%openai-check-error-object provider decoded secret)
          (let ((events '()))
            (let ((model (json-object-get decoded "model")))
              (when (and (stringp model) (plusp (length model)))
                (setf (%openai-stream-model stream) model)))
            (let ((usage-object (json-object-get decoded "usage")))
              (when (and usage-object (not (%json-null-p usage-object)))
                (setf (%openai-stream-usage stream)
                      (%openai-usage-from-object provider usage-object :secret secret))))
            (let ((choices (json-object-get decoded "choices")))
              (unless (%json-null-p choices)
                (unless (json-array-p choices)
                  (%sse-fail stream "OpenAI-compatible choices must be an array."
                             :code :malformed-stream))
                (let* ((items (json-array-items choices))
                       (choice (find 0 items
                                     :key (lambda (item)
                                            (and (json-object-p item)
                                                 (json-object-get item "index")))
                                     :test #'eql)))
                  (unless choice
                    (when items (setf choice (first items))))
                  (when choice
                    (setf events (append events (%openai-stream-parse-choice stream choice)))))))
            events)))))

(defmethod provider-stream ((provider openai-compatible-provider) request)
  (check-type request completion-request)
  (%provider-diagnostic-request provider :stream)
  (let* ((secret (%provider-resolve-secret provider))
         (body (%openai-request-body provider request t))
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
    (make-instance 'openai-compatible-stream
                   :provider provider
                   :http-stream http-stream
                   :request request
                   :secret secret)))
