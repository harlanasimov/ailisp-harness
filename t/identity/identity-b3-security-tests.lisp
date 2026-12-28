(in-package #:ailh-tests)

(in-suite :ailh-identity)

(defclass id-b3-test-loop (ailh-agent-runtime:agent-loop)
  ((steps-left :initarg :steps-left :initform 1
               :accessor id-b3-test-loop-steps-left)
   (steps :initform 0 :accessor id-b3-test-loop-steps)))

(defmethod ailh-agent-protocol:agent-loop-initialize ((loop id-b3-test-loop) run)
  (declare (ignore loop run))
  :initialized)

(defmethod ailh-agent-protocol:agent-loop-step ((loop id-b3-test-loop) run)
  (declare (ignore run))
  (incf (id-b3-test-loop-steps loop))
  (if (> (id-b3-test-loop-steps loop) (id-b3-test-loop-steps-left loop))
      (list :outcome :completed :value :done)
      (list :outcome :continue)))

(defmethod ailh-agent-protocol:agent-loop-continue-p ((loop id-b3-test-loop)
                                                       run step result)
  (declare (ignore loop run step))
  (getf result :outcome))

(defmethod ailh-agent-protocol:agent-loop-cancel ((loop id-b3-test-loop)
                                                   run condition)
  (declare (ignore loop run condition))
  nil)

(defmethod ailh-agent-protocol:agent-loop-finalize ((loop id-b3-test-loop)
                                                     run outcome result)
  (declare (ignore loop run outcome result))
  nil)

(defun id-b3-pipeline (&key audit-log (approval-policy :never))
  (let* ((manager (ailh-security:make-security-manager
                   :policies (list (id-test-allow-policy))))
         (pipeline (ailh-security:make-security-decision-pipeline
                    :security-manager manager
                    :approval-policy approval-policy
                    :audit-sink (and audit-log
                                     (ailh-security:security-audit-log-sink
                                      audit-log)))))
    (values manager pipeline)))

(test identity-b3-fail-closed-tenant-isolation
  (multiple-value-bind (manager pipeline) (id-b3-pipeline)
    (let* ((service (id-test-service :security-manager manager
                                     :security-pipeline pipeline)))
      (multiple-value-bind (tenant context identity principal)
          (id-test-tenant-setup service)
        (declare (ignore tenant context identity))
        (ailh-identity:register-identity-security-policy
         manager service :replace t :priority 90
         :enforce-trust-for-sensitive-actions-p nil)
        (let ((security-principal
                (ailh-identity:validated-security-principal service principal))
              (tenant-b (ailh-identity:create-tenant
                         service :id "tenant-b" :name "Tenant B")))
          (declare (ignore tenant-b))
          ;; Spoofed tenant metadata is overridden or denied fail closed.
          (let ((spoofed
                  (ailh-security:make-security-request
                   :principal security-principal
                   :action :read
                   :resource "doc-1"
                   :metadata '(:tenant-id "tenant-b"))))
            (is (ailh-security:security-decision-result-denied-p
                 (ailh-security:authorize-security-request pipeline spoofed))))
          ;; Cross-tenant request without explicit policy is denied.
          (let ((cross-tenant
                  (ailh-security:make-security-request
                   :principal security-principal
                   :action :read
                   :resource "doc-1"
                   :metadata '(:tenant-id "tenant-a"
                               :resource-tenant-id "tenant-b"))))
            (is (ailh-security:security-decision-result-denied-p
                 (ailh-security:authorize-security-request pipeline
                                                           cross-tenant))))
          ;; Unregistered tenant fails closed.
          (signals ailh-identity:tenant-not-found
            (ailh-identity:resolve-tenant-context
             service principal "tenant-missing"))
          ;; Suspended tenant invalidates trusted contexts fail closed.
          (ailh-identity:suspend-tenant service "tenant-a" :reason "isolation-test")
          (signals ailh-identity:tenant-context-invalid
            (ailh-identity:validated-security-request
             service principal :read :resource "doc-1"))
          (is (not (ailh-identity:tenant-active-p
                    (ailh-identity:find-tenant service "tenant-a")))))))))

(test identity-b3-revocation-cache-and-kill-switches
  (multiple-value-bind (manager pipeline) (id-b3-pipeline)
    (let* ((service (id-test-service :security-manager manager
                                     :security-pipeline pipeline)))
      (multiple-value-bind (tenant context identity principal)
          (id-test-tenant-setup service)
        (declare (ignore tenant identity))
        (ailh-identity:register-identity-security-policy
         manager service :replace t :priority 90
         :enforce-trust-for-sensitive-actions-p nil)
        (ailh-identity:create-agent-identity
         service :id "agent:bob" :tenant-id "tenant-a"
         :tenant-context context)
        (ailh-security:issue-capability
         manager
         :id "cap-b3-root"
         :issuer "agent:alice"
         :subject "agent:alice"
         :resource "tool:echo"
         :actions '(:tool-call)
         :issued-at 0
         :expires-at 9999999999
         :delegation-policy '(:allowed t :delegable t :max-depth 2))
        (let* ((request
                 (ailh-identity:validated-security-request
                  service principal :tool-call :resource "tool:echo"))
               (cache-key-before
                 (ailh-identity:identity-authorization-cache-key
                  service request))
               (epoch-before (ailh-identity:identity-service-revocation-epoch
                              service)))
          (is (ailh-security:security-decision-result-allowed-p
               (ailh-identity:authorize-identity-request
                service principal :tool-call :resource "tool:echo")))
          (is (equal (getf cache-key-before :revocation-epoch)
                     epoch-before))
          ;; Revocation advances the epoch and invalidates any cached key.
          (ailh-identity:revoke-identity-credential
           service
           (ailh-identity:create-credential
            service :id "cred-b3" :identity-id "agent:alice"
            :credential-type :api-key :issuer :test-issuer
            :reference "vault://b3/cred")
           :reason "credential-kill-switch")
          (is (> (ailh-identity:identity-service-revocation-epoch service)
                 epoch-before))
          (let ((cache-key-after
                  (ailh-identity:identity-authorization-cache-key
                   service request)))
            (is (not (equal (getf cache-key-before :revocation-epoch)
                            (getf cache-key-after :revocation-epoch))))
          ;; Disabling a principal revokes directly held capabilities.
          (ailh-identity:disable-principal service "agent:alice"
                                           :reason "principal-kill-switch")
          (let ((capability (ailh-security:find-capability manager "cap-b3-root")))
            (is (ailh-security:capability-revoked-p capability))
            (signals ailh-security:capability-revoked
              (ailh-security:validate-capability
               manager "cap-b3-root" "agent:alice" "tool:echo" :tool-call)))
          (signals ailh-identity:principal-disabled
            (ailh-identity:authorize-identity-request
             service principal :tool-call :resource "tool:echo"))))))
    ;; Tenant kill switch revokes tenant principals, delegations and capabilities.
    (let* ((service (id-test-service :security-manager manager
                                     :security-pipeline pipeline)))
      (multiple-value-bind (tenant context identity principal)
          (id-test-tenant-setup service "tenant-c")
        (declare (ignore tenant context identity))
        (ailh-identity:register-identity-security-policy
         manager service :replace t :priority 90
         :enforce-trust-for-sensitive-actions-p nil)
        (ailh-security:issue-capability
         manager
         :id "cap-b3-tenant"
         :issuer "agent:alice"
         :subject "agent:alice"
         :resource "tool:echo"
         :actions '(:tool-call)
         :issued-at 0
         :expires-at 9999999999)
        (ailh-identity:revoke-tenant service "tenant-c"
                                     :reason "tenant-kill-switch")
        (is (eq :revoked (ailh-identity:tenant-status
                          (ailh-identity:find-tenant service "tenant-c"))))
        (is (ailh-security:capability-revoked-p
             (ailh-security:find-capability manager "cap-b3-tenant")))
        (signals ailh-identity:principal-disabled
          (ailh-identity:validated-security-principal service principal))))))

(test identity-b3-delegation-narrowing-and-cross-agent-boundaries
  (multiple-value-bind (manager pipeline) (id-b3-pipeline)
    (let* ((service (id-test-service :security-manager manager
                                     :security-pipeline pipeline)))
      (multiple-value-bind (tenant context identity principal)
          (id-test-tenant-setup service)
        (declare (ignore tenant identity principal))
        (ailh-identity:register-identity-security-policy
         manager service :replace t :priority 90
         :enforce-trust-for-sensitive-actions-p nil)
        (let ((bob (ailh-identity:create-agent-identity
                    service :id "agent:bob" :tenant-id "tenant-a"
                    :tenant-context context))
              (carol (ailh-identity:create-agent-identity
                      service :id "agent:carol" :tenant-id "tenant-a"
                      :tenant-context context)))
          (declare (ignore bob carol))
          (ailh-security:issue-capability
           manager
           :id "cap-b3-delegation"
           :issuer "agent:alice"
           :subject "agent:alice"
           :resource "tool:echo"
           :actions '(:tool-call)
           :issued-at 0
           :expires-at 9999999999
           :delegation-policy '(:allowed t :delegable t :max-depth 3))
          (let* ((delegation
                   (ailh-identity:create-delegation
                    service "agent:alice" "agent:bob" "cap-b3-delegation"
                    (list :actions '(:tool-call))
                    :id "delegation-b3"
                    :max-depth 2
                    :tenant-id "tenant-a"))
                 (reference
                   (ailh-identity:delegation-capability-reference delegation)))
            ;; Delegation records the narrowed capability and preserves inheritance.
            (is (not (null reference)))
            (let ((result
                    (ailh-identity:authorize-identity-request
                     service "agent:bob" :tool-call
                     :resource "tool:echo"
                     :delegation-id "delegation-b3")))
              (is (ailh-security:security-decision-result-allowed-p result)))
            ;; Escalating actions through delegation is rejected.
            (signals ailh-identity:delegation-scope-exceeded
              (ailh-identity:create-delegation
               service "agent:bob" "agent:alice" reference
               (list :actions '(:tool-call :filesystem-write))
               :parent-delegation-id "delegation-b3"
               :max-depth 2 :tenant-id "tenant-a"))
            ;; Max-depth enforcement.
            (signals ailh-identity:delegation-depth-exceeded
              (ailh-identity:create-delegation
               service "agent:bob" "agent:alice" reference
               (list :actions '(:tool-call))
               :parent-delegation-id "delegation-b3"
               :max-depth 1 :tenant-id "tenant-a"))
            ;; Ancestor revocation propagates to the child delegation/capability.
            (let ((child
                    (ailh-identity:create-delegation
                     service "agent:bob" "agent:carol" reference
                     (list :actions '(:tool-call))
                     :parent-delegation-id "delegation-b3"
                     :max-depth 2 :tenant-id "tenant-a")))
              (declare (ignore child))
              (ailh-identity:revoke-delegation
               service "delegation-b3" :reason "ancestor-revoked")
              (signals ailh-identity:delegation-revoked
                (ailh-identity:validate-delegation service "delegation-b3"))
              (is (ailh-security:capability-revoked-p
                   (ailh-security:find-capability manager reference))))))))))


(test identity-b3-agent-handoff-authorization
  (let* ((audit-log (ailh-security:make-security-audit-log))
         (manager (ailh-security:make-security-manager
                   :policies (list (id-test-allow-policy))))
         (pipeline (ailh-security:make-security-decision-pipeline
                    :security-manager manager
                    :approval-policy :never
                    :audit-sink (ailh-security:security-audit-log-sink audit-log)))
         (service (id-test-service :security-manager manager
                                   :security-pipeline pipeline)))
    (multiple-value-bind (tenant context identity principal)
        (id-test-tenant-setup service)
      (declare (ignore tenant context identity))
      (ailh-identity:register-identity-security-policy
       manager service :replace t :priority 90
       :enforce-trust-for-sensitive-actions-p nil)
      (let* ((security-principal
               (ailh-identity:validated-security-principal service principal))
             (registry (ailh-agent-runtime:make-agent-registry))
             (parent-definition
               (ailh-agent-runtime:make-agent-definition
                :id :parent-agent :name "parent-agent"
                :capabilities '(:read :delegate)))
             (child-definition
               (ailh-agent-runtime:make-agent-definition
                :id :child-agent :name "child-agent"
                :capabilities '(:read)))
             (loop (make-instance 'id-b3-test-loop :steps-left 1))
             (run-manager
               (ailh-agent-runtime:make-run-manager
                :registry registry :agent-loop loop))
             (parent-run nil))
        (ailh-agent-runtime:register-agent-definition registry parent-definition)
        (ailh-agent-runtime:register-agent-definition registry child-definition)
        (setf parent-run
              (ailh-agent-runtime:run-manager-create-run
               run-manager
               (list :agent-id :parent-agent
                     :metadata (list :tenant-id "tenant-a"
                                     :security-principal security-principal
                                     :trace-id "handoff-trace-1"))))
        (let ((parent-id (ailh-agent-protocol:run-id parent-run)))
          (let ((transfer
                  (ailh-agent-protocol:make-handoff-transfer
                   :id "handoff-b3-allow" :type :delegate
                   :parent-run-id parent-id
                   :definition-id :child-agent
                   :task-id :task-b3 :depth 1
                   :metadata (list :tenant-id "tenant-a"
                                   :causation-id "handoff-cause"))))
            (multiple-value-bind (validated trace)
                (ailh-agent-runtime:handoff-validate
                 run-manager transfer
                 :security-pipeline pipeline
                 :principal security-principal)
              (is (eq transfer validated))
              (is (getf trace :allowed-p))
              (is (eq :agent-handoff
                      (getf (getf trace :audit) :action)))
              (is (equal "tenant-a" (getf (getf trace :audit) :tenant-id)))
              (is (equal "handoff-cause"
                         (getf (getf trace :audit) :causation-id))))
            (multiple-value-bind (accepted accept-trace)
                (ailh-agent-runtime:handoff-accept
                 run-manager transfer
                 :security-pipeline pipeline
                 :principal security-principal)
              (is (eq transfer accepted))
              (is (getf accept-trace :allowed-p))
              (is (not (null
                        (ailh-agent-protocol:handoff-transfer-child-run-id
                         transfer)))))
            (is (= 2 (ailh-security:security-audit-log-length audit-log)))
            (is (getf (ailh-security:security-audit-log-verify audit-log) :ok)))
          ;; Cross-tenant handoff fails closed unless explicitly authorized.
          (let ((cross-default
                  (ailh-agent-protocol:make-handoff-transfer
                   :id "handoff-b3-cross-default" :type :delegate
                   :parent-run-id parent-id
                   :definition-id :child-agent :depth 1
                   :metadata (list :tenant-id "tenant-a"
                                   :resource-tenant-id "tenant-b"))))
            (signals ailh-agent-protocol:handoff-acceptance-denied
              (ailh-agent-runtime:handoff-validate
               run-manager cross-default
               :security-pipeline pipeline
               :principal security-principal)))
          (ailh-identity:register-identity-security-policy
           manager service :replace t :priority 90
           :enforce-trust-for-sensitive-actions-p nil
           :cross-tenant-policy
           (list :source-tenant "tenant-a"
                 :target-tenant "tenant-b"
                 :allowed-resources :all
                 :allowed-actions '(:agent-handoff)))
          (let ((cross-allowed
                  (ailh-agent-protocol:make-handoff-transfer
                   :id "handoff-b3-cross-allowed" :type :delegate
                   :parent-run-id parent-id
                   :definition-id :child-agent :depth 1
                   :metadata (list :tenant-id "tenant-a"
                                   :resource-tenant-id "tenant-b"
                                   :allow-cross-tenant-p t))))
            (multiple-value-bind (validated trace)
                (ailh-agent-runtime:handoff-validate
                 run-manager cross-allowed
                 :security-pipeline pipeline
                 :principal security-principal)
              (is (eq cross-allowed validated))
              (is (getf trace :allowed-p))))
          ;; Revocation between validation and acceptance fails closed.
          (let ((revoked-transfer
                  (ailh-agent-protocol:make-handoff-transfer
                   :id "handoff-b3-revoked" :type :delegate
                   :parent-run-id parent-id
                   :definition-id :child-agent :depth 1
                   :metadata (list :tenant-id "tenant-a"))))
            (ailh-agent-runtime:handoff-validate
             run-manager revoked-transfer
             :security-pipeline pipeline
             :principal security-principal)
            (ailh-identity:disable-principal service "agent:alice"
                                             :reason "handoff-revoked")
            (signals ailh-agent-protocol:handoff-acceptance-denied
              (ailh-agent-runtime:handoff-accept
               run-manager revoked-transfer
               :security-pipeline pipeline
               :principal security-principal))))))))

(test identity-b3-credential-reference-and-audit-redaction
  (let* ((audit-log (ailh-security:make-security-audit-log))
         (events '())
         (manager (ailh-security:make-security-manager
                   :policies (list (id-test-allow-policy))))
         (pipeline (ailh-security:make-security-decision-pipeline
                    :security-manager manager
                    :approval-policy :never
                    :audit-sink (ailh-security:security-audit-log-sink audit-log)))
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
      (let ((provider
              (ailh-identity:make-function-authentication-provider
               :id :b3-provider
               :credential-types '(:api-key)
               :authenticate (lambda (credential context)
                               (declare (ignore credential context))
                               (list :authenticated-p t
                                     :identity-id "agent:alice"
                                     :tenant-id "tenant-a"
                                     :expires-at 9999999999))
               :rotate (lambda (credential new-reference)
                         (declare (ignore credential))
                         new-reference)
               :revoke (lambda (credential reason)
                         (declare (ignore credential reason))
                         t))))
        (ailh-identity:register-authentication-provider service provider)
        (let ((credential
                (ailh-identity:create-credential
                 service :id "cred-b3-audit" :identity-id "agent:alice"
                 :credential-type :api-key :issuer :test-issuer
                 :reference "vault://b3/secret-locator"
                 :provider-id :b3-provider)))
          (is (not (search "vault://b3/secret-locator"
                           (format nil "~S"
                                   (ailh-identity:credential-data credential)))))
          (let* ((result
                   (ailh-identity:authorize-identity-request
                    service principal :tool-call :resource "tool:echo"
                    :metadata (list :credential-reference
                                    "vault://b3/secret-locator"
                                    :api-key "api-secret-b3"
                                    :token "token-secret-b3")))
                 (data (ailh-security:security-decision-result-data result))
                 (trace (ailh-security:security-decision-result-trace-data result))
                 (records (ailh-security:security-audit-log-records audit-log))
                 (metadata (getf (getf (getf (first records) :request)
                                       :metadata)
                                 :api-key)))
            (is (ailh-security:security-decision-result-allowed-p result))
            (is (equal "[REDACTED]" metadata))
            (is (not (search "vault://b3/secret-locator"
                             (format nil "~S" (list data trace records)))))
            (is (not (search "api-secret-b3"
                             (format nil "~S" (list data trace records)))))
            (is (not (search "token-secret-b3"
                             (format nil "~S" (list data trace records)))))
            (is (not (search "vault://b3/secret-locator"
                             (format nil "~S" events)))))
          (let ((epoch (ailh-identity:identity-service-revocation-epoch service)))
            (let ((rotated
                    (ailh-identity:rotate-identity-credential
                     service credential
                     :new-reference "vault://b3/rotated-locator")))
              (is (> (ailh-identity:identity-service-revocation-epoch service)
                     epoch))
              (let ((epoch-after-rotate
                      (ailh-identity:identity-service-revocation-epoch service)))
                (ailh-identity:revoke-identity-credential
                 service rotated :reason "kill-switch")
                (is (> (ailh-identity:identity-service-revocation-epoch service)
                       epoch-after-rotate))
                (is (not (ailh-identity:credential-active-p rotated)))))))))))

(test identity-b3-authorization-trace-and-append-only-audit
  (let* ((audit-log (ailh-security:make-security-audit-log))
         (manager (ailh-security:make-security-manager
                   :policies (list (id-test-allow-policy))))
         (pipeline (ailh-security:make-security-decision-pipeline
                    :security-manager manager
                    :approval-policy :never
                    :audit-sink (ailh-security:security-audit-log-sink audit-log)))
         (service (id-test-service :security-manager manager
                                   :security-pipeline pipeline)))
    (multiple-value-bind (tenant context identity principal)
        (id-test-tenant-setup service)
      (declare (ignore tenant context identity))
      (ailh-identity:register-identity-security-policy
       manager service :replace t :priority 90
       :enforce-trust-for-sensitive-actions-p nil)
      (let* ((request
               (ailh-identity:validated-security-request
                service principal :tool-call :resource "tool:echo"
                :metadata (list :correlation-id "corr-b3")))
             (result
               (ailh-identity:authorize-identity-request
                service principal :tool-call :resource "tool:echo"
                :metadata (list :correlation-id "corr-b3")))
             (trace (ailh-identity:identity-authorization-trace-data
                     service request :decision-result result)))
        (is (ailh-security:security-decision-result-allowed-p result))
        (is (not (null (getf trace :trace-id))))
        (is (not (null (getf trace :identity-trace-id))))
        (is (= (getf trace :revocation-epoch)
               (ailh-identity:identity-service-revocation-epoch service)))
        (is (equal "agent:alice" (getf trace :principal-id)))
        (is (equal "tenant-a" (getf trace :tenant-id)))
        (is (member :identity-resolution (getf trace :stages)))
        (is (member :authorization (getf trace :stages)))
        (is (getf (getf trace :security) :allowed-p))
        (is (equal "tool:echo"
                   (getf (getf (getf trace :security) :audit) :resource-id)))
        (is (= 1 (ailh-security:security-audit-log-length audit-log)))
        (is (getf (ailh-security:security-audit-log-verify audit-log) :ok))
        (is (equal :allowed
                   (getf (first (ailh-security:security-audit-log-records
                                 audit-log))
                         :outcome)))))))
