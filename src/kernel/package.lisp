(defpackage #:ailh-kernel
  (:use #:cl)
  (:import-from #:ailh-platform
                #:spawn-thread #:join-thread #:environment-variable #:make-lock
                #:with-lock)
  (:documentation "Plugin kernel: registry, lifecycle, plugin-local configuration, events,
introspection, diagnostics, and plugin loading.")
  (:export
   ;; Version metadata
   #:+ailisp-harness-version+ #:+ailisp-harness-commit+ #:ailisp-harness-version-string
   #:ailisp-harness-runtime-info
   ;; Kernel
   #:kernel #:make-kernel #:kernel-context #:kernel-state #:kernel-running-p
   #:kernel-register-plugin #:kernel-find-plugin #:kernel-plugins #:kernel-start #:kernel-stop
   #:kernel-start-plugin #:kernel-stop-plugin #:kernel-unload-plugin #:kernel-replace-plugin
   #:kernel-plugin-manager #:kernel-governance-authorizer #:kernel-authorize
   #:kernel-on-failure #:kernel-report-failure #:kernel-failures #:kernel-clear-failures
   #:kernel-add-observer #:kernel-remove-observer #:kernel-observers #:kernel-observer-errors
   #:kernel-clear-observer-errors #:kernel-clear-transactions #:kernel-cleanup-failures
   #:kernel-clear-cleanup-failures #:kernel-clear-history #:kernel-history-limit
   ;; Plugin protocol
   #:plugin #:plugin-id #:plugin-name #:plugin-version #:plugin-state #:plugin-state-history
   #:plugin-manifest #:transition-plugin-state #:plugin-required-dependencies
   #:plugin-optional-dependencies #:plugin-dependency-requirements
   #:plugin-kernel-min-version #:plugin-kernel-max-version #:plugin-kernel-compatibility
   #:plugin-manifest-schema-version #:plugin-provided-services #:plugin-consumed-services
   #:plugin-required-services #:plugin-optional-services #:plugin-published-events
   #:plugin-subscribed-events #:plugin-lifecycle-entry-points
   #:plugin-configuration-requirements #:plugin-capabilities #:plugin-permissions
   #:plugin-metadata #:plugin-config #:plugin-config-value #:plugin-config-spec
   #:plugin-resolve #:plugin-initialize #:plugin-activate #:plugin-deactivate #:plugin-stop
   #:plugin-unload #:plugin-health #:plugin-migrate #:plugin-upgrade-instance
   #:kernel-resolve-plugin #:kernel-health-check #:kernel-upgrade-plugin
   ;; Plugin manager
   #:plugin-manager #:make-plugin-manager #:plugin-manager-kernel
   #:plugin-manager-discover #:plugin-manager-register #:plugin-manager-resolve
   #:plugin-manager-initialize #:plugin-manager-activate #:plugin-manager-deactivate
   #:plugin-manager-stop #:plugin-manager-unload #:plugin-manager-restart
   #:plugin-manager-recover #:plugin-manager-replace
   #:plugin-manager-list #:plugin-manager-find #:plugin-manager-health
   #:define-plugin
   ;; Plugin configuration and minimal kernel configuration protocol
   #:make-config-spec #:kernel-configuration-p #:kernel-configuration-dump
   ;; Error policy
   #:with-cleanup-errors-ignored #:with-best-effort-value
   ;; Context
   #:context #:make-context #:context-id #:context-runtime-id #:context-execution-id
   #:context-plugin-id #:context-active-scope #:context-cancellation-token #:context-trace-id
   #:context-correlation-id #:context-span-id #:context-trace-metadata #:context-metadata
   #:context-cancel #:context-cancelled-p #:context-service-registry #:context-bind-service-registry #:context-kernel
   #:ensure-context-service-registry #:context-install-service #:context-resolve-service
   #:context-parent #:context-children #:context-child #:context-ancestor-p #:context-isolated-p
   #:context-disposed-p #:context-dispose #:with-context #:current-context
   ;; Versions
   #:compare-versions
   ;; Lifecycle events
   #:lifecycle-event #:lifecycle-event-type #:lifecycle-event-kernel #:lifecycle-event-plugin
   #:lifecycle-event-plugin-id #:lifecycle-event-condition #:lifecycle-event-data
   #:observe-lifecycle-event #:recording-observer #:make-recording-observer
   #:recording-observer-events #:recording-observer-clear
   ;; Diagnostics
   #:context-diagnostics-sink #:diagnostics-sink #:diagnostics-write #:null-diagnostics
   #:stream-diagnostics #:diagnostics-stream #:recording-diagnostics #:make-recording-diagnostics
   #:recording-diagnostics-entries #:recording-diagnostics-clear #:diagnostics-emit
   ;; Introspection
   #:plugin-info #:make-plugin-info #:plugin-info-id #:plugin-info-name #:plugin-info-version
   #:plugin-info-status #:plugin-info-state #:plugin-info-dependencies #:plugin-info-optional-dependencies
   #:plugin-info-version-requirements #:plugin-info-required-service-injections
   #:plugin-info-optional-service-injections #:plugin-info-waiting-reasons
   #:plugin-info-degraded-reasons #:plugin-info-service-providers #:plugin-info-owned-resources
   #:plugin-info-config #:plugin-info-class-name #:kernel-snapshot #:make-kernel-snapshot
   #:kernel-snapshot-state #:kernel-snapshot-plugins #:kernel-snapshot-start-order
   #:kernel-snapshot-context-metadata #:kernel-snapshot-plugin-states
   #:kernel-snapshot-service-graph #:kernel-snapshot-scoped-contributions
   #:kernel-snapshot-active-fibers #:kernel-snapshot-active-effects
   #:kernel-snapshot-pending-events #:kernel-snapshot-cleanup-failures
   #:kernel-snapshot-supervisor-failures #:kernel-snapshot-observer-errors
   #:kernel-snapshot-supervisor #:describe-plugin
   #:describe-kernel
   ;; Plugin manifests/descriptors, catalog, and loader
   #:+supported-plugin-manifest-version+ #:+default-plugin-lifecycle-entry-points+
   #:+plugin-source-type-built-in+ #:+plugin-source-type-external+ #:plugin-descriptor
   #:make-plugin-descriptor #:plugin-descriptor-id #:plugin-descriptor-system
   #:plugin-descriptor-factory #:plugin-descriptor-description #:plugin-descriptor-source
   #:plugin-descriptor-source-type #:plugin-descriptor-version
   #:plugin-descriptor-kernel-compatibility
   #:plugin-descriptor-kernel-min-version #:plugin-descriptor-kernel-max-version
   #:plugin-descriptor-manifest-version #:plugin-descriptor-required-dependencies
   #:plugin-descriptor-optional-dependencies #:plugin-descriptor-dependency-requirements
   #:plugin-descriptor-provided-services #:plugin-descriptor-consumed-services
   #:plugin-descriptor-required-services #:plugin-descriptor-optional-services
   #:plugin-descriptor-published-events #:plugin-descriptor-subscribed-events
   #:plugin-descriptor-lifecycle-entry-points
   #:plugin-descriptor-configuration-requirements #:plugin-descriptor-capabilities
   #:plugin-descriptor-permissions #:plugin-descriptor-metadata
   #:plugin-descriptor-compatibility-report
   #:validate-plugin-descriptor-compatibility #:plugin-bundle-report #:validate-plugin-bundle
   #:load-plugin-descriptor #:discover-plugin-descriptors #:plugin-catalog #:make-plugin-catalog
   #:catalog-register-descriptor #:catalog-find-descriptor #:catalog-descriptors
   #:catalog-plugin-ids #:load-plugin-system #:catalog-load-plugin-system #:catalog-load-plugin
   ;; Scope resources, scopes, and resource ownership
   #:scope-resource #:make-scope-resource #:scope-resource-id #:scope-resource-dispose
   #:scope-resource-disposed-p #:scope-resource-failed-p #:scope-resource-condition
   #:scope-resource-description #:scope-resource-owner #:scope-resource-summary #:resource-owner
   #:make-resource-owner #:resource-owner-id #:resource-owner-scope #:resource-owner-parent
   #:resource-owner-kind #:resource-owner-metadata #:resource-owner-own
   #:own-resource-in-current-owner #:current-resource-owner #:with-resource-owner
   #:dispose-scope-resources #:scope #:make-scope #:scope-id #:scope-name #:scope-parent
   #:scope-status #:scope-closing-p #:scope-cancellation-token #:scope-cancel #:scope-cancelled-p
   #:scope-context #:scope-service-registry #:scope-event-contract-registry #:scope-isolated-p
   #:scope-disposed-p #:scope-children #:scope-child #:scope-ancestor-p #:scope-lookup-ancestor-p
   #:scope-provide-service #:scope-add-resource #:scope-register-cleanup #:scope-owned-resources
   #:scope-resource-summaries #:scope-register #:scope-find #:scope-get #:scope-remove #:scope-keys
   #:scope-effective-entries #:scope-copy-view-entries #:scope-dispose #:with-scope #:isolate
   #:with-isolated-service #:current-kernel #:current-plugin-id #:current-plugin-scope
   ;; Named services
   #:service-definition #:service-registry #:make-service-registry #:service-registry-parent
   #:service-registry-isolated-p #:service-registry-register #:service-registry-find
   #:service-registry-ids #:service-registry-unregister #:service-registry-resolve #:service-inject
   #:service-registry-reset-cache #:service-definition-id #:service-definition-dependencies
   #:service-definition-inject #:service-definition-factory #:service-definition-value
   #:service-definition-value-supplied-p #:service-definition-scope #:service-definition-owner
   #:service-definition-contract-version #:service-definition-contract
   #:service-definition-interface #:service-definition-implementation
   #:service-definition-configuration #:service-definition-metadata
   #:service-definition-version #:service-definition-state
   #:service-definition-lifecycle-state #:service-definition-state-history
   #:service-definition-failure-condition #:service-definition-available-p
   #:service-definition-required-dependencies #:service-definition-optional-dependencies
   #:service-definition-required-dependency-declarations
   #:service-definition-optional-dependency-declarations
   #:service-definition-dependency-declarations
   #:service-registry-authorizer #:service-registry-state
   #:service-registry-available-p #:service-available-p
   #:service-registry-initialize #:service-registry-activate
   #:service-registry-deactivate #:service-registry-fail
   #:service-registry-consumer-impact #:service-registry-replace
   ;; Typed events and dispatch
   #:runtime-event #:make-runtime-event #:runtime-event-id #:runtime-event-type
   #:runtime-event-version #:runtime-event-data #:runtime-event-payload
   #:runtime-event-source #:runtime-event-timestamp #:runtime-event-correlation-id
   #:runtime-event-causation-id #:runtime-event-kernel
   #:event-context #:event-context-event #:event-context-value #:event-context-results
   #:event-context-errors #:event-context-stopped-p #:event-context-mode
   #:event-context-kernel #:event-context-scope #:event-context-execution-context
   #:event-context-stop #:event-context-async-p #:event-context-pending-p
   #:event-context-wait #:event-context-cancel
   #:event-listener #:event-listener-type #:event-listener-handler
   #:event-listener-priority #:event-listener-once-p #:event-listener-scope
   #:event-listener-owner #:event-listener-filter #:event-listener-effect #:event-listener-timeout
   #:event-bus-authorizer #:event-bus-unregister #:unsubscribe-event
   #:+event-dispatch-modes+
   #:event-dispatch-mode-p #:event-bus #:make-event-bus #:event-bus-contract-registry
   #:event-contract-registry #:event-contract-registry-p #:event-contract-registry-isolated-p
   #:event-contract-registry-name #:make-event-contract-registry #:default-event-contract-registry
   #:event-contract #:event-contract-type #:validate-event-contract-dispatch
   #:register-event-contract #:find-event-contract #:event-contract-registry-types
   #:event-contract-registry-count #:context-bind-event-contract-registry
   #:context-event-contract-registry #:ensure-context-event-contract-registry #:event-bus-register
   #:event-bus-listeners #:event-bus-listener-count #:dispatch-event #:kernel-listen-event
   #:kernel-event-listeners #:kernel-dispatch-event #:kernel-emit-event #:kernel-publish-event
   ;; Kernel scopes, services, events, config, transactions
   #:kernel-root-scope #:kernel-scope #:kernel-service-registry #:kernel-event-bus
   #:kernel-event-contract-registry #:kernel-config #:kernel-effective-config #:kernel-plugin-scope
   #:kernel-plugin-owned-resources #:kernel-fiber-supervisor #:kernel-effect-pipeline
   ;; Fibers and supervision
   #:fiber #:make-fiber #:fiber-id #:fiber-name #:fiber-parent #:fiber-children #:fiber-supervisor
   #:fiber-context #:fiber-scope #:fiber-resource-owner #:fiber-cancellation-token #:fiber-metadata
   #:fiber-status #:fiber-start #:fiber-join #:fiber-cancel #:fiber-result #:fiber-condition
   #:fiber-running-p #:fiber-completed-p #:fiber-failed-p #:fiber-cancelled-p
   #:fiber-execution-metadata #:current-fiber #:fiber-supervisor-p #:make-fiber-supervisor
   #:fiber-supervisor-id #:fiber-supervisor-fibers #:fiber-supervisor-failures
   #:fiber-supervisor-clear-failures #:fiber-supervisor-report-failure #:fiber-supervisor-failure-limit
   #:fiber-supervisor-cancel #:fiber-supervisor-wait
   ;; Controlled Effect pipeline
   #:+effect-type-service-call+ #:+effect-type-event-publish+ #:+effect-type-tool-execute+ #:+effect-type-execution-submit+ #:effect
   #:make-effect #:effect-id #:effect-type #:effect-payload #:effect-context #:effect-scope
   #:effect-cancellation-token #:effect-deadline #:effect-metadata #:effect-created-at
   #:make-service-call-effect #:make-event-publish-effect #:make-tool-execution-effect #:make-execution-submit-effect
   #:effect-handler #:effect-handler-id #:effect-handler-type #:effect-handler-description
   #:effect-handler-owner #:effect-handler-capabilities
   #:effect-handler-execution-requirements #:effect-handler-result-semantics
   #:effect-handler-error-semantics #:effect-handler-resource-ownership
   #:effect-handler-retry-policy #:effect-handler-execute
   #:make-effect-handler #:effect-pipeline #:make-effect-pipeline
   #:effect-pipeline-register-handler #:effect-pipeline-unregister-handler
   #:effect-pipeline-handler #:effect-pipeline-handlers #:effect-pipeline-audit-records
   #:effect-pipeline-audit-limit #:effect-pipeline-audit-dropped-count
   #:effect-pipeline-audit-sink-errors #:effect-pipeline-clear-audit
   #:effect-pipeline-check-policy #:effect-pipeline-check-authorization #:effect-result
   #:effect-result-effect #:effect-result-status #:effect-result-value #:effect-result-condition
   #:effect-result-handler #:effect-result-context #:effect-result-audit-record
   #:effect-result-succeeded-p #:submit-effect #:current-effect-cancellation-token
   #:effect-retry-eligible-p #:submit-effects-in-sequence #:submit-effects-in-parallel
   #:effect-pipeline-active-effects #:effect-pipeline-active-effect-count
   #:effect-pipeline-cancel #:effect-pipeline-drain
   #:kernel-transactions #:plugin-register-resource
   #:plugin-contribute #:plugin-contribution-validation-error #:plugin-provide-service
   #:service-handle #:service-handle-p #:service-handle-service-id #:service-handle-contract-version
   #:service-handle-required-p #:service-handle-owner-plugin-id #:service-handle-available-p
   #:service-handle-provider-id #:service-handle-resolve #:service-handle-report
   #:plugin-service-handles #:plugin-service-handle #:current-plugin-service-handle
   #:plugin-resolve-service #:plugin-listen-event #:plugin-transaction
   #:plugin-transaction-operation #:plugin-transaction-plugin-id #:plugin-transaction-status
   #:plugin-transaction-plugin #:plugin-transaction-new-plugin #:plugin-transaction-condition
   #:plugin-transaction-rollback-errors #:plugin-transaction-owned-resources
   ;; Conditions
   #:harness-error #:context-error #:invalid-context-metadata #:invalid-context-metadata-field
   #:invalid-context-metadata-value #:context-disposed #:context-disposed-context
   #:context-disposed-operation #:kernel-error #:invalid-kernel-state #:invalid-kernel-state-kernel
   #:invalid-kernel-state-operation #:invalid-kernel-state-state #:duplicate-plugin
   #:duplicate-plugin-id #:unknown-plugin #:unknown-plugin-id #:kernel-governance-denied
   #:kernel-governance-denied-operation #:kernel-governance-denied-plugin-id
   #:kernel-governance-denied-reason #:kernel-governance-denied-request
   #:kernel-stop-error #:kernel-stop-error-errors #:kernel-failure
   #:kernel-failure-kernel #:kernel-failure-operation #:kernel-failure-reason
   #:kernel-failure-cause #:plugin-error #:plugin-error-plugin
   #:invalid-plugin-state-transition #:invalid-plugin-state-transition-from-state
   #:invalid-plugin-state-transition-to-state #:invalid-plugin-state-transition-operation
   #:plugin-shutdown-timeout #:plugin-shutdown-timeout-seconds
   #:plugin-shutdown-timeout-operation #:plugin-activation-blocked
   #:plugin-activation-blocked-service-ids #:plugin-activation-blocked-dependencies
   #:plugin-activation-blocked-reason #:plugin-recovery-error #:plugin-recovery-error-operation
   #:plugin-recovery-error-cause
   #:plugin-dependency-error #:plugin-dependency-error-dependency
   #:plugin-dependency-error-dependencies #:plugin-dependency-not-started
   #:plugin-dependency-not-started-dependencies #:plugin-dependency-cycle
   #:plugin-dependency-cycle-plugin-ids #:plugin-has-dependents
   #:plugin-has-dependents-dependent-ids #:plugin-service-conflict
   #:plugin-service-conflict-service-id #:plugin-service-conflict-provider-ids
   #:plugin-service-conflict-reason #:plugin-service-cycle #:plugin-service-cycle-plugin-ids
   #:plugin-service-cycle-service-ids #:plugin-service-rebind-error
   #:plugin-service-rebind-error-service-ids #:plugin-service-rebind-error-consumer-ids
   #:plugin-service-rebind-error-reason #:plugin-id-mismatch #:plugin-id-mismatch-expected-id
   #:invalid-version-string #:invalid-version-string-version #:plugin-version-mismatch
   #:plugin-version-mismatch-dependency #:plugin-version-mismatch-actual-version
   #:plugin-version-mismatch-min-version #:plugin-version-mismatch-max-version
   #:invalid-plugin-version-requirement #:invalid-plugin-version-requirement-requirement
   #:invalid-plugin-version-requirement-reason #:invalid-plugin-configuration
   #:invalid-plugin-configuration-configuration #:invalid-plugin-configuration-reason
   #:unknown-plugin-config-key #:unknown-plugin-config-key-key #:missing-plugin-config-key
   #:missing-plugin-config-key-key #:invalid-plugin-config-value #:invalid-plugin-config-value-key
   #:invalid-plugin-config-value-value #:invalid-plugin-config-value-expected-type
   #:invalid-plugin-config-spec #:invalid-plugin-config-spec-spec
   #:invalid-plugin-config-spec-reason #:plugin-descriptor-error #:invalid-plugin-descriptor
   #:invalid-plugin-descriptor-source #:invalid-plugin-descriptor-reason
   #:duplicate-plugin-descriptor #:duplicate-plugin-descriptor-id #:unknown-plugin-descriptor
   #:unknown-plugin-descriptor-id #:plugin-load-error #:plugin-load-error-plugin-id
   #:plugin-load-error-system #:plugin-load-error-cause #:plugin-compatibility-error
   #:plugin-compatibility-error-plugin-id #:plugin-compatibility-error-reason
   #:plugin-compatibility-error-required-version #:plugin-compatibility-error-actual-version
   #:plugin-upgrade-error #:plugin-upgrade-error-reason #:plugin-upgrade-error-from-version
   #:plugin-upgrade-error-to-version #:invalid-plugin-instance #:invalid-plugin-instance-plugin-id
   #:invalid-plugin-instance-value #:kernel-v2-error #:invalid-effect #:invalid-effect-reason
   #:effect-error #:effect-handler-conflict #:effect-handler-conflict-effect-type
   #:effect-handler-conflict-existing-handler #:effect-handler-conflict-handler
   #:unknown-effect-handler #:unknown-effect-handler-type #:effect-denied
   #:effect-denied-effect #:effect-denied-reason #:effect-unauthorized #:effect-unauthorized-effect
   #:effect-unauthorized-reason #:effect-timeout #:effect-timeout-effect #:effect-timeout-seconds
   #:effect-cancelled #:effect-cancelled-effect #:effect-cancelled-reason
   #:effect-side-effect #:effect-drain-timeout #:effect-drain-timeout-plugin-id
   #:effect-drain-timeout-remaining-effects #:effect-drain-timeout-timeout-seconds #:fiber-error
   #:invalid-fiber #:invalid-fiber-reason #:fiber-cancelled #:fiber-cancelled-fiber
   #:fiber-cancelled-reason #:invalid-plugin-contribution #:invalid-plugin-contribution-namespace
   #:invalid-plugin-contribution-id #:invalid-plugin-contribution-reason #:scope-error
   #:invalid-scope #:invalid-scope-reason #:scope-disposed #:scope-disposed-scope
   #:scope-disposed-operation #:duplicate-scope-contribution
   #:duplicate-scope-contribution-namespace #:duplicate-scope-contribution-id
   #:missing-scope-contribution #:missing-scope-contribution-namespace
   #:missing-scope-contribution-id #:scope-disposal-error #:scope-disposal-error-scope
   #:scope-disposal-error-errors #:scope-cleanup-timeout
   #:scope-cleanup-timeout-scope #:scope-cleanup-timeout-operation
   #:scope-cleanup-timeout-timeout-seconds #:service-error #:invalid-service-definition
   #:invalid-service-definition-reason #:duplicate-service #:duplicate-service-id #:unknown-service
   #:unknown-service-id #:missing-service-dependency #:missing-service-dependency-service-id
   #:missing-service-dependency-dependency #:protected-service-violation
   #:protected-service-violation-service-id #:protected-service-violation-plugin-id
   #:protected-service-violation-required-permission #:protected-service-violation-trusted-p
   #:protected-service-violation-reason #:kernel-register-protected-service
   #:kernel-protected-service-contract #:service-dependency-cycle
   #:service-dependency-cycle-service-ids #:service-factory-error #:service-factory-error-service-id
   #:service-factory-error-cause #:invalid-service-state-transition
   #:invalid-service-state-transition-service-id
   #:invalid-service-state-transition-from-state
   #:invalid-service-state-transition-to-state
   #:invalid-service-state-transition-operation #:service-unavailable
   #:service-unavailable-service-id #:service-unavailable-state
   #:service-compatibility-error #:service-compatibility-error-service-id
   #:service-compatibility-error-dependency #:service-compatibility-error-required-version
   #:service-compatibility-error-actual-version #:service-compatibility-error-reason
   #:service-replacement-incompatible #:service-replacement-incompatible-service-id
   #:service-replacement-incompatible-current-contract-version
   #:service-replacement-incompatible-proposed-contract-version
   #:service-replacement-incompatible-incompatible-consumers
   #:service-replacement-incompatible-reason #:service-authorization-denied
   #:service-authorization-denied-service-id #:service-authorization-denied-operation
   #:service-authorization-denied-reason
   #:service-has-dependents #:service-has-dependents-service-id
   #:service-has-dependents-dependents #:event-error #:invalid-event
   #:invalid-event-reason #:invalid-event-handler #:invalid-event-handler-reason
   #:event-authorization-denied #:event-authorization-denied-event-type
   #:event-authorization-denied-operation #:event-authorization-denied-reason
   #:event-handler-timeout #:event-handler-timeout-event-type
   #:event-handler-timeout-listener #:event-handler-timeout-timeout-seconds
   #:invalid-kernel-configuration
   #:invalid-kernel-configuration-value #:invalid-kernel-configuration-reason
   #:plugin-transaction-error #:plugin-transaction-error-operation
   #:plugin-transaction-error-plugin-id #:plugin-transaction-error-cause
   #:plugin-transaction-error-rollback-errors #:plugin-replace-error
   #:plugin-unload-error))
