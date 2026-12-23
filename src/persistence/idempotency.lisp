(in-package #:ailh-persistence)

(defparameter +idempotency-statuses+ '(:running :completed :failed :unknown))

(defclass idempotency-record ()
  ((scope :initarg :scope :reader idempotency-record-scope)
   (key :initarg :key :reader idempotency-record-key)
   (request-hash :initarg :request-hash :reader idempotency-record-request-hash)
   (status :initarg :status :initform :running :accessor idempotency-record-status)
   (result :initarg :result :initform nil :accessor idempotency-record-result)
   (result-ref :initarg :result-ref :initform nil :accessor idempotency-record-result-ref)
   (created-at :initarg :created-at :initform nil :reader idempotency-record-created-at)
   (expires-at :initarg :expires-at :initform nil :accessor idempotency-record-expires-at))
  (:documentation "Idempotency record keyed by explicit scope and idempotency key."))

(defmethod initialize-instance :after ((record idempotency-record) &key)
  (unless (%valid-id-p (idempotency-record-scope record))
    (error 'idempotency-conflict
           :scope (idempotency-record-scope record)
           :key (idempotency-record-key record)
           :reason "Idempotency scope must be a valid id."))
  (unless (%valid-id-p (idempotency-record-key record))
    (error 'idempotency-conflict
           :scope (idempotency-record-scope record)
           :key (idempotency-record-key record)
           :reason "Idempotency key must be a valid id."))
  (unless (%non-empty-string-p (idempotency-record-request-hash record))
    (error 'idempotency-conflict
           :scope (idempotency-record-scope record)
           :key (idempotency-record-key record)
           :reason "Idempotency request-hash must be a non-empty string."))
  (unless (member (idempotency-record-status record) +idempotency-statuses+ :test #'eq)
    (%persistent-error 'invalid-persistence-config "Idempotency status is invalid."))
  (dolist (entry (list (cons (idempotency-record-created-at record) "created-at")
                       (cons (idempotency-record-expires-at record) "expires-at")))
    (unless (or (null (car entry)) (realp (car entry)))
      (%persistent-error 'invalid-persistence-config
                         (format nil "Idempotency ~A must be NIL or a real." (cdr entry))))))

(defclass idempotency-store ()
  ()
  (:documentation "Idempotency record store protocol."))

(defgeneric idempotency-lookup (store scope key)
  (:documentation "Return the idempotency record for SCOPE/KEY, or NIL."))

(defgeneric idempotency-begin (store scope key request-hash &key result result-ref status now expires-at)
  (:documentation "Begin an idempotent operation; return (values record created-p)."))

(defgeneric idempotency-complete (store scope key result &key result-ref now)
  (:documentation "Mark an idempotency record completed with result."))

(defgeneric idempotency-fail (store scope key &key reason status now)
  (:documentation "Mark an idempotency record failed/unknown."))

(defgeneric call-with-idempotency (store scope key request-hash function &key now expires-at)
  (:documentation "Execute FUNCTION once per SCOPE/KEY/REQUEST-HASH and return (values result record)."))

(defgeneric idempotency-records (store &key scope status)
  (:documentation "Return idempotency records in deterministic order."))

(defclass memory-idempotency-store (idempotency-store)
  ((records :initform (make-hash-table :test #'equal) :reader %idempotency-table)
   (order :initform '() :accessor %idempotency-order)
   (lock :initform (%thread-lock "memory-idempotency-store") :reader %idempotency-lock))
  (:documentation "Thread-safe in-memory idempotency store."))

(defun make-memory-idempotency-store ()
  "Create an in-memory idempotency store."
  (make-instance 'memory-idempotency-store))

(defun %idempotency-record-index-key (scope key)
  (list scope key))

(defmethod idempotency-lookup ((store memory-idempotency-store) scope key)
  (with-lock ((%idempotency-lock store))
    (values (gethash (%idempotency-record-index-key scope key) (%idempotency-table store)))))

(defmethod idempotency-begin ((store memory-idempotency-store) scope key request-hash
                              &key result result-ref (status :running)
                                (now (persistence-now)) expires-at)
  (with-lock ((%idempotency-lock store))
    (let* ((index-key (%idempotency-record-index-key scope key))
           (existing (gethash index-key (%idempotency-table store))))
      (when (and existing
                 (idempotency-record-expires-at existing)
                 (>= now (idempotency-record-expires-at existing)))
        (remhash index-key (%idempotency-table store))
        (setf (%idempotency-order store)
              (remove index-key (%idempotency-order store) :test #'equal))
        (setf existing nil))
      (when existing
        (unless (string= (idempotency-record-request-hash existing) request-hash)
          (error 'idempotency-conflict
                 :scope scope :key key
                 :reason "The same idempotency key was reused with a different request hash."))
        (return-from idempotency-begin (values existing nil)))
      (let ((record (make-instance 'idempotency-record
                                   :scope scope :key key
                                   :request-hash request-hash
                                   :status status :result result :result-ref result-ref
                                   :created-at now :expires-at expires-at)))
        (setf (gethash index-key (%idempotency-table store)) record
              (%idempotency-order store)
              (append (%idempotency-order store) (list index-key)))
        (values record t)))))

(defun %find-idempotency-record (store scope key)
  (or (gethash (%idempotency-record-index-key scope key) (%idempotency-table store))
      (%persistent-error 'invalid-persistence-config
                         (format nil "No idempotency record for ~S/~S." scope key))))

(defmethod idempotency-complete ((store memory-idempotency-store) scope key result
                                 &key result-ref (now (persistence-now)))
  (declare (ignore now))
  (with-lock ((%idempotency-lock store))
    (let ((record (%find-idempotency-record store scope key)))
      (setf (idempotency-record-status record) :completed
            (idempotency-record-result record) result
            (idempotency-record-result-ref record) result-ref)
      record)))

(defmethod idempotency-fail ((store memory-idempotency-store) scope key
                             &key reason (status :failed) (now (persistence-now)))
  (declare (ignore now))
  (when (eq status :completed)
    (%persistent-error 'invalid-persistence-config
                       "idempotency-fail cannot mark a record completed."))
  (with-lock ((%idempotency-lock store))
    (let ((record (%find-idempotency-record store scope key)))
      (setf (idempotency-record-status record) status)
      (when reason
        (setf (idempotency-record-result-ref record)
              (princ-to-string reason)))
      record)))

(defmethod call-with-idempotency ((store idempotency-store) scope key
                                  request-hash function &key (now (persistence-now)) expires-at)
  (unless (functionp function)
    (%persistent-error 'invalid-persistence-config
                       "call-with-idempotency requires a function."))
  (multiple-value-bind (record created-p)
      (idempotency-begin store scope key request-hash :now now :expires-at expires-at)
    (unless created-p
      (case (idempotency-record-status record)
        (:completed
         (return-from call-with-idempotency
           (values (idempotency-record-result record) record)))
        ((:running :unknown)
         (return-from call-with-idempotency (values nil record)))
        (:failed
         (setf (idempotency-record-status record) :running))))
    (handler-case
        (let* ((result (funcall function record))
               (completed (idempotency-complete store scope key result :now now)))
          (values result completed))
      (error (condition)
        (idempotency-fail store scope key :reason condition :status :failed :now now)
        (error condition)))))

(defmethod idempotency-records ((store memory-idempotency-store) &key scope status)
  (with-lock ((%idempotency-lock store))
    (loop for index-key in (%idempotency-order store)
          for record = (gethash index-key (%idempotency-table store))
          when (and record
                    (or (null scope) (equal scope (idempotency-record-scope record)))
                    (or (null status) (eq status (idempotency-record-status record))))
            collect record)))


;;; File-backed idempotency store

(defun %idempotency-record-to-data (record)
  (list :type :idempotency-record
        :scope (idempotency-record-scope record)
        :key (idempotency-record-key record)
        :request-hash (idempotency-record-request-hash record)
        :status (idempotency-record-status record)
        :result (idempotency-record-result record)
        :result-ref (idempotency-record-result-ref record)
        :created-at (idempotency-record-created-at record)
        :expires-at (idempotency-record-expires-at record)))

(defun %idempotency-record-from-data (data)
  (unless (and (%proper-plist-p data) (eq (getf data :type) :idempotency-record))
    (%persistent-error 'invalid-persistence-config
                       "Stored idempotency record data is invalid."))
  (make-instance 'idempotency-record
                 :scope (getf data :scope)
                 :key (getf data :key)
                 :request-hash (getf data :request-hash)
                 :status (getf data :status :running)
                 :result (getf data :result)
                 :result-ref (getf data :result-ref)
                 :created-at (getf data :created-at)
                 :expires-at (getf data :expires-at)))

(defclass file-idempotency-store (idempotency-store)
  ((directory :initarg :directory :reader file-idempotency-store-directory)
   (lock :initform (%thread-lock "file-idempotency-store")
         :reader %file-idempotency-lock))
  (:documentation "File-backed idempotency store using portable S-expressions."))

(defun make-file-idempotency-store (&key directory)
  "Create a file-backed idempotency store rooted at absolute DIRECTORY."
  (make-instance 'file-idempotency-store
                 :directory (%canonical-directory directory "File idempotency store directory")))

(defun %idempotency-file-path (store scope key)
  (%resolve-digest-file-pathname (file-idempotency-store-directory store)
                                 (list :idempotency scope key)))

(defun %file-idempotency-load (store scope key)
  (let ((path (%idempotency-file-path store scope key)))
    (when (probe-file path)
      (let ((record (%idempotency-record-from-data (%read-sexp-file path))))
        (unless (and (equal (idempotency-record-scope record) scope)
                     (equal (idempotency-record-key record) key))
          (%persistent-error 'invalid-persistence-config
                             "Stored idempotency record key mismatch."))
        record))))

(defun %file-idempotency-find (store scope key)
  (or (%file-idempotency-load store scope key)
      (%persistent-error 'invalid-persistence-config
                         (format nil "No idempotency record for ~S/~S." scope key))))

(defun %file-idempotency-save (store record)
  (%atomic-write-sexp
   (%idempotency-file-path store
                           (idempotency-record-scope record)
                           (idempotency-record-key record))
   (%idempotency-record-to-data record))
  record)

(defmethod idempotency-lookup ((store file-idempotency-store) scope key)
  (with-lock ((%file-idempotency-lock store))
    (values (%file-idempotency-load store scope key))))

(defmethod idempotency-begin ((store file-idempotency-store) scope key request-hash
                              &key result result-ref (status :running)
                                (now (persistence-now)) expires-at)
  (with-lock ((%file-idempotency-lock store))
    (let* ((path (%idempotency-file-path store scope key))
           (existing (when (probe-file path)
                       (%file-idempotency-load store scope key))))
      (when (and existing
                 (idempotency-record-expires-at existing)
                 (>= now (idempotency-record-expires-at existing)))
        (when (probe-file path)
          (delete-file path))
        (setf existing nil))
      (when existing
        (unless (string= (idempotency-record-request-hash existing) request-hash)
          (error 'idempotency-conflict
                 :scope scope :key key
                 :reason "The same idempotency key was reused with a different request hash."))
        (return-from idempotency-begin (values existing nil)))
      (let ((record (make-instance 'idempotency-record
                                   :scope scope :key key
                                   :request-hash request-hash
                                   :status status :result result :result-ref result-ref
                                   :created-at now :expires-at expires-at)))
        (%file-idempotency-save store record)
        (values record t)))))

(defmethod idempotency-complete ((store file-idempotency-store) scope key result
                                 &key result-ref (now (persistence-now)))
  (declare (ignore now))
  (with-lock ((%file-idempotency-lock store))
    (let ((record (%file-idempotency-find store scope key)))
      (setf (idempotency-record-status record) :completed
            (idempotency-record-result record) result
            (idempotency-record-result-ref record) result-ref)
      (%file-idempotency-save store record))))

(defmethod idempotency-fail ((store file-idempotency-store) scope key
                             &key reason (status :failed) (now (persistence-now)))
  (declare (ignore now))
  (when (eq status :completed)
    (%persistent-error 'invalid-persistence-config
                       "idempotency-fail cannot mark a record completed."))
  (with-lock ((%file-idempotency-lock store))
    (let ((record (%file-idempotency-find store scope key)))
      (setf (idempotency-record-status record) status)
      (when reason
        (setf (idempotency-record-result-ref record)
              (princ-to-string reason)))
      (%file-idempotency-save store record))))

(defmethod idempotency-records ((store file-idempotency-store) &key scope status)
  (with-lock ((%file-idempotency-lock store))
    (let ((records
            (loop for path in (%sexp-files (file-idempotency-store-directory store))
                  for record = (%idempotency-record-from-data (%read-sexp-file path))
                  when (and (or (null scope)
                                (equal scope (idempotency-record-scope record)))
                            (or (null status)
                                (eq status (idempotency-record-status record))))
                    collect record)))
      (sort records #'string<
            :key (lambda (record)
                   (format nil "~A:~A"
                           (idempotency-record-scope record)
                           (idempotency-record-key record)))))))
