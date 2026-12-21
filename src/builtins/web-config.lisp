(in-package #:lisp-harness.builtins)

(defun %web-boolean (value description)
  (unless (member value '(t nil) :test #'eq)
    (%builtin-error "~A must be T or NIL, got ~S." description value))
  value)

(defun %normalize-web-domain (value description)
  (unless (and (stringp value) (plusp (length value)))
    (%builtin-error "~A entries must be non-empty domain strings, got ~S."
                    description value))
  (let* ((lower (string-downcase (string-trim '(#\Space #\Tab) value)))
         (domain (string-left-trim "." lower)))
    (unless (and (plusp (length domain))
                 (not (find #\/ domain))
                 (not (find #\: domain))
                 (not (find #\Space domain))
                 (not (find #\Tab domain))
                 (not (find #\Newline domain))
                 (not (find #\Return domain))
                 (not (find #\Null domain)))
      (%builtin-error "Invalid ~A domain ~S." description value))
    domain))

(defun %normalize-web-domains (value description)
  (unless (or (null value) (and (listp value) (handler-case (progn (length value) t)
                                                (error () nil))))
    (%builtin-error "~A must be a list of domains, got ~S." description value))
  (let ((result '()))
    (dolist (item value (nreverse result))
      (let ((domain (%normalize-web-domain item description)))
        (unless (member domain result :test #'string=)
          (push domain result))))))

(defun %validate-http-url-string (value description)
  (unless (and (stringp value)
               (plusp (length value))
               (or (uiop:string-prefix-p "http://" (string-downcase value))
                   (uiop:string-prefix-p "https://" (string-downcase value)))
               (not (find #\Space value))
               (not (find #\Tab value))
               (not (find #\Newline value))
               (not (find #\Return value))
               (not (find #\Null value)))
    (%builtin-error "~A must be an absolute http:// or https:// URL, got ~S."
                    description value))
  value)

(defun %validate-env-var-name (value)
  (unless (and (stringp value) (plusp (length value))
               (or (alpha-char-p (char value 0))
                   (char= (char value 0) #\_))
               (every (lambda (character)
                        (or (alphanumericp character)
                            (char= character #\_)))
                      value))
    (%builtin-error "Search API key environment variable name is invalid: ~S." value))
  value)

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
  "Create and validate a <WEB-CONFIG>."
  (%web-boolean enabled-p "Web enabled flag")
  (%web-boolean allow-private-network-p "Allow private network flag")
  (unless (and (integerp max-redirects) (<= 0 max-redirects) (<= max-redirects 10))
    (%builtin-error "Web max redirects must be an integer between 0 and 10, got ~S."
                    max-redirects))
  (unless (and (integerp max-bytes) (plusp max-bytes) (<= max-bytes (* 10 1024 1024)))
    (%builtin-error "Web max bytes must be between 1 and 10485760, got ~S." max-bytes))
  (unless (and (realp timeout) (plusp timeout) (<= timeout 300))
    (%builtin-error "Web timeout must be between 0 and 300 seconds, got ~S." timeout))
  (let ((backend (cond
                   ((keywordp search-backend) search-backend)
                   ((stringp search-backend)
                    (intern (string-upcase search-backend) :keyword))
                   ((symbolp search-backend)
                    (intern (string-upcase (symbol-name search-backend)) :keyword))
                   (t nil))))
    (unless (member backend '(:none :tavily) :test #'eq)
      (%builtin-error "Web search backend must be :NONE or :TAVILY, got ~S."
                      search-backend))
    (when search-endpoint
      (%validate-http-url-string search-endpoint "Web search endpoint"))
    (when search-api-key-env
      (%validate-env-var-name search-api-key-env))
    (when (and (eq backend :tavily)
               (or (null search-endpoint) (null search-api-key-env)))
      (%builtin-error "Tavily search backend requires :SEARCH-ENDPOINT and :SEARCH-API-KEY-ENV."))
    (make-instance '<web-config>
                   :enabled-p enabled-p
                   :allowed-domains (%normalize-web-domains
                                     allowed-domains "Allowed web")
                   :denied-domains (%normalize-web-domains
                                    denied-domains "Denied web")
                   :max-redirects max-redirects
                   :max-bytes max-bytes
                   :timeout timeout
                   :search-backend backend
                   :search-endpoint search-endpoint
                   :search-api-key-env search-api-key-env
                   :allow-private-network-p allow-private-network-p)))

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
