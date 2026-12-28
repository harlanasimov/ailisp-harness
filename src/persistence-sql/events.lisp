(in-package #:ailh-persistence-sql)

;;; SQL append-only event store

(defclass sql-event-store (sql-store event-store)
  ()
  (:documentation "SQL-backed append-only event store with per-aggregate sequences and idempotency dedup."))

(defun make-sql-event-store (backend)
  "Create a SQL event store over BACKEND."
  (check-type backend sql-backend)
  (make-instance 'sql-event-store :backend backend))

(defun %event-row->event (row)
  (destructuring-bind (data &rest ignored) row
    (declare (ignore ignored))
    (persistent-event-from-data (%sql-decode-value data))))

(defun %sql-event-select ()
  "SELECT data FROM ailh_events")

(defun %sql-fetch-event-by-id (backend event-id)
  (first (%raw-query backend
                     "SELECT data FROM ailh_events WHERE event_id = ? LIMIT 1"
                     (list (%sql-encode-value event-id)))))

(defun %sql-fetch-event-by-idempotency (backend event aggregate-type aggregate-id)
  (let ((key (persistent-event-idempotency-key event)))
    (when key
      (first (%raw-query backend
                         "SELECT data FROM ailh_events WHERE aggregate_type = ? AND aggregate_id = ? AND idempotency_key = ? LIMIT 1"
                         (list (%sql-encode-value aggregate-type)
                               (%sql-encode-value aggregate-id)
                               (%sql-encode-value key)))))))

(defmethod append-event ((store sql-event-store) event &key expected-sequence)
  (check-type event persistent-event)
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let* ((event-id (persistent-event-id event))
              (existing (or (%sql-fetch-event-by-id backend event-id)
                            (%sql-fetch-event-by-idempotency
                             backend event
                             (persistent-event-aggregate-type event)
                             (persistent-event-aggregate-id event)))))
         (when existing
           (return-from append-event (%event-row->event existing)))
         (let* ((aggregate-type (persistent-event-aggregate-type event))
                (aggregate-id (persistent-event-aggregate-id event))
                (position-row (first (%raw-query
                                      backend
                                      "SELECT COALESCE(MAX(sequence_no), 0) FROM ailh_events WHERE aggregate_type = ? AND aggregate_id = ?"
                                      (list (%sql-encode-value aggregate-type)
                                            (%sql-encode-value aggregate-id)))))
                (next (1+ (%sql-int (first position-row) 0)))
                (supplied (persistent-event-sequence event)))
           (when (and expected-sequence (not (eql expected-sequence next)))
             (error 'event-sequence-conflict
                    :reason (format nil "Expected next sequence ~S for aggregate ~S/~S, actual next is ~D."
                                    expected-sequence aggregate-type aggregate-id next)))
           (when (and supplied (not (eql supplied next)))
             (error 'event-sequence-conflict
                    :reason (format nil "Event supplied sequence ~S but next aggregate sequence is ~D."
                                    supplied next)))
           (setf (persistent-event-sequence event) next)
           (unless (persistent-event-created-at event)
             (setf (persistent-event-created-at event) (persistence-now)))
           (let ((data (persistent-event-data event)))
             (handler-case
                 (%raw-execute
                  backend
                  "INSERT INTO ailh_events (event_id, aggregate_type, aggregate_id, sequence_no, event_type, schema_version, idempotency_key, run_id, task_id, created_at, data) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
                  (list (%sql-encode-value event-id)
                        (%sql-encode-value aggregate-type)
                        (%sql-encode-value aggregate-id)
                        next
                        (%sql-encode-value (persistent-event-event-type event))
                        (persistent-event-schema-version event)
                        (%sql-encode-value (persistent-event-idempotency-key event))
                        (%sql-encode-value (persistent-event-run-id event))
                        (%sql-encode-value (persistent-event-task-id event))
                        (persistent-event-created-at event)
                        (%sql-encode-value data)))
               (sql-persistence-error (condition)
                 (let ((raced (or (%sql-fetch-event-by-id backend event-id)
                                  (%sql-fetch-event-by-idempotency
                                   backend event aggregate-type aggregate-id))))
                   (if raced
                       (return-from append-event (%event-row->event raced))
                       (error condition)))))
             event)))))))

(defmethod get-event ((store sql-event-store) event-id)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (let ((row (%sql-fetch-event-by-id backend event-id)))
        (when row (%event-row->event row))))))

(defun %sql-event-query-sql (aggregate-type aggregate-id run-id task-id event-type
                             after-sequence idempotency-key limit)
  (let ((clauses '())
        (params '()))
    (flet ((add (clause &rest values)
             (push clause clauses)
             (dolist (value values)
               (push (%sql-encode-value value) params)))
           (add-raw (clause &rest values)
             (push clause clauses)
             (dolist (value values)
               (push value params))))
      (when aggregate-type (add "aggregate_type = ?" aggregate-type))
      (when aggregate-id (add "aggregate_id = ?" aggregate-id))
      (when run-id (add "run_id = ?" run-id))
      (when task-id (add "task_id = ?" task-id))
      (when event-type (add "event_type = ?" event-type))
      (when after-sequence (add-raw "sequence_no > ?" after-sequence))
      (when idempotency-key (add "idempotency_key = ?" idempotency-key)))
    (let ((sql (format nil "SELECT data FROM ailh_events~@[ WHERE ~{~A~^ AND ~}~] ORDER BY aggregate_id, sequence_no, event_id~@[ LIMIT ~D~]"
                       (nreverse clauses)
                       limit)))
      (values sql (nreverse params)))))

(defmethod query-events ((store sql-event-store)
                         &key aggregate-type aggregate-id run-id task-id
                           event-type after-sequence limit idempotency-key)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (multiple-value-bind (sql params)
          (%sql-event-query-sql aggregate-type aggregate-id run-id task-id
                                event-type after-sequence idempotency-key limit)
        (mapcar (lambda (row) (%event-row->event row))
                (%raw-query backend sql params))))))

(defmethod get-event-position ((store sql-event-store) aggregate-type aggregate-id)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (let ((row (first (%raw-query
                         backend
                         "SELECT COALESCE(MAX(sequence_no), 0) FROM ailh_events WHERE aggregate_type = ? AND aggregate_id = ?"
                         (list (%sql-encode-value aggregate-type)
                               (%sql-encode-value aggregate-id))))))
        (%sql-int (first row) 0)))))

(defmethod replay-events ((store sql-event-store) aggregate-id
                          &key aggregate-type from-sequence limit)
  (query-events store
                :aggregate-type aggregate-type
                :aggregate-id aggregate-id
                :after-sequence (when from-sequence (1- from-sequence))
                :limit limit))

(defmethod read-event-range ((store sql-event-store) aggregate-id
                             &key aggregate-type from-sequence limit)
  (replay-events store aggregate-id
                 :aggregate-type aggregate-type
                 :from-sequence from-sequence
                 :limit limit))

(defmethod verify-event-chain ((store sql-event-store) aggregate-id
                               &key aggregate-type)
  (let ((events (replay-events store aggregate-id :aggregate-type aggregate-type))
        (expected 1)
        (seen (make-hash-table :test #'equal)))
    (dolist (event events)
      (unless (eql (persistent-event-sequence event) expected)
        (error 'event-sequence-conflict
               :reason (format nil "Aggregate ~S event ~S has sequence ~S, expected ~D."
                               aggregate-id (persistent-event-id event)
                               (persistent-event-sequence event) expected)))
      (when (nth-value 1 (gethash (persistent-event-id event) seen))
        (error 'event-sequence-conflict
               :reason (format nil "Duplicate event id ~S in aggregate ~S."
                               (persistent-event-id event) aggregate-id)))
      (setf (gethash (persistent-event-id event) seen) t)
      (incf expected))
    t))
