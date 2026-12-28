(in-package #:ailh-identity)

;;; Federation configuration, identity mappings, and adapters

(defclass federation-context ()
  ((issuer :initarg :issuer :initform nil :reader federation-context-issuer)
   (audience :initarg :audience :initform nil :reader federation-context-audience)
   (tenant-id :initarg :tenant-id :initform nil :reader federation-context-tenant-id)
   (remote-domain :initarg :remote-domain :initform nil
                  :reader federation-context-remote-domain)
   (now :initarg :now :initform nil :reader federation-context-now)
   (metadata :initarg :metadata :initform nil :reader federation-context-metadata))
  (:documentation "External authentication context for federation adapters."))

(defmethod initialize-instance :after ((context federation-context) &key)
  (dolist (spec (list (list (federation-context-issuer context) "Issuer")
                      (list (federation-context-audience context) "Audience")
                      (list (federation-context-tenant-id context) "Tenant id")
                      (list (federation-context-remote-domain context)
                            "Remote domain")))
    (when (and (first spec) (not (%identifier-p (first spec))))
      (error 'federation-invalid
             :reason (format nil "Federation context ~A must be NIL or an identifier."
                             (second spec)))))
  (when (and (federation-context-now context)
             (not (%time-value-p (federation-context-now context))))
    (error 'federation-invalid
           :reason "Federation context now must be NIL or a non-negative real."))
  (unless (or (null (federation-context-metadata context))
              (%proper-plist-p (federation-context-metadata context)))
    (error 'federation-invalid
           :reason "Federation context metadata must be NIL or a property list."))
  (setf (slot-value context 'metadata)
        (%redact-plist (or (federation-context-metadata context) '()))))

(defun make-federation-context (&key issuer audience tenant-id remote-domain now
                                     metadata)
  "Create a validated FEDERATION-CONTEXT."
  (make-instance 'federation-context
                 :issuer issuer
                 :audience audience
                 :tenant-id tenant-id
                 :remote-domain remote-domain
                 :now now
                 :metadata metadata))

(defclass identity-federation ()
  ((id :initarg :id :reader federation-id)
   (local-tenant :initarg :local-tenant :reader federation-local-tenant)
   (remote-domain :initarg :remote-domain :reader federation-remote-domain)
   (issuer :initarg :issuer :reader federation-issuer)
   (audience :initarg :audience :reader federation-audience)
   (trust-policy :initarg :trust-policy
                 :initform nil
                 :reader federation-trust-policy)
   (mapping-rules :initarg :mapping-rules
                  :initform nil
                  :reader federation-mapping-rules)
   (status :initarg :status :initform :pending :accessor federation-status)
   (created-at :initarg :created-at :initform nil
               :reader federation-created-at)
   (verified-at :initarg :verified-at :initform nil
                :accessor federation-verified-at)
   (revoked-at :initarg :revoked-at :initform nil
               :accessor federation-revoked-at)
   (revocation-reason :initarg :revocation-reason :initform nil
                      :accessor federation-revocation-reason)
   (metadata :initarg :metadata :initform nil
             :accessor federation-metadata))
  (:documentation "RFC-0023 explicit identity federation between a local
tenant and an external issuer/audience/trust domain. Federation never
propagates internal capabilities by default."))

(defmethod initialize-instance :after ((federation identity-federation) &key)
  (let ((id (federation-id federation))
        (local-tenant (federation-local-tenant federation))
        (remote-domain (federation-remote-domain federation))
        (issuer (federation-issuer federation))
        (audience (federation-audience federation))
        (trust-policy (federation-trust-policy federation))
        (mapping-rules (federation-mapping-rules federation))
        (status (federation-status federation))
        (metadata (federation-metadata federation)))
    (unless (%identifier-p id)
      (error 'federation-invalid
             :reason "Federation id must be an identifier."))
    (unless (%identifier-p local-tenant)
      (error 'federation-invalid
             :reason "Federation local-tenant must be an identifier."))
    (unless (%identifier-p remote-domain)
      (error 'federation-invalid
             :reason "Federation remote-domain must be an identifier."))
    (unless (%identifier-p issuer)
      (error 'federation-invalid
             :reason "Federation issuer must be an identifier."))
    (unless (%identifier-p audience)
      (error 'federation-invalid
             :reason "Federation audience must be an identifier."))
    (unless (or (null trust-policy) (%proper-plist-p trust-policy)
                (typep trust-policy 'trust-policy))
      (error 'federation-invalid
             :reason "Federation trust-policy must be NIL, a plist, or a TRUST-POLICY."))
    (unless (or (null mapping-rules) (%proper-plist-p mapping-rules))
      (error 'federation-invalid
             :reason "Federation mapping-rules must be NIL or a property list."))
    (when (and mapping-rules
               (member :system (list (getf mapping-rules :principal-type)
                                     (getf mapping-rules :identity-type))
                       :test #'eq))
      (error 'federation-invalid
             :reason "Federation may not map external identities to system principals."))
    (%ensure-member status +federation-statuses+ 'federation-invalid
                    "Federation status")
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'federation-invalid
             :reason "Federation metadata must be NIL or a property list."))
    (setf (slot-value federation 'trust-policy)
          (if (typep trust-policy 'trust-policy)
              (trust-policy-data trust-policy)
              (%redact-plist (or trust-policy '())))
          (slot-value federation 'mapping-rules)
          (%redact-plist (or mapping-rules '()))
          (slot-value federation 'created-at)
          (or (slot-value federation 'created-at)
              (platform-universal-time))
          (slot-value federation 'metadata)
          (%redact-plist (or metadata '())))))

(defun make-identity-federation
    (&key id local-tenant remote-domain issuer audience trust-policy
          mapping-rules (status :pending) created-at verified-at revoked-at
          revocation-reason metadata)
  "Create a validated IDENTITY-FEDERATION."
  (make-instance 'identity-federation
                 :id id
                 :local-tenant local-tenant
                 :remote-domain remote-domain
                 :issuer issuer
                 :audience audience
                 :trust-policy trust-policy
                 :mapping-rules mapping-rules
                 :status status
                 :created-at created-at
                 :verified-at verified-at
                 :revoked-at revoked-at
                 :revocation-reason revocation-reason
                 :metadata metadata))

(defun federation-data (federation)
  "Return a safe plist representation of IDENTITY-FEDERATION."
  (check-type federation identity-federation)
  (list :id (federation-id federation)
        :local-tenant (federation-local-tenant federation)
        :remote-domain (federation-remote-domain federation)
        :issuer (federation-issuer federation)
        :audience (federation-audience federation)
        :trust-policy (%redact-plist (federation-trust-policy federation))
        :mapping-rules (%redact-plist (federation-mapping-rules federation))
        :status (federation-status federation)
        :created-at (federation-created-at federation)
        :verified-at (federation-verified-at federation)
        :revoked-at (federation-revoked-at federation)
        :revocation-reason (federation-revocation-reason federation)
        :metadata (%redact-plist (federation-metadata federation))))

(defun federation-to-plist (federation)
  "Return a persistence-safe plist representation of IDENTITY-FEDERATION."
  (federation-data federation))

(defun federation-from-plist (data)
  "Reconstruct an IDENTITY-FEDERATION from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data) (%safe-data-p data)
               (%identifier-p (getf data :id))
               (%identifier-p (getf data :local-tenant))
               (%identifier-p (getf data :remote-domain))
               (%identifier-p (getf data :issuer))
               (%identifier-p (getf data :audience)))
    (error 'federation-invalid
           :reason (format nil "Federation snapshot must be a safe plist with identifiers, got ~S."
                           data)))
  (make-identity-federation
   :id (getf data :id)
   :local-tenant (getf data :local-tenant)
   :remote-domain (getf data :remote-domain)
   :issuer (getf data :issuer)
   :audience (getf data :audience)
   :trust-policy (getf data :trust-policy)
   :mapping-rules (getf data :mapping-rules)
   :status (or (getf data :status) :pending)
   :created-at (getf data :created-at)
   :verified-at (getf data :verified-at)
   :revoked-at (getf data :revoked-at)
   :revocation-reason (getf data :revocation-reason)
   :metadata (getf data :metadata)))

(defclass identity-mapping ()
  ((id :initarg :id :reader identity-mapping-id)
   (federation-id :initarg :federation-id :reader identity-mapping-federation-id)
   (external-issuer :initarg :external-issuer
                    :reader identity-mapping-external-issuer)
   (external-subject :initarg :external-subject
                     :reader identity-mapping-external-subject)
   (external-tenant :initarg :external-tenant
                    :initform nil
                    :reader identity-mapping-external-tenant)
   (local-tenant-id :initarg :local-tenant-id
                    :reader identity-mapping-local-tenant-id)
   (local-principal-id :initarg :local-principal-id
                       :initform nil
                       :accessor identity-mapping-local-principal-id)
   (mapping-rules :initarg :mapping-rules
                  :initform nil
                  :reader identity-mapping-mapping-rules)
   (status :initarg :status :initform :active
           :accessor identity-mapping-status)
   (created-at :initarg :created-at :initform nil
               :reader identity-mapping-created-at)
   (metadata :initarg :metadata :initform nil
             :accessor identity-mapping-metadata))
  (:documentation "Explicit mapping from an external issuer/subject/tenant to
a local tenant and non-system principal. External identities never map directly
to internal system principals and do not inherit internal capabilities."))

(defmethod initialize-instance :after ((mapping identity-mapping) &key)
  (let ((id (identity-mapping-id mapping))
        (federation-id (identity-mapping-federation-id mapping))
        (external-issuer (identity-mapping-external-issuer mapping))
        (external-subject (identity-mapping-external-subject mapping))
        (external-tenant (identity-mapping-external-tenant mapping))
        (local-tenant-id (identity-mapping-local-tenant-id mapping))
        (local-principal-id (identity-mapping-local-principal-id mapping))
        (mapping-rules (identity-mapping-mapping-rules mapping))
        (status (identity-mapping-status mapping))
        (metadata (identity-mapping-metadata mapping)))
    (unless (%identifier-p id)
      (error 'federation-invalid
             :reason "Identity mapping id must be an identifier."))
    (unless (%identifier-p federation-id)
      (error 'federation-invalid
             :reason "Identity mapping federation-id must be an identifier."))
    (unless (and (or (%identifier-p external-issuer)
                     (%non-empty-string-p external-issuer))
                 (or (%identifier-p external-subject)
                     (%non-empty-string-p external-subject)))
      (error 'federation-invalid
             :reason "Identity mapping requires explicit external issuer and subject."))
    (when (and external-tenant (not (%identifier-p external-tenant)))
      (error 'federation-invalid
             :reason "Identity mapping external-tenant must be NIL or an identifier."))
    (unless (%identifier-p local-tenant-id)
      (error 'federation-invalid
             :reason "Identity mapping local-tenant-id must be an identifier."))
    (when (and local-principal-id (not (%identifier-p local-principal-id)))
      (error 'federation-invalid
             :reason "Identity mapping local-principal-id must be NIL or an identifier."))
    (unless (or (null mapping-rules) (%proper-plist-p mapping-rules))
      (error 'federation-invalid
             :reason "Identity mapping mapping-rules must be NIL or a property list."))
    (when (and mapping-rules
               (eq :system (getf mapping-rules :principal-type)))
      (error 'federation-invalid
             :reason "External identities cannot map to system principals."))
    (%ensure-member status '(:active :revoked) 'federation-invalid
                    "Identity mapping status")
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'federation-invalid
             :reason "Identity mapping metadata must be NIL or a property list."))
    (setf (slot-value mapping 'mapping-rules)
          (%redact-plist (or mapping-rules '()))
          (slot-value mapping 'metadata)
          (%redact-plist (or metadata '())))))

(defun make-identity-mapping
    (&key id federation-id external-issuer external-subject external-tenant
          local-tenant-id local-principal-id mapping-rules (status :active)
          created-at metadata)
  "Create a validated IDENTITY-MAPPING."
  (make-instance 'identity-mapping
                 :id id
                 :federation-id federation-id
                 :external-issuer external-issuer
                 :external-subject external-subject
                 :external-tenant external-tenant
                 :local-tenant-id local-tenant-id
                 :local-principal-id local-principal-id
                 :mapping-rules mapping-rules
                 :status status
                 :created-at created-at
                 :metadata metadata))

(defun identity-mapping-data (mapping)
  "Return a safe plist representation of IDENTITY-MAPPING."
  (check-type mapping identity-mapping)
  (list :id (identity-mapping-id mapping)
        :federation-id (identity-mapping-federation-id mapping)
        :external-issuer (identity-mapping-external-issuer mapping)
        :external-subject (identity-mapping-external-subject mapping)
        :external-tenant (identity-mapping-external-tenant mapping)
        :local-tenant-id (identity-mapping-local-tenant-id mapping)
        :local-principal-id (identity-mapping-local-principal-id mapping)
        :mapping-rules (%redact-plist (identity-mapping-mapping-rules mapping))
        :status (identity-mapping-status mapping)
        :created-at (identity-mapping-created-at mapping)
        :metadata (%redact-plist (identity-mapping-metadata mapping))))

(defun identity-mapping-to-plist (mapping)
  "Return a persistence-safe plist representation of IDENTITY-MAPPING."
  (identity-mapping-data mapping))

(defun identity-mapping-from-plist (data)
  "Reconstruct an IDENTITY-MAPPING from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data) (%safe-data-p data)
               (%identifier-p (getf data :id))
               (%identifier-p (getf data :federation-id))
               (%identifier-p (getf data :local-tenant-id)))
    (error 'federation-invalid
           :reason (format nil "Identity mapping snapshot must be a safe plist with ids, got ~S."
                           data)))
  (make-identity-mapping
   :id (getf data :id)
   :federation-id (getf data :federation-id)
   :external-issuer (getf data :external-issuer)
   :external-subject (getf data :external-subject)
   :external-tenant (getf data :external-tenant)
   :local-tenant-id (getf data :local-tenant-id)
   :local-principal-id (getf data :local-principal-id)
   :mapping-rules (getf data :mapping-rules)
   :status (or (getf data :status) :active)
   :created-at (getf data :created-at)
   :metadata (getf data :metadata)))

(defclass federation-adapter ()
  ((id :initarg :id :reader federation-adapter-id)
   (validator :initarg :validator :initform nil
              :accessor %federation-adapter-validator)
   (metadata :initarg :metadata :initform nil
             :reader federation-adapter-metadata))
  (:documentation "Replaceable federation/identity-mapping adapter. Concrete
adapters validate external credentials/tokens and return normalized external
identity claims; they never issue internal capabilities."))

(defmethod initialize-instance :after ((adapter federation-adapter) &key)
  (unless (%identifier-p (federation-adapter-id adapter))
    (error 'federation-invalid
           :reason "Federation adapter id must be an identifier."))
  (when (and (%federation-adapter-validator adapter)
             (not (functionp (%federation-adapter-validator adapter))))
    (error 'federation-invalid
           :reason "Federation adapter validator must be NIL or a function."))
  (unless (or (null (federation-adapter-metadata adapter))
              (%proper-plist-p (federation-adapter-metadata adapter)))
    (error 'federation-invalid
           :reason "Federation adapter metadata must be NIL or a property list."))
  (setf (slot-value adapter 'metadata)
        (%redact-plist (or (federation-adapter-metadata adapter) '()))))

(defun make-function-federation-adapter (&key id validator metadata)
  "Create a function-backed FEDERATION-ADAPTER.

VALIDATOR receives (credential context) and must return a safe plist with
:valid-p true plus :issuer, :subject, :audience, and optionally :tenant-id and
:remote-domain."
  (make-instance 'federation-adapter
                 :id id
                 :validator validator
                 :metadata metadata))

(defgeneric validate-federated-identity (adapter credential context)
  (:documentation "Validate CREDENTIAL with ADAPTER under FEDERATION-CONTEXT and
return normalized external identity claims."))

(defmethod validate-federated-identity ((adapter federation-adapter)
                                        credential
                                        (context federation-context))
  (let ((validator (%federation-adapter-validator adapter)))
    (unless validator
      (error 'federation-untrusted
             :reason "Federation adapter has no validator."))
    (let ((claims (funcall validator credential context)))
      (unless (and (%proper-plist-p claims)
                   (%safe-data-p claims)
                   (getf claims :valid-p)
                   (%identifier-p (getf claims :issuer))
                   (or (%identifier-p (getf claims :subject))
                       (%non-empty-string-p (getf claims :subject))))
        (error 'federation-untrusted
               :reason "Federation adapter rejected the external credential."))
      (%redact-plist claims))))
