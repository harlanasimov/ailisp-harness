(in-package #:ailh-persistence-sqlite)

;;; Native libsqlite3 driver via SBCL alien FFI

(sb-alien:define-alien-routine ("sqlite3_open_v2" %sqlite3-open-v2) sb-alien:int
    (filename sb-alien:c-string)
    (pp-db (* (* t)))
    (flags sb-alien:int)
    (vfs sb-alien:c-string))
(sb-alien:define-alien-routine ("sqlite3_close_v2" %sqlite3-close-v2) sb-alien:int
  (db (* t)))
(sb-alien:define-alien-routine ("sqlite3_errmsg" %sqlite3-errmsg) sb-alien:c-string
  (db (* t)))
(sb-alien:define-alien-routine ("sqlite3_busy_timeout" %sqlite3-busy-timeout) sb-alien:int
    (db (* t))
    (milliseconds sb-alien:int))
(sb-alien:define-alien-routine ("sqlite3_prepare_v2" %sqlite3-prepare-v2) sb-alien:int
    (db (* t))
    (sql sb-alien:c-string)
    (n-byte sb-alien:int)
    (pp-stmt (* (* t)))
    (pz-tail (* (* t))))
(sb-alien:define-alien-routine ("sqlite3_finalize" %sqlite3-finalize) sb-alien:int
    (stmt (* t)))
(sb-alien:define-alien-routine ("sqlite3_step" %sqlite3-step) sb-alien:int
    (stmt (* t)))
(sb-alien:define-alien-routine ("sqlite3_bind_parameter_count" %sqlite3-bind-parameter-count)
  sb-alien:int
    (stmt (* t)))
(sb-alien:define-alien-routine ("sqlite3_bind_null" %sqlite3-bind-null) sb-alien:int
    (stmt (* t))
    (index sb-alien:int))
(sb-alien:define-alien-routine ("sqlite3_bind_int64" %sqlite3-bind-int64) sb-alien:int
    (stmt (* t))
    (index sb-alien:int)
    (value sb-alien:long-long))
(sb-alien:define-alien-routine ("sqlite3_bind_double" %sqlite3-bind-double) sb-alien:int
    (stmt (* t))
    (index sb-alien:int)
    (value sb-alien:double))
(sb-alien:define-alien-routine ("sqlite3_bind_text" %sqlite3-bind-text) sb-alien:int
    (stmt (* t))
    (index sb-alien:int)
    (text sb-alien:c-string)
    (n-byte sb-alien:int)
    (destructor sb-alien:unsigned-long))
(sb-alien:define-alien-routine ("sqlite3_column_count" %sqlite3-column-count) sb-alien:int
    (stmt (* t)))
(sb-alien:define-alien-routine ("sqlite3_column_type" %sqlite3-column-type) sb-alien:int
    (stmt (* t))
    (index sb-alien:int))
(sb-alien:define-alien-routine ("sqlite3_column_text" %sqlite3-column-text) sb-alien:c-string
    (stmt (* t))
    (index sb-alien:int))
(sb-alien:define-alien-routine ("sqlite3_changes" %sqlite3-changes) sb-alien:int
  (db (* t)))

(defparameter *sqlite-library-loaded* nil)

(defun sqlite-library-candidates ()
  "Return the ordered native library candidates used to load libsqlite3."
  (let ((from-environment (uiop:getenv "AILH_SQLITE_LIBRARY")))
    (append
     (when (and from-environment (plusp (length from-environment)))
       (list from-environment))
     #+darwin
     (list "libsqlite3.dylib"
           "libsqlite3.0.dylib"
           "/usr/lib/libsqlite3.dylib"
           "/opt/homebrew/lib/libsqlite3.dylib"
           "/usr/local/lib/libsqlite3.dylib")
     #-darwin
     (list "libsqlite3.so.0"
           "libsqlite3.so"
           "/usr/lib/libsqlite3.so"
           "/usr/lib/x86_64-linux-gnu/libsqlite3.so.0"
           "/usr/local/lib/libsqlite3.so"))))

(defun %ensure-sqlite-library ()
  (unless *sqlite-library-loaded*
    (let ((loaded nil))
      (dolist (candidate (sqlite-library-candidates))
        (unless loaded
          (handler-case
              (progn
                (sb-alien:load-shared-object candidate :dont-save t)
                (setf loaded t))
            (error () nil))))
      (unless loaded
        (error 'sql-persistence-error
               :reason "Could not load native libsqlite3. Set AILH_SQLITE_LIBRARY to the library path."))
      (setf *sqlite-library-loaded* t))))

(defclass sqlite-backend (sql-backend)
  ((database-path :initarg :database-path
                  :reader sqlite-backend-database-path)
   (busy-timeout-ms :initarg :busy-timeout-ms
                    :initform 5000
                    :reader sqlite-backend-busy-timeout-ms)
   (db :initform nil
       :accessor %sqlite-db))
  (:documentation "SQL persistence backend using a single native SQLite connection."))

(defun %sqlite-normalize-database-path (path)
  (unless (and (stringp path) (plusp (length path)))
    (error 'invalid-persistence-config
           :reason "SQLite persistence provider requires a non-empty :DATABASE-PATH."))
  (cond
    ((string= path ":memory:") path)
    (t
     (let ((pathname (uiop:ensure-pathname path)))
       (unless (eq :absolute (first (pathname-directory pathname)))
         (error 'invalid-persistence-config
                :reason (format nil "SQLite database path must be absolute or :MEMORY:, got ~S."
                                path)))
       (let ((directory (make-pathname :name nil :type nil :defaults pathname)))
         (when directory
           (ensure-directories-exist directory)))
       (namestring pathname)))))

(defun make-sqlite-backend (&key database-path (busy-timeout-ms 5000))
  "Create a lazy-connect SQLite backend writing to DATABASE-PATH."
  (unless (and (integerp busy-timeout-ms) (not (minusp busy-timeout-ms)))
    (error 'invalid-persistence-config
           :reason (format nil "SQLite :BUSY-TIMEOUT-MS must be a non-negative integer, got ~S."
                           busy-timeout-ms)))
  (make-instance 'sqlite-backend
                 :database-path (%sqlite-normalize-database-path database-path)
                 :busy-timeout-ms busy-timeout-ms))

(defun %sqlite-error (backend context &optional code)
  (let* ((db (%sqlite-db backend))
         (message (if db
                      (handler-case (%sqlite3-errmsg db)
                        (error () nil))
                      nil)))
    (error 'sql-persistence-error
           :reason (format nil "SQLite ~A~@[ (code ~D)~]: ~A"
                           context code message))))

(defun %sqlite-open (backend)
  (let ((pp (sb-alien:make-alien (* t))))
    (unwind-protect
         (let ((code (%sqlite3-open-v2 (sqlite-backend-database-path backend)
                                       (sb-alien:alien-sap pp)
                                       (logior 2 4 65536)
                                       nil)))
           (let ((db (sb-alien:deref pp)))
             (when (and db (not (zerop code)))
               (ailh-kernel:with-cleanup-errors-ignored (%sqlite3-close-v2 db))
               (setf db nil))
             (unless (zerop code)
               (error 'sql-persistence-error
                      :reason (format nil "SQLite open failed (code ~D) for ~S."
                                      code (sqlite-backend-database-path backend))))
             (setf (%sqlite-db backend) db)
             db))
      (sb-alien:free-alien pp))))

(defmethod sql-backend-connect ((backend sqlite-backend))
  (%ensure-sqlite-library)
  (%sqlite-open backend)
  (let* ((db (%sqlite-db backend))
         (timeout (sqlite-backend-busy-timeout-ms backend))
         (code (if db (%sqlite3-busy-timeout db timeout) 1)))
    (unless (zerop code)
      (let ((db db))
        (ailh-kernel:with-cleanup-errors-ignored (when db (%sqlite3-close-v2 db))))
      (setf (%sqlite-db backend) nil)
      (%sqlite-error backend "busy_timeout" code)))
  backend)

(defmethod sql-backend-disconnect ((backend sqlite-backend))
  (let ((db (%sqlite-db backend)))
    (when db
      (setf (%sqlite-db backend) nil)
      (unless (zerop (%sqlite3-close-v2 db))
        nil)))
  backend)

(defun %sqlite-bind-params (backend stmt params)
  (let ((expected (%sqlite3-bind-parameter-count stmt)))
    (unless (= expected (length params))
      (%sqlite-error backend (format nil "parameter count mismatch (expected ~D, got ~D)"
                                     expected (length params)))))
  (loop for value in params
        for index from 1
        do (let ((code
                   (typecase value
                     (null (%sqlite3-bind-null stmt index))
                     (integer (%sqlite3-bind-int64 stmt index value))
                     (real (%sqlite3-bind-double stmt index
                                                 (coerce value 'double-float)))
                     (string (%sqlite3-bind-text stmt index value -1
                                                 #xFFFFFFFFFFFFFFFF))
                     (t (%sqlite-error backend
                                       (format nil "unsupported parameter ~S" value))))))
             (unless (zerop code)
               (%sqlite-error backend
                              (format nil "bind parameter ~D" index)
                              code)))))

(defun %with-sqlite-statement (backend sql params function)
  (let ((db (%sqlite-db backend)))
    (unless db
      (%sqlite-error backend "backend is not connected"))
    (let ((pp (sb-alien:make-alien (* t))))
      (unwind-protect
           (let ((code (%sqlite3-prepare-v2 db sql -1 (sb-alien:alien-sap pp) nil)))
             (unless (zerop code)
               (%sqlite-error backend (format nil "prepare ~S" sql) code))
             (let ((stmt (sb-alien:deref pp)))
               (unless stmt
                 (%sqlite-error backend (format nil "prepare returned no statement for ~S" sql)))
               (unwind-protect
                    (progn
                      (%sqlite-bind-params backend stmt params)
                      (funcall function stmt))
                 (ailh-kernel:with-cleanup-errors-ignored (%sqlite3-finalize stmt)))))
        (sb-alien:free-alien pp)))))

(defmethod sql-backend-execute ((backend sqlite-backend) sql params)
  (%with-sqlite-statement
      backend sql params
    (lambda (stmt)
      (loop
        (let ((code (%sqlite3-step stmt)))
          (cond
            ((= code 101) (return))
            ((= code 100) (return))
            (t (%sqlite-error backend "step" code)))))
      (%sqlite3-changes (%sqlite-db backend)))))

(defmethod sql-backend-query ((backend sqlite-backend) sql params)
  (%with-sqlite-statement
      backend sql params
    (lambda (stmt)
      (let ((rows '()))
        (loop
          (let ((code (%sqlite3-step stmt)))
            (cond
              ((= code 101) (return))
              ((= code 100)
               (let* ((columns (%sqlite3-column-count stmt))
                      (row (loop for index below columns
                                 collect (if (= 5 (%sqlite3-column-type stmt index))
                                             nil
                                             (let ((text (%sqlite3-column-text stmt index)))
                                               (and text text))))))
                 (push row rows)))
              (t (%sqlite-error backend "step" code)))))
        (nreverse rows)))))

(defmethod sql-backend-dialect ((backend sqlite-backend))
  (declare (ignore backend))
  :sqlite)

(defmethod sql-backend-description ((backend sqlite-backend))
  (list :dialect :sqlite
        :database-path (sqlite-backend-database-path backend)
        :busy-timeout-ms (sqlite-backend-busy-timeout-ms backend)))
