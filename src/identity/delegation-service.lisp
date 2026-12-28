(in-package #:ailh-identity)

;;; Delegation service operations: chains, narrowing, ancestor revocation

(defun %delegation-lookup (service delegation-or-id)
  (cond
    ((typep delegation-or-id 'delegation)
     (with-lock ((%identity-service-lock service))
       (or (gethash (delegation-id delegation-or-id)
                    (%identity-service-delegations service))
           delegation-or-id)))
    (t (with-lock ((%identity-service-lock service))
         (gethash delegation-or-id (%identity-service-delegations service))))))

(defun %require-delegation (service delegation-or-id)
  (or (%delegation-lookup service delegation-or-id)
      (error 'delegation-invalid
             :reason (format nil "Delegation ~S is not registered."
                             (if (typep delegation-or-id 'delegation)
                                 (delegation-id delegation-or-id)
                                 delegation-or-id)))))

(defun %resolve-capability-object (service capability-or-id)
  (cond
    ((typep capability-or-id 'capability) capability-or-id)
    ((and capability-or-id
          (identity-service-security-manager service)
          (find-capability (identity-service-security-manager service)
                           capability-or-id)))
    (t
     (error 'delegation-invalid
            :reason (format nil "Delegation capability ~S is not available."
                            (if (typep capability-or-id 'capability)
                                (capability-id capability-or-id)
                                capability-or-id))))))

(defun %principal-tenant-id (principal)
  (let ((context (principal-tenant-context principal)))
    (cond
      (context (tenant-context-tenant-id context))
      ((principal-identity principal)
       (identity-tenant-id (principal-identity principal)))
      (t nil))))

(defun %delegation-option (options key default)
  (let ((position (position key options :test #'eq)))
    (if position
        (nth (1+ position) options)
        default)))

(defun %delegation-chain-records (service delegation)
  (let ((chain '())
        (seen (make-hash-table :test #'equal))
        (current delegation))
    (loop
      (when (gethash (delegation-id current) seen)
        (error 'delegation-chain-invalid
               :reason "Delegation chain contains a cycle."))
      (setf (gethash (delegation-id current) seen) t)
      (push current chain)
      (let ((parent-id (delegation-parent-id current)))
        (unless parent-id
          (return chain))
        (let ((parent (with-lock ((%identity-service-lock service))
                        (gethash parent-id
                                 (%identity-service-delegations service)))))
          (unless parent
            (error 'delegation-chain-invalid
                   :reason (format nil "Delegation parent ~S is missing." parent-id)))
          (setf current parent))))))

(defun validate-delegation (service delegation-or-id
                            &key request-context
                              (now (platform-universal-time)))
  "Validate DELEGATION-OR-ID, including its full ancestor chain, max depth,
tenant alignment, expiry, and ancestor revocation propagation."
  (check-type service identity-service)
  (let* ((delegation (%require-delegation service delegation-or-id))
         (chain (%delegation-chain-records service delegation))
         (root (first chain)))
    (unless (member (delegation-status delegation) '(:active :accepted) :test #'eq)
      (if (eq (delegation-status delegation) :revoked)
          (error 'delegation-revoked
                 :delegation-id (delegation-id delegation)
                 :reason (or (delegation-revocation-reason delegation)
                             "Delegation is revoked."))
          (error 'delegation-invalid
                 :reason (format nil "Delegation ~S has status ~S."
                                 (delegation-id delegation)
                                 (delegation-status delegation)))))
    (when (and (delegation-expires-at delegation)
               (>= now (delegation-expires-at delegation)))
      (error 'delegation-invalid
             :reason "Delegation is expired."))
    (dolist (record chain)
      (when (or (eq (delegation-status record) :revoked)
                (delegation-revoked-at record))
        (error 'delegation-revoked
               :delegation-id (delegation-id delegation)
               :ancestor-id (delegation-id record)
               :reason (or (delegation-revocation-reason record)
                           "An ancestor delegation is revoked.")))
      (unless (member (delegation-status record) '(:active :accepted) :test #'eq)
        (error 'delegation-invalid
               :reason (format nil "Ancestor delegation ~S has status ~S."
                               (delegation-id record)
                               (delegation-status record))))
      (when (and (delegation-expires-at record)
                 (>= now (delegation-expires-at record)))
        (error 'delegation-invalid
               :reason (format nil "Ancestor delegation ~S is expired."
                               (delegation-id record))))
      (when (> (delegation-depth record) (delegation-max-depth record))
        (error 'delegation-depth-exceeded
               :reason (format nil "Delegation ~S depth ~D exceeds max-depth ~D."
                               (delegation-id record)
                               (delegation-depth record)
                               (delegation-max-depth record)))))
    (when (> (length chain) (delegation-max-depth root))
      (error 'delegation-depth-exceeded
             :reason "Delegation chain exceeds root max-depth."))
    (when request-context
      (let ((expected-tenant
              (cond
                ((typep request-context 'tenant-context)
                 (tenant-context-tenant-id request-context))
                ((%proper-plist-p request-context)
                 (getf request-context :tenant-id))
                (t nil))))
        (when (and expected-tenant
                   (not (equal expected-tenant (delegation-tenant-id delegation))))
          (error 'tenant-isolation-violation
                 :tenant-id expected-tenant
                 :resource-tenant-id (delegation-tenant-id delegation)
                 :reason "Delegation belongs to a different tenant.")))
      (when (and (%proper-plist-p request-context)
                 (getf request-context :principal)
                 (not (equal (getf request-context :principal)
                             (delegation-delegate delegation))))
        (error 'delegation-invalid
               :reason "Request principal does not match delegation delegate.")))
    delegation))

(defun resolve-delegation-chain (service delegation-or-id)
  "Resolve the complete root-to-leaf DELEGATION-CHAIN for DELEGATION-OR-ID."
  (check-type service identity-service)
  (let* ((delegation (%require-delegation service delegation-or-id))
         (records (%delegation-chain-records service delegation))
         (root (first records)))
    (dolist (record records)
      (when (> (delegation-depth record) (delegation-max-depth record))
        (error 'delegation-depth-exceeded
               :reason "Delegation chain exceeds max-depth.")))
    (when (> (length records) (delegation-max-depth root))
      (error 'delegation-depth-exceeded
             :reason "Delegation chain exceeds root max-depth."))
    (make-delegation-chain :delegations records)))

(defun create-delegation (service delegator delegate capability scope
                          &rest options)
  "Create a validated DELEGATION from DELEGATOR to DELEGATE over CAPABILITY.

SCOPE and constraints can only narrow CAPABILITY; max-depth is enforced across
the chain and revoking an ancestor revokes every descendant. OPTIONS accepts
keyword arguments :constraints, :max-depth, :expires-at, :id, :tenant-id,
:parent-delegation-id, :metadata, :delegation-policy, and :now."
  (check-type service identity-service)
  (let* ((constraints (if (and options (not (keywordp (first options))))
                          (pop options)
                          (%delegation-option options :constraints nil)))
         (max-depth-supplied-p (not (null (member :max-depth options :test #'eq))))
         (max-depth-option (%delegation-option options :max-depth nil))
         (expires-at (%delegation-option options :expires-at nil))
         (id (%delegation-option options :id nil))
         (tenant-id (%delegation-option options :tenant-id nil))
         (parent-id (%delegation-option
                     options :parent-delegation-id
                     (%delegation-option options :parent-id nil)))
         (metadata (%delegation-option options :metadata nil))
         (delegation-policy (%delegation-option options :delegation-policy nil))
         (now (%delegation-option options :now (platform-universal-time)))
         (delegator-principal (%resolve-principal-object service delegator))
         (delegate-principal (%resolve-principal-object service delegate))
         (delegator-id (principal-id delegator-principal))
         (delegate-id (principal-id delegate-principal))
         (parent-capability (%resolve-capability-object service capability))
         (parent-delegation (and parent-id
                                 (%require-delegation service parent-id)))
         (effective-tenant
           (or tenant-id
               (and parent-delegation (delegation-tenant-id parent-delegation))
               (%principal-tenant-id delegator-principal)
               (%principal-tenant-id delegate-principal)))
         (depth (if parent-delegation
                    (1+ (delegation-depth parent-delegation))
                    1))
         (max-depth
           (cond
             (max-depth-supplied-p max-depth-option)
             (parent-delegation (delegation-max-depth parent-delegation))
             (t 1))))
    (unless effective-tenant
      (error 'delegation-invalid
             :reason "Delegation requires an explicit tenant id or a tenant-bound principal."))
    (unless (and (integerp max-depth) (not (minusp max-depth)))
      (error 'delegation-invalid
             :reason "Delegation max-depth must be a non-negative integer."))
    (when (< max-depth depth)
      (error 'delegation-depth-exceeded
             :reason (format nil "Delegation depth ~D exceeds max-depth ~D."
                             depth max-depth)))
    (when (and parent-delegation
               (not (equal delegator-id (delegation-delegate parent-delegation))))
      (error 'delegation-not-permitted
             :reason "Delegator must be the delegate of the parent delegation."))
    (when (and parent-delegation
               (not (equal effective-tenant
                           (delegation-tenant-id parent-delegation))))
      (error 'tenant-isolation-violation
             :tenant-id effective-tenant
             :resource-tenant-id (delegation-tenant-id parent-delegation)
             :reason "Delegation cannot cross tenant boundaries."))
    (when (and parent-delegation
               (> max-depth (delegation-max-depth parent-delegation)))
      (error 'delegation-depth-exceeded
             :reason "Delegation max-depth cannot exceed parent max-depth."))
    (unless (or (equal delegator-id (capability-subject parent-capability))
                (and parent-delegation
                     (equal delegator-id
                            (delegation-delegate parent-delegation))))
      (error 'delegation-not-permitted
             :reason "Delegator does not hold the capability being delegated."))
    (let ((policy (capability-delegation-policy parent-capability)))
      (when (or (eq nil (getf policy :allowed :allowed))
                (eq nil (getf policy :delegable :delegable)))
        (error 'delegation-not-permitted
               :reason "Capability delegation policy denies delegation."))
      (when (and (integerp (getf policy :max-depth))
                 (> depth (getf policy :max-depth)))
        (error 'delegation-depth-exceeded
               :reason "Capability delegation policy max-depth exceeded.")))
    (let* ((parent-capability-expires (capability-expires-at parent-capability))
           (parent-delegation-expires (and parent-delegation
                                           (delegation-expires-at
                                            parent-delegation)))
           (ceiling (if (and parent-capability-expires
                             parent-delegation-expires)
                        (min parent-capability-expires
                             parent-delegation-expires)
                        (or parent-capability-expires
                            parent-delegation-expires)))
           (effective-expires (or expires-at ceiling)))
      (when (and ceiling
                 (or (null effective-expires)
                     (> effective-expires ceiling)))
        (error 'delegation-scope-exceeded
               :reason "Delegation expiry exceeds parent capability/delegation expiry."))
      (let* ((narrowed-capability
               (narrow-capability
                parent-capability scope
                :constraints constraints
                :expires-at effective-expires
                :issuer delegator-id
                :subject delegate-id
                :parent-id (capability-id parent-capability)
                :delegation-policy delegation-policy
                :metadata (%merge-plists
                           (list :delegation-delegator delegator-id)
                           metadata)))
             (manager (identity-service-security-manager service))
             (delegation
               (make-delegation
                :id (or id (%new-id "delegation"))
                :delegator delegator-id
                :delegate delegate-id
                :tenant-id effective-tenant
                :parent-delegation-id (and parent-delegation
                                           (delegation-id parent-delegation))
                :capability-reference (capability-id narrowed-capability)
                :scope scope
                :constraints constraints
                :max-depth max-depth
                :depth depth
                :expires-at effective-expires
                :status :active
                :created-at now
                :metadata (%merge-plists
                           (list :parent-capability-id
                                 (capability-id parent-capability)
                                 :narrowed-capability-id
                                 (capability-id narrowed-capability))
                           metadata))))
        (when (and manager
                   (find-capability manager (capability-id parent-capability)))
          (register-capability manager narrowed-capability :replace t))
        (with-lock ((%identity-service-lock service))
          (setf (%identity-service-delegation-order service)
                (%store-entry (%identity-service-delegations service)
                              (delegation-id delegation) delegation
                              (%identity-service-delegation-order service)
                              nil 'delegation-invalid "Delegation"))
          (when parent-delegation
            (let* ((parent-delegation-id (delegation-id parent-delegation))
                   (children (gethash parent-delegation-id
                                      (%identity-service-delegation-children
                                       service))))
              (pushnew (delegation-id delegation) children :test #'equal)
              (setf (gethash parent-delegation-id
                             (%identity-service-delegation-children service))
                    children))))
        (%identity-service-bump-revocation-epoch service)
        (%emit-domain-event service :delegation/created
                            (delegation-data delegation))
        delegation))))

(defun revoke-delegation (service delegation-or-id &key reason
                                                (now (platform-universal-time))
                                                ancestor-id)
  "Revoke DELEGATION-OR-ID and propagate revocation to every descendant.
Ancestors are verified before revocation; already-revoked delegations are
returned idempotently."
  (check-type service identity-service)
  (let* ((delegation (%require-delegation service delegation-or-id))
         (root-id (delegation-id delegation))
         (queue (list delegation))
         (revoked '())
         (seen (make-hash-table :test #'equal))
         (effective-ancestor (or ancestor-id root-id)))
    (loop while queue
          for current = (pop queue)
          for current-id = (delegation-id current)
          unless (gethash current-id seen)
            do (setf (gethash current-id seen) t)
               (unless (eq (delegation-status current) :revoked)
                 (setf (delegation-status current) :revoked
                       (delegation-revoked-at current) now
                       (delegation-revocation-reason current)
                       (or reason "delegation-revoked"))
                 (setf revoked (append revoked (list current))))
               (let ((children (with-lock ((%identity-service-lock service))
                                 (copy-list
                                  (gethash current-id
                                           (%identity-service-delegation-children
                                            service))))))
                 (dolist (child-id children)
                   (let ((child (with-lock ((%identity-service-lock service))
                                  (gethash child-id
                                           (%identity-service-delegations
                                            service)))))
                     (when child
                       (setf (delegation-revocation-reason child)
                             (or (delegation-revocation-reason child)
                                 reason
                                 "ancestor-delegation-revoked"))
                       (setf queue (append queue (list child))))))))
    (let ((listeners (with-lock ((%identity-service-lock service))
                       (copy-list
                        (%identity-service-delegation-listeners service)))))
      (dolist (record revoked)
        (let ((payload (list :delegation-id (delegation-id record)
                             :ancestor-id effective-ancestor
                             :reason (or reason
                                         (delegation-revocation-reason record)))))
          (%emit-domain-event service :delegation/revoked payload)
          (dolist (listener listeners)
            (funcall listener payload)))))
    (when (and (identity-service-security-manager service)
               (> (length revoked) 0))
      (dolist (record revoked)
        (let ((manager (identity-service-security-manager service))
              (reference (delegation-capability-reference record)))
          (when (and reference (find-capability manager reference))
            (revoke-capability manager reference
                               :reason (or reason "delegation-revoked"))))))
    (when (> (length revoked) 0)
      (%identity-service-bump-revocation-epoch service))
    delegation))

(defmethod revoke-delegations-for-principal (service principal &key reason)
  (check-type service identity-service)
  (let ((principal-id (if (typep principal 'principal)
                          (principal-id principal)
                          principal))
        (targets '()))
    (with-lock ((%identity-service-lock service))
      (dolist (id (%identity-service-delegation-order service))
        (let ((delegation (gethash id
                                   (%identity-service-delegations service))))
          (when (and delegation
                     (or (equal principal-id (delegation-delegator delegation))
                         (equal principal-id (delegation-delegate delegation))))
            (setf targets (append targets (list delegation)))))))
    (dolist (delegation targets)
      (revoke-delegation service delegation :reason reason))
    targets))

(defmethod revoke-delegations-for-tenant (service tenant-id &key reason)
  (check-type service identity-service)
  (let ((targets '()))
    (with-lock ((%identity-service-lock service))
      (dolist (id (%identity-service-delegation-order service))
        (let ((delegation (gethash id
                                   (%identity-service-delegations service))))
          (when (and delegation
                     (equal tenant-id (delegation-tenant-id delegation)))
            (setf targets (append targets (list delegation)))))))
    (dolist (delegation targets)
      (revoke-delegation service delegation :reason reason))
    targets))

(defun list-delegations (service principal &key context)
  "List delegations involving PRINCIPAL (or all when NIL), optionally filtered
by tenant context."
  (check-type service identity-service)
  (let ((principal-id (cond
                        ((typep principal 'principal) (principal-id principal))
                        (t principal)))
        (tenant-id (cond
                     ((typep context 'tenant-context)
                      (tenant-context-tenant-id context))
                     ((%proper-plist-p context)
                      (getf context :tenant-id))
                     (t nil))))
    (with-lock ((%identity-service-lock service))
      (%ordered-values
       (%identity-service-delegations service)
       (%identity-service-delegation-order service)
       (lambda (delegation)
         (and (or (null principal-id)
                  (equal principal-id (delegation-delegator delegation))
                  (equal principal-id (delegation-delegate delegation)))
              (or (null tenant-id)
                  (equal tenant-id (delegation-tenant-id delegation)))))))))

(defun register-delegation-revocation-listener (service listener)
  "Register LISTENER to be called with revocation payload plists."
  (check-type service identity-service)
  (unless (functionp listener)
    (error 'delegation-invalid
           :reason "Delegation revocation listener must be a function."))
  (with-lock ((%identity-service-lock service))
    (unless (member listener (%identity-service-delegation-listeners service)
                    :test #'eq)
      (setf (%identity-service-delegation-listeners service)
            (append (%identity-service-delegation-listeners service)
                    (list listener)))))
  listener)

(defun unregister-delegation-revocation-listener (service listener)
  "Remove LISTENER from SERVICE's revocation listeners."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (setf (%identity-service-delegation-listeners service)
          (remove listener (%identity-service-delegation-listeners service)
                  :test #'eq)))
  listener)

(defun revoke-tenant (service id &key reason)
  "Tenant kill switch: revoke the tenant, its identities/principals, and all
tenant delegations fail closed."
  (check-type service identity-service)
  (let* ((tenant (%require-tenant service id))
         (identity-ids '())
         (principal-ids '()))
    (setf (tenant-status tenant) :revoked)
    (with-lock ((%identity-service-lock service))
      (dolist (identity-id (%identity-service-identity-order service))
        (let ((identity (gethash identity-id
                                 (%identity-service-identities service))))
          (when (and identity (equal id (identity-tenant-id identity)))
            (setf identity-ids (append identity-ids (list identity-id))))))
      (dolist (principal-id (%identity-service-principal-order service))
        (let ((principal (gethash principal-id
                                  (%identity-service-principals service))))
          (when (and principal
                     (let ((context (principal-tenant-context principal)))
                       (and context
                            (equal id (tenant-context-tenant-id context)))))
            (setf principal-ids (append principal-ids (list principal-id)))))))
    (dolist (identity-id identity-ids)
      (revoke-identity service identity-id :reason (or reason "tenant-revoked")))
    (dolist (principal-id principal-ids)
      (let ((principal (find-principal service principal-id)))
        (when principal
          (setf (principal-status principal) :revoked)))
      (%revoke-principal-capabilities service principal-id
                                      :reason (or reason "tenant-revoked")))
    (revoke-delegations-for-tenant service id :reason (or reason "tenant-revoked"))
    (%identity-service-bump-revocation-epoch service)
    (%emit-domain-event service :tenant/revoked
                        (list :tenant-id id :status :revoked :reason reason))
    tenant))
