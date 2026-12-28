(in-package #:ailh-persistence-postgres)

;;; Native libpq driver via SBCL alien FFI

(sb-alien:define-alien-routine ("PQconnectdb" %pq-connectdb) (* t)
  (conninfo sb-alien:c-string))
(sb-alien:define-alien-routine ("PQstatus" %pq-status) sb-alien:int
  (conn (* t)))
(sb-alien:define-alien-routine ("PQerrorMessage" %pq-error-message)
    sb-alien:c-string
  (conn (* t)))
(sb-alien:define-alien-routine ("PQfinish" %pq-finish) sb-alien:void
  (conn (* t)))
(sb-alien:define-alien-routine ("PQexec" %pq-exec) (* t)
  (conn (* t))
  (sql sb-alien:c-string))
(sb-alien:define-alien-routine ("PQexecParams" %pq-exec-params) (* t)
  (conn (* t))
  (sql sb-alien:c-string)
  (n-params sb-alien:int)
  (param-types (* t))
  (param-values (* sb-alien:c-string))
  (param-lengths (* t))
  (param-formats (* t))
  (result-format sb-alien:int))
(sb-alien:define-alien-routine ("PQresultStatus" %pq-result-status) sb-alien:int
  (result (* t)))
(sb-alien:define-alien-routine ("PQresultErrorMessage" %pq-result-error-message)
    sb-alien:c-string
  (result (* t)))
(sb-alien:define-alien-routine ("PQntuples" %pq-ntuples) sb-alien:int
  (result (* t)))
(sb-alien:define-alien-routine ("PQnfields" %pq-nfields) sb-alien:int
  (result (* t)))
(sb-alien:define-alien-routine ("PQgetisnull" %pq-getisnull) sb-alien:int
  (result (* t))
  (row sb-alien:int)
  (column sb-alien:int))
(sb-alien:define-alien-routine ("PQgetvalue" %pq-getvalue) sb-alien:c-string
  (result (* t))
  (row sb-alien:int)
  (column sb-alien:int))
(sb-alien:define-alien-routine ("PQcmdTuples" %pq-cmd-tuples) sb-alien:c-string
  (result (* t)))
(sb-alien:define-alien-routine ("PQclear" %pq-clear) sb-alien:void
  (result (* t)))

(defparameter *libpq-library-loaded* nil)

(defun postgres-library-candidates ()
  "Return the ordered native library candidates used to load libpq."
  (let ((from-environment (uiop:getenv "AILH_LIBPQ_LIBRARY")))
    (append
     (when (and from-environment (plusp (length from-environment)))
       (list from-environment))
     #+darwin
     (list "/opt/homebrew/lib/postgresql@18/libpq.dylib"
           "/opt/homebrew/opt/postgresql@18/lib/libpq.dylib"
           "/opt/homebrew/opt/libpq/lib/libpq.dylib"
           "/opt/homebrew/lib/libpq.dylib"
           "/usr/local/opt/postgresql@18/lib/libpq.dylib"
           "/usr/local/opt/libpq/lib/libpq.dylib"
           "/usr/local/lib/libpq.dylib"
           "libpq.dylib")
     #-darwin
     (list "libpq.so.5" "libpq.so"
           "/usr/lib/libpq.so.5"
           "/usr/lib/x86_64-linux-gnu/libpq.so.5"
           "/usr/lib/libpq.so"
           "/usr/local/lib/libpq.so"
           "/usr/local/lib/libpq.so.5"))))

(defun %ensure-libpq-library ()
  (unless *libpq-library-loaded*
    (let ((loaded nil))
      (dolist (candidate (postgres-library-candidates))
        (unless loaded
          (handler-case
              (progn
                (sb-alien:load-shared-object candidate :dont-save t)
                (setf loaded t))
            (error () nil))))
      (unless loaded
        (error 'sql-persistence-error
               :reason "Could not load native libpq. Set AILH_LIBPQ_LIBRARY to the library path."))
      (setf *libpq-library-loaded* t))))

(defclass postgres-backend (sql-backend)
  ((host :initarg :host :reader postgres-backend-host)
   (port :initarg :port :reader postgres-backend-port)
   (database-name :initarg :database-name :reader postgres-backend-database-name)
   (username :initarg :username :reader postgres-backend-username)
   (password-env :initarg :password-env
                 :initform nil
                 :reader postgres-backend-password-env)
   (sslmode :initarg :sslmode
            :initform nil
            :reader postgres-backend-sslmode)
   (connect-timeout :initarg :connect-timeout
                    :initform 5
                    :reader postgres-backend-connect-timeout)
   (connection :initform nil
               :accessor %postgres-connection))
  (:documentation "SQL persistence backend using a single native libpq connection."))

(defun %validate-postgres-config (&key host port database-name username password-env
                                       sslmode connect-timeout)
  (unless (or (null host) (and (stringp host) (plusp (length host))))
    (error 'invalid-persistence-config
           :reason (format nil "PostgreSQL :HOST must be NIL or a non-empty string, got ~S."
                           host)))
  (unless (and (integerp port) (<= 1 port 65535))
    (error 'invalid-persistence-config
           :reason (format nil "PostgreSQL :PORT must be an integer from 1 to 65535, got ~S."
                           port)))
  (unless (and (stringp database-name) (plusp (length database-name)))
    (error 'invalid-persistence-config
           :reason "PostgreSQL persistence provider requires a non-empty :DATABASE-NAME."))
  (unless (or (null username) (and (stringp username) (plusp (length username))))
    (error 'invalid-persistence-config
           :reason (format nil "PostgreSQL :USERNAME must be NIL or a non-empty string, got ~S."
                           username)))
  (unless (or (null password-env)
              (and (stringp password-env) (plusp (length password-env))))
    (error 'invalid-persistence-config
           :reason "PostgreSQL :PASSWORD-ENV must be NIL or a non-empty environment variable name."))
  (when sslmode
    (unless (and (stringp sslmode) (plusp (length sslmode)))
      (error 'invalid-persistence-config
             :reason "PostgreSQL :SSLMODE must be NIL or a non-empty string.")))
  (unless (and (integerp connect-timeout) (plusp connect-timeout))
    (error 'invalid-persistence-config
           :reason (format nil "PostgreSQL :CONNECT-TIMEOUT must be a positive integer, got ~S."
                           connect-timeout))))

(defun make-postgres-backend (&key (host "127.0.0.1") (port 5432) database-name
                                   username password-env sslmode
                                   (connect-timeout 5))
  "Create a lazy-connect PostgreSQL backend configuration."
  (%validate-postgres-config :host host :port port :database-name database-name
                             :username username :password-env password-env
                             :sslmode sslmode :connect-timeout connect-timeout)
  (make-instance 'postgres-backend
                 :host host :port port :database-name database-name
                 :username username :password-env password-env
                 :sslmode sslmode :connect-timeout connect-timeout))

(defun %libpq-quote (value)
  (with-output-to-string (stream)
    (write-char #\' stream)
    (loop for character across value
          do (when (or (char= character #\\) (char= character #\'))
               (write-char #\\ stream))
             (write-char character stream))
    (write-char #\' stream)))

(defun %postgres-conninfo-pairs (backend)
  (let ((pairs (list (cons "host" (postgres-backend-host backend))
                     (cons "port" (princ-to-string (postgres-backend-port backend)))
                     (cons "dbname" (postgres-backend-database-name backend))
                     (cons "connect_timeout"
                           (princ-to-string (postgres-backend-connect-timeout backend)))
                     (cons "application_name" "ailh-harness"))))
    (when (postgres-backend-username backend)
      (push (cons "user" (postgres-backend-username backend)) pairs))
    (when (postgres-backend-sslmode backend)
      (push (cons "sslmode" (postgres-backend-sslmode backend)) pairs))
    (nreverse pairs)))

(defun postgres-connection-string (backend)
  "Return a safe libpq conninfo string for BACKEND without password material."
  (check-type backend postgres-backend)
  (with-output-to-string (stream)
    (loop for (key . value) in (%postgres-conninfo-pairs backend)
          for first = t then nil
          do (unless first (write-char #\Space stream))
             (format stream "~A=~A" key (%libpq-quote value)))))

(defun %postgres-password (backend)
  (let ((password-env (postgres-backend-password-env backend)))
    (when password-env
      (let ((value (uiop:getenv password-env)))
        (unless (and value (plusp (length value)))
          (error 'invalid-persistence-config
                 :reason (format nil "PostgreSQL password environment variable ~A is not set."
                                 password-env)))
        value))))

(defun %postgres-conninfo (backend)
  (let ((password (or (%postgres-password backend) "")))
    ;; Empty password is omitted so libpq can use peer/trust authentication.
    (if (plusp (length password))
        (format nil "~A password=~A"
                (postgres-connection-string backend)
                (%libpq-quote password))
        (postgres-connection-string backend))))

(defun %postgres-error (backend context &optional detail)
  (let ((message (or detail
                     (let ((conn (%postgres-connection backend)))
                       (and conn
                            (handler-case (%pq-error-message conn)
                              (error () nil)))))))
    (error 'sql-persistence-error
           :reason (format nil "PostgreSQL ~A: ~A" context (or message "unknown error")))))

(defmethod sql-backend-connect ((backend postgres-backend))
  (let* ((conninfo (%postgres-conninfo backend))
         (connection (progn
                       (%ensure-libpq-library)
                       (%pq-connectdb conninfo))))
    (unless connection
      (%postgres-error backend "connection allocation failed"))
    (let ((status (handler-case (%pq-status connection)
                    (error (condition)
                      (%pq-finish connection)
                      (error condition)))))
      (unless (zerop status)
        (let ((message (handler-case (%pq-error-message connection)
                         (error () nil))))
          (%pq-finish connection)
          (%postgres-error backend "connection failed" message)))
      (setf (%postgres-connection backend) connection)))
  backend)

(defmethod sql-backend-disconnect ((backend postgres-backend))
  (let ((connection (%postgres-connection backend)))
    (when connection
      (setf (%postgres-connection backend) nil)
      (handler-case (%pq-finish connection)
        (error () nil))))
  backend)

(defun %postgres-convert-placeholders (sql)
  (with-output-to-string (stream)
    (let ((index 0)
          (quoted-p nil))
      (loop for character across sql
            do (cond
                 ((char= character #\')
                  (setf quoted-p (not quoted-p))
                  (write-char character stream))
                 ((and (char= character #\?) (not quoted-p))
                  (incf index)
                  (format stream "$~D" index))
                 (t (write-char character stream)))))))

(defun %postgres-param-text (value)
  (cond
    ((null value) nil)
    ((stringp value) value)
    ((integerp value) (princ-to-string value))
    ((realp value) (format nil "~,17G" (coerce value 'double-float)))
    (t (error 'sql-persistence-error
              :reason (format nil "PostgreSQL unsupported parameter ~S." value)))))

(defun %postgres-execute-raw (backend sql params)
  (let* ((connection (%postgres-connection backend))
         (params-list (coerce params 'list)))
    (unless connection
      (%postgres-error backend "backend is not connected"))
    (if params-list
        (let ((array (sb-alien:make-alien sb-alien:c-string (length params-list))))
          (unwind-protect
               (progn
                 (loop for value in params-list
                       for text = (%postgres-param-text value)
                       for index from 0
                       do (setf (sb-alien:deref array index) text))
                 (let ((result (%pq-exec-params
                                connection
                                (%postgres-convert-placeholders sql)
                                (length params-list)
                                nil
                                array
                                nil
                                nil
                                0)))
                   (unless result
                     (%postgres-error backend "statement failed"))
                   result))
            (sb-alien:free-alien array)))
        (let ((result (%pq-exec connection sql)))
          (unless result
            (%postgres-error backend "statement failed"))
          result))))

(defun %postgres-handle-result (backend result context)
  (unwind-protect
       (let ((status (%pq-result-status result)))
         (cond
           ((= status 2)
            (let ((rows '())
                  (row-count (%pq-ntuples result))
                  (field-count (%pq-nfields result)))
              (loop for row below row-count
                    do (push (loop for column below field-count
                                   collect (if (zerop (%pq-getisnull result row column))
                                               (%pq-getvalue result row column)
                                               nil))
                             rows))
              (values :tuples (nreverse rows))))
           ((= status 1)
            (let* ((tuples (%pq-cmd-tuples result))
                   (affected (if (and tuples (plusp (length tuples)))
                                 (parse-integer tuples :junk-allowed t)
                                 0)))
              (values :command (or affected 0))))
           ((= status 0)
            (values :empty 0))
           (t
            (%postgres-error backend context
                             (%pq-result-error-message result)))))
    (ailh-kernel:with-cleanup-errors-ignored (%pq-clear result))))

(defmethod sql-backend-execute ((backend postgres-backend) sql params)
  (let ((result (%postgres-execute-raw backend sql params)))
    (multiple-value-bind (status value)
        (%postgres-handle-result backend result "execute")
      (case status
        (:command value)
        (:tuples (length value))
        (otherwise 0)))))

(defmethod sql-backend-query ((backend postgres-backend) sql params)
  (let ((result (%postgres-execute-raw backend sql params)))
    (multiple-value-bind (status value)
        (%postgres-handle-result backend result "query")
      (case status
        (:tuples value)
        (otherwise '())))))

(defmethod sql-backend-dialect ((backend postgres-backend))
  (declare (ignore backend))
  :postgres)

(defmethod sql-backend-description ((backend postgres-backend))
  (list :dialect :postgres
        :host (postgres-backend-host backend)
        :port (postgres-backend-port backend)
        :database-name (postgres-backend-database-name backend)
        :username (postgres-backend-username backend)
        :sslmode (postgres-backend-sslmode backend)
        :connect-timeout (postgres-backend-connect-timeout backend)
        :password-env (postgres-backend-password-env backend)))
