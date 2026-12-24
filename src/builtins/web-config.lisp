(in-package #:ailh-builtins)

(register-default-config-domain :web
  :description "Web fetch/search policy, bounds, and backend configuration."
  :fields
  (list
        (config-field-spec :enabled :boolean :default t :description "Enable web tools.")
        (config-field-spec :allowed-domains :list :element-type :string :normalizer :domain-list
           :default '() :description "Allowed web domains; empty allows all non-denied.")
        (config-field-spec :denied-domains :list :element-type :string :normalizer :domain-list
           :default '() :description "Denied web domains.")
        (config-field-spec :max-redirects :integer :minimum 0 :maximum 10 :default 3
           :description "Maximum redirects followed by web_fetch.")
        (config-field-spec :max-bytes :integer :minimum 1 :maximum 10485760 :default 1048576
           :description "Response byte bound for web_fetch.")
        (config-field-spec :max-pdf-pages :integer :minimum 1 :maximum 100 :default 20
           :description "Maximum PDF pages extracted by web_fetch.")
        (config-field-spec :timeout :real :minimum 0 :minimum-exclusive-p t :maximum 300
           :default 15 :description "Web request timeout in seconds.")
        (config-field-spec :search-backend :enum :choices '(:none :tavily :brave) :normalizer :keyword
           :default :none :description "Web search backend (:none disables web_search).")
        (config-field-spec :search-endpoint :string :normalizer :http-url :allow-nil t :default nil
           :description "HTTP(S) search endpoint URL.")
        (config-field-spec :search-api-key-env :string :normalizer :env-var-name :allow-nil t
           :default nil :secret-reference-p t
           :description "Environment variable holding the search API key.")
        (config-field-spec :allow-private-network-p :boolean :default nil
           :description "Allow private/loopback network hosts.")))

(defclass web-config ()
  ((enabled-p :initarg :enabled-p :reader web-config-enabled-p)
   (allowed-domains :initarg :allowed-domains :reader %web-config-allowed-domains)
   (denied-domains :initarg :denied-domains :reader %web-config-denied-domains)
   (max-redirects :initarg :max-redirects :reader web-config-max-redirects)
   (max-bytes :initarg :max-bytes :reader web-config-max-bytes)
   (max-pdf-pages :initarg :max-pdf-pages :reader web-config-max-pdf-pages)
   (timeout :initarg :timeout :reader web-config-timeout)
   (search-backend :initarg :search-backend :reader web-config-search-backend)
   (search-endpoint :initarg :search-endpoint :reader web-config-search-endpoint)
   (search-api-key-env :initarg :search-api-key-env
                       :reader web-config-search-api-key-env)
   (allow-private-network-p :initarg :allow-private-network-p
                            :reader web-config-allow-private-network-p))
  (:documentation "Validated network policy and search backend configuration for web tools."))

(defun web-config-allowed-domains (config)
  "Return WEB-CONFIG's allowed domains as a fresh list."
  (check-type config web-config)
  (copy-list (%web-config-allowed-domains config)))

(defun web-config-denied-domains (config)
  "Return WEB-CONFIG's denied domains as a fresh list."
  (check-type config web-config)
  (copy-list (%web-config-denied-domains config)))

(defun %web-schema-default (key)
  (multiple-value-bind (value supplied-p)
      (config-default-value (default-config-schema-registry) :web key)
    (unless supplied-p
      (%builtin-error "Missing :web schema default for ~S." key))
    value))

(defun make-web-config (&key (enabled-p (%web-schema-default :enabled))
                             (allowed-domains (%web-schema-default :allowed-domains))
                             (denied-domains (%web-schema-default :denied-domains))
                             (max-redirects (%web-schema-default :max-redirects))
                             (max-bytes (%web-schema-default :max-bytes))
                             (max-pdf-pages (%web-schema-default :max-pdf-pages))
                             (timeout (%web-schema-default :timeout))
                             (search-backend (%web-schema-default :search-backend))
                             (search-endpoint (%web-schema-default :search-endpoint))
                             (search-api-key-env (%web-schema-default :search-api-key-env))
                             (allow-private-network-p
                               (%web-schema-default :allow-private-network-p)))
  "Create and validate a WEB-CONFIG using the shared configuration schema."
  (let* ((normalized
           (normalize-config-plist
            (default-config-schema-registry) :web
            (list :enabled enabled-p
                  :allowed-domains allowed-domains
                  :denied-domains denied-domains
                  :max-redirects max-redirects
                  :max-bytes max-bytes
                  :max-pdf-pages max-pdf-pages
                  :timeout timeout
                  :search-backend search-backend
                  :search-endpoint search-endpoint
                  :search-api-key-env search-api-key-env
                  :allow-private-network-p allow-private-network-p)
            :error-function #'%builtin-error))
         (backend (getf normalized :search-backend))
         (endpoint (getf normalized :search-endpoint))
         (env-name (getf normalized :search-api-key-env)))
    (when (and (member backend '(:tavily :brave) :test #'eq)
               (or (null endpoint) (null env-name)))
      (%builtin-error "~A search backend requires :SEARCH-ENDPOINT and :SEARCH-API-KEY-ENV."
                      (string-capitalize (symbol-name backend))))
    (make-instance 'web-config
                   :enabled-p (getf normalized :enabled)
                   :allowed-domains (getf normalized :allowed-domains)
                   :denied-domains (getf normalized :denied-domains)
                   :max-redirects (getf normalized :max-redirects)
                   :max-bytes (getf normalized :max-bytes)
                   :max-pdf-pages (getf normalized :max-pdf-pages)
                   :timeout (getf normalized :timeout)
                   :search-backend backend
                   :search-endpoint endpoint
                   :search-api-key-env env-name
                   :allow-private-network-p (getf normalized :allow-private-network-p))))

(defun web-config-effective-plist (config)
  "Return a sanitized deterministic description of WEB-CONFIG."
  (check-type config web-config)
  (list :enabled-p (web-config-enabled-p config)
        :allowed-domains (web-config-allowed-domains config)
        :denied-domains (web-config-denied-domains config)
        :max-redirects (web-config-max-redirects config)
        :max-bytes (web-config-max-bytes config)
        :max-pdf-pages (web-config-max-pdf-pages config)
        :timeout (web-config-timeout config)
        :search-backend (web-config-search-backend config)
        :search-endpoint (web-config-search-endpoint config)
        :search-api-key-env (web-config-search-api-key-env config)
        :allow-private-network-p (web-config-allow-private-network-p config)))