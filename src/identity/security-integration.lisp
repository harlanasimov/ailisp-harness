(in-package #:ailh-identity)

;;; AILH-SECURITY integration: validated inputs and policy callback composition

(defun %identity-policy-decision (decision reason &key
                                                   (rules '(:identity-policy))
                                                   obligations approval-required-p
                                                   (audit-level :standard))
  (make-policy-decision
   :decision decision
   :reason reason
   :matched-rules (copy-list rules)
   :obligations obligations
   :approval-required-p approval-required-p
   :audit-level audit-level))

(defun %identity-policy-deny (reason &optional (rule :identity-policy))
  (%identity-policy-decision :deny reason
                             :rules (list rule)
                             :audit-level :elevated))

(defun %identity-policy-allow (reason &key (rule :identity-policy))
  (%identity-policy-decision :allow reason :rules (list rule)))

(defun %identity-policy-require-approval (reason &optional (rule :identity-policy))
  (%identity-policy-decision :require-approval reason
                             :rules (list rule)
                             :approval-required-p t
                             :audit-level :elevated))

(defun %identity-validated-principal (service principal-or-id tenant-id now)
  (let* ((principal (%resolve-principal-object service principal-or-id))
         (principal-id (principal-id principal)))
    (unless (principal-active-p principal)
      (error 'principal-disabled
             :principal-id principal-id
             :reason "Principal is disabled or revoked."))
    (let ((identity (principal-identity principal)))
      (when (and identity (not (identity-active-p identity :now now)))
        (if (eq :revoked (identity-status identity))
            (error 'identity-revoked
                   :identity-id (identity-id identity)
                   :reason "Principal identity is revoked.")
            (error 'principal-disabled
                   :principal-id principal-id
                   :reason "Principal identity is suspended, expired, or disabled."))))
    (let* ((context (if tenant-id
                        (resolve-tenant-context service principal tenant-id)
                        (principal-tenant-context principal))))
      (when context
        (let* ((tenant-id-value (tenant-context-tenant-id context))
               (tenant (find-tenant service tenant-id-value)))
          (unless (and tenant
                       (tenant-context-valid-p context :tenant tenant :now now))
            (error 'tenant-context-invalid
                   :reason (format nil "Tenant context for ~S is not valid." tenant-id-value)))))
      (values principal context))))

(defun validated-security-principal (service principal-or-id &key tenant-id
                                                               (now (platform-universal-time)))
  "Return a validated AILH-SECURITY SECURITY-PRINCIPAL for PRINCIPAL-OR-ID.

Validates registry membership, principal/identity activity, tenant context,
and optional TENANT-ID binding before constructing the security principal."
  (check-type service identity-service)
  (multiple-value-bind (principal context)
      (%identity-validated-principal service principal-or-id tenant-id now)
    (%security-principal-for-context principal context)))

(defun %identity-derived-request-metadata (service principal context delegation-id
                                                                  capability-id)
  (let ((identity (principal-identity principal)))
    (%merge-plists
     (list :identity-principal-id (principal-id principal)
           :identity-id (and identity (identity-id identity))
           :identity-trace-id (%new-id "identity-trace")
           :revocation-epoch (identity-service-revocation-epoch service)
           :tenant-id (and context (tenant-context-tenant-id context))
           :tenant-epoch (and context (tenant-context-tenant-epoch context))
           :isolation-mode (and context (tenant-context-isolation-mode context))
           :tenant-policy-version
           (and context (tenant-context-policy-version context)))
     (when delegation-id (list :delegation-id delegation-id))
     (when capability-id (list :capability-id capability-id)))))

(defun validated-security-request (service principal-or-id action &key
                                                              resource context
                                                              tool-id permission
                                                              sandbox-policy
                                                              risk-level
                                                              requires-approval-p
                                                              metadata tenant-id
                                                              delegation-id
                                                              capability-id
                                                              (now (platform-universal-time)))
  "Build a validated AILH-SECURITY SECURITY-REQUEST for PRINCIPAL-OR-ID.

Trusted identity/tenant metadata is merged last so untrusted caller metadata
cannot spoof tenant identity. Returns the request without evaluating policy;
AUTHORIZE-SECURITY-REQUEST remains the sole authorization entry point."
  (check-type service identity-service)
  (unless (or (null delegation-id) (%identifier-p delegation-id))
    (error 'delegation-invalid
           :reason "Delegation id must be NIL or an identifier."))
  (multiple-value-bind (principal tenant-context)
      (%identity-validated-principal service principal-or-id tenant-id now)
    (let ((effective-capability-id
            (cond
              ((null capability-id) nil)
              ((typep capability-id 'capability) (capability-id capability-id))
              (t capability-id))))
      (make-security-request
       :principal (%security-principal-for-context principal tenant-context)
       :action action
       :resource resource
       :context context
       :tool-id tool-id
       :permission permission
       :sandbox-policy sandbox-policy
       :risk-level risk-level
       :requires-approval-p requires-approval-p
       :metadata (%merge-plists
                  (%redact-plist metadata)
                  (%identity-derived-request-metadata
                   service principal tenant-context delegation-id
                   effective-capability-id))))))

(defun %identity-capability-token-id (value)
  (cond
    ((null value) nil)
    ((typep value 'capability) (capability-id value))
    (t value)))

(defun %identity-request-target-tenant (request)
  (let ((metadata (security-request-metadata request))
        (resource (security-request-resource request)))
    (or (getf metadata :resource-tenant-id)
        (getf metadata :target-tenant-id)
        (and (%proper-plist-p resource)
             (getf resource :tenant-id)))))

(defun %identity-request-principal (service request require-registered-p
                                                        enforce-tenant-p now)
  (let* ((security-principal (security-request-principal request))
         (metadata (security-request-metadata request)))
    (unless security-principal
      (error 'principal-not-found
             :reason "Security request carries no validated principal."))
    (let* ((principal-id (security-principal-id security-principal))
           (principal (find-principal service principal-id)))
      (when (and require-registered-p (null principal))
        (error 'principal-not-found
               :principal-id principal-id
               :reason "Principal is not registered with identity service."))
      (multiple-value-bind (context tenant-id)
          (if principal
              (multiple-value-bind (validated-principal validated-context)
                  (%identity-validated-principal service principal nil now)
                (declare (ignore validated-principal))
                (values validated-context
                        (and validated-context
                             (tenant-context-tenant-id validated-context))))
              (values nil
                      (and enforce-tenant-p
                           (getf (security-principal-attributes security-principal)
                                 :tenant-id))))
        (when (and enforce-tenant-p context tenant-id
                   (getf metadata :tenant-id)
                   (not (equal tenant-id (getf metadata :tenant-id))))
          (error 'tenant-isolation-violation
                 :tenant-id tenant-id
                 :resource-tenant-id (getf metadata :tenant-id)
                 :reason "Request metadata tenant does not match validated principal tenant."))
        (when (and context
                   (getf metadata :tenant-epoch)
                   (not (eql (getf metadata :tenant-epoch)
                             (tenant-context-tenant-epoch context))))
          (error 'tenant-context-invalid
                 :reason "Request tenant epoch does not match trusted tenant context."))
        (when (and context
                   (getf metadata :tenant-policy-version)
                   (not (eql (getf metadata :tenant-policy-version)
                             (tenant-context-policy-version context))))
          (error 'tenant-context-invalid
                 :reason "Request tenant policy version does not match trusted tenant context."))
        (when (and enforce-tenant-p
                   (getf metadata :tenant-id)
                   (null tenant-id))
          (error 'tenant-context-invalid
                 :reason "Tenant metadata requires a validated tenant context."))
        (values principal principal-id context tenant-id)))))

(defun %identity-validate-delegation-input
    (service manager request principal-id tenant-id enforce-delegation-p now)
  (let* ((metadata (security-request-metadata request))
         (delegation-id (getf metadata :delegation-id))
         (capability-id (%identity-capability-token-id
                         (getf metadata :capability-id)))
         (resource (security-request-resource request))
         (action (security-request-action request))
         (delegation nil))
    (when (and enforce-delegation-p delegation-id)
      (unless (%identifier-p delegation-id)
        (error 'delegation-invalid
               :reason "Request delegation-id must be an identifier."))
      (let ((request-context
              (if tenant-id
                  (list :tenant-id tenant-id :principal principal-id)
                  (list :principal principal-id))))
        (setf delegation
              (validate-delegation service delegation-id
                                   :request-context request-context
                                   :now now)))
      (let ((reference (delegation-capability-reference delegation)))
        (when (and capability-id
                   (not (equal capability-id reference)))
          (error 'delegation-invalid
                 :reason "Request capability-id does not match delegation capability."))
        (unless manager
          (error 'delegation-invalid
                 :reason "Delegation validation requires an injected security manager."))
        (validate-capability manager reference principal-id resource action
                             :context (security-request-context request)
                             :now now
                             :require-registered t)))
    (when (and enforce-delegation-p capability-id (null delegation-id))
      (unless manager
        (error 'delegation-invalid
               :reason "Capability metadata validation requires a security manager."))
      (validate-capability manager capability-id principal-id resource action
                           :context (security-request-context request)
                           :now now
                           :require-registered t))
    delegation))

(defun %identity-trust-decision (service principal-id resource action
                                            trust-domain trust-policy
                                            trust-required-p
                                            enforce-trust-for-sensitive-actions-p
                                            trust-actions now)
  (let ((evaluate-p
          (or trust-required-p
              (not (null trust-policy))
              (and enforce-trust-for-sensitive-actions-p
                   (member action trust-actions :test #'eq)))))
    (when evaluate-p
      (let* ((result (evaluate-trust
                      service principal-id resource action
                      :trust-domain trust-domain
                      :policy trust-policy
                      :now now))
             (decision (trust-evaluation-result-decision result))
             (reasons (trust-evaluation-result-reasons result)))
        (cond
          ((eq decision :trusted) nil)
          ((eq decision :conditionally-trusted)
           (%identity-policy-require-approval
            (format nil "Identity trust is conditionally trusted (~S); approval required."
                    reasons)
            :identity-trust))
          (t
           (%identity-policy-deny
            (format nil "Identity trust evaluation denied request (~S): ~S"
                    decision reasons)
            :identity-trust)))))))

(defun %evaluate-identity-security-policy
    (service manager request &key require-registered-principal-p
                                enforce-tenant-p enforce-delegation-p
                                trust-required-p
                                enforce-trust-for-sensitive-actions-p
                                trust-actions trust-policy trust-domain
                                cross-tenant-policy
                                (now (platform-universal-time)))
  (multiple-value-bind (principal principal-id tenant-context tenant-id)
      (%identity-request-principal service request require-registered-principal-p
                                    enforce-tenant-p now)
    (let* ((action (security-request-action request))
           (resource (security-request-resource request))
           (target-tenant (%identity-request-target-tenant request))
           (cross-tenant-p (and target-tenant tenant-id
                                (not (equal target-tenant tenant-id)))))
      (when (and enforce-tenant-p target-tenant)
        (when cross-tenant-p
          (unless tenant-context
            (error 'tenant-context-invalid
                   :reason "Cross-tenant request requires a trusted tenant context."))
          (let ((policy (if (functionp cross-tenant-policy)
                            (funcall cross-tenant-policy principal request)
                            cross-tenant-policy)))
            (check-tenant-boundary tenant-context target-tenant
                                   :allow-cross-tenant t
                                   :cross-tenant-policy policy
                                   :resource resource
                                   :action action))))
      (%identity-validate-delegation-input
       service manager request principal-id tenant-id enforce-delegation-p now)
      (let* ((trust-action (if cross-tenant-p :cross-tenant-access action))
             (trust-decision
               (%identity-trust-decision
                service principal-id resource trust-action
                trust-domain trust-policy trust-required-p
                enforce-trust-for-sensitive-actions-p trust-actions now)))
        (or trust-decision
            (%identity-policy-allow
             "Identity policy validated principal, tenant, delegation, and trust inputs."))))))

(defun identity-security-policy-callback
    (identity-service &key (require-registered-principal-p t)
                            (enforce-tenant-p t)
                            (enforce-delegation-p t)
                            (trust-required-p nil)
                            (enforce-trust-for-sensitive-actions-p t)
                            (trust-actions '(:cross-tenant-access
                                             :external-execution
                                             :network :process-execute))
                            trust-policy trust-domain cross-tenant-policy)
  "Return an AILH-SECURITY policy callback function (MANAGER REQUEST).

The callback validates registered principals, trusted tenant context, optional
delegation-chain/capability inputs, and contextual trust, then returns a
POLICY-DECISION. It never authorizes outside AUTHORIZE-SECURITY-REQUEST."
  (check-type identity-service identity-service)
  (lambda (manager request)
    (handler-case
        (%evaluate-identity-security-policy
         identity-service manager request
         :require-registered-principal-p require-registered-principal-p
         :enforce-tenant-p enforce-tenant-p
         :enforce-delegation-p enforce-delegation-p
         :trust-required-p trust-required-p
         :enforce-trust-for-sensitive-actions-p
         enforce-trust-for-sensitive-actions-p
         :trust-actions trust-actions
         :trust-policy trust-policy
         :trust-domain trust-domain
         :cross-tenant-policy cross-tenant-policy)
      (identity-error (condition)
        (%identity-policy-deny
         (format nil "Identity policy rejected request: ~A" condition)
         :identity-policy))
      (security-error (condition)
        (%identity-policy-deny
         (format nil "Identity policy input validation failed: ~A" condition)
         :identity-policy)))))

(defun make-identity-security-policy
    (&key identity-service (id :identity-security-policy)
          (name "identity-security-policy") (priority 100) (enabled-p t)
          (require-registered-principal-p t)
          (enforce-tenant-p t)
          (enforce-delegation-p t)
          (trust-required-p nil)
          (enforce-trust-for-sensitive-actions-p t)
          (trust-actions '(:cross-tenant-access :external-execution
                           :network :process-execute))
          trust-policy trust-domain cross-tenant-policy)
  "Create an AILH-SECURITY SECURITY-POLICY composed from identity callback.

Register the returned policy with AILH-SECURITY REGISTER-POLICY or use
REGISTER-IDENTITY-SECURITY-POLICY; authorization remains the existing policy
manager and decision pipeline."
  (check-type identity-service identity-service)
  (make-security-policy
   :id id
   :name name
   :priority priority
   :enabled-p enabled-p
   :function
   (identity-security-policy-callback
    identity-service
    :require-registered-principal-p require-registered-principal-p
    :enforce-tenant-p enforce-tenant-p
    :enforce-delegation-p enforce-delegation-p
    :trust-required-p trust-required-p
    :enforce-trust-for-sensitive-actions-p
    enforce-trust-for-sensitive-actions-p
    :trust-actions trust-actions
    :trust-policy trust-policy
    :trust-domain trust-domain
    :cross-tenant-policy cross-tenant-policy)))

(defun register-identity-security-policy
    (manager identity-service &key (id :identity-security-policy)
                                    (name "identity-security-policy")
                                    (priority 100) (enabled-p t)
                                    (replace nil)
                                    (require-registered-principal-p t)
                                    (enforce-tenant-p t)
                                    (enforce-delegation-p t)
                                    (trust-required-p nil)
                                    (enforce-trust-for-sensitive-actions-p t)
                                    (trust-actions '(:cross-tenant-access
                                                     :external-execution
                                                     :network :process-execute))
                                    trust-policy trust-domain
                                    cross-tenant-policy)
  "Compose the identity callback into SECURITY-MANAGER as a SECURITY-POLICY.

Returns the registered SECURITY-POLICY. REPLACE controls same-id replacement."
  (check-type manager security-manager)
  (let ((policy
          (make-identity-security-policy
           :identity-service identity-service
           :id id :name name :priority priority :enabled-p enabled-p
           :require-registered-principal-p require-registered-principal-p
           :enforce-tenant-p enforce-tenant-p
           :enforce-delegation-p enforce-delegation-p
           :trust-required-p trust-required-p
           :enforce-trust-for-sensitive-actions-p
           enforce-trust-for-sensitive-actions-p
           :trust-actions trust-actions
           :trust-policy trust-policy
           :trust-domain trust-domain
           :cross-tenant-policy cross-tenant-policy)))
    (register-policy manager policy :replace replace)))

(defun validated-security-capability
    (service principal-or-id capability-or-id &key resource action context
                                                delegation-id
                                                security-manager
                                                (require-registered t)
                                                (now (platform-universal-time)))
  "Validate CAPABILITY-OR-ID for PRINCIPAL-OR-ID through AILH-SECURITY.

When DELEGATION-ID is supplied, validates its chain and uses the delegation's
capability reference when CAPABILITY-OR-ID is NIL. Returns the validated
CAPABILITY object or signals the structured security/delegation condition."
  (check-type service identity-service)
  (multiple-value-bind (principal tenant-context)
      (%identity-validated-principal service principal-or-id nil now)
    (declare (ignore tenant-context))
    (let* ((principal-id (principal-id principal))
           (manager (or security-manager
                        (identity-service-security-manager service)))
           (delegation (when delegation-id
                         (validate-delegation
                          service delegation-id
                          :request-context
                          (let ((tenant (and (principal-tenant-context principal)
                                             (tenant-context-tenant-id
                                              (principal-tenant-context
                                               principal)))))
                            (if tenant
                                (list :tenant-id tenant
                                      :principal principal-id)
                                (list :principal principal-id)))
                          :now now)))
           (effective-capability
             (or capability-or-id
                 (and delegation (delegation-capability-reference delegation)))))
      (unless manager
        (error 'identity-invalid
               :reason "Capability validation requires a security manager."))
      (unless effective-capability
        (error 'delegation-invalid
               :reason "Capability validation requires a capability or delegation."))
      (when (and delegation capability-or-id
                 (not (equal (%identity-capability-token-id capability-or-id)
                             (delegation-capability-reference delegation))))
        (error 'delegation-invalid
               :reason "Capability does not match delegation capability reference."))
      (validate-capability manager effective-capability principal-id
                           resource action
                           :context context :now now
                           :require-registered require-registered))))

(defun validated-security-policy-input
    (service request &key delegation-id trust-domain trust-policy
                           (evaluate-trust-p nil)
                           (now (platform-universal-time)))
  "Return a validated policy-input plist for SECURITY-REQUEST.

Validates the request's principal, tenant boundary metadata, optional
delegation chain/capability, and optional trust evaluation. This supplies
policy callbacks with checked inputs; it never makes an authorization decision."
  (check-type service identity-service)
  (unless (typep request 'security-request)
    (error 'identity-invalid
           :reason "Policy input requires an AILH-SECURITY SECURITY-REQUEST."))
  (multiple-value-bind (principal principal-id tenant-context tenant-id)
      (%identity-request-principal service request t t now)
    (let* ((metadata (security-request-metadata request))
           (effective-delegation-id (or delegation-id
                                        (getf metadata :delegation-id)))
           (manager (identity-service-security-manager service))
           (delegation (%identity-validate-delegation-input
                        service manager request principal-id tenant-id
                        (not (null effective-delegation-id)) now))
           (target-tenant (%identity-request-target-tenant request))
           (cross-tenant-p (and target-tenant tenant-id
                                (not (equal target-tenant tenant-id))))
           (trust-result
             (when (or evaluate-trust-p trust-policy trust-domain)
               (evaluate-trust service principal-id
                               (security-request-resource request)
                               (if cross-tenant-p
                                   :cross-tenant-access
                                   (security-request-action request))
                               :trust-domain trust-domain
                               :policy trust-policy
                               :now now)))
           (chain (and delegation (resolve-delegation-chain service delegation))))
      (list :validated-p t
            :principal-id principal-id
            :principal-data (principal-data principal)
            :security-principal (security-request-principal request)
            :security-request request
            :tenant-context (and tenant-context
                                 (tenant-context-data tenant-context))
            :tenant-id tenant-id
            :trace-id (getf metadata :identity-trace-id)
            :revocation-epoch (identity-service-revocation-epoch service)
            :tenant-epoch (and tenant-context
                               (tenant-context-tenant-epoch tenant-context))
            :isolation-mode (and tenant-context
                                 (tenant-context-isolation-mode tenant-context))
            :policy-version (and tenant-context
                                 (tenant-context-policy-version tenant-context))
            :resource-tenant-id target-tenant
            :cross-tenant-p (and cross-tenant-p t)
            :delegation-id effective-delegation-id
            :delegation (and delegation (delegation-data delegation))
            :delegation-chain (and chain (delegation-chain-data chain))
            :trust-evaluation
            (and trust-result (trust-evaluation-result-data trust-result))))))


(defun identity-authorization-cache-key (service request &key delegation-id
                                                       capability-id)
  "Return a cache key plist for SERVICE authorization of REQUEST.

The key includes SERVICE's current revocation epoch and tenant/policy/capability
identity so a cached decision built before revocation, credential rotation,
tenant suspension, or policy-version change cannot authorize a later request.
Callers must recompute the key for every authorization attempt."
  (check-type service identity-service)
  (unless (typep request 'security-request)
    (error 'identity-invalid
           :reason "Authorization cache key requires a SECURITY-REQUEST."))
  (let* ((principal (security-request-principal request))
         (metadata (security-request-metadata request))
         (effective-delegation (or delegation-id (getf metadata :delegation-id)))
         (effective-capability
           (%identity-capability-token-id
            (or capability-id (getf metadata :capability-id)))))
    (list :service (identity-service-name service)
          :principal-id (and principal (security-principal-id principal))
          :tenant-id (getf metadata :tenant-id)
          :tenant-epoch (getf metadata :tenant-epoch)
          :tenant-policy-version (getf metadata :tenant-policy-version)
          :revocation-epoch (identity-service-revocation-epoch service)
          :action (security-request-action request)
          :resource (security-request-resource request)
          :delegation-id effective-delegation
          :capability-id effective-capability)))

(defun identity-authorization-trace-data (service request
                                                    &key decision-result)
  "Return a safe authorization-decision trace plist for REQUEST.

Trace data includes identity/tenant/delegation/trust validation stages,
revocation epoch, and the AILH-SECURITY decision trace when DECISION-RESULT is
supplied."
  (check-type service identity-service)
  (unless (typep request 'security-request)
    (error 'identity-invalid
           :reason "Authorization trace requires a SECURITY-REQUEST."))
  (let* ((input (validated-security-policy-input service request))
         (metadata (security-request-metadata request))
         (security-trace
           (when (typep decision-result 'security-decision-result)
             (security-decision-result-trace-data decision-result))))
    (list :trace-id (or (and security-trace (getf security-trace :trace-id))
                        (getf input :trace-id)
                        (getf metadata :identity-trace-id))
          :identity-trace-id (getf metadata :identity-trace-id)
          :revocation-epoch (getf input :revocation-epoch)
          :principal-id (getf input :principal-id)
          :tenant-id (getf input :tenant-id)
          :tenant-epoch (getf input :tenant-epoch)
          :delegation-id (getf input :delegation-id)
          :delegation-chain (getf input :delegation-chain)
          :trust-evaluation (getf input :trust-evaluation)
          :stages '(:identity-resolution :tenant-validation
                    :delegation-validation :trust-evaluation
                    :authorization)
          :security security-trace)))
