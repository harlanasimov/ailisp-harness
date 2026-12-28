(defpackage #:ailh-execution-core
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+ailisp-harness-version+
                #:context
                #:context-resolve-service
                #:context-install-service
                #:context-service-registry
                #:unknown-service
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
                #:kernel-effect-pipeline
                #:service-registry-resolve
                #:plugin-resolve-service
                #:with-cleanup-errors-ignored
                #:with-best-effort-value
                #:+effect-type-execution-submit+
                #:make-execution-submit-effect
                #:effect
                #:effect-id
                #:effect-type
                #:effect-payload
                #:effect-context
                #:effect-scope
                #:effect-metadata
                #:effect-deadline
                #:effect-cancellation-token
                #:effect-handler
                #:effect-handler-execute
                #:effect-pipeline
                #:effect-pipeline-register-handler
                #:effect-pipeline-unregister-handler
                #:effect-result-status
                #:effect-result-value
                #:effect-result-condition
                #:submit-effect
                #:current-effect-cancellation-token
                #:make-runtime-event
                #:dispatch-event
                #:event-bus)
  (:import-from #:ailh-event-catalog
                #:current-event-catalog
                #:register-event-type
                #:find-event-descriptor)
  (:import-from #:ailh-platform
                #:make-lock
                #:with-lock
                #:platform-universal-time
                #:platform-monotonic-seconds
                #:platform-sleep
                #:make-cancellation-token
                #:cancellation-token-cancelled-p
                #:cancellation-token-reason
                #:cancellation-token-register-callback
                #:cancel-cancellation-token
                #:make-platform-deadline
                #:deadline-expired-p
                #:deadline-remaining
                #:call-with-platform-timeout
                #:platform-timeout
                #:platform-timeout-seconds
                #:platform-cancelled
                #:platform-cancelled-reason
                #:spawn-thread
                #:join-thread
                #:platform-threading-supported-p
                #:host-program-supported-p
                #:run-host-program
                #:host-process-alive-p
                #:host-process-exit-code
                #:host-process-kill
                #:host-process-close
                #:host-process-pid
                #:platform-process-kill
                #:current-platform
                #:utf8-octets-to-string)
  (:import-from #:ailh-security
                #:capability
                #:policy-decision
                #:security-manager
                #:capability-id
                #:capability-data
                #:register-capability-revocation-listener
                #:unregister-capability-revocation-listener
                #:make-security-request
                #:security-principal-id
                #:policy-decision-allowed-p
                #:policy-decision-reason
                #:policy-decision-data
                #:policy-decision-constraint
                #:security-manager-missing
                #:context-security-manager
                #:normalize-security-approval-hook
                #:normalize-security-governance-hooks
                #:security-pipeline-service
                #:security-pipeline-service-security-manager
                #:security-decision-pipeline-for-context
                #:authorize-security-request
                #:security-decision-result-decision
                #:security-decision-result-correlation-id
                #:security-decision-result-audit-record
                #:security-audit-record-data
                #:security-manager-name)
  (:documentation "Unified execution backend protocol, profiles, requests, results, execution service, and fail-closed authorization enforcement.

RFC-0023/RFC-0024 extension boundary: identity, tenant, authorization, trust,
governance, and human-oversight policy belong to the security protocol and
future owner modules. Execution backends and the service consume the final
POLICY-DECISION, constraints, profile/isolation plan, and cancellation signals;
they must not resolve identity or evaluate authorization/trust/governance policy.")
  (:export
   ;; Conditions
   #:execution-core-error #:execution-core-error-reason #:invalid-execution-request
   #:invalid-execution-request-reason #:invalid-execution-profile #:invalid-execution-profile-reason
   #:invalid-execution-backend #:invalid-execution-backend-reason #:invalid-execution-state-transition
   #:invalid-execution-state-transition-session-id #:invalid-execution-state-transition-current-state #:invalid-execution-state-transition-new-state
   #:invalid-execution-state-transition-reason #:execution-cancelled #:execution-cancelled-execution-id
   #:execution-cancelled-reason #:execution-timeout #:execution-timeout-execution-id
   #:execution-timeout-timeout #:execution-timeout-reason #:execution-indeterminate
   #:execution-indeterminate-execution-id #:execution-indeterminate-reason #:unknown-execution
   #:unknown-execution-id #:unknown-execution-reason #:execution-backend-unavailable
   #:execution-backend-unavailable-backend-id #:execution-backend-unavailable-reason #:unsupported-execution-operation
   #:unsupported-execution-operation-operation #:unsupported-execution-operation-backend-id #:execution-security-denied
   #:execution-security-denied-decision #:execution-security-denied-reason #:execution-budget-exceeded
   #:execution-budget-exceeded-backend-id #:execution-budget-exceeded-resource #:execution-budget-exceeded-limit
   #:execution-budget-exceeded-used #:execution-budget-exceeded-requested #:execution-budget-exceeded-reason
   #:resource-limit-exceeded #:resource-limit-exceeded-backend-id #:resource-limit-exceeded-resource
   #:resource-limit-exceeded-limit #:resource-limit-exceeded-used #:resource-limit-exceeded-reason
   #:invalid-execution-usage #:invalid-execution-usage-reason #:execution-profile-denied
   #:execution-profile-denied-profile-id #:execution-profile-denied-operation #:execution-profile-denied-reason
   ;; Profiles
   #:execution-profile #:make-execution-profile #:execution-profile-id
   #:execution-profile-name #:execution-profile-version #:execution-profile-isolation-level
   #:execution-profile-allowed-operations #:execution-profile-filesystem-policy #:execution-profile-network-policy
   #:execution-profile-process-policy #:execution-profile-resource-limits #:execution-profile-secret-policy
   #:execution-profile-audit-policy #:execution-profile-allows-operation-p #:execution-profile-data
   #:make-default-execution-profile #:make-trusted-internal-execution-profile #:make-restricted-shell-execution-profile
   #:make-browser-sandbox-execution-profile
   ;; Requests and results
   #:execution-request #:make-execution-request #:execution-request-id
   #:execution-request-operation #:execution-request-backend-id #:execution-request-profile
   #:execution-request-parameters #:execution-request-context #:execution-request-tool-id
   #:execution-request-tool-call-id #:execution-request-principal #:execution-request-agent-id
   #:execution-request-task-id #:execution-request-run-id #:execution-request-profile-id
   #:execution-request-input #:execution-request-deadline #:execution-request-idempotency-key
   #:execution-request-capability-token #:execution-request-timeout #:execution-request-resource-limits
   #:execution-request-cancellation-token #:execution-request-metadata #:execution-request-security-decision
   #:execution-request-isolation-session #:execution-request-with-isolation-session #:execution-request-data
   #:execution-session #:make-execution-session #:execution-session-id
   #:execution-session-backend-id #:execution-session-request-id #:execution-session-state
   #:execution-session-isolation-session-id #:execution-session-process-reference #:execution-session-started-at
   #:execution-session-ended-at #:execution-session-resource-usage #:execution-session-profile-id
   #:execution-session-profile-version #:execution-session-metadata #:execution-session-data
   #:execution-session-terminal-p #:+execution-session-states+ #:+execution-terminal-states+
   #:execution-state-transition-allowed-p #:transition-execution-state #:execution-result
   #:make-execution-result #:coerce-execution-result #:execution-result-execution-id
   #:execution-result-backend-id #:execution-result-status #:execution-result-exit-code
   #:execution-result-stdout #:execution-result-stderr #:execution-result-stdout-truncated-p
   #:execution-result-stderr-truncated-p #:execution-result-value #:execution-result-condition
   #:execution-result-started-at #:execution-result-completed-at #:execution-result-ended-at
   #:execution-result-duration #:execution-result-stdout-reference #:execution-result-stderr-reference
   #:execution-result-artifact-references #:execution-result-error-code #:execution-result-error-message
   #:execution-result-resource-usage #:execution-result-metadata #:execution-result-success-p
   #:execution-result-data #:copy-execution-result
   ;; Backend protocol
   #:execution-backend #:execution-backend-id #:execution-backend-name
   #:execution-backend-capabilities #:execution-backend-status #:execution-backend-configuration
   #:execution-backend-initialized-p #:backend-available-p #:backend-supports-operation-p
   #:initialize-backend #:start-backend #:stop-backend
   #:dispose-backend #:ensure-backend-started #:backend-health
   #:backend-capability-descriptor #:execute #:cancel-execution
   #:execution-status #:terminate-execution #:collect-execution-output
   #:cleanup-execution #:execution-backend-initialize #:execution-backend-start
   #:execution-backend-stop #:execution-backend-dispose #:execution-backend-health
   #:execution-backend-execute #:execution-backend-cancel #:execution-backend-terminate
   #:execution-backend-collect-output #:execution-backend-cleanup #:execution-backend-registry
   #:make-execution-backend-registry #:execution-backend-registry-register #:execution-backend-registry-unregister
   #:execution-backend-registry-find #:execution-backend-registry-backends #:execution-backend-registry-health
   #:execution-backend-registry-data #:function-execution-backend #:make-function-execution-backend
   #:function-execution-backend-operations
   ;; Service/router
   #:execution-service #:make-execution-service #:execution-service-name
   #:execution-service-default-profile #:execution-service-security-manager #:execution-service-security-pipeline
   #:execution-service-usage-ledger #:execution-service-approval-hook #:execution-service-approval-policy
   #:execution-service-approval-timeout #:execution-service-governance-hooks #:execution-service-audit-sink
   #:execution-service-closed-p #:execution-service-backend-registry #:execution-service-profiles
   #:execution-service-register-profile #:execution-service-unregister-profile #:execution-service-find-profile
   #:execution-service-event-bus #:execution-service-effect-pipeline #:execution-service-isolation-provider
   #:execution-service-idempotency-max-records #:execution-service-sessions #:execution-service-session
   #:execution-service-register-backend #:execution-service-unregister-backend #:execution-service-find-backend
   #:execution-service-backends #:select-execution-backend #:execution-service-submit
   #:execution-service-cancel #:execution-service-status #:execution-service-terminate
   #:execution-service-collect-output #:execution-service-cleanup #:execution-service-health
   #:execution-submit #:execution-submit-request #:execute-with-service
   #:evaluate-execution-security #:execution-service-enforce-resource-limits #:execution-usage-ledger
   #:make-execution-usage-ledger #:execution-usage-ledger-limits #:execution-usage-ledger-default-limits
   #:execution-usage-ledger-max-records #:execution-usage-ledger-backend-usage #:execution-usage-ledger-principal-usage
   #:execution-usage-ledger-agent-usage #:execution-usage-ledger-remaining #:execution-usage-ledger-exhausted-p
   #:execution-usage-ledger-check #:execution-usage-ledger-reserve #:execution-usage-ledger-record
   #:execution-usage-ledger-records #:execution-usage-ledger-snapshot #:execution-usage-ledger-data
   #:execution-usage-ledger-from-data #:execution-usage-ledger-reset #:execution-result-usage
   #:normalize-execution-usage #:+execution-usage-resources+ #:execution-reservation
   #:execution-reservation-id #:execution-reservation-backend-id #:execution-reservation-usage
   #:execution-reservation-active-p #:execution-usage-ledger-commit #:execution-usage-ledger-release
   #:execution-usage-ledger-reserved-usage #:execution-usage-ledger-reservations #:execution-service-active-executions
   #:execution-service-cancel-capability #:close-execution-service
   ;; Isolation and quota planning
   #:+execution-isolation-levels+ #:execution-isolation-level-rank #:execution-isolation-level-at-least-p
   #:execution-resource-limit-key #:execution-effective-resource-limits #:execution-enforce-resource-limits
   #:execution-isolation-plan #:make-execution-isolation-plan #:execution-isolation-plan-backend-id
   #:execution-isolation-plan-profile-id #:execution-isolation-plan-required-isolation-level #:execution-isolation-plan-isolation-level
   #:execution-isolation-plan-limits #:execution-isolation-plan-backend-enforced-limits #:execution-isolation-plan-service-enforced-limits
   #:execution-isolation-plan-enforced-resources #:execution-isolation-plan-isolation #:execution-isolation-plan-data
   #:backend-declared-isolation-level #:backend-declared-resource-enforcement #:backend-enforces-resource-p
   #:backend-isolation-descriptor #:backend-supports-isolation-level-p #:prepare-execution-isolation
   #:execution-required-isolation-level #:validate-execution-isolation #:execution-request-isolation-plan
   #:execution-request-with-isolation-plan #:execution-isolation-unsupported #:execution-isolation-unsupported-backend-id
   #:execution-isolation-unsupported-required-level #:execution-isolation-unsupported-backend-level #:execution-isolation-unsupported-reason
   #:execution-isolation-unverified #:execution-isolation-unverified-provider-id #:isolation-profile
   #:make-isolation-profile #:isolation-profile-profile-id #:isolation-profile-level
   #:isolation-profile-trust-level #:isolation-profile-tenant-id #:isolation-profile-filesystem-policy
   #:isolation-profile-process-policy #:isolation-profile-network-policy #:isolation-profile-resource-limits
   #:isolation-profile-secret-policy #:isolation-profile-audit-policy #:isolation-profile-version
   #:isolation-session #:make-isolation-session #:isolation-session-id
   #:isolation-session-provider-id #:isolation-session-level #:isolation-session-profile-id
   #:isolation-session-state #:isolation-session-boundary-reference #:isolation-session-scope-id
   #:isolation-session-health #:isolation-session-data #:isolation-session-released-p
   #:isolation-provider #:isolation-provider-id #:isolation-provider-capabilities
   #:isolation-provider-check-profile #:isolation-provider-prepare #:isolation-provider-enforce
   #:isolation-provider-verify #:isolation-provider-release #:isolation-provider-health
   #:local-isolation-provider #:make-local-isolation-provider #:execution-profile-to-isolation-profile
   #:execution-quota-unsupported #:execution-quota-unsupported-backend-id #:execution-quota-unsupported-resources
   #:execution-quota-unsupported-reason #:make-container-sandbox-execution-profile #:make-remote-worker-execution-profile
   #:copy-execution-request
   ;; Container backend boundary
   #:+container-enforced-resources+ #:+container-safe-capabilities+ #:container-profile
   #:make-container-profile #:container-profile-id #:container-profile-image
   #:container-profile-image-digest #:container-profile-user #:container-profile-read-only-root-p
   #:container-profile-filesystem-mounts #:container-profile-network-mode #:container-profile-cpu-limit
   #:container-profile-memory-limit #:container-profile-pid-limit #:container-profile-file-descriptor-limit
   #:container-profile-disk-limit #:container-profile-capabilities #:container-profile-seccomp-profile
   #:container-profile-apparmor-profile #:container-profile-environment-policy #:container-profile-timeout
   #:container-profile-privileged-p #:container-profile-runtime #:container-profile-metadata
   #:copy-container-profile #:container-profile-data #:validate-container-profile
   #:container-driver #:container-driver-id #:container-driver-runtime
   #:container-driver-available-p #:container-driver-create #:container-driver-start
   #:container-driver-wait #:container-driver-status #:container-driver-stop
   #:container-driver-remove #:function-container-driver #:make-function-container-driver
   #:make-unavailable-container-driver #:container-execution-backend #:make-container-execution-backend
   #:container-execution-backend-driver #:container-execution-backend-profile #:container-execution-backend-registry-allowlist
   #:container-execution-backend-runtime-allowlist #:container-execution-backend-active-containers #:invalid-container-profile
   #:invalid-container-profile-reason #:container-security-violation #:container-security-violation-profile-id
   #:container-security-violation-reason #:container-runtime-error #:container-runtime-error-runtime
   #:container-runtime-error-reason
   ;; Remote worker backend boundary
   #:+remote-execution-protocol-version+ #:+remote-enforced-resources+ #:+remote-message-types+
   #:remote-worker #:make-remote-worker #:remote-worker-id
   #:remote-worker-certificate-fingerprint #:remote-worker-runtime-id #:remote-worker-operations
   #:remote-worker-supported-profiles #:remote-worker-resource-capacity #:remote-worker-software-version
   #:remote-worker-health-status #:remote-worker-authenticated-p #:remote-worker-endpoint
   #:remote-worker-metadata #:worker-health #:worker-capabilities
   #:worker-supports-operation-p #:worker-supports-profile-p #:worker-has-capacity-p
   #:worker-registry #:make-worker-registry #:register-worker
   #:unregister-worker #:find-remote-worker #:list-remote-workers
   #:discover-workers #:remote-execution-message #:make-remote-execution-message
   #:remote-message-data #:remote-message-type #:remote-message-protocol-version
   #:remote-message-worker-id #:remote-message-execution-id #:remote-message-request-id
   #:remote-message-correlation-id #:remote-message-sequence #:remote-message-timestamp
   #:remote-message-auth-context #:remote-message-payload #:remote-auth-context
   #:validate-remote-execution-message #:remote-execution-payload-digest #:remote-execution-channel
   #:remote-channel-id #:remote-channel-available-p #:remote-channel-submit
   #:remote-channel-status #:remote-channel-cancel #:remote-channel-terminate
   #:function-remote-channel #:make-function-remote-channel #:remote-worker-execution-backend
   #:make-remote-worker-execution-backend #:remote-execution-backend-registry #:remote-execution-backend-channel
   #:remote-execution-backend-max-timestamp-skew #:remote-backend-active-executions #:invalid-remote-worker
   #:invalid-remote-worker-reason #:remote-worker-untrusted #:remote-worker-untrusted-worker-id
   #:remote-worker-untrusted-reason #:remote-worker-unavailable #:remote-worker-unavailable-worker-id
   #:remote-worker-unavailable-reason #:remote-protocol-error #:remote-protocol-error-worker-id
   #:remote-protocol-error-execution-id #:remote-protocol-error-reason
   ;; Execution context and process boundary protocol
   #:execution-context-context #:execution-context-scope #:execution-context-timeout
   #:execution-context-cancellation-token #:execution-context-agent #:execution-context-definition
   #:execution-context-permission #:execution-context-sandbox-policy #:execution-context-sandbox-backend
   #:execution-context-security-manager #:execution-context-security-decision #:execution-context-execution-service
   #:execution-context-principal #:execution-context-capability-token #:execution-context-tool-id
   #:execution-context-cancellation-requested-p #:execution-context-prepare-process #:execution-context-run-process
   #:execution-context-resolve-path #:execution-context-write-file #:execution-execute-prepared-process
   #:execution-process-result #:make-execution-process-result #:execution-process-result-exit-code
   #:execution-process-result-stdout #:execution-process-result-stderr #:execution-process-result-stdout-truncated-p
   #:execution-process-result-stderr-truncated-p #:execution-run-process #:execution-process-kill-tree
   ;; Events
   #:+execution-event-types+ #:+isolation-event-types+ #:register-execution-event-contracts
   ;; Execution submit Effect boundary
   #:+effect-type-execution-submit+ #:make-execution-submit-effect #:execution-submit-effect-handler
   #:install-execution-submit-effect-handler #:install-execution-effect-handlers #:submit-execution-effect
   ;; Advanced execution adapter port
   #:advanced-execution-error #:advanced-terminal-error #:advanced-code-execution-error
   #:advanced-browser-adapter-error #:advanced-computer-use-adapter-error #:advanced-worktree-error
   #:advanced-terminal-shell #:advanced-code-executables #:advanced-worktree-git-executable
   #:advanced-workspace-for #:advanced-terminal-open #:advanced-terminal-send
   #:advanced-terminal-read #:advanced-terminal-close #:advanced-terminal-list
   #:advanced-run-code #:advanced-browser-action #:advanced-computer-action
   #:advanced-worktree-create #:advanced-worktree-enter #:advanced-worktree-exit
   #:advanced-worktree-list #:advanced-worktree-active #:advanced-worktree-remove
   ;; Context injection
   #:install-execution-service #:context-execution-service
   ;; Core execution plugins and service contracts
   #:+execution-service-contract-version+ #:+execution-backend-registry-service-contract-version+ #:+execution-usage-ledger-service-contract-version+
   #:execution-usage-ledger-core-plugin #:make-execution-usage-ledger-core-plugin #:execution-service-core-plugin
   #:make-execution-service-core-plugin))
