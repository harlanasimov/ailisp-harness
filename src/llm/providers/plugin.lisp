(in-package #:ailh-llm-providers)

;;; Concrete provider plugins

(defclass provider-adapter-plugin (plugin)
  ((provider :initarg :provider
             :initform nil
             :accessor provider-adapter-plugin-provider)
   (registry :initarg :registry
             :initform nil
             :accessor provider-adapter-plugin-registry))
  (:documentation "Base built-in provider plugin that creates and registers one concrete LLM provider.

The provider is constructed from validated shared config specs using only
credential references, registered into the kernel :PROVIDER-REGISTRY service,
and removed or restored when the plugin scope is disposed."))

(defgeneric %provider-plugin-build-provider (plugin context)
  (:documentation "Build the concrete LLM provider configured by PLUGIN."))

(defgeneric %provider-plugin-config (plugin)
  (:documentation "Return a declarative provider config plist for PLUGIN."))

(defmethod plugin-initialize ((plugin provider-adapter-plugin) context)
  (setf (provider-adapter-plugin-provider plugin)
        (%provider-plugin-build-provider plugin context))
  plugin)

(defun %provider-plugin-make-provider (plugin context config)
  (declare (ignore plugin))
  (let ((credential-provider (context-credential-provider context))
        (diagnostics (context-diagnostics-sink context)))
    (apply #'make-provider-from-config
           config
           (append
            (when credential-provider
              (list :credential-provider credential-provider))
            (when diagnostics
              (list :diagnostics diagnostics))))))

(defun %provider-plugin-credential-config (plugin)
  (let ((credential-name (plugin-config-value plugin :credential-name)))
    (if credential-name
        (list :credential-name credential-name)
        (list :credential-env (plugin-config-value plugin :credential-env)))))

(defmethod plugin-activate ((plugin provider-adapter-plugin) context)
  (let* ((provider (or (provider-adapter-plugin-provider plugin)
                       (progn
                         (plugin-initialize plugin context)
                         (provider-adapter-plugin-provider plugin))))
         (registry
           (handler-case
               (plugin-resolve-service :provider-registry :context context)
             (error () nil)))
         (provider-id (provider-id provider))
         (replace-provider-p (plugin-config-value plugin :replace-provider)))
    (unless (typep registry 'provider-registry)
      (error 'invalid-provider-config
             :reason "Provider plugin requires an available :PROVIDER-REGISTRY service."))
    (let* ((previous (provider-registry-find registry provider-id))
           (previous-present-p (not (null previous))))
      (when (and previous-present-p (not replace-provider-p))
        (error 'invalid-provider-config
               :reason (format nil "Provider ~S is already registered; set :REPLACE-PROVIDER T to replace it."
                               provider-id)))
      (when previous-present-p
        (provider-registry-remove registry provider-id))
      (handler-case
          (provider-registry-register registry provider)
        (error (condition)
          (when previous-present-p
            (handler-case (provider-registry-register registry previous)
              (error () nil)))
          (error condition)))
      (setf (provider-adapter-plugin-registry plugin) registry)
      (plugin-register-resource
       (lambda ()
         (when (eq (provider-registry-find registry provider-id) provider)
           (provider-registry-remove registry provider-id))
         (when (and previous-present-p previous)
           (handler-case (provider-registry-register registry previous)
             (error () nil))))
       :description (format nil "unregister provider ~S" provider-id))
      (diagnostics-emit context :info
                        (format nil "Provider plugin ~S registered provider ~S."
                                (plugin-id plugin) provider-id)
                        :data (append
                               (list :plugin-id (plugin-id plugin)
                                     :service-id :provider-registry
                                     :provider-id provider-id
                                     :replaced-p previous-present-p)
                               (provider-config-summary provider)))
      plugin)))

(defmethod plugin-stop ((plugin provider-adapter-plugin) context)
  (let ((provider (provider-adapter-plugin-provider plugin)))
    (when provider
      (diagnostics-emit context :info
                        (format nil "Provider plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :provider-registry
                                    :provider-id (provider-id provider)))))
  (setf (provider-adapter-plugin-provider plugin) nil
        (provider-adapter-plugin-registry plugin) nil)
  plugin)

(defmethod plugin-unload ((plugin provider-adapter-plugin) context)
  (declare (ignore context))
  (setf (provider-adapter-plugin-provider plugin) nil
        (provider-adapter-plugin-registry plugin) nil)
  plugin)

(defmethod plugin-health ((plugin provider-adapter-plugin) context)
  (declare (ignore context))
  (let ((provider (provider-adapter-plugin-provider plugin))
        (registry (provider-adapter-plugin-registry plugin)))
    (if (and provider
             registry
             (eq (provider-registry-find registry (provider-id provider))
                 provider))
        :healthy
        :degraded)))

(defclass deepseek-provider-plugin (provider-adapter-plugin) ()
  (:documentation "Built-in DeepSeek provider plugin."))

(defclass openai-compatible-provider-plugin (provider-adapter-plugin) ()
  (:documentation "Built-in OpenAI-compatible provider plugin."))

(defclass anthropic-provider-plugin (provider-adapter-plugin) ()
  (:documentation "Built-in Anthropic provider plugin."))

(defclass gemini-provider-plugin (provider-adapter-plugin) ()
  (:documentation "Built-in Gemini provider plugin."))

(defmethod plugin-config-spec ((plugin deepseek-provider-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :provider-id
                          :type 'symbol
                          :default :deepseek)
        (make-config-spec :base-url
                          :type 'string
                          :default "https://api.deepseek.com/anthropic")
        (make-config-spec :endpoint
                          :type 'string
                          :default "/v1/messages")
        (make-config-spec :model
                          :type 'string
                          :default "deepseek-chat")
        (make-config-spec :timeout
                          :type 'real
                          :default 60)
        (make-config-spec :idle-timeout
                          :type 'real
                          :default 30)
        (make-config-spec :credential-env
                          :type 'string
                          :default "DEEPSEEK_API_KEY")
        (make-config-spec :credential-name
                          :type '(or null string symbol)
                          :default nil)
        (make-config-spec :default-max-tokens
                          :type 'integer
                          :default 4096)
        (make-config-spec :api-version
                          :type 'string
                          :default "2023-06-01")
        (make-config-spec :model-capabilities
                          :type '(or null list)
                          :default nil)
        (make-config-spec :replace-provider
                          :type '(member t nil)
                          :default t)))

(defmethod plugin-config-spec ((plugin openai-compatible-provider-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :provider-id
                          :type 'symbol
                          :default :openai-compatible)
        (make-config-spec :base-url
                          :type 'string
                          :default "https://api.openai.com/v1")
        (make-config-spec :endpoint
                          :type 'string
                          :default "/chat/completions")
        (make-config-spec :model
                          :type 'string
                          :default "gpt-4o-mini")
        (make-config-spec :timeout
                          :type 'real
                          :default 60)
        (make-config-spec :idle-timeout
                          :type 'real
                          :default 30)
        (make-config-spec :credential-env
                          :type 'string
                          :default "OPENAI_API_KEY")
        (make-config-spec :credential-name
                          :type '(or null string symbol)
                          :default nil)
        (make-config-spec :default-max-tokens
                          :type 'integer
                          :default 4096)
        (make-config-spec :include-stream-usage
                          :type '(member t nil)
                          :default t)
        (make-config-spec :reasoning-effort
                          :type '(or null string)
                          :default nil)
        (make-config-spec :model-capabilities
                          :type '(or null list)
                          :default nil)
        (make-config-spec :replace-provider
                          :type '(member t nil)
                          :default t)))

(defmethod plugin-config-spec ((plugin anthropic-provider-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :provider-id
                          :type 'symbol
                          :default :anthropic)
        (make-config-spec :base-url
                          :type 'string
                          :default "https://api.anthropic.com/v1")
        (make-config-spec :endpoint
                          :type 'string
                          :default "/messages")
        (make-config-spec :model
                          :type 'string
                          :default "claude-sonnet-4-20250514")
        (make-config-spec :timeout
                          :type 'real
                          :default 60)
        (make-config-spec :idle-timeout
                          :type 'real
                          :default 30)
        (make-config-spec :credential-env
                          :type 'string
                          :default "ANTHROPIC_API_KEY")
        (make-config-spec :credential-name
                          :type '(or null string symbol)
                          :default nil)
        (make-config-spec :default-max-tokens
                          :type 'integer
                          :default 4096)
        (make-config-spec :api-version
                          :type 'string
                          :default "2023-06-01")
        (make-config-spec :model-capabilities
                          :type '(or null list)
                          :default nil)
        (make-config-spec :replace-provider
                          :type '(member t nil)
                          :default t)))

(defmethod plugin-config-spec ((plugin gemini-provider-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :provider-id
                          :type 'symbol
                          :default :gemini)
        (make-config-spec :base-url
                          :type 'string
                          :default "https://generativelanguage.googleapis.com/v1beta")
        (make-config-spec :endpoint
                          :type 'string
                          :default "/models")
        (make-config-spec :model
                          :type 'string
                          :default "gemini-2.0-flash")
        (make-config-spec :timeout
                          :type 'real
                          :default 60)
        (make-config-spec :idle-timeout
                          :type 'real
                          :default 30)
        (make-config-spec :credential-env
                          :type 'string
                          :default "GEMINI_API_KEY")
        (make-config-spec :credential-name
                          :type '(or null string symbol)
                          :default nil)
        (make-config-spec :default-max-tokens
                          :type 'integer
                          :default 4096)
        (make-config-spec :model-capabilities
                          :type '(or null list)
                          :default nil)
        (make-config-spec :replace-provider
                          :type '(member t nil)
                          :default t)))

(defmethod %provider-plugin-config ((plugin deepseek-provider-plugin))
  (let ((capabilities (plugin-config-value plugin :model-capabilities)))
    (append
     (list :kind :deepseek
           :id (plugin-config-value plugin :provider-id)
           :base-url (plugin-config-value plugin :base-url)
           :endpoint (plugin-config-value plugin :endpoint)
           :model (plugin-config-value plugin :model)
           :timeout (plugin-config-value plugin :timeout)
           :idle-timeout (plugin-config-value plugin :idle-timeout)
           :default-max-tokens (plugin-config-value plugin :default-max-tokens)
           :api-version (plugin-config-value plugin :api-version))
     (%provider-plugin-credential-config plugin)
     (when capabilities
       (list :model-capabilities capabilities)))))

(defmethod %provider-plugin-config ((plugin openai-compatible-provider-plugin))
  (let ((capabilities (plugin-config-value plugin :model-capabilities)))
    (append
     (list :kind :openai-compatible
           :id (plugin-config-value plugin :provider-id)
           :base-url (plugin-config-value plugin :base-url)
           :endpoint (plugin-config-value plugin :endpoint)
           :model (plugin-config-value plugin :model)
           :timeout (plugin-config-value plugin :timeout)
           :idle-timeout (plugin-config-value plugin :idle-timeout)
           :default-max-tokens (plugin-config-value plugin :default-max-tokens)
           :include-stream-usage (plugin-config-value plugin :include-stream-usage)
           :reasoning-effort (plugin-config-value plugin :reasoning-effort))
     (%provider-plugin-credential-config plugin)
     (when capabilities
       (list :model-capabilities capabilities)))))

(defmethod %provider-plugin-config ((plugin anthropic-provider-plugin))
  (let ((capabilities (plugin-config-value plugin :model-capabilities)))
    (append
     (list :kind :anthropic
           :id (plugin-config-value plugin :provider-id)
           :base-url (plugin-config-value plugin :base-url)
           :endpoint (plugin-config-value plugin :endpoint)
           :model (plugin-config-value plugin :model)
           :timeout (plugin-config-value plugin :timeout)
           :idle-timeout (plugin-config-value plugin :idle-timeout)
           :default-max-tokens (plugin-config-value plugin :default-max-tokens)
           :api-version (plugin-config-value plugin :api-version))
     (%provider-plugin-credential-config plugin)
     (when capabilities
       (list :model-capabilities capabilities)))))

(defmethod %provider-plugin-config ((plugin gemini-provider-plugin))
  (let ((capabilities (plugin-config-value plugin :model-capabilities)))
    (append
     (list :kind :gemini
           :id (plugin-config-value plugin :provider-id)
           :base-url (plugin-config-value plugin :base-url)
           :endpoint (plugin-config-value plugin :endpoint)
           :model (plugin-config-value plugin :model)
           :timeout (plugin-config-value plugin :timeout)
           :idle-timeout (plugin-config-value plugin :idle-timeout)
           :default-max-tokens (plugin-config-value plugin :default-max-tokens))
     (%provider-plugin-credential-config plugin)
     (when capabilities
       (list :model-capabilities capabilities)))))

(defmethod %provider-plugin-build-provider ((plugin provider-adapter-plugin) context)
  (%provider-plugin-make-provider plugin context (%provider-plugin-config plugin)))

(defun make-deepseek-provider-plugin
    (&key (id :provider/deepseek) (version +ailisp-harness-version+)
          (provider-id nil provider-id-supplied-p)
          (base-url nil base-url-supplied-p)
          (endpoint nil endpoint-supplied-p)
          (model nil model-supplied-p)
          (timeout nil timeout-supplied-p)
          (idle-timeout nil idle-timeout-supplied-p)
          (credential-env nil credential-env-supplied-p)
          (credential-name nil credential-name-supplied-p)
          (default-max-tokens nil default-max-tokens-supplied-p)
          (api-version nil api-version-supplied-p)
          (model-capabilities nil model-capabilities-supplied-p)
          (replace-provider nil replace-provider-supplied-p))
  "Create the built-in DeepSeek provider plugin."
  (make-instance 'deepseek-provider-plugin
                 :id id
                 :name "DeepSeek provider plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :provided-services nil
                 :required-services
                 (list (list :id :provider-registry :contract-version "1.0"))
                 :optional-services
                 (list (list :id :credential-provider
                             :contract-version
                             +credential-provider-service-contract-version+))
                 :config
                 (append
                  (when provider-id-supplied-p (list :provider-id provider-id))
                  (when base-url-supplied-p (list :base-url base-url))
                  (when endpoint-supplied-p (list :endpoint endpoint))
                  (when model-supplied-p (list :model model))
                  (when timeout-supplied-p (list :timeout timeout))
                  (when idle-timeout-supplied-p
                    (list :idle-timeout idle-timeout))
                  (when credential-env-supplied-p
                    (list :credential-env credential-env))
                  (when credential-name-supplied-p
                    (list :credential-name credential-name))
                  (when default-max-tokens-supplied-p
                    (list :default-max-tokens default-max-tokens))
                  (when api-version-supplied-p
                    (list :api-version api-version))
                  (when model-capabilities-supplied-p
                    (list :model-capabilities model-capabilities))
                  (when replace-provider-supplied-p
                    (list :replace-provider replace-provider)))))

(defun make-openai-compatible-provider-plugin
    (&key (id :provider/openai-compatible) (version +ailisp-harness-version+)
          (provider-id nil provider-id-supplied-p)
          (base-url nil base-url-supplied-p)
          (endpoint nil endpoint-supplied-p)
          (model nil model-supplied-p)
          (timeout nil timeout-supplied-p)
          (idle-timeout nil idle-timeout-supplied-p)
          (credential-env nil credential-env-supplied-p)
          (credential-name nil credential-name-supplied-p)
          (default-max-tokens nil default-max-tokens-supplied-p)
          (include-stream-usage nil include-stream-usage-supplied-p)
          (reasoning-effort nil reasoning-effort-supplied-p)
          (model-capabilities nil model-capabilities-supplied-p)
          (replace-provider nil replace-provider-supplied-p))
  "Create the built-in OpenAI-compatible provider plugin."
  (make-instance 'openai-compatible-provider-plugin
                 :id id
                 :name "OpenAI-compatible provider plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :provided-services nil
                 :required-services
                 (list (list :id :provider-registry :contract-version "1.0"))
                 :optional-services
                 (list (list :id :credential-provider
                             :contract-version
                             +credential-provider-service-contract-version+))
                 :config
                 (append
                  (when provider-id-supplied-p (list :provider-id provider-id))
                  (when base-url-supplied-p (list :base-url base-url))
                  (when endpoint-supplied-p (list :endpoint endpoint))
                  (when model-supplied-p (list :model model))
                  (when timeout-supplied-p (list :timeout timeout))
                  (when idle-timeout-supplied-p
                    (list :idle-timeout idle-timeout))
                  (when credential-env-supplied-p
                    (list :credential-env credential-env))
                  (when credential-name-supplied-p
                    (list :credential-name credential-name))
                  (when default-max-tokens-supplied-p
                    (list :default-max-tokens default-max-tokens))
                  (when include-stream-usage-supplied-p
                    (list :include-stream-usage include-stream-usage))
                  (when reasoning-effort-supplied-p
                    (list :reasoning-effort reasoning-effort))
                  (when model-capabilities-supplied-p
                    (list :model-capabilities model-capabilities))
                  (when replace-provider-supplied-p
                    (list :replace-provider replace-provider)))))


(defun make-anthropic-provider-plugin
    (&key (id :provider/anthropic) (version +ailisp-harness-version+)
          (provider-id nil provider-id-supplied-p)
          (base-url nil base-url-supplied-p)
          (endpoint nil endpoint-supplied-p)
          (model nil model-supplied-p)
          (timeout nil timeout-supplied-p)
          (idle-timeout nil idle-timeout-supplied-p)
          (credential-env nil credential-env-supplied-p)
          (credential-name nil credential-name-supplied-p)
          (default-max-tokens nil default-max-tokens-supplied-p)
          (api-version nil api-version-supplied-p)
          (model-capabilities nil model-capabilities-supplied-p)
          (replace-provider nil replace-provider-supplied-p))
  "Create the built-in Anthropic provider plugin."
  (make-instance 'anthropic-provider-plugin
                 :id id
                 :name "Anthropic provider plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :provided-services nil
                 :required-services
                 (list (list :id :provider-registry :contract-version "1.0"))
                 :optional-services
                 (list (list :id :credential-provider
                             :contract-version
                             +credential-provider-service-contract-version+))
                 :config
                 (append
                  (when provider-id-supplied-p (list :provider-id provider-id))
                  (when base-url-supplied-p (list :base-url base-url))
                  (when endpoint-supplied-p (list :endpoint endpoint))
                  (when model-supplied-p (list :model model))
                  (when timeout-supplied-p (list :timeout timeout))
                  (when idle-timeout-supplied-p
                    (list :idle-timeout idle-timeout))
                  (when credential-env-supplied-p
                    (list :credential-env credential-env))
                  (when credential-name-supplied-p
                    (list :credential-name credential-name))
                  (when default-max-tokens-supplied-p
                    (list :default-max-tokens default-max-tokens))
                  (when api-version-supplied-p
                    (list :api-version api-version))
                  (when model-capabilities-supplied-p
                    (list :model-capabilities model-capabilities))
                  (when replace-provider-supplied-p
                    (list :replace-provider replace-provider)))))

(defun make-gemini-provider-plugin
    (&key (id :provider/gemini) (version +ailisp-harness-version+)
          (provider-id nil provider-id-supplied-p)
          (base-url nil base-url-supplied-p)
          (endpoint nil endpoint-supplied-p)
          (model nil model-supplied-p)
          (timeout nil timeout-supplied-p)
          (idle-timeout nil idle-timeout-supplied-p)
          (credential-env nil credential-env-supplied-p)
          (credential-name nil credential-name-supplied-p)
          (default-max-tokens nil default-max-tokens-supplied-p)
          (model-capabilities nil model-capabilities-supplied-p)
          (replace-provider nil replace-provider-supplied-p))
  "Create the built-in Gemini provider plugin."
  (make-instance 'gemini-provider-plugin
                 :id id
                 :name "Gemini provider plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :provided-services nil
                 :required-services
                 (list (list :id :provider-registry :contract-version "1.0"))
                 :optional-services
                 (list (list :id :credential-provider
                             :contract-version
                             +credential-provider-service-contract-version+))
                 :config
                 (append
                  (when provider-id-supplied-p (list :provider-id provider-id))
                  (when base-url-supplied-p (list :base-url base-url))
                  (when endpoint-supplied-p (list :endpoint endpoint))
                  (when model-supplied-p (list :model model))
                  (when timeout-supplied-p (list :timeout timeout))
                  (when idle-timeout-supplied-p
                    (list :idle-timeout idle-timeout))
                  (when credential-env-supplied-p
                    (list :credential-env credential-env))
                  (when credential-name-supplied-p
                    (list :credential-name credential-name))
                  (when default-max-tokens-supplied-p
                    (list :default-max-tokens default-max-tokens))
                  (when model-capabilities-supplied-p
                    (list :model-capabilities model-capabilities))
                  (when replace-provider-supplied-p
                    (list :replace-provider replace-provider)))))
