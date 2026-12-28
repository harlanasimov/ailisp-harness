(in-package #:ailh-tests)

(in-suite :ailh-identity)

(defun id-accept-credential-provider ()
  (ailh-identity:make-function-authentication-provider
   :id :acc-provider
   :credential-types '(:api-key)
   :authenticate (lambda (credential context)
                   (declare (ignore credential context))
                   (list :authenticated-p t
                         :identity-id "agent:acceptance"
                         :tenant-id "tenant-a"
                         :expires-at 9999999999))
   :rotate (lambda (credential new-reference)
             (declare (ignore credential))
             new-reference)
   :revoke (lambda (credential reason)
             (declare (ignore credential reason))
             t)))

(test rfc-0023-acceptance-identity-principal-and-tenant-foundations
  (let* ((service (id-test-service))
         (tenant (ailh-identity:create-tenant
                  service :id "tenant-a" :name "Tenant A"))
         (context (ailh-identity:create-tenant-context service "tenant-a"))
         (identity (ailh-identity:create-identity
                    service :id "agent:acceptance"
                    :identity-type :agent :tenant-id "tenant-a"
                    :attributes (list :role "reader")))
         (principal (ailh-identity:create-principal
                     service :id "agent:acceptance" :identity identity
                     :principal-type :agent :tenant-context context)))
    (declare (ignore tenant))
    ;; Criteria 1, 5, 7: stable identity, identity/principal separation,
    ;; trusted tenant-context creation.
    (is (eq identity (ailh-identity:find-identity
                      service "agent:acceptance")))
    (is (equal "agent:acceptance"
               (ailh-identity:identity-id
                (ailh-identity:find-identity service "agent:acceptance"))))
    (is (not (eq identity principal)))
    (is (eq identity (ailh-identity:principal-identity principal)))
    (is (eq :agent (ailh-identity:principal-type principal)))
    (is (typep (ailh-identity:tenant-context-trusted-creator context)
               'ailh-identity:identity-service))
    (signals ailh-identity:tenant-context-invalid
      (ailh-identity:make-tenant-context
       :tenant-id "tenant-a" :tenant-epoch 1 :isolation-mode :logical
       :policy-version 1 :trusted-creator :agent-prompt-text))
    ;; Criteria 2, 3: definition/run identity separation and run principal context.
    (let* ((definition-identity
             (ailh-identity:create-agent-identity
              service :id "agent:definition" :definition-id "def:acceptance"
              :definition-version "1.0.0" :tenant-id "tenant-a"
              :tenant-context context))
           (run-identity
             (ailh-identity:bind-agent-run-identity
              service definition-identity "run-acceptance"
              :tenant-context context))
           (run-principal
             (ailh-identity:find-principal
              service (ailh-identity:identity-id run-identity))))
      (is (typep definition-identity 'ailh-identity:agent-identity))
      (is (not (equal (ailh-identity:identity-id definition-identity)
                      (ailh-identity:identity-id run-identity))))
      (is (equal "run-acceptance"
                 (ailh-identity:agent-identity-run-id run-identity)))
      (is (equal "def:acceptance"
                 (ailh-identity:agent-identity-definition-id run-identity)))
      (is (typep run-principal 'ailh-identity:principal))
      (is (eq context (ailh-identity:principal-tenant-context run-principal)))
      (let ((security-principal
              (ailh-identity:validated-security-principal
               service run-identity)))
        (is (equal "tenant-a"
                   (getf (ailh-security:security-principal-attributes
                          security-principal)
                         :tenant-id)))))
    ;; Criterion 4: independent workload identity.
    (let ((workload
            (ailh-identity:create-workload-identity
             service :id "workload:acceptance" :runtime-id "runtime:acceptance"
             :tenant-id "tenant-a" :audience "svc:acceptance"
             :allowed-scopes '(:tools/read) :tenant-context context)))
      (is (typep workload 'ailh-identity:workload-identity))
      (is (not (equal (ailh-identity:identity-id workload)
                      (ailh-identity:identity-id identity))))
      (is (equal "runtime:acceptance"
                 (ailh-identity:workload-identity-runtime-id workload)))
      (is (equal "svc:acceptance"
                 (ailh-identity:workload-identity-audience workload)))
      (is (equal "tenant-a"
                 (ailh-identity:workload-identity-tenant-id workload))))
    ;; Criterion 6: authentication does not authorize.
    (ailh-identity:register-authentication-provider
     service (id-accept-credential-provider))
    (let* ((credential
             (ailh-identity:create-credential
              service :id "cred-acceptance" :identity-id "agent:acceptance"
              :credential-type :api-key :issuer :test-issuer
              :reference "vault://acceptance/credential"
              :provider-id :acc-provider))
           (authenticated
             (ailh-identity:authenticate-principal
              service credential
              (ailh-identity:make-authentication-context
               :issuer :test-issuer :audience "acc" :subject "agent:acceptance"
               :tenant-id "tenant-a"))))
      (is (eq principal authenticated))
      (signals ailh-identity:identity-invalid
        (ailh-identity:authorize-identity-request
         service principal :read :resource "doc:acceptance")))))

(test rfc-0023-acceptance-tenant-ownership-and-repository-filter
  (let* ((store (ailh-identity:make-identity-store))
         (identity-a (ailh-identity:make-identity
                      :id "identity:acceptance-a" :identity-type :agent
                      :tenant-id "tenant-a"))
         (identity-b (ailh-identity:make-identity
                      :id "identity:acceptance-b" :identity-type :agent
                      :tenant-id "tenant-b"))
         (scope-a (ailh-identity:make-identity-scope
                   :id "scope:acceptance-a" :tenant-id "tenant-a"
                   :resource "doc:acceptance" :actions '(:read))))
    ;; Criterion 8: tenant ownership on identity resources.
    (is (equal "tenant-a"
               (ailh-identity:identity-record-tenant-id identity-a)))
    (is (equal "tenant-a"
               (ailh-identity:identity-scope-tenant-id scope-a)))
    (ailh-identity:identity-store-save store identity-a)
    (ailh-identity:identity-store-save store identity-b)
    ;; Criterion 9: repository tenant filtering.
    (let ((records-a (ailh-identity:identity-store-list
                      store :identity :tenant-id "tenant-a"))
          (records-b (ailh-identity:identity-store-list
                      store :identity :tenant-id "tenant-b")))
      (is (= 1 (length records-a)))
      (is (= 1 (length records-b)))
      (is (equal "identity:acceptance-a"
                 (ailh-identity:identity-id (first records-a))))
      (is (equal "identity:acceptance-b"
                 (ailh-identity:identity-id (first records-b)))))
    (multiple-value-bind (loaded record)
        (ailh-identity:identity-store-load
         store :identity "identity:acceptance-a" :tenant-id "tenant-a")
      (is (equal "identity:acceptance-a"
                 (ailh-identity:identity-id loaded)))
      (is (equal "tenant-a"
                 (getf (ailh-persistence:entity-metadata record)
                       :tenant-id))))
    (signals ailh-identity:tenant-isolation-violation
      (ailh-identity:identity-store-load
       store :identity "identity:acceptance-a" :tenant-id "tenant-b"))
    ;; A tenant-scoped store rejects cross-tenant saves and auto-filters lists.
    (let ((scoped (ailh-identity:make-identity-store :tenant-id "tenant-a")))
      (ailh-identity:identity-store-save scoped identity-a)
      (is (equal "tenant-a" (ailh-identity:identity-store-tenant-id scoped)))
      (signals ailh-identity:tenant-isolation-violation
        (ailh-identity:identity-store-save scoped identity-b))
      (is (= 1 (length (ailh-identity:identity-store-list scoped :identity)))))))

(test rfc-0023-acceptance-structured-decisions-and-policy-models
  (let* ((manager
           (ailh-security:make-security-manager
            :policies
            (list
             (ailh-security:make-security-policy
              :id :rfc-0023-model-policy
              :priority 100
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (let* ((principal
                         (ailh-security:security-request-principal request))
                       (attributes
                         (and principal
                              (ailh-security:security-principal-attributes
                               principal)))
                       (metadata (ailh-security:security-request-metadata request))
                       (action (ailh-security:security-request-action request)))
                  (case action
                    (:rbac-read
                     (ailh-security:make-policy-decision
                      :decision (if (equal "reader"
                                           (getf attributes :role))
                                    :allow :deny)
                      :reason "RBAC role check"
                      :matched-rules '(:rbac)))
                    (:abac-read
                     (ailh-security:make-policy-decision
                      :decision (if (equal (getf attributes :clearance)
                                           (getf metadata :classification))
                                    :allow :deny)
                      :reason "ABAC attribute check"
                      :matched-rules '(:abac)))
                    (:rebac-read
                     (ailh-security:make-policy-decision
                      :decision (if (equal (getf metadata :relation-owner)
                                           (ailh-security:security-principal-id
                                            principal))
                                    :allow :deny)
                      :reason "ReBAC relationship check"
                      :matched-rules '(:rebac)))
                    (:need-approval
                     (ailh-security:make-policy-decision
                      :decision :require-approval
                      :reason "approval required"
                      :approval-required-p t
                      :matched-rules '(:approval)))
                    (:indeterminate-read
                     (ailh-security:make-policy-decision
                      :decision :indeterminate
                      :reason "critical authorization data unavailable"
                      :matched-rules '(:indeterminate)))
                    (:forbidden
                     (ailh-security:make-policy-decision
                      :decision :deny
                      :reason "explicit deny"
                      :matched-rules '(:forbidden)))
                    (otherwise nil))))))))
         (pipeline
           (ailh-security:make-security-decision-pipeline
            :security-manager manager :approval-policy :defer))
         (service (id-test-service :security-manager manager
                                   :security-pipeline pipeline))
         (tenant (ailh-identity:create-tenant
                  service :id "tenant-a" :name "Tenant A"))
         (context (ailh-identity:create-tenant-context service "tenant-a"))
         (identity (ailh-identity:create-identity
                    service :id "agent:models" :identity-type :agent
                    :tenant-id "tenant-a"
                    :attributes '(:role "reader" :clearance "internal")))
         (principal (ailh-identity:create-principal
                     service :id "agent:models" :identity identity
                     :principal-type :agent :tenant-context context
                     :attributes '(:role "reader" :clearance "internal"))))
    (declare (ignore tenant))
    (ailh-identity:register-identity-security-policy
     manager service :replace t :priority 90
     :enforce-trust-for-sensitive-actions-p nil)
    (let ((rbac-result
            (ailh-identity:authorize-identity-request
             service principal :rbac-read :resource "doc:rbac"))
          (abac-result
            (ailh-identity:authorize-identity-request
             service principal :abac-read :resource "doc:abac"
             :metadata '(:classification "internal")))
          (rebac-allowed
            (ailh-identity:authorize-identity-request
             service principal :rebac-read :resource "doc:rebac"
             :metadata '(:relation-owner "agent:models")))
          (rebac-denied
            (ailh-identity:authorize-identity-request
             service principal :rebac-read :resource "doc:rebac"
             :metadata '(:relation-owner "agent:other")))
          (deny-result
            (ailh-identity:authorize-identity-request
             service principal :forbidden :resource "doc:forbidden"))
          (approval-result
            (ailh-identity:authorize-identity-request
             service principal :need-approval :resource "doc:approval"))
          (indeterminate-result
            (ailh-identity:authorize-identity-request
             service principal :indeterminate-read :resource "doc:critical")))
      ;; Criteria 11, 13: structured decisions with RBAC/ABAC/ReBAC.
      (dolist (result (list rbac-result abac-result rebac-allowed))
        (is (ailh-security:security-decision-result-allowed-p result)))
      (is (ailh-security:security-decision-result-denied-p rebac-denied))
      (let ((data (ailh-security:security-decision-result-data rbac-result)))
        (is (eq :allow (getf (getf data :decision) :decision)))
        (is (eq :allowed (getf (getf data :audit) :outcome)))
        (is (member :rbac (getf (getf data :decision) :matched-rules))))
      ;; Criterion 12: Allow, Deny, Approval, and Indeterminate (fail closed).
      (is (ailh-security:security-decision-result-denied-p deny-result))
      (is (ailh-security:security-decision-result-approval-required-p
           approval-result))
      (is (not (ailh-security:security-decision-result-allowed-p
                approval-result)))
      (let ((decision (ailh-security:security-decision-result-decision
                       indeterminate-result)))
        (is (eq :indeterminate (ailh-security:policy-decision-decision decision)))
        (is (ailh-security:policy-decision-indeterminate-p decision))
        (is (ailh-security:policy-decision-denied-p decision))
        (is (not (ailh-security:policy-decision-allowed-p decision)))
        (is (ailh-security:security-decision-result-denied-p
             indeterminate-result))))))

(test rfc-0023-acceptance-capability-delegation-trust-and-federation
  (multiple-value-bind (manager pipeline) (id-b3-pipeline)
    (let* ((service (id-test-service :security-manager manager
                                     :security-pipeline pipeline)))
      (multiple-value-bind (tenant context identity alice)
          (id-test-tenant-setup service)
        (declare (ignore tenant identity alice))
        (ailh-identity:register-identity-security-policy
         manager service :replace t :priority 90
         :enforce-trust-for-sensitive-actions-p nil)
        (ailh-identity:create-agent-identity
         service :id "agent:bob" :tenant-id "tenant-a"
         :tenant-context context)
        (ailh-identity:create-agent-identity
         service :id "agent:carol" :tenant-id "tenant-a"
         :tenant-context context)
        ;; Criteria 14-18: manager-issued capability with explicit subject,
        ;; audience, resource/action scope, constraints, expiry, revocation.
        (ailh-security:issue-capability
         manager
         :id "cap-acceptance" :issuer "agent:alice" :subject "agent:alice"
         :resource "tool:echo" :actions '(:tool-call :read)
         :audience '("svc:allowed" "svc:other")
         :constraints '(:session-id "session:acceptance")
         :issued-at 0 :expires-at 9999999999
         :delegation-policy '(:allowed t :delegable t :max-depth 3))
        (let ((capability (ailh-security:find-capability manager "cap-acceptance")))
          (is (equal "agent:alice"
                     (ailh-security:capability-subject capability)))
          (is (equal '("svc:allowed" "svc:other")
                     (ailh-security:capability-audience capability)))
          (is (equal '(:tool-call :read)
                     (ailh-security:capability-actions capability)))
          (is (equal "session:acceptance"
                     (ailh-security:capability-constraint
                      capability :session-id)))
          (is (ailh-security:validate-capability
               manager capability "agent:alice" "tool:echo" :tool-call
               :context '(:audience "svc:allowed"
                          :session-id "session:acceptance")
               :now 1))
          (signals ailh-security:capability-denied
            (ailh-security:validate-capability
             manager capability "agent:alice" "tool:echo" :tool-call
             :context '(:audience "svc:denied"
                        :session-id "session:acceptance")
             :now 1))
          (signals ailh-security:capability-denied
            (ailh-security:validate-capability
             manager capability "agent:alice" "tool:echo" :tool-call
             :now 1))
          (signals ailh-security:capability-denied
            (ailh-security:validate-capability
             manager capability "agent:bob" "tool:echo" :tool-call
             :context '(:audience "svc:allowed"
                        :session-id "session:acceptance")
             :now 1))
          (signals ailh-security:capability-expired
            (ailh-security:validate-capability
             manager capability "agent:alice" "tool:echo" :tool-call
             :context '(:audience "svc:allowed"
                        :session-id "session:acceptance")
             :now 9999999999)))
        (let ((unregistered
                (ailh-security:make-capability
                 :id "cap-unregistered" :issuer "agent:alice"
                 :subject "agent:alice" :resource "tool:echo"
                 :actions '(:tool-call) :issued-at 0
                 :expires-at 9999999999)))
          (signals ailh-security:capability-invalid
            (ailh-security:validate-capability
             manager unregistered "agent:alice" "tool:echo" :tool-call
             :require-registered t)))
        ;; Criteria 19-23: delegation parties, narrowing, chain, depth,
        ;; ancestor revocation.
        (let* ((delegation
                 (ailh-identity:create-delegation
                  service "agent:alice" "agent:bob" "cap-acceptance"
                  (list :actions '(:tool-call))
                  :id "delegation-acceptance" :max-depth 3
                  :tenant-id "tenant-a"))
               (reference
                 (ailh-identity:delegation-capability-reference delegation)))
          (is (equal "agent:alice"
                     (ailh-identity:delegation-delegator delegation)))
          (is (equal "agent:bob"
                     (ailh-identity:delegation-delegate delegation)))
          (is (equal '(:tool-call)
                     (ailh-security:capability-actions
                      (ailh-security:find-capability manager reference))))
          (is (ailh-security:security-decision-result-allowed-p
               (ailh-identity:authorize-identity-request
                service "agent:bob" :tool-call :resource "tool:echo"
                :delegation-id "delegation-acceptance"
                :context '(:audience "svc:allowed"
                           :session-id "session:acceptance"))))
          (signals ailh-security:capability-denied
            (ailh-identity:authorize-identity-request
             service "agent:bob" :write :resource "tool:echo"
             :delegation-id "delegation-acceptance"
             :context '(:audience "svc:allowed"
                        :session-id "session:acceptance")))
          (signals ailh-identity:delegation-scope-exceeded
            (ailh-identity:create-delegation
             service "agent:bob" "agent:carol" reference
             (list :actions '(:tool-call :write))
             :parent-delegation-id "delegation-acceptance"
             :max-depth 3 :tenant-id "tenant-a"))
          (signals ailh-identity:delegation-depth-exceeded
            (ailh-identity:create-delegation
             service "agent:bob" "agent:carol" reference
             (list :actions '(:tool-call))
             :parent-delegation-id "delegation-acceptance"
             :max-depth 1 :tenant-id "tenant-a"))
          (let ((child
                  (ailh-identity:create-delegation
                   service "agent:bob" "agent:carol" reference
                   (list :actions '(:tool-call))
                   :id "delegation-acceptance-child"
                   :parent-delegation-id "delegation-acceptance"
                   :max-depth 3 :tenant-id "tenant-a")))
            (is (= 2 (ailh-identity:delegation-depth child)))
            (ailh-identity:revoke-delegation
             service "delegation-acceptance" :reason "acceptance")
            (is (eq :revoked (ailh-identity:delegation-status child)))
            (signals ailh-identity:delegation-revoked
              (ailh-identity:validate-delegation service child))
            (is (ailh-security:capability-revoked-p
                 (ailh-security:find-capability manager reference)))))
        ;; Criteria 27-28: trust evidence source/validity; trust != permission.
        (ailh-identity:create-trust-policy
         service :id "trust-acceptance" :domain :platform
         :version 2 :minimum-level :verified
         :required-evidence-types '(:identity-verification))
        (signals ailh-identity:trust-evidence-invalid
          (ailh-identity:make-trust-evidence
           :id "evidence-invalid" :subject-id "agent:alice"
           :source nil :method :oidc :issued-at 1 :verified-p t))
        (let* ((evidence
                 (ailh-identity:create-trust-evidence
                  service :id "evidence-acceptance"
                  :subject-id "agent:alice" :source :idp :method :oidc
                  :type :identity-verification :issued-at 10
                  :valid-until 100 :verified-p t))
               (record
                 (ailh-identity:update-trust-record
                  service "agent:alice" :evidence (list evidence)
                  :trust-domain :platform :trust-level :verified
                  :policy-version "trust-acceptance" :now 20)))
          (is (eq :verified
                  (ailh-identity:trust-record-trust-level record)))
          (is (= 2 (ailh-identity:trust-policy-version
                    (ailh-identity:find-trust-policy
                     service "trust-acceptance"))))
          (is (eq :trusted
                  (ailh-identity:trust-evaluation-result-decision
                   (ailh-identity:evaluate-trust
                    service "agent:alice" "internal" :read :now 20))))
          (is (eq :indeterminate
                  (ailh-identity:trust-evaluation-result-decision
                   (ailh-identity:evaluate-trust
                    service "agent:alice" "internal" :read :now 200))))
          (signals ailh-identity:trust-evidence-invalid
            (ailh-identity:verify-trust-evidence evidence :now 200))
          (signals ailh-security:capability-invalid
            (ailh-security:validate-capability
             manager "cap-not-granted-by-trust" "agent:alice"
             "internal" :read))
          (ailh-identity:revoke-trust
           service "agent:alice" :domain :platform :reason "acceptance")
          (is (eq :revoked
                  (ailh-identity:trust-evaluation-result-decision
                   (ailh-identity:evaluate-trust
                    service "agent:alice" "internal" :read :now 20)))))
        ;; Criteria 29-30: federation and external identity mapping.
        (let* ((adapter
                 (ailh-identity:make-function-federation-adapter
                  :id :acceptance-adapter
                  :validator
                  (lambda (credential context)
                    (declare (ignore context))
                    (if (equal credential "acceptance-external-token")
                        (list :valid-p t
                              :issuer "https://partner.example/idp"
                              :subject "external-acceptance"
                              :audience "acceptance-audience"
                              :tenant-id "partner-tenant"
                              :remote-domain :partner.example
                              :expires-at 9999999999)
                        (list :valid-p nil)))))
               (federation
                 (ailh-identity:create-identity-federation
                  service :id "federation-acceptance"
                  :local-tenant "tenant-a"
                  :remote-domain :partner.example
                  :issuer "https://partner.example/idp"
                  :audience "acceptance-audience"
                  :mapping-rules
                  (list :adapter-id :acceptance-adapter
                        :local-principal-type :external-agent))))
          (ailh-identity:register-federation-adapter service adapter)
          (ailh-identity:verify-identity-federation service federation)
          (let ((federated
                  (ailh-identity:authenticate-federated-identity
                   service "acceptance-external-token"
                   :federation federation
                   :federation-context
                   (ailh-identity:make-federation-context
                    :issuer "https://partner.example/idp"
                    :audience "acceptance-audience"
                    :remote-domain :partner.example))))
            (is (eq :external-agent (ailh-identity:principal-type federated)))
            (is (not (eq :system (ailh-identity:principal-type federated)))))
          (signals ailh-identity:federation-invalid
            (ailh-identity:map-federated-identity
             service federation
             :external-issuer "https://partner.example/idp"
             :external-subject "external-acceptance"
             :mapping-rules (list :local-principal-type :system)))
          (ailh-identity:revoke-identity-federation
           service federation :reason "acceptance")
          (signals ailh-identity:federation-untrusted
            (ailh-identity:authenticate-federated-identity
             service "acceptance-external-token"
             :federation federation
             :federation-context
             (ailh-identity:make-federation-context
              :issuer "https://partner.example/idp"
              :audience "acceptance-audience"
              :remote-domain :partner.example))))))))

(test rfc-0023-acceptance-audit-revocation-and-kill-switches
  (let* ((audit-log (ailh-security:make-security-audit-log))
         (manager (ailh-security:make-security-manager
                   :policies (list (id-test-allow-policy))))
         (pipeline (ailh-security:make-security-decision-pipeline
                    :security-manager manager :approval-policy :never
                    :audit-sink (ailh-security:security-audit-log-sink audit-log)))
         (events '())
         (service (id-test-service
                   :security-manager manager
                   :security-pipeline pipeline
                   :event-sink (lambda (type payload)
                                 (push (list type payload) events)))))
    (multiple-value-bind (tenant context identity principal)
        (id-test-tenant-setup service)
      (declare (ignore tenant context identity))
      (ailh-identity:register-identity-security-policy
       manager service :replace t :priority 90
       :enforce-trust-for-sensitive-actions-p nil)
      (ailh-identity:register-authentication-provider
       service (id-accept-credential-provider))
      (let ((credential
              (ailh-identity:create-credential
               service :id "cred-acceptance-audit"
               :identity-id "agent:alice" :credential-type :api-key
               :issuer :test-issuer
               :reference "vault://acceptance/secret-locator"
               :provider-id :acc-provider)))
        ;; Criterion 34: credentials never enter prompts/logs/events.
        (is (not (search "vault://acceptance/secret-locator"
                         (format nil "~S"
                                 (ailh-identity:credential-data credential)))))
        ;; Criteria 33, 35, 41: revocation epoch/cache key, append-only audit,
        ;; and authorization traces.
        (let* ((request
                 (ailh-identity:validated-security-request
                  service principal :tool-call :resource "tool:echo"
                  :metadata (list :api-key "acceptance-secret")))
               (cache-key-before
                 (ailh-identity:identity-authorization-cache-key
                  service request))
               (result
                 (ailh-identity:authorize-identity-request
                  service principal :tool-call :resource "tool:echo"
                  :metadata (list :api-key "acceptance-secret")))
               (trace (ailh-identity:identity-authorization-trace-data
                       service request :decision-result result)))
          (is (ailh-security:security-decision-result-allowed-p result))
          (is (not (null (getf trace :trace-id))))
          (is (equal "agent:alice" (getf trace :principal-id)))
          (is (equal "tenant-a" (getf trace :tenant-id)))
          (is (eq :allowed (getf (getf (getf trace :security) :audit)
                                 :outcome)))
          (is (= 1 (ailh-security:security-audit-log-length audit-log)))
          (is (getf (ailh-security:security-audit-log-verify audit-log) :ok))
          (let ((records (ailh-security:security-audit-log-records audit-log)))
            (is (not (search "acceptance-secret"
                             (format nil "~S" records))))
            (is (equal "[REDACTED]"
                       (getf (getf (getf (first records) :request) :metadata)
                             :api-key))))
          ;; Criterion 44: credential rotation and revocation.
          (let ((rotated
                  (ailh-identity:rotate-identity-credential
                   service credential
                   :new-reference "vault://acceptance/rotated")))
            (is (eq :rotated (ailh-identity:credential-status credential)))
            (is (> (ailh-identity:identity-service-revocation-epoch service)
                   (getf cache-key-before :revocation-epoch)))
            (is (not (equal cache-key-before
                            (ailh-identity:identity-authorization-cache-key
                             service request))))
            (ailh-identity:revoke-identity-credential
             service rotated :reason "acceptance")
            (is (not (ailh-identity:credential-active-p rotated))))
        ;; Criterion 36/38/39: identity, capability, and delegation kill switches.
        (ailh-security:issue-capability
         manager :id "cap-acceptance-kill" :issuer "agent:alice"
         :subject "agent:alice" :resource "tool:echo"
         :actions '(:tool-call) :issued-at 0 :expires-at 9999999999
         :delegation-policy '(:allowed t :delegable t :max-depth 2))
        (ailh-identity:create-agent-identity
         service :id "agent:bob" :tenant-id "tenant-a"
         :tenant-context (ailh-identity:create-tenant-context
                          service "tenant-a"))
        (let ((delegation
                (ailh-identity:create-delegation
                 service "agent:alice" "agent:bob" "cap-acceptance-kill"
                 (list :actions '(:tool-call))
                 :id "delegation-acceptance-kill"
                 :tenant-id "tenant-a")))
          (declare (ignore delegation)))
        (ailh-identity:disable-principal
         service "agent:alice" :reason "acceptance-kill-switch")
        (is (ailh-security:capability-revoked-p
             (ailh-security:find-capability manager "cap-acceptance-kill")))
        (let ((delegation-record
                (find "delegation-acceptance-kill"
                      (ailh-identity:list-delegations service nil)
                      :key #'ailh-identity:delegation-id :test #'equal)))
          (is (not (null delegation-record)))
          (is (eq :revoked
                  (ailh-identity:delegation-status delegation-record))))
        (signals ailh-identity:principal-disabled
          (ailh-identity:authorize-identity-request
           service principal :tool-call :resource "tool:echo")))))
    ;; Criterion 37: tenant kill switch.
    (let* ((manager (ailh-security:make-security-manager
                     :policies (list (id-test-allow-policy))))
           (service (id-test-service :security-manager manager)))
      (multiple-value-bind (tenant context identity principal)
          (id-test-tenant-setup service "tenant-kill")
        (declare (ignore tenant context identity))
        (ailh-security:issue-capability
         manager :id "cap-acceptance-tenant" :issuer "agent:alice"
         :subject "agent:alice" :resource "tool:echo"
         :actions '(:tool-call) :issued-at 0 :expires-at 9999999999)
        (ailh-identity:revoke-tenant
         service "tenant-kill" :reason "acceptance-tenant-kill")
        (is (eq :revoked
                (ailh-identity:tenant-status
                 (ailh-identity:find-tenant service "tenant-kill"))))
        (is (ailh-security:capability-revoked-p
             (ailh-security:find-capability manager "cap-acceptance-tenant")))
        (signals ailh-identity:principal-disabled
          (ailh-identity:validated-security-principal service principal))))))

(test rfc-0023-acceptance-security-recovery-and-plugin-contracts
  ;; Criterion 45: identity/trust state recovery after restart.
  (let* ((persistence (ailh-persistence:make-persistence-service))
         (service (ailh-identity:make-identity-service
                   :persistence-service persistence)))
    (ailh-identity:create-tenant
     service :id "tenant-restore" :name "Tenant Restore")
    (let* ((context
             (ailh-identity:create-tenant-context service "tenant-restore"))
           (identity
             (ailh-identity:create-agent-identity
              service :id "agent:restore" :tenant-id "tenant-restore"
              :tenant-context context :definition-id "def:restore"))
           (evidence
             (ailh-identity:create-trust-evidence
              service :id "evidence-restore" :subject-id "agent:restore"
              :source :idp :method :oidc :issued-at 0
              :valid-until 9999999999 :verified-p t)))
      (declare (ignore identity))
      (ailh-identity:update-trust-record
       service "agent:restore" :evidence (list evidence)
       :trust-domain :platform :trust-level :verified)
      (is (>= (length (ailh-identity:persist-identity-service service)) 3))
      (let ((restored
              (ailh-identity:make-identity-service
               :persistence-service persistence)))
        (is (>= (ailh-identity:restore-identity-service restored) 3))
        (is (not (null (ailh-identity:find-tenant restored "tenant-restore"))))
        (is (not (null (ailh-identity:find-principal restored "agent:restore"))))
        (is (not (null (ailh-identity:find-trust-record
                        restored "agent:restore" :domain :platform)))))))
  ;; Configuration schema and event/service contract descriptors.
  (let ((plugin (ailh-identity:make-identity-core-plugin)))
    (is (equal '(:service-name "default-identity-service" :restore-p t)
               (plugin-config plugin)))
    (is (string= "default-identity-service"
                 (plugin-config-value plugin :service-name)))
    (is (eq t (plugin-config-value plugin :restore-p)))
    (is (equal '(:service-name :restore-p)
               (mapcar (lambda (spec) (getf spec :key))
                       (plugin-config-spec plugin))))
    (signals invalid-plugin-config-value
      (ailh-identity:make-identity-core-plugin :service-name 42))
    (signals invalid-plugin-config-value
      (ailh-identity:make-identity-core-plugin :restore-p :maybe)))
  (dolist (event-type ailh-identity:+identity-event-types+)
    (let ((descriptor (find-event-descriptor (current-event-catalog)
                                              event-type)))
      (is (not (null descriptor))
          "identity event descriptor ~S must be registered" event-type)
      (is (equal :emit (event-descriptor-dispatch-mode descriptor)))))
  (dolist (event-type ailh-security:+security-event-types+)
    (let ((descriptor (find-event-descriptor (current-event-catalog)
                                              event-type)))
      (is (not (null descriptor))
          "security event descriptor ~S must be registered" event-type)
      (is (equal :emit (event-descriptor-dispatch-mode descriptor)))))
  (dolist (service-id '(:identity-service :tenant-service :delegation-service
                        :trust-service :federation-service))
    (is (not (null (ailh-boot:protected-service-contract service-id))))
    (let ((contract (find service-id
                          (getf (ailh-boot:service-contract-inventory-data)
                                :contracts)
                          :key (lambda (entry) (getf entry :id)) :test #'eq)))
      (is (not (null contract)))
      (is (eq :active (getf contract :status)))
      (is (eq :core-service (getf contract :kind)))
      (is (member :persistence-service (getf contract :optional-services)
                  :test #'eq))))
  (let ((contracts (getf (ailh-boot:service-contract-inventory-data)
                         :contracts)))
    (dolist (event-type '(:identity/registered :tenant/created
                          :delegation/revoked :trust/evaluated
                          :federation/verified))
      (is (some (lambda (contract)
                  (member event-type (getf contract :events) :test #'eq))
                contracts)
          "service contract inventory must list identity event ~S" event-type))))
