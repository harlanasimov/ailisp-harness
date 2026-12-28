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
   (tenant-id :initarg :tenant-id
              :initform nil
              :reader identity-store-tenant-id)
   (codec-registry :initarg :codec-registry
                   :initform nil
                   :reader %identity-store-codec-registry-slot))
  (:documentation "Durable identity record store backed by an AILH-PERSISTENCE
STATE-REPOSITORY or PERSISTENCE-SERVICE. Records are encoded and decoded through
owner-registered identity snapshot codecs; no database driver is imported."))

(defun make-identity-store (&key repository persistence-service repository-key
                                 tenant-id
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
  (when (and tenant-id (not (%identifier-p tenant-id)))
    (error 'identity-invalid
           :reason "Identity store tenant-id must be NIL or an identifier."))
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
                   :tenant-id tenant-id
                   :codec-registry codec-registry)))

(defun identity-store-codec-registry (store)
  "Return STORE's effective persistence codec registry."
  (check-type store identity-store)
  (or (%identity-store-codec-registry-slot store)
      (current-persistence-codec-registry)))

(defun %identity-store-check-kind (kind)
  (identity-record-source-reference kind)
  kind)

(defun identity-record-tenant-id (value)
  "Return VALUE's tenant ownership identifier when it carries one."
  (cond
    ((typep value 'identity) (identity-tenant-id value))
    ((typep value 'principal)
     (let ((context (principal-tenant-context value)))
       (and context (tenant-context-tenant-id context))))
    ((typep value 'tenant) (tenant-id value))
    ((typep value 'delegation) (delegation-tenant-id value))
    ((typep value 'identity-credential)
     (and (listp (credential-metadata value))
          (getf (credential-metadata value) :tenant-id)))
    ((typep value 'trust-record)
     (and (listp (trust-record-metadata value))
          (getf (trust-record-metadata value) :tenant-id)))
    ((typep value 'trust-evidence)
     (and (listp (trust-evidence-metadata value))
          (getf (trust-evidence-metadata value) :tenant-id)))
    ((typep value 'trust-policy)
     (and (listp (trust-policy-metadata value))
          (getf (trust-policy-metadata value) :tenant-id)))
    ((typep value 'identity-federation) (federation-local-tenant value))
    ((typep value 'identity-mapping) (identity-mapping-local-tenant-id value))
    (t nil)))

(defun %identity-store-assert-tenant (store record &optional explicit-tenant-id)
  (let ((expected (or explicit-tenant-id (identity-store-tenant-id store))))
    (when expected
      (let ((actual (and record (getf (entity-metadata record) :tenant-id))))
        (unless (equal expected actual)
          (error 'tenant-isolation-violation
                 :tenant-id expected
                 :resource-tenant-id actual
                 :reason "Identity record tenant ownership does not match store tenant scope.")))))
  record)

(defun identity-store-save (store value &key expected-version)
  "Encode and save VALUE in STORE, returning the stored PERSISTENT-RECORD.

TENANT ownership metadata is recorded and checked against STORE's tenant scope
when configured. EXPECTED-VERSION applies to the stored persistent-record
version for optimistic concurrency; NIL performs an unconditional upsert."
  (check-type store identity-store)
  (let* ((kind (identity-record-kind value))
         (source (identity-record-source-reference kind))
         (id (identity-record-id value))
         (registry (identity-store-codec-registry store))
         (payload (encode-registered-persistence-value registry :snapshot source value))
         (entity-id (%identity-store-entity-id kind id))
         (scope-tenant (identity-store-tenant-id store))
         (record-tenant (identity-record-tenant-id value))
         (tenant-id (or scope-tenant record-tenant))
         (existing (repository-get (identity-store-repository store) entity-id)))
    (when (and scope-tenant record-tenant
               (not (equal scope-tenant record-tenant)))
      (error 'tenant-isolation-violation
             :tenant-id scope-tenant
             :resource-tenant-id record-tenant
             :reason "Identity record tenant does not match tenant-scoped store."))
    (when existing
      (%identity-store-assert-tenant store existing tenant-id))
    (let ((record (make-persistent-record
                   :id entity-id
                   :kind kind
                   :payload payload
                   :metadata (append
                              (list :owner :identity
                                    :record-kind kind
                                    :record-id id
                                    :source-reference source)
                              (when tenant-id
                                (list :tenant-id tenant-id))))))
      (repository-save (identity-store-repository store)
                       record :expected-version expected-version))))

(defun identity-store-load (store kind id &key codec-registry (tenant-id nil tenant-id-supplied-p))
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
      (%identity-store-assert-tenant
       store record (and tenant-id-supplied-p tenant-id))
      (unless (eq kind (persistent-record-kind record))
        (error 'identity-invalid
               :reason (format nil "Stored identity record ~S has kind ~S, expected ~S."
                               id (persistent-record-kind record) kind)))
      (values (decode-registered-persistence-value
               registry :snapshot source
               (persistent-record-payload record))
              record))))

(defun identity-store-list (store kind &key limit offset codec-registry
                                         (tenant-id nil tenant-id-supplied-p))
  "Return decoded records of KIND from STORE in repository order.

When STORE has a tenant scope or TENANT-ID is supplied, only records owned by
that tenant are returned."
  (check-type store identity-store)
  (%identity-store-check-kind kind)
  (let* ((source (identity-record-source-reference kind))
         (registry (or codec-registry (identity-store-codec-registry store)))
         (effective-tenant
           (if tenant-id-supplied-p
               tenant-id
               (identity-store-tenant-id store)))
         (filters (append (list :kind kind)
                          (when effective-tenant
                            (list :tenant-id effective-tenant))))
         (records (repository-list (identity-store-repository store)
                                   :filters filters
                                   :limit limit
                                   :offset offset)))
    (mapcar (lambda (record)
              (decode-registered-persistence-value
               registry :snapshot source
               (persistent-record-payload record)))
            records)))

(defun identity-store-delete (store kind id &key expected-version
                                                (tenant-id nil tenant-id-supplied-p))
  "Delete record KIND/ID from STORE and return true when removed."
  (check-type store identity-store)
  (%identity-store-check-kind kind)
  (let ((record (repository-get (identity-store-repository store)
                                (%identity-store-entity-id kind id))))
    (when record
      (%identity-store-assert-tenant
       store record (and tenant-id-supplied-p tenant-id))))
  (repository-delete (identity-store-repository store)
                     (%identity-store-entity-id kind id)
                     :expected-version expected-version))

(defun identity-store-exists-p (store kind id &key (tenant-id nil tenant-id-supplied-p))
  "Return true when record KIND/ID exists in STORE for its tenant scope."
  (check-type store identity-store)
  (%identity-store-check-kind kind)
  (let ((record (repository-get (identity-store-repository store)
                                (%identity-store-entity-id kind id))))
    (when record
      (%identity-store-assert-tenant
       store record (and tenant-id-supplied-p tenant-id)))
    (not (null record))))
