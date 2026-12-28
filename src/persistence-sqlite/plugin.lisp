(in-package #:ailh-persistence-sqlite)

(defclass persistence-sqlite-backend-plugin
    (persistence-backend-provider-plugin)
  ((backend :initarg :backend
            :initform nil
            :accessor persistence-sqlite-plugin-backend))
  (:documentation "SQLite persistence backend provider plugin."))

(defmethod plugin-config-spec ((plugin persistence-sqlite-backend-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :database-path
                          :type '(or null string)
                          :default nil)
        (make-config-spec :busy-timeout-ms
                          :type 'integer
                          :default 5000)))

(defmethod persistence-backend-provider-build-service
    ((plugin persistence-sqlite-backend-plugin) context)
  (declare (ignore context))
  (let* ((database-path (plugin-config-value plugin :database-path))
         (busy-timeout-ms (plugin-config-value plugin :busy-timeout-ms 5000))
         (backend (make-sqlite-backend :database-path database-path
                                       :busy-timeout-ms busy-timeout-ms)))
    (handler-case
        (progn
          (sql-backend-ensure-ready backend)
          (setf (persistence-sqlite-plugin-backend plugin) backend)
          (make-sql-persistence-service backend))
      (error (condition)
        (ailh-kernel:with-cleanup-errors-ignored (disconnect-sql-backend backend))
        (error condition)))))

(defmethod plugin-stop ((plugin persistence-sqlite-backend-plugin) context)
  (let ((backend (persistence-sqlite-plugin-backend plugin)))
    (when backend
      (setf (persistence-sqlite-plugin-backend plugin) nil)
      (ailh-kernel:with-cleanup-errors-ignored (disconnect-sql-backend backend))))
  (call-next-method))

(defun make-persistence-sqlite-backend-plugin
    (&key (id :provider/persistence-sqlite)
          (version +ailisp-harness-version+)
          (database-path nil database-path-supplied-p)
          (busy-timeout-ms nil busy-timeout-ms-supplied-p))
  "Create the built-in SQLite persistence backend provider plugin."
  (make-instance 'persistence-sqlite-backend-plugin
                 :id id
                 :name "SQLite persistence backend provider"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :backend-kind :sqlite
                 :permissions '(:session-persistence)
                 :trusted-p t
                 :provided-services
                 (list (list :id :persistence-backend-provider
                             :version
                             ailh-persistence:+persistence-backend-provider-service-contract-version+))
                 :config
                 (append
                  (when database-path-supplied-p
                    (list :database-path database-path))
                  (when busy-timeout-ms-supplied-p
                    (list :busy-timeout-ms busy-timeout-ms)))))
