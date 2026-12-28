(defpackage #:ailh-agent-runtime
  (:use #:cl)
  (:import-from #:ailh-agent-protocol
                #:invalid-agent-runtime-transition #:agent-run-state #:agent-run-state-agent
                #:agent-run-state-max-turns #:agent-run-state-hooks
                #:agent-run-state-cancellation-token #:agent-run-state-turn-limit
                #:agent-run-state-phase #:agent-run-state-current-turn
                #:agent-run-state-current-step #:agent-run-state-current-kind
                #:agent-run-state-turns #:agent-run-state-last-response
                #:agent-run-state-last-assistant-message #:agent-run-state-stop-reason
                #:agent-run-state-telemetry-context #:agent-runtime-transition-state
                #:context-controller #:agent-context-prepare-request
                #:agent-context-recover-request #:agent-context-observe-response
                #:agent-context-project-tool-output #:agent-runtime-log
                #:agent-runtime-event-type #:agent-runtime-event-sequence
                #:agent-runtime-query-events #:agent-runtime-filter-events
                #:agent-runtime-tool-definition #:agent-runtime-tool-definitions
                #:agent-runtime-dispatch-tool #:agent-runtime-observe-lifecycle
                #:agent-runtime-run #:run-request #:run-context #:run-cancellation-token
                #:prepare-run-context #:run-error #:run-error-run-id #:run-error-reason
                #:invalid-run-transition #:invalid-run-transition-run-id
                #:invalid-run-transition-from #:invalid-run-transition-to
                #:invalid-run-transition-reason #:run-not-found #:run-limit-exceeded
                #:run-limit-exceeded-limit #:run-limit-exceeded-used
                #:run-limit-exceeded-requested #:run-cancelled #:run-timed-out
                #:run-timed-out-deadline #:run-already-finalized
                #:run-already-finalized-existing-outcome
                #:run-already-finalized-requested-outcome #:run-manager-unavailable
                #:run-loop-error #:run-loop-error-cause #:run-limits #:make-run-limits
                #:run-limits-max-steps #:run-limits-max-model-invocations
                #:run-limits-max-tool-invocations #:run-limits-max-tokens
                #:run-limits-max-cost #:run-limits-max-output-bytes
                #:run-limits-max-child-runs #:run-limits-timeout #:run-limits-deadline
                #:run-limits-policy #:run-limits-data #:merge-run-limits #:run-counters
                #:make-run-counters #:run-counters-turns #:run-counters-steps
                #:run-counters-model-invocations #:run-counters-tool-invocations
                #:run-counters-tokens #:run-counters-cost #:run-counters-output-bytes
                #:run-counters-child-runs #:run-counters-data #:run-counters-increment
                #:run-result #:make-run-result #:run-result-run-id #:run-result-outcome
                #:run-result-value #:run-result-reason #:run-result-error
                #:run-result-metadata #:run-result-created-at #:run-result-data
                #:run-step-record #:run-step-record-step-id #:run-step-record-sequence
                #:run-step-record-kind #:run-step-record-status #:run-step-record-started-at
                #:run-step-record-completed-at #:run-step-record-usage
                #:run-step-record-metadata #:run-step-record-data #:run #:make-run #:run-id
                #:run-agent-id #:run-definition-id #:run-definition-version
                #:run-definition-snapshot #:run-state #:run-state-history #:run-version
                #:run-scope #:run-wait-reason #:run-requested-outcome #:run-failure
                #:run-metadata #:run-parent-run-id #:run-child-run-ids #:run-session-id
                #:run-task-id #:run-created-at #:run-started-at #:run-ended-at
                #:run-runtime-id #:run-steps #:run-loop-state #:run-state-p
                #:run-terminal-state-p #:run-transition-allowed-p #:transition-run-state
                #:agent-loop-initialize #:agent-loop-step #:agent-loop-continue-p
                #:agent-loop-cancel #:agent-loop-finalize #:run-manager-create-run
                #:run-manager-get-run #:run-manager-list-runs #:run-manager-queue-run
                #:run-manager-start-run #:run-manager-suspend-run #:run-manager-resume-run
                #:run-manager-cancel-run #:run-manager-finalize-run #:run-manager-run-status
                #:run-manager-run-result #:run-manager-await-run #:run-manager-health
                #:run-manager-shutdown #:get-agent-definition
                #:register-agent-definition-version #:validate-agent-definition
                #:handoff-error #:handoff-error-handoff-id #:handoff-error-parent-run-id
                #:handoff-error-child-run-id #:invalid-handoff #:handoff-acceptance-denied
                #:handoff-cycle-error #:handoff-depth-exceeded #:handoff-depth-exceeded-depth
                #:handoff-depth-exceeded-max-depth #:handoff-cancelled
                #:handoff-transition-allowed-p #:handoff-transfer #:make-handoff-transfer
                #:handoff-transfer-id #:handoff-transfer-type
                #:handoff-transfer-parent-run-id #:handoff-transfer-child-run-id
                #:handoff-transfer-task-id #:handoff-transfer-definition-id
                #:handoff-transfer-definition-version #:handoff-transfer-messages
                #:handoff-transfer-task-description #:handoff-transfer-artifact-references
                #:handoff-transfer-memory-references #:handoff-transfer-allowed-capabilities
                #:handoff-transfer-trust-boundary #:handoff-transfer-budget
                #:handoff-transfer-deadline #:handoff-transfer-depth #:handoff-transfer-state
                #:handoff-transfer-state-history #:handoff-transfer-metadata
                #:transition-handoff-state #:handoff-transfer-data)
  (:import-from #:ailh-definition-registry
                #:definition-descriptor-of #:make-definition-descriptor)
  (:import-from #:ailh-event-catalog
                #:current-event-catalog #:register-event-handler #:dispatch-event-handlers
                #:call-event-handler)
  (:import-from #:ailh-ir
                #:make-tool-call #:tool-call #:tool-call-arguments #:tool-call-id
                #:tool-call-name #:tool-definition #:tool-definition-concurrency-safety)
  (:import-from #:ailh-kernel
                #:context-resolve-service #:+ailisp-harness-version+ #:harness-error
                #:context #:context-dispose #:context-disposed-p #:scope #:scope-context
                #:scope-disposed-p #:scope-dispose #:plugin #:plugin-id #:plugin-config-spec
                #:plugin-initialize #:plugin-activate #:plugin-stop #:plugin-unload
                #:plugin-health #:make-config-spec #:plugin-config-value
                #:plugin-register-resource #:plugin-provide-service #:diagnostics-emit
                #:current-kernel #:current-context #:current-fiber #:context-kernel
                #:context-cancellation-token #:kernel-context #:kernel-fiber-supervisor
                #:kernel-service-registry #:make-context #:make-fiber #:fiber-start
                #:fiber-join #:fiber-cancel #:fiber-completed-p #:fiber-condition
                #:fiber-context #:fiber-cancelled #:fiber-cancelled-reason
                #:service-registry-resolve #:compare-versions #:context-child #:make-scope
                #:kernel-emit-event #:context-id #:scope-id #:scope-cancellation-token
                #:scope-cancel #:kernel-listen-event #:event-context-event
                #:runtime-event-data #:runtime-event-type #:current-resource-owner
                #:current-plugin-scope #:scope-add-resource)
  (:import-from #:ailh-llm
                #:message #:make-system-message #:make-user-message #:make-tool-message
                #:message-role #:message-content #:message-tool-calls #:message-tool-call-id
                #:message-tool-name #:completion-request #:make-completion-request
                #:completion-request-model #:completion-request-tools #:completion-response
                #:completion-response-message #:completion-response-finish-reason
                #:completion-response-usage #:stream-event #:make-text-delta
                #:make-stream-finish #:llm-stream-next #:llm-stream-close
                #:llm-cancellation-requested-p #:make-assistant-stream-accumulator
                #:assistant-stream-accumulate #:assistant-stream-accumulator-response
                #:llm-stream-cancelled #:llm-stream-cancelled-reason
                #:+model-complete-effect-type+ #:+model-stream-open-effect-type+
                #:make-model-complete-effect #:make-model-stream-open-effect
                #:submit-model-complete-effect #:submit-model-stream-open-effect
                #:context-model-effect-pipeline #:model-effect-error #:model-request-cancelled
                #:retry-policy
                #:make-retry-policy #:retry-policy-max-attempts #:retry-policy-delay
                #:retryable-error-p #:provider-error #:provider-error-message
                #:make-provider-error
                #:provider-rate-limit-error #:provider-rate-limit-error-retry-after
                #:make-message #:redact-sensitive-data #:model-lifecycle-event-types
                #:model-event-payload)
  (:import-from #:ailh-security
                #:security-principal
                #:make-security-principal
                #:security-principal-attributes
                #:security-request
                #:make-security-request
                #:security-request-principal
                #:security-request-action
                #:security-request-resource
                #:security-request-metadata
                #:security-decision-pipeline
                #:security-decision-pipeline-for-context
                #:security-decision-result
                #:security-decision-result-allowed-p
                #:security-decision-result-trace-data
                #:authorize-security-request
                #:security-manager
                #:security-manager-missing
                #:security-error)
  (:import-from #:ailh-persistence
                #:persistence-now #:persistence-digest #:make-memory-checkpoint-store
                #:make-memory-definition-snapshot-store #:make-memory-state-repository
                #:checkpoint-store #:definition-snapshot-store #:state-repository
                #:event-store
                #:checkpoint-id #:checkpoint-sequence-no
                #:checkpoint-definition-snapshot-id #:checkpoint-payload
                #:create-definition-snapshot-for-value #:decode-definition-snapshot-content
                #:current-persistence-codec-registry #:register-persistence-event-codec
                #:register-persistence-snapshot-codec #:load-definition-snapshot
                #:verify-definition-snapshot #:snapshot-id #:make-persistent-record
                #:persistent-record-payload #:persist-state #:repository-get
                #:repository-list #:make-persistent-event #:append-event
                #:persistence-service-checkpoint-store #:persistence-service-definition-store
                #:persistence-service-state-repository #:persistence-service-event-store
                #:persistence-service-outbox #:enqueue-outbox #:replay-events
                #:invalid-persistence-codec #:persistence-service)
  (:import-from #:ailh-platform
                #:cancellation-token #:make-cancellation-token
                #:cancellation-token-cancelled-p #:cancellation-token-reason
                #:cancel-cancellation-token #:make-lock #:with-lock
                #:platform-threading-supported-p #:platform-now #:platform-sleep)
  (:import-from #:ailh-telemetry
                #:telemetry-context #:current-telemetry-context #:make-telemetry-context
                #:make-span-id #:telemetry-context-trace-id #:telemetry-context-span-id
                #:telemetry-context-correlation-id #:telemetry-context-agent-id
                #:telemetry-context-child #:with-telemetry-context #:call-with-telemetry-span
                #:make-telemetry-metric #:record-telemetry-metric
                #:current-telemetry-collector #:with-telemetry-collector)
  (:import-from #:ailh-tools
                #:tool-registry #:make-tool-registry #:tool-registry-find
                #:tool-registry-definitions #:tool-executor #:make-tool-executor
                #:execute-tool-call #:make-tool-execution-context #:tool-permission-tool-id
                #:tool-permission-filesystem-read-roots
                #:tool-permission-filesystem-write-roots
                #:tool-permission-process-executables
                #:tool-permission-process-working-directories #:tool-permission-risk-level
                #:tool-permission-requires-approval-p #:unknown-tool #:tool-approval-denied
                #:tool-permission-denied #:sandbox-denied #:tool-guard-denied
                #:tool-execution-cancelled #:tool-execution-cancelled-reason
                #:tool-outcome-unknown #:tool-cancellation-requested-p)
  (:import-from #:ailh-transport
                #:transport-cancellation-requested-p)
  (:documentation "RFC-0007/0009 Agent Runtime: conversation/trace events, hooks, bounded tool loop, Agent Definition registry/DSL, Run Manager and handoff orchestration, and `:core/agent-registry`/`:core/agent-loop`/`:core/run-manager` core plugins.")
  (:export
   #:conversation #:make-conversation #:conversation-append-message
   #:conversation-append-messages #:conversation-messages #:conversation-length
   #:conversation-last-message #:agent-step #:agent-step-index #:agent-step-turn
   #:agent-step-kind #:agent-step-status #:agent-step-condition #:model-step
   #:make-model-step #:model-step-request #:model-step-response #:tool-step #:make-tool-step
   #:tool-step-tool-call #:tool-step-arguments #:tool-step-result #:agent-trace-log
   #:make-agent-trace #:agent-trace-add-step #:agent-trace-steps #:agent-trace-length
   #:agent-trace-clear #:session-event #:session-event-type #:session-event-sequence
   #:session-event-turn #:session-event-step #:session-event-trace-id #:session-event-span-id
   #:session-event-correlation-id #:message-event #:make-message-event
   #:message-event-message #:message-event-delivery #:turn-start-event
   #:make-turn-start-event #:turn-end-event #:make-turn-end-event #:turn-end-event-status
   #:turn-end-event-stop-reason #:turn-end-event-condition #:step-start-event
   #:make-step-start-event #:step-start-event-kind #:step-start-event-request
   #:step-end-event #:make-step-end-event #:step-end-event-kind #:step-end-event-status
   #:step-end-event-condition #:tool-schema-snapshot-event #:make-tool-schema-snapshot-event
   #:tool-schema-snapshot-event-definitions #:assistant-attempt-start-event
   #:make-assistant-attempt-start-event #:assistant-attempt-start-event-attempt
   #:assistant-attempt-end-event #:make-assistant-attempt-end-event
   #:assistant-attempt-end-event-attempt #:assistant-attempt-end-event-status
   #:assistant-attempt-end-event-response #:assistant-attempt-end-event-condition
   #:assistant-stream-event #:make-assistant-stream-event #:assistant-stream-event-attempt
   #:assistant-stream-event-stream-event #:tool-call-event #:make-tool-call-event
   #:tool-call-event-tool-call #:permission-event #:make-permission-event
   #:permission-event-tool-call-id #:permission-event-tool-id #:permission-event-arguments
   #:permission-event-permission-summary #:permission-event-outcome #:approval-event
   #:make-approval-event #:approval-event-tool-call-id #:approval-event-tool-id
   #:approval-event-phase #:approval-event-approved-p #:approval-event-reason
   #:approval-event-arguments #:tool-intent-event #:make-tool-intent-event
   #:tool-intent-event-tool-call-id #:tool-intent-event-tool-id #:tool-intent-event-arguments
   #:tool-intent-event-side-effect-p #:tool-result-event #:make-tool-result-event
   #:tool-result-event-tool-call-id #:tool-result-event-tool-name
   #:tool-result-event-observation #:tool-result-event-status #:tool-result-event-outcome
   #:tool-result-event-condition #:retry-event #:make-retry-event #:retry-event-attempt
   #:retry-event-delay #:retry-event-condition #:interruption-event #:make-interruption-event
   #:interruption-event-kind #:interruption-event-reason #:closer-event #:make-closer-event
   #:closer-event-target #:closer-event-status #:closer-event-reason #:tool-guard-event
   #:make-tool-guard-event #:tool-guard-event-tool-call-id #:tool-guard-event-tool-id
   #:tool-guard-event-guard #:tool-guard-event-allowed-p #:tool-guard-event-reason
   #:tool-guard-event-arguments #:sandbox-event #:make-sandbox-event
   #:sandbox-event-tool-call-id #:sandbox-event-tool-id #:sandbox-event-mode
   #:sandbox-event-backend-name #:sandbox-event-enforcement #:sandbox-event-allowed-p
   #:sandbox-event-reason #:sandbox-event-policy-summary #:sandbox-event-arguments
   #:compaction-event #:make-compaction-event #:compaction-event-strategy
   #:compaction-event-reason #:compaction-event-start-sequence
   #:compaction-event-end-sequence #:compaction-event-summary
   #:compaction-event-pruned-sequences #:compaction-event-artifact-references
   #:compaction-event-metadata #:artifact-event #:make-artifact-event
   #:artifact-event-artifact-id #:artifact-event-kind #:artifact-event-locator
   #:artifact-event-media-type #:artifact-event-size #:artifact-event-digest
   #:artifact-event-source-sequence #:artifact-event-metadata #:instruction-event
   #:make-instruction-event #:instruction-event-source #:instruction-event-digest
   #:instruction-event-message #:instruction-event-truncated-p #:instruction-event-supersedes
   #:instruction-event-metadata #:extension-event #:extension-event-p #:make-extension-event
   #:extension-event-kind #:extension-event-data #:extension-event-source
   #:session-replayed-condition #:session-replayed-condition-type-name
   #:session-replayed-condition-message #:session-replayed-condition-metadata #:session-log
   #:make-session-log #:session-log-length #:session-log-events #:session-log-last-event
   #:session-log-frozen-p #:session-log-append #:session-log-append-many
   #:session-log-validate #:session-log-freeze #:session-log-model-messages
   #:session-log-conversation #:session-log-recover #:session-log-project-trace
   #:session-log-replay #:replay-session-log #:session-log-replay-log
   #:session-log-replay-conversation #:session-log-replay-trace #:agent-hook-set
   #:make-agent-hooks #:agent-hooks-pre-step #:agent-hooks-prepare-request
   #:agent-hooks-request-error #:agent-hooks-assistant-stream #:agent-hooks-tool-event
   #:agent-hooks-turn-stopping #:agent-inbox-queue #:make-agent-inbox #:agent-inbox-enqueue
   #:agent-inbox-drain #:agent-inbox-pending-messages #:agent-inbox-pending-count #:agent
   #:make-agent #:agent-context #:agent-provider-id #:agent-model #:agent-conversation
   #:agent-scope #:agent-attach-scope #:agent-owns-scope-p #:agent-owns-context-p
   #:agent-disposed-p #:dispose-agent #:agent-tool-registry #:agent-tool-executor
   #:agent-trace #:agent-event-log #:agent-inbox #:agent-hooks #:agent-streaming-p
   #:agent-sleep-function #:agent-checkpoint-function #:agent-pause-check
   #:agent-set-pause-check #:agent-context-controller #:agent-max-context-recoveries
   #:agent-parallel-tool-execution-p #:agent-cancellation-token #:agent-cancel
   #:agent-reset-cancellation #:agent-inject-message #:agent-steer-message
   #:agent-followup-message #:agent-max-turns #:agent-temperature #:agent-max-tokens
   #:agent-retry-policy #:agent-timeout #:agent-running-p #:agent-last-run-state
   #:make-agent-run-state #:agent-run-result #:agent-run-result-final-message
   #:agent-run-result-stop-reason #:agent-run-result-turns #:agent-run-result-last-response
   #:run-agent #:+agent-loop-service-contract-version+ #:agent-loop #:default-agent-loop
   #:make-default-agent-loop #:default-agent-loop-max-turns #:agent-loop-build-runtime
   #:agent-loop-run #:agent-loop-core-plugin #:make-agent-loop-core-plugin
   #:agent-loop-plugin-loop #:agent-error #:invalid-agent-configuration
   #:invalid-agent-configuration-reason #:agent-already-running #:agent-disposed
   #:agent-paused #:agent-paused-reason #:agent-cancelled #:agent-cancelled-reason
   #:invalid-agent-hook #:invalid-agent-hook-reason #:session-log-error
   #:invalid-session-event #:invalid-session-event-reason #:invalid-session-log
   #:invalid-session-log-reason #:session-log-frozen #:session-log-frozen-operation
   #:agent-lifecycle-error #:agent-definition-invalid
   #:agent-definition-invalid-definition-id #:agent-definition-invalid-reason
   #:agent-definition-not-found #:agent-definition-not-found-id
   #:agent-definition-not-found-version #:agent-definition-version-conflict
   #:agent-definition-version-conflict-id #:agent-definition-version-conflict-version
   #:agent-definition #:make-agent-definition #:agent-definition-id #:agent-definition-name
   #:agent-definition-version #:agent-definition-description #:agent-definition-instructions
   #:agent-definition-model-policy #:agent-definition-tools #:agent-definition-skills
   #:agent-definition-capabilities #:agent-definition-supported-tasks
   #:agent-definition-context-policy #:agent-definition-execution-policy
   #:agent-definition-handoff-policy #:agent-definition-middleware
   #:agent-definition-metadata #:agent-definition-content-hash #:agent-definition-snapshot-id
   #:agent-definition-data #:agent-definition-from-data #:agent-definition-valid-p
   #:define-agent #:define-agent-policy #:agent-registry #:make-agent-registry
   #:register-agent-definition #:unregister-agent-definition #:find-agent-definition
   #:list-agent-definitions #:discover-agents #:+agent-registry-service-contract-version+
   #:agent-registry-core-plugin #:make-agent-registry-core-plugin
   #:agent-registry-plugin-registry #:+run-manager-service-contract-version+
   #:agent-loop-cancel #:agent-loop-continue-p #:agent-loop-finalize #:agent-loop-initialize
   #:agent-loop-step #:get-agent-definition #:handoff-accept #:handoff-acceptance-denied
   #:handoff-cancel #:handoff-cancelled #:handoff-cycle-error #:handoff-depth-exceeded
   #:handoff-depth-exceeded-depth #:handoff-depth-exceeded-max-depth #:handoff-error
   #:handoff-error-child-run-id #:handoff-error-handoff-id #:handoff-error-parent-run-id
   #:handoff-fail #:handoff-reject #:handoff-start #:handoff-transfer
   #:handoff-transfer-allowed-capabilities #:handoff-transfer-artifact-references
   #:handoff-transfer-budget #:handoff-transfer-child-run-id #:handoff-transfer-data
   #:handoff-transfer-deadline #:handoff-transfer-definition-id
   #:handoff-transfer-definition-version #:handoff-transfer-depth #:handoff-transfer-id
   #:handoff-transfer-memory-references #:handoff-transfer-messages
   #:handoff-transfer-metadata #:handoff-transfer-parent-run-id #:handoff-transfer-state
   #:handoff-transfer-state-history #:handoff-transfer-task-description
   #:handoff-transfer-task-id #:handoff-transfer-trust-boundary #:handoff-transfer-type
   #:handoff-transition-allowed-p #:handoff-validate #:harness-error #:invalid-handoff
   #:invalid-run-transition #:invalid-run-transition-from #:invalid-run-transition-reason
   #:invalid-run-transition-run-id #:invalid-run-transition-to #:make-handoff-transfer
   #:make-run #:make-run-counters #:make-run-limits #:make-run-manager
   #:make-run-manager-core-plugin #:make-run-result #:merge-run-limits
   #:register-agent-definition-version #:run #:run-agent-id #:run-already-finalized
   #:run-already-finalized-existing-outcome #:run-already-finalized-requested-outcome
   #:run-cancellation-token #:run-cancelled #:run-child-run-ids #:run-context #:run-counters
   #:run-counters-child-runs #:run-counters-cost #:run-counters-data #:run-counters-increment
   #:run-counters-model-invocations #:run-counters-output-bytes #:run-counters-steps
   #:run-counters-tokens #:run-counters-tool-invocations #:run-counters-turns
   #:run-created-at #:run-definition-id #:run-definition-snapshot #:run-definition-version
   #:run-ended-at #:run-error #:run-error-reason #:run-error-run-id #:run-failure #:run-id
   #:run-limit-exceeded #:run-limit-exceeded-limit #:run-limit-exceeded-requested
   #:run-limit-exceeded-used #:run-limits #:run-limits-data #:run-limits-deadline
   #:run-limits-max-child-runs #:run-limits-max-cost #:run-limits-max-model-invocations
   #:run-limits-max-output-bytes #:run-limits-max-steps #:run-limits-max-tokens
   #:run-limits-max-tool-invocations #:run-limits-policy #:run-limits-timeout
   #:run-loop-error #:run-loop-error-cause #:run-loop-state #:run-manager
   #:run-manager-agent-loop #:run-manager-await-run #:run-manager-cancel-run
   #:run-manager-context #:run-manager-core-plugin #:run-manager-create-run
   #:run-manager-finalize-run #:run-manager-get-run #:run-manager-health
   #:run-manager-list-runs #:run-manager-max-concurrent-runs #:run-manager-plugin-manager
   #:run-manager-queue-run #:run-manager-registry #:run-manager-resume-run
   #:run-manager-run-result #:run-manager-run-status #:run-manager-runtime-id
   #:run-manager-shutdown #:run-manager-start-run #:run-manager-suspend-run
   #:run-manager-unavailable #:run-metadata #:run-not-found #:run-parent-run-id #:run-request
   #:run-requested-outcome #:run-result #:run-result-created-at #:run-result-data
   #:run-result-error #:run-result-metadata #:run-result-outcome #:run-result-reason
   #:run-result-run-id #:run-result-value #:run-runtime-id #:run-scope #:run-session-id
   #:run-started-at #:run-state #:run-state-history #:run-state-p #:run-step-record
   #:run-step-record-completed-at #:run-step-record-data #:run-step-record-kind
   #:run-step-record-metadata #:run-step-record-sequence #:run-step-record-started-at
   #:run-step-record-status #:run-step-record-step-id #:run-step-record-usage #:run-steps
   #:run-task-id #:run-terminal-state-p #:run-timed-out #:run-timed-out-deadline
   #:run-transition-allowed-p #:run-version #:run-wait-reason #:transition-handoff-state
   #:transition-run-state #:validate-agent-definition
   #:register-agent-runtime-persistence-codecs
   #:+model-event-aggregate-type+ #:+model-event-outbox-destination+
   #:model-event-persistent-event #:record-model-event #:replay-model-events
   #:install-model-event-persistence
   ))
