(in-package #:ailh-identity)

;;; Federation, identity mapping, adapter, and security-request integration

(defun register-federation-adapter (service adapter &key (replace nil))
  "Register FEDERATION-ADAPTER in SERVICE."
  (check-type service identity-service)
  (check-type adapter federation-adapter)
  (with-lock ((%identity-service-lock service))
    (multiple-value-bind (existing present-p)
        (gethash (federation-adapter-id adapter)
                 (%identity-service-federation-adapters service))
      (declare (ignore existing))
      (when (and present-p (not replace))
        (error 'federation-invalid
               :reason (format nil "Federation adapter ~S already exists."
                               (federation-adapter-id adapter)))))
    (setf (gethash (federation-adapter-id adapter)
                   (%identity-service-federation-adapters service))
          adapter))
  adapter)

(defun find-federation-adapter (service id)
  "Return the registered federation adapter with ID, or NIL."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (gethash id (%identity-service-federation-adapters service))))

(defun %federation-lookup (service federation-or-id)
  (with-lock ((%identity-service-lock service))
    (if (typep federation-or-id 'identity-federation)
        (or (gethash (federation-id federation-or-id)
                     (%identity-service-federations service))
            federation-or-id)
        (gethash federation-or-id (%identity-service-federations service)))))

(defun %require-federation (service federation-or-id)
  (or (%federation-lookup service federation-or-id)
      (error 'federation-invalid
             :reason (format nil "Federation ~S is not registered."
                             (if (typep federation-or-id 'identity-federation)
                                 (federation-id federation-or-id)
                                 federation-or-id)))))

(defun create-identity-federation
    (service &key id local-tenant remote-domain issuer audience trust-policy
                mapping-rules (status :pending) metadata)
  "Create and register an IDENTITY-FEDERATION in SERVICE."
  (check-type service identity-service)
  (let ((tenant (%require-tenant service local-tenant)))
    (unless (tenant-active-p tenant)
      (error 'tenant-disabled
             :tenant-id local-tenant
             :reason "Federation local tenant is not active.")))
  (let ((federation
          (make-identity-federation
           :id id
           :local-tenant local-tenant
           :remote-domain remote-domain
           :issuer issuer
           :audience audience
           :trust-policy trust-policy
           :mapping-rules mapping-rules
           :status status
           :metadata metadata)))
    (with-lock ((%identity-service-lock service))
      (setf (%identity-service-federation-order service)
            (%store-entry (%identity-service-federations service)
                          (federation-id federation) federation
                          (%identity-service-federation-order service)
                          nil 'federation-invalid "Federation")))
    (%emit-domain-event service :federation/created
                        (federation-data federation))
    federation))

(defun verify-identity-federation (service federation-or-id
                                   &key (now (platform-universal-time))
                                     metadata)
  "Verify and activate an identity federation after explicit trust validation."
  (check-type service identity-service)
  (let* ((federation (%require-federation service federation-or-id))
         (policy (and (federation-trust-policy federation)
                      (getf (federation-trust-policy federation)
                            :policy-id))))
    (declare (ignore policy))
    (when (eq (federation-status federation) :revoked)
      (error 'federation-untrusted
             :reason "Cannot verify a revoked federation."))
    (setf (federation-status federation) :verified
          (federation-verified-at federation) now)
    (when metadata
      (setf (slot-value federation 'metadata)
            (%merge-plists (federation-metadata federation)
                           (%redact-plist metadata))))
    (%emit-domain-event service :federation/verified
                        (federation-data federation))
    federation))

(defun revoke-identity-federation (service federation-or-id
                                   &key reason
                                     (now (platform-universal-time)))
  "Revoke a federation and all of its identity mappings."
  (check-type service identity-service)
  (let ((federation (%require-federation service federation-or-id))
        (revoked-mappings '()))
    (setf (federation-status federation) :revoked
          (federation-revoked-at federation) now
          (federation-revocation-reason federation) (or reason "revoked"))
    (with-lock ((%identity-service-lock service))
      (dolist (id (%identity-service-mapping-order service))
        (let ((mapping (gethash id (%identity-service-mappings service))))
          (when (and mapping
                     (equal (identity-mapping-federation-id mapping)
                            (federation-id federation)))
            (setf (identity-mapping-status mapping) :revoked)
            (setf revoked-mappings (append revoked-mappings (list mapping)))))))
    (%emit-domain-event service :federation/revoked
                        (list :federation-id (federation-id federation)
                              :reason reason
                              :mapping-count (length revoked-mappings)))
    federation))

(defun list-identity-mappings (service &key federation-id)
  "Return registered identity mappings, optionally filtered by federation."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (%ordered-values
     (%identity-service-mappings service)
     (%identity-service-mapping-order service)
     (lambda (mapping)
       (or (null federation-id)
           (equal federation-id (identity-mapping-federation-id mapping)))))))

(defun find-identity-mapping (service &key id federation-id external-issuer
                                      external-subject external-tenant)
  "Return a registered identity mapping matching the supplied criteria."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (cond
      (id (gethash id (%identity-service-mappings service)))
      (t (dolist (mapping-id (%identity-service-mapping-order service))
           (let ((mapping (gethash mapping-id
                                   (%identity-service-mappings service))))
             (when (and mapping
                        (or (null federation-id)
                            (equal federation-id
                                   (identity-mapping-federation-id mapping)))
                        (or (null external-issuer)
                            (equal external-issuer
                                   (identity-mapping-external-issuer mapping)))
                        (or (null external-subject)
                            (equal external-subject
                                   (identity-mapping-external-subject mapping)))
                        (or (null external-tenant)
                            (equal external-tenant
                                   (identity-mapping-external-tenant mapping))))
               (return mapping))))))))

(defun %mapping-rules-validate (rules federation)
  (let ((rules (or rules '())))
    (unless (%proper-plist-p rules)
      (error 'federation-invalid
             :reason "Identity mapping rules must be a property list."))
    (when (or (eq :system (getf rules :principal-type))
              (eq :system (getf rules :identity-type))
              (eq :system (getf rules :local-principal-type))
              (eq :system (getf rules :local-identity-type)))
      (error 'federation-invalid
             :reason "External identities cannot map to system principals."))
    (let ((allowed (getf rules :allowed-issuers)))
      (when (and allowed (not (member (federation-issuer federation)
                                      allowed :test #'equal)))
        (error 'federation-issuer-mismatch
               :expected-issuer (federation-issuer federation)
               :actual-issuer (federation-issuer federation)
               :reason "Federation issuer is not permitted by mapping rules.")))
    rules))

(defun map-federated-identity (service federation-or-id
                               &key external-issuer external-subject
                                 external-tenant local-tenant-id
                                 mapping-rules metadata
                                 (now (platform-universal-time)))
  "Map an external identity to a non-system local principal through explicit
federation rules. Federation never propagates internal capabilities by
default."
  (check-type service identity-service)
  (let* ((federation (%require-federation service federation-or-id))
         (status (federation-status federation)))
    (unless (member status '(:active :verified) :test #'eq)
      (error 'federation-untrusted
             :reason "Federation is not verified or active."))
    (unless (and external-issuer external-subject)
      (error 'federation-invalid
             :reason "Federated mapping requires external issuer and subject."))
    (unless (equal external-issuer (federation-issuer federation))
      (error 'federation-issuer-mismatch
             :expected-issuer (federation-issuer federation)
             :actual-issuer external-issuer
             :reason "External issuer does not match federation issuer."))
    (when (and external-tenant
               (not (%identifier-p external-tenant)))
      (error 'federation-invalid
             :reason "External tenant must be NIL or an identifier."))
    (let ((local-tenant (or local-tenant-id (federation-local-tenant federation))))
      (unless (equal local-tenant (federation-local-tenant federation))
        (error 'tenant-isolation-violation
               :tenant-id local-tenant
               :resource-tenant-id (federation-local-tenant federation)
               :reason "Federation mapping cannot target another tenant."))
      (let ((tenant (%require-tenant service local-tenant)))
        (unless (tenant-active-p tenant)
          (error 'tenant-disabled
                 :tenant-id local-tenant
                 :reason "Federation local tenant is not active."))
        (let ((effective-rules
                (%mapping-rules-validate
                 (%merge-plists (federation-mapping-rules federation)
                                mapping-rules)
                 federation)))
          (let ((existing (find-identity-mapping
                           service :federation-id (federation-id federation)
                                   :external-issuer external-issuer
                                   :external-subject external-subject)))
            (when (and existing (eq (identity-mapping-status existing) :active))
              (return-from map-federated-identity existing))
            (let* ((local-principal-type
                     (or (getf effective-rules :local-principal-type)
                         :external-agent))
                   (local-identity-type
                     (or (getf effective-rules :local-identity-type)
                         :external-agent)))
              (when (or (eq local-principal-type :system)
                        (eq local-identity-type :system))
                (error 'federation-invalid
                       :reason "External identities cannot map to system principals."))
              (let* ((external-id
                       (format nil "external:~A:~A" external-issuer
                               external-subject))
                     (identity
                       (or (find-identity service external-id)
                           (create-identity
                            service
                            :id external-id
                            :identity-type local-identity-type
                            :issuer external-issuer
                            :subject external-subject
                            :tenant-id local-tenant
                            :status :active
                            :metadata (list :federation-id
                                            (federation-id federation)
                                            :external-tenant external-tenant
                                            :mapped-at now))))
                     (principal
                       (%ensure-principal-for-identity service identity)))
                (setf (principal-type principal) local-principal-type)
                (let ((mapping
                        (make-identity-mapping
                         :id (%new-id "identity-mapping")
                         :federation-id (federation-id federation)
                         :external-issuer external-issuer
                         :external-subject external-subject
                         :external-tenant external-tenant
                         :local-tenant-id local-tenant
                         :local-principal-id (principal-id principal)
                         :mapping-rules effective-rules
                         :status :active
                         :created-at now
                         :metadata metadata)))
                  (with-lock ((%identity-service-lock service))
                    (setf (%identity-service-mapping-order service)
                          (%store-entry (%identity-service-mappings service)
                                        (identity-mapping-id mapping)
                                        mapping
                                        (%identity-service-mapping-order
                                         service)
                                        nil 'federation-invalid
                                        "Identity mapping")))
                  mapping)))))))))

(defun %federation-context-object (context)
  (cond
    ((typep context 'federation-context) context)
    ((%proper-plist-p context)
     (make-federation-context
      :issuer (getf context :issuer)
      :audience (getf context :audience)
      :tenant-id (getf context :tenant-id)
      :remote-domain (getf context :remote-domain)
      :now (getf context :now)
      :metadata (getf context :metadata)))
    (t
     (error 'federation-invalid
            :reason "Federation context must be a FEDERATION-CONTEXT or plist."))))

(defun %find-federation-for-context (service context)
  (with-lock ((%identity-service-lock service))
    (dolist (id (%identity-service-federation-order service))
      (let ((federation (gethash id (%identity-service-federations service))))
        (when (and federation
                   (member (federation-status federation)
                           '(:active :verified) :test #'eq)
                   (equal (federation-issuer federation)
                          (federation-context-issuer context))
                   (or (null (federation-context-audience context))
                       (equal (federation-audience federation)
                              (federation-context-audience context)))
                   (or (null (federation-context-remote-domain context))
                       (equal (federation-remote-domain federation)
                              (federation-context-remote-domain context))))
          (return federation))))))

(defun %select-federation-adapter (service federation adapter)
  (cond
    (adapter
     (unless (typep adapter 'federation-adapter)
       (error 'federation-invalid
              :reason "Adapter must be a FEDERATION-ADAPTER."))
     adapter)
    (t
     (let ((adapter-id (getf (federation-mapping-rules federation)
                             :adapter-id)))
       (if adapter-id
           (or (find-federation-adapter service adapter-id)
               (error 'federation-untrusted
                      :reason (format nil "Federation adapter ~S is not registered."
                                      adapter-id)))
           (with-lock ((%identity-service-lock service))
             (let ((adapters (%hash-values
                              (%identity-service-federation-adapters service))))
               (cond
                 ((= 1 (length adapters)) (first adapters))
                 ((null adapters)
                  (error 'federation-untrusted
                         :reason "No federation adapter is registered."))
                 (t
                  (error 'federation-invalid
                         :reason "Multiple federation adapters are registered; select one explicitly."))))))))))

(defun authenticate-federated-identity (service credential
                                        &key federation federation-id
                                          federation-context adapter)
  "Validate an external credential through a federation adapter, map it to an
explicit local non-system principal, and return that principal."
  (check-type service identity-service)
  (let* ((context (%federation-context-object
                   (or federation-context
                       (make-federation-context
                        :issuer (and (typep federation 'identity-federation)
                                     (federation-issuer federation))
                        :audience (and (typep federation 'identity-federation)
                                       (federation-audience federation))))))
         (federation-object
           (cond
             ((typep federation 'identity-federation)
              (%require-federation service federation))
             (federation-id (%require-federation service federation-id))
             (t (%find-federation-for-context service context)))))
    (unless federation-object
      (error 'federation-untrusted
             :reason "No verified federation matches the external issuer/audience."))
    (unless (member (federation-status federation-object)
                    '(:active :verified) :test #'eq)
      (error 'federation-untrusted
             :reason "Federation is not verified or active."))
    (when (and (federation-context-issuer context)
               (not (equal (federation-context-issuer context)
                           (federation-issuer federation-object))))
      (error 'federation-issuer-mismatch
             :expected-issuer (federation-issuer federation-object)
             :actual-issuer (federation-context-issuer context)
             :reason "Federation context issuer does not match federation."))
    (when (and (federation-context-audience context)
               (not (equal (federation-context-audience context)
                           (federation-audience federation-object))))
      (error 'federation-untrusted
             :reason "Federation context audience does not match federation."))
    (let* ((selected-adapter
             (%select-federation-adapter service federation-object adapter))
           (claims (validate-federated-identity selected-adapter credential
                                                context))
           (claims-issuer (getf claims :issuer))
           (claims-subject (getf claims :subject))
           (claims-audience (getf claims :audience))
           (claims-expires (getf claims :expires-at))
           (now (or (federation-context-now context)
                    (platform-universal-time))))
      (unless (equal claims-issuer (federation-issuer federation-object))
        (error 'federation-issuer-mismatch
               :expected-issuer (federation-issuer federation-object)
               :actual-issuer claims-issuer
               :reason "Validated external issuer does not match federation."))
      (when (and claims-audience
                 (not (equal claims-audience
                             (federation-audience federation-object))))
        (error 'federation-untrusted
               :reason "Validated external audience does not match federation."))
      (when (and claims-expires
                 (or (not (%time-value-p claims-expires))
                     (>= now claims-expires)))
        (error 'federation-untrusted
               :reason "Federated credential has expired."))
      (when (and (federation-context-remote-domain context)
                 (getf claims :remote-domain)
                 (not (equal (federation-context-remote-domain context)
                             (getf claims :remote-domain))))
        (error 'federation-untrusted
               :reason "Validated remote domain does not match federation context."))
      (let* ((mapping
               (map-federated-identity
                service federation-object
                :external-issuer claims-issuer
                :external-subject claims-subject
                :external-tenant (or (getf claims :tenant-id)
                                     (federation-context-tenant-id context))
                :local-tenant-id (federation-local-tenant federation-object)
                :mapping-rules (getf claims :mapping-rules)
                :now now))
             (principal
               (find-principal service
                               (identity-mapping-local-principal-id mapping))))
        (unless principal
          (error 'federation-invalid
                 :reason "Federated mapping has no local principal."))
        (when (eq :system (principal-type principal))
          (error 'federation-invalid
                 :reason "External identities cannot map to system principals."))
        (unless (principal-active-p principal)
          (error 'principal-disabled
                 :principal-id (principal-id principal)
                 :reason "Mapped local principal is disabled."))
        principal))))

(defun authorize-identity-request (service principal-or-id action
                                   &key resource context metadata
                                     capability-token capability-id
                                     delegation-id tenant-id
                                     security-pipeline
                                     (now (platform-universal-time)))
  "Build a validated SECURITY-REQUEST from an identity principal and delegate
to AUTHORIZE-SECURITY-REQUEST. No second authorization path is introduced.

When DELEGATION-ID is supplied, the delegation chain is validated and its
narrowed capability is forwarded to the existing security pipeline capability
check unless an explicit matching CAPABILITY-TOKEN is provided."
  (check-type service identity-service)
  (let* ((principal (%resolve-principal-object service principal-or-id))
         (pipeline (or security-pipeline
                       (identity-service-security-pipeline service))))
    (unless (principal-active-p principal)
      (error 'principal-disabled
             :principal-id (principal-id principal)
             :reason "Cannot authorize a disabled principal."))
    (unless pipeline
      (error 'identity-invalid
             :reason "No security pipeline is injected for identity authorization."))
    (let* ((request
             (validated-security-request
              service principal action
              :resource resource
              :context context
              :metadata metadata
              :tenant-id tenant-id
              :delegation-id delegation-id
              :capability-id capability-id
              :now now))
           (request-tenant
             (getf (security-request-metadata request) :tenant-id))
           (delegation
             (when delegation-id
               (validate-delegation
                service delegation-id
                :request-context
                (if request-tenant
                    (list :tenant-id request-tenant
                          :principal (principal-id principal))
                    (list :principal (principal-id principal)))
                :now now)))
           (reference (and delegation
                           (delegation-capability-reference delegation)))
           (effective-capability-token
             (if capability-token
                 capability-token
                 reference)))
      (when (and reference capability-token
                 (not (equal (%identity-capability-token-id capability-token)
                             reference)))
        (error 'delegation-invalid
               :reason "Capability token does not match delegation capability."))
      (authorize-security-request
       pipeline request
       :capability-token effective-capability-token
       :capability-context context))))
