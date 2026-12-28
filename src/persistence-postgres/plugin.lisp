(in-package #:ailh-persistence-postgres)

(defclass persistence-postgres-backend-plugin
    (persistence-backend-provider-plugin)
  ((backend :initarg :backend
            :initform nil
            :accessor persistence-postgres-plugin-backend))
  (:documentation "PostgreSQL persistence backend provider plugin."))

(defmethod plugin-config-spec ((plugin persistence-postgres-backend-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :host :type '(or null string) :default "127.0.0.1")
        (make-config-spec :port :type 'integer :default 5432)
        (make-config-spec :database-name :type '(or null string) :default nil)
        (make-config-spec :username :type '(or null string) :default nil)
        (make-config-spec :password-env :type '(or null string) :default nil)
        (make-config-spec :sslmode :type '(or null string) :default nil)
        (make-config-spec :connect-timeout :type 'integer :default 5)))

(defmethod persistence-backend-provider-build-service
    ((plugin persistence-postgres-backend-plugin) context)
  (declare (ignore context))
  (let* ((backend (make-postgres-backend
                   :host (plugin-config-value plugin :host "127.0.0.1")
                   :port (plugin-config-value plugin :port 5432)
                   :database-name (plugin-config-value plugin :database-name)
                   :username (plugin-config-value plugin :username)
                   :password-env (plugin-config-value plugin :password-env)
                   :sslmode (plugin-config-value plugin :sslmode)
                   :connect-timeout (plugin-config-value plugin :connect-timeout 5))))
    (handler-case
        (progn
          (sql-backend-ensure-ready backend)
          (setf (persistence-postgres-plugin-backend plugin) backend)
          (make-sql-persistence-service backend))
      (error (condition)
        (ailh-kernel:with-cleanup-errors-ignored (disconnect-sql-backend backend))
        (error condition)))))

(defmethod plugin-stop ((plugin persistence-postgres-backend-plugin) context)
  (let ((backend (persistence-postgres-plugin-backend plugin)))
    (when backend
      (setf (persistence-postgres-plugin-backend plugin) nil)
      (ailh-kernel:with-cleanup-errors-ignored (disconnect-sql-backend backend))))
  (call-next-method))

(defun make-persistence-postgres-backend-plugin
    (&key (id :provider/persistence-postgres)
          (version +ailisp-harness-version+)
          (host nil host-supplied-p)
          (port nil port-supplied-p)
          (database-name nil database-name-supplied-p)
          (username nil username-supplied-p)
          (password-env nil password-env-supplied-p)
          (sslmode nil sslmode-supplied-p)
          (connect-timeout nil connect-timeout-supplied-p))
  "Create the built-in PostgreSQL persistence backend provider plugin."
  (make-instance 'persistence-postgres-backend-plugin
                 :id id
                 :name "PostgreSQL persistence backend provider"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :backend-kind :postgres
                 :permissions '(:session-persistence)
                 :trusted-p t
                 :provided-services
                 (list (list :id :persistence-backend-provider
                             :version
                             ailh-persistence:+persistence-backend-provider-service-contract-version+))
                 :config
                 (append
                  (when host-supplied-p (list :host host))
                  (when port-supplied-p (list :port port))
                  (when database-name-supplied-p (list :database-name database-name))
                  (when username-supplied-p (list :username username))
                  (when password-env-supplied-p (list :password-env password-env))
                  (when sslmode-supplied-p (list :sslmode sslmode))
                  (when connect-timeout-supplied-p
                    (list :connect-timeout connect-timeout)))))
