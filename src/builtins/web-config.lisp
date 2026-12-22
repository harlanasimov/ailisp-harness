(in-package #:lisp-harness.builtins)

(defclass <web-config> ()
  ((enabled-p :initarg :enabled-p :reader web-config-enabled-p)
   (allowed-domains :initarg :allowed-domains :reader %web-config-allowed-domains)
   (denied-domains :initarg :denied-domains :reader %web-config-denied-domains)
   (max-redirects :initarg :max-redirects :reader web-config-max-redirects)
   (max-bytes :initarg :max-bytes :reader web-config-max-bytes)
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
  (check-type config <web-config>)
  (copy-list (%web-config-allowed-domains config)))

(defun web-config-denied-domains (config)
  "Return WEB-CONFIG's denied domains as a fresh list."
  (check-type config <web-config>)
  (copy-list (%web-config-denied-domains config)))

(defun make-web-config (&key (enabled-p t) (allowed-domains '()) (denied-domains '())
                             (max-redirects 3) (max-bytes 65536) (timeout 15)
                             (search-backend :none) search-endpoint search-api-key-env
                             (allow-private-network-p nil))
  "Create and validate a <WEB-CONFIG> using the shared configuration schema."
  (let* ((normalized
           (normalize-config-plist
            (default-config-schema-registry) :web
            (list :enabled enabled-p
                  :allowed-domains allowed-domains
                  :denied-domains denied-domains
                  :max-redirects max-redirects
                  :max-bytes max-bytes
                  :timeout timeout
                  :search-backend search-backend
                  :search-endpoint search-endpoint
                  :search-api-key-env search-api-key-env
                  :allow-private-network-p allow-private-network-p)
            :error-function #'%builtin-error))
         (backend (getf normalized :search-backend))
         (endpoint (getf normalized :search-endpoint))
         (env-name (getf normalized :search-api-key-env)))
    (when (and (eq backend :tavily)
               (or (null endpoint) (null env-name)))
      (%builtin-error "Tavily search backend requires :SEARCH-ENDPOINT and :SEARCH-API-KEY-ENV."))
    (make-instance '<web-config>
                   :enabled-p (getf normalized :enabled)
                   :allowed-domains (getf normalized :allowed-domains)
                   :denied-domains (getf normalized :denied-domains)
                   :max-redirects (getf normalized :max-redirects)
                   :max-bytes (getf normalized :max-bytes)
                   :timeout (getf normalized :timeout)
                   :search-backend backend
                   :search-endpoint endpoint
                   :search-api-key-env env-name
                   :allow-private-network-p (getf normalized :allow-private-network-p))))

(defun web-config-effective-plist (config)
  "Return a sanitized deterministic description of WEB-CONFIG."
  (check-type config <web-config>)
  (list :enabled-p (web-config-enabled-p config)
        :allowed-domains (web-config-allowed-domains config)
        :denied-domains (web-config-denied-domains config)
        :max-redirects (web-config-max-redirects config)
        :max-bytes (web-config-max-bytes config)
        :timeout (web-config-timeout config)
        :search-backend (web-config-search-backend config)
        :search-endpoint (web-config-search-endpoint config)
        :search-api-key-env (web-config-search-api-key-env config)
        :allow-private-network-p (web-config-allow-private-network-p config)))
