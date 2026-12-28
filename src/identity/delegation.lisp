(in-package #:ailh-identity)

;;; Delegation records, chains, capability narrowing, and revocation

(defclass delegation ()
  ((id :initarg :id :reader delegation-id)
   (delegator :initarg :delegator :reader delegation-delegator)
   (delegate :initarg :delegate :reader delegation-delegate)
   (tenant-id :initarg :tenant-id :reader delegation-tenant-id)
   (parent-delegation-id :initarg :parent-delegation-id
                         :initform nil
                         :reader delegation-parent-id)
   (capability-reference :initarg :capability-reference
                         :reader delegation-capability-reference)
   (scope :initarg :scope :initform nil :reader delegation-scope)
   (constraints :initarg :constraints
                :initform nil
                :reader delegation-constraints)
   (max-depth :initarg :max-depth
              :initform 0
              :reader delegation-max-depth)
   (depth :initarg :depth
          :initform 1
          :reader delegation-depth)
   (expires-at :initarg :expires-at
               :initform nil
               :reader delegation-expires-at)
   (status :initarg :status
           :initform :active
           :accessor delegation-status)
   (created-at :initarg :created-at
               :initform nil
               :reader delegation-created-at)
   (revoked-at :initarg :revoked-at
               :initform nil
               :accessor delegation-revoked-at)
   (revocation-reason :initarg :revocation-reason
                      :initform nil
                      :accessor delegation-revocation-reason)
   (metadata :initarg :metadata
             :initform nil
             :accessor delegation-metadata)
   (version :initarg :version
            :initform 1
            :accessor delegation-version))
  (:documentation "RFC-0023 delegation relationship. Delegations are explicit,
tenant-scoped, max-depth-bounded grants derived from a parent capability via
monotonic narrowing; ancestor revocation invalidates all descendants."))

(defmethod initialize-instance :after ((delegation delegation) &key)
  (let ((id (delegation-id delegation))
        (delegator (delegation-delegator delegation))
        (delegate (delegation-delegate delegation))
        (tenant-id (delegation-tenant-id delegation))
        (parent-id (delegation-parent-id delegation))
        (capability-reference (delegation-capability-reference delegation))
        (scope (delegation-scope delegation))
        (constraints (delegation-constraints delegation))
        (max-depth (delegation-max-depth delegation))
        (depth (delegation-depth delegation))
        (expires-at (delegation-expires-at delegation))
        (status (delegation-status delegation))
        (created-at (delegation-created-at delegation))
        (metadata (delegation-metadata delegation)))
    (unless (%identifier-p id)
      (error 'delegation-invalid
             :reason "Delegation id must be an identifier."))
    (unless (%identifier-p delegator)
      (error 'delegation-invalid
             :reason "Delegation delegator must be an identifier."))
    (unless (%identifier-p delegate)
      (error 'delegation-invalid
             :reason "Delegation delegate must be an identifier."))
    (when (equal delegator delegate)
      (error 'delegation-invalid
             :reason "Delegation delegator and delegate must differ."))
    (unless (%identifier-p tenant-id)
      (error 'delegation-invalid
             :reason "Delegation tenant-id must be an identifier."))
    (when (and parent-id (not (%identifier-p parent-id)))
      (error 'delegation-invalid
             :reason "Delegation parent id must be NIL or an identifier."))
    (unless (or (%identifier-p capability-reference)
                (typep capability-reference 'capability))
      (error 'delegation-invalid
             :reason "Delegation capability-reference must be a capability or identifier."))
    (unless (and (integerp max-depth) (not (minusp max-depth)))
      (error 'delegation-invalid
             :reason "Delegation max-depth must be a non-negative integer."))
    (unless (and (integerp depth) (plusp depth))
      (error 'delegation-invalid
             :reason "Delegation depth must be a positive integer."))
    (when (> depth max-depth)
      (error 'delegation-depth-exceeded
             :reason (format nil "Delegation depth ~D exceeds max-depth ~D."
                             depth max-depth)))
    (%normalize-optional-time expires-at "Delegation expires-at")
    (%ensure-member status +delegation-statuses+ 'delegation-invalid
                    "Delegation status")
    (when (and created-at (not (%time-value-p created-at)))
      (error 'delegation-invalid
             :reason "Delegation created-at must be NIL or a non-negative real."))
    (unless (or (null scope) (%proper-plist-p scope) (%proper-list-p scope))
      (error 'delegation-invalid
             :reason "Delegation scope must be NIL, a list, or a property list."))
    (unless (or (null constraints) (%proper-plist-p constraints))
      (error 'delegation-invalid
             :reason "Delegation constraints must be NIL or a property list."))
    (unless (or (null metadata) (%proper-plist-p metadata))
      (error 'delegation-invalid
             :reason "Delegation metadata must be NIL or a property list."))
    (setf (slot-value delegation 'scope) (%redact-value (copy-tree scope))
          (slot-value delegation 'constraints)
          (%redact-plist (or constraints '()))
          (slot-value delegation 'metadata)
          (%redact-plist (or metadata '()))
          (slot-value delegation 'created-at)
          (or created-at (platform-universal-time)))))

(defun make-delegation
    (&key id delegator delegate tenant-id parent-delegation-id
          capability-reference scope constraints (max-depth 1) (depth 1)
          expires-at (status :active) created-at revoked-at
          revocation-reason metadata (version 1))
  "Create a validated DELEGATION record."
  (let ((reference (if (typep capability-reference 'capability)
                       (capability-id capability-reference)
                       capability-reference)))
    (make-instance 'delegation
                   :id id
                   :delegator delegator
                   :delegate delegate
                   :tenant-id tenant-id
                   :parent-delegation-id parent-delegation-id
                   :capability-reference reference
                   :scope scope
                   :constraints constraints
                   :max-depth max-depth
                   :depth depth
                   :expires-at expires-at
                   :status status
                   :created-at created-at
                   :revoked-at revoked-at
                   :revocation-reason revocation-reason
                   :metadata metadata
                   :version version)))

(defun delegation-active-p (delegation &key (now (platform-universal-time)))
  "Return true when DELEGATION itself is active/accepted and unexpired."
  (check-type delegation delegation)
  (and (member (delegation-status delegation) '(:active :accepted) :test #'eq)
       (or (null (delegation-expires-at delegation))
           (< now (delegation-expires-at delegation)))))

(defun delegation-data (delegation)
  "Return a safe plist representation of DELEGATION."
  (check-type delegation delegation)
  (list :id (delegation-id delegation)
        :delegator (delegation-delegator delegation)
        :delegate (delegation-delegate delegation)
        :tenant-id (delegation-tenant-id delegation)
        :parent-delegation-id (delegation-parent-id delegation)
        :capability-reference (delegation-capability-reference delegation)
        :scope (%redact-value (delegation-scope delegation))
        :constraints (%redact-plist (delegation-constraints delegation))
        :max-depth (delegation-max-depth delegation)
        :depth (delegation-depth delegation)
        :expires-at (delegation-expires-at delegation)
        :status (delegation-status delegation)
        :created-at (delegation-created-at delegation)
        :revoked-at (delegation-revoked-at delegation)
        :revocation-reason (delegation-revocation-reason delegation)
        :metadata (%redact-plist (delegation-metadata delegation))
        :version (delegation-version delegation)))

(defun delegation-to-plist (delegation)
  "Return a persistence-safe plist representation of DELEGATION."
  (delegation-data delegation))

(defun delegation-from-plist (data)
  "Reconstruct a DELEGATION from DATA, failing closed on malformed data."
  (unless (and (%proper-plist-p data)
               (%safe-data-p data)
               (%identifier-p (getf data :id))
               (%identifier-p (getf data :delegator))
               (%identifier-p (getf data :delegate))
               (%identifier-p (getf data :tenant-id)))
    (error 'delegation-invalid
           :reason (format nil "Delegation snapshot must be a safe plist with ids, got ~S."
                           data)))
  (make-delegation
   :id (getf data :id)
   :delegator (getf data :delegator)
   :delegate (getf data :delegate)
   :tenant-id (getf data :tenant-id)
   :parent-delegation-id (getf data :parent-delegation-id)
   :capability-reference (getf data :capability-reference)
   :scope (getf data :scope)
   :constraints (getf data :constraints)
   :max-depth (or (getf data :max-depth) 1)
   :depth (or (getf data :depth) 1)
   :expires-at (getf data :expires-at)
   :status (or (getf data :status) :active)
   :created-at (getf data :created-at)
   :revoked-at (getf data :revoked-at)
   :revocation-reason (getf data :revocation-reason)
   :metadata (getf data :metadata)
   :version (or (getf data :version) 1)))

(defgeneric revoke-delegations-for-principal (service principal &key reason)
  (:documentation "Revoke all active delegations where PRINCIPAL is delegator
or delegate, propagating revocation to descendants."))

(defgeneric revoke-delegations-for-tenant (service tenant-id &key reason)
  (:documentation "Revoke all active delegations in TENANT-ID, including all
descendant hops."))

(defclass delegation-chain ()
  ((id :initarg :id :initform nil :reader delegation-chain-id)
   (delegations :initarg :delegations :initform nil
                :reader delegation-chain-delegations)
   (principals :initarg :principals :initform nil
               :reader delegation-chain-principals)
   (capability-references :initarg :capability-references
                          :initform nil
                          :reader delegation-chain-capability-references)
   (depth :initarg :depth :initform 0 :reader delegation-chain-depth))
  (:documentation "Resolved root-to-leaf delegation chain with each hop's
verified delegation record and capability reference."))

(defun make-delegation-chain (&key id delegations principals
                                  capability-references depth)
  "Create a DELEGATION-CHAIN from ordered DELEGATIONS."
  (let ((ordered (copy-list delegations)))
    (make-instance 'delegation-chain
                   :id (or id (%new-id "delegation-chain"))
                   :delegations ordered
                   :principals (or (copy-list principals)
                                   (when ordered
                                     (append (list (delegation-delegator (first ordered)))
                                             (mapcar #'delegation-delegate ordered))))
                   :capability-references
                   (or (copy-list capability-references)
                       (mapcar #'delegation-capability-reference ordered))
                   :depth (or depth (length ordered)))))

(defun delegation-chain-data (chain)
  "Return a safe plist representation of DELEGATION-CHAIN."
  (check-type chain delegation-chain)
  (list :id (delegation-chain-id chain)
        :delegations (mapcar #'delegation-data
                             (delegation-chain-delegations chain))
        :principals (copy-list (delegation-chain-principals chain))
        :capability-references
        (copy-list (delegation-chain-capability-references chain))
        :depth (delegation-chain-depth chain)))

(defun %scope-options-p (scope)
  (and (%proper-plist-p scope)
       (some (lambda (key)
               (member key '(:actions :resources :constraints
                             :child-capability-id)
                       :test #'eq))
             (%plist-keys scope))))

(defun %scope-actions (scope parent-actions)
  (cond
    ((null scope) (copy-list parent-actions))
    ((and (%scope-options-p scope)
          (member :actions (%plist-keys scope) :test #'eq))
     (or (copy-list (getf scope :actions))
         (copy-list parent-actions)))
    ((%scope-options-p scope)
     (copy-list parent-actions))
    ((%proper-list-p scope)
     (copy-list scope))
    (t (error 'delegation-invalid
              :reason "Delegation/capability scope must be NIL, a list, or a plist."))))

(defun %scope-resource (scope parent-resource)
  (if (and (%scope-options-p scope)
           (member :resources (%plist-keys scope) :test #'eq))
      (copy-tree (getf scope :resources))
      (copy-tree parent-resource)))

(defun %resource-subset-p (child parent)
  (cond
    ((or (eq parent :all) (equal parent '*)) t)
    ((or (eq child :all) (equal child '*)) nil)
    ((equal child parent) t)
    ((and (%proper-list-p child) (%proper-list-p parent))
     (every (lambda (item)
              (or (equal item parent)
                  (member item parent :test #'equal)))
            child))
    ((%proper-list-p parent)
     (member child parent :test #'equal))
    (t nil)))

(defun %merge-narrow-constraints (parent child)
  (let ((result (copy-tree (or parent '()))))
    (loop for (key value) on child by #'cddr
          do (let ((existing-p (not (null (member key (%plist-keys result)
                                                     :test #'eq)))))
               (when existing-p
                 (let ((existing (getf result key)))
                   (unless (or (equal value existing)
                               (and (%proper-list-p value)
                                    (%proper-list-p existing)
                                    (every (lambda (item)
                                             (member item existing :test #'equal))
                                           value)))
                     (error 'delegation-scope-exceeded
                            :reason (format nil "Delegation constraint ~S broadens parent value ~S to ~S."
                                            key existing value)))))
               (setf (getf result key) value)))
    result))

(defun narrow-capability (capability scope &key constraints expires-at parent-id
                                                issuer subject metadata
                                                delegation-policy)
  "Return a new CAPABILITY narrowed by SCOPE/CONSTRAINTS/EXPIRES-AT.

Capability narrowing is monotonic: actions, resource, constraints, expiry, and
delegation depth can only stay equal or narrow. Any broadening signals
DELEGATION-SCOPE-EXCEEDED."
  (check-type capability capability)
  (let* ((parent-actions (capability-actions capability))
         (requested-actions (%normalize-actions
                             (%scope-actions scope parent-actions)
                             "Narrowed capability actions"))
         (parent-resource (capability-resource capability))
         (narrowed-resource (%scope-resource scope parent-resource))
         (parent-constraints (capability-constraints capability))
         (scope-constraints (and (%scope-options-p scope)
                                 (member :constraints (%plist-keys scope)
                                         :test #'eq)
                                 (getf scope :constraints)))
         (narrowed-constraints
           (%merge-narrow-constraints
            parent-constraints
            (%merge-narrow-constraints scope-constraints constraints)))
         (parent-expires (capability-expires-at capability))
         (narrowed-expires (or expires-at parent-expires))
         (parent-policy (capability-delegation-policy capability))
         (narrowed-policy
           (if delegation-policy
               delegation-policy
               (let ((copy (copy-tree parent-policy)))
                 (when (and (integerp (getf copy :max-depth))
                            (plusp (getf copy :max-depth)))
                   (setf (getf copy :max-depth)
                         (1- (getf copy :max-depth))))
                 copy))))
    (unless (%actions-subset-p requested-actions parent-actions)
      (error 'delegation-scope-exceeded
             :reason (format nil "Narrowed actions ~S exceed parent actions ~S."
                             requested-actions parent-actions)))
    (unless (%resource-subset-p narrowed-resource parent-resource)
      (error 'delegation-scope-exceeded
             :reason (format nil "Narrowed resource ~S exceeds parent resource ~S."
                             narrowed-resource parent-resource)))
    (when (and parent-expires
               (or (null narrowed-expires)
                   (> narrowed-expires parent-expires)))
      (error 'delegation-scope-exceeded
             :reason "Narrowed capability expiry exceeds parent expiry."))
    (make-capability
     :id (or (and (%scope-options-p scope)
                  (getf scope :child-capability-id))
             (%new-id "cap"))
     :issuer (or issuer (capability-issuer capability))
     :subject (or subject (capability-subject capability))
     :resource narrowed-resource
     :actions requested-actions
     :constraints narrowed-constraints
     :issued-at (platform-universal-time)
     :expires-at narrowed-expires
     :delegation-policy narrowed-policy
     :parent-id (or parent-id (capability-id capability))
     :revocation-policy (capability-revocation-policy capability)
     :metadata (%merge-plists
                (list :narrowed-from (capability-id capability))
                (%redact-plist metadata)))))

(defun capability-narrowed-p (parent child)
  "Return true when CHILD is equal-or-narrower than PARENT."
  (and (typep parent 'capability)
       (typep child 'capability)
       (%actions-subset-p (capability-actions child)
                          (capability-actions parent))
       (%resource-subset-p (capability-resource child)
                           (capability-resource parent))
       (or (null (capability-expires-at parent))
           (and (capability-expires-at child)
                (<= (capability-expires-at child)
                    (capability-expires-at parent))))
       (handler-case
           (progn
             (%merge-narrow-constraints (capability-constraints parent)
                                        (capability-constraints child))
             t)
         (delegation-invalid () nil))))
