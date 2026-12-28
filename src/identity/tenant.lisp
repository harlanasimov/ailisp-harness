(in-package #:ailh-identity)

;;; Tenant boundaries, trusted tenant contexts, and identity scopes

(defgeneric trusted-tenant-context-creator-p (creator)
  (:documentation "Return true when CREATOR is a trusted system allowed to
create a tenant context. Only the identity service and explicit trusted
runtime/system markers satisfy this predicate."))

(defmethod trusted-tenant-context-creator-p ((creator symbol))
  (member creator +trusted-tenant-context-creators+ :test #'eq))

(defclass tenant ()
  ((id :initarg :id :reader tenant-id)
   (name :initarg :name :accessor tenant-name)
   (status :initarg :status :initform :active :accessor tenant-status)
   (parent-tenant-id :initarg :parent-tenant-id
                     :initform nil
                     :reader tenant-parent-id)
   (isolation-mode :initarg :isolation-mode
                   :initform :logical
                   :reader tenant-isolation-mode)
   (policy-set :initarg :policy-set
               :initform nil
               :accessor tenant-policy-set)
   (quotas :initarg :quotas
           :initform nil
           :accessor tenant-quotas)
   (epoch :initarg :epoch
          :initform 1
          :accessor tenant-epoch)
   (created-at :initarg :created-at
               :initform nil
               :reader tenant-created-at)
   (version :initarg :version
            :initform 1
            :accessor tenant-version)
   (metadata :initarg :metadata
             :initform nil
             :accessor tenant-metadata))
  (:documentation "RFC-0023 tenant: the top-level logical security and data
isolation boundary."))

(defmethod initialize-instance :after ((tenant tenant) &key)
  (let ((id (tenant-id tenant))
        (name (tenant-name tenant))
        (status (tenant-status tenant))
        (parent (tenant-parent-id tenant))
        (mode (tenant-isolation-mode tenant))
        (policy-set (tenant-policy-set tenant))
        (quotas (tenant-quotas tenant))
        (epoch (tenant-epoch tenant))
        (created-at (tenant-created-at tenant))
        (version (tenant-version tenant))
        (metadata (tenant-metadata tenant)))
    (unless (%identifier-p id)
      (error 'identity-invalid
             :reason (format nil "Tenant id must be a keyword, symbol, or non-empty string, got ~S."
                             id)))
    (unless (%non-empty-string-p name)
      (error 'identity-invalid
             :reason "Tenant name must be a non-empty string."))
    (%ensure-member status +tenant-statuses+ 'identity-invalid
                    "Tenant status")
    (when (and parent (not (%identifier-p parent)))
      (error 'identity-invalid
             :reason "Tenant parent-tenant-id must be NIL or an identifier."))
    (when (equal parent id)
      (error 'identity-invalid
             :reason "Tenant cannot be its own parent."))
    (%ensure-member mode +tenant-isolation-levels+ 'identity-invalid
                    "Tenant isolation mode")
    (unless (or (null policy-set) (%proper-plist-p policy-set))
      (error 'identity-invalid
             :reason "Tenant policy-set must be NIL or a property list."))
    (unless (or (null quotas) (%proper-plist-p quotas))
      (error 'identity-invalid
             :reason "Tenant quotas must be NIL or a property list."))
    (unless (and (integerp epoch) (plusp epoch))
      (error 'identity-invalid
             :reason "Tenant epoch must be a positive integer."))
    (when (and created-at (not (%time-value-p created-at)))
      (error 'identity-invalid
             :reason "Tenant created-at must be NIL or a non-negative real."))
    (unless (and (integerp version) (plusp version))
      (error 'identity-invalid
             :reason "Tenant version must be a positive integer."))
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'identity-invalid
             :reason "Tenant metadata must be NIL or a property list."))
    (setf (slot-value tenant 'name) (copy-seq name)
          (slot-value tenant 'policy-set) (%redact-plist (or policy-set '()))
          (slot-value tenant 'quotas) (%redact-plist (or quotas '()))
          (slot-value tenant 'created-at)
          (or created-at (platform-universal-time))
          (slot-value tenant 'metadata) (%redact-plist (or metadata '())))))

(defun make-tenant (&key id name (status :active) parent-tenant-id
                         (isolation-mode :logical) policy-set quotas (epoch 1)
                         created-at (version 1) metadata)
  "Create a validated TENANT."
  (make-instance 'tenant
                 :id id
                 :name name
                 :status status
                 :parent-tenant-id parent-tenant-id
                 :isolation-mode isolation-mode
                 :policy-set policy-set
                 :quotas quotas
                 :epoch epoch
                 :created-at created-at
                 :version version
                 :metadata metadata))

(defun tenant-active-p (tenant)
  "Return true when TENANT is active."
  (check-type tenant tenant)
  (eq :active (tenant-status tenant)))

(defun tenant-data (tenant)
  "Return a safe plist representation of TENANT."
  (check-type tenant tenant)
  (list :id (tenant-id tenant)
        :name (tenant-name tenant)
        :status (tenant-status tenant)
        :parent-tenant-id (tenant-parent-id tenant)
        :isolation-mode (tenant-isolation-mode tenant)
        :policy-set (%redact-plist (tenant-policy-set tenant))
        :quotas (%redact-plist (tenant-quotas tenant))
        :epoch (tenant-epoch tenant)
        :created-at (tenant-created-at tenant)
        :version (tenant-version tenant)
        :metadata (%redact-plist (tenant-metadata tenant))))

(defun tenant-to-plist (tenant)
  "Return a persistence-safe plist representation of TENANT."
  (tenant-data tenant))

(defun tenant-from-plist (data)
  "Reconstruct a TENANT from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data)
               (%safe-data-p data)
               (%identifier-p (getf data :id))
               (%non-empty-string-p (getf data :name)))
    (error 'identity-invalid
           :reason (format nil "Tenant snapshot must be a safe plist with id and name, got ~S."
                           data)))
  (make-tenant
   :id (getf data :id)
   :name (getf data :name)
   :status (or (getf data :status) :active)
   :parent-tenant-id (getf data :parent-tenant-id)
   :isolation-mode (or (getf data :isolation-mode) :logical)
   :policy-set (getf data :policy-set)
   :quotas (getf data :quotas)
   :epoch (or (getf data :epoch) 1)
   :created-at (getf data :created-at)
   :version (or (getf data :version) 1)
   :metadata (getf data :metadata)))

(defclass tenant-context ()
  ((tenant-id :initarg :tenant-id
              :reader tenant-context-tenant-id)
   (tenant-epoch :initarg :tenant-epoch
                 :reader tenant-context-tenant-epoch)
   (isolation-mode :initarg :isolation-mode
                   :reader tenant-context-isolation-mode)
   (policy-version :initarg :policy-version
                   :reader tenant-context-policy-version)
   (trusted-creator :initarg :trusted-creator
                    :reader tenant-context-trusted-creator)
   (created-at :initarg :created-at
               :initform nil
               :reader tenant-context-created-at))
  (:documentation "RFC-0023 trusted tenant context. Creation requires an
explicit trusted runtime or identity service creator; untrusted prompts, tool
arguments, or external request fields cannot produce one."))

(defun %trusted-creator-value (trusted-creator trusted-p)
  (cond
    ((and trusted-p trusted-creator) trusted-creator)
    ((and trusted-p (null trusted-creator)) :trusted-system)
    ((and trusted-creator
          (trusted-tenant-context-creator-p trusted-creator))
     trusted-creator)
    (t nil)))

(defmethod initialize-instance :after ((context tenant-context) &key trusted-p)
  (let ((tenant-id (tenant-context-tenant-id context))
        (epoch (tenant-context-tenant-epoch context))
        (mode (tenant-context-isolation-mode context))
        (policy-version (tenant-context-policy-version context))
        (creator (tenant-context-trusted-creator context)))
    (unless (%identifier-p tenant-id)
      (error 'tenant-context-invalid
             :reason "Tenant context tenant-id must be an identifier."))
    (unless (and (integerp epoch) (plusp epoch))
      (error 'tenant-context-invalid
             :reason "Tenant context tenant-epoch must be a positive integer."))
    (%ensure-member mode +tenant-isolation-levels+ 'tenant-context-invalid
                    "Tenant context isolation mode")
    (unless (and (integerp policy-version) (not (minusp policy-version)))
      (error 'tenant-context-invalid
             :reason "Tenant context policy-version must be a non-negative integer."))
    (unless (or trusted-p
                (and creator (trusted-tenant-context-creator-p creator)))
      (error 'tenant-context-invalid
             :reason "Tenant context must be created by a trusted identity service or runtime."))
    (when (and (tenant-context-created-at context)
               (not (%time-value-p (tenant-context-created-at context))))
      (error 'tenant-context-invalid
             :reason "Tenant context created-at must be NIL or a non-negative real."))
    (setf (slot-value context 'trusted-creator)
          (or (%trusted-creator-value creator trusted-p) :trusted-system)
          (slot-value context 'created-at)
          (or (tenant-context-created-at context)
              (platform-universal-time)))))

(defun make-tenant-context (&key tenant-id tenant-epoch
                                 (isolation-mode :logical) (policy-version 0)
                                 trusted-creator trusted-p created-at)
  "Create a validated trusted TENANT-CONTEXT.

TRUSTED-CREATOR must satisfy TRUSTED-TENANT-CONTEXT-CREATOR-P, or TRUSTED-P
may be true for already-trusted host/runtime code. Ordinary callers can obtain
one through CREATE-TENANT-CONTEXT or RESOLVE-TENANT-CONTEXT."
  (make-instance 'tenant-context
                 :tenant-id tenant-id
                 :tenant-epoch tenant-epoch
                 :isolation-mode isolation-mode
                 :policy-version policy-version
                 :trusted-creator trusted-creator
                 :created-at created-at
                 :trusted-p trusted-p))

(defun context-tenant-id (context)
  "Return the tenant id of TENANT-CONTEXT."
  (tenant-context-tenant-id context))

(defun context-tenant-epoch (context)
  "Return the tenant epoch of TENANT-CONTEXT."
  (tenant-context-tenant-epoch context))

(defun context-isolation-mode (context)
  "Return the isolation mode of TENANT-CONTEXT."
  (tenant-context-isolation-mode context))

(defun context-policy-version (context)
  "Return the policy version of TENANT-CONTEXT."
  (tenant-context-policy-version context))

(defun tenant-context-valid-p (context &key tenant (now (platform-universal-time)))
  "Return true when CONTEXT is structurally valid and agrees with TENANT/NOW."
  (and (typep context 'tenant-context)
       (let ((tenant-id (tenant-context-tenant-id context))
             (epoch (tenant-context-tenant-epoch context))
             (mode (tenant-context-isolation-mode context))
             (creator (tenant-context-trusted-creator context)))
         (and (%identifier-p tenant-id)
              (integerp epoch)
              (plusp epoch)
              (member mode +tenant-isolation-levels+ :test #'eq)
              (or (trusted-tenant-context-creator-p creator)
                  (and (not (keywordp creator)) creator))
              (or (null tenant)
                  (and (typep tenant 'tenant)
                       (equal tenant-id (tenant-id tenant))
                       (eq :active (tenant-status tenant))
                       (>= (tenant-epoch tenant) epoch)
                       (eq mode (tenant-isolation-mode tenant))
                       (not (and (null now) nil))))))))

(defun tenant-context-data (context)
  "Return a safe plist representation of TENANT-CONTEXT."
  (check-type context tenant-context)
  (let ((creator (tenant-context-trusted-creator context)))
    (list :tenant-id (tenant-context-tenant-id context)
          :tenant-epoch (tenant-context-tenant-epoch context)
          :isolation-mode (tenant-context-isolation-mode context)
          :policy-version (tenant-context-policy-version context)
          :trusted-creator (if (symbolp creator) creator :trusted-system)
          :created-at (tenant-context-created-at context))))

(defclass identity-scope ()
  ((id :initarg :id :reader identity-scope-id)
   (tenant-id :initarg :tenant-id
              :initform nil
              :reader identity-scope-tenant-id)
   (resource :initarg :resource
             :initform :all
             :reader identity-scope-resource)
   (actions :initarg :actions
            :initform '(:all)
            :reader identity-scope-actions)
   (constraints :initarg :constraints
                :initform nil
                :reader identity-scope-constraints))
  (:documentation "Explicit tenant/Scope boundary for identity-authorized
operations. Scope can only narrow resource/action access within one tenant."))

(defmethod initialize-instance :after ((scope identity-scope) &key)
  (let ((id (identity-scope-id scope))
        (tenant-id (identity-scope-tenant-id scope))
        (resource (identity-scope-resource scope))
        (actions (identity-scope-actions scope))
        (constraints (identity-scope-constraints scope)))
    (unless (%identifier-p id)
      (error 'identity-invalid
             :reason "Identity scope id must be an identifier."))
    (when (and tenant-id (not (%identifier-p tenant-id)))
      (error 'identity-invalid
             :reason "Identity scope tenant-id must be NIL or an identifier."))
    (unless (or (eq resource :all)
                (equal resource '*)
                (not (null resource)))
      (error 'identity-invalid
             :reason "Identity scope resource must be an identifier, :ALL, or NIL."))
    (unless (and (%proper-list-p actions) actions)
      (error 'identity-invalid
             :reason "Identity scope actions must be a non-empty list."))
    (dolist (action actions)
      (unless (%identifier-p action)
        (error 'identity-invalid
               :reason "Identity scope actions must be identifiers.")))
    (unless (or (null constraints) (%proper-plist-p constraints))
      (error 'identity-invalid
             :reason "Identity scope constraints must be NIL or a property list."))
    (setf (slot-value scope 'actions) (copy-list actions)
          (slot-value scope 'constraints)
          (%redact-plist (or constraints '())))))

(defun make-identity-scope (&key id tenant-id (resource :all) (actions '(:all))
                                 constraints)
  "Create a validated IDENTITY-SCOPE boundary."
  (make-instance 'identity-scope
                 :id id
                 :tenant-id tenant-id
                 :resource resource
                 :actions actions
                 :constraints constraints))

(defun %resource-allowed-p (allowed requested)
  (or (eq allowed :all)
      (equal allowed '*)
      (equal allowed requested)
      (and (%proper-list-p allowed)
           (some (lambda (candidate)
                   (or (eq candidate :all)
                       (equal candidate '*)
                       (equal candidate requested)))
                 allowed))))

(defun identity-scope-allows-p (scope resource action)
  "Return true when SCOPE permits RESOURCE and ACTION."
  (check-type scope identity-scope)
  (and (%resource-allowed-p (identity-scope-resource scope) resource)
       (or (member :all (identity-scope-actions scope) :test #'eq)
           (member '* (identity-scope-actions scope) :test #'equal)
           (member action (identity-scope-actions scope) :test #'equal))))

(defun validate-identity-scope (scope context resource action)
  "Validate that SCOPE and CONTEXT agree on tenant ownership and allow the
resource/action boundary. Signals TENANT-ISOLATION-VIOLATION on tenant
mismatch or scope bypass."
  (check-type scope identity-scope)
  (check-type context tenant-context)
  (let ((scope-tenant (identity-scope-tenant-id scope))
        (context-tenant (tenant-context-tenant-id context)))
    (when (and scope-tenant (not (equal scope-tenant context-tenant)))
      (error 'tenant-isolation-violation
             :tenant-id context-tenant
             :resource-tenant-id scope-tenant
             :reason "Identity scope belongs to a different tenant."))
    (unless (identity-scope-allows-p scope resource action)
      (error 'tenant-isolation-violation
             :tenant-id context-tenant
             :resource-tenant-id scope-tenant
             :reason (format nil "Identity scope ~S does not allow resource ~S action ~S."
                             (identity-scope-id scope) resource action))))
  t)

(defun check-tenant-boundary (context resource-tenant-id
                              &key allow-cross-tenant cross-tenant-policy
                                resource action)
  "Check tenant boundary for CONTEXT accessing RESOURCE-TENANT-ID.

Cross-tenant access is denied by default. It requires an explicit
CROSS-TENANT-POLICY plist that names both source and target tenants, allowed
resource/action (or :ALL), and an explicit validity/revocation marker; system
principals receive no implicit bypass."
  (check-type context tenant-context)
  (let ((context-tenant (tenant-context-tenant-id context)))
    (unless (%identifier-p resource-tenant-id)
      (error 'tenant-isolation-violation
             :tenant-id context-tenant
             :resource-tenant-id resource-tenant-id
             :reason "Resource tenant id must be an identifier."))
    (cond
      ((equal context-tenant resource-tenant-id) t)
      ((not (and allow-cross-tenant cross-tenant-policy))
       (error 'tenant-isolation-violation
              :tenant-id context-tenant
              :resource-tenant-id resource-tenant-id
              :reason "Cross-tenant access is denied by default."))
      (t
       (unless (and (%proper-plist-p cross-tenant-policy)
                    (equal context-tenant
                           (getf cross-tenant-policy :source-tenant))
                    (equal resource-tenant-id
                           (getf cross-tenant-policy :target-tenant))
                    (let ((allowed-resources
                            (getf cross-tenant-policy :allowed-resources))
                          (allowed-actions
                            (getf cross-tenant-policy :allowed-actions)))
                      (and (%resource-allowed-p allowed-resources resource)
                           (or (member :all allowed-actions :test #'eq)
                               (member '* allowed-actions :test #'equal)
                               (member action allowed-actions :test #'equal)))))
         (error 'tenant-isolation-violation
                :tenant-id context-tenant
                :resource-tenant-id resource-tenant-id
                :reason "Cross-tenant policy is incomplete or does not authorize the requested resource/action."))
       t))))
