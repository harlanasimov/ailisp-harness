(in-package #:ailh-identity)

;;; Identity service: registries, authentication, tenant contexts, and scopes

(defclass identity-service ()
  ((name :initarg :name
         :initform "default-identity-service"
         :reader identity-service-name)
   (security-manager :initarg :security-manager
                     :initform nil
                     :reader identity-service-security-manager)
   (security-pipeline :initarg :security-pipeline
                      :initform nil
                      :reader identity-service-security-pipeline)
   (event-sink :initarg :event-sink
               :initform nil
               :reader identity-service-event-sink)
   (store :initarg :store
          :initform nil
          :reader identity-service-store)
   (revocation-epoch :initform 0
                     :accessor %identity-service-revocation-epoch-slot)
   (identities :initform (make-hash-table :test #'equal)
               :reader %identity-service-identities)
   (identity-order :initform '()
                   :accessor %identity-service-identity-order)
   (principals :initform (make-hash-table :test #'equal)
               :reader %identity-service-principals)
   (principal-order :initform '()
                    :accessor %identity-service-principal-order)
   (credentials :initform (make-hash-table :test #'equal)
                :reader %identity-service-credentials)
   (credential-order :initform '()
                     :accessor %identity-service-credential-order)
   (providers :initform (make-hash-table :test #'equal)
              :reader %identity-service-providers)
   (tenants :initform (make-hash-table :test #'equal)
            :reader %identity-service-tenants)
   (tenant-order :initform '()
                 :accessor %identity-service-tenant-order)
   (scopes :initform (make-hash-table :test #'equal)
           :reader %identity-service-scopes)
   (delegations :initform (make-hash-table :test #'equal)
                :reader %identity-service-delegations)
   (delegation-order :initform '()
                     :accessor %identity-service-delegation-order)
   (delegation-children :initform (make-hash-table :test #'equal)
                        :reader %identity-service-delegation-children)
   (delegation-listeners :initform '()
                         :accessor %identity-service-delegation-listeners)
   (trust-policies :initform (make-hash-table :test #'equal)
                   :reader %identity-service-trust-policies)
   (trust-policy-order :initform '()
                       :accessor %identity-service-trust-policy-order)
   (trust-evidence :initform (make-hash-table :test #'equal)
                   :reader %identity-service-trust-evidence)
   (trust-evidence-order :initform '()
                         :accessor %identity-service-trust-evidence-order)
   (trust-records :initform (make-hash-table :test #'equal)
                  :reader %identity-service-trust-records)
   (trust-record-order :initform '()
                       :accessor %identity-service-trust-record-order)
   (federations :initform (make-hash-table :test #'equal)
                :reader %identity-service-federations)
   (federation-order :initform '()
                     :accessor %identity-service-federation-order)
   (mappings :initform (make-hash-table :test #'equal)
             :reader %identity-service-mappings)
   (mapping-order :initform '()
                  :accessor %identity-service-mapping-order)
   (federation-adapters :initform (make-hash-table :test #'equal)
                        :reader %identity-service-federation-adapters)
   (lock :initform (make-lock :name "identity-service")
         :reader %identity-service-lock))
  (:documentation "RFC-0023 identity service coordinating identity/principal
registries, credential references and authentication providers, tenant and
scope boundaries, delegation chains, trust records/policies, and federation
identity-mapping adapters."))

(defmethod trusted-tenant-context-creator-p ((service identity-service))
  (declare (ignore service))
  t)

(defun make-identity-service (&key (name "default-identity-service")
                                   security-manager security-pipeline
                                   event-sink store persistence-service
                                   repository codec-registry)
  "Create an IDENTITY-SERVICE with in-memory registries and injected security
integration points. STORE, or PERSISTENCE-SERVICE/REPOSITORY, enables durable
identity record persistence through AILH-PERSISTENCE protocols."
  (when (and security-manager
             (not (typep security-manager 'security-manager)))
    (error 'identity-invalid
           :reason "Identity service security-manager must be NIL or a SECURITY-MANAGER."))
  (when (and security-pipeline
             (not (typep security-pipeline 'security-decision-pipeline)))
    (error 'identity-invalid
           :reason "Identity service security-pipeline must be NIL or a SECURITY-DECISION-PIPELINE."))
  (when (and event-sink (not (functionp event-sink)))
    (error 'identity-invalid
           :reason "Identity service event-sink must be NIL or a function."))
  (when (and store (not (typep store 'identity-store)))
    (error 'identity-invalid
           :reason "Identity service store must be NIL or an IDENTITY-STORE."))
  (let ((effective-store
          (or store
              (when (or persistence-service repository)
                (make-identity-store
                 :repository repository
                 :persistence-service persistence-service
                 :codec-registry (or codec-registry
                                     (current-persistence-codec-registry)))))))
    (make-instance 'identity-service
                   :name name
                   :security-manager security-manager
                   :security-pipeline security-pipeline
                   :event-sink event-sink
                   :store effective-store)))

(defun %store-entry (table id value order replace condition-type description)
  (multiple-value-bind (existing present-p) (gethash id table)
    (declare (ignore existing))
    (when (and present-p (not replace))
      (error condition-type
             :reason (format nil "~A ~S already exists." description id)))
    (setf (gethash id table) value)
    (if present-p order (append order (list id)))))

(defun %identity-service-bump-revocation-epoch (service)
  "Advance SERVICE's revocation epoch after a security-relevant mutation."
  (with-lock ((%identity-service-lock service))
    (incf (slot-value service 'revocation-epoch))))

(defun identity-service-revocation-epoch (service)
  "Return SERVICE's monotonic revocation epoch.

Authorization caches must include this epoch so revocation/suspension/rotation
invalidates cached decisions fail closed."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (slot-value service 'revocation-epoch)))

(defun %revoke-principal-capabilities (service principal-id &key reason)
  (let ((manager (identity-service-security-manager service)))
    (when manager
      (dolist (capability (list-capabilities manager :subject principal-id
                                                       :active-only t))
        (revoke-capability manager capability
                           :reason (or reason "identity-revoked")
                           :cascade t)))))

(defun %ordered-values (table order predicate)
  (let ((values '()))
    (dolist (id order)
      (let ((value (gethash id table)))
        (when (and value (or (null predicate) (funcall predicate value)))
          (setf values (append values (list value))))))
    values))

;;; Identity registry

(defun register-identity (service identity &key (replace nil))
  "Register IDENTITY in SERVICE's identity registry."
  (check-type service identity-service)
  (check-type identity identity)
  (let ((payload (list :identity-id (identity-id identity)
                       :identity-type (identity-type identity)
                       :tenant-id (identity-tenant-id identity)
                       :status (identity-status identity))))
    (with-lock ((%identity-service-lock service))
      (setf (%identity-service-identity-order service)
            (%store-entry (%identity-service-identities service)
                          (identity-id identity) identity
                          (%identity-service-identity-order service)
                          replace 'identity-invalid "Identity")))
    (%emit-domain-event service :identity/registered payload)
    identity))

(defun create-identity (service &key id (identity-type :agent) issuer subject
                               tenant-id attributes (status :active) created-at
                               expires-at metadata)
  "Create and register an IDENTITY in SERVICE."
  (register-identity
   service
   (make-identity :id id
                  :identity-type identity-type
                  :issuer issuer
                  :subject subject
                  :tenant-id tenant-id
                  :attributes attributes
                  :status status
                  :created-at created-at
                  :expires-at expires-at
                  :metadata metadata)))

(defun find-identity (service id)
  "Return the registered identity with ID, or NIL."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (gethash id (%identity-service-identities service))))

(defun list-identities (service &key identity-type tenant-id)
  "Return registered identities, optionally filtered by type and tenant."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (%ordered-values
     (%identity-service-identities service)
     (%identity-service-identity-order service)
     (lambda (identity)
       (and (or (null identity-type)
                (eq identity-type (identity-type identity)))
            (or (null tenant-id)
                (equal tenant-id (identity-tenant-id identity))))))))

(defun %require-identity (service id)
  (or (find-identity service id)
      (error 'identity-not-found
             :identity-id id
             :reason (format nil "Identity ~S is not registered." id))))

(defun verify-identity (service id &key attributes)
  "Mark identity ID as verified, optionally replacing safe attributes."
  (check-type service identity-service)
  (let ((identity (with-lock ((%identity-service-lock service))
                    (gethash id (%identity-service-identities service)))))
    (unless identity
      (error 'identity-not-found
             :identity-id id
             :reason "Identity is not registered."))
    (when (eq :revoked (identity-status identity))
      (error 'identity-revoked
             :identity-id id
             :reason "Cannot verify a revoked identity."))
    (when (and attributes (not (%proper-plist-p attributes)))
      (error 'identity-invalid
             :reason "Identity verification attributes must be NIL or a property list."))
    (setf (identity-status identity) :verified)
    (when attributes
      (setf (slot-value identity 'attributes) (%redact-plist attributes)))
    (%emit-domain-event service :identity/verified
                        (list :identity-id id :status :verified))
    identity))

(defun suspend-identity (service id &key reason)
  "Suspend identity ID."
  (check-type service identity-service)
  (let ((identity (with-lock ((%identity-service-lock service))
                    (gethash id (%identity-service-identities service)))))
    (unless identity
      (error 'identity-not-found
             :identity-id id
             :reason "Identity is not registered."))
    (setf (identity-status identity) :suspended)
    (%identity-service-bump-revocation-epoch service)
    (%emit-domain-event service :identity/suspended
                        (list :identity-id id :status :suspended
                              :reason reason))
    identity))

(defun revoke-identity (service id &key reason)
  "Revoke identity ID and fail closed on its credentials, principals, and
delegations. Revocation is immediately effective; cached tokens cannot bypass
the registry check."
  (check-type service identity-service)
  (let ((identity (with-lock ((%identity-service-lock service))
                    (gethash id (%identity-service-identities service)))))
    (unless identity
      (error 'identity-not-found
             :identity-id id
             :reason "Identity is not registered."))
    (setf (identity-status identity) :revoked)
    (let ((principals '()))
      (with-lock ((%identity-service-lock service))
        (dolist (credential-id (%identity-service-credential-order service))
          (let ((credential (gethash credential-id
                                     (%identity-service-credentials service))))
            (when (and credential
                       (equal id (credential-identity-id credential))
                       (not (eq :revoked (credential-status credential))))
              (setf (credential-status credential) :revoked
                    (credential-revoked-at credential) (platform-universal-time)
                    (credential-revocation-reason credential)
                    (or reason "identity-revoked")))))
        (dolist (principal-id (%identity-service-principal-order service))
          (let ((principal (gethash principal-id
                                    (%identity-service-principals service))))
            (when (and principal
                       (or (equal principal-id id)
                           (let ((principal-identity (principal-identity principal)))
                             (and principal-identity
                                  (equal id (identity-id principal-identity))))))
              (setf (principal-status principal) :revoked)
              (setf principals (append principals (list principal)))))))
      (dolist (principal principals)
        (%emit-domain-event
         service :principal/disabled
         (list :principal-id (principal-id principal)
               :identity-id id :status :revoked :reason reason)))
      (%emit-domain-event service :identity/revoked
                          (list :identity-id id :status :revoked :reason reason))
      (let ((principal-ids (remove-duplicates
                            (cons id (mapcar #'principal-id principals))
                            :test #'equal)))
        (dolist (principal-id principal-ids)
          (revoke-delegations-for-principal service principal-id :reason reason)
          (%revoke-principal-capabilities service principal-id :reason reason)))
      (%identity-service-bump-revocation-epoch service)
      identity)))

;;; Agent and workload identities

(defun create-agent-identity (service &key id issuer subject tenant-id
                                      attributes (status :active) created-at
                                      expires-at metadata definition-id
                                      definition-version run-id
                                      parent-principal-id
                                      (principal-p t) tenant-context)
  "Create and register an AGENT-IDENTITY. When PRINCIPAL-P is true (default),
also register its corresponding principal identity."
  (let ((identity
          (make-agent-identity :id id :issuer issuer :subject subject
                               :tenant-id tenant-id :attributes attributes
                               :status status :created-at created-at
                               :expires-at expires-at :metadata metadata
                               :definition-id definition-id
                               :definition-version definition-version
                               :run-id run-id
                               :parent-principal-id parent-principal-id)))
    (register-identity service identity)
    (when principal-p
      (%ensure-principal-for-identity service identity
                                      :tenant-context tenant-context))
    identity))

(defun register-agent-identity (service identity &key (replace nil) (principal-p nil))
  "Register an existing AGENT-IDENTITY in SERVICE."
  (check-type identity agent-identity)
  (register-identity service identity :replace replace)
  (when principal-p
    (%ensure-principal-for-identity service identity))
  identity)

(defun bind-agent-run-identity (service definition-identity run-id
                                &key id tenant-id attributes created-at
                                expires-at metadata parent-principal-id
                                (principal-p t) tenant-context)
  "Create a bounded Agent Run identity bound to DEFINITION-IDENTITY and RUN-ID."
  (let* ((definition-id (cond
                          ((typep definition-identity 'agent-identity)
                           (or (agent-identity-definition-id definition-identity)
                               (identity-id definition-identity)))
                          ((typep definition-identity 'identity)
                           (identity-id definition-identity))
                          (t definition-identity)))
         (definition-version (and (typep definition-identity 'agent-identity)
                                  (agent-identity-definition-version
                                   definition-identity)))
         (identity
           (make-agent-run-identity
            :id (or id run-id)
            :definition-id definition-id
            :definition-version definition-version
            :run-id run-id
            :tenant-id (or tenant-id
                           (and (typep definition-identity 'identity)
                                (identity-tenant-id definition-identity)))
            :attributes attributes
            :created-at created-at
            :expires-at expires-at
            :metadata metadata
            :parent-principal-id parent-principal-id)))
    (register-identity service identity)
    (when principal-p
      (%ensure-principal-for-identity service identity
                                      :tenant-context tenant-context))
    identity))

(defun register-workload-identity (service identity &key (replace nil)
                                                     (principal-p nil))
  "Register an existing WORKLOAD-IDENTITY in SERVICE."
  (check-type identity workload-identity)
  (register-identity service identity :replace replace)
  (when principal-p
    (%ensure-principal-for-identity service identity))
  identity)

(defun create-workload-identity (service &key id runtime-id tenant-id audience
                                        allowed-scopes allowed-scope issuer
                                        subject attributes (status :active)
                                        created-at expires-at metadata
                                        (principal-p t) tenant-context)
  "Create and register a WORKLOAD-IDENTITY, optionally with its runtime
principal."
  (let ((identity
          (make-workload-identity :id id :runtime-id runtime-id
                                  :tenant-id tenant-id :audience audience
                                  :allowed-scopes allowed-scopes
                                  :allowed-scope allowed-scope
                                  :issuer issuer :subject subject
                                  :attributes attributes :status status
                                  :created-at created-at :expires-at expires-at
                                  :metadata metadata)))
    (register-identity service identity)
    (when principal-p
      (%ensure-principal-for-identity service identity
                                      :tenant-context tenant-context))
    identity))

(defun find-workload-identity (service id)
  "Return the registered workload identity with ID, or NIL."
  (let ((identity (find-identity service id)))
    (and (typep identity 'workload-identity) identity)))

(defun list-workload-identities (service)
  "Return registered workload identities in creation order."
  (remove-if-not (lambda (identity) (typep identity 'workload-identity))
                 (list-identities service)))

;;; Principal registry

(defun %principal-tenant-context (service tenant-id &optional existing)
  (cond
    (existing existing)
    ((null tenant-id) nil)
    (t (handler-case (create-tenant-context service tenant-id)
         (identity-error () nil)))))

(defun %ensure-principal-for-identity (service identity &key tenant-context)
  (let ((existing (with-lock ((%identity-service-lock service))
                    (or (gethash (identity-id identity)
                                 (%identity-service-principals service))
                        (let ((found nil))
                          (maphash (lambda (id principal)
                                     (declare (ignore id))
                                     (let ((principal-identity
                                             (principal-identity principal)))
                                       (when (and principal-identity
                                                  (equal (identity-id identity)
                                                         (identity-id principal-identity)))
                                         (setf found principal))))
                                   (%identity-service-principals service))
                          found)))))
    (if existing
        existing
        (let* ((context (or tenant-context
                            (%principal-tenant-context
                             service (identity-tenant-id identity))))
               (principal
                 (make-principal
                  :id (identity-id identity)
                  :identity identity
                  :principal-type (identity-type identity)
                  :tenant-context context
                  :attributes (identity-attributes identity)
                  :status (identity-status identity)
                  :metadata (identity-metadata identity))))
          (register-principal service principal)))))

(defun register-principal (service principal &key (replace nil))
  "Register PRINCIPAL in SERVICE's principal registry."
  (check-type service identity-service)
  (check-type principal principal)
  (with-lock ((%identity-service-lock service))
    (setf (%identity-service-principal-order service)
          (%store-entry (%identity-service-principals service)
                        (principal-id principal) principal
                        (%identity-service-principal-order service)
                        replace 'identity-invalid "Principal")))
  (%emit-domain-event service :principal/created
                      (list :principal-id (principal-id principal)
                            :principal-type (principal-type principal)
                            :tenant-id (let ((context
                                               (principal-tenant-context principal)))
                                         (and context
                                              (tenant-context-tenant-id context)))
                            :status (principal-status principal)))
  principal)

(defun create-principal (service &key id identity (principal-type :agent)
                                tenant-context attributes (status :active)
                                trust-context metadata)
  "Create and register a PRINCIPAL in SERVICE."
  (let* ((identity-object
           (cond
             ((typep identity 'identity) identity)
             ((and identity (find-identity service identity)))
             (t nil)))
         (effective-tenant-context
           (or tenant-context
               (and identity-object
                    (%principal-tenant-context
                     service (identity-tenant-id identity-object)))))
         (principal
           (make-principal :id id :identity identity-object
                           :principal-type principal-type
                           :tenant-context effective-tenant-context
                           :attributes attributes :status status
                           :trust-context trust-context :metadata metadata)))
    (register-principal service principal)))

(defun find-principal (service id)
  "Return the registered principal with ID, or NIL."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (gethash id (%identity-service-principals service))))

(defun list-principals (service &key principal-type tenant-id)
  "Return registered principals, optionally filtered by type/tenant."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (%ordered-values
     (%identity-service-principals service)
     (%identity-service-principal-order service)
     (lambda (principal)
       (and (or (null principal-type)
                (eq principal-type (principal-type principal)))
            (or (null tenant-id)
                (let ((context (principal-tenant-context principal)))
                  (and context
                       (equal tenant-id
                              (tenant-context-tenant-id context))))))))))

(defun %require-principal (service id)
  (or (find-principal service id)
      (error 'principal-not-found
             :principal-id id
             :reason (format nil "Principal ~S is not registered." id))))

(defun %resolve-principal-object (service principal-or-id)
  (cond
    ((typep principal-or-id 'principal) principal-or-id)
    ((typep principal-or-id 'identity)
     (%ensure-principal-for-identity service principal-or-id))
    (t (or (find-principal service principal-or-id)
           (let ((identity (find-identity service principal-or-id)))
             (and identity
                  (%ensure-principal-for-identity service identity)))
           (error 'principal-not-found
                  :principal-id principal-or-id
                  :reason "Principal is not registered.")))))

(defun disable-principal (service id &key reason)
  "Disable principal ID and fail closed for subsequent authentication."
  (check-type service identity-service)
  (let ((principal (%require-principal service id)))
    (setf (principal-status principal) :disabled)
    (revoke-delegations-for-principal service id :reason reason)
    (%revoke-principal-capabilities service id :reason reason)
    (%identity-service-bump-revocation-epoch service)
    (%emit-domain-event service :principal/disabled
                        (list :principal-id id :status :disabled
                              :reason reason))
    principal))

;;; Credentials and authentication providers

(defun register-authentication-provider (service provider &key (replace nil))
  "Register an AUTHENTICATION-PROVIDER in SERVICE."
  (check-type service identity-service)
  (check-type provider authentication-provider)
  (with-lock ((%identity-service-lock service))
    (multiple-value-bind (existing present-p)
        (gethash (authentication-provider-id provider)
                 (%identity-service-providers service))
      (declare (ignore existing))
      (when (and present-p (not replace))
        (error 'identity-credential-invalid
               :reason (format nil "Authentication provider ~S already exists."
                               (authentication-provider-id provider)))))
    (setf (gethash (authentication-provider-id provider)
                   (%identity-service-providers service))
          provider))
  provider)

(defun find-authentication-provider (service id)
  "Return the registered authentication provider with ID, or NIL."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (gethash id (%identity-service-providers service))))

(defun register-credential (service credential &key (replace nil))
  "Register IDENTITY-CREDENTIAL metadata in SERVICE."
  (check-type service identity-service)
  (check-type credential identity-credential)
  (with-lock ((%identity-service-lock service))
    (setf (%identity-service-credential-order service)
          (%store-entry (%identity-service-credentials service)
                        (credential-id credential) credential
                        (%identity-service-credential-order service)
                        replace 'identity-credential-invalid "Credential")))
  credential)

(defun create-credential (service &key id credential-id identity-id
                                   (credential-type :api-key) issuer reference
                                   secret-reference provider-id (status :active)
                                   issued-at expires-at scope metadata)
  "Create and register credential metadata holding only a provider reference."
  (unless (find-identity service identity-id)
    (error 'identity-not-found
           :identity-id identity-id
           :reason "Credential identity is not registered."))
  (register-credential
   service
   (make-identity-credential :id (or id credential-id (%new-id "credential"))
                             :identity-id identity-id
                             :credential-type credential-type
                             :issuer issuer
                             :reference reference
                             :secret-reference secret-reference
                             :provider-id provider-id
                             :status status
                             :issued-at issued-at
                             :expires-at expires-at
                             :scope scope
                             :metadata metadata)))

(defun find-credential (service id)
  "Return the registered credential with ID, or NIL."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (gethash id (%identity-service-credentials service))))

(defun list-credentials (service &key identity-id)
  "Return registered credentials, optionally filtered by identity."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (%ordered-values
     (%identity-service-credentials service)
     (%identity-service-credential-order service)
     (lambda (credential)
       (or (null identity-id)
           (equal identity-id (credential-identity-id credential)))))))

(defun %require-credential (service credential-or-id)
  (let ((credential (if (typep credential-or-id 'identity-credential)
                        credential-or-id
                        (find-credential service credential-or-id))))
    (unless credential
      (error 'identity-credential-invalid
             :credential-id (and (not (typep credential-or-id 'identity-credential))
                                 credential-or-id)
             :reason "Credential is not registered."))
    credential))

(defun %check-identity-usable (identity &key (now (platform-universal-time)))
  (unless identity
    (error 'identity-not-found :reason "Identity is not registered."))
  (case (identity-status identity)
    (:revoked
     (error 'identity-revoked
            :identity-id (identity-id identity)
            :reason "Identity is revoked."))
    (:expired
     (error 'identity-expired
            :identity-id (identity-id identity)
            :expires-at (identity-expires-at identity)
            :reason "Identity is expired."))
    ((:suspended :disabled)
     (error 'identity-invalid
            :reason (format nil "Identity ~S is ~S."
                            (identity-id identity) (identity-status identity)))))
  (when (identity-expired-p identity :now now)
    (error 'identity-expired
           :identity-id (identity-id identity)
           :expires-at (identity-expires-at identity)
           :reason "Identity is expired."))
  identity)

(defun validate-identity-credential (service credential identity
                                     &key (now (platform-universal-time)))
  "Validate that CREDENTIAL belongs to IDENTITY and is active at NOW."
  (check-type service identity-service)
  (let ((credential (%require-credential service credential))
        (identity (if (typep identity 'identity)
                      identity
                      (find-identity service identity))))
    (%check-identity-usable identity :now now)
    (unless (equal (credential-identity-id credential)
                   (identity-id identity))
      (error 'identity-credential-invalid
             :credential-id (credential-id credential)
             :reason "Credential does not belong to the identity."))
    (unless (credential-active-p credential :now now)
      (error 'identity-credential-invalid
             :credential-id (credential-id credential)
             :reason "Credential is not active or is expired."))
    credential))

(defun authenticate-principal (service credential-or-id context
                                &key (now (platform-universal-time)))
  "Authenticate CREDENTIAL-OR-ID under AUTHENTICATION-CONTEXT and return the
resolved PRINCIPAL. Credential secrets never enter or leave this call; only the
provider reference and safe verification claims are used."
  (check-type service identity-service)
  (let* ((credential (%require-credential service credential-or-id))
         (context (or context
                      (make-authentication-context :now now))))
    (unless (typep context 'authentication-context)
      (error 'identity-credential-invalid
             :reason "Authentication context must be an AUTHENTICATION-CONTEXT."))
    (unless (credential-active-p credential :now now)
      (error 'identity-authentication-failed
             :provider-id (credential-provider-id credential)
             :reason "Credential is revoked, rotated, or expired."))
    (let* ((identity (%check-identity-usable
                      (find-identity service (credential-identity-id credential))
                      :now now))
           (provider (find-authentication-provider
                      service (credential-provider-id credential))))
      (unless provider
        (error 'identity-authentication-failed
               :provider-id (credential-provider-id credential)
               :reason "Credential provider is not registered."))
      (when (and (authentication-context-issuer context)
                 (credential-issuer credential)
                 (not (equal (authentication-context-issuer context)
                             (credential-issuer credential))))
        (error 'identity-authentication-failed
               :provider-id (credential-provider-id credential)
               :reason "Authentication context issuer does not match credential issuer."))
      (when (and (authentication-context-subject context)
                 (not (equal (authentication-context-subject context)
                             (identity-id identity))))
        (error 'identity-authentication-failed
               :provider-id (credential-provider-id credential)
               :reason "Authentication context subject does not match credential identity."))
      (let* ((claims (provider-authenticate provider credential context))
             (claimed-identity (getf claims :identity-id))
             (claimed-tenant (getf claims :tenant-id))
             (claimed-expires (getf claims :expires-at))
             (context-tenant (authentication-context-tenant-id context))
             (actual-tenant (identity-tenant-id identity)))
        (when (and claimed-identity
                   (not (equal claimed-identity (identity-id identity))))
          (error 'identity-authentication-failed
                 :provider-id (credential-provider-id credential)
                 :reason "Provider claims do not match the credential identity."))
        (when (and claimed-tenant actual-tenant
                   (not (equal claimed-tenant actual-tenant)))
          (error 'principal-tenant-mismatch
                 :principal-id (identity-id identity)
                 :expected-tenant-id actual-tenant
                 :actual-tenant-id claimed-tenant
                 :reason "Authenticated tenant claim does not match identity tenant."))
        (when (and context-tenant actual-tenant
                   (not (equal context-tenant actual-tenant)))
          (error 'principal-tenant-mismatch
                 :principal-id (identity-id identity)
                 :expected-tenant-id context-tenant
                 :actual-tenant-id actual-tenant
                 :reason "Authentication context tenant does not match identity tenant."))
        (when (and claimed-expires
                   (or (not (%time-value-p claimed-expires))
                       (>= now claimed-expires)))
          (error 'identity-authentication-failed
                 :provider-id (credential-provider-id credential)
                 :reason "Provider-verified credential has expired."))
        (let ((principal (%ensure-principal-for-identity service identity)))
          (unless (principal-active-p principal)
            (error 'principal-disabled
                   :principal-id (principal-id principal)
                   :reason "Resolved principal is disabled."))
          (%emit-domain-event service :identity/verified
                              (list :identity-id (identity-id identity)
                                    :principal-id (principal-id principal)
                                    :status :verified
                                    :method (authentication-context-method context)))
          principal)))))

(defun rotate-identity-credential (service credential-or-id
                                   &key new-reference id metadata
                                        (now (platform-universal-time)))
  "Rotate CREDENTIAL-OR-ID through its provider and register a new credential
record referencing the new provider secret. The old record becomes :rotated."
  (check-type service identity-service)
  (let* ((credential (%require-credential service credential-or-id))
         (identity (%check-identity-usable
                    (find-identity service (credential-identity-id credential))
                    :now now))
         (provider (find-authentication-provider
                    service (credential-provider-id credential))))
    (unless provider
      (error 'identity-authentication-failed
             :provider-id (credential-provider-id credential)
             :reason "Credential provider is not registered."))
    (let* ((provider-result
             (provider-rotate-credential provider credential new-reference))
           (effective-reference
             (or new-reference
                 (and (stringp provider-result) provider-result)
                 (and (%identifier-p provider-result) provider-result)
                 (and (%proper-plist-p provider-result)
                      (or (getf provider-result :reference)
                          (getf provider-result :secret-reference)))
                 (format nil "rotated:~A"
                         (or id (credential-id credential)))))
           (effective-id (or id (%new-id "credential")))
           (new-credential
             (make-identity-credential
              :id effective-id
              :identity-id (identity-id identity)
              :credential-type (credential-type credential)
              :issuer (credential-issuer credential)
              :reference effective-reference
              :provider-id (credential-provider-id credential)
              :status :active
              :issued-at now
              :expires-at (credential-expires-at credential)
              :scope (credential-scope credential)
              :metadata metadata)))
      (setf (credential-status credential) :rotated
            (credential-rotated-at credential) now)
      (register-credential service new-credential)
      (%identity-service-bump-revocation-epoch service)
      (%emit-domain-event service :identity/credential-rotated
                          (list :identity-id (identity-id identity)
                                :credential-id effective-id
                                :previous-credential-id (credential-id credential)))
      new-credential)))

(defun revoke-identity-credential (service credential-or-id &key reason)
  "Revoke CREDENTIAL-OR-ID locally and notify its provider."
  (check-type service identity-service)
  (let* ((credential (%require-credential service credential-or-id))
         (provider (find-authentication-provider
                    service (credential-provider-id credential))))
    (setf (credential-status credential) :revoked
          (credential-revoked-at credential) (platform-universal-time)
          (credential-revocation-reason credential) reason)
    (when provider
      (provider-revoke-credential provider credential reason))
    (%identity-service-bump-revocation-epoch service)
    (%emit-domain-event service :identity/credential-revoked
                        (list :identity-id (credential-identity-id credential)
                              :credential-id (credential-id credential)
                              :reason reason))
    credential))

;;; Tenant registry, trusted contexts, and scope boundaries

(defun register-tenant (service tenant &key (replace nil))
  "Register TENANT in SERVICE."
  (check-type service identity-service)
  (check-type tenant tenant)
  (with-lock ((%identity-service-lock service))
    (setf (%identity-service-tenant-order service)
          (%store-entry (%identity-service-tenants service)
                        (tenant-id tenant) tenant
                        (%identity-service-tenant-order service)
                        replace 'identity-invalid "Tenant")))
  (%emit-domain-event service :tenant/created
                      (list :tenant-id (tenant-id tenant)
                            :name (tenant-name tenant)
                            :status (tenant-status tenant)
                            :isolation-mode (tenant-isolation-mode tenant)))
  tenant)

(defun create-tenant (service &key id name (status :active) parent-tenant-id
                               (isolation-mode :logical) policy-set quotas
                               (epoch 1) metadata)
  "Create and register a TENANT."
  (register-tenant
   service
   (make-tenant :id id :name name :status status
                :parent-tenant-id parent-tenant-id
                :isolation-mode isolation-mode :policy-set policy-set
                :quotas quotas :epoch epoch :metadata metadata)))

(defun find-tenant (service id)
  "Return the registered tenant with ID, or NIL."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (gethash id (%identity-service-tenants service))))

(defun list-tenants (service)
  "Return registered tenants in creation order."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (%ordered-values (%identity-service-tenants service)
                     (%identity-service-tenant-order service)
                     nil)))

(defun %require-tenant (service id)
  (or (find-tenant service id)
      (error 'tenant-not-found
             :tenant-id id
             :reason (format nil "Tenant ~S is not registered." id))))

(defun suspend-tenant (service id &key reason)
  "Suspend tenant ID."
  (check-type service identity-service)
  (let ((tenant (%require-tenant service id)))
    (setf (tenant-status tenant) :suspended)
    (%identity-service-bump-revocation-epoch service)
    (%emit-domain-event service :tenant/suspended
                        (list :tenant-id id :status :suspended
                              :reason reason))
    tenant))

(defun create-tenant-context (service tenant-id &key policy-version
                                                isolation-mode epoch)
  "Create a trusted tenant context for TENANT-ID.

Only this identity service creates the context; callers cannot pass a raw
tenant id from prompts or tool arguments as a trusted context."
  (check-type service identity-service)
  (let ((tenant (%require-tenant service tenant-id)))
    (unless (tenant-active-p tenant)
      (error 'tenant-disabled
             :tenant-id tenant-id
             :reason "Tenant is not active."))
    (make-tenant-context
     :tenant-id tenant-id
     :tenant-epoch (or epoch (tenant-epoch tenant))
     :isolation-mode (or isolation-mode (tenant-isolation-mode tenant))
     :policy-version (or policy-version (tenant-version tenant))
     :trusted-creator service)))

(defun resolve-tenant-context (service principal tenant-id
                               &key context policy-version isolation-mode epoch)
  "Resolve a validated tenant context for PRINCIPAL and TENANT-ID.

If CONTEXT is supplied it must be a trusted TENANT-CONTEXT matching TENANT-ID
and the principal's bound tenant context. Otherwise a trusted context is
created by the identity service after validating that the tenant is active."
  (check-type service identity-service)
  (let* ((tenant (%require-tenant service tenant-id))
         (principal-object (and principal
                                (%resolve-principal-object service principal)))
         (principal-context (and principal-object
                                 (principal-tenant-context principal-object))))
    (unless (tenant-active-p tenant)
      (error 'tenant-disabled
             :tenant-id tenant-id
             :reason "Tenant is not active."))
    (when (and principal-context
               (not (equal tenant-id
                           (tenant-context-tenant-id principal-context))))
      (error 'principal-tenant-mismatch
             :principal-id (principal-id principal-object)
             :expected-tenant-id (tenant-context-tenant-id principal-context)
             :actual-tenant-id tenant-id
             :reason "Principal is bound to a different tenant."))
    (cond
      (context
       (unless (typep context 'tenant-context)
         (error 'tenant-context-invalid
                :reason "Context must be a TENANT-CONTEXT."))
       (unless (equal tenant-id (tenant-context-tenant-id context))
         (error 'tenant-isolation-violation
                :tenant-id (tenant-context-tenant-id context)
                :resource-tenant-id tenant-id
                :reason "Tenant context does not match the requested tenant."))
       (unless (tenant-context-valid-p context :tenant tenant)
         (error 'tenant-context-invalid
                :reason "Tenant context is not valid for the current tenant."))
       context)
      (principal-context principal-context)
      (t (create-tenant-context service tenant-id
                                :policy-version policy-version
                                :isolation-mode isolation-mode
                                :epoch epoch)))))

(defun register-identity-scope (service scope &key (replace nil))
  "Register an IDENTITY-SCOPE boundary in SERVICE."
  (check-type service identity-service)
  (check-type scope identity-scope)
  (with-lock ((%identity-service-lock service))
    (multiple-value-bind (existing present-p)
        (gethash (identity-scope-id scope) (%identity-service-scopes service))
      (declare (ignore existing))
      (when (and present-p (not replace))
        (error 'identity-invalid
               :reason (format nil "Identity scope ~S already exists."
                               (identity-scope-id scope)))))
    (setf (gethash (identity-scope-id scope) (%identity-service-scopes service))
          scope))
  scope)

(defun create-identity-scope (service &key id tenant-id (resource :all)
                                        (actions '(:all)) constraints)
  "Create and register an IDENTITY-SCOPE boundary."
  (register-identity-scope
   service
   (make-identity-scope :id id :tenant-id tenant-id :resource resource
                        :actions actions :constraints constraints)))

(defun find-identity-scope (service id)
  "Return the registered identity scope with ID, or NIL."
  (check-type service identity-service)
  (with-lock ((%identity-service-lock service))
    (gethash id (%identity-service-scopes service))))
