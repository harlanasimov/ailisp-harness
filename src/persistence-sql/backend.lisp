(in-package #:ailh-persistence-sql)

;;; SQL backend substrate: recursive lock, lazy connect, schema migrations,
;;; and portable value encoding for Lisp payloads.

(defclass sql-backend ()
  ((lock :initform nil
         :accessor %sql-backend-lock)
   (transaction-depth :initform 0
                      :accessor %sql-backend-transaction-depth)
   (connected-p :initform nil
                :accessor %sql-backend-connected-p)
   (schema-ready-p :initform nil
                   :accessor %sql-backend-schema-ready-p))
  (:documentation "Base class for SQL persistence backends implementing one database connection per backend instance."))

(defmethod initialize-instance :after ((backend sql-backend) &key (name "sql-backend"))
  (setf (%sql-backend-lock backend) (make-lock :name name)))

(defgeneric sql-backend-connect (backend)
  (:documentation "Open the driver connection. Called while holding the backend lock."))

(defgeneric sql-backend-disconnect (backend)
  (:documentation "Close the driver connection. Called while holding the backend lock."))

(defgeneric sql-backend-execute (backend sql params)
  (:documentation "Execute SQL with positional ? PARAMS and return affected row count. Called while holding the backend lock."))

(defgeneric sql-backend-query (backend sql params)
  (:documentation "Execute SQL with positional ? PARAMS and return rows as lists of strings or NIL. Called while holding the backend lock."))

(defgeneric sql-backend-dialect (backend)
  (:documentation "Return the SQL dialect keyword (:SQLITE or :POSTGRES)."))

(defgeneric sql-backend-description (backend)
  (:documentation "Return a safe diagnostic plist describing the backend."))

;;; Safe Lisp value encoding into TEXT columns

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %sql-error (message &rest args)
  (error 'sql-persistence-error :reason (apply #'format nil message args)))

(defun %sql-encode-value (value)
  "Encode an arbitrary Lisp VALUE as a portable readable string, or NIL."
  (when value
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*print-circle* nil)
            (*print-length* nil)
            (*print-level* nil))
        (prin1-to-string value)))))

(defun %sql-decode-value (text)
  "Decode TEXT produced by %SQL-ENCODE-VALUE, returning NIL for NIL."
  (when text
    (handler-case
        (with-input-from-string (stream text)
          (let ((*read-eval* nil)
                (*readtable* (copy-readtable nil))
                (*package* (find-package '#:ailh-persistence-sql))
                (eof (gensym "EOF")))
            (let ((value (read stream nil eof)))
              (when (eq value eof)
                (%sql-error "Empty encoded SQL value."))
              (let ((trailing (read stream nil eof)))
                (unless (eq trailing eof)
                  (%sql-error "Trailing data in encoded SQL value.")))
              value)))
      (sql-persistence-error (condition) (error condition))
      (error (condition)
        (%sql-error "Could not decode SQL value ~S: ~A" text condition)))))

(defun %sql-real-text (value)
  (let ((number (coerce value 'double-float)))
    (format nil "~,10F" number)))

(defun %sql-param-text (value)
  (typecase value
    (null nil)
    (string value)
    (integer value)
    (real value)
    (otherwise
     (%sql-error "Unsupported SQL parameter value ~S." value))))

(defun %sql-normalize-params (params)
  (mapcar #'%sql-param-text params))

(defun %sql-int (text &optional (default 0))
  (if (or (null text) (string= text ""))
      default
      (parse-integer text)))

(defun %sql-real (text &optional (default nil))
  (if (or (null text) (string= text ""))
      default
      (with-input-from-string (stream text)
        (let ((*read-eval* nil)
              (*readtable* (copy-readtable nil))
              (*read-default-float-format* 'double-float))
          (let ((value (read stream nil default)))
            (if (realp value) value default))))))

;;; Schema definition and migration

(defparameter +sql-schema-statements+
  (list
   "CREATE TABLE IF NOT EXISTS ailh_state_entities (collection TEXT NOT NULL, id TEXT NOT NULL, version BIGINT NOT NULL, entity_type TEXT NOT NULL, kind TEXT, created_at DOUBLE PRECISION, updated_at DOUBLE PRECISION, metadata TEXT, payload TEXT, PRIMARY KEY (collection, id))"
   "CREATE TABLE IF NOT EXISTS ailh_events (event_id TEXT PRIMARY KEY, aggregate_type TEXT NOT NULL, aggregate_id TEXT NOT NULL, sequence_no BIGINT NOT NULL, event_type TEXT NOT NULL, schema_version BIGINT NOT NULL, idempotency_key TEXT, run_id TEXT, task_id TEXT, created_at DOUBLE PRECISION, data TEXT NOT NULL, UNIQUE (aggregate_type, aggregate_id, sequence_no))"
   "CREATE UNIQUE INDEX IF NOT EXISTS ailh_events_idempotency_idx ON ailh_events (aggregate_type, aggregate_id, idempotency_key)"
   "CREATE TABLE IF NOT EXISTS ailh_checkpoint_metadata (id TEXT PRIMARY KEY, owner_id TEXT NOT NULL, sequence_no BIGINT NOT NULL, status TEXT NOT NULL, created_at DOUBLE PRECISION, data TEXT NOT NULL)"
   "CREATE TABLE IF NOT EXISTS ailh_checkpoint_payloads (checkpoint_id TEXT PRIMARY KEY, hash TEXT NOT NULL, payload TEXT NOT NULL, metadata TEXT)"
   "CREATE TABLE IF NOT EXISTS ailh_definition_snapshots (id TEXT PRIMARY KEY, definition_id TEXT NOT NULL, definition_version TEXT NOT NULL, content_hash TEXT NOT NULL, data TEXT NOT NULL, UNIQUE (definition_id, definition_version))"
   "CREATE TABLE IF NOT EXISTS ailh_outbox (id TEXT PRIMARY KEY, event_id TEXT NOT NULL, destination TEXT NOT NULL, status TEXT NOT NULL, attempts BIGINT NOT NULL, next_attempt_at DOUBLE PRECISION, locked_by TEXT, locked_until DOUBLE PRECISION, created_at DOUBLE PRECISION, published_at DOUBLE PRECISION, last_error TEXT, UNIQUE (event_id, destination))"
   "CREATE TABLE IF NOT EXISTS ailh_inbox (consumer TEXT NOT NULL, event_id TEXT NOT NULL, status TEXT NOT NULL, received_at DOUBLE PRECISION, processed_at DOUBLE PRECISION, error_message TEXT, PRIMARY KEY (consumer, event_id))"
   "CREATE TABLE IF NOT EXISTS ailh_idempotency (scope TEXT NOT NULL, scope_key TEXT NOT NULL, request_hash TEXT NOT NULL, status TEXT NOT NULL, result TEXT, result_ref TEXT, created_at DOUBLE PRECISION, expires_at DOUBLE PRECISION, PRIMARY KEY (scope, scope_key))"
   "CREATE TABLE IF NOT EXISTS ailh_runtime_leases (runtime_id TEXT PRIMARY KEY, owner TEXT NOT NULL, epoch BIGINT NOT NULL, acquired_at DOUBLE PRECISION, heartbeat_at DOUBLE PRECISION, expires_at DOUBLE PRECISION, status TEXT NOT NULL)"
   "CREATE TABLE IF NOT EXISTS ailh_side_effect_records (id TEXT PRIMARY KEY, idempotency_key TEXT, tool_call_id TEXT, session_id TEXT, status TEXT NOT NULL, evidence TEXT, result TEXT, created_at DOUBLE PRECISION, updated_at DOUBLE PRECISION)")
  "Initial SQL schema for all RFC-0015 persistence store families.")

(defparameter +sql-schema-migration-version+ "001-initial-schema")

(defvar *sql-held-backends* nil
  "Dynamically bound list of SQL backends locked by the current dynamic extent.")

(defun %raw-execute (backend sql params)
  (sql-backend-execute backend sql (%sql-normalize-params params)))

(defun %raw-query (backend sql params)
  (sql-backend-query backend sql (%sql-normalize-params params)))

(defun %sql-schema-migration (backend)
  (make-schema-migration
   :version +sql-schema-migration-version+
   :description "Initial AILisp Harness persistence SQL schema."
   :checksum (schema-migration-checksum-for +sql-schema-statements+)
   :up (lambda () (dolist (statement +sql-schema-statements+)
                    (%raw-execute backend statement nil)))
   :metadata (list :owner :ailh-persistence-sql)))

(defun %ensure-sql-schema (backend)
  (unless (%sql-backend-schema-ready-p backend)
    (%raw-execute backend
                  "CREATE TABLE IF NOT EXISTS ailh_schema_migrations (version TEXT PRIMARY KEY, checksum TEXT NOT NULL, applied_at DOUBLE PRECISION, execution_time_ms BIGINT)"
                  nil)
    (let* ((rows (%raw-query backend
                             "SELECT version, checksum FROM ailh_schema_migrations ORDER BY version"
                             nil))
           (applied (mapcar (lambda (row)
                              (list :version (first row) :checksum (second row)))
                            rows))
           (applied-versions (mapcar (lambda (row) (getf row :version)) applied))
           (registry (make-schema-migration-registry))
           (migration (%sql-schema-migration backend)))
      (register-schema-migration registry migration)
      (verify-applied-schema-migrations registry applied)
      (dolist (pending (pending-schema-migrations registry applied-versions))
        (let ((start (platform-now))
              (committed-p nil))
          (%raw-execute backend "BEGIN" nil)
          (unwind-protect
               (progn
                 (funcall (schema-migration-up-function pending))
                 (let* ((elapsed-ms
                          (round (* 1000 (- (platform-now) start))))
                        (metadata (schema-migration-metadata pending)))
                   (%raw-execute
                    backend
                    "INSERT INTO ailh_schema_migrations (version, checksum, applied_at, execution_time_ms) VALUES (?, ?, ?, ?)"
                    (list (schema-migration-version pending)
                          (schema-migration-checksum pending)
                          (persistence-now)
                          (or (and (%proper-plist-p metadata)
                                   (getf metadata :execution-time-ms))
                              elapsed-ms))))
                 (%raw-execute backend "COMMIT" nil)
                 (setf committed-p t))
            (unless committed-p
              (with-cleanup-errors-ignored (%raw-execute backend "ROLLBACK" nil))))))
      (setf (%sql-backend-schema-ready-p backend) t))))

(defun %ensure-sql-backend-ready (backend)
  (unless (%sql-backend-connected-p backend)
    (sql-backend-connect backend)
    (setf (%sql-backend-connected-p backend) t))
  (%ensure-sql-schema backend))

(defun call-with-sql-lock (backend function)
  (if (member backend *sql-held-backends* :test #'eq)
      (let ((*sql-held-backends* (cons backend *sql-held-backends*)))
        (funcall function))
      (with-lock ((%sql-backend-lock backend))
        (let ((*sql-held-backends* (cons backend *sql-held-backends*)))
          (%ensure-sql-backend-ready backend)
          (funcall function)))))

(defmacro with-sql-lock ((backend) &body body)
  `(call-with-sql-lock ,backend (lambda () ,@body)))

(defun call-with-sql-transaction (backend function &key isolation-level)
  "Execute FUNCTION inside a SQL transaction on BACKEND.

Nested calls join the outer transaction on the same thread."
  (with-sql-lock (backend)
    (if (plusp (%sql-backend-transaction-depth backend))
        (funcall function)
        (let ((begin-statement
                (case isolation-level
                  (:read-uncommitted "BEGIN")
                  (:read-committed "BEGIN")
                  (:repeatable-read "BEGIN")
                  (:serializable "BEGIN")
                  (otherwise "BEGIN")))
              (committed-p nil))
          (%raw-execute backend begin-statement nil)
          (setf (%sql-backend-transaction-depth backend) 1)
          (unwind-protect
               (multiple-value-prog1 (funcall function)
                 (%raw-execute backend "COMMIT" nil)
                 (setf (%sql-backend-transaction-depth backend) 0
                       committed-p t))
            (unless committed-p
              (with-cleanup-errors-ignored (%raw-execute backend "ROLLBACK" nil))
              (setf (%sql-backend-transaction-depth backend) 0)))))))

(defun sql-backend-ensure-ready (backend)
  "Connect BACKEND and apply pending schema migrations; return BACKEND."
  (call-with-sql-lock backend (lambda () backend)))

(defun disconnect-sql-backend (backend)
  "Disconnect BACKEND and reset readiness flags; return BACKEND."
  (call-with-sql-lock
   backend
   (lambda ()
     (when (%sql-backend-connected-p backend)
       (with-cleanup-errors-ignored (sql-backend-disconnect backend))
       (setf (%sql-backend-connected-p backend) nil
             (%sql-backend-schema-ready-p backend) nil))))
  backend)
