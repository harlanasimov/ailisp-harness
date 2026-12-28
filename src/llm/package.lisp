(defpackage #:ailh-llm
  (:use #:cl)
  (:import-from #:ailh-config
                #:config-proper-plist-p
                #:config-schema-domain-keys
                #:default-config-schema-registry
                #:config-field-spec
                #:register-default-config-domain
                #:validate-config-keys)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+ailisp-harness-version+
                #:plugin-id
                #:context
                #:context-resolve-service
                #:context-service-registry
                #:context-install-service
                #:plugin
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
                #:current-resource-owner
                #:make-scope-resource
                #:own-resource-in-current-owner
                #:current-kernel
                #:context-kernel
                #:kernel-effect-pipeline
                #:effect
                #:make-effect
                #:effect-type
                #:effect-payload
                #:effect-metadata
                #:effect-deadline
                #:effect-cancellation-token
                #:effect-handler
                #:effect-handler-execute
                #:effect-pipeline
                #:effect-pipeline-register-handler
                #:effect-pipeline-unregister-handler
                #:effect-pipeline-handler
                #:submit-effect
                #:effect-result-status
                #:effect-result-value
                #:effect-result-condition
                #:effect-result-audit-record
                #:current-effect-cancellation-token
                #:effect-cancelled
                #:effect-cancelled-reason
                #:effect-timeout
                #:effect-timeout-seconds
                #:effect-denied
                #:effect-unauthorized
                #:unknown-effect-handler
                #:kernel-service-registry
                #:service-registry-resolve
                #:diagnostics-emit
                #:kernel-emit-event
                #:context-diagnostics-sink
                #:diagnostics-write
                #:context-trace-id
                #:context-correlation-id
                #:context-runtime-id
                #:context-cancellation-token
                #:context-disposed-p
                #:current-context
                #:current-fiber
                #:fiber-context
                #:make-context
                #:make-fiber
                #:fiber-start
                #:fiber-join
                #:fiber-cancelled
                #:fiber-cancelled-reason
                #:kernel-fiber-supervisor
                #:kernel-context
                #:scope
                #:scope-find
                #:scope-effective-entries
                #:scope-copy-view-entries
                #:scope-register
                #:scope-disposed-p
                #:plugin-contribution-validation-error)
  (:import-from #:ailh-ir
                #:tool-call
                #:make-tool-call
                #:tool-call-id
                #:tool-call-name
                #:tool-call-arguments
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
                #:make-tool-parameter
                #:tool-parameter-name
                #:tool-parameter-type
                #:tool-parameter-description
                #:tool-parameter-required-p
                #:tool-parameter-default
                #:tool-parameter-default-supplied-p)
  (:import-from #:ailh-telemetry
                #:telemetry-context
                #:make-telemetry-context
                #:telemetry-context-trace-id
                #:telemetry-context-span-id
                #:telemetry-context-parent-span-id
                #:telemetry-context-correlation-id
                #:telemetry-context-session-id
                #:telemetry-context-agent-id
                #:telemetry-context-task-id
                #:telemetry-context-runtime-id
                #:telemetry-context-run-id
                #:telemetry-context-metadata
                #:telemetry-context-child
                #:current-telemetry-context
                #:with-telemetry-context
                #:telemetry-collector
                #:telemetry-collector-health
                #:telemetry-collector-record-metric
                #:current-telemetry-collector
                #:record-telemetry-span
                #:make-telemetry-span
                #:finish-telemetry-span
                #:telemetry-span-attributes
                #:telemetry-span-context
                #:make-telemetry-metric
                #:make-span-id
                #:call-with-telemetry-span)
  (:import-from #:ailh-platform
                #:call-with-platform-timeout
                #:platform-timeout
                #:platform-sleep
                #:platform-now
                #:platform-universal-time
                #:deadline
                #:deadline-expired-p
                #:deadline-remaining
                #:make-platform-deadline
                #:cancellation-token
                #:cancellation-token-cancelled-p
                #:cancellation-token-reason
                #:make-cancellation-token
                #:platform-threading-supported-p
                #:make-lock
                #:with-lock)
  (:documentation "LLM provider abstraction: message/request/response model,
streaming protocol, provider registry, retry/timeout handling, and fake provider.")
  (:export
   ;; Messages and model
   #:message #:make-message #:make-system-message #:make-developer-message #:make-user-message
   #:make-user-message-from-blocks #:make-assistant-message #:make-tool-message #:message-role
   #:message-content #:message-content-blocks #:message-tool-calls #:message-tool-call-id #:message-tool-name
   #:make-assistant-message-from-blocks
   ;; Content blocks
   #:content-block #:content-block-kind #:content-block-text #:text-block #:make-text-block #:text-block-text
   #:reasoning-block #:make-reasoning-block #:reasoning-block-text #:image-block #:make-image-block
   #:image-block-uri #:image-block-media-type #:image-block-alt-text #:image-block-data #:file-block
   #:make-file-block #:file-block-uri #:file-block-media-type #:file-block-name #:file-block-size
   #:file-block-digest #:file-block-data #:+audio-block-modes+ #:audio-block #:make-audio-block
   #:audio-block-uri #:audio-block-media-type #:audio-block-format #:audio-block-mode #:audio-block-transcript
   #:audio-block-duration #:audio-block-speaker-id #:audio-block-data #:video-frame #:make-video-frame
   #:video-frame-timestamp #:video-frame-image #:video-frame-metadata #:video-block #:make-video-block
   #:video-block-frames #:video-block-duration #:video-block-uri #:document-block #:make-document-block
   #:document-block-uri #:document-block-media-type #:document-block-filename #:document-block-size
   #:document-block-digest #:document-block-text-extraction #:document-block-data #:json-block
   #:make-json-block #:json-block-value #:json-block-schema #:refusal-block #:make-refusal-block
   #:refusal-block-text #:untrusted-text-block #:make-untrusted-text-block #:untrusted-text-block-text
   #:untrusted-text-block-source #:tool-result-block #:make-tool-result-block #:tool-result-block-tool-call-id
   #:tool-result-block-name #:tool-result-block-content #:tool-result-block-error-p
   #:tool-result-block-metadata #:tool-call-block #:make-tool-call-block #:tool-call-block-tool-call
   #:copy-content-block #:token-usage #:make-token-usage #:token-usage-prompt-tokens
   #:token-usage-completion-tokens #:token-usage-total-tokens #:completion-request #:make-completion-request
   #:completion-request-model #:completion-request-messages #:completion-request-temperature
   #:completion-request-max-tokens #:completion-request-tools #:completion-response #:make-completion-response
   #:completion-response-message #:completion-response-finish-reason #:completion-response-model
   #:completion-response-usage #:freeze-message #:freeze-completion-request #:completion-request-digest
   ;; Streaming
   #:stream-event #:stream-event-index #:stream-event-elapsed-seconds #:stream-event-kind #:text-delta
   #:make-text-delta #:text-delta-text #:text-delta-block-index #:block-start #:make-block-start
   #:block-start-block-index #:block-start-block-type #:block-start-metadata #:block-end #:make-block-end
   #:block-end-block-index #:block-end-block-type #:block-end-content-block #:reasoning-delta
   #:make-reasoning-delta #:reasoning-delta-text #:reasoning-delta-block-index #:tool-call-delta
   #:make-tool-call-delta #:tool-call-delta-block-index #:tool-call-delta-tool-call-id
   #:tool-call-delta-tool-call-name #:tool-call-delta-arguments-delta #:usage-event #:make-usage-event
   #:usage-event-usage #:stream-finish #:make-stream-finish #:stream-finish-finish-reason
   #:stream-finish-usage #:stream-finish-error #:llm-stream #:llm-stream-next #:llm-stream-close
   #:llm-stream-cancel #:llm-cancellation-requested-p #:collect-llm-stream #:collect-llm-stream-accumulator
   #:stream-block-assembler #:make-stream-block-assembler #:stream-block-assembler-feed
   #:stream-block-assembler-blocks #:stream-block-assembler-finish #:stream-block-assembler-finish-reason
   #:stream-block-assembler-finish-error #:stream-block-assembler-usage #:stream-block-assembler-timing
   #:stream-block-assembler-event-count #:stream-block-assembler-terminal-p #:assistant-stream-accumulator
   #:make-assistant-stream-accumulator #:assistant-stream-accumulate #:assistant-stream-accumulator-events
   #:assistant-stream-accumulator-timing #:assistant-stream-accumulator-blocks
   #:assistant-stream-accumulator-terminal-p #:assistant-stream-accumulator-finish-reason
   #:assistant-stream-accumulator-usage #:assistant-stream-accumulator-finish-error
   #:assistant-stream-accumulator-finish #:assistant-stream-accumulator-message
   #:assistant-stream-accumulator-response #:cancellable-llm-stream #:make-cancellable-llm-stream
   ;; Provider protocol and registry
   #:llm-provider #:provider-id #:provider-complete #:provider-stream #:provider-registry
   #:make-provider-registry #:provider-registry-register #:provider-registry-find #:provider-registry-remove
   #:provider-registry-providers #:provider-registry-ids #:provider-registry-for-scope
   #:provider-registry-scope #:provider-registry-attach-scope #:context-provider-registry
   #:install-provider-registry #:resolve-provider
   ;; Retry, timeout, and client helpers
   #:retry-policy #:make-retry-policy #:retry-policy-max-attempts #:retry-policy-base-delay
   #:retry-policy-max-delay #:retry-policy-multiplier #:retry-policy-delay #:call-with-retry
   #:complete-with-context #:complete-once-with-context #:stream-with-context #:stream-once-with-context
   #:call-with-model-request-fiber
   ;; Error mapping
   #:retryable-error-p #:map-provider-status #:make-provider-error
   ;; Fake provider
   #:fake-provider #:make-fake-provider #:fake-provider-calls #:fake-provider-clear-calls
   ;; Recording and recorded replay providers
   #:recording-provider #:make-recording-provider #:recording-provider-inner #:recording-provider-calls
   #:recording-provider-fixture #:recording-provider-reset #:replay-provider #:make-replay-provider
   #:replay-provider-fixture #:replay-provider-remaining #:replay-provider-rewind
   ;; Conditions
   #:llm-error #:invalid-llm-message #:invalid-llm-message-reason #:invalid-completion-request
   #:invalid-completion-request-reason #:invalid-completion-response #:invalid-completion-response-reason
   #:invalid-stream-event #:invalid-stream-event-reason #:invalid-retry-policy #:invalid-retry-policy-reason
   #:provider-registry-missing #:model-gateway-missing #:unknown-provider #:unknown-provider-id
   #:duplicate-provider #:duplicate-provider-id #:provider-error #:provider-error-provider-id
   #:provider-error-message #:provider-error-cause #:provider-error-status-code #:provider-error-kind
   #:provider-error-code #:provider-error-request-id #:provider-timeout-error #:provider-rate-limit-error
   #:provider-rate-limit-error-retry-after #:provider-transient-error #:provider-authentication-error
   #:provider-invalid-request-error #:provider-context-overflow-error #:provider-response-error
   #:provider-unexpected-error #:llm-stream-cancelled #:llm-stream-cancelled-provider-id
   #:llm-stream-cancelled-reason #:invalid-recorded-fixture #:invalid-recorded-fixture-reason
   #:recorded-replay-mismatch #:recorded-replay-mismatch-reason #:recorded-replay-exhausted
   #:recorded-replay-exhausted-reason
   ;; Model capability metadata and provider introspection
   #:model-capability #:make-model-capability #:model-capability-model #:model-capability-context-window
   #:model-capability-max-output-tokens #:model-capability-supports-streaming-p
   #:model-capability-supports-tools-p #:model-capability-supports-reasoning-p
   #:model-capability-supports-images-p #:model-capability-supports-files-p
   #:model-capability-supports-audio-p #:model-capability-supports-video-p
   #:model-capability-supports-documents-p #:model-capability-supports-system-prompt-p
   #:model-capability-supports-temperature-p #:model-capability-supports-max-tokens-p
   #:model-capability-supports-tool-choice-p #:model-capability-supports-parallel-tool-calls-p
   #:model-capability-metadata #:+model-capability-feature-keywords+ #:model-capability-feature-p
   #:model-capability-features #:model-capability-plist #:provider-model-capabilities #:provider-capabilities
   #:provider-health #:provider-model-capability #:provider-config-summary #:provider-credential-available-p
   #:provider-adapter-features #:provider-capability-catalog #:provider-list-models
   ;; Core model gateway plugin and service contract
   #:+model-gateway-service-contract-version+ #:+provider-registry-service-contract-version+
   #:model-gateway-core-plugin #:make-model-gateway-core-plugin #:model-gateway-plugin-gateway
   #:model-gateway-plugin-provider-registry
   ;; Model routing and fallback
   #:invalid-model-route #:model-route-target #:make-model-route-target #:model-route-target-provider-id
   #:model-route-target-model #:model-route-target-requires #:model-route-target-data
   #:+model-route-target-keys+ #:+model-route-config-keys+ #:+model-route-fallback-kinds+
   #:+model-route-default-fallback-on+ #:+model-route-max-targets+ #:routing-provider #:make-routing-provider
   #:make-routing-provider-from-config #:routing-provider-targets #:routing-provider-fallback-on
   #:routing-provider-default-model #:routing-provider-last-attempts #:install-model-routes-from-config
   #:install-model-route-from-config
   ;; Provider adapter conditions shared with provider adapters
   #:provider-adapter-error #:provider-adapter-error-reason #:invalid-provider-config
   ;; Model gateway and request lifecycle
   #:model-request-context #:make-model-request-context #:request-context-id #:request-context-started-at
   #:request-context-started-universal-time #:request-context-deadline #:request-context-telemetry-context
   #:request-context-trace-id #:request-context-span-id #:request-context-parent-span-id
   #:request-context-correlation-id #:request-context-cancellation-token #:request-context-kernel-context
   #:request-context-agent-id #:request-context-run-id #:request-context-task-id #:request-context-runtime-id
   #:request-context-session-id #:request-context-provider-id #:request-context-selected-provider
   #:request-context-selected-model #:request-context-attempts #:request-context-metadata
   #:request-context-usage #:request-context-usage-source #:request-context-cost
   #:request-context-finish-reason #:request-context-error #:request-context-duration-seconds
   #:request-context-retry-count #:request-context-fallback-count #:request-context-stream-p
   #:request-context-stream-metrics #:request-context-ended-p #:model-request-context-data
   #:request-context-idempotency-key #:request-context-execution-status
   #:request-context-uncertain-execution-p #:request-context-uncertain-execution-reason
   #:request-context-estimated-input-tokens #:request-context-access-policy-decision
   #:request-context-hints-from-request #:request-context-request-id-hint #:model-gateway
   #:make-model-gateway #:model-gateway-for-context #:model-gateway-name #:model-gateway-context
   #:model-gateway-provider-registry #:model-gateway-middleware #:model-gateway-configuration
   #:model-gateway-pricing #:model-gateway-telemetry-collector #:model-gateway-default-retry-policy
   #:model-gateway-default-timeout #:model-gateway-max-prompt-tokens #:model-gateway-max-total-tokens
   #:model-gateway-router #:model-gateway-access-policy #:model-gateway-health-registry
   #:model-gateway-model-aliases
   #:model-gateway-stats #:gateway-state #:gateway-complete #:gateway-stream #:model-gateway-complete
   #:model-gateway-stream #:model-gateway-resolve-model #:model-gateway-health #:model-gateway-close
   #:gateway-resolve-model #:gateway-health #:gateway-close #:gateway-pricing #:gateway-stream-request-context
   #:install-model-gateway #:context-model-gateway #:install-default-model-gateway
   ;; Middleware
   #:model-middleware #:model-middleware-name #:model-middleware-priority #:make-function-middleware
   #:process-model-request #:make-request-validation-middleware #:make-budget-middleware
   #:make-access-policy-middleware #:make-provider-access-policy-middleware
   #:make-token-estimate-middleware
   #:make-telemetry-middleware #:default-model-middleware
   ;; Pricing and accounting
   #:model-pricing #:make-model-pricing #:model-pricing-input-per-million #:model-pricing-output-per-million
   #:model-pricing-currency #:model-pricing-effective-date #:model-pricing-metadata #:model-pricing-data
   #:estimate-request-input-tokens #:estimate-response-output-tokens #:model-usage-accounting
   #:compute-model-cost #:token-usage-data
   ;; Gateway conditions
   #:model-gateway-error #:model-gateway-error-reason #:model-gateway-error-code #:model-capability-error
   #:model-capability-error-feature #:model-capability-error-model #:model-request-budget-error
   #:model-request-budget-error-kind #:model-request-budget-error-limit #:model-request-budget-error-observed
   #:model-request-cancelled
   ;; RFC-0006 canonical message/content/request/response/stream contracts
   #:message-id #:message-name #:message-metadata #:message-extensions #:content-block-metadata
   #:content-block-extensions #:token-usage-input-tokens #:token-usage-output-tokens
   #:token-usage-cached-input-tokens #:token-usage-reasoning-tokens #:token-usage-audio-input-tokens
   #:token-usage-audio-output-tokens #:token-usage-image-input-tokens #:token-usage-estimated-p
   #:+model-tool-choices+ #:+model-modalities+ #:+model-finish-reasons+ #:+stream-finish-reasons+
   #:+sampling-parameter-keys+ #:+request-limit-keys+ #:model-request #:make-model-request
   #:completion-request-id #:completion-request-tool-choice #:completion-request-response-format
   #:completion-request-sampling #:completion-request-limits #:completion-request-modalities
   #:completion-request-metadata #:completion-request-extensions #:model-request-id #:model-request-model
   #:model-request-messages #:model-request-tools #:model-request-tool-choice #:model-request-response-format
   #:model-request-sampling #:model-request-limits #:model-request-modalities #:model-request-metadata
   #:model-request-extensions #:model-response #:make-model-response #:completion-response-id
   #:completion-response-provider-id #:completion-response-latency #:completion-response-metadata
   #:completion-response-extensions #:response-id #:response-model #:response-provider #:response-message
   #:response-finish-reason #:response-usage #:response-latency #:response-metadata #:response-extensions
   #:stream-event-request-id #:stream-event-sequence #:stream-event-timestamp #:stream-event-metadata
   #:stream-start #:make-stream-start #:stream-start-provider-id #:stream-start-model #:message-start
   #:make-message-start #:message-start-message-id #:message-start-role #:message-end #:make-message-end
   #:content-start #:make-content-start #:content-end #:make-content-end #:message-end-message-id
   #:message-end-finish-reason #:tool-call-start #:make-tool-call-start #:tool-call-start-content-index
   #:tool-call-start-tool-call-id #:tool-call-start-name #:tool-call-complete #:make-tool-call-complete
   #:tool-call-complete-content-index #:tool-call-complete-tool-call #:audio-delta #:make-audio-delta
   #:audio-delta-content-index #:audio-delta-audio #:audio-delta-mime-type #:audio-transcript-delta
   #:make-audio-transcript-delta #:audio-transcript-delta-content-index #:audio-transcript-delta-text
   #:video-frame-event #:make-video-frame-event #:video-frame-event-content-index #:video-frame-event-frame
   #:usage-update #:make-usage-update #:stream-end #:stream-error-event #:stream-cancelled #:stream-request-id
   #:stream-state #:stream-cancel-function #:stream-metadata #:stream-next #:cancel-stream #:close-stream
   #:provider-authorization-error #:provider-quota-exceeded-error #:provider-transport-error
   #:provider-internal-error #:provider-content-filter-error #:provider-unsupported-capability-error
   #:provider-parse-error #:provider-unavailable-error #:provider-server-error
   #:provider-access-denied #:provider-access-denied-rule #:provider-circuit-open #:routing-error
   #:+model-error-categories+
   #:model-error-category #:+provider-error-kinds+ #:retry-policy-jitter #:retry-policy-retryable-errors
   #:retry-policy-respect-retry-after #:retry-policy-jittered-delay #:+retry-jitter-strategies+
   #:model-capabilities #:model-capability-supports-structured-output-p #:model-capability-input-modalities
   #:model-capability-output-modalities #:model-capability-input-modality-support
   #:model-capability-output-modality-support #:model-capability-sampling-parameters
   #:capabilities-input-modalities #:capabilities-output-modalities #:capabilities-tool-calling
   #:capabilities-structured-output #:capabilities-streaming #:capabilities-reasoning-output
   #:capabilities-context-window #:capabilities-max-output-tokens #:model-capability-modality-support
   #:+model-modality-support-values+ #:validate-model-request
   ;; Provider access policy, redaction, health and circuit breaker
   #:+provider-data-classifications+ #:+provider-access-policy-keys+ #:provider-access-policy
   #:make-provider-access-policy #:provider-access-policy-allowed-providers
   #:provider-access-policy-denied-providers #:provider-access-policy-allowed-models
   #:provider-access-policy-denied-models #:provider-access-policy-allowed-modalities
   #:provider-access-policy-allowed-classifications #:provider-access-policy-max-request-cost
   #:provider-access-policy-max-token-budget #:provider-access-policy-allow-network-p
   #:provider-access-policy-allowed-data-classifications
   #:provider-access-policy-external-network-allowed-p #:provider-access-policy-data
   #:enforce-provider-access-policy #:redact-sensitive-text #:redact-sensitive-data
   #:provider-health-entry #:provider-health-registry #:circuit-breaker
   #:make-provider-health-registry #:make-circuit-breaker
   #:provider-health-registry-failure-threshold #:provider-health-registry-observation-window
   #:provider-health-registry-open-duration #:provider-health-registry-half-open-probe-count
   #:provider-health-registry-recovery-threshold #:provider-health-registry-failure-categories
   #:provider-health-registry-state #:provider-health-registry-available-p
   #:provider-health-registry-allow-request-p #:provider-health-registry-begin-probe
   #:provider-health-registry-record-success #:provider-health-registry-record-failure
   #:provider-health-registry-disable #:provider-health-registry-enable
   #:provider-health-registry-reset #:provider-health-registry-snapshot
   #:provider-health-state #:provider-health-record-success #:provider-health-record-failure
   #:provider-health-snapshot #:provider-supports-idempotency-p
   ;; Model routing and aliases
   #:+routing-strategies+ #:+routing-constraint-keys+ #:routing-policy #:make-routing-policy
   #:policy-name #:policy-strategy #:policy-constraints #:policy-preferences #:policy-fallbacks
   #:policy-limits #:routing-policy-name #:routing-policy-strategy #:routing-policy-constraints
   #:routing-policy-preferences #:routing-policy-fallbacks #:routing-policy-limits
   #:routing-result #:make-routing-result #:routing-result-model #:routing-result-provider
   #:routing-result-provider-id #:routing-result-policy #:routing-result-reason
   #:routing-result-alternatives #:routing-result-metadata
   #:model-router #:make-model-router #:router-model-registry #:router-policies
   #:router-health-registry #:router-configuration #:router-aliases #:router-candidates
   #:resolve-model-alias #:filter-candidates #:rank-candidates #:select-candidate #:route-request
   ;; Model lifecycle events
   #:+model-request-started-event-type+ #:+model-request-completed-event-type+
   #:+model-request-failed-event-type+ #:+model-stream-started-event-type+
   #:+model-stream-completed-event-type+ #:+model-stream-cancelled-event-type+
   #:+model-lifecycle-event-types+ #:model-lifecycle-event-types
   #:model-usage-data #:model-event-payload #:emit-model-event
   ;; Model Effect boundary
   #:+model-complete-effect-type+ #:+model-stream-open-effect-type+ #:model-effect-error
   #:model-effect-handler #:model-complete-effect-handler #:model-stream-open-effect-handler
   #:make-model-complete-effect #:make-model-stream-open-effect
   #:install-model-effect-handlers #:submit-model-complete-effect
   #:submit-model-stream-open-effect #:context-model-effect-pipeline
   ))
