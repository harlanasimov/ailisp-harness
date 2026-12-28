(in-package #:ailh-identity)

;;; Identity, agent/workload identity, and principal records

(defclass identity ()
  ((id :initarg :id :reader identity-id)
   (identity-type :initarg :identity-type
                  :initform :agent
                  :reader identity-type)
   (issuer :initarg :issuer
           :initform nil
           :reader identity-issuer)
   (subject :initarg :subject
            :initform nil
            :reader identity-subject)
   (tenant-id :initarg :tenant-id
              :initform nil
              :reader identity-tenant-id)
   (attributes :initarg :attributes
               :initform nil
               :reader identity-attributes)
   (status :initarg :status
           :initform :active
           :accessor identity-status)
   (created-at :initarg :created-at
               :initform nil
               :reader identity-created-at)
   (expires-at :initarg :expires-at
               :initform nil
               :accessor identity-expires-at)
   (version :initarg :version
            :initform 1
            :accessor identity-version)
   (metadata :initarg :metadata
             :initform nil
             :accessor identity-metadata))
  (:documentation "Stable RFC-0023 identity record. Identity proves who a
subject is but carries no permissions. It is distinct from PRINCIPAL, which is
the authorization subject, and from credentials, which only reference secrets
owned by credential providers."))

(defmethod initialize-instance :after ((identity identity) &key)
  (let ((id (identity-id identity))
        (identity-type (identity-type identity))
        (issuer (identity-issuer identity))
        (subject (identity-subject identity))
        (tenant-id (identity-tenant-id identity))
        (status (identity-status identity))
        (created-at (identity-created-at identity))
        (expires-at (identity-expires-at identity))
        (version (identity-version identity))
        (attributes (identity-attributes identity))
        (metadata (identity-metadata identity)))
    (unless (%identifier-p id)
      (error 'identity-invalid
             :reason (format nil "Identity id must be a keyword, symbol, or non-empty string, got ~S."
                             id)))
    (%ensure-member identity-type +identity-types+ 'identity-invalid
                    "Identity type")
    (when (and issuer (not (%identifier-p issuer)))
      (error 'identity-invalid
             :reason "Identity issuer must be NIL or an identifier."))
    (when (and subject (not (%identifier-p subject)))
      (error 'identity-invalid
             :reason "Identity subject must be NIL or an identifier."))
    (when (and tenant-id (not (%identifier-p tenant-id)))
      (error 'identity-invalid
             :reason "Identity tenant-id must be NIL or an identifier."))
    (%ensure-member status +identity-statuses+ 'identity-invalid
                    "Identity status")
    (when (and created-at (not (%time-value-p created-at)))
      (error 'identity-invalid
             :reason "Identity created-at must be NIL or a non-negative real."))
    (%normalize-optional-time expires-at "Identity expires-at")
    (unless (and (integerp version) (plusp version))
      (error 'identity-invalid
             :reason "Identity version must be a positive integer."))
    (unless (or (null attributes) (%proper-plist-p attributes))
      (error 'identity-invalid
             :reason "Identity attributes must be NIL or a property list."))
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'identity-invalid
             :reason "Identity metadata must be NIL or a property list."))
    (setf (slot-value identity 'attributes)
          (%redact-plist (or attributes '()))
          (slot-value identity 'metadata)
          (%redact-plist (or metadata '()))
          (slot-value identity 'created-at)
          (or created-at (platform-universal-time))
          (slot-value identity 'issuer)
          (or issuer (identity-id identity))
          (slot-value identity 'subject)
          (or subject (identity-id identity)))))

(defun make-identity (&key id (identity-type :agent) issuer subject tenant-id
                           attributes (status :active) created-at expires-at
                           (version 1) metadata)
  "Create a validated IDENTITY record."
  (make-instance 'identity
                 :id id
                 :identity-type identity-type
                 :issuer issuer
                 :subject subject
                 :tenant-id tenant-id
                 :attributes attributes
                 :status status
                 :created-at created-at
                 :expires-at expires-at
                 :version version
                 :metadata metadata))

(defun identity-expired-p (identity &key (now (platform-universal-time)))
  "Return true when IDENTITY has passed its expiry at NOW."
  (check-type identity identity)
  (let ((expires-at (identity-expires-at identity)))
    (and expires-at (>= now expires-at))))

(defun identity-active-p (identity &key (now (platform-universal-time)))
  "Return true when IDENTITY is active/verified and not expired at NOW."
  (check-type identity identity)
  (and (member (identity-status identity) '(:active :verified) :test #'eq)
       (not (identity-expired-p identity :now now))))

(defclass agent-identity (identity)
  ((definition-id :initarg :definition-id
                  :initform nil
                  :reader agent-identity-definition-id)
   (definition-version :initarg :definition-version
                       :initform nil
                       :reader agent-identity-definition-version)
   (run-id :initarg :run-id
           :initform nil
           :reader agent-identity-run-id)
   (parent-principal-id :initarg :parent-principal-id
                        :initform nil
                        :reader agent-identity-parent-principal-id))
  (:documentation "RFC-0009/RFC-0023 Agent identity. A definition identity
identifies the logical Agent; a run identity carries the bounded execution
binding and references its definition version."))

(defmethod initialize-instance :after ((identity agent-identity) &key)
  (when (and (agent-identity-definition-id identity)
             (not (%identifier-p (agent-identity-definition-id identity))))
    (error 'identity-invalid
           :reason "Agent definition-id must be NIL or an identifier."))
  (when (and (agent-identity-definition-version identity)
             (not (%identifier-p (agent-identity-definition-version identity))))
    (error 'identity-invalid
           :reason "Agent definition-version must be NIL or an identifier."))
  (when (and (agent-identity-run-id identity)
             (not (%identifier-p (agent-identity-run-id identity))))
    (error 'identity-invalid
           :reason "Agent run-id must be NIL or an identifier."))
  (when (and (agent-identity-parent-principal-id identity)
             (not (%identifier-p (agent-identity-parent-principal-id identity))))
    (error 'identity-invalid
           :reason "Agent parent-principal-id must be NIL or an identifier.")))

(defun make-agent-identity (&key id issuer subject tenant-id attributes
                                (status :active) created-at expires-at
                                (version 1) metadata definition-id
                                definition-version run-id parent-principal-id)
  "Create a validated AGENT-IDENTITY record."
  (make-instance 'agent-identity
                 :id id
                 :identity-type :agent
                 :issuer issuer
                 :subject subject
                 :tenant-id tenant-id
                 :attributes attributes
                 :status status
                 :created-at created-at
                 :expires-at expires-at
                 :version version
                 :metadata metadata
                 :definition-id definition-id
                 :definition-version definition-version
                 :run-id run-id
                 :parent-principal-id parent-principal-id))

(defun make-agent-run-identity (&key id definition-id definition-version run-id
                                     issuer subject tenant-id attributes
                                     (status :active) created-at expires-at
                                     metadata parent-principal-id)
  "Create a bounded Agent Run identity bound to a definition and run id."
  (let ((effective-run-id (or run-id id)))
    (unless effective-run-id
      (error 'identity-invalid
             :reason "Agent run identity requires an id or run-id."))
    (make-agent-identity
     :id (or id effective-run-id)
     :issuer issuer
     :subject subject
     :tenant-id tenant-id
     :attributes attributes
     :status status
     :created-at created-at
     :expires-at expires-at
     :metadata metadata
     :definition-id definition-id
     :definition-version definition-version
     :run-id effective-run-id
     :parent-principal-id parent-principal-id)))

(defclass workload-identity (identity)
  ((runtime-id :initarg :runtime-id
               :initform nil
               :reader workload-identity-runtime-id)
   (audience :initarg :audience
             :initform nil
             :reader workload-identity-audience)
   (allowed-scopes :initarg :allowed-scopes
                   :initform nil
                   :reader workload-identity-allowed-scopes))
  (:documentation "RFC-0023 workload identity bound to a runtime, audience,
expiry, and allowed service scope. Preferred over shared static API keys."))

(defmethod initialize-instance :after ((identity workload-identity) &key)
  (when (and (workload-identity-runtime-id identity)
             (not (%identifier-p (workload-identity-runtime-id identity))))
    (error 'identity-invalid
           :reason "Workload runtime-id must be NIL or an identifier."))
  (when (and (workload-identity-audience identity)
             (not (%identifier-p (workload-identity-audience identity))))
    (error 'identity-invalid
           :reason "Workload audience must be NIL or an identifier."))
  (dolist (scope (workload-identity-allowed-scopes identity))
    (unless (%identifier-p scope)
      (error 'identity-invalid
             :reason "Workload allowed scopes must be identifiers."))))

(defun make-workload-identity (&key id runtime-id tenant-id audience
                                    allowed-scopes allowed-scope issuer subject
                                    attributes (status :active) created-at
                                    expires-at (version 1) metadata)
  "Create a validated WORKLOAD-IDENTITY record."
  (let ((scopes (or allowed-scopes
                    (and allowed-scope (list allowed-scope))
                    '())))
    (make-instance 'workload-identity
                   :id id
                   :identity-type :runtime
                   :issuer issuer
                   :subject subject
                   :tenant-id tenant-id
                   :attributes attributes
                   :status status
                   :created-at created-at
                   :expires-at expires-at
                   :version version
                   :metadata metadata
                   :runtime-id runtime-id
                   :audience audience
                   :allowed-scopes (copy-list scopes))))

(defun workload-identity-id (identity)
  "Return the id of WORKLOAD-IDENTITY."
  (identity-id identity))

(defun workload-identity-tenant-id (identity)
  "Return the tenant id of WORKLOAD-IDENTITY."
  (identity-tenant-id identity))

(defun workload-identity-allowed-scope (identity)
  "Return the primary allowed scope for WORKLOAD-IDENTITY, if any."
  (check-type identity workload-identity)
  (first (workload-identity-allowed-scopes identity)))

(defun identity-data (identity)
  "Return a safe plist representation of IDENTITY with redacted attributes.

Subclass-specific fields are retained so persistence round-trips preserve
Agent and Workload identity bindings."
  (check-type identity identity)
  (let ((base (list :id (identity-id identity)
                    :identity-type (identity-type identity)
                    :identity-class (cond
                                      ((typep identity 'agent-identity)
                                       :agent-identity)
                                      ((typep identity 'workload-identity)
                                       :workload-identity)
                                      (t :identity))
                    :issuer (identity-issuer identity)
                    :subject (identity-subject identity)
                    :tenant-id (identity-tenant-id identity)
                    :attributes (%redact-plist (identity-attributes identity))
                    :status (identity-status identity)
                    :created-at (identity-created-at identity)
                    :expires-at (identity-expires-at identity)
                    :version (identity-version identity)
                    :metadata (%redact-plist (identity-metadata identity)))))
    (cond
      ((typep identity 'agent-identity)
       (append base
               (list :definition-id (agent-identity-definition-id identity)
                     :definition-version
                     (agent-identity-definition-version identity)
                     :run-id (agent-identity-run-id identity)
                     :parent-principal-id
                     (agent-identity-parent-principal-id identity))))
      ((typep identity 'workload-identity)
       (append base
               (list :runtime-id (workload-identity-runtime-id identity)
                     :audience (workload-identity-audience identity)
                     :allowed-scopes
                     (copy-list (workload-identity-allowed-scopes identity)))))
      (t base))))

(defun identity-to-plist (identity)
  "Return a persistence-safe plist representation of IDENTITY."
  (identity-data identity))

(defun identity-from-plist (data)
  "Reconstruct an IDENTITY from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data)
               (%safe-data-p data)
               (%identifier-p (getf data :id)))
    (error 'identity-invalid
           :reason (format nil "Identity snapshot must be a safe plist with an id, got ~S."
                           data)))
  (let ((class (or (getf data :identity-class)
                   (cond
                     ((or (getf data :runtime-id)
                          (getf data :allowed-scopes))
                      :workload-identity)
                     ((or (getf data :definition-id)
                          (getf data :run-id))
                      :agent-identity)
                     (t :identity)))))
    (case class
      (:agent-identity
       (make-agent-identity
        :id (getf data :id)
        :issuer (getf data :issuer)
        :subject (getf data :subject)
        :tenant-id (getf data :tenant-id)
        :attributes (getf data :attributes)
        :status (or (getf data :status) :active)
        :created-at (getf data :created-at)
        :expires-at (getf data :expires-at)
        :version (or (getf data :version) 1)
        :metadata (getf data :metadata)
        :definition-id (getf data :definition-id)
        :definition-version (getf data :definition-version)
        :run-id (getf data :run-id)
        :parent-principal-id (getf data :parent-principal-id)))
      (:workload-identity
       (make-workload-identity
        :id (getf data :id)
        :runtime-id (getf data :runtime-id)
        :tenant-id (getf data :tenant-id)
        :audience (getf data :audience)
        :allowed-scopes (getf data :allowed-scopes)
        :issuer (getf data :issuer)
        :subject (getf data :subject)
        :attributes (getf data :attributes)
        :status (or (getf data :status) :active)
        :created-at (getf data :created-at)
        :expires-at (getf data :expires-at)
        :version (or (getf data :version) 1)
        :metadata (getf data :metadata)))
      (otherwise
       (make-identity
        :id (getf data :id)
        :identity-type (or (getf data :identity-type) :agent)
        :issuer (getf data :issuer)
        :subject (getf data :subject)
        :tenant-id (getf data :tenant-id)
        :attributes (getf data :attributes)
        :status (or (getf data :status) :active)
        :created-at (getf data :created-at)
        :expires-at (getf data :expires-at)
        :version (or (getf data :version) 1)
        :metadata (getf data :metadata))))))

(defclass principal ()
  ((id :initarg :id :reader principal-id)
   (identity :initarg :identity
             :initform nil
             :reader principal-identity)
   (principal-type :initarg :principal-type
                   :initform :agent
                   :accessor principal-type)
   (tenant-context :initarg :tenant-context
                   :initform nil
                   :reader principal-tenant-context)
   (attributes :initarg :attributes
               :initform nil
               :reader principal-attributes)
   (status :initarg :status
           :initform :active
           :accessor principal-status)
   (trust-context :initarg :trust-context
                  :initform nil
                  :accessor principal-trust-context)
   (version :initarg :version
            :initform 1
            :accessor principal-version)
   (metadata :initarg :metadata
             :initform nil
             :accessor principal-metadata))
  (:documentation "RFC-0023 principal: the unified security authorization
subject. Authorization decisions consume SECURITY-PRINCIPAL values derived
from this record; principal status, tenant context, and trust context are
validated before security requests are built."))

(defmethod initialize-instance :after ((principal principal) &key)
  (let ((id (principal-id principal))
        (identity (principal-identity principal))
        (principal-type (principal-type principal))
        (tenant-context (principal-tenant-context principal))
        (attributes (principal-attributes principal))
        (status (principal-status principal))
        (trust-context (principal-trust-context principal))
        (version (principal-version principal))
        (metadata (principal-metadata principal)))
    (unless (%identifier-p id)
      (error 'identity-invalid
             :reason (format nil "Principal id must be a keyword, symbol, or non-empty string, got ~S."
                             id)))
    (when identity
      (unless (typep identity 'identity)
        (error 'identity-invalid
               :reason "Principal identity must be NIL or an IDENTITY.")))
    (%ensure-member principal-type +identity-types+ 'identity-invalid
                    "Principal type")
    (when tenant-context
      (unless (typep tenant-context 'tenant-context)
        (error 'identity-invalid
               :reason "Principal tenant-context must be NIL or a TENANT-CONTEXT."))
      (when (and identity (identity-tenant-id identity)
                 (not (equal (identity-tenant-id identity)
                             (tenant-context-tenant-id tenant-context))))
        (error 'principal-tenant-mismatch
               :principal-id id
               :expected-tenant-id (identity-tenant-id identity)
               :actual-tenant-id (tenant-context-tenant-id tenant-context)
               :reason "Principal identity tenant does not match tenant context.")))
    (%ensure-member status +identity-statuses+ 'identity-invalid
                    "Principal status")
    (unless (or (null attributes) (%proper-plist-p attributes))
      (error 'identity-invalid
             :reason "Principal attributes must be NIL or a property list."))
    (unless (or (null trust-context) (%proper-plist-p trust-context))
      (error 'identity-invalid
             :reason "Principal trust-context must be NIL or a property list."))
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'identity-invalid
             :reason "Principal metadata must be NIL or a property list."))
    (unless (and (integerp version) (plusp version))
      (error 'identity-invalid
             :reason "Principal version must be a positive integer."))
    (setf (slot-value principal 'attributes)
          (%redact-plist (or attributes '()))
          (slot-value principal 'trust-context)
          (%redact-plist (or trust-context '()))
          (slot-value principal 'metadata)
          (%redact-plist (or metadata '())))))

(defun make-principal (&key id identity (principal-type :agent) tenant-context
                            attributes (status :active) trust-context
                            (version 1) metadata)
  "Create a validated PRINCIPAL record."
  (make-instance 'principal
                 :id id
                 :identity identity
                 :principal-type principal-type
                 :tenant-context tenant-context
                 :attributes attributes
                 :status status
                 :trust-context trust-context
                 :version version
                 :metadata metadata))

(defun principal-active-p (principal)
  "Return true when PRINCIPAL is active and not disabled."
  (check-type principal principal)
  (member (principal-status principal) '(:active :verified) :test #'eq))

(defun principal-data (principal)
  "Return a safe plist representation of PRINCIPAL."
  (check-type principal principal)
  (let ((identity (principal-identity principal))
        (tenant-context (principal-tenant-context principal)))
    (list :id (principal-id principal)
          :identity (and identity (identity-data identity))
          :principal-type (principal-type principal)
          :tenant-context (and tenant-context
                               (tenant-context-data tenant-context))
          :attributes (%redact-plist (principal-attributes principal))
          :status (principal-status principal)
          :trust-context (%redact-plist (principal-trust-context principal))
          :version (principal-version principal)
          :metadata (%redact-plist (principal-metadata principal)))))

(defun principal-to-plist (principal)
  "Return a persistence-safe plist representation of PRINCIPAL."
  (principal-data principal))

(defun principal-from-plist (data)
  "Reconstruct a PRINCIPAL from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data)
               (%safe-data-p data)
               (%identifier-p (getf data :id)))
    (error 'identity-invalid
           :reason (format nil "Principal snapshot must be a safe plist with an id, got ~S."
                           data)))
  (let* ((identity-data (getf data :identity))
         (identity (and identity-data (identity-from-plist identity-data)))
         (context-data (getf data :tenant-context))
         (tenant-context
           (and context-data
                (make-tenant-context
                 :tenant-id (getf context-data :tenant-id)
                 :tenant-epoch (or (getf context-data :tenant-epoch) 1)
                 :isolation-mode
                 (or (getf context-data :isolation-mode) :logical)
                 :policy-version
                 (or (getf context-data :policy-version) 0)
                 :trusted-creator
                 (or (getf context-data :trusted-creator) :identity-service)
                 :created-at (getf context-data :created-at)))))
    (make-principal
     :id (getf data :id)
     :identity identity
     :principal-type (or (getf data :principal-type) :agent)
     :tenant-context tenant-context
     :attributes (getf data :attributes)
     :status (or (getf data :status) :active)
     :trust-context (getf data :trust-context)
     :version (or (getf data :version) 1)
     :metadata (getf data :metadata))))

(defun %security-principal-for-context (principal tenant-context)
  (let* ((identity (principal-identity principal))
         (attributes (%redact-plist (principal-attributes principal)))
         (security-attributes
           (%merge-plists
            attributes
            (list :identity-principal-id (principal-id principal)
                  :identity-id (and identity (identity-id identity))
                  :tenant-id (and tenant-context
                                  (tenant-context-tenant-id tenant-context))
                  :tenant-epoch (and tenant-context
                                     (tenant-context-tenant-epoch tenant-context))
                  :isolation-mode (and tenant-context
                                       (tenant-context-isolation-mode tenant-context))
                  :tenant-policy-version
                  (and tenant-context
                       (tenant-context-policy-version tenant-context))
                  :trust-context
                  (%redact-plist (principal-trust-context principal))))))
    (make-security-principal
     :id (principal-id principal)
     :kind (principal-type principal)
     :attributes security-attributes)))

(defun principal-to-security-principal (principal)
  "Convert PRINCIPAL to an AILH-SECURITY SECURITY-PRINCIPAL.

Only safe attributes and verified tenant/trust metadata are forwarded; no
credential reference is ever included."
  (check-type principal principal)
  (%security-principal-for-context principal (principal-tenant-context principal)))

(defun make-security-request-for-principal
    (principal action &key resource context tool-id permission sandbox-policy
                          risk-level requires-approval-p metadata)
  "Build a SECURITY-REQUEST for PRINCIPAL using the security public protocol.

Tenant context and trust metadata are attached as safe metadata for policy
callbacks; authorization remains solely in AUTHORIZE-SECURITY-REQUEST."
  (check-type principal principal)
  (unless (principal-active-p principal)
    (error 'principal-disabled
           :principal-id (principal-id principal)
           :reason "Cannot create a security request for a disabled principal."))
  (let* ((tenant-context (principal-tenant-context principal))
         (derived-metadata
           (%merge-plists
            (%redact-plist metadata)
            (list :identity-principal-id (principal-id principal)
                  :tenant-id (and tenant-context
                                  (tenant-context-tenant-id tenant-context))
                  :tenant-epoch (and tenant-context
                                     (tenant-context-tenant-epoch tenant-context))
                  :isolation-mode (and tenant-context
                                       (tenant-context-isolation-mode tenant-context))
                  :tenant-policy-version
                  (and tenant-context
                       (tenant-context-policy-version tenant-context))))))
    (make-security-request
     :principal (principal-to-security-principal principal)
     :action action
     :resource resource
     :context context
     :tool-id tool-id
     :permission permission
     :sandbox-policy sandbox-policy
     :risk-level risk-level
     :requires-approval-p requires-approval-p
     :metadata derived-metadata)))
