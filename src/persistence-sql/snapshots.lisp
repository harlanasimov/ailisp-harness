(in-package #:ailh-persistence-sql)

;;; SQL checkpoint payload/metadata store

(defclass sql-checkpoint-store (sql-store checkpoint-store)
  ()
  (:documentation "SQL-backed checkpoint payload and metadata store."))

(defun make-sql-checkpoint-store (backend)
  "Create a SQL checkpoint store over BACKEND."
  (check-type backend sql-backend)
  (make-instance 'sql-checkpoint-store :backend backend))

(defun %checkpoint-from-plist (data)
  (unless (%proper-plist-p data)
    (error 'checkpoint-invalid :reason "Stored checkpoint data must be a property list."))
  (make-agent-checkpoint
   :id (getf data :id)
   :run-id (getf data :run-id)
   :owner-type (getf data :owner-type :agent-run)
   :sequence-no (getf data :sequence-no)
   :event-position (getf data :event-position 0)
   :aggregate-version (getf data :aggregate-version 1)
   :definition-snapshot-id (getf data :definition-snapshot-id)
   :runtime-version (getf data :runtime-version "1.0")
   :schema-version (getf data :schema-version +checkpoint-schema-version+)
   :payload-reference (getf data :payload-reference)
   :payload-hash (getf data :payload-hash)
   :payload (getf data :payload)
   :status (getf data :status :active)
   :reason (getf data :reason)
   :invalidated-reason (getf data :invalidated-reason)
   :created-at (getf data :created-at)))

(defun %sql-checkpoint-metadata-row (backend checkpoint-id)
  (first (%raw-query backend
                     "SELECT data FROM ailh_checkpoint_metadata WHERE id = ? LIMIT 1"
                     (list (%sql-encode-value checkpoint-id)))))

(defun %sql-checkpoint-payload-row (backend checkpoint-id)
  (first (%raw-query backend
                     "SELECT hash, payload FROM ailh_checkpoint_payloads WHERE checkpoint_id = ? LIMIT 1"
                     (list (%sql-encode-value checkpoint-id)))))

(defun %sql-load-checkpoint-metadata (backend checkpoint-id)
  (let ((row (%sql-checkpoint-metadata-row backend checkpoint-id)))
    (unless row
      (error 'checkpoint-invalid
             :reason (format nil "Unknown checkpoint ~S." checkpoint-id)))
    (%checkpoint-from-plist (%sql-decode-value (first row)))))

(defun %sql-checkpoint-payload-hash-check (checkpoint actual-hash)
  (unless (string= actual-hash (checkpoint-payload-hash checkpoint))
    (error 'checkpoint-invalid
           :reason (format nil "Checkpoint ~S payload hash mismatch (stored ~A, actual ~A)."
                           (checkpoint-id checkpoint)
                           (checkpoint-payload-hash checkpoint) actual-hash)))
  t)

(defmethod store-checkpoint-payload ((store sql-checkpoint-store)
                                     checkpoint-id payload &key metadata)
  (unless (or (%non-empty-string-p checkpoint-id) (and (symbolp checkpoint-id) checkpoint-id))
    (error 'checkpoint-invalid :reason "Checkpoint id must be a non-empty id."))
  (when (and metadata (not (%proper-plist-p metadata)))
    (error 'checkpoint-invalid
           :reason "Checkpoint payload metadata must be NIL or a property list."))
  (let ((backend (sql-store-backend store))
        (hash (persistence-digest payload)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((existing (%sql-checkpoint-payload-row backend checkpoint-id)))
         (if existing
             (%raw-execute
              backend
              "UPDATE ailh_checkpoint_payloads SET hash = ?, payload = ?, metadata = ? WHERE checkpoint_id = ?"
              (list hash (%sql-encode-value payload) (%sql-encode-value metadata)
                    (%sql-encode-value checkpoint-id)))
             (%raw-execute
              backend
              "INSERT INTO ailh_checkpoint_payloads (checkpoint_id, hash, payload, metadata) VALUES (?, ?, ?, ?)"
              (list (%sql-encode-value checkpoint-id)
                    hash (%sql-encode-value payload) (%sql-encode-value metadata))))
         hash)))))

(defmethod store-checkpoint-metadata ((store sql-checkpoint-store) checkpoint)
  (check-type checkpoint agent-checkpoint)
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let* ((checkpoint-id (checkpoint-id checkpoint))
              (payload-row (%sql-checkpoint-payload-row backend checkpoint-id)))
         (unless payload-row
           (error 'checkpoint-invalid
                  :reason (format nil "No stored payload for checkpoint ~S." checkpoint-id)))
         (let* ((stored-hash (first payload-row))
                (stored-payload (%sql-decode-value (second payload-row))))
           (unless (string= stored-hash (persistence-digest stored-payload))
             (error 'checkpoint-invalid
                    :reason (format nil "Stored checkpoint payload ~S failed hash verification."
                                    checkpoint-id)))
           (%sql-checkpoint-payload-hash-check checkpoint stored-hash))
         (prepare-checkpoint-metadata-for-storage checkpoint)
         (let ((existing (%sql-checkpoint-metadata-row backend checkpoint-id)))
           (if existing
               (%raw-execute
                backend
                "UPDATE ailh_checkpoint_metadata SET owner_id = ?, sequence_no = ?, status = ?, created_at = ?, data = ? WHERE id = ?"
                (list (%sql-encode-value (checkpoint-run-id checkpoint))
                      (checkpoint-sequence-no checkpoint)
                      (%sql-encode-value (checkpoint-status checkpoint))
                      (checkpoint-created-at checkpoint)
                      (%sql-encode-value (checkpoint-data checkpoint))
                      (%sql-encode-value checkpoint-id)))
               (%raw-execute
                backend
                "INSERT INTO ailh_checkpoint_metadata (id, owner_id, sequence_no, status, created_at, data) VALUES (?, ?, ?, ?, ?, ?)"
                (list (%sql-encode-value checkpoint-id)
                      (%sql-encode-value (checkpoint-run-id checkpoint))
                      (checkpoint-sequence-no checkpoint)
                      (%sql-encode-value (checkpoint-status checkpoint))
                      (checkpoint-created-at checkpoint)
                      (%sql-encode-value (checkpoint-data checkpoint)))))
           checkpoint))))))

(defmethod load-checkpoint-metadata ((store sql-checkpoint-store) checkpoint-id)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (%sql-load-checkpoint-metadata backend checkpoint-id))))

(defun %sql-load-checkpoint-payload (backend checkpoint-id)
  (let ((payload-row (%sql-checkpoint-payload-row backend checkpoint-id)))
    (unless payload-row
      (error 'checkpoint-invalid
             :reason (format nil "No stored payload for checkpoint ~S." checkpoint-id)))
    (let* ((hash (first payload-row))
           (payload (%sql-decode-value (second payload-row))))
      (unless (string= hash (persistence-digest payload))
        (error 'checkpoint-invalid
               :reason (format nil "Stored checkpoint payload ~S failed hash verification."
                               checkpoint-id)))
      (when (%sql-checkpoint-metadata-row backend checkpoint-id)
        (%sql-checkpoint-payload-hash-check
         (%sql-load-checkpoint-metadata backend checkpoint-id)
         hash))
      payload)))

(defmethod load-checkpoint-payload ((store sql-checkpoint-store) checkpoint-id)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (copy-tree (%sql-load-checkpoint-payload backend checkpoint-id)))))

(defmethod list-checkpoint-metadata ((store sql-checkpoint-store) owner-id &key limit)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (let* ((sql (format nil "SELECT data FROM ailh_checkpoint_metadata WHERE owner_id = ? ORDER BY sequence_no, id~@[ LIMIT ~D~]"
                          limit))
             (rows (%raw-query backend sql
                               (list (%sql-encode-value owner-id)))))
        (mapcar (lambda (row)
                  (%checkpoint-from-plist (%sql-decode-value (first row))))
                rows)))))

(defmethod verify-checkpoint-integrity ((store sql-checkpoint-store) checkpoint-id)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (let ((checkpoint (%sql-load-checkpoint-metadata backend checkpoint-id)))
        (when (> (checkpoint-schema-version checkpoint) +checkpoint-schema-version+)
          (error 'checkpoint-incompatible
                 :reason (format nil "Checkpoint ~S schema version ~D is newer than supported ~D."
                                 checkpoint-id (checkpoint-schema-version checkpoint)
                                 +checkpoint-schema-version+)))
        (unless (eq (checkpoint-status checkpoint) :active)
          (error 'checkpoint-invalid
                 :reason (format nil "Checkpoint ~S is not active (status ~S)."
                                 checkpoint-id (checkpoint-status checkpoint))))
        (%sql-load-checkpoint-payload backend checkpoint-id)
        t))))

(defmethod mark-checkpoint-invalid ((store sql-checkpoint-store) checkpoint-id reason)
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((checkpoint (%sql-load-checkpoint-metadata backend checkpoint-id)))
         (let ((updated (make-agent-checkpoint
                         :id (checkpoint-id checkpoint)
                         :run-id (checkpoint-run-id checkpoint)
                         :owner-type (checkpoint-owner-type checkpoint)
                         :sequence-no (checkpoint-sequence-no checkpoint)
                         :event-position (checkpoint-event-position checkpoint)
                         :aggregate-version (checkpoint-aggregate-version checkpoint)
                         :definition-snapshot-id (checkpoint-definition-snapshot-id checkpoint)
                         :runtime-version (checkpoint-runtime-version checkpoint)
                         :schema-version (checkpoint-schema-version checkpoint)
                         :payload-reference (checkpoint-payload-reference checkpoint)
                         :payload-hash (checkpoint-payload-hash checkpoint)
                         :status :invalidated
                         :reason (checkpoint-reason checkpoint)
                         :invalidated-reason reason
                         :created-at (checkpoint-created-at checkpoint))))
           (%raw-execute
            backend
            "UPDATE ailh_checkpoint_metadata SET status = ?, data = ? WHERE id = ?"
            (list (%sql-encode-value :invalidated)
                  (%sql-encode-value (checkpoint-data updated))
                  (%sql-encode-value checkpoint-id)))
           updated))))))

(defmethod delete-expired-checkpoints ((store sql-checkpoint-store) &key before)
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let ((count 0))
         (dolist (row (%raw-query backend
                                  "SELECT id, data FROM ailh_checkpoint_metadata ORDER BY id"
                                  nil))
           (let* ((encoded-id (first row))
                  (checkpoint (%checkpoint-from-plist (%sql-decode-value (second row)))))
             (when (or (eq (checkpoint-status checkpoint) :expired)
                       (and before
                            (checkpoint-created-at checkpoint)
                            (< (checkpoint-created-at checkpoint) before)))
               (incf count)
               (%raw-execute backend
                             "DELETE FROM ailh_checkpoint_metadata WHERE id = ?"
                             (list encoded-id))
               (%raw-execute backend
                             "DELETE FROM ailh_checkpoint_payloads WHERE checkpoint_id = ?"
                             (list encoded-id)))))
         count)))))

;;; SQL definition snapshot store

(defclass sql-definition-snapshot-store (sql-store definition-snapshot-store)
  ()
  (:documentation "SQL-backed immutable definition snapshot store."))

(defun make-sql-definition-snapshot-store (backend)
  "Create a SQL definition snapshot store over BACKEND."
  (check-type backend sql-backend)
  (make-instance 'sql-definition-snapshot-store :backend backend))

(defun %snapshot-from-plist (data)
  (unless (%proper-plist-p data)
    (error 'invalid-persistent-entity
           :reason "Stored definition snapshot data must be a property list."))
  (make-definition-snapshot
   :id (getf data :id)
   :definition-id (getf data :definition-id)
   :definition-version (getf data :definition-version)
   :content-hash (getf data :content-hash)
   :schema-version (getf data :schema-version 1)
   :source-reference (getf data :source-reference)
   :normalized-content (getf data :normalized-content)
   :dependencies (getf data :dependencies)
   :created-at (getf data :created-at)))

(defun %sql-snapshot->snapshot (definition)
  (cond
    ((typep definition 'definition-snapshot) definition)
    ((%proper-plist-p definition)
     (make-definition-snapshot
      :id (getf definition :id)
      :definition-id (or (getf definition :definition-id) (getf definition :id))
      :definition-version (getf definition :definition-version)
      :content-hash (getf definition :content-hash)
      :schema-version (getf definition :schema-version 1)
      :source-reference (getf definition :source-reference)
      :normalized-content (getf definition :normalized-content)
      :dependencies (getf definition :dependencies)
      :created-at (getf definition :created-at)))
    (t (error 'invalid-persistent-entity
              :reason "Definition snapshot input must be a snapshot or property list."))))

(defun %sql-verify-snapshot (snapshot)
  (check-type snapshot definition-snapshot)
  (when (> (snapshot-schema-version snapshot) 1)
    (error 'invalid-persistent-entity
           :reason (format nil "Definition snapshot schema version ~D is unsupported."
                           (snapshot-schema-version snapshot))))
  (let ((actual (persistence-digest (snapshot-normalized-content snapshot))))
    (unless (string= actual (snapshot-content-hash snapshot))
      (error 'invalid-persistent-entity
             :reason (format nil "Definition snapshot ~S content hash mismatch."
                             (snapshot-id snapshot)))))
  snapshot)

(defun %sql-snapshot-row (backend where-sql params)
  (first (%raw-query backend where-sql params)))

(defun %sql-row->snapshot (row)
  (when row
    (%snapshot-from-plist (%sql-decode-value (first row)))))

(defmethod create-definition-snapshot ((store sql-definition-snapshot-store) definition)
  (let ((backend (sql-store-backend store)))
    (call-with-sql-transaction
     backend
     (lambda ()
       (let* ((snapshot (%sql-snapshot->snapshot definition))
              (existing-version
                (%sql-row->snapshot
                 (%sql-snapshot-row
                  backend
                  "SELECT data FROM ailh_definition_snapshots WHERE definition_id = ? AND definition_version = ? LIMIT 1"
                  (list (%sql-encode-value (snapshot-definition-id snapshot))
                        (%sql-encode-value (snapshot-definition-version snapshot))))))
              (existing-id
                (%sql-row->snapshot
                 (%sql-snapshot-row
                  backend
                  "SELECT data FROM ailh_definition_snapshots WHERE id = ? LIMIT 1"
                  (list (%sql-encode-value (snapshot-id snapshot)))))))
         (when existing-version
           (if (string= (snapshot-content-hash existing-version)
                        (snapshot-content-hash snapshot))
               (return-from create-definition-snapshot existing-version)
               (error 'definition-snapshot-conflict
                      :definition-id (snapshot-definition-id snapshot)
                      :definition-version (snapshot-definition-version snapshot))))
         (when (and existing-id
                    (not (string= (snapshot-content-hash existing-id)
                                  (snapshot-content-hash snapshot))))
           (error 'definition-snapshot-conflict
                  :definition-id (snapshot-definition-id snapshot)
                  :definition-version (snapshot-definition-version snapshot)))
         (%sql-verify-snapshot snapshot)
         (unless (snapshot-created-at snapshot)
           (setf (snapshot-created-at snapshot) (persistence-now)))
         (%raw-execute
          backend
          "INSERT INTO ailh_definition_snapshots (id, definition_id, definition_version, content_hash, data) VALUES (?, ?, ?, ?, ?)"
          (list (%sql-encode-value (snapshot-id snapshot))
                (%sql-encode-value (snapshot-definition-id snapshot))
                (%sql-encode-value (snapshot-definition-version snapshot))
                (snapshot-content-hash snapshot)
                (%sql-encode-value (snapshot-data snapshot))))
         snapshot)))))

(defmethod load-definition-snapshot ((store sql-definition-snapshot-store) snapshot-id)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (or (%sql-row->snapshot
           (%sql-snapshot-row backend
                              "SELECT data FROM ailh_definition_snapshots WHERE id = ? LIMIT 1"
                              (list (%sql-encode-value snapshot-id))))
          (error 'definition-snapshot-missing
                 :reason (format nil "Unknown definition snapshot ~S." snapshot-id))))))

(defmethod find-definition-snapshot ((store sql-definition-snapshot-store)
                                     definition-id version)
  (let ((backend (sql-store-backend store)))
    (with-sql-lock (backend)
      (values
       (%sql-row->snapshot
        (%sql-snapshot-row
         backend
         "SELECT data FROM ailh_definition_snapshots WHERE definition_id = ? AND definition_version = ? LIMIT 1"
         (list (%sql-encode-value definition-id)
               (%sql-encode-value version))))))))

(defmethod verify-definition-snapshot ((store sql-definition-snapshot-store) snapshot)
  (declare (ignore store))
  (%sql-verify-snapshot snapshot))

(defmethod resolve-definition-dependencies ((store sql-definition-snapshot-store) snapshot)
  (let ((dependencies (snapshot-dependencies snapshot)))
    (dolist (dependency dependencies)
      (when (and (%proper-plist-p dependency) (getf dependency :snapshot-id))
        (load-definition-snapshot store (getf dependency :snapshot-id))))
    (copy-tree dependencies)))
