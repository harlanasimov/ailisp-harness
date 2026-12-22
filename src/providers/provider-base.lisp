(in-package #:lisp-harness.providers)

;;; Model capabilities

(defclass <model-capability> ()
  ((model :initarg :model
          :reader model-capability-model)
   (context-window :initarg :context-window
                   :initform nil
                   :reader model-capability-context-window)
   (max-output-tokens :initarg :max-output-tokens
                      :initform nil
                      :reader model-capability-max-output-tokens)
   (supports-streaming-p :initarg :supports-streaming-p
                         :initform t
                         :reader model-capability-supports-streaming-p)
   (supports-tools-p :initarg :supports-tools-p
                     :initform nil
                     :reader model-capability-supports-tools-p)
   (supports-reasoning-p :initarg :supports-reasoning-p
                         :initform nil
                         :reader model-capability-supports-reasoning-p)
   (supports-images-p :initarg :supports-images-p
                      :initform nil
                      :reader model-capability-supports-images-p)
   (supports-files-p :initarg :supports-files-p
                     :initform nil
                     :reader model-capability-supports-files-p)
   (supports-streaming-v2-p :initarg :supports-streaming-v2-p
                            :initform t
                            :reader model-capability-supports-streaming-v2-p)
   (supports-system-prompt-p :initarg :supports-system-prompt-p
                             :initform t
                             :reader model-capability-supports-system-prompt-p)
   (supports-temperature-p :initarg :supports-temperature-p
                           :initform t
                           :reader model-capability-supports-temperature-p)
   (supports-max-tokens-p :initarg :supports-max-tokens-p
                          :initform t
                          :reader model-capability-supports-max-tokens-p)
   (supports-tool-choice-p :initarg :supports-tool-choice-p
                           :initform nil
                           :reader model-capability-supports-tool-choice-p)
   (supports-parallel-tool-calls-p :initarg :supports-parallel-tool-calls-p
                                   :initform nil
                                   :reader model-capability-supports-parallel-tool-calls-p)
   (metadata :initarg :metadata
             :initform nil
             :reader model-capability-metadata))
  (:documentation "Advisory capability metadata for a model id.

Capabilities are descriptive configuration, not protocol guarantees; providers
never send undocumented capability flags on the wire."))

(defmethod initialize-instance :after ((capability <model-capability>) &key)
  (let ((model (model-capability-model capability))
        (context-window (model-capability-context-window capability))
        (max-output (model-capability-max-output-tokens capability))
        (metadata (model-capability-metadata capability)))
    (unless (and (stringp model) (plusp (length model))
                 (not (position #\Newline model))
                 (not (position #\Return model)))
      (error 'invalid-provider-config
             :reason "Model capability requires a non-empty model id string."))
    (dolist (entry (list (cons "Context window" context-window)
                         (cons "Max output tokens" max-output)))
      (unless (or (null (cdr entry))
                  (and (integerp (cdr entry)) (plusp (cdr entry))))
        (error 'invalid-provider-config
               :reason (format nil "~A must be NIL or a positive integer." (car entry)))))
    (unless (or (null metadata) (and (listp metadata) (evenp (length metadata))))
      (error 'invalid-provider-config
             :reason "Model capability metadata must be NIL or a property list."))
    (dolist (flag (list (cons "supports-streaming-p" (model-capability-supports-streaming-p capability))
                        (cons "supports-tools-p" (model-capability-supports-tools-p capability))
                        (cons "supports-reasoning-p" (model-capability-supports-reasoning-p capability))
                        (cons "supports-images-p" (model-capability-supports-images-p capability))
                        (cons "supports-files-p" (model-capability-supports-files-p capability))
                        (cons "supports-streaming-v2-p" (model-capability-supports-streaming-v2-p capability))
                        (cons "supports-system-prompt-p" (model-capability-supports-system-prompt-p capability))
                        (cons "supports-temperature-p" (model-capability-supports-temperature-p capability))
                        (cons "supports-max-tokens-p" (model-capability-supports-max-tokens-p capability))
                        (cons "supports-tool-choice-p" (model-capability-supports-tool-choice-p capability))
                        (cons "supports-parallel-tool-calls-p"
                              (model-capability-supports-parallel-tool-calls-p capability))))
      (unless (member (cdr flag) '(t nil))
        (error 'invalid-provider-config
               :reason (format nil "Model capability ~A must be T or NIL." (car flag)))))))

(defun make-model-capability (&key model context-window max-output-tokens
                                   (supports-streaming-p t)
                                   (supports-tools-p nil)
                                   (supports-reasoning-p nil)
                                   (supports-images-p nil)
                                   (supports-files-p nil)
                                   (supports-streaming-v2-p t)
                                   (supports-system-prompt-p t)
                                   (supports-temperature-p t)
                                   (supports-max-tokens-p t)
                                   (supports-tool-choice-p nil)
                                   (supports-parallel-tool-calls-p nil)
                                   metadata)
  "Create advisory model capability metadata for MODEL."
  (make-instance '<model-capability>
                 :model model
                 :context-window context-window
                 :max-output-tokens max-output-tokens
                 :supports-streaming-p supports-streaming-p
                 :supports-tools-p supports-tools-p
                 :supports-reasoning-p supports-reasoning-p
                 :supports-images-p supports-images-p
                 :supports-files-p supports-files-p
                 :supports-streaming-v2-p supports-streaming-v2-p
                 :supports-system-prompt-p supports-system-prompt-p
                 :supports-temperature-p supports-temperature-p
                 :supports-max-tokens-p supports-max-tokens-p
                 :supports-tool-choice-p supports-tool-choice-p
                 :supports-parallel-tool-calls-p supports-parallel-tool-calls-p
                 :metadata metadata))

(defparameter +model-capability-feature-keywords+
  '(:streaming :streaming-v2 :tools :reasoning :images :files
    :system-prompt :temperature :max-tokens :tool-choice :parallel-tool-calls)
  "Feature keywords recognized by MODEL-CAPABILITY-FEATURE-P and routing rules.")

(defun model-capability-feature-p (capability feature)
  "Return true when CAPABILITY advertises FEATURE."
  (check-type capability <model-capability>)
  (case feature
    (:streaming (model-capability-supports-streaming-p capability))
    (:streaming-v2 (model-capability-supports-streaming-v2-p capability))
    (:tools (model-capability-supports-tools-p capability))
    (:reasoning (model-capability-supports-reasoning-p capability))
    (:images (model-capability-supports-images-p capability))
    (:files (model-capability-supports-files-p capability))
    (:system-prompt (model-capability-supports-system-prompt-p capability))
    (:temperature (model-capability-supports-temperature-p capability))
    (:max-tokens (model-capability-supports-max-tokens-p capability))
    (:tool-choice (model-capability-supports-tool-choice-p capability))
    (:parallel-tool-calls (model-capability-supports-parallel-tool-calls-p capability))
    (otherwise
     (error 'invalid-provider-config
            :reason (format nil "Unknown model capability feature ~S." feature)))))

(defun model-capability-features (capability)
  "Return the feature keywords advertised by CAPABILITY."
  (check-type capability <model-capability>)
  (remove-if-not (lambda (feature)
                   (model-capability-feature-p capability feature))
                 +model-capability-feature-keywords+))

(defun model-capability-plist (capability)
  "Return a safe descriptor plist for CAPABILITY."
  (check-type capability <model-capability>)
  (list :model (model-capability-model capability)
        :context-window (model-capability-context-window capability)
        :max-output-tokens (model-capability-max-output-tokens capability)
        :supports-streaming-p (model-capability-supports-streaming-p capability)
        :supports-tools-p (model-capability-supports-tools-p capability)
        :supports-reasoning-p (model-capability-supports-reasoning-p capability)
        :supports-images-p (model-capability-supports-images-p capability)
        :supports-files-p (model-capability-supports-files-p capability)
        :supports-streaming-v2-p (model-capability-supports-streaming-v2-p capability)
        :supports-system-prompt-p (model-capability-supports-system-prompt-p capability)
        :supports-temperature-p (model-capability-supports-temperature-p capability)
        :supports-max-tokens-p (model-capability-supports-max-tokens-p capability)
        :supports-tool-choice-p (model-capability-supports-tool-choice-p capability)
        :supports-parallel-tool-calls-p
        (model-capability-supports-parallel-tool-calls-p capability)
        :features (model-capability-features capability)
        :metadata (copy-list (model-capability-metadata capability))))

(defun deepseek-default-model-capabilities ()
  "Return a fresh advisory capability catalog for common DeepSeek models."
  (list
   (make-model-capability :model "deepseek-chat"
                          :context-window 131072
                          :max-output-tokens 8192
                          :supports-streaming-p t
                          :supports-tools-p t
                          :supports-reasoning-p nil
                          :supports-images-p nil
                          :supports-files-p nil
                          :metadata (list :source :advisory :provider :deepseek))
   (make-model-capability :model "deepseek-reasoner"
                          :context-window 131072
                          :max-output-tokens 65536
                          :supports-streaming-p t
                          :supports-tools-p t
                          :supports-reasoning-p t
                          :supports-images-p nil
                          :supports-files-p nil
                          :metadata (list :source :advisory :provider :deepseek))))

;;; Shared validation helpers

(defun %contains-control-char-p (string)
  (or (position #\Null string)
      (position #\Newline string)
      (position #\Return string)))

(defun %validate-header-alist (headers description &key reject-sensitive)
  (unless (and (listp headers)
               (every (lambda (entry)
                        (and (consp entry)
                             (stringp (car entry))
                             (plusp (length (car entry)))
                             (stringp (cdr entry))
                             (not (%contains-control-char-p (car entry)))
                             (not (%contains-control-char-p (cdr entry)))
                             (not (position #\: (car entry)))
                             (not (position #\Space (car entry)))
                             (not (position #\Tab (car entry)))))
                      headers))
    (error 'invalid-provider-config
           :reason (format nil "~A must be an alist of (name . string) without control characters."
                           description)))
  (when reject-sensitive
    (dolist (entry headers)
      (let ((name (string-downcase (car entry))))
        (when (or (search "authorization" name)
                  (search "cookie" name)
                  (search "auth" name)
                  (search "token" name)
                  (search "secret" name)
                  (search "api-key" name)
                  (search "apikey" name)
                  (search "password" name)
                  (and (>= (length name) 4)
                       (string= "-key" name :start2 (- (length name) 4))))
          (error 'invalid-provider-config
                 :reason (format nil "Custom header ~A is not allowed; credentials must use a credential reference."
                                 (car entry)))))))
  (mapcar (lambda (entry) (cons (copy-seq (car entry)) (copy-seq (cdr entry)))) headers))

(defun %validate-base-url (url)
  (unless (and (stringp url)
               (plusp (length url))
               (not (%contains-control-char-p url))
               (not (position #\Space url))
               (or (uiop:string-prefix-p "https://" url)
                   (uiop:string-prefix-p "http://" url)))
    (error 'invalid-provider-config
           :reason "Provider base URL must be an absolute http:// or https:// URL without whitespace."))
  (string-right-trim "/" url))

(defun %validate-endpoint (endpoint)
  (unless (and (stringp endpoint)
               (plusp (length endpoint))
               (not (%contains-control-char-p endpoint))
               (not (position #\Space endpoint))
               (char= (char endpoint 0) #\/))
    (error 'invalid-provider-config
           :reason "Provider endpoint must be a non-empty path starting with /."))
  endpoint)

(defun %validate-timeouts (timeout idle-timeout)
  (dolist (entry (list (cons "Provider timeout" timeout)
                       (cons "Provider idle timeout" idle-timeout)))
    (unless (or (null (cdr entry))
                (and (realp (cdr entry)) (plusp (cdr entry))))
      (error 'invalid-provider-config
             :reason (format nil "~A must be NIL or a positive real." (car entry)))))
  (when (and timeout idle-timeout (> idle-timeout timeout))
    (error 'invalid-provider-config
           :reason "Provider idle timeout must not exceed total timeout.")))

(defun make-attribution-headers (&key app-name app-url)
  "Build optional safe attribution headers for compatible API gateways.

APP-NAME becomes X-Title and APP-URL becomes HTTP-Referer. Attribute values
must not contain credentials or control characters."
  (let ((headers '()))
    (when app-name
      (unless (and (stringp app-name) (plusp (length app-name))
                   (not (%contains-control-char-p app-name)))
        (error 'invalid-provider-config
               :reason "Attribution app name must be a non-empty single-line string."))
      (push (cons "X-Title" app-name) headers))
    (when app-url
      (unless (and (stringp app-url) (plusp (length app-url))
                   (not (%contains-control-char-p app-url))
                   (or (uiop:string-prefix-p "http://" app-url)
                       (uiop:string-prefix-p "https://" app-url)))
        (error 'invalid-provider-config
               :reason "Attribution app URL must be an absolute http:// or https:// URL."))
      (push (cons "HTTP-Referer" app-url) headers))
    (nreverse headers)))

(defun %provider-url (provider)
  (concatenate 'string
               (string-right-trim "/" (http-provider-base-url provider))
               (http-provider-endpoint provider)))

;;; Shared HTTP provider base

(defparameter +supported-reasoning-efforts+ '("low" "medium" "high")
  "Supported OpenAI-compatible reasoning_effort values.")

(defun %normalize-reasoning-effort (value)
  (let ((normalized (cond
                      ((null value) nil)
                      ((keywordp value) (string-downcase (symbol-name value)))
                      ((stringp value) (string-downcase value))
                      (t (error 'invalid-provider-config
                                :reason "Provider :reasoning-effort must be one of :low, :medium, or :high.")))))
    (when (and normalized (not (member normalized +supported-reasoning-efforts+ :test #'string=)))
      (error 'invalid-provider-config
             :reason (format nil "Provider :reasoning-effort ~S is not supported (expected :low, :medium, or :high)."
                             value)))
    normalized))

(defclass <http-llm-provider> (<llm-provider>)
  ((base-url :initarg :base-url
             :reader http-provider-base-url)
   (endpoint :initarg :endpoint
             :reader http-provider-endpoint)
   (model :initarg :model
          :reader http-provider-model)
   (credential-reference :initarg :credential-reference
                         :reader http-provider-credential-reference)
   (credential-provider :initarg :credential-provider
                        :reader http-provider-credential-provider)
   (transport :initarg :transport
              :reader http-provider-transport)
   (timeout :initarg :timeout
            :initform 60
            :reader http-provider-timeout)
   (idle-timeout :initarg :idle-timeout
                 :initform 30
                 :reader http-provider-idle-timeout)
   (headers :initarg :headers
            :initform nil
            :reader http-provider-headers)
   (attribution-headers :initarg :attribution-headers
                        :initform nil
                        :reader http-provider-attribution-headers)
   (model-capabilities :initarg :model-capabilities
                       :initform nil
                       :reader http-provider-model-capabilities)
   (diagnostics :initarg :diagnostics
                :initform nil
                :reader http-provider-diagnostics)
   (auth-header-name :initarg :auth-header-name
                     :initform "Authorization"
                     :reader %http-provider-auth-header-name)
   (auth-prefix :initarg :auth-prefix
                :initform "Bearer "
                :reader %http-provider-auth-prefix)
   (default-max-tokens :initarg :default-max-tokens
                       :initform 4096
                       :reader %http-provider-default-max-tokens))
  (:documentation "Shared configuration and HTTP plumbing for concrete adapters.

Subclasses implement protocol-specific request encoding, response parsing, and
stream event translation. Provider instances hold credential references and
injected collaborators, never resolved secret values."))

(defmethod initialize-instance :after ((provider <http-llm-provider>) &key)
  (let ((base-url (%validate-base-url (http-provider-base-url provider)))
        (endpoint (%validate-endpoint (http-provider-endpoint provider)))
        (model (http-provider-model provider))
        (credential-ref (http-provider-credential-reference provider))
        (credential-provider (http-provider-credential-provider provider))
        (transport (http-provider-transport provider))
        (timeout (http-provider-timeout provider))
        (idle-timeout (http-provider-idle-timeout provider))
        (headers (http-provider-headers provider))
        (attribution (http-provider-attribution-headers provider))
        (capabilities (http-provider-model-capabilities provider))
        (diagnostics (http-provider-diagnostics provider))
        (auth-header (string-downcase (%http-provider-auth-header-name provider)))
        (default-max-tokens (%http-provider-default-max-tokens provider)))
    (unless (and (stringp model) (plusp (length model))
                 (not (%contains-control-char-p model)))
      (error 'invalid-provider-config
             :reason "Provider model must be a non-empty single-line string."))
    (unless (credential-reference-p credential-ref)
      (error 'invalid-credential-reference
             :reason "Provider configuration must use a credential reference, not a raw secret value."))
    (unless (typep credential-provider '<credential-provider>)
      (error 'invalid-credential-reference
             :reason "Provider credential provider must be a <CREDENTIAL-PROVIDER>."))
    (unless (typep transport '<http-transport>)
      (error 'invalid-provider-config
             :reason "Provider transport must be an <HTTP-TRANSPORT>."))
    (%validate-timeouts timeout idle-timeout)
    (let ((validated-headers (%validate-header-alist headers "Provider headers" :reject-sensitive t))
          (validated-attribution (%validate-header-alist
                                  attribution "Provider attribution headers" :reject-sensitive t)))
      (unless (and (listp capabilities)
                   (every (lambda (capability) (typep capability '<model-capability>)) capabilities))
        (error 'invalid-provider-config
               :reason "Provider model capabilities must be a list of <MODEL-CAPABILITY> instances."))
      (when (and diagnostics (not (typep diagnostics '<diagnostics-sink>)))
        (error 'invalid-provider-config
               :reason "Provider diagnostics must be NIL or a <DIAGNOSTICS-SINK>."))
      (unless (and (integerp default-max-tokens) (plusp default-max-tokens))
        (error 'invalid-provider-config
               :reason "Provider default max tokens must be a positive integer."))
      (unless (and (stringp auth-header) (plusp (length auth-header))
                   (not (%contains-control-char-p auth-header))
                   (not (position #\Space auth-header))
                   (not (position #\: auth-header)))
        (error 'invalid-provider-config
               :reason "Provider auth header name must be a valid header name string."))
      (setf (slot-value provider 'base-url) base-url
            (slot-value provider 'endpoint) endpoint
            (slot-value provider 'headers) validated-headers
            (slot-value provider 'attribution-headers) validated-attribution
            (slot-value provider 'model-capabilities) (copy-list capabilities)
            (slot-value provider 'auth-header-name) auth-header
            (slot-value provider 'auth-prefix)
            (or (%http-provider-auth-prefix provider) "")))))

(defgeneric provider-model-capabilities (provider)
  (:documentation "Return the advisory model capability catalog for PROVIDER."))

(defmethod provider-model-capabilities ((provider <http-llm-provider>))
  (copy-list (http-provider-model-capabilities provider)))

(defmethod provider-model-capabilities ((provider <llm-provider>))
  (declare (ignore provider))
  nil)

(defgeneric provider-model-capability (provider model)
  (:documentation "Return advisory capability metadata for MODEL under PROVIDER, or NIL."))

(defmethod provider-model-capability ((provider <http-llm-provider>) model)
  (check-type model string)
  (find model (provider-model-capabilities provider)
        :key #'model-capability-model
        :test #'string=))

(defmethod provider-model-capability ((provider <llm-provider>) model)
  (check-type model string)
  (find model (provider-model-capabilities provider)
        :key #'model-capability-model
        :test #'string=))

(defgeneric provider-config-summary (provider)
  (:documentation "Return a safe configuration plist for PROVIDER that contains no secret values."))

(defgeneric %provider-kind (provider)
  (:documentation "Return the configuration kind keyword for PROVIDER."))

(defmethod %provider-kind ((provider <http-llm-provider>))
  (declare (ignore provider))
  :http-llm)

(defmethod %provider-kind ((provider <llm-provider>))
  (declare (ignore provider))
  :llm)

(defmethod provider-config-summary ((provider <http-llm-provider>))
  (list :kind (%provider-kind provider)
        :provider-id (provider-id provider)
        :model (http-provider-model provider)
        :base-url (http-provider-base-url provider)
        :endpoint (http-provider-endpoint provider)
        :credential (credential-reference-description (http-provider-credential-reference provider))
        :credential-available-p (provider-credential-available-p provider)
        :timeout (http-provider-timeout provider)
        :idle-timeout (http-provider-idle-timeout provider)
        :headers (mapcar #'car (http-provider-headers provider))
        :attribution-headers (mapcar #'car (http-provider-attribution-headers provider))
        :model-capabilities (mapcar #'model-capability-model
                                    (provider-model-capabilities provider))))

(defmethod provider-config-summary ((provider <llm-provider>))
  (list :kind (%provider-kind provider)
        :provider-id (provider-id provider)))

(defgeneric provider-credential-available-p (provider)
  (:documentation "Return true when PROVIDER's credential reference resolves to a non-empty secret.

Never returns or exposes the secret and never signals resolution errors."))

(defmethod provider-credential-available-p ((provider <http-llm-provider>))
  (handler-case
      (let ((secret (resolve-credential (http-provider-credential-provider provider)
                                        (http-provider-credential-reference provider)
                                        :provider-id (provider-id provider))))
        (and (stringp secret) (plusp (length secret))))
    (error () nil)))

(defmethod provider-credential-available-p ((provider <llm-provider>))
  (declare (ignore provider))
  nil)

(defgeneric provider-adapter-features (provider)
  (:documentation "Return adapter-level feature keywords supported by PROVIDER."))

(defmethod provider-adapter-features ((provider <llm-provider>))
  (declare (ignore provider))
  '(:streaming :streaming-v2))

(defmethod provider-adapter-features ((provider <http-llm-provider>))
  (declare (ignore provider))
  '(:streaming :streaming-v2 :tools :system-prompt :temperature :max-tokens :images :files))

(defgeneric provider-capability-catalog (provider)
  (:documentation "Return a safe provider-level capability catalog plist for PROVIDER."))

(defun %provider-catalog-models (provider)
  (mapcar #'model-capability-plist (provider-model-capabilities provider)))

(defun %merge-features (&rest feature-lists)
  (let ((result '()))
    (dolist (features feature-lists)
      (dolist (feature features)
        (unless (member feature result :test #'eq)
          (setf result (append result (list feature))))))
    result))

(defmethod provider-capability-catalog ((provider <llm-provider>))
  (let* ((summary (provider-config-summary provider))
         (models (%provider-catalog-models provider))
         (adapter-features (provider-adapter-features provider)))
    (list :provider-id (provider-id provider)
          :kind (getf summary :kind)
          :default-model (getf summary :model)
          :summary summary
          :credential-available-p (provider-credential-available-p provider)
          :adapter-features (copy-list adapter-features)
          :models models
          :model-count (length models)
          :features (%merge-features
                     adapter-features
                     (mapcan #'model-capability-features
                             (provider-model-capabilities provider))))))


(defgeneric provider-diagnostics (provider level message &key data)
  (:documentation "Emit a provider diagnostic MESSAGE through PROVIDER's optional sink.

Callers must pass only safe, already-redacted data."))

(defmethod provider-diagnostics ((provider <http-llm-provider>) level message &key data)
  (let ((sink (http-provider-diagnostics provider)))
    (when sink
      (handler-case
          (progn
            (diagnostics-write sink level message :data data)
            t)
        (error () nil)))))

(defun %emit-provider-diagnostic (provider level message &key data)
  (handler-case
      (when (typep provider '<http-llm-provider>)
        (provider-diagnostics provider level message :data data))
    (error () nil)))

;;; Provider-specific hook points for adapter files

(defgeneric %provider-extra-http-headers (provider)
  (:documentation "Return provider/API-version specific headers as an alist."))

(defmethod %provider-extra-http-headers ((provider <http-llm-provider>))
  (declare (ignore provider))
  nil)

(defun %provider-http-headers (provider secret &key accept)
  (let ((headers (list (cons "User-Agent" "lisp-harness/0.1.0"))))
    (when accept
      (push (cons "Accept" accept) headers))
    (push (cons (%http-provider-auth-header-name provider)
                (concatenate 'string (%http-provider-auth-prefix provider) secret))
          headers)
    (dolist (entry (%provider-extra-http-headers provider))
      (push (cons (car entry) (cdr entry)) headers))
    (dolist (entry (http-provider-attribution-headers provider))
      (push (cons (car entry) (cdr entry)) headers))
    (dolist (entry (http-provider-headers provider))
      (push (cons (car entry) (cdr entry)) headers))
    (nreverse headers)))

(defun %provider-diagnostic-request (provider operation)
  (%emit-provider-diagnostic
   provider :debug "Provider request"
   :data (list :provider-id (provider-id provider)
               :operation operation
               :model (http-provider-model provider)
               :endpoint (http-provider-endpoint provider))))

(defun %provider-diagnostic-response (provider operation status)
  (%emit-provider-diagnostic
   provider :info "Provider response"
   :data (list :provider-id (provider-id provider)
               :operation operation
               :status status)))

(defun %provider-resolve-secret (provider)
  (resolve-credential (http-provider-credential-provider provider)
                      (http-provider-credential-reference provider)
                      :provider-id (provider-id provider)))

(defun %provider-open-request-stream (provider body &key secret cancellation-token)
  (let ((secret (or secret (%provider-resolve-secret provider))))
    (handler-case
        (http-transport-open-stream
         (http-provider-transport provider)
         (make-http-request :method :post
                            :url (%provider-url provider)
                            :headers (%provider-http-headers provider secret
                                                              :accept "text/event-stream")
                            :body body
                            :timeout (http-provider-timeout provider)
                            :idle-timeout (http-provider-idle-timeout provider)
                            :cancellation-token cancellation-token
                            :provider-id (provider-id provider)))
      (error (condition)
        (%signal-mapped-provider-condition provider condition secret)))))

(defun %provider-send-request (provider body &key secret)
  (let ((secret (or secret (%provider-resolve-secret provider))))
    (handler-case
        (http-transport-send
         (http-provider-transport provider)
         (make-http-request :method :post
                            :url (%provider-url provider)
                            :headers (%provider-http-headers provider secret
                                                              :accept "application/json")
                            :body body
                            :timeout (http-provider-timeout provider)
                            :idle-timeout (http-provider-idle-timeout provider)
                            :provider-id (provider-id provider)))
      (error (condition)
        (%signal-mapped-provider-condition provider condition secret)))))

;;; HTTP error and retry helpers

(defun %request-id-from-headers (headers)
  (or (http-header-value headers "x-request-id")
      (http-header-value headers "request-id")
      (http-header-value headers "x-ds-trace-id")
      (http-header-value headers "x-trace-id")
      (http-header-value headers "anthropic-request-id")))

(defun %parse-http-date-seconds (text)
  (handler-case
      (let* ((cleaned (remove #\, text))
             (parts (remove "" (uiop:split-string cleaned :separator '(#\Space))
                            :test #'string=)))
        (when (< (length parts) 5)
          (return-from %parse-http-date-seconds nil))
        (let* ((day (parse-integer (second parts)))
               (month-name (third parts))
               (year (parse-integer (fourth parts)))
               (time-parts (uiop:split-string (fifth parts) :separator '(#\:)))
               (month (cdr (assoc (string-upcase month-name)
                                  '(("JAN" . 1) ("FEB" . 2) ("MAR" . 3)
                                    ("APR" . 4) ("MAY" . 5) ("JUN" . 6)
                                    ("JUL" . 7) ("AUG" . 8) ("SEP" . 9)
                                    ("OCT" . 10) ("NOV" . 11) ("DEC" . 12))
                                  :test #'string=))))
          (when (and month (= (length time-parts) 3))
            (let ((hour (parse-integer (first time-parts)))
                  (minute (parse-integer (second time-parts)))
                  (second (parse-integer (third time-parts))))
              (let ((target (encode-universal-time second minute hour day month year 0))
                    (now (get-universal-time)))
                (max 0 (- target now)))))))
    (error () nil)))

(defun %parse-retry-after (value)
  (when (and (stringp value) (plusp (length value)))
    (let ((trimmed (string-trim '(#\Space #\Tab) value)))
      (cond
        ((every #'digit-char-p trimmed)
         (parse-integer trimmed :junk-allowed t))
        ((plusp (length trimmed))
         (or (%parse-http-date-seconds trimmed)
             (let ((number (ignore-errors
                               (let ((*read-default-float-format* 'double-float))
                                 (multiple-value-bind (parsed position)
                                     (read-from-string trimmed t nil)
                                   (when (and (numberp parsed)
                                              (= position (length trimmed))
                                              (>= parsed 0))
                                     (ceiling parsed)))))))
               number)))
        (t nil)))))

(defun %json-object-message (object)
  (cond
    ((typep object '<json-object>)
     (let ((value (json-object-get object "message")))
       (and (stringp value) value)))
    ((stringp object) object)
    (t nil)))

(defun %extract-error-message-and-code (body)
  (handler-case
      (let ((decoded (json-decode body)))
        (when (typep decoded '<json-object>)
          (let* ((error-object (json-object-get decoded "error"))
                 (message (or (%json-object-message error-object)
                              (let ((candidate (json-object-get decoded "message")))
                                (and (stringp candidate) candidate))
                              (let ((candidate (json-object-get decoded "detail")))
                                (and (stringp candidate) candidate))))
                 (code-raw (cond
                             ((typep error-object '<json-object>)
                              (or (json-object-get error-object "code")
                                  (json-object-get error-object "type")))
                             (t (json-object-get decoded "code"))))
                 (code (cond
                         ((stringp code-raw) code-raw)
                         ((numberp code-raw) (format nil "~D" code-raw))
                         (t nil))))
            (values message code))))
    (error () (values nil nil))))

(defun %sanitize-provider-text (text secret &key (limit 500))
  (let* ((redacted (redact-secret (or text "") secret))
         (trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) redacted)))
    (if (> (length trimmed) limit)
        (concatenate 'string (subseq trimmed 0 limit) "...")
        trimmed)))

(defun %keywordify-code (code)
  (when (and (stringp code) (plusp (length code)))
    (let* ((lower (string-downcase code))
           (cleaned (map 'string
                         (lambda (char)
                           (if (or (alphanumericp char) (char= char #\-))
                               char
                               #\-))
                         lower)))
      (intern (string-upcase cleaned) :keyword))))

(defun %context-overflow-code-p (code)
  (member code '(:context-length-exceeded :context-window-exceeded
                 :context-overflow :prompt-too-long :too-many-tokens
                 :maximum-context-length-exceeded :input-too-long)
          :test #'eq))

(defun %context-overflow-message-p (message)
  (when (stringp message)
    (let ((lower (string-downcase message)))
      (some (lambda (needle) (not (null (search needle lower))))
            '("context_length_exceeded" "context length" "context window"
              "maximum context" "too many tokens" "prompt is too long"
              "input is too long" "request too large" "exceeds the model")))))

(defun %map-http-provider-error (provider response body &key secret)
  (let* ((id (provider-id provider))
         (status (http-response-status response))
         (headers (http-response-headers response))
         (request-id (%request-id-from-headers headers))
         (retry-after (%parse-retry-after (http-header-value headers "retry-after")))
         (body-text (if (and body (stringp body)) body (http-response-body response)))
         (message-from-body-code (multiple-value-list (%extract-error-message-and-code body-text)))
         (body-message (first message-from-body-code))
         (body-code (%keywordify-code (second message-from-body-code)))
         (message (%sanitize-provider-text
                   (or (and body-message (plusp (length body-message)) body-message)
                       (format nil "Provider ~S returned HTTP ~D." id status))
                   secret))
         (context-overflow (or (= status 413)
                               (%context-overflow-code-p body-code)
                               (%context-overflow-message-p body-message))))
    (let ((condition
            (if context-overflow
                (make-provider-error :context-overflow id
                                     :message message
                                     :status-code status
                                     :code (or body-code :context-overflow)
                                     :request-id request-id)
                (map-provider-status id status
                                     :message message
                                     :retry-after retry-after
                                     :code body-code
                                     :request-id request-id))))
      (%emit-provider-diagnostic
       provider :warn "Provider HTTP error"
       :data (list :provider-id id
                   :status status
                   :code (provider-error-code condition)
                   :request-id request-id))
      condition)))

(defun %signal-mapped-provider-condition (provider condition secret)
  (when (typep condition 'http-transport-error)
    (%emit-provider-diagnostic
     provider :warn "Provider transport error"
     :data (list :provider-id (provider-id provider)
                 :kind (http-transport-error-kind condition)
                 :message (%sanitize-provider-text
                           (http-transport-error-message condition) secret))))
  (when (typep condition 'http-transport-unavailable)
    (%emit-provider-diagnostic
     provider :error "Provider transport unavailable"
     :data (list :provider-id (provider-id provider))))
  (cond
    ((typep condition 'llm-stream-cancelled)
     (error condition))
    ((typep condition 'provider-error)
     ;; Ensure adapter/provider errors also cannot leak a resolved secret.
     (error condition))
    ((typep condition 'http-transport-error)
     (let ((kind (http-transport-error-kind condition))
           (message (%sanitize-provider-text
                     (http-transport-error-message condition) secret)))
       (case kind
         (:cancelled
          (error 'llm-stream-cancelled
                 :provider-id (provider-id provider)
                 :reason message))
         ((:idle-timeout :total-timeout :timeout)
          (error 'provider-timeout-error
                 :provider-id (provider-id provider)
                 :message message
                 :cause condition
                 :kind :timeout
                 :code kind))
         (:invalid-url
          (error 'provider-invalid-request-error
                 :provider-id (provider-id provider)
                 :message message
                 :cause condition
                 :kind :invalid-request
                 :code :invalid-url))
         (:protocol
          (error 'provider-response-error
                 :provider-id (provider-id provider)
                 :message message
                 :cause condition
                 :kind :response
                 :code :malformed-response))
         (:tls-error
          (error 'provider-unexpected-error
                 :provider-id (provider-id provider)
                 :message message
                 :cause condition
                 :kind :unexpected
                 :code :tls-error))
         (otherwise
          (error 'provider-transient-error
                 :provider-id (provider-id provider)
                 :message message
                 :cause condition
                 :kind :transient
                 :code kind)))))
    ((typep condition 'http-transport-unavailable)
     (error 'provider-unexpected-error
            :provider-id (provider-id provider)
            :message (%sanitize-provider-text
                      (provider-adapter-error-reason condition) secret)
            :cause condition
            :kind :unexpected
            :code :transport-unavailable))
    ((typep condition 'provider-authentication-error)
     (error condition))
    ((typep condition 'invalid-provider-config)
     (error condition))
    ((typep condition 'provider-adapter-error)
     (error 'provider-unexpected-error
            :provider-id (provider-id provider)
            :message (%sanitize-provider-text
                      (provider-adapter-error-reason condition) secret)
            :cause condition
            :kind :unexpected
            :code :adapter-error))
    (t
     (error 'provider-unexpected-error
            :provider-id (provider-id provider)
            :message (%sanitize-provider-text (princ-to-string condition) secret)
            :cause condition
            :kind :unexpected
            :code :unexpected))))

(defun %provider-unexpected-response (provider message &key cause code secret)
  (error 'provider-response-error
         :provider-id (provider-id provider)
         :message (%sanitize-provider-text message secret)
         :cause cause
         :kind :response
         :code (or code :malformed-response)))

(defun %provider-transient-response (provider message &key cause code secret)
  (error 'provider-transient-error
         :provider-id (provider-id provider)
         :message (%sanitize-provider-text message secret)
         :cause cause
         :kind :transient
         :code (or code :incomplete-stream)))
