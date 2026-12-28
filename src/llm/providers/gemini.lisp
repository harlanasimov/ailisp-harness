(in-package #:ailh-llm-providers)

;;; Gemini generateContent HTTP/SSE provider adapter

(defun gemini-default-model-capabilities ()
  "Return a fresh advisory capability catalog for common Gemini models."
  (list
   (make-model-capability :model "gemini-2.0-flash"
                          :context-window 1048576
                          :max-output-tokens 8192
                          :supports-streaming-p t
                          :supports-tools-p t
                          :supports-reasoning-p t
                          :supports-images-p t
                          :supports-files-p t
                          :supports-audio-p t
                          :supports-video-p t
                          :supports-documents-p t
                          :metadata (list :source :advisory :provider :gemini))
   (make-model-capability :model "gemini-2.5-pro"
                          :context-window 1048576
                          :max-output-tokens 65536
                          :supports-streaming-p t
                          :supports-tools-p t
                          :supports-reasoning-p t
                          :supports-images-p t
                          :supports-files-p t
                          :supports-audio-p t
                          :supports-video-p t
                          :supports-documents-p t
                          :metadata (list :source :advisory :provider :gemini))))

(defclass gemini-provider (http-llm-provider) ()
  (:documentation "Google Gemini generateContent HTTP/SSE provider adapter."))

(defun %gemini-model-segment (provider)
  (let* ((model (http-provider-model provider))
         (segment (if (uiop:string-prefix-p "models/" model)
                      (subseq model (length "models/"))
                      model)))
    (unless (and (stringp segment)
                 (plusp (length segment))
                 (every (lambda (character)
                          (or (alphanumericp character)
                              (member character '(#\- #\_ #\. #\:) :test #'char=)))
                        segment))
      (error 'invalid-provider-config
             :reason (format nil "Gemini model must be a single model segment, got ~S." model)))
    segment))

(defmethod initialize-instance :after ((provider gemini-provider) &key)
  (%gemini-model-segment provider))

(defmethod %provider-kind ((provider gemini-provider))
  (declare (ignore provider))
  :gemini)

(defmethod provider-adapter-features ((provider gemini-provider))
  (append (call-next-method) '(:audio :video)))

(defmethod %provider-request-url ((provider gemini-provider) &key stream-p)
  (let* ((base (string-right-trim "/" (http-provider-base-url provider)))
         (prefix (string-right-trim "/" (http-provider-endpoint provider)))
         (model (%gemini-model-segment provider))
         (action (if stream-p ":streamGenerateContent?alt=sse" ":generateContent")))
    (concatenate 'string base prefix "/" model action)))

(defun make-gemini-provider (&key
                               (id :gemini)
                               (base-url "https://generativelanguage.googleapis.com/v1beta")
                               (endpoint "/models")
                               (model "gemini-2.0-flash")
                               (credential-reference
                                (make-environment-credential-reference
                                 :variable "GEMINI_API_KEY"))
                               (credential-provider (make-environment-credential-provider))
                               (transport (make-curl-http-transport))
                               (timeout 60)
                               (idle-timeout 30)
                               headers
                               attribution-headers
                               (model-capabilities (gemini-default-model-capabilities))
                               diagnostics
                               (auth-header-name "x-goog-api-key")
                               (auth-prefix "")
                               (default-max-tokens 4096))
  "Create a Gemini generateContent provider adapter.

Only credential references (not raw secrets) are accepted. The default
environment reference is GEMINI_API_KEY."
  (make-instance 'gemini-provider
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
                 :default-max-tokens default-max-tokens))

;;; Request encoding

(defun %gemini-text-part (text)
  (make-json-object (list (cons "text" text))))

(defun %gemini-media-part (media-type data uri)
  (cond
    ((and (stringp data) (plusp (length data)))
     (make-json-object
      (list (cons "inlineData"
                  (make-json-object
                   (list (cons "mimeType" (or media-type "application/octet-stream"))
                         (cons "data" data)))))))
    ((and (stringp uri) (plusp (length uri)))
     (make-json-object
      (list (cons "fileData"
                  (make-json-object
                   (list (cons "mimeType" (or media-type "application/octet-stream"))
                         (cons "fileUri" uri)))))))
    (t nil)))

(defun %gemini-function-call-part (call)
  (let ((entries (list (cons "name" (string-downcase (symbol-name (tool-call-name call))))
                       (cons "args" (%tool-arguments-to-json
                                     (tool-call-arguments call))))))
    (when (and (stringp (tool-call-id call))
               (plusp (length (tool-call-id call))))
      (push (cons "id" (tool-call-id call)) entries))
    (make-json-object (list (cons "functionCall"
                                  (make-json-object (nreverse entries)))))))

(defun %gemini-reasoning-part (block)
  (let ((text (reasoning-block-text block)))
    (when (plusp (length text))
      (make-json-object (list (cons "text" text)
                              (cons "thought" :true))))))

(defun %gemini-user-content-part (provider block)
  (cond
    ((typep block 'text-block) (%gemini-text-part (text-block-text block)))
    ((typep block 'image-block)
     (or (%gemini-media-part (or (image-block-media-type block) "image/png")
                             (image-block-data block)
                             (image-block-uri block))
         (%unsupported-content-block-error provider block)))
    ((typep block 'file-block)
     (or (%gemini-media-part (or (file-block-media-type block)
                                 "application/octet-stream")
                             (file-block-data block)
                             (file-block-uri block))
         (%unsupported-content-block-error provider block)))
    ((typep block 'document-block)
     (or (%gemini-media-part (or (document-block-media-type block)
                                 "application/pdf")
                             (document-block-data block)
                             (document-block-uri block))
         (let ((text (document-block-text-extraction block)))
           (and (stringp text) (plusp (length text)) (%gemini-text-part text)))
         (%unsupported-content-block-error provider block)))
    ((typep block 'audio-block)
     (or (%gemini-media-part (or (audio-block-media-type block) "audio/wav")
                             (audio-block-data block)
                             nil)
         (let ((transcript (audio-block-transcript block)))
           (and (stringp transcript) (plusp (length transcript))
                (%gemini-text-part transcript)))
         (%unsupported-content-block-error provider block)))
    ((typep block 'json-block) (%gemini-text-part (%json-block-wire-text block)))
    ((typep block 'refusal-block) (%gemini-text-part (refusal-block-text block)))
    ((typep block 'untrusted-text-block)
     (%gemini-text-part (untrusted-text-block-text block)))
    (t (%unsupported-content-block-error provider block))))

(defun %gemini-assistant-content-part (provider block)
  (cond
    ((typep block 'text-block) (%gemini-text-part (text-block-text block)))
    ((typep block 'reasoning-block) (%gemini-reasoning-part block))
    ((typep block 'tool-call-block)
     (%gemini-function-call-part (tool-call-block-tool-call block)))
    ((typep block 'image-block)
     (or (%gemini-media-part (or (image-block-media-type block) "image/png")
                             (image-block-data block)
                             (image-block-uri block))
         (%unsupported-content-block-error provider block)))
    ((typep block 'file-block)
     (or (%gemini-media-part (or (file-block-media-type block)
                                 "application/octet-stream")
                             (file-block-data block)
                             (file-block-uri block))
         (%unsupported-content-block-error provider block)))
    ((typep block 'document-block)
     (or (%gemini-media-part (or (document-block-media-type block)
                                 "application/pdf")
                             (document-block-data block)
                             (document-block-uri block))
         (let ((text (document-block-text-extraction block)))
           (and (stringp text) (plusp (length text)) (%gemini-text-part text)))
         (%unsupported-content-block-error provider block)))
    ((typep block 'json-block) (%gemini-text-part (%json-block-wire-text block)))
    ((typep block 'refusal-block) (%gemini-text-part (refusal-block-text block)))
    ((typep block 'untrusted-text-block)
     (%gemini-text-part (untrusted-text-block-text block)))
    (t (%unsupported-content-block-error provider block))))

(defun %gemini-message-parts (provider request message)
  (declare (ignore request))
  (let* ((blocks (message-content-blocks message))
         (role (message-role message))
         (parts '()))
    (if (or blocks (eq role :assistant))
        (progn
          (when (and blocks (eq role :assistant))
            (dolist (block blocks)
              (let ((part (%gemini-assistant-content-part provider block)))
                (when part (push part parts)))))
          (when (and blocks (eq role :user))
            (dolist (block blocks)
              (push (%gemini-user-content-part provider block) parts)))
          (when (and (null blocks) (plusp (length (%message-text-for-wire message))))
            (push (%gemini-text-part (%message-text-for-wire message)) parts))
          (when (and (eq role :assistant) (null blocks))
            (dolist (call (message-tool-calls message))
              (push (%gemini-function-call-part call) parts))
            (when (plusp (length (%message-text-for-wire message)))
              (push (%gemini-text-part (%message-text-for-wire message)) parts))))
        (when (plusp (length (%message-text-for-wire message)))
          (push (%gemini-text-part (%message-text-for-wire message)) parts)))
    (nreverse parts)))

(defun %gemini-system-text (messages)
  (let ((parts '()))
    (dolist (message messages)
      (when (member (message-role message) '(:system :developer) :test #'eq)
        (let ((text (%message-text-for-wire message)))
          (when (plusp (length text))
            (push text parts)))))
    (when parts
      (format nil "~{~A~^~%~%~}" (nreverse parts)))))

(defun %gemini-tool-name-string (request message provider)
  (let ((tool-name (message-tool-name message)))
    (cond
      (tool-name (string-downcase (symbol-name tool-name)))
      (t
       (let ((id (message-tool-call-id message)))
         (when (stringp id)
           (loop for candidate in (completion-request-messages request)
                 when (eq (message-role candidate) :assistant)
                   do (dolist (call (message-tool-calls candidate))
                        (when (and (stringp (tool-call-id call))
                                   (string= (tool-call-id call) id))
                          (return-from %gemini-tool-name-string
                            (string-downcase
                             (symbol-name (tool-call-name call)))))))))
       (error 'provider-invalid-request-error
              :provider-id (provider-id provider)
              :kind :invalid-request
              :code :missing-tool-name
              :message "Gemini tool result requires a tool name or matching tool call id.")))))

(defun %gemini-function-response-part (provider request message)
  (let* ((name (%gemini-tool-name-string request message provider))
         (id (%require-tool-call-id message provider))
         (text (%message-block-text-for-wire provider message)))
    (make-json-object
     (list (cons "functionResponse"
                 (make-json-object
                  (list (cons "id" id)
                        (cons "name" name)
                        (cons "response"
                              (make-json-object
                               (list (cons "content" text)))))))))))

(defun %gemini-messages-json (provider request)
  (let ((messages (completion-request-messages request))
        (encoded '()))
    (loop while messages
          for message = (pop messages)
          do (cond
               ((member (message-role message) '(:system :developer) :test #'eq) nil)
               ((member (message-role message) '(:user :assistant) :test #'eq)
                (let ((parts (%gemini-message-parts provider request message)))
                  (unless parts
                    (error 'provider-invalid-request-error
                           :provider-id (provider-id provider)
                           :kind :invalid-request
                           :code :empty-message
                           :message "Gemini request message produced no content parts."))
                  (push (make-json-object
                         (list (cons "role" (if (eq (message-role message) :assistant)
                                                "model"
                                                "user"))
                               (cons "parts" (make-json-array parts))))
                        encoded)))
               ((eq (message-role message) :tool)
                (let ((tool-messages (list message)))
                  (loop while (and messages (eq (message-role (first messages)) :tool))
                        do (push (pop messages) tool-messages))
                  (let ((parts (mapcar (lambda (tool-message)
                                         (%gemini-function-response-part
                                          provider request tool-message))
                                       (nreverse tool-messages))))
                    (push (make-json-object
                           (list (cons "role" "user")
                                 (cons "parts" (make-json-array parts))))
                          encoded))))
               (t
                (error 'provider-invalid-request-error
                       :provider-id (provider-id provider)
                       :kind :invalid-request
                       :code :invalid-message-role
                       :message (format nil "Unsupported message role ~S."
                                        (message-role message))))))
    (unless encoded
      (error 'provider-invalid-request-error
             :provider-id (provider-id provider)
             :kind :invalid-request
             :code :missing-conversation-messages
             :message "Gemini request requires at least one non-system message."))
    (make-json-array (nreverse encoded))))

(defun %gemini-tools-json (request)
  (let ((tools (completion-request-tools request)))
    (when tools
      (make-json-array
       (list
        (make-json-object
         (list
          (cons "functionDeclarations"
                (make-json-array
                 (mapcar
                  (lambda (definition)
                    (make-json-object
                     (list
                      (cons "name" (%tool-definition-wire-name definition))
                      (cons "description"
                            (or (tool-definition-description definition) ""))
                      (cons "parameters"
                            (%tool-definition-json-schema definition)))))
                  tools))))))))))

(defun %gemini-tool-config-json (request)
  (let ((choice (completion-request-tool-choice request)))
    (when choice
      (let ((mode (cond
                    ((eq choice :auto) "AUTO")
                    ((eq choice :none) "NONE")
                    ((eq choice :required) "ANY")
                    ((and (consp choice) (eq (first choice) :tool)) "ANY")
                    (t nil))))
        (when mode
          (let ((entries (list (cons "mode" mode))))
            (when (and (consp choice)
                       (eq (first choice) :tool)
                       (second choice))
              (let ((name (second choice)))
                (push (cons "allowedFunctionNames"
                            (make-json-array
                             (list (if (symbolp name)
                                       (string-downcase (symbol-name name))
                                       (string-downcase name)))))
                      entries)))
            (make-json-object
             (list (cons "functionCallingConfig"
                         (make-json-object (nreverse entries)))))))))))

(defun %gemini-generation-config (provider request)
  (let ((entries '()))
    (when (completion-request-temperature request)
      (push (cons "temperature" (completion-request-temperature request)) entries))
    (let ((max-tokens (or (completion-request-max-tokens request)
                          (%http-provider-default-max-tokens provider))))
      (when max-tokens
        (push (cons "maxOutputTokens" max-tokens) entries)))
    (let ((format (completion-request-response-format request)))
      (cond
        ((eq format :json)
         (push (cons "responseMimeType" "application/json") entries))
        ((and (consp format) (eq (first format) :json-schema))
         (push (cons "responseMimeType" "application/json") entries)
         (when (second format)
           (push (cons "responseSchema" (%lisp-value-to-json (second format)))
                 entries)))))
    (when entries
      (make-json-object (nreverse entries)))))

(defun %gemini-request-body (provider request)
  (let ((entries (list (cons "contents" (%gemini-messages-json provider request)))))
    (let ((system (%gemini-system-text (completion-request-messages request))))
      (when system
        (push (cons "systemInstruction"
                    (make-json-object
                     (list (cons "parts" (make-json-array (list (%gemini-text-part system)))))))
              entries)))
    (let ((generation-config (%gemini-generation-config provider request)))
      (when generation-config
        (push (cons "generationConfig" generation-config) entries)))
    (let ((tools (%gemini-tools-json request)))
      (when tools
        (push (cons "tools" tools) entries)))
    (let ((tool-config (%gemini-tool-config-json request)))
      (when tool-config
        (push (cons "toolConfig" tool-config) entries)))
    (json-encode (make-json-object (nreverse entries)))))

;;; Response decoding

(defun %gemini-decode-json (provider body secret)
  (let ((decoded (handler-case (json-decode body)
                   (json-error (condition)
                     (%provider-unexpected-response
                      provider
                      (format nil "Invalid JSON response: ~A" (json-error-message condition))
                      :code :malformed-response
                      :secret secret)))))
    (unless (json-object-p decoded)
      (%provider-unexpected-response provider
                                     "Gemini response JSON must be an object."
                                     :code :malformed-response
                                     :secret secret))
    decoded))

(defun %gemini-usage-from-object (provider object &key secret)
  (when (and object (not (%json-null-p object)))
    (unless (json-object-p object)
      (%provider-unexpected-response provider
                                     "Gemini usageMetadata must be a JSON object."
                                     :code :malformed-response
                                     :secret secret))
    (let ((prompt (json-object-get object "promptTokenCount"))
          (completion (json-object-get object "candidatesTokenCount"))
          (total (json-object-get object "totalTokenCount"))
          (cached (json-object-get object "cachedContentTokenCount"))
          (reasoning (json-object-get object "thoughtsTokenCount")))
      (dolist (entry (list (cons "promptTokenCount" prompt)
                           (cons "candidatesTokenCount" completion)
                           (cons "totalTokenCount" total)
                           (cons "cachedContentTokenCount" cached)
                           (cons "thoughtsTokenCount" reasoning)))
        (unless (or (%json-null-p (cdr entry))
                    (and (integerp (cdr entry)) (>= (cdr entry) 0)))
          (%provider-unexpected-response
           provider
           (format nil "Gemini usageMetadata ~A must be a non-negative integer."
                   (car entry))
           :code :malformed-response
           :secret secret)))
      (let ((prompt (unless (%json-null-p prompt) prompt))
            (completion (unless (%json-null-p completion) completion))
            (total (unless (%json-null-p total) total))
            (cached (unless (%json-null-p cached) cached))
            (reasoning (unless (%json-null-p reasoning) reasoning)))
        (when (or prompt completion total cached reasoning)
          (handler-case
              (if total
                  (make-token-usage :prompt-tokens prompt
                                    :completion-tokens completion
                                    :total-tokens total
                                    :cached-input-tokens cached
                                    :reasoning-tokens reasoning)
                  (make-token-usage :prompt-tokens prompt
                                    :completion-tokens completion
                                    :cached-input-tokens cached
                                    :reasoning-tokens reasoning))
            (error () nil)))))))

(defun %gemini-error-kind (status code message)
  (let ((combined (string-downcase (format nil "~A ~A" (or status "") (or code "")))))
    (cond
      ((or (%context-overflow-message-p message)
           (and (or (search "context" combined) (search "token" combined))
                (or (search "length" combined) (search "limit" combined)
                    (search "exceed" combined))))
       :context-overflow)
      ((or (search "resource_exhausted" combined) (search "rate" combined)
           (search "429" combined) (search "quota" combined))
       :rate-limit)
      ((or (search "unauthenticated" combined) (search "401" combined)
           (search "api_key" combined) (search "api-key" combined))
       :authentication)
      ((or (search "permission_denied" combined) (search "403" combined))
       :authorization)
      ((or (search "invalid_argument" combined) (search "invalid" combined)
           (search "400" combined))
       :invalid-request)
      ((or (search "deadline_exceeded" combined) (search "timeout" combined)
           (search "504" combined))
       :timeout)
      ((or (search "unavailable" combined) (search "overloaded" combined)
           (search "503" combined) (search "500" combined)
           (search "internal" combined))
       :transient)
      (t :response))))

(defun %gemini-response-error-condition (provider object secret &key status request-id retry-after)
  (let* ((error-object (json-object-get object "error"))
         (payload (if (json-object-p error-object) error-object object))
         (status-raw (and (json-object-p payload) (json-object-get payload "status")))
         (code-raw (and (json-object-p payload) (json-object-get payload "code")))
         (status-string (and status-raw (format nil "~A" status-raw)))
         (code-string (and code-raw (format nil "~A" code-raw)))
         (message (%sanitize-provider-text
                   (or (%json-object-message error-object)
                       (%json-object-message payload)
                       "Gemini provider returned an error response.")
                   secret))
         (kind (%gemini-error-kind status-string code-string message)))
    (make-provider-error kind (provider-id provider)
                         :message message
                         :status-code status
                         :retry-after retry-after
                         :code (or (%keywordify-code code-string)
                                   (%keywordify-code status-string)
                                   :provider-error)
                         :request-id request-id)))

(defun %gemini-check-error-object (provider object secret &key status request-id retry-after)
  (when (json-object-p object)
    (let ((error-object (json-object-get object "error")))
      (when (and error-object (not (%json-null-p error-object)))
        (error (%gemini-response-error-condition provider object secret
                                                 :status status
                                                 :request-id request-id
                                                 :retry-after retry-after)))))
  object)

(defun %gemini-parse-finish-reason (provider reason has-tool-call)
  (cond
    ((%json-null-p reason)
     (if has-tool-call :tool-calls :stop))
    ((not (stringp reason))
     (%provider-unexpected-response provider
                                    "Gemini finishReason must be a string or null."
                                    :code :malformed-response))
    ((string= reason "STOP") (if has-tool-call :tool-calls :stop))
    ((string= reason "MAX_TOKENS") :length)
    ((member reason '("SAFETY" "RECITATION" "BLOCKLIST" "PROHIBITED_CONTENT"
                      "SPII" "IMAGE_SAFETY") :test #'string=)
     :content-filter)
    (t :unknown)))

(defun %gemini-tool-arguments-plist (provider request name-string object)
  (let* ((symbol (%tool-name-symbol request name-string provider))
         (definition (find symbol (completion-request-tools request)
                           :key #'tool-definition-id :test #'eq)))
    (cond
      ((or (null object) (%json-null-p object)) nil)
      ((json-object-p object)
       (%json-object-to-plist object provider :tool-definition definition))
      (t
       (%provider-unexpected-response provider
                                      "Gemini functionCall args must be a JSON object."
                                      :code :malformed-response)))))

(defun %gemini-part-to-content (provider request part call-index secret)
  (unless (json-object-p part)
    (%provider-unexpected-response provider
                                   "Gemini content part must be an object."
                                   :code :malformed-response
                                   :secret secret))
  (let ((text (json-object-get part "text"))
        (thought (json-object-get part "thought"))
        (function-call (json-object-get part "functionCall")))
    (cond
      ((and (stringp text) (plusp (length text)))
       (if (eq thought :true)
           (make-reasoning-block text)
           (make-text-block text)))
      ((and function-call (not (%json-null-p function-call)))
       (unless (json-object-p function-call)
         (%provider-unexpected-response provider
                                        "Gemini functionCall must be an object."
                                        :code :malformed-response
                                        :secret secret))
       (let* ((name (json-object-get function-call "name"))
              (args (json-object-get function-call "args"))
              (id (json-object-get function-call "id")))
         (unless (and (stringp name) (plusp (length name)))
           (%provider-unexpected-response provider
                                          "Gemini functionCall is missing name."
                                          :code :malformed-response
                                          :secret secret))
         (let* ((symbol (%tool-name-symbol request name provider))
                (arguments (%gemini-tool-arguments-plist provider request name args))
                (call-id (if (and (stringp id) (plusp (length id)))
                             id
                             (format nil "gemini-call-~D-~D"
                                     (or call-index 0)
                                     (length (completion-request-tools request))))))
           (make-tool-call-block
            :tool-call (make-tool-call :id call-id
                                       :name symbol
                                       :arguments arguments)))))
      ((and (stringp text) (zerop (length text))) nil)
      (t nil))))

(defun %gemini-parse-completion-response (provider request body secret)
  (let* ((decoded (%gemini-decode-json provider body secret))
         (usage (%gemini-usage-from-object provider (json-object-get decoded "usageMetadata")
                                          :secret secret))
         (model (let ((value (json-object-get decoded "modelVersion")))
                  (if (and (stringp value) (plusp (length value)))
                      value
                      (completion-request-model request))))
         (response-id (let ((value (json-object-get decoded "responseId")))
                        (and (stringp value) (plusp (length value)) value)))
         (candidates (json-object-get decoded "candidates")))
    (when (and (json-object-p decoded)
               (not (json-null-p decoded)))
      (if (and (json-array-p candidates)
               (plusp (length (json-array-items candidates))))
          (let* ((candidate (first (json-array-items candidates))))
            (unless (json-object-p candidate)
              (%provider-unexpected-response provider
                                             "Gemini candidate must be an object."
                                             :code :malformed-response
                                             :secret secret))
            (let* ((content (json-object-get candidate "content"))
                   (parts (and (json-object-p content)
                               (json-object-get content "parts")))
                   (blocks '())
                   (has-tool-call nil)
                   (call-index 0))
              (unless (or (null parts) (json-array-p parts))
                (%provider-unexpected-response provider
                                               "Gemini candidate parts must be an array."
                                               :code :malformed-response
                                               :secret secret))
              (when (json-array-p parts)
                (dolist (part (json-array-items parts))
                  (let ((block (%gemini-part-to-content provider request part
                                                        call-index secret)))
                    (when block
                      (push block blocks)
                      (when (typep block 'tool-call-block)
                        (setf has-tool-call t)))
                    (incf call-index))))
              (setf blocks (nreverse blocks))
              (let* ((message (if blocks
                                  (make-assistant-message-from-blocks blocks)
                                  (make-assistant-message "")))
                     (raw-finish (json-object-get candidate "finishReason"))
                     (finish (%gemini-parse-finish-reason
                              provider raw-finish has-tool-call)))
                (make-completion-response
                 :response-id response-id
                 :message message
                 :finish-reason finish
                 :model model
                 :provider-id (provider-id provider)
                 :usage usage
                 :extensions (when (and (stringp raw-finish) (plusp (length raw-finish)))
                               (list :provider-finish-reason raw-finish))))))
          (let ((feedback (json-object-get decoded "promptFeedback")))
            (if (json-object-p feedback)
                (let* ((raw-finish (json-object-get feedback "blockReason"))
                       (finish (if (and (stringp raw-finish) (plusp (length raw-finish)))
                                   :content-filter
                                   :stop)))
                  (make-completion-response
                   :response-id response-id
                   :message (make-assistant-message "")
                   :finish-reason finish
                   :model model
                   :provider-id (provider-id provider)
                   :usage usage
                   :extensions (when (and (stringp raw-finish) (plusp (length raw-finish)))
                                 (list :provider-finish-reason raw-finish))))
                (%provider-unexpected-response provider
                                               "Gemini response is missing candidates."
                                               :code :malformed-response
                                               :secret secret)))))))

(defmethod provider-complete ((provider gemini-provider) request)
  (check-type request completion-request)
  (%provider-diagnostic-request provider :complete)
  (let* ((secret (%provider-resolve-secret provider))
         (body (%gemini-request-body provider request))
         (response (%provider-send-request provider body :secret secret)))
    (unless (<= 200 (http-response-status response) 299)
      (error (%map-http-provider-error provider response
                                       (http-response-body response)
                                       :secret secret)))
    (%provider-diagnostic-response provider :complete (http-response-status response))
    (%gemini-parse-completion-response provider request
                                       (http-response-body response)
                                       secret)))

;;; Streaming translation

(defclass gemini-stream (sse-http-stream)
  ((next-block-index :initform 0
                     :accessor %gemini-stream-next-block-index)
   (active-text-index :initform nil
                      :accessor %gemini-stream-active-text-index)
   (active-reasoning-index :initform nil
                           :accessor %gemini-stream-active-reasoning-index)
   (tool-call-seen-p :initform nil
                     :accessor %gemini-stream-tool-call-seen-p)
   (finish-reason :initform nil
                  :accessor %gemini-stream-finish-reason)
   (finish-seen-p :initform nil
                  :accessor %gemini-stream-finish-seen-p)
   (usage :initform nil
          :accessor %gemini-stream-usage)
   (model :initform nil
          :accessor %gemini-stream-model)
   (tool-call-index :initform 0
                    :accessor %gemini-stream-tool-call-index)))

(defun %gemini-stream-allocate-block-index (stream)
  (prog1 (%gemini-stream-next-block-index stream)
    (incf (%gemini-stream-next-block-index stream))))

(defun %gemini-stream-close-text (stream)
  (when (%gemini-stream-active-text-index stream)
    (let ((index (%gemini-stream-active-text-index stream)))
      (setf (%gemini-stream-active-text-index stream) nil)
      (list (make-block-end index :text)))))

(defun %gemini-stream-close-reasoning (stream)
  (when (%gemini-stream-active-reasoning-index stream)
    (let ((index (%gemini-stream-active-reasoning-index stream)))
      (setf (%gemini-stream-active-reasoning-index stream) nil)
      (list (make-block-end index :reasoning)))))

(defun %gemini-stream-close-content (stream)
  (append (%gemini-stream-close-reasoning stream)
          (%gemini-stream-close-text stream)))

(defun %gemini-stream-process-text (stream text thought-p)
  (let ((events '())
        (length (length text)))
    (when (plusp length)
      (if thought-p
          (progn
            (setf events (append events (%gemini-stream-close-text stream)))
            (unless (%gemini-stream-active-reasoning-index stream)
              (let ((index (%gemini-stream-allocate-block-index stream)))
                (setf (%gemini-stream-active-reasoning-index stream) index)
                (setf events (append events (list (make-block-start index :reasoning))))))
            (setf events
                  (append events
                          (list (make-reasoning-delta
                                 text
                                 :block-index (%gemini-stream-active-reasoning-index stream))))))
          (progn
            (setf events (append events (%gemini-stream-close-reasoning stream)))
            (unless (%gemini-stream-active-text-index stream)
              (let ((index (%gemini-stream-allocate-block-index stream)))
                (setf (%gemini-stream-active-text-index stream) index)
                (setf events (append events (list (make-block-start index :text))))))
            (setf events
                  (append events
                          (list (make-text-delta
                                 text
                                 :block-index (%gemini-stream-active-text-index stream))))))))
    events))

(defun %gemini-stream-process-function-call (stream function-call secret)
  (declare (ignore secret))
  (unless (json-object-p function-call)
    (%sse-fail stream "Gemini stream functionCall must be an object."
               :code :malformed-stream))
  (let* ((provider (%sse-stream-provider stream))
         (request (%sse-stream-request stream))
         (name (json-object-get function-call "name"))
         (args (json-object-get function-call "args"))
         (id (json-object-get function-call "id")))
    (unless (and (stringp name) (plusp (length name)))
      (%sse-fail stream "Gemini stream functionCall is missing name."
                 :code :malformed-stream))
    (let* ((events (%gemini-stream-close-content stream))
           (block-index (%gemini-stream-allocate-block-index stream))
           (symbol (%tool-name-symbol request name provider))
           (arguments (handler-case
                          (%gemini-tool-arguments-plist provider request name args)
                        (provider-error (condition) (error condition))))
           (call-index (%gemini-stream-tool-call-index stream))
           (call-id (if (and (stringp id) (plusp (length id)))
                        id
                        (format nil "gemini-call-~D-~D"
                                (or call-index 0)
                                (length (completion-request-tools request))))))
      (incf (%gemini-stream-tool-call-index stream))
      (setf (%gemini-stream-tool-call-seen-p stream) t)
      (append events
              (list
               (make-block-start block-index :tool-call)
               (make-tool-call-delta :block-index block-index
                                     :tool-call-id call-id
                                     :tool-call-name symbol
                                     :arguments-delta arguments)
               (make-block-end block-index :tool-call))))))

(defun %gemini-stream-process-parts (stream parts secret)
  (let ((events '()))
    (unless (or (null parts) (json-array-p parts))
      (%sse-fail stream "Gemini stream content parts must be an array."
                 :code :malformed-stream))
    (when (json-array-p parts)
      (dolist (part (json-array-items parts))
        (unless (json-object-p part)
          (%sse-fail stream "Gemini stream part must be an object."
                     :code :malformed-stream))
        (let ((text (json-object-get part "text"))
              (thought (json-object-get part "thought"))
              (function-call (json-object-get part "functionCall")))
          (cond
            ((and (stringp text) (plusp (length text)))
             (setf events
                   (append events
                           (%gemini-stream-process-text
                            stream text (eq thought :true)))))
            ((and function-call (not (%json-null-p function-call)))
             (setf events
                   (append events
                           (%gemini-stream-process-function-call
                            stream function-call secret))))
            ((and text (not (stringp text)))
             (%sse-fail stream "Gemini stream text part must be a string."
                        :code :malformed-stream))))))
    events))

(defmethod %sse-handle-eof ((stream gemini-stream))
  (unless (%gemini-stream-finish-seen-p stream)
    (%sse-fail stream "Gemini stream ended before finishReason."
               :code :incomplete-stream))
  (let* ((usage (%gemini-stream-usage stream))
         (finish (or (%gemini-stream-finish-reason stream)
                     (if (%gemini-stream-tool-call-seen-p stream)
                         :tool-calls
                         :stop)))
         (events (%gemini-stream-close-content stream)))
    (when usage
      (setf events (append events (list (make-usage-event usage)))))
    (setf events (append events
                         (list (make-stream-finish :finish-reason finish :usage usage))))
    (%sse-stream-mark-terminal stream)
    events))

(defmethod %sse-dispatch-event ((stream gemini-stream) event-name data)
  (declare (ignore event-name))
  (let* ((provider (%sse-stream-provider stream))
         (secret (%sse-stream-secret stream))
         (decoded (%sse-decode-json stream data)))
    (%gemini-check-error-object provider decoded secret)
    (let ((events '()))
      (let ((model (json-object-get decoded "modelVersion")))
        (when (and (stringp model) (plusp (length model)))
          (setf (%gemini-stream-model stream) model)))
      (let ((usage-object (json-object-get decoded "usageMetadata")))
        (when (and usage-object (not (%json-null-p usage-object)))
          (setf (%gemini-stream-usage stream)
                (%gemini-usage-from-object provider usage-object :secret secret))))
      (let ((candidates (json-object-get decoded "candidates")))
        (when (and candidates (not (%json-null-p candidates)))
          (unless (json-array-p candidates)
            (%sse-fail stream "Gemini candidates must be an array."
                       :code :malformed-stream))
          (when (plusp (length (json-array-items candidates)))
            (let* ((candidate (first (json-array-items candidates)))
                   (content (and (json-object-p candidate)
                                 (json-object-get candidate "content")))
                   (parts (and (json-object-p content)
                               (json-object-get content "parts")))
                   (finish-raw (and (json-object-p candidate)
                                    (json-object-get candidate "finishReason"))))
              (setf events
                    (append events
                            (%gemini-stream-process-parts stream parts secret)))
              (unless (or (null finish-raw) (%json-null-p finish-raw))
                (setf (%gemini-stream-finish-reason stream)
                      (%gemini-parse-finish-reason
                       provider finish-raw
                       (%gemini-stream-tool-call-seen-p stream)))
                (setf (%gemini-stream-finish-seen-p stream) t)
                (setf events
                      (append events (%gemini-stream-close-content stream))))))))
      events)))

(defmethod provider-stream ((provider gemini-provider) request)
  (check-type request completion-request)
  (%provider-diagnostic-request provider :stream)
  (let* ((secret (%provider-resolve-secret provider))
         (body (%gemini-request-body provider request))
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
    (make-instance 'gemini-stream
                   :provider provider
                   :http-stream http-stream
                   :request request
                   :secret secret)))
