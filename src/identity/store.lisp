(in-package #:ailh-identity)

;;; Durable identity record store over AILH-PERSISTENCE protocols

(defparameter +identity-record-kinds+
  '((:identity . "identity-record")
    (:principal . "principal-record")
    (:credential . "credential-record")
    (:tenant . "tenant-record")
    (:delegation . "delegation-record")
    (:trust-record . "trust-record")
    (:trust-evidence . "trust-evidence")
    (:trust-policy . "trust-policy")
    (:federation . "federation-record")
    (:identity-mapping . "identity-mapping"))
  "Supported identity record kinds and their persistence snapshot sources.")

(defun identity-record-source-reference (kind)
  "Return the snapshot source reference for identity record KIND."
  (let ((entry (assoc kind +identity-record-kinds+ :test #'eq)))
    (unless entry
      (error 'identity-invalid
             :reason (format nil "Unknown identity record kind ~S." kind)))
    (cdr entry)))

(defun identity-record-kind (value)
  "Return the record kind keyword for a domain VALUE."
  (cond
    ((typep value 'identity) :identity)
    ((typep value 'principal) :principal)
    ((typep value 'identity-credential) :credential)
    ((typep value 'tenant) :tenant)
    ((typep value 'delegation) :delegation)
    ((typep value 'trust-record) :trust-record)
    ((typep value 'trust-evidence) :trust-evidence)
    ((typep value 'trust-policy) :trust-policy)
    ((typep value 'identity-federation) :federation)
    ((typep value 'identity-mapping) :identity-mapping)
    (t
     (error 'identity-invalid
            :reason (format nil "Unsupported identity record value ~S." value)))))

(defun identity-record-id (value)
  "Return the stable record identifier string for a domain VALUE."
  (cond
    ((typep value 'identity) (princ-to-string (identity-id value)))
    ((typep value 'principal) (princ-to-string (principal-id value)))
    ((typep value 'identity-credential) (princ-to-string (credential-id value)))
    ((typep value 'tenant) (princ-to-string (tenant-id value)))
    ((typep value 'delegation) (princ-to-string (delegation-id value)))
    ((typep value 'trust-record)
     (format nil "~A@~(~A~)"
             (trust-record-subject-id value)
             (trust-record-trust-domain value)))
    ((typep value 'trust-evidence) (princ-to-string (trust-evidence-id value)))
    ((typep value 'trust-policy) (princ-to-string (trust-policy-id value)))
    ((typep value 'identity-federation) (princ-to-string (federation-id value)))
    ((typep value 'identity-mapping)
     (princ-to-string (identity-mapping-id value)))
    (t
     (error 'identity-invalid
            :reason (format nil "Unsupported identity record value ~S." value)))))

(defun %identity-store-entity-id (kind id)
  (format nil "identity:~(~A~):~A" kind id))

(defclass identity-store ()
  ((repository :initarg :repository
               :reader identity-store-repository)
   (persistence-service :initarg :persistence-service
                        :initform nil
                        :reader identity-store-persistence-service)
   (codec-registry :initarg :codec-registry
                   :initform nil
                   :reader %identity-store-codec-registry-slot))
  (:documentation "Durable identity record store backed by an AILH-PERSISTENCE
STATE-REPOSITORY or PERSISTENCE-SERVICE. Records are encoded and decoded through
owner-registered identity snapshot codecs; no database driver is imported."))

(defun make-identity-store (&key repository persistence-service repository-key
                                 (codec-registry (current-persistence-codec-registry)))
  "Create an IDENTITY-STORE over REPOSITORY, PERSISTENCE-SERVICE, or a fresh
memory state repository. When PERSISTENCE-SERVICE is used, REPOSITORY-KEY
defaults to :DEFAULT."
  (when (and repository (not (typep repository 'state-repository)))
    (error 'identity-invalid
           :reason "Identity store repository must be a STATE-REPOSITORY."))
  (when (and persistence-service
             (not (typep persistence-service 'persistence-service)))
    (error 'identity-invalid
           :reason "Identity store persistence-service must be a PERSISTENCE-SERVICE."))
  (unless (typep codec-registry 'persistence-codec-registry)
    (error 'identity-invalid
           :reason "Identity store codec-registry must be a PERSISTENCE-CODEC-REGISTRY."))
  (let ((effective-repository
          (cond
            (repository repository)
            (persistence-service
             (persistence-service-state-repository
              persistence-service (or repository-key :default)))
            (t (make-memory-state-repository)))))
    (make-instance 'identity-store
                   :repository effective-repository
                   :persistence-service persistence-service
                   :codec-registry codec-registry)))

(defun identity-store-codec-registry (store)
  "Return STORE's effective persistence codec registry."
  (check-type store identity-store)
  (or (%identity-store-codec-registry-slot store)
      (current-persistence-codec-registry)))

(defun %identity-store-check-kind (kind)
  (identity-record-source-reference kind)
  kind)

(defun identity-store-save (store value &key expected-version)
  "Encode and save VALUE in STORE, returning the stored PERSISTENT-RECORD.

EXPECTED-VERSION applies to the stored persistent-record version for optimistic
concurrency; NIL performs an unconditional upsert."
  (check-type store identity-store)
  (let* ((kind (identity-record-kind value))
         (source (identity-record-source-reference kind))
         (id (identity-record-id value))
         (registry (identity-store-codec-registry store))
         (payload (encode-registered-persistence-value registry :snapshot source value))
         (entity-id (%identity-store-entity-id kind id))
         (record (make-persistent-record
                  :id entity-id
                  :kind kind
                  :payload payload
                  :metadata (list :owner :identity
                                  :record-kind kind
                                  :record-id id
                                  :source-reference source))))
    (repository-save (identity-store-repository store)
                     record :expected-version expected-version)))

(defun identity-store-load (store kind id &key codec-registry)
  "Load and decode record KIND/ID from STORE.

Returns the decoded domain record and the stored PERSISTENT-RECORD as two
values, or NIL when absent."
  (check-type store identity-store)
  (%identity-store-check-kind kind)
  (let* ((source (identity-record-source-reference kind))
         (registry (or codec-registry (identity-store-codec-registry store)))
         (record (repository-get (identity-store-repository store)
                                 (%identity-store-entity-id kind id))))
    (when record
      (unless (eq kind (persistent-record-kind record))
        (error 'identity-invalid
               :reason (format nil "Stored identity record ~S has kind ~S, expected ~S."
                               id (persistent-record-kind record) kind)))
      (values (decode-registered-persistence-value
               registry :snapshot source
               (persistent-record-payload record))
              record))))

(defun identity-store-list (store kind &key limit offset codec-registry)
  "Return decoded records of KIND from STORE in repository order."
  (check-type store identity-store)
  (%identity-store-check-kind kind)
  (let* ((source (identity-record-source-reference kind))
         (registry (or codec-registry (identity-store-codec-registry store)))
         (records (repository-list (identity-store-repository store)
                                   :filters (list :kind kind)
                                   :limit limit
                                   :offset offset)))
    (mapcar (lambda (record)
              (decode-registered-persistence-value
               registry :snapshot source
               (persistent-record-payload record)))
            records)))

(defun identity-store-delete (store kind id &key expected-version)
  "Delete record KIND/ID from STORE and return true when removed."
  (check-type store identity-store)
  (%identity-store-check-kind kind)
  (repository-delete (identity-store-repository store)
                     (%identity-store-entity-id kind id)
                     :expected-version expected-version))

(defun identity-store-exists-p (store kind id)
  "Return true when record KIND/ID exists in STORE."
  (check-type store identity-store)
  (%identity-store-check-kind kind)
  (repository-exists-p (identity-store-repository store)
                       (%identity-store-entity-id kind id)))
