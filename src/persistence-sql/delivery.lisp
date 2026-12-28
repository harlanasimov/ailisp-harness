(in-package #:ailh-persistence-sql)

;;; SQL transactional outbox

(defclass sql-outbox-store (sql-store outbox-store)
  ()
  (:documentation "SQL-backed transactional outbox store."))

(defun make-sql-outbox-store (backend)
  "Create a SQL outbox store over BACKEND."
  (check-type backend sql-backend)
  (make-instance 'sql-outbox-store :backend backend))

(defun %sql-outbox-from-row (row)
  (destructuring-bind (id event-id destination status attempts next-attempt-at
                       locked-by locked-until created-at published-at last-error)
      row
    (make-instance 'outbox-record
                   :id (%sql-decode-value id)
                   :event-id (%sql-decode-value event-id)
                   :destination (%sql-decode-value destination)
                   :status (%sql-decode-value status)
                   :attempts (%sql-int attempts)
                   :next-attempt-at (%sql-real next-attempt-at)
                   :locked-by (%sql-decode-value locked-by)
                   :locked-until (%sql-real locked-until)
                   :created-at (%sql-real created-at)
                   :published-at (%sql-real published-at)
                   :last-error last-error)))

(defun %sql-outbox-select ()
  "SELECT id, event_id, destination, status, attempts, next_attempt_at, locked_by, locked_until, created_at, published_at, last_error FROM ailh_outbox")

(defun %sql-outbox-row-by-id (backend id)
  (first (%raw-query backend
                     (format nil "~A WHERE id = ? LIMIT 1" (%sql-outbox-select))
                     (list (%sql-encode-value id)))))

(defun %sql-save-outbox (backend record existing-p)
  (let ((values (list (%sql-encode-value (outbox-record-event-id record))
                      (%sql-encode-value (outbox-record-destination record))
                      (%sql-encode-value (outbox-record-status record))
                      (outbox-record-attempts record)
                      (outbox-record-next-attempt-at record)
                      (%sql-encode-value (outbox-record-locked-by record))
                      (outbox-record-locked-until record)
                      (outbox-record-created-at record)
                      (outbox-record-published-at record)
                      (outbox-record-last-error record))))
    (if existing-p
        (%raw-execute
         backend
         "UPDATE ailh_outbox SET event_id = ?, destination = ?, status = ?, attempts = ?, next_attempt_at = ?, locked_by = ?, locked_until = ?, created_at = ?, published_at = ?, last_error = ? WHERE id = ?"
         (append values (list (%sql-encode-value (outbox-record-id record)))))
        (%raw-execute
         backend
         "INSERT INTO ailh_outbox (event_id, destination, status, attempts, next_attempt_at, locked_by, locked_until, created_at, published_at, last_error, id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
         (append values (list (%sql-encode-value (outbox-record-id record))))))))

(defun %outbox-input-event-id (event)
  (cond
    ((typep event 'persistent-event) (persistent-event-id event))
    ((or (%non-empty-string-p event) (and (symbolp event) event)) event)
    (t (error 'outbox-error
              :reason "Outbox event must be a persistent event or valid id."))))

(defun %sql-valid-destination-p (destination)
  (or (%non-empty-string-p destination)
      (and (symbolp destination) destination)))

(defmethod enqueue-outbox ((outbox sql-outbox-store) event destination)
  (let* ((event-id (%outbox-input-event-id event))
         (backend (sql-store-backend outbox)))
    (unless (%sql-valid-destination-p destination)
      (error 'outbox-error
             :reason "Outbox destination must be a non-empty string or symbol."))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((existing (first (%raw-query
                               backend
                               (format nil "~A WHERE event_id = ? AND destination = ? LIMIT 1"
                                       (%sql-outbox-select))
                               (list (%sql-encode-value event-id)
                                     (%sql-encode-value destination))))))
         (when existing
           (return-from enqueue-outbox (%sql-outbox-from-row existing)))
         (let* ((now (persistence-now))
                (record (make-instance 'outbox-record
                                       :id (format nil "outbox-~A" (gensym "O-"))
                                       :event-id event-id
                                       :destination destination
                                       :status :pending
                                       :attempts 0
                                       :next-attempt-at now
                                       :created-at now)))
           (%sql-save-outbox backend record nil)
           record))))))

(defmethod outbox-pending ((outbox sql-outbox-store) &key limit (now (persistence-now)) destination)
  (let ((backend (sql-store-backend outbox)))
    (with-sql-lock (backend)
      (let* ((sql (format nil "~A WHERE status = ? AND (next_attempt_at IS NULL OR next_attempt_at <= ?) AND (locked_by IS NULL OR locked_until IS NULL OR locked_until <= ?)~A ORDER BY created_at, id~@[ LIMIT ~D~]"
                          (%sql-outbox-select)
                          (if destination " AND destination = ?" "")
                          limit))
             (rows (%raw-query backend sql
                               (append (list (%sql-encode-value :pending) now now)
                                       (when destination
                                         (list (%sql-encode-value destination)))))))
        (mapcar #'%sql-outbox-from-row rows)))))

(defmethod claim-outbox ((outbox sql-outbox-store) worker-id
                        &key limit (now (persistence-now)) (lease-seconds 30) destination)
  (unless (or (%non-empty-string-p worker-id) (and (symbolp worker-id) worker-id))
    (error 'outbox-error :reason "Outbox worker id must be a valid id."))
  (unless (and (realp lease-seconds) (plusp lease-seconds))
    (error 'outbox-error :reason "Outbox claim lease-seconds must be positive."))
  (let ((backend (sql-store-backend outbox)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((claimed (outbox-pending outbox :limit limit :now now :destination destination)))
         (dolist (record claimed)
           (let ((until (+ now lease-seconds)))
             (setf (outbox-record-locked-by record) worker-id
                   (outbox-record-locked-until record) until)
             (%raw-execute backend
                           "UPDATE ailh_outbox SET locked_by = ?, locked_until = ? WHERE id = ?"
                           (list (%sql-encode-value worker-id)
                                 until
                                 (%sql-encode-value (outbox-record-id record))))))
         claimed)))))

(defun %sql-find-outbox (outbox record-id)
  (let ((row (%sql-outbox-row-by-id (sql-store-backend outbox) record-id)))
    (or (and row (%sql-outbox-from-row row))
        (error 'outbox-error
               :reason (format nil "Unknown outbox record ~S." record-id)))))

(defmethod mark-outbox-published ((outbox sql-outbox-store) record-id
                                  &key (now (persistence-now)))
  (let ((backend (sql-store-backend outbox)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((record (%sql-find-outbox outbox record-id)))
         (setf (outbox-record-status record) :published
               (outbox-record-published-at record) now
               (outbox-record-locked-by record) nil
               (outbox-record-locked-until record) nil
               (outbox-record-last-error record) nil)
         (%sql-save-outbox backend record t)
         record)))))

(defmethod mark-outbox-failed ((outbox sql-outbox-store) record-id
                               &key error (now (persistence-now)) max-attempts (backoff 0))
  (let ((backend (sql-store-backend outbox)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((record (%sql-find-outbox outbox record-id)))
         (incf (outbox-record-attempts record))
         (setf (outbox-record-last-error record) (and error (princ-to-string error))
               (outbox-record-locked-by record) nil
               (outbox-record-locked-until record) nil)
         (if (and max-attempts (>= (outbox-record-attempts record) max-attempts))
             (setf (outbox-record-status record) :dead-letter)
             (setf (outbox-record-status record) :pending
                   (outbox-record-next-attempt-at record) (+ now (or backoff 0))))
         (%sql-save-outbox backend record t)
         record)))))

(defmethod outbox-records ((outbox sql-outbox-store) &key status destination)
  (let ((backend (sql-store-backend outbox)))
    (with-sql-lock (backend)
      (let ((clauses '())
            (params '()))
        (when status
          (push "status = ?" clauses)
          (push (%sql-encode-value status) params))
        (when destination
          (push "destination = ?" clauses)
          (push (%sql-encode-value destination) params))
        (let ((where (if clauses
                         (format nil " WHERE ~{~A~^ AND ~}" (nreverse clauses))
                         "")))
          (mapcar #'%sql-outbox-from-row
                  (%raw-query
                   backend
                   (format nil "~A~A ORDER BY created_at, id" (%sql-outbox-select) where)
                   (nreverse params))))))))

(defmethod outbox-count ((outbox sql-outbox-store))
  (let ((backend (sql-store-backend outbox)))
    (with-sql-lock (backend)
      (%sql-int (first (first (%raw-query backend "SELECT COUNT(*) FROM ailh_outbox" nil))) 0))))

;;; SQL transactional inbox

(defclass sql-inbox-store (sql-store inbox-store)
  ()
  (:documentation "SQL-backed inbox deduplication store."))

(defun make-sql-inbox-store (backend)
  "Create a SQL inbox store over BACKEND."
  (check-type backend sql-backend)
  (make-instance 'sql-inbox-store :backend backend))

(defun %sql-inbox-from-row (row)
  (destructuring-bind (consumer event-id status received-at processed-at error) row
    (make-instance 'inbox-record
                   :consumer (%sql-decode-value consumer)
                   :event-id (%sql-decode-value event-id)
                   :status (%sql-decode-value status)
                   :received-at (%sql-real received-at)
                   :processed-at (%sql-real processed-at)
                   :error error)))

(defun %sql-inbox-select ()
  "SELECT consumer, event_id, status, received_at, processed_at, error_message FROM ailh_inbox")

(defun %sql-find-inbox-row (backend consumer event-id)
  (first (%raw-query
          backend
          (format nil "~A WHERE consumer = ? AND event_id = ? LIMIT 1" (%sql-inbox-select))
          (list (%sql-encode-value consumer)
                (%sql-encode-value event-id)))))

(defun %sql-save-inbox (backend record existing-p)
  (let ((values (list (%sql-encode-value (inbox-record-consumer record))
                      (%sql-encode-value (inbox-record-event-id record))
                      (%sql-encode-value (inbox-record-status record))
                      (inbox-record-received-at record)
                      (inbox-record-processed-at record)
                      (inbox-record-error record))))
    (if existing-p
        (%raw-execute
         backend
         "UPDATE ailh_inbox SET status = ?, received_at = ?, processed_at = ?, error_message = ? WHERE consumer = ? AND event_id = ?"
         (list (%sql-encode-value (inbox-record-status record))
               (inbox-record-received-at record)
               (inbox-record-processed-at record)
               (inbox-record-error record)
               (%sql-encode-value (inbox-record-consumer record))
               (%sql-encode-value (inbox-record-event-id record))))
        (%raw-execute
         backend
         "INSERT INTO ailh_inbox (consumer, event_id, status, received_at, processed_at, error_message) VALUES (?, ?, ?, ?, ?, ?)"
         values))))

(defmethod find-inbox-record ((inbox sql-inbox-store) consumer event-id)
  (let ((backend (sql-store-backend inbox)))
    (with-sql-lock (backend)
      (let ((row (%sql-find-inbox-row backend consumer event-id)))
        (when row (%sql-inbox-from-row row))))))

(defmethod inbox-receive ((inbox sql-inbox-store) consumer event-id
                          &key (now (persistence-now)))
  (let ((backend (sql-store-backend inbox)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((existing (%sql-find-inbox-row backend consumer event-id)))
         (if existing
             (values (%sql-inbox-from-row existing) nil)
             (let ((record (make-instance 'inbox-record
                                          :consumer consumer
                                          :event-id event-id
                                          :status :received
                                          :received-at now)))
               (%sql-save-inbox backend record nil)
               (values record t))))))))

(defun %sql-find-inbox-or-error (inbox consumer event-id)
  (or (find-inbox-record inbox consumer event-id)
      (error 'inbox-error
             :reason (format nil "No inbox record for consumer ~S event ~S."
                             consumer event-id))))

(defmethod inbox-mark-processed ((inbox sql-inbox-store) consumer event-id
                                 &key (now (persistence-now)))
  (let ((backend (sql-store-backend inbox)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((record (%sql-find-inbox-or-error inbox consumer event-id)))
         (setf (inbox-record-status record) :processed
               (inbox-record-processed-at record) now
               (inbox-record-error record) nil)
         (%sql-save-inbox backend record t)
         record)))))

(defmethod inbox-mark-failed ((inbox sql-inbox-store) consumer event-id
                              &key error (now (persistence-now)))
  (let ((backend (sql-store-backend inbox)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((record (%sql-find-inbox-or-error inbox consumer event-id)))
         (setf (inbox-record-status record) :failed
               (inbox-record-processed-at record) now
               (inbox-record-error record) (and error (princ-to-string error)))
         (%sql-save-inbox backend record t)
         record)))))

(defmethod inbox-records ((inbox sql-inbox-store) &key consumer status)
  (let ((backend (sql-store-backend inbox)))
    (with-sql-lock (backend)
      (let ((clauses '())
            (params '()))
        (when consumer
          (push "consumer = ?" clauses)
          (push (%sql-encode-value consumer) params))
        (when status
          (push "status = ?" clauses)
          (push (%sql-encode-value status) params))
        (let ((where (if clauses
                         (format nil " WHERE ~{~A~^ AND ~}" (nreverse clauses))
                         "")))
          (mapcar #'%sql-inbox-from-row
                  (%raw-query
                   backend
                   (format nil "~A~A ORDER BY received_at, consumer, event_id"
                           (%sql-inbox-select) where)
                   (nreverse params))))))))

;;; SQL idempotency store

(defclass sql-idempotency-store (sql-store idempotency-store)
  ()
  (:documentation "SQL-backed idempotency record store."))

(defun make-sql-idempotency-store (backend)
  "Create a SQL idempotency store over BACKEND."
  (check-type backend sql-backend)
  (make-instance 'sql-idempotency-store :backend backend))

(defun %sql-idempotency-from-row (row)
  (destructuring-bind (scope scope-key request-hash status result result-ref created-at expires-at) row
    (make-instance 'idempotency-record
                   :scope (%sql-decode-value scope)
                   :key (%sql-decode-value scope-key)
                   :request-hash (%sql-decode-value request-hash)
                   :status (%sql-decode-value status)
                   :result (%sql-decode-value result)
                   :result-ref (%sql-decode-value result-ref)
                   :created-at (%sql-real created-at)
                   :expires-at (%sql-real expires-at))))

(defun %sql-idempotency-select ()
  "SELECT scope, scope_key, request_hash, status, result, result_ref, created_at, expires_at FROM ailh_idempotency")

(defun %sql-idempotency-row (backend scope key)
  (first (%raw-query
          backend
          (format nil "~A WHERE scope = ? AND scope_key = ? LIMIT 1" (%sql-idempotency-select))
          (list (%sql-encode-value scope)
                (%sql-encode-value key)))))

(defmethod idempotency-lookup ((store sql-idempotency-store) scope key)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (let ((row (%sql-idempotency-row backend scope key)))
        (when row (%sql-idempotency-from-row row))))))

(defun %sql-save-idempotency (backend record existing-p)
  (let ((values (list (%sql-encode-value (idempotency-record-scope record))
                      (%sql-encode-value (idempotency-record-key record))
                      (%sql-encode-value (idempotency-record-request-hash record))
                      (%sql-encode-value (idempotency-record-status record))
                      (%sql-encode-value (idempotency-record-result record))
                      (%sql-encode-value (idempotency-record-result-ref record))
                      (idempotency-record-created-at record)
                      (idempotency-record-expires-at record))))
    (if existing-p
        (%raw-execute
         backend
         "UPDATE ailh_idempotency SET request_hash = ?, status = ?, result = ?, result_ref = ?, created_at = ?, expires_at = ? WHERE scope = ? AND scope_key = ?"
         (list (%sql-encode-value (idempotency-record-request-hash record))
               (%sql-encode-value (idempotency-record-status record))
               (%sql-encode-value (idempotency-record-result record))
               (%sql-encode-value (idempotency-record-result-ref record))
               (idempotency-record-created-at record)
               (idempotency-record-expires-at record)
               (%sql-encode-value (idempotency-record-scope record))
               (%sql-encode-value (idempotency-record-key record))))
        (%raw-execute
         backend
         "INSERT INTO ailh_idempotency (scope, scope_key, request_hash, status, result, result_ref, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
         values))))

(defmethod idempotency-begin ((store sql-idempotency-store) scope key request-hash
                              &key result result-ref (status :running)
                                (now (persistence-now)) expires-at)
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let* ((row (%sql-idempotency-row backend scope key))
              (existing (and row (%sql-idempotency-from-row row))))
         (when (and existing
                    (idempotency-record-expires-at existing)
                    (>= now (idempotency-record-expires-at existing)))
           (%raw-execute backend
                         "DELETE FROM ailh_idempotency WHERE scope = ? AND scope_key = ?"
                         (list (%sql-encode-value scope) (%sql-encode-value key)))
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
           (%sql-save-idempotency backend record nil)
           (values record t)))))))

(defun %sql-find-idempotency (store scope key)
  (or (idempotency-lookup store scope key)
      (error 'invalid-persistence-config
             :reason (format nil "No idempotency record for ~S/~S." scope key))))

(defmethod idempotency-complete ((store sql-idempotency-store) scope key result
                                 &key result-ref (now (persistence-now)))
  (declare (ignore now))
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((record (%sql-find-idempotency store scope key)))
         (setf (idempotency-record-status record) :completed
               (idempotency-record-result record) result
               (idempotency-record-result-ref record) result-ref)
         (%sql-save-idempotency backend record t)
         record)))))

(defmethod idempotency-fail ((store sql-idempotency-store) scope key
                             &key reason (status :failed) (now (persistence-now)))
  (declare (ignore now))
  (when (eq status :completed)
    (error 'invalid-persistence-config
           :reason "idempotency-fail cannot mark a record completed."))
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((record (%sql-find-idempotency store scope key)))
         (setf (idempotency-record-status record) status)
         (when reason
           (setf (idempotency-record-result-ref record) (princ-to-string reason)))
         (%sql-save-idempotency backend record t)
         record)))))

(defmethod idempotency-records ((store sql-idempotency-store) &key scope status)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (let ((clauses '())
            (params '()))
        (when scope
          (push "scope = ?" clauses)
          (push (%sql-encode-value scope) params))
        (when status
          (push "status = ?" clauses)
          (push (%sql-encode-value status) params))
        (let ((where (if clauses
                         (format nil " WHERE ~{~A~^ AND ~}" (nreverse clauses))
                         "")))
          (mapcar #'%sql-idempotency-from-row
                  (%raw-query
                   backend
                   (format nil "~A~A ORDER BY created_at, scope, scope_key"
                           (%sql-idempotency-select) where)
                   (nreverse params))))))))
