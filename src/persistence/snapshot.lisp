(in-package #:ailh-persistence)

;;; Checkpoint storage primitives

(defparameter +checkpoint-schema-version+ 1
  "Current supported checkpoint payload schema version.")

(defparameter +checkpoint-statuses+ '(:active :invalidated :expired))

(defclass agent-checkpoint ()
  ((id :initarg :id :reader checkpoint-id)
   (run-id :initarg :run-id :reader checkpoint-run-id)
   (owner-type :initarg :owner-type :initform :agent-run
               :reader checkpoint-owner-type)
   (sequence-no :initarg :sequence-no :reader checkpoint-sequence-no)
   (event-position :initarg :event-position :initform 0
                   :reader checkpoint-event-position)
   (aggregate-version :initarg :aggregate-version :initform 1
                      :reader checkpoint-aggregate-version)
   (definition-snapshot-id :initarg :definition-snapshot-id
                           :initform nil
                           :reader checkpoint-definition-snapshot-id)
   (runtime-version :initarg :runtime-version :initform "1.0"
                    :reader checkpoint-runtime-version)
   (schema-version :initarg :schema-version
                   :initform +checkpoint-schema-version+
                   :reader checkpoint-schema-version)
   (payload-reference :initarg :payload-reference
                      :initform nil
                      :reader checkpoint-payload-reference)
   (payload-hash :initarg :payload-hash
                 :initform nil
                 :reader checkpoint-payload-hash)
   (payload :initarg :payload
            :initform nil
            :reader checkpoint-payload)
   (status :initarg :status
           :initform :active
           :reader checkpoint-status)
   (reason :initarg :reason
           :initform nil
           :reader checkpoint-reason)
   (invalidated-reason :initarg :invalidated-reason
                       :initform nil
                       :reader checkpoint-invalidated-reason)
   (created-at :initarg :created-at
               :initform nil
               :reader checkpoint-created-at))
  (:documentation "Checkpoint storage metadata referencing a separately stored payload.

Payload contents and semantic checkpoint selection/restoration are owned by
RFC-0028; this record stores only metadata, owner reference, sequence/event
position metadata, versions, payload reference/hash, integrity/status marker,
and timestamps."))

(defmethod initialize-instance :after ((checkpoint agent-checkpoint) &key)
  (unless (%valid-id-p (checkpoint-id checkpoint))
    (%persistent-error 'checkpoint-invalid "Checkpoint id must be a non-empty id."))
  (unless (%valid-id-p (checkpoint-run-id checkpoint))
    (%persistent-error 'checkpoint-invalid "Checkpoint owner/run id must be a non-empty id."))
  (unless (and (checkpoint-owner-type checkpoint)
               (symbolp (checkpoint-owner-type checkpoint)))
    (%persistent-error 'checkpoint-invalid "Checkpoint owner-type must be a non-nil symbol."))
  (unless (and (integerp (checkpoint-sequence-no checkpoint))
               (plusp (checkpoint-sequence-no checkpoint)))
    (%persistent-error 'checkpoint-invalid "Checkpoint sequence-no must be a positive integer."))
  (unless (and (integerp (checkpoint-event-position checkpoint))
               (>= (checkpoint-event-position checkpoint) 0))
    (%persistent-error 'checkpoint-invalid "Checkpoint event-position must be a non-negative integer."))
  (unless (and (integerp (checkpoint-aggregate-version checkpoint))
               (plusp (checkpoint-aggregate-version checkpoint)))
    (%persistent-error 'checkpoint-invalid "Checkpoint aggregate-version must be a positive integer."))
  (when (checkpoint-definition-snapshot-id checkpoint)
    (unless (%valid-id-p (checkpoint-definition-snapshot-id checkpoint))
      (%persistent-error 'checkpoint-invalid "Checkpoint definition-snapshot-id must be NIL or a valid id.")))
  (unless (%non-empty-string-p (checkpoint-runtime-version checkpoint))
    (%persistent-error 'checkpoint-invalid "Checkpoint runtime-version must be a non-empty string."))
  (unless (and (integerp (checkpoint-schema-version checkpoint))
               (plusp (checkpoint-schema-version checkpoint)))
    (%persistent-error 'checkpoint-invalid "Checkpoint schema-version must be a positive integer."))
  (unless (or (null (checkpoint-payload-reference checkpoint))
              (%non-empty-string-p (checkpoint-payload-reference checkpoint)))
    (%persistent-error 'checkpoint-invalid "Checkpoint payload-reference must be NIL or a non-empty string."))
  (unless (member (checkpoint-status checkpoint) +checkpoint-statuses+ :test #'eq)
    (%persistent-error 'checkpoint-invalid "Checkpoint status is invalid."))
  (unless (or (null (checkpoint-reason checkpoint))
              (stringp (checkpoint-reason checkpoint))
              (symbolp (checkpoint-reason checkpoint)))
    (%persistent-error 'checkpoint-invalid "Checkpoint reason must be NIL, a string, or symbol."))
  (let ((created (checkpoint-created-at checkpoint)))
    (unless (or (null created) (realp created))
      (%persistent-error 'checkpoint-invalid "Checkpoint created-at must be NIL or a real.")))
  (when (null (checkpoint-payload-hash checkpoint))
    (setf (slot-value checkpoint 'payload-hash)
          (persistence-digest (checkpoint-payload checkpoint))))
  (unless (%non-empty-string-p (checkpoint-payload-hash checkpoint))
    (%persistent-error 'checkpoint-invalid "Checkpoint payload-hash must be a non-empty string."))
  (setf (slot-value checkpoint 'payload) (copy-tree (checkpoint-payload checkpoint))))

(defun checkpoint-owner-id (checkpoint)
  "Return CHECKPOINT's execution owner id (Run, Task, or Workflow reference)."
  (check-type checkpoint agent-checkpoint)
  (checkpoint-run-id checkpoint))

(defun checkpoint-metadata-p (value)
  "Return true when VALUE is checkpoint storage metadata."
  (typep value 'agent-checkpoint))

(defun make-agent-checkpoint (&key id run-id (owner-type :agent-run) sequence-no
                                   (event-position 0) (aggregate-version 1)
                                   definition-snapshot-id (runtime-version "1.0")
                                   (schema-version +checkpoint-schema-version+)
                                   payload-reference payload-hash payload
                                   (status :active) reason invalidated-reason
                                   created-at)
  "Create a validated checkpoint storage metadata record."
  (make-instance 'agent-checkpoint
                 :id id :run-id run-id :owner-type owner-type
                 :sequence-no sequence-no
                 :event-position event-position
                 :aggregate-version aggregate-version
                 :definition-snapshot-id definition-snapshot-id
                 :runtime-version runtime-version
                 :schema-version schema-version
                 :payload-reference payload-reference
                 :payload-hash payload-hash
                 :payload payload
                 :status status
                 :reason reason
                 :invalidated-reason invalidated-reason
                 :created-at created-at))

(defun checkpoint-data (checkpoint)
  "Return a portable plist representation of CHECKPOINT metadata (without payload)."
  (check-type checkpoint agent-checkpoint)
  (list :id (checkpoint-id checkpoint)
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
        :status (checkpoint-status checkpoint)
        :reason (checkpoint-reason checkpoint)
        :invalidated-reason (checkpoint-invalidated-reason checkpoint)
        :created-at (checkpoint-created-at checkpoint)))

(defun %checkpoint-from-data (data)
  (unless (%proper-plist-p data)
    (%persistent-error 'checkpoint-invalid "Stored checkpoint data must be a property list."))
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

;;; Checkpoint storage protocol (RFC-0015 section 9)

(defclass checkpoint-store ()
  ()
  (:documentation "Storage-only checkpoint protocol: durable payloads plus metadata commit, integrity verification, invalidation markers, and retention deletion."))

(defgeneric store-checkpoint-payload (store checkpoint-id payload &key metadata)
  (:documentation "Durably store PAYLOAD for CHECKPOINT-ID and return its content hash.

The payload must be durable and hash-verifiable before metadata may be committed."))

(defgeneric store-checkpoint-metadata (store checkpoint)
  (:documentation "Commit CHECKPOINT metadata after its payload is durable and verified.

Signals CHECKPOINT-INVALID when the referenced payload is missing or its hash
does not match CHECKPOINT's payload hash. Returns the stored metadata record."))

(defgeneric load-checkpoint-payload (store checkpoint-id)
  (:documentation "Load and integrity-check the payload stored for CHECKPOINT-ID."))

(defgeneric load-checkpoint-metadata (store checkpoint-id)
  (:documentation "Load CHECKPOINT-ID metadata without its payload, or signal CHECKPOINT-INVALID."))

(defgeneric list-checkpoint-metadata (store owner-id &key limit)
  (:documentation "Return checkpoint metadata for OWNER-ID ordered by sequence-no, optionally bounded by LIMIT."))

(defgeneric verify-checkpoint-integrity (store checkpoint-id)
  (:documentation "Verify metadata/payload presence, schema support, active status, and content hash; return true or signal a checkpoint condition."))

(defgeneric mark-checkpoint-invalid (store checkpoint-id reason)
  (:documentation "Mark CHECKPOINT-ID invalid with REASON and return its metadata."))

(defgeneric delete-expired-checkpoints (store &key before)
  (:documentation "Delete expired checkpoint metadata/payloads (status :EXPIRED or created before BEFORE) and return the count."))

(defun %checkpoint-schema-supported (checkpoint)
  (when (> (checkpoint-schema-version checkpoint) +checkpoint-schema-version+)
    (%persistent-error 'checkpoint-incompatible
                       (format nil "Checkpoint ~S schema version ~D is newer than supported ~D."
                               (checkpoint-id checkpoint)
                               (checkpoint-schema-version checkpoint)
                               +checkpoint-schema-version+)))
  checkpoint)

(defun %checkpoint-payload-hash-check (checkpoint actual-hash)
  (unless (string= actual-hash (checkpoint-payload-hash checkpoint))
    (%persistent-error 'checkpoint-invalid
                       (format nil "Checkpoint ~S payload hash mismatch (stored ~A, actual ~A)."
                               (checkpoint-id checkpoint)
                               (checkpoint-payload-hash checkpoint) actual-hash)))
  t)

(defun %prepare-checkpoint-metadata-for-storage (checkpoint)
  (check-type checkpoint agent-checkpoint)
  (when (null (checkpoint-created-at checkpoint))
    (setf (slot-value checkpoint 'created-at) (persistence-now)))
  (setf (slot-value checkpoint 'payload) nil)
  checkpoint)

;;; In-memory checkpoint store

(defclass memory-checkpoint-store (checkpoint-store)
  ((metadata :initform (make-hash-table :test #'equal)
             :reader %checkpoint-metadata-table)
   (payloads :initform (make-hash-table :test #'equal)
             :reader %checkpoint-payload-table)
   (lock :initform (%thread-lock "memory-checkpoint-store")
         :reader %checkpoint-lock))
  (:documentation "Thread-safe in-memory checkpoint payload/metadata store."))

(defun make-memory-checkpoint-store (&key checkpoints)
  "Create an in-memory checkpoint store, optionally seeded with CHECKPOINTS."
  (let ((store (make-instance 'memory-checkpoint-store)))
    (dolist (checkpoint checkpoints store)
      (store-checkpoint-payload store
                                (checkpoint-id checkpoint)
                                (checkpoint-payload checkpoint))
      (store-checkpoint-metadata store checkpoint))))

(defmethod store-checkpoint-payload ((store memory-checkpoint-store)
                                     checkpoint-id payload &key metadata)
  (unless (%valid-id-p checkpoint-id)
    (%persistent-error 'checkpoint-invalid "Checkpoint id must be a non-empty id."))
  (when (and metadata (not (%proper-plist-p metadata)))
    (%persistent-error 'checkpoint-invalid "Checkpoint payload metadata must be NIL or a property list."))
  (let ((hash (persistence-digest payload)))
    (with-lock ((%checkpoint-lock store))
      (setf (gethash checkpoint-id (%checkpoint-payload-table store))
            (list :payload (copy-tree payload)
                  :hash hash
                  :metadata (copy-tree metadata)))
      hash)))

(defun %memory-checkpoint-payload-entry (store checkpoint-id)
  (or (gethash checkpoint-id (%checkpoint-payload-table store))
      (%persistent-error 'checkpoint-invalid
                         (format nil "No stored payload for checkpoint ~S." checkpoint-id))))

(defmethod store-checkpoint-metadata ((store memory-checkpoint-store) checkpoint)
  (check-type checkpoint agent-checkpoint)
  (with-lock ((%checkpoint-lock store))
    (let ((entry (%memory-checkpoint-payload-entry store (checkpoint-id checkpoint))))
      (%checkpoint-payload-hash-check checkpoint (getf entry :hash))
      (%prepare-checkpoint-metadata-for-storage checkpoint)
      (setf (gethash (checkpoint-id checkpoint) (%checkpoint-metadata-table store))
            checkpoint)
      checkpoint)))

(defmethod load-checkpoint-metadata ((store memory-checkpoint-store) checkpoint-id)
  (with-lock ((%checkpoint-lock store))
    (or (gethash checkpoint-id (%checkpoint-metadata-table store))
        (%persistent-error 'checkpoint-invalid
                           (format nil "Unknown checkpoint ~S." checkpoint-id)))))

(defun %memory-load-checkpoint-payload-unlocked (store checkpoint-id)
  (let* ((entry (%memory-checkpoint-payload-entry store checkpoint-id))
         (payload (getf entry :payload))
         (hash (getf entry :hash)))
    (unless (string= hash (persistence-digest payload))
      (%persistent-error 'checkpoint-invalid
                         (format nil "Stored checkpoint payload ~S failed hash verification."
                                 checkpoint-id)))
    (let ((metadata (gethash checkpoint-id (%checkpoint-metadata-table store))))
      (when metadata
        (%checkpoint-payload-hash-check metadata hash)))
    payload))

(defmethod load-checkpoint-payload ((store memory-checkpoint-store) checkpoint-id)
  (with-lock ((%checkpoint-lock store))
    (copy-tree (%memory-load-checkpoint-payload-unlocked store checkpoint-id))))

(defmethod list-checkpoint-metadata ((store memory-checkpoint-store) owner-id &key limit)
  (with-lock ((%checkpoint-lock store))
    (let ((items
            (sort (loop for checkpoint being the hash-values
                          of (%checkpoint-metadata-table store)
                        when (equal owner-id (checkpoint-run-id checkpoint))
                          collect checkpoint)
                  #'< :key #'checkpoint-sequence-no)))
      (if limit
          (subseq items 0 (min limit (length items)))
          items))))

(defmethod verify-checkpoint-integrity ((store memory-checkpoint-store) checkpoint-id)
  (with-lock ((%checkpoint-lock store))
    (let ((checkpoint (or (gethash checkpoint-id (%checkpoint-metadata-table store))
                          (%persistent-error 'checkpoint-invalid
                                             (format nil "Unknown checkpoint ~S." checkpoint-id)))))
      (%checkpoint-schema-supported checkpoint)
      (unless (eq (checkpoint-status checkpoint) :active)
        (%persistent-error 'checkpoint-invalid
                           (format nil "Checkpoint ~S is not active (status ~S)."
                                   checkpoint-id (checkpoint-status checkpoint))))
      (%memory-load-checkpoint-payload-unlocked store checkpoint-id)
      t)))

(defmethod mark-checkpoint-invalid ((store memory-checkpoint-store) checkpoint-id reason)
  (with-lock ((%checkpoint-lock store))
    (let ((checkpoint (or (gethash checkpoint-id (%checkpoint-metadata-table store))
                          (%persistent-error 'checkpoint-invalid
                                             (format nil "Unknown checkpoint ~S." checkpoint-id)))))
      (setf (slot-value checkpoint 'status) :invalidated
            (slot-value checkpoint 'invalidated-reason) reason)
      checkpoint)))

(defmethod delete-expired-checkpoints ((store memory-checkpoint-store) &key before)
  (with-lock ((%checkpoint-lock store))
    (let ((count 0))
      (maphash
       (lambda (id checkpoint)
         (when (or (eq (checkpoint-status checkpoint) :expired)
                   (and before
                        (checkpoint-created-at checkpoint)
                        (< (checkpoint-created-at checkpoint) before)))
           (incf count)
           (remhash id (%checkpoint-metadata-table store))
           (remhash id (%checkpoint-payload-table store))))
       (%checkpoint-metadata-table store))
      count)))

;;; File-backed checkpoint store

(defun %checkpoint-metadata-path (store checkpoint-id)
  (%digest-file-pathname (file-checkpoint-store-directory store) checkpoint-id))

(defun %checkpoint-payload-directory (store)
  (merge-pathnames "payloads/"
                   (uiop:ensure-directory-pathname
                    (file-checkpoint-store-directory store))))

(defun %checkpoint-payload-path (store checkpoint-id)
  (%digest-file-pathname (%checkpoint-payload-directory store)
                         (list :checkpoint-payload checkpoint-id)))

(defun %checkpoint-payload-to-data (checkpoint-id payload hash metadata)
  (list :type :checkpoint-payload
        :checkpoint-id checkpoint-id
        :payload (copy-tree payload)
        :hash hash
        :metadata (copy-tree metadata)))

(defun %checkpoint-payload-from-data (data)
  (unless (and (%proper-plist-p data) (eq (getf data :type) :checkpoint-payload))
    (%persistent-error 'checkpoint-invalid "Stored checkpoint payload data is invalid."))
  data)

(defclass file-checkpoint-store (checkpoint-store)
  ((directory :initarg :directory
              :reader file-checkpoint-store-directory)
   (lock :initform (%thread-lock "file-checkpoint-store")
         :reader %file-checkpoint-lock))
  (:documentation "File-backed checkpoint payload/metadata store using portable S-expressions."))

(defun make-file-checkpoint-store (&key directory)
  "Create a file-backed checkpoint store at DIRECTORY."
  (make-instance 'file-checkpoint-store
                 :directory (%canonical-directory directory "File checkpoint store directory")))

(defmethod initialize-instance :after ((store file-checkpoint-store) &key)
  (setf (slot-value store 'directory)
        (%canonical-directory (file-checkpoint-store-directory store)
                              "File checkpoint store directory")))

(defun %file-checkpoint-items (store)
  (loop for path in (%sexp-files (file-checkpoint-store-directory store))
        collect (%checkpoint-from-data (%read-sexp-file path))))

(defun %file-load-checkpoint-metadata (store checkpoint-id)
  (let ((path (%checkpoint-metadata-path store checkpoint-id)))
    (unless (probe-file path)
      (%persistent-error 'checkpoint-invalid
                         (format nil "Unknown checkpoint ~S." checkpoint-id)))
    (let ((checkpoint (%checkpoint-from-data (%read-sexp-file path))))
      (unless (equal (checkpoint-id checkpoint) checkpoint-id)
        (%persistent-error 'checkpoint-invalid "Stored checkpoint id mismatch."))
      checkpoint)))

(defun %file-load-checkpoint-payload-entry (store checkpoint-id)
  (let ((path (%checkpoint-payload-path store checkpoint-id)))
    (unless (probe-file path)
      (%persistent-error 'checkpoint-invalid
                         (format nil "No stored payload for checkpoint ~S." checkpoint-id)))
    (%checkpoint-payload-from-data (%read-sexp-file path))))

(defmethod store-checkpoint-payload ((store file-checkpoint-store)
                                     checkpoint-id payload &key metadata)
  (unless (%valid-id-p checkpoint-id)
    (%persistent-error 'checkpoint-invalid "Checkpoint id must be a non-empty id."))
  (when (and metadata (not (%proper-plist-p metadata)))
    (%persistent-error 'checkpoint-invalid "Checkpoint payload metadata must be NIL or a property list."))
  (let ((hash (persistence-digest payload)))
    (with-lock ((%file-checkpoint-lock store))
      (%atomic-write-sexp (%checkpoint-payload-path store checkpoint-id)
                          (%checkpoint-payload-to-data checkpoint-id payload hash metadata))
      hash)))

(defmethod store-checkpoint-metadata ((store file-checkpoint-store) checkpoint)
  (check-type checkpoint agent-checkpoint)
  (with-lock ((%file-checkpoint-lock store))
    (let* ((entry (%file-load-checkpoint-payload-entry store (checkpoint-id checkpoint)))
           (payload (getf entry :payload))
           (hash (getf entry :hash)))
      (unless (string= hash (persistence-digest payload))
        (%persistent-error 'checkpoint-invalid
                           (format nil "Stored checkpoint payload ~S failed hash verification."
                                   (checkpoint-id checkpoint))))
      (%checkpoint-payload-hash-check checkpoint hash)
      (%prepare-checkpoint-metadata-for-storage checkpoint)
      (%atomic-write-sexp (%checkpoint-metadata-path store (checkpoint-id checkpoint))
                          (checkpoint-data checkpoint))
      checkpoint)))

(defmethod load-checkpoint-metadata ((store file-checkpoint-store) checkpoint-id)
  (with-lock ((%file-checkpoint-lock store))
    (%file-load-checkpoint-metadata store checkpoint-id)))

(defmethod load-checkpoint-payload ((store file-checkpoint-store) checkpoint-id)
  (with-lock ((%file-checkpoint-lock store))
    (let* ((entry (%file-load-checkpoint-payload-entry store checkpoint-id))
           (payload (getf entry :payload))
           (hash (getf entry :hash)))
      (unless (string= hash (persistence-digest payload))
        (%persistent-error 'checkpoint-invalid
                           (format nil "Stored checkpoint payload ~S failed hash verification."
                                   checkpoint-id)))
      (let ((metadata-path (%checkpoint-metadata-path store checkpoint-id)))
        (when (probe-file metadata-path)
          (let ((metadata (%file-load-checkpoint-metadata store checkpoint-id)))
            (%checkpoint-payload-hash-check metadata hash))))
      (copy-tree payload))))

(defmethod list-checkpoint-metadata ((store file-checkpoint-store) owner-id &key limit)
  (with-lock ((%file-checkpoint-lock store))
    (let ((items
            (sort (remove-if-not
                   (lambda (checkpoint)
                     (equal owner-id (checkpoint-run-id checkpoint)))
                   (%file-checkpoint-items store))
                  #'< :key #'checkpoint-sequence-no)))
      (if limit
          (subseq items 0 (min limit (length items)))
          items))))

(defmethod verify-checkpoint-integrity ((store file-checkpoint-store) checkpoint-id)
  (with-lock ((%file-checkpoint-lock store))
    (let ((checkpoint (%file-load-checkpoint-metadata store checkpoint-id)))
      (%checkpoint-schema-supported checkpoint)
      (unless (eq (checkpoint-status checkpoint) :active)
        (%persistent-error 'checkpoint-invalid
                           (format nil "Checkpoint ~S is not active (status ~S)."
                                   checkpoint-id (checkpoint-status checkpoint))))
      (let* ((entry (%file-load-checkpoint-payload-entry store checkpoint-id))
             (payload (getf entry :payload))
             (hash (getf entry :hash)))
        (unless (string= hash (persistence-digest payload))
          (%persistent-error 'checkpoint-invalid
                             (format nil "Stored checkpoint payload ~S failed hash verification."
                                     checkpoint-id)))
        (%checkpoint-payload-hash-check checkpoint hash)
        t))))

(defmethod mark-checkpoint-invalid ((store file-checkpoint-store) checkpoint-id reason)
  (with-lock ((%file-checkpoint-lock store))
    (let ((checkpoint (%file-load-checkpoint-metadata store checkpoint-id)))
      (setf (slot-value checkpoint 'status) :invalidated
            (slot-value checkpoint 'invalidated-reason) reason)
      (%atomic-write-sexp (%checkpoint-metadata-path store checkpoint-id)
                          (checkpoint-data checkpoint))
      checkpoint)))

(defmethod delete-expired-checkpoints ((store file-checkpoint-store) &key before)
  (with-lock ((%file-checkpoint-lock store))
    (let ((count 0))
      (dolist (checkpoint (%file-checkpoint-items store))
        (when (or (eq (checkpoint-status checkpoint) :expired)
                  (and before
                       (checkpoint-created-at checkpoint)
                       (< (checkpoint-created-at checkpoint) before)))
          (incf count)
          (let ((metadata-path (%checkpoint-metadata-path store (checkpoint-id checkpoint)))
                (payload-path (%checkpoint-payload-path store (checkpoint-id checkpoint))))
            (when (probe-file metadata-path)
              (delete-file metadata-path))
            (when (probe-file payload-path)
              (delete-file payload-path)))))
      count)))

;;; Definition snapshots

(defclass definition-snapshot ()
  ((id :initarg :id :initform nil :reader snapshot-id)
   (definition-id :initarg :definition-id :reader snapshot-definition-id)
   (definition-version :initarg :definition-version :reader snapshot-definition-version)
   (content-hash :initarg :content-hash :initform nil :reader snapshot-content-hash)
   (schema-version :initarg :schema-version :initform 1 :reader snapshot-schema-version)
   (source-reference :initarg :source-reference :initform nil
                     :reader snapshot-source-reference)
   (normalized-content :initarg :normalized-content :initform nil
                       :reader snapshot-normalized-content)
   (dependencies :initarg :dependencies :initform nil
                 :reader snapshot-dependencies)
   (created-at :initarg :created-at :initform nil :reader snapshot-created-at))
  (:documentation "Immutable, content-addressed definition snapshot pinned by runs."))

(defmethod initialize-instance :after ((snapshot definition-snapshot) &key)
  (unless (%valid-id-p (snapshot-definition-id snapshot))
    (%invalid-entity "Definition snapshot definition-id must be a valid id."))
  (unless (%valid-id-p (snapshot-definition-version snapshot))
    (%invalid-entity "Definition snapshot definition-version must be a valid id."))
  (unless (and (integerp (snapshot-schema-version snapshot))
               (plusp (snapshot-schema-version snapshot)))
    (%invalid-entity "Definition snapshot schema-version must be a positive integer."))
  (unless (or (null (snapshot-source-reference snapshot))
              (%non-empty-string-p (snapshot-source-reference snapshot)))
    (%invalid-entity "Definition snapshot source-reference must be NIL or a non-empty string."))
  (unless (or (null (snapshot-dependencies snapshot))
              (%proper-list-p (snapshot-dependencies snapshot)))
    (%invalid-entity "Definition snapshot dependencies must be NIL or a proper list."))
  (setf (slot-value snapshot 'normalized-content)
        (copy-tree (snapshot-normalized-content snapshot))
        (slot-value snapshot 'dependencies)
        (copy-tree (snapshot-dependencies snapshot)))
  (when (null (snapshot-content-hash snapshot))
    (setf (slot-value snapshot 'content-hash)
          (persistence-digest (snapshot-normalized-content snapshot))))
  (unless (%non-empty-string-p (snapshot-content-hash snapshot))
    (%invalid-entity "Definition snapshot content-hash must be a non-empty string."))
  (when (null (snapshot-id snapshot))
    (setf (slot-value snapshot 'id)
          (format nil "definition-snapshot-~A" (string-downcase (snapshot-content-hash snapshot)))))
  (unless (%valid-id-p (snapshot-id snapshot))
    (%invalid-entity "Definition snapshot id must be a valid id."))
  (let ((created (snapshot-created-at snapshot)))
    (unless (or (null created) (realp created))
      (%invalid-entity "Definition snapshot created-at must be NIL or a real."))))

(defun make-definition-snapshot (&key id definition-id definition-version
                                      content-hash (schema-version 1)
                                      source-reference normalized-content
                                      dependencies created-at)
  "Create a validated DEFINITION-SNAPSHOT."
  (make-instance 'definition-snapshot
                 :id id
                 :definition-id definition-id
                 :definition-version definition-version
                 :content-hash content-hash
                 :schema-version schema-version
                 :source-reference source-reference
                 :normalized-content normalized-content
                 :dependencies dependencies
                 :created-at created-at))

(defun snapshot-data (snapshot)
  "Return a portable plist representation of SNAPSHOT."
  (check-type snapshot definition-snapshot)
  (list :id (snapshot-id snapshot)
        :definition-id (snapshot-definition-id snapshot)
        :definition-version (snapshot-definition-version snapshot)
        :content-hash (snapshot-content-hash snapshot)
        :schema-version (snapshot-schema-version snapshot)
        :source-reference (snapshot-source-reference snapshot)
        :normalized-content (copy-tree (snapshot-normalized-content snapshot))
        :dependencies (copy-tree (snapshot-dependencies snapshot))
        :created-at (snapshot-created-at snapshot)))

(defun %snapshot-from-data (data)
  (unless (%proper-plist-p data)
    (%invalid-entity "Stored definition snapshot data must be a property list."))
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

(defun encode-definition-snapshot-content (source-reference value
                                           &key (registry (current-persistence-codec-registry)))
  "Encode domain VALUE as normalized content for SOURCE-REFERENCE.

Signals INVALID-PERSISTENCE-CODEC when no snapshot codec is registered."
  (unless (%non-empty-string-p source-reference)
    (error 'invalid-persistence-codec
           :reason (format nil "Snapshot source reference must be a non-empty string, got ~S."
                           source-reference)))
  (encode-registered-persistence-value registry :snapshot source-reference value))

(defun decode-definition-snapshot-content (snapshot
                                           &key (registry (current-persistence-codec-registry)))
  "Decode SNAPSHOT's normalized content into its owning domain value."
  (check-type snapshot definition-snapshot)
  (let ((source-reference (snapshot-source-reference snapshot)))
    (unless (%non-empty-string-p source-reference)
      (error 'invalid-persistence-codec
             :reason (format nil "Snapshot ~S has no source reference for codec lookup."
                             (snapshot-id snapshot))))
    (decode-registered-persistence-value
     registry :snapshot source-reference (snapshot-normalized-content snapshot))))


(defclass definition-snapshot-store ()
  ()
  (:documentation "Store protocol for immutable content-addressed definition snapshots."))

(defgeneric create-definition-snapshot (store definition)
  (:documentation "Create or return the immutable snapshot for DEFINITION (snapshot or plist)."))

(defgeneric load-definition-snapshot (store snapshot-id)
  (:documentation "Load snapshot SNAPSHOT-ID or signal an error when missing."))

(defgeneric find-definition-snapshot (store definition-id version)
  (:documentation "Find a snapshot by definition id and version, or NIL."))

(defgeneric verify-definition-snapshot (store snapshot)
  (:documentation "Verify content hash and schema fields of SNAPSHOT; return SNAPSHOT or signal."))

(defgeneric resolve-definition-dependencies (store snapshot)
  (:documentation "Return dependency descriptors after verifying explicit snapshot references."))

(defun create-definition-snapshot-for-value (store value
                                             &key source-reference definition-id
                                                  definition-version id dependencies
                                                  (registry (current-persistence-codec-registry)))
  "Encode VALUE with its registered snapshot codec and create its immutable snapshot."
  (create-definition-snapshot
   store
   (list :id id
         :definition-id definition-id
         :definition-version definition-version
         :normalized-content (encode-definition-snapshot-content
                              source-reference value :registry registry)
         :source-reference source-reference
         :dependencies dependencies)))

(defun %snapshot-from-definition (definition)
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
    (t (%invalid-entity "Definition snapshot input must be a snapshot or property list."))))

(defun %verify-snapshot (snapshot)
  (check-type snapshot definition-snapshot)
  (when (> (snapshot-schema-version snapshot) 1)
    (%persistent-error 'invalid-persistent-entity
                       (format nil "Definition snapshot schema version ~D is unsupported."
                               (snapshot-schema-version snapshot))))
  (let ((actual (persistence-digest (snapshot-normalized-content snapshot))))
    (unless (string= actual (snapshot-content-hash snapshot))
      (%persistent-error 'invalid-persistent-entity
                         (format nil "Definition snapshot ~S content hash mismatch."
                                 (snapshot-id snapshot)))))
  snapshot)

(defclass memory-definition-snapshot-store (definition-snapshot-store)
  ((by-id :initform (make-hash-table :test #'equal) :reader %snapshot-by-id)
   (by-definition :initform (make-hash-table :test #'equal) :reader %snapshot-by-definition)
   (lock :initform (%thread-lock "memory-definition-snapshot-store")
         :reader %snapshot-store-lock))
  (:documentation "Thread-safe in-memory immutable definition snapshot store."))

(defun make-memory-definition-snapshot-store ()
  "Create an in-memory definition snapshot store."
  (make-instance 'memory-definition-snapshot-store))

(defun %snapshot-definition-key (definition-id version)
  (list definition-id version))

(defmethod create-definition-snapshot ((store memory-definition-snapshot-store) definition)
  (with-lock ((%snapshot-store-lock store))
    (let* ((snapshot (%snapshot-from-definition definition))
           (key (%snapshot-definition-key (snapshot-definition-id snapshot)
                                          (snapshot-definition-version snapshot)))
           (existing-version (gethash key (%snapshot-by-definition store)))
           (existing-id (gethash (snapshot-id snapshot) (%snapshot-by-id store))))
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
      (%verify-snapshot snapshot)
      (unless (snapshot-created-at snapshot)
        (setf (slot-value snapshot 'created-at) (persistence-now)))
      (setf (gethash (snapshot-id snapshot) (%snapshot-by-id store)) snapshot
            (gethash key (%snapshot-by-definition store)) snapshot)
      snapshot)))

(defmethod load-definition-snapshot ((store memory-definition-snapshot-store) snapshot-id)
  (with-lock ((%snapshot-store-lock store))
    (or (gethash snapshot-id (%snapshot-by-id store))
        (%persistent-error 'definition-snapshot-missing
                           (format nil "Unknown definition snapshot ~S." snapshot-id)))))

(defmethod find-definition-snapshot ((store memory-definition-snapshot-store)
                                    definition-id version)
  (with-lock ((%snapshot-store-lock store))
    (values (gethash (%snapshot-definition-key definition-id version)
                     (%snapshot-by-definition store)))))

(defmethod verify-definition-snapshot ((store memory-definition-snapshot-store) snapshot)
  (declare (ignore store))
  (%verify-snapshot snapshot))

(defmethod resolve-definition-dependencies ((store memory-definition-snapshot-store) snapshot)
  (let ((dependencies (snapshot-dependencies snapshot)))
    (dolist (dependency dependencies)
      (when (and (%proper-plist-p dependency) (getf dependency :snapshot-id))
        (load-definition-snapshot store (getf dependency :snapshot-id))))
    (copy-tree dependencies)))

(defclass file-definition-snapshot-store (definition-snapshot-store)
  ((directory :initarg :directory
              :reader file-definition-snapshot-store-directory)
   (lock :initform (%thread-lock "file-definition-snapshot-store")
         :reader %file-snapshot-store-lock))
  (:documentation "File-backed immutable definition snapshot store."))

(defun make-file-definition-snapshot-store (&key directory)
  "Create a file-backed definition snapshot store at DIRECTORY."
  (make-instance 'file-definition-snapshot-store
                 :directory (%canonical-directory directory "File definition snapshot store directory")))

(defmethod initialize-instance :after ((store file-definition-snapshot-store) &key)
  (setf (slot-value store 'directory)
        (%canonical-directory (file-definition-snapshot-store-directory store)
                              "File definition snapshot store directory")))

(defun %snapshot-path (store snapshot-id)
  (%digest-file-pathname (file-definition-snapshot-store-directory store) snapshot-id))

(defun %file-snapshot-list (store)
  (loop for path in (%sexp-files (file-definition-snapshot-store-directory store))
        collect (%snapshot-from-data (%read-sexp-file path))))

(defmethod create-definition-snapshot ((store file-definition-snapshot-store) definition)
  (with-lock ((%file-snapshot-store-lock store))
    (let* ((snapshot (%snapshot-from-definition definition))
           (existing-version
             (find-if (lambda (candidate)
                        (and (equal (snapshot-definition-id candidate)
                                    (snapshot-definition-id snapshot))
                             (equal (snapshot-definition-version candidate)
                                    (snapshot-definition-version snapshot))))
                      (%file-snapshot-list store))))
      (when existing-version
        (if (string= (snapshot-content-hash existing-version)
                     (snapshot-content-hash snapshot))
            (return-from create-definition-snapshot existing-version)
            (error 'definition-snapshot-conflict
                   :definition-id (snapshot-definition-id snapshot)
                   :definition-version (snapshot-definition-version snapshot))))
      (%verify-snapshot snapshot)
      (unless (snapshot-created-at snapshot)
        (setf (slot-value snapshot 'created-at) (persistence-now)))
      (%atomic-write-sexp (%snapshot-path store (snapshot-id snapshot))
                          (snapshot-data snapshot))
      snapshot)))

(defmethod load-definition-snapshot ((store file-definition-snapshot-store) snapshot-id)
  (with-lock ((%file-snapshot-store-lock store))
    (let ((path (%snapshot-path store snapshot-id)))
      (unless (probe-file path)
        (%persistent-error 'definition-snapshot-missing
                           (format nil "Unknown definition snapshot ~S." snapshot-id)))
      (let ((snapshot (%snapshot-from-data (%read-sexp-file path))))
        (unless (equal (snapshot-id snapshot) snapshot-id)
          (%persistent-error 'invalid-persistent-entity "Stored snapshot id mismatch."))
        snapshot))))

(defmethod find-definition-snapshot ((store file-definition-snapshot-store)
                                    definition-id version)
  (with-lock ((%file-snapshot-store-lock store))
    (values (find-if (lambda (candidate)
                       (and (equal (snapshot-definition-id candidate) definition-id)
                            (equal (snapshot-definition-version candidate) version)))
                     (%file-snapshot-list store)))))

(defmethod verify-definition-snapshot ((store file-definition-snapshot-store) snapshot)
  (declare (ignore store))
  (%verify-snapshot snapshot))

(defmethod resolve-definition-dependencies ((store file-definition-snapshot-store) snapshot)
  (let ((dependencies (snapshot-dependencies snapshot)))
    (dolist (dependency dependencies)
      (when (and (%proper-plist-p dependency) (getf dependency :snapshot-id))
        (load-definition-snapshot store (getf dependency :snapshot-id))))
    (copy-tree dependencies)))
