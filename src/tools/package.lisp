(defpackage #:ailh-tools
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:context-resolve-service
                #:context-service-registry
                #:service-registry-find
                #:service-registry-parent
                #:+ailisp-harness-version+
                #:context
                #:diagnostics-emit
                #:current-kernel
                #:current-plugin-id
                #:current-context
                #:current-fiber
                #:fiber-context
                #:make-context
                #:context-kernel
                #:context-disposed-p
                #:current-resource-owner
                #:make-scope-resource
                #:own-resource-in-current-owner
                #:kernel-service-registry
                #:kernel-effect-pipeline
                #:kernel-event-bus
                #:kernel-context
                #:effect
                #:effect-handler
                #:effect-pipeline
                #:effect-metadata
                #:effect-payload
                #:effect-type
                #:effect-side-effect
                #:make-tool-execution-effect
                #:make-effect-handler
                #:effect-handler-execute
                #:effect-pipeline-handler
                #:effect-pipeline-register-handler
                #:effect-pipeline-unregister-handler
                #:submit-effect
                #:effect-result-status
                #:effect-result-value
                #:effect-result-condition
                #:effect-result-succeeded-p
                #:effect-result-audit-record
                #:effect-handler-conflict
                #:service-registry-resolve
                #:plugin-resolve-service
                #:event-bus
                #:dispatch-event
                #:make-runtime-event
                #:runtime-event-data
                #:event-context
                #:event-context-value
                #:kernel-root-scope
                #:plugin
                #:plugin-id
                #:plugin-config-spec
                #:plugin-config-value
                #:plugin-initialize
                #:plugin-activate
                #:plugin-stop
                #:plugin-unload
                #:plugin-health
                #:plugin-provide-service
                #:plugin-register-resource
                #:make-config-spec
                #:scope
                #:scope-find
                #:scope-effective-entries
                #:scope-copy-view-entries
                #:scope-register
                #:scope-disposed-p
                #:plugin-contribution-validation-error)
  (:import-from #:ailh-event-catalog
                #:current-event-catalog
                #:register-event-type)
  (:import-from #:ailh-ir
                #:tool-error
                #:invalid-tool-definition
                #:tool-definition-invalid
                #:tool-call
                #:tool-call-id
                #:tool-call-name
                #:tool-call-arguments
                #:make-tool-parameter
                #:tool-parameter
                #:tool-parameter-name
                #:tool-parameter-type
                #:tool-parameter-description
                #:tool-parameter-required-p
                #:tool-parameter-default
                #:tool-parameter-default-supplied-p
                #:tool-definition
                #:make-tool-definition
                #:tool-definition-id
                #:tool-definition-description
                #:tool-definition-parameters
                #:tool-definition-output-type
                #:tool-definition-output-validator
                #:tool-definition-content-projector
                #:tool-definition-timeout
                #:tool-definition-host-mode
                #:tool-definition-concurrency-safety
                #:tool-definition-side-effect-p
                #:tool-definition-version
                #:tool-definition-name
                #:tool-definition-input-schema
                #:tool-definition-output-schema
                #:tool-definition-provider-id
                #:tool-definition-operation
                #:tool-definition-side-effect-class
                #:tool-definition-idempotency
                #:tool-definition-required-capabilities
                #:tool-definition-security-profile
                #:tool-definition-error-contract
                #:tool-definition-tags
                #:tool-definition-metadata)
  (:import-from #:ailh-security
                #:security-manager
                #:security-request
                #:policy-decision
                #:make-policy-decision
                #:security-manager-missing
                #:make-security-request
                #:policy-decision-allowed-p
                #:policy-decision-denied-p
                #:policy-decision-reason
                #:policy-decision-approval-required-p
                #:policy-decision-constraint
                #:security-approval-request-correlation-id
                #:security-approval-hook
                #:request-security-approval
                #:make-function-security-governance-hook
                #:security-pipeline-service
                #:security-pipeline-service-for-context
                #:security-pipeline-service-make-pipeline
                #:authorize-security-request
                #:security-decision-result-initial-decision
                #:security-decision-result-decision
                #:security-decision-result-governance-results
                #:security-decision-result-approval-required-p
                #:security-decision-result-approval-approved-p
                #:security-decision-result-approval-reason
                #:security-decision-result-correlation-id
                #:security-decision-result-denied-p
                #:context-security-manager
                #:security-manager-name)
  (:import-from #:ailh-execution-core
                #:execution-service
                #:make-execution-request
                #:make-execution-result
                #:make-execution-service
                #:make-default-execution-profile
                #:make-function-execution-backend
                #:execution-service-register-backend
                #:execute-with-service
                #:execution-request-id
                #:execution-request-parameters
                #:execution-result-exit-code
                #:execution-result-stdout
                #:execution-result-stderr
                #:execution-result-stdout-truncated-p
                #:execution-result-stderr-truncated-p
                #:execution-result-status
                #:execution-result-error-message
                #:execution-service-name
                #:execution-security-denied
                #:execution-security-denied-decision
                #:execution-security-denied-reason
                #:execution-context-context
                #:execution-context-scope
                #:execution-context-timeout
                #:execution-context-cancellation-token
                #:execution-context-agent
                #:execution-context-definition
                #:execution-context-permission
                #:execution-context-sandbox-policy
                #:execution-context-sandbox-backend
                #:execution-context-security-manager
                #:execution-context-security-decision
                #:execution-context-execution-service
                #:execution-context-principal
                #:execution-context-capability-token
                #:execution-context-tool-id
                #:execution-context-cancellation-requested-p
                #:execution-context-prepare-process
                #:execution-context-run-process
                #:execution-context-resolve-path
                #:execution-context-write-file
                #:execution-execute-prepared-process
                #:execution-process-result-exit-code
                #:execution-process-result-stdout
                #:execution-process-result-stderr
                #:execution-process-result-stdout-truncated-p
                #:execution-process-result-stderr-truncated-p)
  (:import-from #:ailh-platform
                #:cancellation-token
                #:cancellation-token-cancelled-p
                #:cancellation-token-reason
                #:platform-sleep
                #:platform-now
                #:platform-universal-time
                #:platform-monotonic-seconds
                #:platform-process-kill
                #:current-platform
                #:call-with-platform-timeout
                #:platform-timeout
                #:make-lock
                #:with-lock)
  (:import-from #:ailh-telemetry
                #:call-with-telemetry-span
                #:make-telemetry-metric
                #:record-telemetry-metric)
  (:documentation "Tool calls, tool definitions, definition registry, and executor.

Tool definitions are descriptive metadata registered in a TOOL-REGISTRY.
Execution is handled separately by a TOOL-EXECUTOR behind EXECUTE-TOOL-CALL,
allowing policy, approval, and sandbox layers to be added without changing
tool definitions.

Extension boundary: future RFC-0023 identity/tenant/authorization/trust and
RFC-0024 governance/oversight behavior plugs into AILH-SECURITY's
SECURITY-MANAGER/POLICY-DECISION, SECURITY-GOVERNANCE-HOOK,
SECURITY-APPROVAL-HOOK, and audit-sink pipeline; tool handlers, boundaries,
and execution adapters must not evaluate policy or identity locally.")
  (:export
    #:tool-definition-find-parameter #:validate-tool-arguments #:validate-tool-output
   #:project-tool-output #:tool-registry #:make-tool-registry #:tool-registry-register
   #:tool-registry-find #:tool-registry-remove #:tool-registry-definitions #:tool-registry-ids
   #:tool-registry-scope #:tool-registry-attach-scope #:find-tool #:register-tool
   #:unregister-tool #:list-tools #:bind-tool #:unbind-tool #:select-tool
   #:tool-registry-versions-for #:tool-registry-all-definitions #:tool-registry-list
   #:tool-definition-invalid #:tool-definition-invalid-reason #:tool-definition #:tool-parameter
   #:tool-definition-id #:tool-definition-name #:tool-definition-description
   #:tool-definition-version #:tool-definition-parameters #:tool-definition-input-schema
   #:tool-definition-output-schema #:tool-definition-output-type
   #:tool-definition-output-validator #:tool-definition-content-projector
   #:tool-definition-timeout #:tool-definition-host-mode #:tool-definition-concurrency-safety
   #:tool-parameter-name #:tool-parameter-type #:tool-parameter-description
   #:tool-parameter-required-p #:tool-parameter-default #:tool-parameter-default-supplied-p
   #:tool-definition-provider-id #:tool-definition-operation #:tool-definition-side-effect-p
   #:tool-definition-side-effect-class #:tool-definition-idempotency
   #:tool-definition-required-capabilities #:tool-definition-security-profile
   #:tool-definition-error-contract #:tool-definition-tags #:tool-definition-metadata
   #:+tool-provider-kinds+ #:+tool-provider-statuses+ #:tool-provider #:make-tool-provider
   #:tool-provider-id #:tool-provider-name #:tool-provider-version #:tool-provider-kind
   #:tool-provider-status #:tool-provider-capabilities #:tool-provider-tool-ids
   #:tool-provider-config #:tool-provider-metadata #:tool-provider-health-check
   #:tool-provider-executable-p #:tool-provider-security-profile
   #:tool-provider-supports-capability-p #:tool-provider-supports-all-capabilities-p
   #:tool-provider-health #:tool-provider-register #:tool-provider-bind #:tool-provider-select
   #:inspect-tool-provider #:check-tool-provider-health #:tool-provider-data
   #:tool-provider-from-data #:tool-binding #:make-tool-binding #:tool-binding-id
   #:tool-binding-tool-id #:tool-binding-provider-id #:tool-binding-tool-version
   #:tool-binding-priority #:tool-binding-enabled-p #:tool-binding-status #:tool-binding-config
   #:tool-binding-metadata #:tool-binding-data #:tool-binding-from-data #:tool-provider-registry
   #:make-tool-provider-registry #:register-tool-provider #:tool-provider-registry-remove
   #:find-tool-provider #:list-tool-providers #:register-tool-binding
   #:tool-provider-registry-bindings #:select-tool-provider #:tool-provider-failover-order
   #:normalize-tool-definition #:tool-discovery-request #:make-tool-discovery-request
   #:coerce-tool-discovery-request #:tool-discovery-request-query
   #:tool-discovery-request-capabilities #:tool-discovery-request-tool-ids
   #:tool-discovery-request-tags #:tool-discovery-request-provider-id
   #:tool-discovery-request-provider-kind #:tool-discovery-request-max-results
   #:tool-discovery-request-include-unavailable-p #:tool-discovery-request-policy
   #:tool-discovery-result #:tool-discovery-result-tool-id #:tool-discovery-result-definition
   #:tool-discovery-result-provider-id #:tool-discovery-result-provider
   #:tool-discovery-result-binding #:tool-discovery-result-score #:tool-discovery-result-reasons
   #:tool-discovery-result-available-p #:tool-discovery-result-required-capabilities
   #:tool-discovery-result-required-permissions #:tool-discovery-result-required-approval-p
   #:tool-discovery-result-metadata #:tool-discovery-result-plist #:rank-discovery-results
   #:discover-tools #:discover-providers #:check-tool-availability #:tool-executor-execute
   #:define-tool #:define-tool-provider #:define-discovery-policy #:tool-permission
   #:make-tool-permission #:tool-permission-tool-id #:tool-permission-filesystem-read-roots
   #:tool-permission-filesystem-write-roots #:tool-permission-process-executables
   #:tool-permission-process-working-directories #:tool-permission-risk-level
   #:tool-permission-requires-approval-p #:approval-request #:make-approval-request
   #:approval-request-tool-call #:approval-request-definition #:approval-request-permission
   #:approval-request-arguments #:approval-request-execution-context
   #:approval-request-correlation-id #:approval-hook #:request-tool-approval
   #:function-approval-hook #:make-function-approval-hook #:function-approval-hook-function
   #:allow-all-approver #:deny-all-approver #:question-request #:make-question-request
   #:question-request-tool-call #:question-request-definition #:question-request-permission
   #:question-request-arguments #:question-request-prompt #:question-request-options
   #:question-request-context #:question-request-execution-context #:+tool-question-event-type+
   #:question-hook #:request-user-question #:function-question-hook
   #:make-function-question-hook #:function-question-hook-function
   #:fail-closed-question-provider #:make-fail-closed-question-provider
   #:+tool-approval-provider-service-contract-version+
   #:+question-provider-service-contract-version+ #:context-tool-approval-provider
   #:context-question-provider #:tool-hook-provider-plugin #:tool-approval-provider-plugin
   #:question-provider-plugin #:make-tool-approval-provider-plugin
   #:make-question-provider-plugin #:tool-execution-context #:make-tool-execution-context
   #:tool-execution-context-context #:tool-execution-context-scope
   #:tool-execution-context-definition #:tool-execution-context-permission
   #:tool-execution-context-observer #:tool-execution-context-sandbox-policy
   #:tool-execution-context-sandbox-backend #:tool-execution-context-sandbox-enforcement
   #:tool-execution-context-cancellation-token #:tool-execution-context-question-hook
   #:tool-execution-context-timeout #:tool-execution-context-agent
   #:tool-execution-context-security-manager #:tool-execution-context-security-decision
   #:tool-execution-context-execution-service #:tool-cancellation-requested-p
   #:tool-execution-cancelled-p #:tool-executor #:make-tool-executor #:tool-executor-register
   #:tool-executor-unregister #:tool-executor-find #:tool-executor-ids
   #:tool-executor-register-permission #:tool-executor-find-permission
   #:tool-executor-remove-permission #:tool-executor-permissions #:tool-executor-event-bus
   #:tool-executor-approval-hook #:tool-executor-set-approval-hook #:tool-executor-question-hook
   #:tool-executor-set-question-hook #:tool-executor-approval-policy
   #:tool-executor-set-approval-policy #:tool-executor-pre-execute-hooks
   #:tool-executor-set-pre-execute-hooks #:tool-executor-guards #:tool-executor-set-guards
   #:tool-executor-sandbox-policy #:tool-executor-sandbox-backend #:tool-executor-set-sandbox
   #:tool-executor-timeout #:tool-executor-max-attempts #:tool-executor-retry-p
   #:tool-executor-metrics #:tool-executor-reset-metrics #:tool-executor-security-manager
   #:tool-executor-set-security-manager #:tool-executor-execution-service
   #:tool-executor-set-execution-service #:execute-tool-pipeline #:execute-tool-call
   #:freeze-tool-arguments #:tool-arguments-digest #:sandbox-policy #:make-sandbox-policy
   #:sandbox-policy-mode #:sandbox-policy-workspace-roots #:sandbox-policy-additional-roots
   #:sandbox-policy-allow-network-p #:sandbox-policy-summary #:sandbox-authorize-path
   #:sandbox-backend #:sandbox-backend-name #:sandbox-backend-available-p
   #:sandbox-backend-enforcement #:sandbox-backend-wrap-command #:unavailable-sandbox-backend
   #:make-unavailable-sandbox-backend #:macos-seatbelt-sandbox-backend
   #:make-macos-seatbelt-sandbox-backend #:linux-bwrap-sandbox-backend
   #:make-linux-bwrap-sandbox-backend #:linux-landlock-sandbox-backend
   #:make-linux-landlock-sandbox-backend #:windows-restricted-token-sandbox-backend
   #:make-windows-restricted-token-sandbox-backend #:make-platform-sandbox-backend
   #:authorize-tool-path #:authorize-tool-operation #:read-tool-file #:write-tool-file
   #:tool-process-result #:tool-process-result-exit-code #:tool-process-result-stdout
   #:tool-process-result-stderr #:tool-process-result-stdout-truncated-p
   #:tool-process-result-stderr-truncated-p #:prepare-tool-process #:run-tool-process
   #:terminate-tool-process #:make-local-process-execution-backend
   #:make-local-process-execution-service #:invalid-tool-arguments
   #:invalid-tool-arguments-tool-id #:invalid-tool-arguments-arguments
   #:invalid-tool-arguments-reason #:invalid-tool-handler #:invalid-tool-handler-tool-id
   #:invalid-tool-handler-reason #:duplicate-tool #:duplicate-tool-id #:unknown-tool
   #:unknown-tool-id #:duplicate-tool-handler #:duplicate-tool-handler-id #:unknown-tool-handler
   #:unknown-tool-handler-id #:invalid-tool-permission #:invalid-tool-permission-reason
   #:duplicate-tool-permission #:duplicate-tool-permission-id #:invalid-tool-approval-hook
   #:invalid-tool-approval-hook-reason #:invalid-tool-question-hook
   #:invalid-tool-question-hook-reason #:tool-question-error #:tool-question-error-tool-id
   #:tool-question-error-reason #:tool-approval-denied #:tool-approval-denied-tool-id
   #:tool-approval-denied-reason #:tool-permission-denied #:tool-permission-denied-tool-id
   #:tool-permission-denied-operation #:tool-permission-denied-target
   #:tool-permission-denied-reason #:security-policy-denied #:security-policy-denied-decision
   #:tool-process-error #:tool-process-error-tool-id #:tool-process-error-reason
   #:invalid-tool-output #:invalid-tool-output-tool-id #:invalid-tool-output-result
   #:invalid-tool-output-reason #:invalid-tool-pipeline #:invalid-tool-pipeline-reason
   #:tool-guard-denied #:tool-guard-denied-tool-id #:tool-guard-denied-guard
   #:tool-guard-denied-reason #:tool-timeout-error #:tool-timeout-error-tool-id
   #:tool-timeout-error-timeout #:tool-timeout-error-reason #:tool-execution-cancelled
   #:tool-execution-cancelled-tool-id #:tool-execution-cancelled-reason #:tool-outcome-unknown
   #:tool-outcome-unknown-tool-id #:tool-outcome-unknown-cause #:tool-outcome-unknown-reason
   #:invalid-sandbox-policy #:invalid-sandbox-policy-reason #:invalid-sandbox-backend
   #:invalid-sandbox-backend-reason #:sandbox-unavailable #:sandbox-unavailable-backend-name
   #:sandbox-unavailable-reason #:sandbox-denied #:sandbox-denied-tool-id
   #:sandbox-denied-operation #:sandbox-denied-target #:sandbox-denied-mode
   #:sandbox-denied-reason #:tool-provider-error #:tool-not-found #:tool-not-found-tool-id
   #:tool-provider-unavailable #:tool-provider-unavailable-id #:tool-provider-unavailable-reason
   #:tool-contract-mismatch #:tool-contract-mismatch-tool-id #:tool-contract-mismatch-reason
   #:capability-requirement-unsatisfied #:capability-requirement-unsatisfied-id
   #:capability-requirement-unsatisfied-reason #:capability-discovery-failed
   #:capability-discovery-failed-reason #:capability-version-unavailable
   #:capability-version-unavailable-id #:capability-version-unavailable-reason
   #:invalid-tool-provider #:invalid-tool-provider-reason #:duplicate-tool-provider
   #:duplicate-tool-provider-id #:unknown-tool-provider #:unknown-tool-provider-id
   #:invalid-tool-binding #:invalid-tool-binding-reason #:duplicate-tool-binding
   #:duplicate-tool-binding-id #:unknown-tool-binding #:unknown-tool-binding-id
   #:no-compatible-tool-provider #:no-compatible-tool-provider-tool-id
   #:no-compatible-tool-provider-reason #:invalid-tool-discovery-request
   #:invalid-tool-discovery-request-reason #:invalid-tool-capability
   #:invalid-tool-capability-reason #:no-compatible-capability #:no-compatible-capability-id
   #:no-compatible-capability-reason #:capability-authorization-denied
   #:capability-authorization-denied-capability #:capability-authorization-denied-reason
   #:+tool-registry-service-contract-version+
   #:+tool-provider-registry-service-contract-version+
   #:+tool-executor-service-contract-version+ #:tool-registry-plugin-provider-registry
   #:tool-registry-core-plugin #:make-tool-registry-core-plugin #:tool-executor-core-plugin
   #:make-tool-executor-core-plugin #:tool-executor-plugin-configuration
   #:tool-executor-effect-pipeline #:tool-executor-enable-effect-pipeline
   ))
