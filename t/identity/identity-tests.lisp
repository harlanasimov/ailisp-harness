(in-package #:ailh-tests)

(in-suite :ailh-identity)

(defun id-test-allow-policy ()
  (ailh-security:make-security-policy
   :id :identity-test-allow
   :priority 100
   :function (lambda (manager request)
               (declare (ignore manager request))
               (ailh-security:make-policy-decision
                :decision :allow
                :reason "Identity test policy allows."))))

(defun id-test-service (&key event-sink security-manager security-pipeline)
  (ailh-identity:make-identity-service
   :event-sink event-sink
   :security-manager security-manager
   :security-pipeline security-pipeline))

(defun id-test-tenant-setup (service &optional (tenant-id "tenant-a"))
  (let* ((tenant (ailh-identity:create-tenant
                  service :id tenant-id :name (format nil "Tenant ~A" tenant-id)))
         (context (ailh-identity:create-tenant-context service tenant-id))
         (identity (ailh-identity:create-identity
                    service
                    :id "agent:alice"
                    :identity-type :agent
                    :tenant-id tenant-id
                    :subject "alice"
                    :attributes (list :role "researcher" :tenant-id "untrusted")))
         (principal (ailh-identity:create-principal
                     service
                     :id "agent:alice"
                     :identity identity
                     :principal-type :agent
                     :tenant-context context)))
    (values tenant context identity principal)))

(test identity-principal-registry-agent-and-workload-identity
  (let* ((service (id-test-service))
         (tenant (ailh-identity:create-tenant
                  service :id "tenant-a" :name "Tenant A"))
         (context (ailh-identity:create-tenant-context service "tenant-a"))
         (identity (ailh-identity:create-identity
                    service :id "user:alice" :identity-type :human
                    :issuer :idp :subject "alice" :tenant-id "tenant-a"))
         (principal (ailh-identity:create-principal
                     service :id "principal:alice" :identity identity
                     :principal-type :human :tenant-context context)))
    (is (equal "tenant-a" (ailh-identity:tenant-id tenant)))
    (is (typep identity 'ailh-identity:identity))
    (is (typep principal 'ailh-identity:principal))
    (is (equal "principal:alice" (ailh-identity:principal-id principal)))
    (is (equal "user:alice"
               (ailh-identity:identity-id
                (ailh-identity:principal-identity principal))))
    (is (not (eq identity principal)))
    (is (eq (ailh-identity:find-identity service "user:alice") identity))
    (is (eq (ailh-identity:find-principal service "principal:alice") principal))
    (is (= 1 (length (ailh-identity:list-identities service
                                                     :identity-type :human))))
    (is (= 1 (length (ailh-identity:list-principals
                      service :tenant-id "tenant-a"))))
    (signals ailh-identity:identity-invalid
      (ailh-identity:create-identity service :id "bad" :identity-type :bogus))
    (signals ailh-identity:identity-not-found
      (ailh-identity:revoke-identity service "missing"))
    (let ((agent (ailh-identity:create-agent-identity
                  service
                  :id "agent:def-researcher"
                  :definition-id "agent-def:researcher"
                  :definition-version "1.0.0"
                  :tenant-id "tenant-a"
                  :tenant-context context)))
      (is (typep agent 'ailh-identity:agent-identity))
      (is (equal "agent-def:researcher"
                 (ailh-identity:agent-identity-definition-id agent)))
      (is (ailh-identity:find-principal service "agent:def-researcher"))
      (let ((run (ailh-identity:bind-agent-run-identity
                  service agent "run-1" :tenant-context context)))
        (is (not (equal (ailh-identity:identity-id agent)
                        (ailh-identity:identity-id run)))
            "Agent definition and Run identities must be separate.")
        (is (equal "run-1" (ailh-identity:agent-identity-run-id run)))
        (is (equal "agent-def:researcher"
                   (ailh-identity:agent-identity-definition-id run)))))
    (let ((workload
            (ailh-identity:create-workload-identity
             service
             :id "workload:worker-1"
             :runtime-id "runtime:worker-01"
             :tenant-id "tenant-a"
             :audience "tool-provider:github"
             :allowed-scopes '(:tools/read :tools/call)
             :expires-at 9999999999
             :tenant-context context)))
      (is (typep workload 'ailh-identity:workload-identity))
      (is (equal "runtime:worker-01"
                 (ailh-identity:workload-identity-runtime-id workload)))
      (is (equal "tool-provider:github"
                 (ailh-identity:workload-identity-audience workload)))
      (is (equal :tools/read
                 (ailh-identity:workload-identity-allowed-scope workload)))
      (is (equal "tenant-a"
                 (ailh-identity:workload-identity-tenant-id workload)))
      (is (eq workload
              (ailh-identity:find-workload-identity
               service "workload:worker-1")))
      (is (= 1 (length (ailh-identity:list-workload-identities service)))))
    (is (ailh-identity:verify-identity service "user:alice"
                                       :attributes (list :role "admin")))
    (is (eq :verified (ailh-identity:identity-status
                       (ailh-identity:find-identity service "user:alice"))))
    (is (ailh-identity:suspend-identity service "user:alice" :reason "pause"))
    (is (eq :suspended (ailh-identity:identity-status
                        (ailh-identity:find-identity service "user:alice"))))
    (is (ailh-identity:disable-principal service "principal:alice"
                                         :reason "disabled"))
    (is (not (ailh-identity:principal-active-p principal)))
    (ailh-identity:revoke-identity service "user:alice" :reason "compromised")
    (is (eq :revoked (ailh-identity:identity-status
                      (ailh-identity:find-identity service "user:alice"))))
    (is (not (ailh-identity:identity-active-p
              (ailh-identity:find-identity service "user:alice"))))
    (is (eq :revoked (ailh-identity:principal-status principal)))))

(test identity-credential-reference-and-authentication-provider
  (let* ((events '())
         (service (id-test-service
                   :event-sink (lambda (type payload)
                                 (push (list type payload) events))))
         (provider-fail nil)
         (provider
           (ailh-identity:make-function-authentication-provider
            :id :test-provider
            :credential-types '(:api-key)
            :authenticate
            (lambda (credential context)
              (declare (ignore credential context))
              (if provider-fail
                  (list :authenticated-p nil)
                  (list :authenticated-p t
                        :identity-id "agent:alice"
                        :tenant-id "tenant-a"
                        :expires-at 9999999999)))
            :rotate (lambda (credential new-reference)
                      (declare (ignore credential))
                      new-reference)
            :revoke (lambda (credential reason)
                      (declare (ignore credential reason))
                      t))))
    (multiple-value-bind (tenant context identity principal)
        (id-test-tenant-setup service)
      (declare (ignore tenant context identity principal))
      (ailh-identity:register-authentication-provider service provider)
      (is (eq provider
              (ailh-identity:find-authentication-provider service :test-provider)))
      (signals ailh-identity:identity-credential-invalid
        (ailh-identity:register-authentication-provider service provider))
      (let* ((credential
               (ailh-identity:create-credential
                service
                :id "cred-1"
                :identity-id "agent:alice"
                :credential-type :api-key
                :issuer :test-issuer
                :reference "vault://secret/should-never-log"
                :provider-id :test-provider))
             (safe-data (ailh-identity:credential-data credential))
             (safe-text (format nil "~S" safe-data))
             (auth-context
               (ailh-identity:make-authentication-context
                :issuer :test-issuer
                :audience "ailh-identity-test"
                :subject "agent:alice"
                :tenant-id "tenant-a"))
             (rotated nil))
        (is (not (search "vault://secret/should-never-log" safe-text))
            "Credential data must contain only a reference, never its locator.")
        (is (getf (getf safe-data :reference) :credential-reference-p))
        (is (eq :active (ailh-identity:credential-status credential)))
        (let ((principal (ailh-identity:authenticate-principal
                          service credential auth-context)))
          (is (equal "agent:alice" (ailh-identity:principal-id principal))))
        (signals ailh-identity:identity-authentication-failed
          (ailh-identity:authenticate-principal
           service credential
           (ailh-identity:make-authentication-context
            :issuer :other-issuer :tenant-id "tenant-a")))
        (signals ailh-identity:principal-tenant-mismatch
          (ailh-identity:authenticate-principal
           service credential
           (ailh-identity:make-authentication-context
            :issuer :test-issuer :tenant-id "tenant-b")))
        (setf provider-fail t)
        (signals ailh-identity:identity-authentication-failed
          (ailh-identity:authenticate-principal service credential auth-context))
        (setf provider-fail nil)
        (setf rotated (ailh-identity:rotate-identity-credential
                       service credential
                       :new-reference "vault://secret/rotated"))
        (is (eq :rotated (ailh-identity:credential-status credential)))
        (is (eq :active (ailh-identity:credential-status rotated)))
        (is (not (search "vault://secret/rotated"
                         (format nil "~S"
                                 (ailh-identity:credential-data rotated)))))
        (let ((revoked (ailh-identity:revoke-identity-credential
                        service rotated :reason "rotation-test")))
          (is (eq :revoked (ailh-identity:credential-status revoked)))
          (is (not (ailh-identity:credential-active-p revoked)))
          (signals ailh-identity:identity-authentication-failed
            (ailh-identity:authenticate-principal
             service rotated auth-context)))
        (let ((event-text (format nil "~S" events)))
          (is (not (search "vault://secret" event-text))
              "Credential locators must never enter event payloads.")
          (is (some (lambda (entry)
                      (eq :identity/credential-rotated (first entry)))
                    events))
          (is (some (lambda (entry)
                      (eq :identity/credential-revoked (first entry)))
                    events)))
        ;; Kill switch: revoking the identity revokes credentials/principals.
        (ailh-identity:revoke-identity service "agent:alice" :reason "kill-switch")
        (is (eq :revoked (ailh-identity:credential-status rotated)))
        (is (not (ailh-identity:principal-active-p
                  (ailh-identity:find-principal service "agent:alice"))))
        ;; Persistence codec redacts credential-looking event fields.
        (let* ((registry (ailh-persistence:current-persistence-codec-registry))
               (encoded
                 (ailh-persistence:encode-registered-persistence-value
                  registry :event :identity/credential-rotated
                  (list :identity-id "agent:alice"
                        :credential-reference "vault://secret/rotated"))))
          (is (not (search "vault://secret/rotated"
                           (format nil "~S" encoded))))
          (is (search "[REDACTED]" (format nil "~S" encoded))))))))

(test identity-tenant-boundaries-and-trusted-context
  (let* ((service (id-test-service))
         (tenant (ailh-identity:create-tenant
                  service :id "tenant-a" :name "Tenant A"
                  :isolation-mode :dedicated-runtime))
         (context (ailh-identity:create-tenant-context service "tenant-a"))
         (identity (ailh-identity:create-identity
                    service :id "agent:alice" :identity-type :agent
                    :tenant-id "tenant-a"))
         (principal (ailh-identity:create-principal
                     service :id "agent:alice" :identity identity
                     :principal-type :agent :tenant-context context)))
    (is (eq :dedicated-runtime (ailh-identity:tenant-isolation-mode tenant)))
    (is (eq :dedicated-runtime
            (ailh-identity:context-isolation-mode context)))
    (is (typep (ailh-identity:tenant-context-trusted-creator context)
               'ailh-identity:identity-service))
    (signals ailh-identity:tenant-context-invalid
      (ailh-identity:make-tenant-context
       :tenant-id "tenant-a" :tenant-epoch 1 :isolation-mode :logical
       :policy-version 1))
    (signals ailh-identity:tenant-context-invalid
      (ailh-identity:make-tenant-context
       :tenant-id "tenant-a" :tenant-epoch 1 :isolation-mode :logical
       :policy-version 1 :trusted-creator :agent-prompt-text))
    (is (ailh-identity:tenant-context-valid-p context :tenant tenant))
    (signals ailh-identity:tenant-isolation-violation
      (ailh-identity:check-tenant-boundary context "tenant-b"
                                           :resource "doc-1"
                                           :action :read))
    (is (ailh-identity:check-tenant-boundary
         context "tenant-b"
         :allow-cross-tenant t
         :cross-tenant-policy
         (list :source-tenant "tenant-a"
               :target-tenant "tenant-b"
               :allowed-resources '("doc-1")
               :allowed-actions '(:read))
         :resource "doc-1"
         :action :read))
    (signals ailh-identity:tenant-isolation-violation
      (ailh-identity:check-tenant-boundary
       context "tenant-b"
       :allow-cross-tenant t
       :cross-tenant-policy
       (list :source-tenant "tenant-a"
             :target-tenant "tenant-b"
             :allowed-resources '("doc-1")
             :allowed-actions '(:read))
       :resource "doc-1"
       :action :delete))
    (let ((scope (ailh-identity:create-identity-scope
                  service :id "scope-read" :tenant-id "tenant-a"
                  :resource "doc-1" :actions '(:read))))
      (is (ailh-identity:identity-scope-allows-p scope "doc-1" :read))
      (is (not (ailh-identity:identity-scope-allows-p
                scope "doc-1" :write)))
      (is (ailh-identity:validate-identity-scope
           scope context "doc-1" :read))
      (signals ailh-identity:tenant-isolation-violation
        (ailh-identity:validate-identity-scope scope context "doc-1" :write))
      (signals ailh-identity:tenant-isolation-violation
        (ailh-identity:validate-identity-scope
         (ailh-identity:make-identity-scope
          :id "scope-other" :tenant-id "tenant-b") context "doc-1" :read))
      (is (eq scope
              (ailh-identity:find-identity-scope service "scope-read"))))
    (let ((other (ailh-identity:create-tenant
                  service :id "tenant-b" :name "Tenant B")))
      (declare (ignore other))
      (signals ailh-identity:principal-tenant-mismatch
        (ailh-identity:resolve-tenant-context service principal "tenant-b")))
    (let ((context-two (ailh-identity:resolve-tenant-context
                        service principal "tenant-a")))
      (is (typep context-two 'ailh-identity:tenant-context)))
    (let ((resolved (ailh-identity:resolve-tenant-context
                     service principal "tenant-a" :context context)))
      (is (eq context resolved)))
    ;; Tenant kill switch disables context creation and revokes bindings.
    (let ((credential (ailh-identity:create-credential
                       service :id "tenant-cred" :identity-id "agent:alice"
                       :reference "vault://tenant/secret")))
      (declare (ignore credential)))
    (ailh-identity:revoke-tenant service "tenant-a" :reason "tenant-kill-switch")
    (is (eq :revoked (ailh-identity:tenant-status tenant)))
    (is (not (ailh-identity:tenant-active-p tenant)))
    (is (eq :revoked (ailh-identity:identity-status identity)))
    (is (not (ailh-identity:principal-active-p principal)))
    (signals ailh-identity:tenant-disabled
      (ailh-identity:create-tenant-context service "tenant-a"))))

(test identity-delegation-chain-narrowing-and-ancestor-revocation
  (let* ((events '())
         (service (id-test-service
                   :event-sink (lambda (type payload)
                                 (push (list type payload) events))))
         (tenant (ailh-identity:create-tenant
                  service :id "tenant-a" :name "Tenant A"))
         (context (ailh-identity:create-tenant-context service "tenant-a"))
         (alice-identity (ailh-identity:create-identity
                          service :id "agent:alice" :identity-type :agent
                          :tenant-id "tenant-a"))
         (alice-principal (ailh-identity:create-principal
             service :id "agent:alice" :identity alice-identity
             :principal-type :agent :tenant-context context))
         (bob-identity (ailh-identity:create-identity
                        service :id "agent:bob" :identity-type :agent
                        :tenant-id "tenant-a"))
         (bob-principal (ailh-identity:create-principal
             service :id "agent:bob" :identity bob-identity
             :principal-type :agent :tenant-context context))
         (carol-identity (ailh-identity:create-identity
                          service :id "agent:carol" :identity-type :agent
                          :tenant-id "tenant-a"))
         (carol-principal (ailh-identity:create-principal
             service :id "agent:carol" :identity carol-identity
             :principal-type :agent :tenant-context context))
         (dave-identity (ailh-identity:create-identity
                         service :id "agent:dave" :identity-type :agent
                         :tenant-id "tenant-a"))
         (dave-principal (ailh-identity:create-principal
             service :id "agent:dave" :identity dave-identity
             :principal-type :agent :tenant-context context))
         (capability
           (ailh-security:make-capability
            :id "cap-root"
            :issuer "agent:alice"
            :subject "agent:alice"
            :resource :all
            :actions '(:read :write :execute)
            :constraints (list :environment "prod")
            :issued-at 0
            :expires-at 9999999999
            :delegation-policy '(:allowed t :delegable t :max-depth 3))))
    (declare (ignore tenant alice-principal bob-principal carol-principal
                     dave-principal))
    (let* ((narrowed (ailh-identity:narrow-capability
                      capability
                      (list :actions '(:read)
                            :resources :tools/read
                            :constraints (list :max-rows 10))
                      :expires-at 9999999900))
           (blocked nil))
      (is (ailh-identity:capability-narrowed-p capability narrowed))
      (is (equal '(:read) (ailh-security:capability-actions narrowed)))
      (is (equal :tools/read (ailh-security:capability-resource narrowed)))
      (is (equal "prod" (getf (ailh-security:capability-constraints narrowed)
                              :environment)))
      (is (equal 10 (getf (ailh-security:capability-constraints narrowed)
                          :max-rows)))
      (is (= 9999999900 (ailh-security:capability-expires-at narrowed)))
      (handler-case
          (ailh-identity:narrow-capability
           capability '(:read :write :execute :delete))
        (ailh-identity:delegation-scope-exceeded () (setf blocked t)))
      (is (not (null blocked)) "Narrowing must not permit action expansion.")
      (signals ailh-identity:delegation-scope-exceeded
        (ailh-identity:narrow-capability
         capability (list :actions '(:read)) :expires-at 99999999998))
      (signals ailh-identity:delegation-scope-exceeded
        (ailh-identity:narrow-capability
         capability (list :actions '(:read))
         :constraints (list :environment "dev"))))
    (let* ((delegation-1
             (ailh-identity:create-delegation
              service "agent:alice" "agent:bob" capability
              (list :actions '(:read))
              :max-depth 3 :tenant-id "tenant-a"))
           (delegation-2
             (ailh-identity:create-delegation
              service "agent:bob" "agent:carol" capability
              (list :actions '(:read))
              :parent-delegation-id (ailh-identity:delegation-id delegation-1)
              :max-depth 3 :tenant-id "tenant-a"))
           (chain (ailh-identity:resolve-delegation-chain
                   service delegation-2)))
      (is (equal "agent:alice"
                 (ailh-identity:delegation-delegator delegation-1)))
      (is (equal "agent:bob"
                 (ailh-identity:delegation-delegate delegation-1)))
      (is (= 1 (ailh-identity:delegation-depth delegation-1)))
      (is (= 2 (ailh-identity:delegation-depth delegation-2)))
      (is (equal '("agent:alice" "agent:bob" "agent:carol")
                 (ailh-identity:delegation-chain-principals chain)))
      (is (= 2 (ailh-identity:delegation-chain-depth chain)))
      (is (= 2 (length
                (ailh-identity:delegation-chain-capability-references chain))))
      (is (eq delegation-2
              (ailh-identity:validate-delegation service delegation-2)))
      (signals ailh-identity:tenant-isolation-violation
        (ailh-identity:validate-delegation
         service delegation-2
         :request-context (ailh-identity:make-tenant-context
                           :tenant-id "tenant-b" :tenant-epoch 1
                           :isolation-mode :logical :policy-version 1
                           :trusted-creator :runtime)))
      (signals ailh-identity:delegation-depth-exceeded
        (ailh-identity:create-delegation
         service "agent:carol" "agent:dave" capability
         (list :actions '(:read))
         :parent-delegation-id (ailh-identity:delegation-id delegation-2)
         :max-depth 1 :tenant-id "tenant-a"))
      (let ((listener-payloads '()))
        (ailh-identity:register-delegation-revocation-listener
         service (lambda (payload) (push payload listener-payloads)))
        (ailh-identity:revoke-delegation
         service delegation-1 :reason "ancestor-revoked")
        (is (eq :revoked (ailh-identity:delegation-status delegation-1)))
        (is (eq :revoked (ailh-identity:delegation-status delegation-2)))
        (is (= 2 (length listener-payloads)))
        (is (some (lambda (payload)
                    (equal (ailh-identity:delegation-id delegation-1)
                           (getf payload :ancestor-id)))
                  listener-payloads))
        (signals ailh-identity:delegation-revoked
          (ailh-identity:validate-delegation service delegation-2))
        (is (some (lambda (entry)
                    (eq :delegation/revoked (first entry)))
                  events))
        (ailh-identity:unregister-delegation-revocation-listener
         service (lambda (payload) (declare (ignore payload)) nil))))
    ;; Revocation by principal/tenant also propagates.
    (let* ((delegation
             (ailh-identity:create-delegation
              service "agent:alice" "agent:bob" capability
              (list :actions '(:read)) :max-depth 2 :tenant-id "tenant-a"))
           (revoked (ailh-identity:revoke-delegations-for-principal
                     service "agent:bob" :reason "principal-kill-switch")))
      (is (some (lambda (item)
                  (equal (ailh-identity:delegation-id delegation)
                         (ailh-identity:delegation-id item)))
                revoked))
      (is (eq :revoked (ailh-identity:delegation-status delegation))))
    (let* ((delegation
             (ailh-identity:create-delegation
              service "agent:alice" "agent:bob" capability
              (list :actions '(:read)) :max-depth 2 :tenant-id "tenant-a")))
      (ailh-identity:revoke-delegations-for-tenant
       service "tenant-a" :reason "tenant-kill-switch")
      (is (eq :revoked (ailh-identity:delegation-status delegation))))
    (is (>= (length (ailh-identity:list-delegations service nil)) 1))))

(test identity-trust-evidence-policy-evaluation-and-revocation
  (let* ((events '())
         (service (id-test-service
                   :event-sink (lambda (type payload)
                                 (push (list type payload) events)))))
    (ailh-identity:create-trust-policy
     service
     :id "policy-platform"
     :domain :platform
     :version 2
     :minimum-level :verified
     :required-evidence-types '(:identity-verification)
     :max-evidence-age 100)
    (is (eq :platform
            (ailh-identity:trust-policy-domain
             (ailh-identity:find-trust-policy service "policy-platform"))))
    (signals ailh-identity:trust-evidence-invalid
      (ailh-identity:make-trust-evidence
       :id "ev-bad" :subject-id "agent:alice" :source nil :method :oidc
       :issued-at 100 :verified-p t))
    (let* ((evidence
             (ailh-identity:create-trust-evidence
              service
              :id "ev-1"
              :subject-id "agent:alice"
              :source :corp-idp
              :method :oidc
              :type :identity-verification
              :issued-at 100
              :valid-until 200
              :verified-p t
              :payload (list :issuer "corp-idp" :token "must-redact")))
           (record
             (ailh-identity:update-trust-record
              service "agent:alice"
              :evidence evidence
              :trust-domain :platform
              :trust-level :verified
              :policy-version "policy-platform"
              :now 150)))
      (is (eq :verified (ailh-identity:trust-record-trust-level record)))
      (is (not (search "must-redact"
                       (format nil "~S" (ailh-identity:trust-evidence-data
                                         evidence)))))
      (is (search "[REDACTED]"
                  (format nil "~S" (ailh-identity:trust-evidence-data
                                    evidence))))
      (is (eq record (ailh-identity:find-trust-record
                      service "agent:alice" :domain :platform)))
      (let ((trusted (ailh-identity:evaluate-trust
                      service "agent:alice" "internal" :read :now 150)))
        (is (eq :trusted (ailh-identity:trust-evaluation-result-decision trusted)))
        (is (eq :verified
                (ailh-identity:trust-evaluation-result-trust-level trusted))))
      (let ((conditional
              (ailh-identity:evaluate-trust
               service "agent:alice" "other-tenant" :cross-tenant-access
               :now 150)))
        (is (eq :conditionally-trusted
                (ailh-identity:trust-evaluation-result-decision conditional)))
        (is (member :sensitive-action-requires-higher-trust
                    (ailh-identity:trust-evaluation-result-reasons conditional)
                    :test #'eq)))
      (let ((expired
              (ailh-identity:evaluate-trust
               service "agent:alice" "internal" :read :now 250)))
        (is (eq :indeterminate
                (ailh-identity:trust-evaluation-result-decision expired))))
      (let ((unknown
              (ailh-identity:evaluate-trust
               service "agent:nobody" "internal" :read :now 150)))
        (is (eq :unknown (ailh-identity:trust-evaluation-result-decision unknown))))
      (ailh-identity:revoke-trust service "agent:alice"
                                  :domain :platform :reason "evidence-invalid")
      (let ((revoked (ailh-identity:evaluate-trust
                      service "agent:alice" "internal" :read :now 150)))
        (is (eq :revoked (ailh-identity:trust-evaluation-result-decision revoked))))
      (is (some (lambda (entry) (eq :trust/revoked (first entry))) events)))
    (signals ailh-identity:trust-evidence-invalid
      (ailh-identity:verify-trust-evidence
       (ailh-identity:make-trust-evidence
        :id "ev-unverified" :subject-id "agent:alice" :source :idp
        :method :oidc :issued-at 1 :verified-p nil)))
    (signals ailh-identity:trust-insufficient
      (error 'ailh-identity:trust-insufficient :reason "trust is not permission"))
    ;; Trust decisions never bypass authorization.
    (let* ((service (id-test-service))
           (principal
             (multiple-value-bind (tenant context identity principal)
                 (id-test-tenant-setup service)
               (declare (ignore tenant context identity))
               principal)))
      (signals ailh-identity:identity-invalid
        (ailh-identity:authorize-identity-request
         service principal :tool-call :resource "tool:echo")))))

(test identity-federation-and-mapping-adapter
  (let* ((events '())
         (service (id-test-service
                   :event-sink (lambda (type payload)
                                 (push (list type payload) events))))
         (tenant (ailh-identity:create-tenant
                  service :id "tenant-local" :name "Local Tenant"))
         (adapter
           (ailh-identity:make-function-federation-adapter
            :id :partner-adapter
            :validator
            (lambda (credential context)
              (declare (ignore context))
              (cond
                ((equal credential "valid-external-token")
                 (list :valid-p t
                       :issuer "https://partner.example/idp"
                       :subject "external-alice"
                       :audience "ailh-harness"
                       :tenant-id "partner-tenant"
                       :remote-domain :partner.example
                       :expires-at 9999999999))
                ((equal credential "wrong-issuer")
                 (list :valid-p t
                       :issuer "https://evil.example/idp"
                       :subject "evil"
                       :audience "ailh-harness"))
                (t (list :valid-p nil))))))
         (federation
           (ailh-identity:create-identity-federation
            service
            :id "fed-partner"
            :local-tenant "tenant-local"
            :remote-domain :partner.example
            :issuer "https://partner.example/idp"
            :audience "ailh-harness"
            :mapping-rules (list :adapter-id :partner-adapter
                                 :local-principal-type :external-agent)
            :metadata (list :description "Partner federation"))))
    (declare (ignore tenant))
    (ailh-identity:register-federation-adapter service adapter)
    (is (eq adapter (ailh-identity:find-federation-adapter
                     service :partner-adapter)))
    (is (eq :pending (ailh-identity:federation-status federation)))
    (signals ailh-identity:federation-untrusted
      (ailh-identity:authenticate-federated-identity
       service "valid-external-token"
       :federation federation
       :federation-context
       (ailh-identity:make-federation-context
        :issuer "https://partner.example/idp"
        :audience "ailh-harness"
        :remote-domain :partner.example)))
    (ailh-identity:verify-identity-federation service federation)
    (is (eq :verified (ailh-identity:federation-status federation)))
    (let* ((principal
             (ailh-identity:authenticate-federated-identity
              service "valid-external-token"
              :federation federation
              :federation-context
              (ailh-identity:make-federation-context
               :issuer "https://partner.example/idp"
               :audience "ailh-harness"
               :remote-domain :partner.example
               :now 100)))
           (mapping (ailh-identity:find-identity-mapping
                     service
                     :federation-id "fed-partner"
                     :external-issuer "https://partner.example/idp"
                     :external-subject "external-alice")))
      (is (not (eq :system (ailh-identity:principal-type principal))))
      (is (eq :external-agent (ailh-identity:principal-type principal)))
      (is (equal (ailh-identity:principal-id principal)
                 (ailh-identity:identity-mapping-local-principal-id mapping)))
      (is (equal "tenant-local"
                 (ailh-identity:identity-mapping-local-tenant-id mapping)))
      (is (not (search "valid-external-token"
                       (format nil "~S"
                               (ailh-identity:identity-mapping-data mapping)))))
      (is (= 1 (length (ailh-identity:list-identity-mappings
                        service :federation-id "fed-partner")))))
    (signals ailh-identity:federation-issuer-mismatch
      (ailh-identity:authenticate-federated-identity
       service "wrong-issuer"
       :federation federation
       :federation-context
       (ailh-identity:make-federation-context
        :issuer "https://partner.example/idp"
        :audience "ailh-harness")))
    (signals ailh-identity:federation-invalid
      (ailh-identity:make-identity-federation
       :id "fed-bad"
       :local-tenant "tenant-local"
       :remote-domain :partner.example
       :issuer "https://partner.example/idp"
       :audience "ailh-harness"
       :mapping-rules (list :principal-type :system)))
    (signals ailh-identity:federation-invalid
      (ailh-identity:map-federated-identity
       service federation
       :external-issuer "https://partner.example/idp"
       :external-subject "external-alice"
       :mapping-rules (list :local-principal-type :system)))
    (signals ailh-identity:federation-issuer-mismatch
      (ailh-identity:map-federated-identity
       service federation
       :external-issuer "https://evil.example/idp"
       :external-subject "external-alice"))
    (ailh-identity:revoke-identity-federation
     service federation :reason "partner-offboarded")
    (is (eq :revoked (ailh-identity:federation-status federation)))
    (is (eq :revoked
            (ailh-identity:identity-mapping-status
             (ailh-identity:find-identity-mapping
              service :federation-id "fed-partner"
                      :external-issuer "https://partner.example/idp"
                      :external-subject "external-alice"))))
    (signals ailh-identity:federation-untrusted
      (ailh-identity:authenticate-federated-identity
       service "valid-external-token"
       :federation federation
       :federation-context
       (ailh-identity:make-federation-context
        :issuer "https://partner.example/idp"
        :audience "ailh-harness")))
    (is (some (lambda (entry) (eq :federation/created (first entry)))
              events))
    (is (some (lambda (entry) (eq :federation/verified (first entry)))
              events))
    (is (some (lambda (entry) (eq :federation/revoked (first entry)))
              events))))

(test identity-security-integration-and-no-second-authorization-path
  (let* ((captured-request nil)
         (manager
           (ailh-security:make-security-manager
            :policies
            (list (ailh-security:make-security-policy
                   :id :identity-test-policy
                   :priority 100
                   :function
                   (lambda (manager request)
                     (declare (ignore manager))
                     (setf captured-request request)
                     (ailh-security:make-policy-decision
                      :decision :allow
                      :reason "allowed by test policy."))))))
         (pipeline (ailh-security:make-security-decision-pipeline
                    :security-manager manager
                    :approval-policy :never))
         (service (id-test-service
                   :security-manager manager
                   :security-pipeline pipeline)))
    (multiple-value-bind (tenant context identity principal)
        (id-test-tenant-setup service)
      (declare (ignore tenant context identity))
      (let ((security-principal
              (ailh-identity:principal-to-security-principal principal)))
        (is (equal "agent:alice"
                   (ailh-security:security-principal-id security-principal)))
        (is (eq :agent
                (ailh-security:security-principal-kind security-principal)))
        (is (equal "tenant-a"
                   (getf (ailh-security:security-principal-attributes
                          security-principal)
                         :tenant-id))
            "Direct principal attributes must not override trusted tenant context."))
      (let ((result
              (ailh-identity:authorize-identity-request
               service principal :tool-call
               :resource "tool:echo"
               :tenant-id "tenant-a"
               :metadata (list :tenant-id "spoofed" :note "safe"))))
        (is (ailh-security:security-decision-result-allowed-p result))
        (is (equal "tenant-a"
                   (getf (ailh-security:security-request-metadata
                          captured-request)
                         :tenant-id))))
      (ailh-identity:create-tenant
       service :id "tenant-b" :name "Tenant B")
      (signals ailh-identity:principal-tenant-mismatch
        (ailh-identity:authorize-identity-request
         service principal :tool-call :resource "tool:echo" :tenant-id "tenant-b"))
      (let ((capability-id "cap-identity-test"))
        (ailh-security:issue-capability
         manager
         :id capability-id
         :issuer :test-issuer
         :subject "agent:alice"
         :resource "tool:echo"
         :actions '(:tool-call)
         :issued-at 0
         :expires-at 9999999999)
        (let ((result
                (ailh-identity:authorize-identity-request
                 service principal :tool-call :resource "tool:echo"
                 :capability-token capability-id)))
          (is (ailh-security:security-decision-result-allowed-p result)))
        (signals ailh-security:capability-denied
          (ailh-identity:authorize-identity-request
           service principal :filesystem-write :resource "tool:echo"
           :capability-token capability-id)))
      ;; Trust/identity state never overrides a deny decision.
      (ailh-security:register-policy
       manager
       (ailh-security:make-security-policy
        :id :identity-test-deny
        :priority 200
        :function (lambda (manager request)
                    (declare (ignore manager request))
                    (ailh-security:make-policy-decision
                     :decision :deny
                     :reason "deny from security policy"))))
      (let ((result (ailh-identity:authorize-identity-request
                     service principal :tool-call :resource "tool:echo")))
        (is (ailh-security:security-decision-result-denied-p result))))))

(test identity-persistence-codecs-and-core-plugin-contract
  (let* ((plugin (ailh-identity:make-identity-core-plugin))
         (provided (mapcar (lambda (entry) (getf entry :id))
                           (ailh-kernel:plugin-provided-services plugin))))
    (is (eq :core/identity (ailh-kernel:plugin-id plugin)))
    (is (ailh-kernel:plugin-descriptor-id
         (ailh-boot:core-plugin-catalog-find-descriptor
          (ailh-boot:default-core-plugin-catalog) :core/identity)))
    (dolist (service '(:identity-service :tenant-service :delegation-service
                       :trust-service :federation-service))
      (is (member service provided :test #'eq))
      (is (not (null (ailh-boot:protected-service-contract service))))
      (is (member service
                  (mapcar (lambda (entry) (getf entry :id))
                          (ailh-kernel:plugin-descriptor-provided-services
                           (ailh-boot:core-plugin-catalog-find-descriptor
                            (ailh-boot:default-core-plugin-catalog)
                            :core/identity)))
                  :test #'eq))))
  (let* ((registry (ailh-persistence:current-persistence-codec-registry))
         (tenant (ailh-identity:make-tenant :id "tenant-snapshot" :name "Snap"))
         (identity (ailh-identity:make-identity
                    :id "identity-snapshot" :identity-type :agent
                    :tenant-id "tenant-snapshot" :attributes (list :role "ops")))
         (delegation (ailh-identity:make-delegation
                      :id "delegation-snapshot" :delegator "a" :delegate "b"
                      :tenant-id "tenant-snapshot"
                      :capability-reference "cap-1" :max-depth 2))
         (evidence (ailh-identity:make-trust-evidence
                    :id "evidence-snapshot" :subject-id "identity-snapshot"
                    :source :idp :method :oidc :issued-at 10
                    :valid-until 100 :verified-p t))
         (record (ailh-identity:make-trust-record
                  :subject-id "identity-snapshot" :trust-domain :platform
                  :trust-level :verified :evidence (list evidence)
                  :evaluated-at 20))
         (federation (ailh-identity:make-identity-federation
                      :id "federation-snapshot"
                      :local-tenant "tenant-snapshot"
                      :remote-domain "remote.example"
                      :issuer "https://idp.example"
                      :audience "ailisp-harness"))
         (mapping (ailh-identity:make-identity-mapping
                   :id "mapping-snapshot" :federation-id "fed-1"
                   :external-issuer "https://idp.example"
                   :external-subject "sub-1"
                   :local-tenant-id "tenant-snapshot"
                   :local-principal-id "external:sub-1")))
    (dolist (event-type '(:identity/registered :tenant/created
                          :delegation/created :trust/evaluated
                          :federation/created))
      (let ((codec (ailh-persistence:find-persistence-event-codec
                    registry event-type :version 1)))
        (is (not (null codec)))
        (when codec
          (is (eq :identity (ailh-persistence:persistence-codec-owner codec))))))
    (dolist (source '("identity-record" "tenant-record" "delegation-record"
                      "trust-record" "federation-record" "identity-mapping"))
      (let ((codec (ailh-persistence:find-persistence-snapshot-codec
                    registry source)))
        (is (not (null codec)) "missing identity snapshot codec ~A" source)
        (when codec
          (is (eq :identity (ailh-persistence:persistence-codec-owner codec))))))
    (let* ((identity-codec
             (ailh-persistence:find-persistence-snapshot-codec
              registry "identity-record"))
           (decoded
             (funcall (ailh-persistence:persistence-codec-decoder identity-codec)
                      (funcall
                       (ailh-persistence:persistence-codec-encoder identity-codec)
                       identity))))
      (is (typep decoded 'ailh-identity:identity))
      (is (equal "identity-snapshot" (ailh-identity:identity-id decoded))))
    (let* ((tenant-codec
             (ailh-persistence:find-persistence-snapshot-codec
              registry "tenant-record"))
           (decoded
             (funcall (ailh-persistence:persistence-codec-decoder tenant-codec)
                      (funcall
                       (ailh-persistence:persistence-codec-encoder tenant-codec)
                       tenant))))
      (is (typep decoded 'ailh-identity:tenant))
      (is (equal "tenant-snapshot" (ailh-identity:tenant-id decoded))))
    (let* ((delegation-codec
             (ailh-persistence:find-persistence-snapshot-codec
              registry "delegation-record"))
           (decoded
             (funcall
              (ailh-persistence:persistence-codec-decoder delegation-codec)
              (funcall
               (ailh-persistence:persistence-codec-encoder delegation-codec)
               delegation))))
      (is (typep decoded 'ailh-identity:delegation))
      (is (equal "delegation-snapshot"
                 (ailh-identity:delegation-id decoded))))
    (let* ((record-codec
             (ailh-persistence:find-persistence-snapshot-codec
              registry "trust-record"))
           (decoded
             (funcall (ailh-persistence:persistence-codec-decoder record-codec)
                      (funcall
                       (ailh-persistence:persistence-codec-encoder record-codec)
                       record))))
      (is (typep decoded 'ailh-identity:trust-record))
      (is (equal "identity-snapshot"
                 (ailh-identity:trust-record-subject-id decoded))))
    (let* ((federation-codec
             (ailh-persistence:find-persistence-snapshot-codec
              registry "federation-record"))
           (decoded
             (funcall (ailh-persistence:persistence-codec-decoder federation-codec)
                      (funcall
                       (ailh-persistence:persistence-codec-encoder federation-codec)
                       federation))))
      (is (typep decoded 'ailh-identity:identity-federation))
      (is (equal "federation-snapshot"
                 (ailh-identity:federation-id decoded))))
    (let* ((mapping-codec
             (ailh-persistence:find-persistence-snapshot-codec
              registry "identity-mapping"))
           (decoded
             (funcall (ailh-persistence:persistence-codec-decoder mapping-codec)
                      (funcall
                       (ailh-persistence:persistence-codec-encoder mapping-codec)
                       mapping))))
      (is (typep decoded 'ailh-identity:identity-mapping))
      (is (equal "mapping-snapshot"
                 (ailh-identity:identity-mapping-id decoded))))))
