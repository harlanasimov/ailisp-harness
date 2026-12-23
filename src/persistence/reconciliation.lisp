(in-package #:ailh-persistence)

(defparameter +side-effect-statuses+
  '(:intent :completed :failed :retry-safe :indeterminate :manual :reconciled))

(defclass side-effect-record ()
  ((id :initarg :id :reader side-effect-record-id)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader side-effect-record-idempotency-key)
   (tool-call-id :initarg :tool-call-id :initform nil
                 :reader side-effect-record-tool-call-id)
   (session-id :initarg :session-id :initform nil
               :reader side-effect-record-session-id)
   (status :initarg :status :initform :intent :accessor side-effect-record-status)
   (evidence :initarg :evidence :initform nil :accessor side-effect-record-evidence)
   (result :initarg :result :initform nil :accessor side-effect-record-result)
   (created-at :initarg :created-at :initform nil :reader side-effect-record-created-at)
   (updated-at :initarg :updated-at :initform nil :accessor side-effect-record-updated-at))
  (:documentation "Tracks a potentially uncertain external side effect for reconciliation."))

(defmethod initialize-instance :after ((record side-effect-record) &key)
  (unless (%valid-id-p (side-effect-record-id record))
    (%persistent-error 'invalid-persistent-entity "Side-effect record id must be a valid id."))
  (unless (member (side-effect-record-status record) +side-effect-statuses+ :test #'eq)
    (%persistent-error 'invalid-persistent-entity "Side-effect record status is invalid."))
  (unless (or (null (side-effect-record-idempotency-key record))
              (%valid-id-p (side-effect-record-idempotency-key record)))
    (%persistent-error 'invalid-persistent-entity "Side-effect idempotency key must be NIL or valid."))
  (unless (or (null (side-effect-record-tool-call-id record))
              (%non-empty-string-p (side-effect-record-tool-call-id record)))
    (%persistent-error 'invalid-persistent-entity "Side-effect tool-call-id must be NIL or a string."))
  (unless (or (null (side-effect-record-session-id record))
              (%valid-id-p (side-effect-record-session-id record)))
    (%persistent-error 'invalid-persistent-entity "Side-effect session-id must be NIL or valid."))
  (unless (or (null (side-effect-record-evidence record))
              (%proper-plist-p (side-effect-record-evidence record)))
    (%persistent-error 'invalid-persistent-entity "Side-effect evidence must be NIL or a plist."))
  (dolist (entry (list (cons (side-effect-record-created-at record) "created-at")
                       (cons (side-effect-record-updated-at record) "updated-at")))
    (unless (or (null (car entry)) (realp (car entry)))
      (%persistent-error 'invalid-persistent-entity
                         (format nil "Side-effect ~A must be NIL or a real." (cdr entry)))))
  (setf (slot-value record 'evidence)
        (copy-tree (side-effect-record-evidence record))))

(defclass reconciliation-service ()
  ((records :initform (make-hash-table :test #'equal) :reader %reconciliation-records)
   (order :initform '() :accessor %reconciliation-order)
   (idempotency :initform (make-hash-table :test #'equal) :reader %reconciliation-idempotency)
   (lock :initform (%thread-lock "reconciliation-service")
         :reader %reconciliation-lock))
  (:documentation "In-memory side-effect intent/result registry and reconciliation policy evaluator."))

(defun make-reconciliation-service ()
  "Create an in-memory side-effect reconciliation service."
  (make-instance 'reconciliation-service))

(defgeneric record-side-effect-intent (service &key id idempotency-key tool-call-id
                                                session-id evidence)
  (:documentation "Record or return an existing side-effect intent keyed by idempotency-key."))

(defgeneric record-side-effect-result (service id &key status result evidence)
  (:documentation "Record a known side-effect result/failure for an existing intent."))

(defgeneric find-side-effect-record (service id)
  (:documentation "Return a side-effect record by id or idempotency key, or NIL."))

(defgeneric side-effect-records (service &key status session-id)
  (:documentation "Return side-effect records in deterministic order."))

(defgeneric unresolved-side-effects (service)
  (:documentation "Return records whose outcome is still intent/indeterminate."))

(defgeneric reconcile-side-effect (service id evidence)
  (:documentation "Reconcile side effect ID using EVIDENCE; return (values record decision)."))

(defgeneric reconciliation-decision (service id &key evidence)
  (:documentation "Return the recovery decision keyword for side effect ID using evidence."))

(defgeneric reconcile-external-execution (manager execution-id)
  (:documentation "Reconcile an external execution through MANAGER's reconciliation service."))

(defmethod record-side-effect-intent ((service reconciliation-service)
                                      &key id idempotency-key tool-call-id
                                        session-id evidence)
  (with-lock ((%reconciliation-lock service))
    (when idempotency-key
      (let ((existing (gethash idempotency-key (%reconciliation-idempotency service))))
        (when existing
          (return-from record-side-effect-intent existing))))
    (let* ((now (persistence-now))
           (record (make-instance 'side-effect-record
                                  :id (or id (format nil "effect-~A" (gensym "E-")))
                                  :idempotency-key idempotency-key
                                  :tool-call-id tool-call-id
                                  :session-id session-id
                                  :status :intent
                                  :evidence evidence
                                  :created-at now
                                  :updated-at now)))
      (setf (gethash (side-effect-record-id record) (%reconciliation-records service)) record
            (%reconciliation-order service)
            (append (%reconciliation-order service) (list (side-effect-record-id record))))
      (when idempotency-key
        (setf (gethash idempotency-key (%reconciliation-idempotency service)) record))
      record)))

(defun %side-effect-record-unlocked (service id)
  (or (gethash id (%reconciliation-records service))
      (gethash id (%reconciliation-idempotency service))))

(defmethod find-side-effect-record ((service reconciliation-service) id)
  (with-lock ((%reconciliation-lock service))
    (%side-effect-record-unlocked service id)))

(defun %find-side-effect (service id)
  (or (%side-effect-record-unlocked service id)
      (%persistent-error 'invalid-persistent-entity
                         (format nil "Unknown side-effect record ~S." id))))

(defmethod record-side-effect-result ((service reconciliation-service) id
                                      &key (status :completed) result evidence)
  (unless (member status '(:completed :failed :indeterminate :manual :reconciled) :test #'eq)
    (%persistent-error 'invalid-persistent-entity
                       (format nil "Invalid side-effect result status ~S." status)))
  (with-lock ((%reconciliation-lock service))
    (let ((record (%find-side-effect service id)))
      (setf (side-effect-record-status record) status
            (side-effect-record-result record) result
            (side-effect-record-updated-at record) (persistence-now))
      (when evidence
        (setf (side-effect-record-evidence record) (copy-tree evidence)))
      record)))

(defun %side-effect-records-unlocked (service status session-id)
  (loop for id in (%reconciliation-order service)
        for record = (gethash id (%reconciliation-records service))
        when (and record
                  (or (null status) (eq status (side-effect-record-status record)))
                  (or (null session-id)
                      (equal session-id (side-effect-record-session-id record))))
          collect record))

(defmethod side-effect-records ((service reconciliation-service)
                                &key status session-id)
  (with-lock ((%reconciliation-lock service))
    (%side-effect-records-unlocked service status session-id)))

(defmethod unresolved-side-effects ((service reconciliation-service))
  (with-lock ((%reconciliation-lock service))
    (remove-if-not (lambda (record)
                     (member (side-effect-record-status record)
                             '(:intent :indeterminate) :test #'eq))
                   (%side-effect-records-unlocked service nil nil))))

(defun %evidence-observed-status (evidence)
  (when (%proper-plist-p evidence)
    (or (getf evidence :observed-status)
        (getf evidence :status)
        (getf evidence :external-status))))

(defun %decision-for-observed-status (observed)
  (case observed
    ((:completed :succeeded :success) :resume)
    ((:not-executed :not-started :absent) :retry)
    ((:failed :error :cancelled) :retry)
    ((:running :pending :unknown :indeterminate) :reconcile)
    ((:manual) :manual)
    (otherwise :reconcile)))

(defmethod reconciliation-decision ((service reconciliation-service) id
                                    &key evidence)
  (let* ((record (%find-side-effect service id))
         (effective-evidence (or evidence (side-effect-record-evidence record))))
    (%decision-for-observed-status (%evidence-observed-status effective-evidence))))

(defmethod reconcile-side-effect ((service reconciliation-service) id evidence)
  (when (and evidence (not (%proper-plist-p evidence)))
    (%persistent-error 'invalid-persistent-entity
                       "Reconciliation evidence must be a property list."))
  (let ((decision (%decision-for-observed-status (%evidence-observed-status evidence))))
    (with-lock ((%reconciliation-lock service))
      (let ((record (%find-side-effect service id)))
        (setf (side-effect-record-evidence record) (copy-tree evidence)
              (side-effect-record-updated-at record) (persistence-now))
        (case decision
          (:resume
           (setf (side-effect-record-status record) :completed
                 (side-effect-record-result record) (getf evidence :result)))
          (:retry
           (setf (side-effect-record-status record) :retry-safe
                 (side-effect-record-result record) nil))
          (:manual
           (setf (side-effect-record-status record) :manual))
          (otherwise
           (setf (side-effect-record-status record) :indeterminate)))
        (values record decision)))))


;;; File-backed reconciliation service

(defun %side-effect-record-to-data (record)
  (list :type :side-effect-record
        :id (side-effect-record-id record)
        :idempotency-key (side-effect-record-idempotency-key record)
        :tool-call-id (side-effect-record-tool-call-id record)
        :session-id (side-effect-record-session-id record)
        :status (side-effect-record-status record)
        :evidence (copy-tree (side-effect-record-evidence record))
        :result (copy-tree (side-effect-record-result record))
        :created-at (side-effect-record-created-at record)
        :updated-at (side-effect-record-updated-at record)))

(defun %side-effect-record-from-data (data)
  (unless (and (%proper-plist-p data) (eq (getf data :type) :side-effect-record))
    (%persistent-error 'invalid-persistent-entity
                       "Stored side-effect record data is invalid."))
  (make-instance 'side-effect-record
                 :id (getf data :id)
                 :idempotency-key (getf data :idempotency-key)
                 :tool-call-id (getf data :tool-call-id)
                 :session-id (getf data :session-id)
                 :status (getf data :status :intent)
                 :evidence (getf data :evidence)
                 :result (getf data :result)
                 :created-at (getf data :created-at)
                 :updated-at (getf data :updated-at)))

(defclass file-reconciliation-service (reconciliation-service)
  ((directory :initarg :directory
              :reader file-reconciliation-service-directory))
  (:documentation "File-backed side-effect reconciliation service using portable S-expressions."))

(defun make-file-reconciliation-service (&key directory)
  "Create a file-backed reconciliation service rooted at absolute DIRECTORY."
  (make-instance 'file-reconciliation-service
                 :directory (%canonical-directory directory "File reconciliation service directory")))

(defun %reconciliation-file-path (service id)
  (%resolve-digest-file-pathname (file-reconciliation-service-directory service) id))

(defun %file-reconciliation-load-by-id (service id)
  (let ((path (%reconciliation-file-path service id)))
    (when (probe-file path)
      (let ((record (%side-effect-record-from-data (%read-sexp-file path))))
        (unless (equal (side-effect-record-id record) id)
          (%persistent-error 'invalid-persistent-entity
                             "Stored side-effect record id mismatch."))
        record))))

(defun %file-reconciliation-items (service)
  (loop for path in (%sexp-files (file-reconciliation-service-directory service))
        for record = (%side-effect-record-from-data (%read-sexp-file path))
        unless (equal (pathname-name path)
                      (pathname-name (%reconciliation-file-path
                                      service (side-effect-record-id record))))
          do (%persistent-error 'invalid-persistent-entity
                                "Stored side-effect record id does not match its file.")
        collect record))

(defun %file-reconciliation-save (service record)
  (%atomic-write-sexp (%reconciliation-file-path service (side-effect-record-id record))
                      (%side-effect-record-to-data record))
  record)

(defun %file-reconciliation-find-or-error (service id)
  (let ((record (or (%file-reconciliation-load-by-id service id)
                    (find-if (lambda (candidate)
                               (equal (side-effect-record-idempotency-key candidate) id))
                             (%file-reconciliation-items service)))))
    (or record
        (%persistent-error 'invalid-persistent-entity
                           (format nil "Unknown side-effect record ~S." id)))))

(defmethod record-side-effect-intent ((service file-reconciliation-service)
                                      &key id idempotency-key tool-call-id
                                        session-id evidence)
  (with-lock ((%reconciliation-lock service))
    (when idempotency-key
      (let ((existing (find-if (lambda (record)
                                 (equal (side-effect-record-idempotency-key record)
                                        idempotency-key))
                               (%file-reconciliation-items service))))
        (when existing
          (return-from record-side-effect-intent existing))))
    (let* ((now (persistence-now))
           (record (make-instance 'side-effect-record
                                  :id (or id (format nil "effect-~A" (gensym "E-")))
                                  :idempotency-key idempotency-key
                                  :tool-call-id tool-call-id
                                  :session-id session-id
                                  :status :intent
                                  :evidence evidence
                                  :created-at now
                                  :updated-at now)))
      (%file-reconciliation-save service record))))

(defmethod record-side-effect-result ((service file-reconciliation-service) id
                                      &key (status :completed) result evidence)
  (unless (member status '(:completed :failed :indeterminate :manual :reconciled) :test #'eq)
    (%persistent-error 'invalid-persistent-entity
                       (format nil "Invalid side-effect result status ~S." status)))
  (with-lock ((%reconciliation-lock service))
    (let ((record (%file-reconciliation-find-or-error service id)))
      (setf (side-effect-record-status record) status
            (side-effect-record-result record) result
            (side-effect-record-updated-at record) (persistence-now))
      (when evidence
        (setf (side-effect-record-evidence record) (copy-tree evidence)))
      (%file-reconciliation-save service record))))

(defmethod find-side-effect-record ((service file-reconciliation-service) id)
  (with-lock ((%reconciliation-lock service))
    (or (%file-reconciliation-load-by-id service id)
        (find-if (lambda (record)
                   (equal (side-effect-record-idempotency-key record) id))
                 (%file-reconciliation-items service)))))

(defun %file-side-effect-records-filtered (service status session-id)
  (let ((records
          (remove-if-not
           (lambda (record)
             (and (or (null status) (eq status (side-effect-record-status record)))
                  (or (null session-id)
                      (equal session-id (side-effect-record-session-id record)))))
           (%file-reconciliation-items service))))
    (sort records #'string< :key #'side-effect-record-id)))

(defmethod side-effect-records ((service file-reconciliation-service)
                                &key status session-id)
  (with-lock ((%reconciliation-lock service))
    (%file-side-effect-records-filtered service status session-id)))

(defmethod unresolved-side-effects ((service file-reconciliation-service))
  (with-lock ((%reconciliation-lock service))
    (remove-if-not (lambda (record)
                     (member (side-effect-record-status record)
                             '(:intent :indeterminate) :test #'eq))
                   (%file-side-effect-records-filtered service nil nil))))

(defmethod reconciliation-decision ((service file-reconciliation-service) id
                                    &key evidence)
  (let* ((record (%file-reconciliation-find-or-error service id))
         (effective-evidence (or evidence (side-effect-record-evidence record))))
    (%decision-for-observed-status (%evidence-observed-status effective-evidence))))

(defmethod reconcile-side-effect ((service file-reconciliation-service) id evidence)
  (when (and evidence (not (%proper-plist-p evidence)))
    (%persistent-error 'invalid-persistent-entity
                       "Reconciliation evidence must be a property list."))
  (let ((decision (%decision-for-observed-status (%evidence-observed-status evidence))))
    (with-lock ((%reconciliation-lock service))
      (let ((record (%file-reconciliation-find-or-error service id)))
        (setf (side-effect-record-evidence record) (copy-tree evidence)
              (side-effect-record-updated-at record) (persistence-now))
        (case decision
          (:resume
           (setf (side-effect-record-status record) :completed
                 (side-effect-record-result record) (getf evidence :result)))
          (:retry
           (setf (side-effect-record-status record) :retry-safe
                 (side-effect-record-result record) nil))
          (:manual
           (setf (side-effect-record-status record) :manual))
          (otherwise
           (setf (side-effect-record-status record) :indeterminate)))
        (%file-reconciliation-save service record)
        (values record decision)))))
