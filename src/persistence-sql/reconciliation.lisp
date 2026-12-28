(in-package #:ailh-persistence-sql)

;;; SQL side-effect reconciliation storage

(defclass sql-reconciliation-service (sql-store reconciliation-service)
  ()
  (:documentation "SQL-backed side-effect intent/result and reconciliation marker store."))

(defun make-sql-reconciliation-service (backend)
  "Create a SQL reconciliation service over BACKEND."
  (check-type backend sql-backend)
  (make-instance 'sql-reconciliation-service :backend backend))

(defun %sql-side-effect-select ()
  "SELECT id, idempotency_key, tool_call_id, session_id, status, evidence, result, created_at, updated_at FROM ailh_side_effect_records")

(defun %sql-side-effect-from-row (row)
  (destructuring-bind (id idempotency-key tool-call-id session-id status
                       evidence result created-at updated-at)
      row
    (make-instance 'side-effect-record
                   :id (%sql-decode-value id)
                   :idempotency-key (%sql-decode-value idempotency-key)
                   :tool-call-id (%sql-decode-value tool-call-id)
                   :session-id (%sql-decode-value session-id)
                   :status (%sql-decode-value status)
                   :evidence (%sql-decode-value evidence)
                   :result (%sql-decode-value result)
                   :created-at (%sql-real created-at)
                   :updated-at (%sql-real updated-at))))

(defun %sql-side-effect-row-by-id (backend id)
  (first (%raw-query
          backend
          (format nil "~A WHERE id = ? LIMIT 1" (%sql-side-effect-select))
          (list (%sql-encode-value id)))))

(defun %sql-side-effect-row-by-idempotency (backend key)
  (first (%raw-query
          backend
          (format nil "~A WHERE idempotency_key = ? LIMIT 1" (%sql-side-effect-select))
          (list (%sql-encode-value key)))))

(defun %sql-side-effect-row (backend id)
  (or (%sql-side-effect-row-by-id backend id)
      (%sql-side-effect-row-by-idempotency backend id)))

(defun %sql-save-side-effect (backend record existing-p)
  (let ((values (list (%sql-encode-value (side-effect-record-idempotency-key record))
                      (%sql-encode-value (side-effect-record-tool-call-id record))
                      (%sql-encode-value (side-effect-record-session-id record))
                      (%sql-encode-value (side-effect-record-status record))
                      (%sql-encode-value (side-effect-record-evidence record))
                      (%sql-encode-value (side-effect-record-result record))
                      (side-effect-record-created-at record)
                      (side-effect-record-updated-at record))))
    (if existing-p
        (%raw-execute
         backend
         "UPDATE ailh_side_effect_records SET idempotency_key = ?, tool_call_id = ?, session_id = ?, status = ?, evidence = ?, result = ?, created_at = ?, updated_at = ? WHERE id = ?"
         (append values (list (%sql-encode-value (side-effect-record-id record)))))
        (%raw-execute
         backend
         "INSERT INTO ailh_side_effect_records (idempotency_key, tool_call_id, session_id, status, evidence, result, created_at, updated_at, id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
         (append values (list (%sql-encode-value (side-effect-record-id record))))))))

(defmethod record-side-effect-intent ((service sql-reconciliation-service)
                                      &key id idempotency-key tool-call-id
                                        session-id evidence)
  (let ((backend (sql-store-backend service)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (when idempotency-key
         (let ((existing (%sql-side-effect-row-by-idempotency backend idempotency-key)))
           (when existing
             (return-from record-side-effect-intent
               (%sql-side-effect-from-row existing)))))
       (let* ((now (persistence-now))
              (record (make-instance 'side-effect-record
                                     :id (or id (format nil "effect-~A" (gensym "E-")))
                                     :idempotency-key idempotency-key
                                     :tool-call-id tool-call-id
                                     :session-id session-id
                                     :status :intent
                                     :evidence evidence
                                     :created-at now
                                     :updated-at now))
              (existing (%sql-side-effect-row-by-id backend (side-effect-record-id record))))
         (%sql-save-side-effect backend record (not (null existing)))
         record)))))

(defmethod find-side-effect-record ((service sql-reconciliation-service) id)
  (let ((backend (sql-store-backend service)))
    (with-sql-lock (backend)
      (let ((row (%sql-side-effect-row backend id)))
        (when row (%sql-side-effect-from-row row))))))

(defun %sql-find-side-effect-or-error (service id)
  (or (find-side-effect-record service id)
      (error 'invalid-persistent-entity
             :reason (format nil "Unknown side-effect record ~S." id))))

(defmethod record-side-effect-result ((service sql-reconciliation-service) id
                                      &key (status :completed) result evidence)
  (unless (member status '(:completed :failed :retry-safe :indeterminate :manual :reconciled)
                  :test #'eq)
    (error 'invalid-persistent-entity
           :reason (format nil "Invalid side-effect result status ~S." status)))
  (let ((backend (sql-store-backend service)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((record (%sql-find-side-effect-or-error service id)))
         (setf (side-effect-record-status record) status
               (side-effect-record-result record) result
               (side-effect-record-updated-at record) (persistence-now))
         (when evidence
           (setf (side-effect-record-evidence record) (copy-tree evidence)))
         (%sql-save-side-effect backend record t)
         record)))))

(defmethod side-effect-records ((service sql-reconciliation-service)
                                &key status session-id)
  (let ((backend (sql-store-backend service)))
    (with-sql-lock (backend)
      (let ((clauses '())
            (params '()))
        (when status
          (push "status = ?" clauses)
          (push (%sql-encode-value status) params))
        (when session-id
          (push "session_id = ?" clauses)
          (push (%sql-encode-value session-id) params))
        (let ((where (if clauses
                         (format nil " WHERE ~{~A~^ AND ~}" (nreverse clauses))
                         "")))
          (mapcar #'%sql-side-effect-from-row
                  (%raw-query
                   backend
                   (format nil "~A~A ORDER BY created_at, id"
                           (%sql-side-effect-select) where)
                   (nreverse params))))))))

(defmethod unresolved-side-effects ((service sql-reconciliation-service))
  (remove-if-not (lambda (record)
                   (member (side-effect-record-status record)
                           '(:intent :indeterminate) :test #'eq))
                 (side-effect-records service)))
