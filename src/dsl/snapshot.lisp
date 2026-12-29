(in-package #:ailh-dsl)

;;; Immutable definition snapshots for active Runs and rollback safety

(defun snapshot-definition (definition &key source-reference)
  "Create an immutable RFC-0015 DEFINITION-SNAPSHOT for DEFINITION.

The snapshot copies normalized declarative content and dependency metadata so
later registry updates cannot change what an active run observes."
  (check-type definition definition)
  (let ((content (copy-tree (definition-content definition)))
        (metadata (copy-tree (definition-metadata definition)))
        (dependencies (copy-tree (definition-dependencies definition))))
    (make-definition-snapshot
     :definition-id (definition-id definition)
     :definition-version (definition-version definition)
     :schema-version 1
     :source-reference (or source-reference
                           (format nil "ailh-dsl:~S:~S:~S"
                                   (definition-kind definition)
                                   (definition-id definition)
                                   (definition-version definition)))
     :normalized-content
     (list :definition-kind (definition-kind definition)
           :definition-id (definition-id definition)
           :definition-version (definition-version definition)
           :definition-content-hash (definition-content-hash definition)
           :content content
           :metadata metadata)
     :dependencies dependencies
     :created-at (platform-universal-time))))

(defun %snapshot-verify-snapshot (snapshot)
  (check-type snapshot definition-snapshot)
  (let* ((normalized (snapshot-normalized-content snapshot))
         (digest (persistence-digest normalized)))
    (unless (string= digest (snapshot-content-hash snapshot))
      (error 'dsl-validation-error
             :reason (format nil "Definition snapshot ~S content hash does not match its normalized content."
                             (snapshot-id snapshot))))
    snapshot))

(defun definition-snapshot-for (registry id &key kind version)
  "Return the stored immutable snapshot for ID (optionally KIND/VERSION) in REGISTRY."
  (check-type registry dsl-registry)
  (let* ((definition (%resolve-registry-definition registry kind id version))
         (kind (definition-kind definition))
         (version (definition-version definition))
         (key (list kind (definition-id definition) version)))
    (or (gethash key (%dsl-registry-snapshots registry))
        (let ((store (dsl-registry-snapshot-store registry))
              (snapshot (snapshot-definition definition)))
          (when store
            (setf snapshot (create-definition-snapshot store snapshot)))
          (setf (gethash key (%dsl-registry-snapshots registry)) snapshot)
          snapshot))))

(defun store-definition-snapshot (store snapshot)
  "Store immutable SNAPSHOT in a persistence DEFINITION-SNAPSHOT-STORE and return it."
  (check-type store definition-snapshot-store)
  (let ((result (create-definition-snapshot store snapshot)))
    (%snapshot-verify-snapshot result)
    result))

(defun verify-definition-snapshot-for (registry id &key kind version)
  "Verify the stored snapshot for ID and return it."
  (check-type registry dsl-registry)
  (let* ((snapshot (definition-snapshot-for registry id :kind kind :version version))
         (store (dsl-registry-snapshot-store registry)))
    (%snapshot-verify-snapshot snapshot)
    (when store
      (verify-definition-snapshot store snapshot))
    snapshot))

(defun definition-snapshot-summary (snapshot)
  "Return a portable summary plist for SNAPSHOT."
  (check-type snapshot definition-snapshot)
  (list :id (snapshot-id snapshot)
        :definition-id (snapshot-definition-id snapshot)
        :definition-version (snapshot-definition-version snapshot)
        :content-hash (snapshot-content-hash snapshot)
        :source-reference (getf (snapshot-data snapshot) :source-reference)
        :dependencies (let ((deps (snapshot-dependencies snapshot)))
                        (if (%proper-list-p deps) (copy-tree deps) deps))))
