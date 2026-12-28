(in-package #:ailh-tests)

(in-suite :ailh-identity)

(defun id-b2-manager-pipeline (&key (approval-policy :never))
  (let* ((manager
           (ailh-security:make-security-manager
            :policies (list (id-test-allow-policy))))
         (pipeline
           (ailh-security:make-security-decision-pipeline
            :security-manager manager
            :approval-policy approval-policy)))
    (values manager pipeline)))

(test identity-security-policy-callback-validated-inputs
  (multiple-value-bind (manager pipeline) (id-b2-manager-pipeline)
    (let* ((service (id-test-service :security-manager manager
                                     :security-pipeline pipeline)))
      (multiple-value-bind (tenant context identity principal)
          (id-test-tenant-setup service)
        (declare (ignore tenant context identity))
        (let ((policy
                (ailh-identity:register-identity-security-policy
                 manager service :replace t :priority 90)))
          (is (not (null policy)))
          (is (eq policy (ailh-security:find-policy manager
                                                    :identity-security-policy)))
          (is (eq :identity-security-policy
                  (ailh-security:security-policy-id policy))))
        (let ((security-principal
                (ailh-identity:validated-security-principal service principal)))
          (is (typep security-principal 'ailh-security:security-principal))
          (is (equal "agent:alice"
                     (ailh-security:security-principal-id security-principal)))
          (is (equal "tenant-a"
                     (getf (ailh-security:security-principal-attributes
                            security-principal)
                           :tenant-id))))
        (let ((request
                (ailh-identity:validated-security-request
                 service principal :tool-call
                 :resource "tool:echo"
                 :metadata (list :tenant-id "spoofed" :note "safe"))))
          (is (typep request 'ailh-security:security-request))
          (is (equal "tenant-a"
                     (getf (ailh-security:security-request-metadata request)
                           :tenant-id)))
          (is (equal "safe"
                     (getf (ailh-security:security-request-metadata request)
                           :note)))
          (let ((input
                  (ailh-identity:validated-security-policy-input
                   service request)))
            (is (getf input :validated-p))
            (is (equal "agent:alice" (getf input :principal-id)))
            (is (equal "tenant-a" (getf input :tenant-id)))
            (is (eq request (getf input :security-request)))
            (is (null (getf input :delegation))))
          (is (ailh-security:security-decision-result-allowed-p
               (ailh-identity:authorize-identity-request
                service principal :tool-call :resource "tool:echo"))))
        ;; Raw requests must still pass through the identity policy callback.
        (let ((spoofed
                (ailh-security:make-security-request
                 :principal
                 (ailh-identity:validated-security-principal service principal)
                 :action :tool-call
                 :resource "tool:echo"
                 :metadata (list :tenant-id "tenant-b"))))
          (is (ailh-security:security-decision-result-denied-p
               (ailh-security:authorize-security-request pipeline spoofed))))
        (let ((unknown
                (ailh-security:make-security-request
                 :principal
                 (ailh-security:make-security-principal
                  :id "agent:ghost" :kind :agent)
                 :action :read
                 :resource "doc-1")))
          (is (ailh-security:security-decision-result-denied-p
               (ailh-security:authorize-security-request pipeline unknown))))
        (ailh-identity:create-tenant service :id "tenant-b" :name "Tenant B")
        (signals ailh-identity:principal-tenant-mismatch
          (ailh-identity:validated-security-request
           service principal :tool-call :tenant-id "tenant-b"))
        (let ((cross-tenant
                (ailh-security:make-security-request
                 :principal
                 (ailh-identity:validated-security-principal service principal)
                 :action :read
                 :resource "doc-1"
                 :metadata (list :tenant-id "tenant-a"
                                 :resource-tenant-id "tenant-b"))))
          (is (ailh-security:security-decision-result-denied-p
               (ailh-security:authorize-security-request pipeline
                                                         cross-tenant)))
          (ailh-identity:register-identity-security-policy
           manager service :replace t :priority 90
           :enforce-trust-for-sensitive-actions-p nil
           :cross-tenant-policy
           (list :source-tenant "tenant-a"
                 :target-tenant "tenant-b"
                 :allowed-resources '("doc-1")
                 :allowed-actions '(:read)))
          (is (ailh-security:security-decision-result-allowed-p
               (ailh-security:authorize-security-request pipeline
                                                         cross-tenant)))
          (let ((write-request
                  (ailh-security:make-security-request
                   :principal
                   (ailh-identity:validated-security-principal service principal)
                   :action :write
                   :resource "doc-1"
                   :metadata (list :tenant-id "tenant-a"
                                   :resource-tenant-id "tenant-b"))))
            (is (ailh-security:security-decision-result-denied-p
                 (ailh-security:authorize-security-request pipeline
                                                           write-request)))))
        ;; Trust is an input to the identity policy, never a permission grant.
        (ailh-identity:register-identity-security-policy
         manager service :replace t :priority 90 :trust-required-p t)
        (is (ailh-security:security-decision-result-denied-p
             (ailh-identity:authorize-identity-request
              service principal :tool-call :resource "tool:echo")))
        (ailh-identity:create-trust-policy
         service :id "trust-policy" :domain :platform
         :minimum-level :identified)
        (let ((evidence
                (ailh-identity:create-trust-evidence
                 service :id "trust-evidence-b2" :subject-id "agent:alice"
                 :source :idp :method :oidc :issued-at 1
                 :valid-until 9999999999 :verified-p t)))
          (ailh-identity:update-trust-record
           service principal :evidence (list evidence)
           :trust-domain :platform :trust-level :verified
           :policy-version "trust-policy")
          (is (ailh-security:security-decision-result-allowed-p
               (ailh-identity:authorize-identity-request
                service principal :tool-call :resource "tool:echo")))
          (let* ((network-request
                   (ailh-identity:validated-security-request
                    service principal :network :resource "https://example.invalid"))
                 (decision
                   (ailh-security:evaluate-policy manager network-request)))
            (is (eq :require-approval
                    (ailh-security:policy-decision-decision decision))
                "Verified-but-not-approved trust must require approval.")
            (ailh-identity:update-trust-record
             service principal :evidence (list evidence)
             :trust-domain :platform :trust-level :approved
             :policy-version "trust-policy")
            (is (ailh-security:security-decision-result-allowed-p
                 (ailh-identity:authorize-identity-request
                  service principal :network
                  :resource "https://example.invalid")))))
        (ailh-identity:disable-principal service "agent:alice" :reason "b2")
        (signals ailh-identity:principal-disabled
          (ailh-identity:validated-security-principal service principal))))))

(test identity-security-delegation-capability-and-single-path
  (multiple-value-bind (manager pipeline) (id-b2-manager-pipeline)
    (let* ((service (id-test-service :security-manager manager
                                     :security-pipeline pipeline)))
      (multiple-value-bind (tenant context identity alice)
          (id-test-tenant-setup service)
        (declare (ignore tenant identity alice))
        (ailh-identity:register-identity-security-policy
         manager service :replace t :priority 90)
        (let ((bob
                (ailh-identity:create-agent-identity
                 service :id "agent:bob" :tenant-id "tenant-a"
                 :tenant-context context)))
          (declare (ignore bob))
          (ailh-security:issue-capability
           manager
           :id "cap-b2-root"
           :issuer "agent:alice"
           :subject "agent:alice"
           :resource "tool:echo"
           :actions '(:tool-call)
           :issued-at 0
           :expires-at 9999999999
           :delegation-policy '(:allowed t :delegable t :max-depth 2))
          (let* ((delegation
                   (ailh-identity:create-delegation
                    service "agent:alice" "agent:bob" "cap-b2-root"
                    (list :actions '(:tool-call))
                    :id "delegation-b2"
                    :max-depth 2 :tenant-id "tenant-a"))
                 (reference
                   (ailh-identity:delegation-capability-reference delegation)))
            (is (not (null (ailh-security:find-capability manager reference)))
                "Narrowed delegation capability must be registered with security manager.")
            (let ((validated
                    (ailh-identity:validated-security-capability
                     service "agent:bob" nil
                     :resource "tool:echo" :action :tool-call
                     :delegation-id "delegation-b2")))
              (is (typep validated 'ailh-security:capability))
              (is (equal reference (ailh-security:capability-id validated))))
            (let* ((request
                     (ailh-identity:validated-security-request
                      service "agent:bob" :tool-call
                      :resource "tool:echo"
                      :delegation-id "delegation-b2"))
                   (input
                     (ailh-identity:validated-security-policy-input
                      service request)))
              (is (equal "delegation-b2" (getf input :delegation-id)))
              (is (typep (getf input :delegation)
                         'list))
              (is (not (null (getf input :delegation-chain))))
              (is (ailh-security:security-decision-result-allowed-p
                   (ailh-identity:authorize-identity-request
                    service "agent:bob" :tool-call
                    :resource "tool:echo"
                    :delegation-id "delegation-b2"))))
            (signals ailh-security:capability-denied
              (ailh-identity:authorize-identity-request
               service "agent:bob" :filesystem-write
               :resource "tool:echo"
               :delegation-id "delegation-b2"))
            (ailh-identity:revoke-delegation
             service delegation :reason "b2-revoked")
            (signals ailh-identity:delegation-revoked
              (ailh-identity:authorize-identity-request
               service "agent:bob" :tool-call
               :resource "tool:echo"
               :delegation-id "delegation-b2"))
            (signals ailh-identity:delegation-revoked
              (ailh-identity:validated-security-capability
               service "agent:bob" nil
               :resource "tool:echo" :action :tool-call
               :delegation-id "delegation-b2"))
            (signals ailh-security:capability-revoked
              (ailh-security:validate-capability
               manager reference "agent:bob" "tool:echo" :tool-call))))))))

(test identity-durable-codecs-and-record-store
  (let* ((registry (ailh-persistence:current-persistence-codec-registry))
         (tenant (ailh-identity:make-tenant
                  :id "tenant-store" :name "Store Tenant"))
         (context (ailh-identity:make-tenant-context
                   :tenant-id "tenant-store" :tenant-epoch 1
                   :isolation-mode :logical :policy-version 1
                   :trusted-creator :identity-service))
         (identity (ailh-identity:make-workload-identity
                    :id "workload-store" :runtime-id "runtime-store"
                    :tenant-id "tenant-store" :audience "tool:echo"
                    :allowed-scopes '(:tools/read :tools/call)))
         (principal (ailh-identity:make-principal
                     :id "workload-store" :identity identity
                     :principal-type :runtime :tenant-context context))
         (credential (ailh-identity:make-identity-credential
                      :id "cred-stage-b2" :identity-id "workload-store"
                      :credential-type :api-key :issuer :idp
                      :reference "vault://secret/b2-stage"
                      :provider-id :vault))
         (evidence (ailh-identity:make-trust-evidence
                    :id "trust-evidence-store" :subject-id "workload-store"
                    :source :idp :method :oidc :type :workload-binding
                    :issued-at 0 :valid-until 9999999999
                    :verified-p t))
         (trust-policy (ailh-identity:make-trust-policy
                        :id "trust-policy-store" :domain :platform
                        :minimum-level :identified))
         (trust-record (ailh-identity:make-trust-record
                        :subject-id "workload-store" :trust-domain :platform
                        :trust-level :verified :evidence (list evidence)
                        :policy-version "trust-policy-store"
                        :evaluated-at 1))
         (delegation (ailh-identity:make-delegation
                      :id "delegation-store" :delegator "workload-store"
                      :delegate "agent:other" :tenant-id "tenant-store"
                      :capability-reference "cap-store" :max-depth 2))
         (federation (ailh-identity:make-identity-federation
                      :id "federation-store"
                      :local-tenant "tenant-store"
                      :remote-domain "remote.example"
                      :issuer "https://idp.example"
                      :audience "ailisp-harness"))
         (mapping (ailh-identity:make-identity-mapping
                   :id "mapping-store" :federation-id "federation-store"
                   :external-issuer "https://idp.example"
                   :external-subject "sub-store"
                   :local-tenant-id "tenant-store"
                   :local-principal-id "workload-store")))
    (dolist (source '("identity-record" "principal-record"
                      "credential-record" "tenant-record"
                      "delegation-record" "trust-record"
                      "trust-evidence" "trust-policy"
                      "federation-record" "identity-mapping"))
      (let ((codec (ailh-persistence:find-persistence-snapshot-codec
                    registry source)))
        (is (not (null codec)) "missing identity snapshot codec ~A" source)
        (when codec
          (is (eq :identity (ailh-persistence:persistence-codec-owner codec))))))
    (let* ((codec (ailh-persistence:find-persistence-snapshot-codec
                   registry "identity-record"))
           (decoded (funcall (ailh-persistence:persistence-codec-decoder codec)
                             (funcall (ailh-persistence:persistence-codec-encoder codec)
                                      identity))))
      (is (typep decoded 'ailh-identity:workload-identity))
      (is (equal "runtime-store"
                 (ailh-identity:workload-identity-runtime-id decoded)))
      (is (equal '(:tools/read :tools/call)
                 (ailh-identity:workload-identity-allowed-scopes decoded))))
    (let* ((codec (ailh-persistence:find-persistence-snapshot-codec
                   registry "principal-record"))
           (decoded (funcall (ailh-persistence:persistence-codec-decoder codec)
                             (funcall (ailh-persistence:persistence-codec-encoder codec)
                                      principal))))
      (is (typep decoded 'ailh-identity:principal))
      (is (equal "tenant-store"
                 (ailh-identity:tenant-context-tenant-id
                  (ailh-identity:principal-tenant-context decoded))))
      (is (equal "workload-store"
                 (ailh-identity:identity-id
                  (ailh-identity:principal-identity decoded)))))
    (let* ((codec (ailh-persistence:find-persistence-snapshot-codec
                   registry "credential-record"))
           (decoded (funcall (ailh-persistence:persistence-codec-decoder codec)
                             (funcall (ailh-persistence:persistence-codec-encoder codec)
                                      credential)))
           (safe-data (ailh-identity:credential-data credential)))
      (is (typep decoded 'ailh-identity:identity-credential))
      (is (equal "vault://secret/b2-stage"
                 (ailh-identity:credential-secret-reference decoded)))
      (is (not (search "vault://secret/b2-stage"
                       (format nil "~S" safe-data)))
          "Diagnostic credential data must still omit the provider locator."))
    (let* ((codec (ailh-persistence:find-persistence-snapshot-codec
                   registry "trust-evidence"))
           (decoded (funcall (ailh-persistence:persistence-codec-decoder codec)
                             (funcall (ailh-persistence:persistence-codec-encoder codec)
                                      evidence))))
      (is (typep decoded 'ailh-identity:trust-evidence))
      (is (eq :workload-binding (ailh-identity:trust-evidence-type decoded))))
    (let* ((codec (ailh-persistence:find-persistence-snapshot-codec
                   registry "trust-policy"))
           (decoded (funcall (ailh-persistence:persistence-codec-decoder codec)
                             (funcall (ailh-persistence:persistence-codec-encoder codec)
                                      trust-policy))))
      (is (typep decoded 'ailh-identity:trust-policy))
      (is (equal "trust-policy-store"
                 (ailh-identity:trust-policy-id decoded))))
    (let ((store (ailh-identity:make-identity-store)))
      (dolist (value (list identity principal credential tenant delegation
                           trust-record evidence trust-policy
                           federation mapping))
        (let ((record (ailh-identity:identity-store-save store value)))
          (is (typep record 'ailh-persistence:persistent-record))
          (is (equal (ailh-identity:identity-record-kind value)
                     (ailh-persistence:persistent-record-kind record)))))
      (multiple-value-bind (loaded record)
          (ailh-identity:identity-store-load store :credential "cred-stage-b2")
        (is (typep loaded 'ailh-identity:identity-credential))
        (is (equal "vault://secret/b2-stage"
                   (ailh-identity:credential-secret-reference loaded)))
        (is (= 1 (ailh-persistence:entity-version record))))
      (is (= 1 (length (ailh-identity:identity-store-list store :tenant))))
      (is (= 1 (length (ailh-identity:identity-store-list store :trust-record))))
      (is (ailh-identity:identity-store-exists-p store :identity
                                                 "workload-store"))
      (ailh-identity:identity-store-save store identity :expected-version 1)
      (signals ailh-persistence:aggregate-version-mismatch
        (ailh-identity:identity-store-save store identity :expected-version 1))
      (is (ailh-identity:identity-store-delete store :trust-policy
                                               "trust-policy-store"))
      (is (null (ailh-identity:identity-store-load store :trust-policy
                                                   "trust-policy-store")))
      (signals ailh-identity:identity-invalid
        (ailh-identity:identity-store-save store "not-a-record")))))

(test identity-durable-file-store-and-service-restore
  (let* ((base (uiop:temporary-directory))
         (raw (merge-pathnames
               (format nil "ailisp-harness-identity-b2-~D-~D/"
                       (get-universal-time) (random 1000000))
               (uiop:ensure-directory-pathname base))))
    (ensure-directories-exist raw)
    (unwind-protect
         (let ((directory (uiop:ensure-directory-pathname (truename raw))))
           (let* ((repository (ailh-persistence:make-file-state-repository
                               :directory directory))
                  (store (ailh-identity:make-identity-store
                          :repository repository)))
             (let* ((tenant (ailh-identity:make-tenant
                             :id "tenant-file" :name "File Tenant"))
                    (identity (ailh-identity:make-identity
                               :id "agent:file" :identity-type :agent
                               :tenant-id "tenant-file"))
                    (credential (ailh-identity:make-identity-credential
                                 :id "cred-file" :identity-id "agent:file"
                                 :reference "vault://file/cred"
                                 :provider-id :vault))
                    (delegation (ailh-identity:make-delegation
                                 :id "delegation-file"
                                 :delegator "agent:file"
                                 :delegate "agent:other"
                                 :tenant-id "tenant-file"
                                 :capability-reference "cap-file"
                                 :max-depth 2))
                    (evidence (ailh-identity:make-trust-evidence
                               :id "evidence-file" :subject-id "agent:file"
                               :source :idp :method :oidc :issued-at 0
                               :valid-until 9999999999 :verified-p t))
                    (record (ailh-identity:make-trust-record
                             :subject-id "agent:file" :trust-domain :platform
                             :trust-level :verified :evidence (list evidence)
                             :evaluated-at 1)))
               (dolist (value (list tenant identity credential delegation record))
                 (ailh-identity:identity-store-save store value)))
             (let ((reopened
                     (ailh-identity:make-identity-store
                      :repository
                      (ailh-persistence:make-file-state-repository
                       :directory directory))))
               (is (equal "File Tenant"
                          (ailh-identity:tenant-name
                           (ailh-identity:identity-store-load
                            reopened :tenant "tenant-file"))))
               (is (equal "vault://file/cred"
                          (ailh-identity:credential-secret-reference
                           (ailh-identity:identity-store-load
                            reopened :credential "cred-file"))))
               (is (equal "agent:file"
                          (ailh-identity:trust-record-subject-id
                           (ailh-identity:identity-store-load
                            reopened :trust-record "agent:file@platform"))))
               (is (= 1 (length (ailh-identity:identity-store-list
                                 reopened :delegation))))))
           ;; Service persistence and restart restoration over persistence service.
           (let* ((persistence (ailh-persistence:make-persistence-service))
                  (service (ailh-identity:make-identity-service
                            :persistence-service persistence)))
             (is (typep (ailh-identity:identity-service-store service)
                        'ailh-identity:identity-store))
             (ailh-identity:create-tenant
              service :id "tenant-restore" :name "Restore Tenant")
             (let* ((context
                      (ailh-identity:create-tenant-context
                       service "tenant-restore"))
                    (capability
                      (ailh-security:make-capability
                       :id "cap-restore" :issuer "agent:restore"
                       :subject "agent:restore" :resource :all
                       :actions '(:read) :issued-at 0
                       :expires-at 9999999999
                       :delegation-policy
                       '(:allowed t :delegable t :max-depth 2))))
               (ailh-identity:create-agent-identity
                service :id "agent:restore" :tenant-id "tenant-restore"
                :tenant-context context :definition-id "def:restore")
               (ailh-identity:create-agent-identity
                service :id "agent:restore-peer" :tenant-id "tenant-restore"
                :tenant-context context)
               (ailh-identity:create-credential
                service :id "cred-restore" :identity-id "agent:restore"
                :reference "vault://restore/cred")
               (ailh-identity:create-delegation
                service "agent:restore" "agent:restore-peer" capability
                (list :actions '(:read))
                :id "delegation-restore" :max-depth 2
                :tenant-id "tenant-restore")
               (let ((evidence
                       (ailh-identity:create-trust-evidence
                        service :id "evidence-restore"
                        :subject-id "agent:restore" :source :idp
                        :method :oidc :issued-at 0
                        :valid-until 9999999999 :verified-p t)))
                 (ailh-identity:update-trust-record
                  service "agent:restore" :evidence (list evidence)
                  :trust-domain :platform :trust-level :verified)))
             (is (>= (length (ailh-identity:persist-identity-service service))
                     7))
             (let* ((restored-events '())
                    (restored
                      (ailh-identity:make-identity-service
                       :persistence-service persistence
                       :event-sink (lambda (type payload)
                                     (push (list type payload)
                                           restored-events)))))
               (let ((count (ailh-identity:restore-identity-service restored)))
                 (is (>= count 7))
                 (is (not (null (ailh-identity:find-tenant
                                 restored "tenant-restore"))))
                 (is (not (null (ailh-identity:find-principal
                                 restored "agent:restore"))))
                 (is (not (null (ailh-identity:find-principal
                                 restored "agent:restore-peer"))))
                 (is (equal "def:restore"
                            (ailh-identity:agent-identity-definition-id
                             (ailh-identity:find-identity
                              restored "agent:restore"))))
                 (is (typep (ailh-identity:find-credential
                             restored "cred-restore")
                            'ailh-identity:identity-credential))
                 (is (equal "vault://restore/cred"
                            (ailh-identity:credential-secret-reference
                             (ailh-identity:find-credential
                              restored "cred-restore"))))
                 (is (not (null (ailh-identity:find-trust-record
                                 restored "agent:restore"
                                 :domain :platform))))
                 (is (eq :validated
                         (handler-case
                             (progn
                               (ailh-identity:validate-delegation
                                restored "delegation-restore")
                               :validated)
                           (error () :rejected))))
                 (is (null restored-events)
                     "Restoration must not emit domain events.")))))
      (when (probe-file raw)
        (uiop:delete-directory-tree
         (uiop:ensure-directory-pathname (truename raw))
         :validate t :if-does-not-exist :ignore)))))
