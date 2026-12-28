(defpackage #:ailh-security
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+ailisp-harness-version+
                #:context
                #:context-resolve-service
                #:context-install-service
                #:plugin
                #:plugin-id
                #:plugin-config-spec
                #:plugin-initialize
                #:plugin-activate
                #:plugin-stop
                #:plugin-unload
                #:plugin-health
                #:make-config-spec
                #:plugin-config-value
                #:plugin-register-resource
                #:plugin-provide-service
                #:diagnostics-emit
                #:current-kernel
                #:kernel-service-registry
                #:kernel-event-bus
                #:service-registry-resolve
                #:event-bus
                #:dispatch-event
                #:make-runtime-event
                #:runtime-event-data
                #:event-context
                #:event-context-value)
  (:import-from #:ailh-platform
                #:make-lock
                #:with-lock
                #:platform-universal-time
                #:call-with-platform-timeout
                #:platform-timeout)
  (:import-from #:ailh-persistence
                #:current-persistence-codec-registry
                #:register-persistence-event-codec
                #:register-persistence-snapshot-codec
                #:persistence-digest
                #:make-memory-state-repository
                #:state-repository
                #:repository-save
                #:repository-list
                #:repository-exists-p
                #:make-persistent-record
                #:persistent-record-payload
                #:persistent-record-kind
                #:persistence-service
                #:persistence-service-state-repository)
  (:import-from #:ailh-definition-registry
                #:+definition-default-version+
                #:definition-descriptor-of
                #:make-definition-descriptor)
  (:import-from #:ailh-event-catalog
                #:current-event-catalog
                #:register-event-type)
  (:documentation "Provider-neutral security protocol for authorization, capability lifecycle, governance/approval hooks, and correlated audit records.

RFC-0023 extension seam: identity, tenant, authentication, delegation-chain, and
trust layers are expected to resolve validated subjects and supply
SECURITY-PRINCIPAL/SECURITY-REQUEST/CAPABILITY inputs (or constrained policy
inputs) without becoming dependencies of AILH-SECURITY. RFC-0024 governance,
risk, oversight, policy-lifecycle, and emergency-control layers stay separate
from authorization and attach through ordered SECURITY-GOVERNANCE-HOOK,
SECURITY-APPROVAL-HOOK, and audit-sink seams after policy evaluation.
Authorization decides permission; governance may only deny, require approval,
or narrow constraints. Execution adapters and backends consume the final
decision and constraints, never policy or identity logic.")
  (:export
   ;; Conditions
   #:security-error
   #:security-manager-missing
   #:security-error-reason
   #:invalid-security-request
   #:invalid-security-request-reason
   #:invalid-security-policy
   #:invalid-security-policy-reason
   #:invalid-policy-decision
   #:invalid-policy-decision-reason
   #:invalid-security-approval-hook
   #:invalid-security-approval-hook-reason
   #:invalid-security-pipeline
   #:invalid-security-pipeline-reason
   #:capability-error
   #:capability-error-capability-id
   #:capability-error-reason
   #:capability-invalid
   #:capability-denied
   #:capability-expired
   #:capability-expired-expires-at
   #:capability-expired-now
   #:capability-revoked
   #:capability-revoked-revocation-reason
   #:capability-revoked-revoked-at
   #:capability-revoked-ancestor-id
   #:capability-delegation-denied
   #:capability-delegation-denied-decision
   ;; Principal and request
   #:security-principal
   #:make-security-principal
   #:security-principal-id
   #:security-principal-kind
   #:security-principal-attributes
   #:security-request
   #:make-security-request
   #:security-request-principal
   #:security-request-action
   #:security-request-resource
   #:security-request-context
   #:security-request-tool-id
   #:security-request-permission
   #:security-request-sandbox-policy
   #:security-request-risk-level
   #:security-request-requires-approval-p
   #:security-request-metadata
   #:security-request-data
   ;; Policy decisions
   #:policy-decision
   #:make-policy-decision
   #:policy-decision-decision
   #:policy-decision-reason
   #:policy-decision-matched-rules
   #:policy-decision-obligations
   #:policy-decision-approval-required-p
   #:policy-decision-audit-level
   #:policy-decision-allowed-p
   #:policy-decision-denied-p
   #:policy-decision-indeterminate-p
   #:policy-decision-constraint
   #:policy-decision-data
   #:policy-decision-explanation
   ;; Policies and manager
   #:security-policy
   #:make-security-policy
   #:security-policy-id
   #:security-policy-name
   #:security-policy-priority
   #:security-policy-enabled-p
   #:apply-security-policy
   #:security-manager
   #:make-security-manager
   #:security-manager-name
   #:security-manager-policies
   #:+security-policy-event-type+
   #:+security-approval-event-type+
   #:register-policy
   #:remove-policy
   #:find-policy
   #:evaluate-policy
   #:combine-policy-decisions
   #:explain-policy-decision
   #:default-security-manager
   #:security-manager-with-policies
   ;; Capability lifecycle
   #:capability
   #:make-capability
   #:capability-id
   #:capability-issuer
   #:capability-subject
   #:capability-resource
   #:capability-actions
   #:capability-constraints
   #:capability-audience
   #:capability-issued-at
   #:capability-expires-at
   #:capability-delegation-policy
   #:capability-parent-id
   #:capability-revocation-id
   #:capability-revoked-p
   #:capability-revoked-at
   #:capability-revocation-reason
   #:capability-revocation-policy
   #:capability-metadata
   #:capability-constraint
   #:capability-data
   #:capability-active-p
   #:register-capability
   #:issue-capability
   #:find-capability
   #:list-capabilities
   #:revoke-capability
   #:delegate-capability
   #:validate-capability
   #:effective-capabilities
   #:register-capability-revocation-listener
   #:unregister-capability-revocation-listener
   ;; Approval and governance hooks
   #:security-approval-request
   #:make-security-approval-request
   #:security-approval-request-request
   #:security-approval-request-decision
   #:security-approval-request-context
   #:security-approval-request-metadata
   #:security-approval-request-correlation-id
   #:security-approval-hook
   #:request-security-approval
   #:function-security-approval-hook
   #:make-function-security-approval-hook
   #:normalize-security-approval-hook
   #:security-governance-hook
   #:security-governance-hook-id
   #:apply-security-governance-hook
   #:function-security-governance-hook
   #:make-function-security-governance-hook
   #:normalize-security-governance-hooks
   ;; Unified decision/approval pipeline and audit records
   #:security-audit-record
   #:security-audit-record-correlation-id
   #:security-audit-record-outcome
   #:security-audit-record-data
   #:security-audit-record-trace-data
   #:security-decision-result-trace-data
   #:security-decision-result
   #:security-decision-result-request
   #:security-decision-result-initial-decision
   #:security-decision-result-decision
   #:security-decision-result-governance-results
   #:security-decision-result-approval-required-p
   #:security-decision-result-approval-resolved-p
   #:security-decision-result-approval-approved-p
   #:security-decision-result-approval-reason
   #:security-decision-result-approval-requested-p
   #:security-decision-result-approval-timed-out-p
   #:security-decision-result-correlation-id
   #:security-decision-result-audit-record
   #:security-decision-result-constraints
   #:security-decision-result-constraint
   #:security-decision-result-allowed-p
   #:security-decision-result-denied-p
   #:security-decision-result-data
   #:security-decision-pipeline
   #:make-security-decision-pipeline
   #:security-decision-pipeline-security-manager
   #:security-decision-pipeline-approval-hook
   #:security-decision-pipeline-approval-policy
   #:security-decision-pipeline-approval-timeout
   #:security-decision-pipeline-governance-hooks
   #:security-decision-pipeline-audit-sink
   #:authorize-security-request
   #:security-pipeline-service
   #:make-security-pipeline-service
   #:security-pipeline-service-security-manager
   #:security-pipeline-service-event-bus
   #:security-pipeline-service-audit-sink
   #:security-pipeline-service-approval-hook
   #:security-pipeline-service-approval-policy
   #:security-pipeline-service-approval-timeout
   #:security-pipeline-service-governance-hooks
   #:security-pipeline-service-make-pipeline
   #:security-pipeline-service-for-manager
   #:security-pipeline-service-for-context
   #:security-decision-pipeline-for-context
   ;; Context injection
   #:install-security-manager
   #:context-security-manager
   #:install-default-security-manager
   ;; Core plugin, audit service, and protected security service contracts
   #:+security-manager-service-contract-version+
   #:+security-policy-service-contract-version+
   #:+approval-service-contract-version+
   #:+capability-service-contract-version+
   #:+security-audit-service-contract-version+
   #:+security-pipeline-service-contract-version+
   #:security-audit-service
   #:make-security-audit-service
   #:security-audit-service-max-records
   #:security-audit-service-record
   #:security-audit-service-sink
   #:security-audit-service-records
   #:security-audit-service-count
   #:security-audit-service-clear
   #:security-audit-service-report
   ;; Append-only security audit log over persistence protocols
   #:+security-audit-log-genesis-hash+
   #:security-audit-log
   #:make-security-audit-log
   #:security-audit-log-repository
   #:security-audit-log-append
   #:security-audit-log-entries
   #:security-audit-log-records
   #:security-audit-log-length
   #:security-audit-log-head-hash
   #:security-audit-log-verify
   #:security-audit-log-sink
   ;; Authorization/capability/policy event types
   #:+security-authorization-event-types+
   #:+security-capability-event-types+
   #:+security-policy-lifecycle-event-types+
   #:+security-event-types+
   #:security-core-plugin
   #:make-security-core-plugin
   ;; Persistence codecs
   #:register-security-persistence-codecs))
