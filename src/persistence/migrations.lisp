(in-package #:ailh-persistence)

;;; Schema migration registry (RFC-0015 section 16)

(defclass schema-migration ()
  ((version :initarg :version
            :reader schema-migration-version)
   (description :initarg :description
                :initform nil
                :reader schema-migration-description)
   (checksum :initarg :checksum
             :reader schema-migration-checksum)
   (up-function :initarg :up
                :reader schema-migration-up-function)
   (down-function :initarg :down
                  :initform nil
                  :reader schema-migration-down-function)
   (metadata :initarg :metadata
             :initform nil
             :reader schema-migration-metadata))
  (:documentation "One versioned, checksummed schema migration step provided by a persistence backend."))

(defmethod initialize-instance :after ((migration schema-migration) &key)
  (unless (%non-empty-string-p (schema-migration-version migration))
    (%persistent-error 'invalid-persistence-migration
                       "Schema migration version must be a non-empty string."))
  (unless (%non-empty-string-p (schema-migration-checksum migration))
    (%persistent-error 'invalid-persistence-migration
                       "Schema migration checksum must be a non-empty string."))
  (unless (functionp (schema-migration-up-function migration))
    (%persistent-error 'invalid-persistence-migration
                       "Schema migration requires an :UP function."))
  (when (schema-migration-down-function migration)
    (unless (functionp (schema-migration-down-function migration))
      (%persistent-error 'invalid-persistence-migration
                         "Schema migration :DOWN must be NIL or a function.")))
  (when (schema-migration-description migration)
    (unless (stringp (schema-migration-description migration))
      (%persistent-error 'invalid-persistence-migration
                         "Schema migration description must be NIL or a string.")))
  (unless (or (null (schema-migration-metadata migration))
              (%proper-plist-p (schema-migration-metadata migration)))
    (%persistent-error 'invalid-persistence-migration
                       "Schema migration metadata must be NIL or a property list.")))

(defun make-schema-migration (&key version description checksum up down metadata)
  "Create a validated SCHEMA-MIGRATION.

CHECKSUM should be a deterministic content checksum; use
SCHEMA-MIGRATION-CHECKSUM-FOR when a provider has only source content."
  (make-instance 'schema-migration
                 :version version
                 :description description
                 :checksum checksum
                 :up up
                 :down down
                 :metadata metadata))

(defun schema-migration-checksum-for (content)
  "Return a deterministic schema migration checksum for CONTENT."
  (persistence-digest content))

(defclass schema-migration-registry ()
  ((migrations :initform (make-hash-table :test #'equal)
               :reader %schema-migration-table)
   (lock :initform (%thread-lock "schema-migration-registry")
         :reader %schema-migration-lock))
  (:documentation "Thread-safe registry of versioned schema migrations for a persistence provider."))

(defun make-schema-migration-registry ()
  "Create an empty SCHEMA-MIGRATION-REGISTRY."
  (make-instance 'schema-migration-registry))

(defun register-schema-migration (registry migration &key replace)
  "Register MIGRATION in REGISTRY and return it.

Registration fails with INVALID-PERSISTENCE-MIGRATION when the version already
exists unless REPLACE is true."
  (check-type registry schema-migration-registry)
  (check-type migration schema-migration)
  (with-lock ((%schema-migration-lock registry))
    (let ((existing (gethash (schema-migration-version migration)
                             (%schema-migration-table registry))))
      (when (and existing (not replace))
        (%persistent-error 'invalid-persistence-migration
                           (format nil "Schema migration version ~A is already registered."
                                   (schema-migration-version migration))))
      (setf (gethash (schema-migration-version migration)
                     (%schema-migration-table registry))
            migration)
      migration)))

(defun find-schema-migration (registry version)
  "Return the migration registered for VERSION in REGISTRY, or NIL."
  (check-type registry schema-migration-registry)
  (with-lock ((%schema-migration-lock registry))
    (values (gethash version (%schema-migration-table registry)))))

(defun list-schema-migrations (registry)
  "Return registered migrations ordered by version."
  (check-type registry schema-migration-registry)
  (let ((migrations '()))
    (with-lock ((%schema-migration-lock registry))
      (maphash (lambda (version migration)
                 (declare (ignore version))
                 (push migration migrations))
               (%schema-migration-table registry)))
    (sort migrations #'string< :key #'schema-migration-version)))

(defun pending-schema-migrations (registry applied-versions)
  "Return registered migrations whose version is absent from APPLIED-VERSIONS, in order."
  (let ((applied (mapcar (lambda (version)
                           (princ-to-string version))
                         applied-versions)))
    (remove-if (lambda (migration)
                 (member (schema-migration-version migration) applied :test #'string=))
               (list-schema-migrations registry))))

(defun verify-applied-schema-migrations (registry applied-records)
  "Verify APPLIED-RECORDS against REGISTRY.

APPLIED-RECORDS is a list of property lists containing :VERSION and :CHECKSUM
as recorded by the backend's schema_migrations table. Signals
INVALID-PERSISTENCE-MIGRATION when an applied version is unknown or its
recorded checksum no longer matches the registered migration."
  (dolist (record applied-records)
    (unless (and (%proper-plist-p record)
                 (getf record :version)
                 (getf record :checksum))
      (%persistent-error 'invalid-persistence-migration
                         "Applied schema migration records require :VERSION and :CHECKSUM."))
    (let ((migration (find-schema-migration registry
                                            (princ-to-string (getf record :version)))))
      (unless migration
        (%persistent-error 'invalid-persistence-migration
                           (format nil "Applied schema migration version ~S is not registered."
                                   (getf record :version))))
      (unless (string= (schema-migration-checksum migration)
                       (princ-to-string (getf record :checksum)))
        (%persistent-error 'invalid-persistence-migration
                           (format nil "Checksum mismatch for applied schema migration ~A."
                                   (schema-migration-version migration))))))
  t)
