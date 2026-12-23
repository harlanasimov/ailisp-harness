(in-package #:ailh-integrations)

(register-default-config-domain :mcp-authorization
  :description "MCP HTTP bearer/OAuth authorization configuration (secret references only)."
  :fields
  (list
        (config-field-spec :type :enum :choices '(:bearer :oauth-client-credentials :oauth-refresh)
           :normalizer :keyword :required-p t)
        (config-field-spec :token-env :string :allow-nil t :secret-reference-p t)
        (config-field-spec :token-url :string :normalizer :http-url :allow-nil t)
        (config-field-spec :client-id :string :allow-nil t)
        (config-field-spec :client-secret-env :string :allow-nil t :secret-reference-p t)
        (config-field-spec :refresh-token-env :string :allow-nil t :secret-reference-p t)
        (config-field-spec :scope :string :allow-nil t)
        (config-field-spec :audience :string :allow-nil t)
        (config-field-spec :client-auth-method :enum :choices '(:body :basic) :normalizer :keyword
           :allow-nil t)
        (config-field-spec :timeout :real :minimum 0 :minimum-exclusive-p t :allow-nil t)))

;;; MCP remote authorization (environment bearer and OAuth token grants)

(defparameter +mcp-authorization-keys+
  (config-schema-domain-keys (default-config-schema-registry)
                             :mcp-authorization)
  "Allowed keys in an MCP server :AUTHORIZATION configuration plist.")

(defgeneric mcp-authorization-headers (provider)
  (:documentation "Return HTTP Authorization header entries for PROVIDER."))

(defgeneric mcp-authorization-invalidate (provider)
  (:documentation "Discard cached credentials held by PROVIDER."))

(defgeneric mcp-authorization-description (provider)
  (:documentation "Return a safe configuration plist for PROVIDER without secret values."))

(defclass mcp-authorization-provider ()
  ((server-id :initarg :server-id :initform nil :reader %mcp-auth-server-id)
   (configuration :initarg :configuration :reader %mcp-auth-configuration-slot)
   (getenv :initarg :getenv :initform #'uiop:getenv :reader %mcp-auth-getenv))
  (:documentation "Base MCP HTTP authorization provider."))

(defun mcp-authorization-configuration (provider)
  "Return PROVIDER's normalized safe authorization configuration plist."
  (check-type provider mcp-authorization-provider)
  (copy-tree (%mcp-auth-configuration-slot provider)))

(defun %mcp-env-var-name-p (value)
  (and (stringp value)
       (plusp (length value))
       (<= (length value) 128)
       (every (lambda (char)
                (or (alphanumericp char) (char= char #\_)))
              value)))

(defun %mcp-auth-error (provider format-control &rest arguments)
  (error 'mcp-authorization-error
         :server-id (and (typep provider 'mcp-authorization-provider)
                         (%mcp-auth-server-id provider))
         :reason (apply #'format nil format-control arguments)))

(defun %mcp-auth-validate-url (url context)
  (%validate-http-url url context)
  (let* ((scheme-end (search "://" url))
         (authority-start (+ scheme-end 3))
         (path-start (or (position #\/ url :start authority-start) (length url)))
         (authority (subseq url authority-start path-start)))
    (when (or (position #\@ authority) (zerop (length authority)))
      (error 'invalid-integration-config
             :reason (format nil "~A URL must include a host and must not contain credentials." context)))
    (when (position #\# url)
      (error 'invalid-integration-config
             :reason (format nil "~A URL must not contain a fragment." context))))
  url)

(defun %normalize-mcp-authorization (value)
  (cond
    ((null value) nil)
    ((not (listp value))
     (error 'invalid-integration-config
            :reason "MCP :AUTHORIZATION must be NIL or a plist."))
    (t
     (validate-config-plist
      (default-config-schema-registry) :mcp-authorization value
      :error-function
      (lambda (control &rest arguments)
        (error 'invalid-integration-config
               :reason (apply #'format nil control arguments)))
      :validate-children t)
     (let* ((type (let ((raw (getf value :type)))
                    (cond
                      ((keywordp raw) raw)
                      ((stringp raw) (intern (string-upcase (substitute #\- #\_ raw)) :keyword))
                      ((symbolp raw) (intern (string-upcase (substitute #\- #\_ (symbol-name raw))) :keyword))
                      (t nil))))
            (token-env (getf value :token-env))
            (token-url (getf value :token-url))
            (client-id (getf value :client-id))
            (client-secret-env (getf value :client-secret-env))
            (refresh-token-env (getf value :refresh-token-env))
            (scope (getf value :scope))
            (audience (getf value :audience))
            (auth-method (let ((raw (getf value :client-auth-method :body)))
                           (cond
                             ((keywordp raw) raw)
                             ((stringp raw) (intern (string-upcase (substitute #\- #\_ raw)) :keyword))
                             ((symbolp raw) (intern (string-upcase (substitute #\- #\_ (symbol-name raw))) :keyword))
                             (t nil))))
            (timeout (%normalize-timeout (getf value :timeout) "MCP authorization")))
       (unless (member type '(:bearer :oauth-client-credentials :oauth-refresh) :test #'eq)
         (error 'invalid-integration-config
                :reason "MCP :AUTHORIZATION :TYPE must be :BEARER, :OAUTH-CLIENT-CREDENTIALS, or :OAUTH-REFRESH."))
       (unless (member auth-method '(:body :basic) :test #'eq)
         (error 'invalid-integration-config
                :reason "MCP authorization :CLIENT-AUTH-METHOD must be :BODY or :BASIC."))
       (when (and scope (not (and (stringp scope) (not (position #\Newline scope))
                                  (not (position #\Return scope)))))
         (error 'invalid-integration-config
                :reason "MCP authorization :SCOPE must be NIL or a single-line string."))
       (when (and audience (not (and (stringp audience) (plusp (length audience)))))
         (error 'invalid-integration-config
                :reason "MCP authorization :AUDIENCE must be NIL or a non-empty string."))
       (ecase type
         (:bearer
          (unless (%mcp-env-var-name-p token-env)
            (error 'invalid-integration-config
                   :reason "MCP bearer authorization requires a valid :TOKEN-ENV variable name."))
          (when (or token-url client-id client-secret-env refresh-token-env scope audience)
            (error 'invalid-integration-config
                   :reason "MCP bearer authorization only accepts :TYPE and :TOKEN-ENV."))
          (list :type :bearer :token-env token-env :timeout timeout))
         ((:oauth-client-credentials :oauth-refresh)
          (unless token-url
            (error 'invalid-integration-config
                   :reason "MCP OAuth authorization requires :TOKEN-URL."))
          (%mcp-auth-validate-url token-url "MCP OAuth token")
          (unless (and (stringp client-id) (plusp (length client-id))
                       (not (position #\Newline client-id))
                       (not (position #\Return client-id)))
            (error 'invalid-integration-config
                   :reason "MCP OAuth authorization requires a non-empty :CLIENT-ID."))
          (when (and client-secret-env (not (%mcp-env-var-name-p client-secret-env)))
            (error 'invalid-integration-config
                   :reason "MCP OAuth :CLIENT-SECRET-ENV must be a valid environment variable name."))
          (when (and (eq type :oauth-refresh)
                     (not (%mcp-env-var-name-p refresh-token-env)))
            (error 'invalid-integration-config
                   :reason "MCP OAuth refresh authorization requires a valid :REFRESH-TOKEN-ENV variable name."))
          (when (and (eq type :oauth-client-credentials) refresh-token-env)
            (error 'invalid-integration-config
                   :reason "MCP OAuth client-credentials authorization cannot specify :REFRESH-TOKEN-ENV."))
          (append (list :type type
                        :token-url token-url
                        :client-id client-id
                        :client-auth-method auth-method
                        :timeout timeout)
                  (when client-secret-env (list :client-secret-env client-secret-env))
                  (when refresh-token-env (list :refresh-token-env refresh-token-env))
                  (when scope (list :scope scope))
                  (when audience (list :audience audience)))))))))

(defun %mcp-auth-resolve-env (provider variable)
  (let ((value (funcall (%mcp-auth-getenv provider) variable)))
    (unless (and (stringp value) (plusp (length value)))
      (%mcp-auth-error provider "MCP authorization environment variable ~A is not set." variable))
    (when (or (position #\Newline value) (position #\Return value))
      (%mcp-auth-error provider "MCP authorization value from ~A is malformed." variable))
    value))

(defclass mcp-bearer-authorization-provider (mcp-authorization-provider)
  ()
  (:documentation "Static bearer token resolved from an environment variable."))

(defmethod mcp-authorization-description ((provider mcp-bearer-authorization-provider))
  (mcp-authorization-configuration provider))

(defmethod mcp-authorization-invalidate ((provider mcp-bearer-authorization-provider))
  (declare (ignore provider))
  nil)

(defmethod mcp-authorization-headers ((provider mcp-bearer-authorization-provider))
  (let* ((configuration (mcp-authorization-configuration provider))
         (token-env (getf configuration :token-env))
         (token (%mcp-auth-resolve-env provider token-env)))
    (list (cons "Authorization" (format nil "Bearer ~A" token)))))

(defun %mcp-auth-basic-value (client-id client-secret)
  (format nil "Basic ~A"
          (%base64-encode-string (format nil "~A:~A" client-id (or client-secret "")))))

(defclass mcp-oauth-authorization-provider (mcp-authorization-provider)
  ((http-transport :initarg :http-transport :initform nil
                   :accessor %mcp-oauth-http-transport)
   (token :initform nil :accessor %mcp-oauth-token)
   (expires-at :initform nil :accessor %mcp-oauth-expires-at)
   (refresh-token :initform nil :accessor %mcp-oauth-refresh-token)
   (mutex :initform (make-lock :name "mcp-oauth") :accessor %mcp-oauth-mutex))
  (:documentation "OAuth 2.0 client-credentials or refresh-token MCP authorization provider."))

(defmacro %with-mcp-oauth-lock ((provider) &body body)
  `(with-lock ((%mcp-oauth-mutex ,provider))
     ,@body))

(defmethod mcp-authorization-description ((provider mcp-oauth-authorization-provider))
  (mcp-authorization-configuration provider))

(defmethod mcp-authorization-invalidate ((provider mcp-oauth-authorization-provider))
  (%with-mcp-oauth-lock (provider)
    (setf (%mcp-oauth-token provider) nil
          (%mcp-oauth-expires-at provider) nil))
  nil)

(defun %mcp-oauth-form-body (provider)
  (let* ((configuration (mcp-authorization-configuration provider))
         (type (getf configuration :type))
         (client-id (getf configuration :client-id))
         (client-secret-env (getf configuration :client-secret-env))
         (client-secret (and client-secret-env
                             (%mcp-auth-resolve-env provider client-secret-env)))
         (auth-method (getf configuration :client-auth-method))
         (scope (getf configuration :scope))
         (audience (getf configuration :audience))
         (pairs '()))
    (flet ((add (key value)
             (when value
               (push (cons key value) pairs))))
      (if (eq type :oauth-refresh)
          (let* ((refresh-env (getf configuration :refresh-token-env))
                 (refresh (%mcp-auth-resolve-env provider refresh-env)))
            (setf (%mcp-oauth-refresh-token provider) refresh)
            (add "grant_type" "refresh_token")
            (add "refresh_token" refresh))
          (add "grant_type" "client_credentials"))
      (when (eq auth-method :body)
        (add "client_id" client-id)
        (add "client_secret" client-secret))
      (add "scope" scope)
      (add "audience" audience))
    (values
     (format nil "~{~A~^&~}"
             (loop for (key . value) in (nreverse pairs)
                   collect (format nil "~A=~A"
                                   (%form-urlencode key)
                                   (%form-urlencode value))))
     client-id
     client-secret
     auth-method)))

(defun %mcp-oauth-request-token (provider)
  (let* ((configuration (mcp-authorization-configuration provider))
         (token-url (getf configuration :token-url))
         (timeout (getf configuration :timeout))
         (transport (%mcp-oauth-http-transport provider))
         (transport (or transport (setf (%mcp-oauth-http-transport provider)
                                        (make-curl-http-transport)))))
    (multiple-value-bind (body client-id client-secret auth-method)
        (%mcp-oauth-form-body provider)
      (let* ((headers
               (append (list (cons "Content-Type" "application/x-www-form-urlencoded")
                             (cons "Accept" "application/json"))
                       (when (and (eq auth-method :basic) client-secret)
                         (list (cons "Authorization"
                                     (%mcp-auth-basic-value client-id client-secret))))))
             (request (make-http-request
                       :method :post
                       :url token-url
                       :headers headers
                       :body body
                       :timeout timeout
                       :idle-timeout timeout))
             (response
               (handler-case
                   (http-transport-send transport request)
                 (http-transport-error (condition)
                   (%mcp-auth-error provider "MCP OAuth token endpoint request failed: ~A"
                                    (princ-to-string condition)))
                 (error (condition)
                   (%mcp-auth-error provider "MCP OAuth token endpoint request failed: ~A"
                                    (princ-to-string condition))))))
        (unless (<= 200 (http-response-status response) 299)
          (let ((text (or (http-response-body response) "")))
            (when (and client-secret (plusp (length client-secret)))
              (setf text (redact-secret text client-secret)))
            (%mcp-auth-error provider "MCP OAuth token endpoint returned status ~D~@[ (~A)~]."
                             (http-response-status response)
                             (and (plusp (length text))
                                  (subseq text 0 (min 256 (length text)))))))
        (let* ((raw (or (http-response-body response) ""))
               (object (handler-case
                           (let ((decoded (%decode-json raw)))
                             (%json-object decoded "MCP OAuth token response"))
                         (data-validation-error (condition)
                           (%mcp-auth-error provider "MCP OAuth token response is invalid JSON: ~A"
                                            (integration-error-reason condition))))))
          (let ((access-token (json-object-get object "access_token" nil))
                (token-type (json-object-get object "token_type" "Bearer"))
                (expires-in (json-object-get object "expires_in" nil))
                (refresh-token (json-object-get object "refresh_token" nil)))
            (unless (and (stringp access-token) (plusp (length access-token))
                         (not (position #\Newline access-token))
                         (not (position #\Return access-token)))
              (%mcp-auth-error provider "MCP OAuth token response is missing a valid access_token."))
            (unless (and (stringp token-type)
                         (string-equal token-type "Bearer"))
              (%mcp-auth-error provider "MCP OAuth token response has unsupported token_type ~S."
                               token-type))
            (when (and expires-in (not (and (realp expires-in) (plusp expires-in))))
              (%mcp-auth-error provider "MCP OAuth token response has invalid expires_in."))
            (when (and refresh-token (not (stringp refresh-token)))
              (%mcp-auth-error provider "MCP OAuth token response has invalid refresh_token."))
            (setf (%mcp-oauth-token provider) access-token
                  (%mcp-oauth-expires-at provider)
                  (when expires-in
                    (make-platform-deadline (max 0 (- expires-in 30))))
                  (%mcp-oauth-refresh-token provider)
                  (or (and (stringp refresh-token) (plusp (length refresh-token)) refresh-token)
                      (%mcp-oauth-refresh-token provider)))
            access-token))))))

(defun %mcp-oauth-ensure-token (provider force-refresh)
  (let ((expires-at (%mcp-oauth-expires-at provider)))
    (if (and (not force-refresh)
             (%mcp-oauth-token provider)
             (or (null expires-at)
                 (not (deadline-expired-p expires-at))))
        (%mcp-oauth-token provider)
        (progn
          (%mcp-oauth-request-token provider)
          (%mcp-oauth-token provider)))))

(defmethod mcp-authorization-headers ((provider mcp-oauth-authorization-provider))
  (%with-mcp-oauth-lock (provider)
    (list (cons "Authorization"
                (format nil "Bearer ~A" (%mcp-oauth-ensure-token provider nil))))))

(defun make-mcp-authorization-provider (configuration &key server-id http-transport getenv)
  "Create an authorization provider for normalized CONFIGURATION plist."
  (unless (or (null configuration) (listp configuration))
    (error 'invalid-integration-config
           :reason "MCP authorization configuration must be NIL or a normalized plist."))
  (when (and http-transport (not (typep http-transport 'http-transport)))
    (error 'invalid-integration-config
           :reason "MCP authorization :HTTP-TRANSPORT must be NIL or an HTTP-TRANSPORT."))
  (when (and getenv (not (functionp getenv)))
    (error 'invalid-integration-config
           :reason "MCP authorization :GETENV must be NIL or a function."))
  (let ((normalized (%normalize-mcp-authorization configuration)))
    (when normalized
      (ecase (getf normalized :type)
        (:bearer
         (make-instance 'mcp-bearer-authorization-provider
                        :server-id server-id
                        :configuration normalized
                        :getenv (or getenv #'uiop:getenv)))
        ((:oauth-client-credentials :oauth-refresh)
         (make-instance 'mcp-oauth-authorization-provider
                        :server-id server-id
                        :configuration normalized
                        :http-transport http-transport
                        :getenv (or getenv #'uiop:getenv)))))))