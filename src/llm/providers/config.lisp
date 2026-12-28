(in-package #:ailh-llm-providers)

(defparameter +provider-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :provider)
  "Allowed keys for declarative provider configuration plists.")

(defun %normalize-provider-kind (kind)
  (let ((value (cond
                 ((keywordp kind) kind)
                 ((stringp kind) (intern (string-upcase kind) :keyword))
                 ((symbolp kind) (intern (string-upcase (symbol-name kind)) :keyword))
                 (t nil))))
    (case value
      (:deepseek :deepseek)
      (:openai-compatible :openai-compatible)
      (:anthropic :anthropic)
      (:gemini :gemini)
      (otherwise
       (error 'invalid-provider-config
              :reason (format nil "Unknown provider kind ~S (expected :deepseek, :openai-compatible, :anthropic, or :gemini)."
                              kind))))))

(defun %provider-config-error (control &rest arguments)
  (error 'invalid-provider-config
         :reason (apply #'format nil control arguments)))

(defun %validate-provider-config (config kind)
  (unless (config-proper-plist-p config)
    (error 'invalid-provider-config
           :reason "Provider configuration must be an even-length property list."))
  (validate-config-plist (default-config-schema-registry) :provider config
                         :error-function #'%provider-config-error
                         :validate-children nil)
  (when (and (member kind '(:deepseek :anthropic :gemini) :test #'eq)
             (config-plist-key-p config :include-stream-usage))
    (error 'invalid-provider-config
           :reason "Provider option :include-stream-usage is only valid for :openai-compatible."))
  (when (and (member kind '(:openai-compatible :gemini) :test #'eq)
             (config-plist-key-p config :api-version))
    (error 'invalid-provider-config
           :reason "Provider option :api-version is only valid for Messages providers."))
  (when (and (member kind '(:deepseek :anthropic :gemini) :test #'eq)
             (config-plist-key-p config :reasoning-effort))
    (error 'invalid-provider-config
           :reason "Provider option :reasoning-effort is only valid for :openai-compatible."))
  (when (and (config-plist-key-p config :reasoning-effort)
             (getf config :reasoning-effort))
    (%normalize-reasoning-effort (getf config :reasoning-effort))))

(defun %credential-reference-from-config (config kind)
  (let ((has-ref (config-plist-key-p config :credential-reference))
        (has-env (config-plist-key-p config :credential-env))
        (has-name (config-plist-key-p config :credential-name)))
    (when (> (+ (if has-ref 1 0) (if has-env 1 0) (if has-name 1 0)) 1)
      (error 'invalid-provider-config
             :reason "Specify at most one of :credential-reference, :credential-env, or :credential-name."))
    (cond
      ((and has-ref (getf config :credential-reference))
       (let ((value (getf config :credential-reference)))
         (unless (credential-reference-p value)
           (error 'invalid-credential-reference
                  :reason "Provider :credential-reference must be a CREDENTIAL-REFERENCE, not a raw secret value."))
         value))
      (has-env
       (let ((variable (getf config :credential-env)))
         (unless (or (null variable) (stringp variable))
           (error 'invalid-credential-reference
                  :reason "Provider :credential-env must be an environment variable name string."))
         (if variable
             (make-environment-credential-reference :variable variable)
             (%default-credential-reference kind))))
      (has-name
       (let ((name (getf config :credential-name)))
         (unless (or (null name) (stringp name) (symbolp name))
           (error 'invalid-credential-reference
                  :reason "Provider :credential-name must be a string or symbol."))
         (if name
             (make-named-credential-reference :name name)
             (%default-credential-reference kind))))
      (t (%default-credential-reference kind)))))

(defun %default-credential-reference (kind)
  (case kind
    (:deepseek (make-environment-credential-reference :variable "DEEPSEEK_API_KEY"))
    (:openai-compatible (make-environment-credential-reference :variable "OPENAI_API_KEY"))
    (:anthropic (make-environment-credential-reference :variable "ANTHROPIC_API_KEY"))
    (:gemini (make-environment-credential-reference :variable "GEMINI_API_KEY"))
    (otherwise (error 'invalid-provider-config
                      :reason "Cannot choose a default credential reference for unknown provider kind."))))

(defun %append-config-option (args key value)
  (append args (list key value)))

(defun %config-attribution-headers (config)
  (let ((app-headers (make-attribution-headers
                      :app-name (when (config-plist-key-p config :app-name)
                                  (getf config :app-name))
                      :app-url (when (config-plist-key-p config :app-url)
                                 (getf config :app-url))))
        (explicit (when (config-plist-key-p config :attribution-headers)
                    (getf config :attribution-headers))))
    (when (and explicit (not (listp explicit)))
      (error 'invalid-provider-config
             :reason "Provider :attribution-headers must be an alist."))
    (append app-headers explicit)))

(defparameter +model-capability-config-keys+
  (config-schema-domain-keys (default-config-schema-registry) :model-capability)
  "Allowed keys for declarative model capability plists.")

(defun %normalize-model-capability-entry (entry)
  (cond
    ((typep entry 'model-capability) entry)
    ((stringp entry) (make-model-capability :model entry))
    ((and (listp entry) (evenp (length entry)) (or (null entry) (keywordp (car entry))))
     (validate-config-plist (default-config-schema-registry) :model-capability entry
                            :error-function #'%provider-config-error
                            :validate-children nil)
     (unless (getf entry :model)
       (error 'invalid-provider-config
              :reason "Model capability plists require a :model string."))
     (apply #'make-model-capability
            (loop for (key value) on entry by #'cddr
                  append (list key value))))
    (t
     (error 'invalid-provider-config
            :reason "Provider :model-capabilities must contain MODEL-CAPABILITY instances, plists, or model strings."))))

(defun %normalize-model-capabilities (value)
  (if (null value)
      nil
      (progn
        (unless (listp value)
          (error 'invalid-provider-config
                 :reason "Provider :model-capabilities must be a list."))
        (mapcar #'%normalize-model-capability-entry value))))

(defun make-provider-from-config (config &key
                                         (credential-provider nil credential-provider-supplied-p)
                                         (transport nil transport-supplied-p)
                                         (diagnostics nil diagnostics-supplied-p))
  "Create a concrete provider from declarative CONFIG plist.

CONFIG :KIND must be :DEEPSEEK, :OPENAI-COMPATIBLE, :ANTHROPIC, or :GEMINI.
Credentials must be declared through :CREDENTIAL-REFERENCE, :CREDENTIAL-ENV,
or :CREDENTIAL-NAME; raw secret values are rejected without echoing them."
  (unless (config-proper-plist-p config)
    (error 'invalid-provider-config
           :reason "Provider configuration must be an even-length property list."))
  (let* ((kind (%normalize-provider-kind (getf config :kind)))
         (args '()))
    (%validate-provider-config config kind)
    (let ((id (getf config :id)))
      (when id
        (unless (and (symbolp id) (not (null id)))
          (error 'invalid-provider-config
                 :reason "Provider :id must be a non-nil symbol."))
        (setf args (%append-config-option args :id id))))
    (dolist (key '(:base-url :endpoint :model :timeout :idle-timeout
                   :auth-header-name :auth-prefix :default-max-tokens))
      (when (config-plist-key-p config key)
        (setf args (%append-config-option args key (getf config key)))))
    (setf args (%append-config-option args :credential-reference
                                      (%credential-reference-from-config config kind)))
    (let ((credential-provider
            (cond
              (credential-provider-supplied-p credential-provider)
              ((config-plist-key-p config :credential-provider)
               (getf config :credential-provider))
              (t (make-environment-credential-provider)))))
      (unless (typep credential-provider 'credential-provider)
        (error 'invalid-credential-reference
               :reason "Provider :credential-provider must be a CREDENTIAL-PROVIDER."))
      (setf args (%append-config-option args :credential-provider credential-provider)))
    (let ((transport
            (cond
              (transport-supplied-p transport)
              ((config-plist-key-p config :transport) (getf config :transport))
              (t (make-curl-http-transport)))))
      (unless (typep transport 'http-transport)
        (error 'invalid-provider-config
               :reason "Provider :transport must be an HTTP-TRANSPORT."))
      (setf args (%append-config-option args :transport transport)))
    (when (config-plist-key-p config :headers)
      (setf args (%append-config-option args :headers (getf config :headers))))
    (when (or (config-plist-key-p config :attribution-headers)
              (config-plist-key-p config :app-name)
              (config-plist-key-p config :app-url))
      (setf args (%append-config-option args :attribution-headers
                                        (%config-attribution-headers config))))
    (when (config-plist-key-p config :model-capabilities)
      (setf args (%append-config-option args :model-capabilities
                                        (%normalize-model-capabilities
                                         (getf config :model-capabilities)))))
    (let ((diagnostics
            (cond
              (diagnostics-supplied-p diagnostics)
              ((config-plist-key-p config :diagnostics) (getf config :diagnostics))
              (t nil))))
      (when (and diagnostics (not (typep diagnostics 'diagnostics-sink)))
        (error 'invalid-provider-config
               :reason "Provider :diagnostics must be NIL or a DIAGNOSTICS-SINK."))
      (setf args (%append-config-option args :diagnostics diagnostics)))
    (case kind
      (:deepseek
       (when (config-plist-key-p config :api-version)
         (setf args (%append-config-option args :api-version (getf config :api-version))))
       (apply #'make-deepseek-provider args))
      (:openai-compatible
       (when (config-plist-key-p config :include-stream-usage)
         (setf args (%append-config-option args :include-stream-usage
                                           (getf config :include-stream-usage))))
       (when (config-plist-key-p config :reasoning-effort)
         (setf args (%append-config-option args :reasoning-effort
                                           (getf config :reasoning-effort))))
       (apply #'make-openai-compatible-provider args))
      (:anthropic
       (when (config-plist-key-p config :api-version)
         (setf args (%append-config-option args :api-version (getf config :api-version))))
       (apply #'make-anthropic-provider args))
      (:gemini
       (apply #'make-gemini-provider args)))))

(defun %replace-config-key (config key value)
  (let ((copy (copy-list config)))
    (setf (getf copy key) value)
    copy))

(defun install-provider-from-config (context config &key
                                                 (credential-provider nil credential-provider-supplied-p)
                                                 (transport nil transport-supplied-p)
                                                 (diagnostics nil diagnostics-supplied-p))
  "Build a provider from CONFIG and register it in CONTEXT's provider registry.

Credential provider precedence: explicit keyword, config entry, context
credential provider, then environment provider. Diagnostics default to the
context's diagnostics sink. Returns the installed provider."
  (check-type context context)
  (unless (config-proper-plist-p config)
    (error 'invalid-provider-config
           :reason "Provider configuration must be an even-length property list."))
  (let ((effective-config (copy-list config))
        (resolved-credential-provider nil)
        (resolved-transport nil)
        (resolved-diagnostics nil))
    (setf resolved-credential-provider
          (cond
            (credential-provider-supplied-p credential-provider)
            ((config-plist-key-p effective-config :credential-provider)
             (getf effective-config :credential-provider))
            (t (or (context-credential-provider context)
                   (make-environment-credential-provider)))))
    (unless (typep resolved-credential-provider 'credential-provider)
      (error 'invalid-credential-reference
             :reason "Credential provider must be a CREDENTIAL-PROVIDER."))
    (setf effective-config
          (%replace-config-key effective-config :credential-provider
                               resolved-credential-provider))
    (when (or transport-supplied-p
              (config-plist-key-p effective-config :transport))
      (setf resolved-transport
            (if transport-supplied-p
                transport
                (getf effective-config :transport)))
      (unless (typep resolved-transport 'http-transport)
        (error 'invalid-provider-config
               :reason "Provider transport must be an HTTP-TRANSPORT."))
      (setf effective-config
            (%replace-config-key effective-config :transport resolved-transport)))
    (setf resolved-diagnostics
          (cond
            (diagnostics-supplied-p diagnostics)
            ((config-plist-key-p effective-config :diagnostics)
             (getf effective-config :diagnostics))
            (t (context-diagnostics-sink context))))
    (when (and resolved-diagnostics
               (not (typep resolved-diagnostics 'diagnostics-sink)))
      (error 'invalid-provider-config
             :reason "Diagnostics sink must be NIL or a DIAGNOSTICS-SINK."))
    (setf effective-config
          (%replace-config-key effective-config :diagnostics resolved-diagnostics))
    (let* ((provider (make-provider-from-config effective-config))
           (registry
             (multiple-value-bind (existing found-p)
                 (context-resolve-service context :provider-registry)
               (cond
                 (found-p existing)
                 ((context-service-registry context)
                  (error 'provider-registry-missing))
                 (t
                  (install-provider-registry
                   context (make-provider-registry)))))))
      (provider-registry-register registry provider)
      provider)))
