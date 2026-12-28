(defpackage #:ailh-tests
  (:use #:cl)
  (:import-from #:fiveam
                #:def-suite #:fail #:in-suite #:is #:is-true #:run #:signals
                #:skip #:test)
  (:import-from #:ailh-agent-protocol
                #:invalid-agent-runtime-transition
                #:agent-run-state #:agent-run-state-agent #:agent-run-state-max-turns
                #:agent-run-state-turn-limit #:agent-run-state-phase #:agent-run-state-current-turn
                #:agent-run-state-current-step #:agent-run-state-current-kind #:agent-run-state-turns
                #:agent-run-state-stop-reason #:agent-run-state-condition
                #:agent-runtime-run-phases #:agent-runtime-terminal-phase-p #:agent-runtime-active-phase-p
                #:agent-runtime-transition-allowed-p #:agent-runtime-valid-transition-p
                #:agent-runtime-transition-state
                #:context-controller #:context-controller-for-run
                #:agent-context-prepare-request #:agent-context-recover-request
                #:agent-context-observe-response #:agent-context-report #:agent-compact-context
                #:agent-context-project-tool-output
                #:agent-runtime-event-type #:agent-runtime-event-sequence #:agent-runtime-query-events
                #:agent-runtime-filter-events #:agent-runtime-latest-event
                #:agent-runtime-log #:agent-runtime-log-events #:agent-runtime-log-model-messages
                #:agent-runtime-log-length #:agent-runtime-log-frozen-p #:agent-runtime-log-append
                #:agent-runtime-event-message
                #:agent-runtime-tool-definition #:agent-runtime-tool-definitions #:agent-runtime-dispatch-tool
                #:agent-runtime-observe-lifecycle #:agent-runtime-run)
  (:import-from #:ailh-agent-runtime
                #:conversation #:make-conversation #:conversation-append-message #:conversation-append-messages
                #:conversation-messages #:conversation-length #:conversation-last-message #:agent-step
                #:agent-step-index #:agent-step-turn #:agent-step-kind #:agent-step-status #:agent-step-condition
                #:model-step #:make-model-step #:model-step-request #:model-step-response #:tool-step #:make-tool-step
                #:tool-step-tool-call #:tool-step-arguments #:tool-step-result #:agent-trace-log #:make-agent-trace
                #:agent-trace-add-step #:agent-trace-steps #:agent-trace-length #:agent-trace-clear #:session-event
                #:session-event-type #:session-event-sequence #:session-event-turn #:session-event-trace-id
                #:session-event-span-id #:session-event-correlation-id #:message-event #:make-message-event
                #:message-event-message #:message-event-delivery #:turn-start-event #:make-turn-start-event
                #:turn-end-event #:make-turn-end-event #:turn-end-event-status #:turn-end-event-stop-reason
                #:step-start-event #:make-step-start-event #:step-end-event #:make-step-end-event
                #:step-end-event-status #:step-end-event-condition #:tool-schema-snapshot-event
                #:make-tool-schema-snapshot-event #:tool-schema-snapshot-event-definitions
                #:make-assistant-attempt-start-event #:assistant-attempt-end-event #:make-assistant-attempt-end-event
                #:assistant-attempt-end-event-status #:assistant-attempt-end-event-response
                #:assistant-attempt-end-event-condition #:assistant-stream-event #:make-assistant-stream-event
                #:assistant-stream-event-attempt #:assistant-stream-event-stream-event #:tool-call-event
                #:make-tool-call-event #:tool-call-event-tool-call #:permission-event #:make-permission-event
                #:permission-event-arguments #:permission-event-permission-summary #:permission-event-outcome
                #:approval-event #:make-approval-event #:approval-event-phase #:approval-event-approved-p
                #:approval-event-reason #:approval-event-arguments #:tool-intent-event #:make-tool-intent-event
                #:tool-intent-event-arguments #:tool-intent-event-side-effect-p #:tool-result-event
                #:make-tool-result-event #:tool-result-event-tool-call-id #:tool-result-event-tool-name
                #:tool-result-event-observation #:tool-result-event-status #:tool-result-event-outcome
                #:tool-result-event-condition #:retry-event #:make-retry-event #:retry-event-attempt
                #:retry-event-delay #:retry-event-condition #:interruption-event #:make-interruption-event
                #:interruption-event-reason #:closer-event #:make-closer-event #:closer-event-target
                #:tool-guard-event #:tool-guard-event-guard #:tool-guard-event-allowed-p #:tool-guard-event-reason
                #:tool-guard-event-arguments #:sandbox-event #:sandbox-event-mode #:sandbox-event-backend-name
                #:sandbox-event-enforcement #:sandbox-event-allowed-p #:sandbox-event-arguments #:compaction-event
                #:make-compaction-event #:compaction-event-strategy #:artifact-event #:artifact-event-artifact-id
                #:artifact-event-locator #:artifact-event-source-sequence #:instruction-event
                #:instruction-event-message #:instruction-event-supersedes #:extension-event #:make-extension-event
                #:extension-event-kind #:extension-event-data #:extension-event-source #:make-session-log
                #:session-log-length #:session-log-events #:session-log-last-event #:session-log-frozen-p
                #:session-log-append #:session-log-validate #:session-log-freeze #:session-log-model-messages
                #:session-log-recover #:session-log-project-trace #:replay-session-log #:session-log-replay-log
                #:session-log-replay-conversation #:session-log-replay-trace #:make-agent-hooks
                #:agent-inbox-pending-count #:agent #:make-agent #:agent-context #:agent-provider-id #:agent-model
                #:agent-conversation #:agent-scope #:agent-tool-registry #:agent-tool-executor #:agent-trace
                #:agent-event-log #:agent-inbox #:agent-context-controller #:agent-parallel-tool-execution-p
                #:agent-cancellation-token #:agent-cancel #:agent-reset-cancellation #:agent-inject-message
                #:agent-steer-message #:agent-followup-message #:agent-max-turns #:agent-temperature
                #:agent-max-tokens #:agent-retry-policy #:agent-timeout #:agent-running-p #:agent-run-result
                #:agent-run-result-final-message #:agent-run-result-stop-reason #:agent-run-result-turns
                #:agent-run-result-last-response #:run-agent #:invalid-agent-configuration #:agent-already-running
                #:agent-cancelled #:invalid-session-event #:invalid-session-log #:session-log-frozen
                #:session-replayed-condition #:session-replayed-condition-message
                #:session-replayed-condition-metadata #:session-replayed-condition-type-name)
  (:import-from #:ailh-agent-runtime
                #:agent-definition-invalid #:agent-definition-version-conflict
                #:agent-definition-not-found #:make-agent-definition #:agent-definition-id
                #:agent-definition-name #:agent-definition-version #:agent-definition-instructions
                #:agent-definition-model-policy #:agent-definition-capabilities
                #:agent-definition-supported-tasks #:agent-definition-content-hash
                #:agent-definition-data #:agent-definition-from-data #:agent-definition-valid-p
                #:make-agent-registry #:register-agent-definition #:unregister-agent-definition
                #:find-agent-definition #:list-agent-definitions #:discover-agents
                #:register-agent-runtime-persistence-codecs #:agent-registry
                #:agent-loop #:make-default-agent-loop #:agent-loop-build-runtime #:agent-loop-run
                #:run-manager #:run-manager-registry #:make-run-manager #:run-manager-health #:run-manager-create-run)
  (:import-from #:ailh-content
                #:invalid-attachment #:attachment-limit-exceeded #:attachment-not-found #:attachment-corrupt #:attachment-corrupt-locator
                #:invalid-content-store #:invalid-artifact #:artifact-corrupt #:artifact-corrupt-locator #:invalid-spill-policy
                #:artifact-not-found #:+attachment-max-files+ #:+attachment-max-image-bytes+ #:base64-encode-bytes
                #:base64-decode-string #:octet-digest #:image-media-type-from-bytes #:supported-image-media-type-p #:media-type-from-filename #:attachment
                #:attachment-id #:attachment-kind #:attachment-media-type #:attachment-name #:attachment-locator #:attachment-bytes #:attachment-metadata
                #:attachment-digest #:attachment-size #:make-attachment
                #:attachment-image-p #:attachment-file-p #:make-attachment-store #:attachment-store-count #:attachment-store-total-bytes #:attachment-store-find
                #:attachment-store-get-attachment #:attachment-store-get #:attachment-store-exists-p #:attachment-store-ingest-bytes #:attachment-store-ingest-file #:attachment-store-clear
                #:attachment-to-image-block #:attachment-to-file-block
                #:artifact #:make-artifact #:artifact-id #:artifact-kind #:artifact-locator #:artifact-media-type #:artifact-size #:artifact-digest #:artifact-metadata
                #:artifact-reference #:artifact-to-plist #:artifact-id-p #:artifact-media-type-p #:artifact-digest-p #:artifact-locator-p #:artifact-locator-id
                #:make-artifact-locator #:attachment-id-p #:attachment-media-type-p #:attachment-digest-p #:attachment-locator-p
                #:attachment-locator-id #:make-attachment-locator #:content-id-p #:content-media-type-p #:content-digest-p #:content-digest
                #:content-locator-p #:content-locator-scheme #:content-locator-id #:+artifact-locator-scheme+ #:+attachment-locator-scheme+
                #:content-store #:content-store-put #:content-store-get #:content-store-exists-p #:content-store-delete #:content-store-attach
                #:make-memory-content-store #:make-file-content-store #:file-content-store-directory #:make-spill-policy #:spill-policy #:spill-policy-enabled-p #:spill-content
                #:spill-tool-output)
  (:import-from #:ailh-builtins
                #:builtin-tool-error #:builtin-tool-error-reason #:web-config #:make-web-config #:web-config-enabled-p #:web-config-allowed-domains #:web-config-denied-domains
                #:web-config-max-redirects #:web-config-max-bytes #:web-config-max-pdf-pages #:web-config-timeout #:web-config-search-backend #:web-config-search-endpoint #:web-config-search-api-key-env
                #:web-config-allow-private-network-p #:web-request-method #:web-request-url #:web-request-headers #:web-request-body #:web-transport #:make-function-web-transport
                #:builtin-tool-ids #:register-builtin-tools #:make-builtin-tools-service
                #:builtin-tools-service-web-search-function-p)
  (:import-from #:ailh-cli
                #:+exit-error+ #:+exit-usage+ #:+exit-not-found+ #:run-cli #:make-cli-event-renderer
                #:cli-render-event #:make-cli-tui #:cli-tui-enter #:cli-tui-leave #:cli-tui-snapshot
                #:cli-tui-status-string #:cli-tui-set-status-field #:cli-tui-record-input #:cli-tui-complete-input
                #:cli-tui-active-p #:cli-tui-input-history #:cli-ui-present-final #:cli-json-event-envelope)
  (:import-from #:ailh-config
                #:invalid-configuration #:config-domain-keys #:config-schema-domain-keys #:make-config-schema-registry #:register-config-domain #:config-schema-domain
                #:config-schema-domain-names #:config-schema-dump #:config-default-value #:config-effective-values #:default-config-schema-registry #:config-schema-version
                #:validate-config-keys #:validate-config-plist #:normalize-config-plist)
  (:import-from #:ailh-context
                #:invalid-prompt-section #:duplicate-prompt-section #:unknown-prompt-section #:invalid-prompt-registry #:invalid-context-budget #:invalid-token-meter
                #:invalid-workspace-instructions #:prompt-section #:make-prompt-section #:prompt-section-name #:prompt-section-content #:prompt-section-registry
                #:make-prompt-section-registry #:prompt-registry-for-scope #:prompt-registry-register #:prompt-registry-replace #:prompt-registry-retire #:prompt-registry-find #:prompt-registry-sections
                #:prompt-registry-scope #:prompt-registry-attach-scope #:prompt-registry-notices #:prompt-registry-clear-notices #:prompt-snapshot-sections #:prompt-snapshot-text
                #:prompt-snapshot-digest #:prompt-snapshot-notices #:render-prompt-snapshot #:assemble-prompt #:prompt-snapshot-message #:install-prompt-registry
                #:context-prompt-registry  #:workspace-instruction-loader #:workspace-instruction-path #:workspace-instruction-name #:workspace-instruction-content #:workspace-instruction-size #:workspace-instruction-truncated-p
                #:workspace-instruction-chain-instructions #:workspace-instruction-chain-truncated-p #:load-workspace-instruction-chain #:make-workspace-instruction-loader #:refresh-workspace-instructions #:record-instruction-chain
                #:sync-workspace-instructions #:make-context-budget #:context-budget-context-window #:context-budget-output-reserve #:make-context-budget-registry #:context-budget-register
                #:context-budget-for-model #:context-budget-entries #:make-token-meter #:make-token-meter-for-model #:token-meter-model #:token-meter-budget #:token-meter-anchors
                #:token-meter-reset-anchors #:estimate-text-tokens #:estimate-message-tokens #:estimate-request-tokens #:token-meter-record-usage #:token-meter-pressure
                #:artifact-to-event
                #:compaction-policy #:make-compaction-policy #:compaction-policy-prune-tool-results-p #:compaction-result-compacted-p #:compaction-result-strategy #:compaction-result-reason
                #:compaction-result-event #:compaction-result-pruned-sequences #:compaction-result-summary #:compaction-result-tokens-before #:compaction-result-tokens-after #:compact-region
                #:prune-tool-results #:compact-if-needed #:request-with-log-messages #:context-overflow-kind #:context-overflow-condition-p
                #:context-budget-registry #:context-budget-registry-default
                #:prompt-registry-core-plugin #:make-prompt-registry-core-plugin
                #:workspace-instructions-core-plugin #:make-workspace-instructions-core-plugin
                #:workspace-instruction-loader-root #:workspace-instruction-loader-directory
                #:workspace-instruction-loader-filenames #:workspace-instruction-loader-max-file-bytes
                #:workspace-instruction-loader-max-total-bytes #:workspace-instruction-loader-role
                #:context-budgets-core-plugin #:make-context-budgets-core-plugin
                #:context-compaction-core-plugin #:make-context-compaction-core-plugin)
  (:import-from #:ailh-context-bridge
                #:context-governor #:make-context-governor #:context-governor-token-meter
                #:context-governor-compaction-policy #:context-governor-spill-policy
                #:context-governor-content-store
                #:context-core-plugin #:make-context-core-plugin)
  (:import-from #:ailh-control
                #:make-control-plane #:*control-plane* #:default-control-plane #:install-control-plane #:control-kernel-register #:control-kernel-find
                #:control-kernel-remove #:control-kernel-ids #:control-agent-register #:control-agent-find #:control-agent-remove #:control-agent-ids
                #:control-store-register #:control-store-find #:control-store-remove #:control-store-ids #:kernel-data #:plugins-data
                #:kernel-plugin-states-data #:kernel-service-graph-data #:kernel-scoped-contributions-data
                #:render-kernel #:render-plugins #:kernel-config-data #:kernel-config-schema-data #:kernel-services-data #:kernel-transactions-data
                #:render-kernel-config #:render-kernel-config-schema #:render-kernel-services #:render-kernel-transactions #:sessions-data #:session-data
                #:render-sessions #:render-session #:agents-data #:agent-trace-data #:render-agents #:render-agent-trace
                #:invalid-control-id #:duplicate-control-entry #:duplicate-control-entry-kind #:duplicate-control-entry-id #:unknown-control-entry #:unknown-control-entry-kind
                #:unknown-control-entry-id #:control-plane-missing #:+control-protocol-version+ #:make-control-request #:control-error-response #:control-error-code-find
                #:encode-control-message #:decode-control-message #:control-read-message #:control-write-message #:control-host #:make-control-host
                #:control-host-session-backend #:control-host-capabilities #:control-host-register-human-command #:control-host-dispatch-human-command #:control-host-snapshot #:control-host-current-cursor
                #:control-host-follow #:control-host-subscribe #:control-subscription-cursor #:control-subscription-poll #:control-subscription-close #:control-host-dispatch
                #:control-host-request #:control-host-call #:control-host-result #:control-host-session-summaries #:control-host-session-detail #:control-host-session-projection
                #:control-host-plugin-composition #:control-host-session-create #:control-host-orchestration #:control-host-reload-skills #:control-host-session-resume #:control-host-session-query
                #:make-control-host-agent-scope #:control-host-ensure-agent-scope #:control-host-register-agent
                #:control-host-unregister-agent #:control-host-create-agent #:control-host-start-agent-prompt #:control-host-prompt #:control-host-wait-for-run #:control-host-cancel-agent
                #:control-host-approvals #:control-host-questions #:control-host-ask-question #:control-host-answer-question #:control-host-wait-for-question #:control-host-cancel-subagent #:make-human-command-registry
                #:register-human-command #:human-command-names #:parse-human-command #:dispatch-human-command #:control-serve-stream #:start-control-socket-server
                #:stop-control-socket-server #:control-socket-server-port #:control-socket-server-running-p #:make-control-stream-client #:connect-control-socket-client #:control-client-transport
                #:control-client-token #:control-client-last-cursor #:control-client-connected-p #:control-client-request #:control-client-call #:control-client-ping
                #:control-client-capabilities #:control-client-snapshot #:control-client-follow #:control-client-close #:control-client-transport-error #:control-remote-error
                #:control-remote-error-response #:control-protocol-error-code #:invalid-control-request #:invalid-control-message #:invalid-control-cursor
                #:control-approval-hook #:control-question-hook
                #:make-control-approval-hook #:make-control-question-hook)
  (:import-from #:ailh-definition-registry
                #:invalid-definition-descriptor #:unknown-definition #:duplicate-definition
                #:duplicate-definition-kind #:duplicate-definition-id #:duplicate-definition-version
                #:duplicate-definition-existing-content-hash #:duplicate-definition-content-hash
                #:invalid-definition-transition #:invalid-definition-transition-from
                #:invalid-definition-transition-to #:+definition-default-version+
                #:+definition-initial-status+ #:valid-definition-id-p #:valid-definition-version-p
                #:definition-status-p #:definition-terminal-status-p
                #:definition-transition-allowed-p #:definition-descriptor
                #:make-definition-descriptor #:definition-descriptor-p #:definition-descriptor-id
                #:definition-descriptor-kind #:definition-descriptor-version
                #:definition-descriptor-schema #:definition-descriptor-source
                #:definition-descriptor-owner #:definition-descriptor-status
                #:definition-descriptor-lifecycle #:definition-descriptor-content-hash
                #:definition-descriptor-metadata #:definition-descriptor-content
                #:definition-descriptor-canonical-data #:definition-descriptor-data
                #:definition-descriptor-from-data #:definition-descriptor-valid-p
                #:definition-descriptor-with-status #:definition-digest
                #:definition-descriptor-of #:definition-registry #:make-definition-registry
                #:definition-registry-register #:definition-registry-unregister
                #:definition-registry-find #:definition-registry-list
                #:definition-registry-ids #:definition-registry-versions
                #:definition-registry-count #:definition-registry-set-status
                #:definition-registry-dump)
  (:import-from #:ailh-event-catalog
                #:invalid-event-catalog-entry #:unknown-event-type #:invalid-event-version #:event-descriptor #:event-descriptor-type #:event-descriptor-version
                #:event-descriptor-class-name #:event-descriptor-encoder #:event-descriptor-decoder #:event-descriptor-upcasters #:event-descriptor-metadata #:event-handler-priority
                #:duplicate-event-type #:event-version-conflict
                #:event-envelope #:make-event-envelope #:event-envelope-id #:event-envelope-type
                #:event-envelope-version #:event-envelope-payload #:event-envelope-metadata
                #:event-envelope-correlation-id #:event-envelope-causation-id #:event-envelope-occurred-at
                #:event-catalog #:event-catalog-p #:make-event-catalog #:event-catalog-contract-registry #:current-event-catalog #:with-event-catalog #:register-event-type #:register-event-upcaster #:find-event-descriptor #:event-catalog-types
                #:event-catalog-descriptor-count #:register-event-handler #:event-catalog-handlers #:find-event-handler #:event-catalog-handler-count #:encode-event-payload
                #:decode-event-payload #:encode-event-envelope #:decode-event-envelope
                #:dispatch-event-handlers #:call-event-handler #:event-catalog-dump
                #:event-descriptor-dispatch-mode #:event-descriptor-payload-schema
                #:event-descriptor-key-event-p #:invalid-event-payload
                #:event-contract-violation #:validate-event-payload-schema
                #:event-payload-schema-valid-p #:validate-event-payload
                #:event-catalog-contract-report
                #:event-catalog-diagnostics)
  (:import-from #:ailh-execution-adapters
                #:invalid-execution-config #:worktree-error #:find-executable #:+terminal-config-keys+ #:+run-code-config-keys+ #:+run-code-language-keys+
                #:+worktree-config-keys+ #:make-terminal-config #:terminal-config-enabled-p #:terminal-config-max-sessions #:terminal-config-default-mode #:make-run-code-config
                #:run-code-config-enabled-p #:run-code-config-timeout #:run-code-config-default-language #:run-code-config-language #:make-worktree-config #:worktree-config-enabled-p
                #:worktree-config-directory #:terminal-pty-supported-p #:browser-adapter #:make-function-browser-adapter #:computer-use-adapter #:make-function-computer-use-adapter
                #:make-worktree-manager #:advanced-execution #:make-advanced-execution #:advanced-execution-run-code-config #:advanced-execution-execution-service #:advanced-execution-security-manager
                #:advanced-execution-execution-health #:advanced-execution-browser-action #:advanced-execution-computer-action #:advanced-execution-close
                #:run-code-adapter #:make-run-code-adapter #:run-code-adapter-config #:run-code-adapter-execute
                #:advanced-execution-run-code-adapter #:code-execution-error
                #:browser-adapter-unavailable #:computer-use-adapter-unavailable)
  (:import-from #:ailh-execution-core
                #:invalid-execution-request #:invalid-execution-profile #:invalid-execution-backend #:execution-backend-unavailable #:unsupported-execution-operation #:execution-security-denied
                #:execution-security-denied-decision #:execution-security-denied-reason #:execution-budget-exceeded #:resource-limit-exceeded #:resource-limit-exceeded-backend-id #:resource-limit-exceeded-resource
                #:resource-limit-exceeded-limit #:resource-limit-exceeded-used #:invalid-execution-usage #:execution-profile-denied #:make-execution-profile #:execution-profile-id
                #:execution-profile-isolation-level #:execution-profile-allowed-operations #:execution-profile-allows-operation-p #:execution-profile-data #:make-default-execution-profile #:make-trusted-internal-execution-profile
                #:make-restricted-shell-execution-profile #:make-browser-sandbox-execution-profile #:make-execution-request #:execution-request-id #:execution-request-operation #:execution-request-backend-id
                #:execution-request-parameters #:execution-request-security-decision #:execution-request-data #:execution-request-timeout #:execution-request-resource-limits #:make-execution-result #:coerce-execution-result #:execution-result-backend-id
                #:execution-result-status #:execution-result-exit-code #:execution-result-stdout #:execution-result-value #:execution-result-started-at #:execution-result-completed-at
                #:execution-result-duration #:execution-result-resource-usage #:execution-result-metadata #:execution-result-success-p #:execution-result-data #:execution-backend
                #:execution-backend-name #:execution-backend-status #:execution-backend-initialized-p #:backend-available-p #:backend-supports-operation-p #:start-backend
                #:stop-backend #:dispose-backend #:backend-health #:backend-capability-descriptor #:execute #:cancel-execution
                #:execution-status #:terminate-execution #:collect-execution-output #:cleanup-execution #:function-execution-backend #:make-function-execution-backend
                #:execution-service #:make-execution-service #:execution-service-default-profile #:execution-service-security-manager #:execution-service-usage-ledger #:execution-service-closed-p
                #:execution-service-approval-hook #:execution-service-approval-policy
                #:execution-service-approval-timeout #:execution-service-governance-hooks
                #:execution-service-audit-sink
                #:execution-service-register-backend #:execution-service-unregister-backend #:execution-service-find-backend #:execution-service-backends #:select-execution-backend #:execution-service-health
                #:execution-service-cancel-capability
                #:execute-with-service #:evaluate-execution-security #:execution-usage-ledger #:make-execution-usage-ledger #:execution-usage-ledger-limits #:execution-usage-ledger-default-limits
                #:execution-usage-ledger-max-records #:execution-usage-ledger-backend-usage #:execution-usage-ledger-principal-usage #:execution-usage-ledger-agent-usage #:execution-usage-ledger-remaining #:execution-usage-ledger-exhausted-p
                #:execution-usage-ledger-check #:execution-usage-ledger-reserve #:execution-usage-ledger-record #:execution-usage-ledger-records #:execution-usage-ledger-snapshot #:execution-usage-ledger-data
                #:execution-usage-ledger-from-data #:execution-usage-ledger-reset #:normalize-execution-usage #:execution-reservation #:execution-reservation-backend-id #:execution-reservation-active-p
                #:execution-usage-ledger-commit #:execution-usage-ledger-release #:execution-usage-ledger-reserved-usage #:execution-usage-ledger-reservations #:execution-service-active-executions #:close-execution-service
                #:execution-isolation-level-rank #:execution-isolation-level-at-least-p #:execution-resource-limit-key #:execution-effective-resource-limits #:execution-isolation-plan-isolation-level #:execution-isolation-plan-limits
                #:execution-isolation-plan-backend-enforced-limits #:execution-isolation-plan-service-enforced-limits #:execution-isolation-plan-enforced-resources #:execution-isolation-plan-data #:backend-declared-isolation-level #:backend-declared-resource-enforcement
                #:backend-enforces-resource-p #:backend-supports-isolation-level-p #:prepare-execution-isolation #:validate-execution-isolation #:execution-request-isolation-plan #:execution-isolation-unsupported
                #:execution-quota-unsupported #:make-container-sandbox-execution-profile #:make-remote-worker-execution-profile #:copy-execution-request #:container-profile #:make-container-profile
                #:container-profile-cpu-limit #:container-profile-memory-limit #:container-profile-pid-limit #:container-profile-timeout #:container-profile-data #:validate-container-profile
                #:make-function-container-driver #:make-unavailable-container-driver #:make-container-execution-backend #:container-execution-backend-active-containers #:invalid-container-profile #:container-security-violation
                #:container-runtime-error #:+remote-execution-protocol-version+ #:make-remote-worker #:remote-worker-id #:remote-worker-software-version #:worker-health
                #:worker-capabilities #:worker-supports-operation-p #:worker-supports-profile-p #:worker-has-capacity-p #:make-worker-registry #:register-worker
                #:unregister-worker #:find-remote-worker #:list-remote-workers #:discover-workers #:make-remote-execution-message #:remote-message-data
                #:remote-message-execution-id #:remote-message-request-id #:remote-message-correlation-id #:remote-message-timestamp #:remote-message-payload #:remote-auth-context
                #:validate-remote-execution-message #:remote-execution-payload-digest #:make-function-remote-channel #:make-remote-worker-execution-backend #:remote-backend-active-executions #:invalid-remote-worker
                #:remote-worker-untrusted #:remote-worker-unavailable #:remote-protocol-error  #:install-execution-service #:context-execution-service)
  (:import-from #:ailh-integrations
                #:invalid-integration-config #:mcp-error-server-id #:mcp-transport-error #:mcp-protocol-error #:mcp-negotiation-error #:mcp-json-rpc-error
                #:mcp-json-rpc-error-code #:mcp-tool-error #:mcp-timeout #:mcp-cancelled #:mcp-authorization-error #:lsp-unknown-server
                #:lsp-protocol-error #:lsp-json-rpc-error #:lsp-timeout #:lsp-cancelled #:lsp-capability-error #:make-mcp-server-config
                #:mcp-server-config-id #:mcp-server-config-transport #:mcp-server-config-headers #:mcp-server-config-timeout #:mcp-server-config-authorization #:mcp-server-config-roots
                #:mcp-server-config-sampling-policy #:mcp-server-config-sampling-max-tokens #:mcp-server-config-elicitation-policy #:mcp-authorization-description #:make-mcp-authorization-provider #:mcp-authorization-headers
                #:mcp-authorization-invalidate #:mcp-remote-tool #:mcp-remote-tool-name #:mcp-remote-tool-read-only-p #:mcp-remote-tool-destructive-p #:mcp-client
                #:make-mcp-client #:mcp-client-connect #:mcp-client-initialize #:mcp-client-close #:mcp-client-initialized-p #:mcp-client-protocol-version
                #:mcp-client-server-info #:mcp-client-capabilities #:mcp-client-instructions #:mcp-client-list-tools #:mcp-client-call-tool #:mcp-client-list-resources
                #:mcp-client-read-resource #:mcp-client-list-prompts #:mcp-client-get-prompt #:mcp-client-subscribe-resource #:mcp-client-unsubscribe-resource #:mcp-client-poll-notifications
                #:mcp-client-notifications #:mcp-client-roots #:mcp-client-set-roots #:mcp-client-request #:make-mcp-manager #:mcp-manager-start
                #:mcp-manager-close #:mcp-manager-tools #:mcp-manager-diagnostics #:mcp-manager-client #:mcp-manager-ready-p #:mcp-manager-set-roots
                #:mcp-tool-definition #:mcp-tool-permission #:mcp-tool-id #:make-lsp-server-config #:lsp-server-config-id #:lsp-client
                #:make-lsp-client #:lsp-client-connect #:lsp-client-initialize #:lsp-client-close #:lsp-client-initialized-p #:lsp-client-server-info
                #:lsp-client-request #:lsp-client-definition #:lsp-client-references #:lsp-client-document-symbols #:lsp-client-workspace-symbols #:lsp-client-diagnostics
                #:lsp-client-did-open #:lsp-client-did-change #:lsp-client-did-close #:lsp-client-open-documents #:lsp-client-format-edits #:lsp-client-format-document
                #:lsp-client-rename #:lsp-client-execute-command #:make-lsp-manager #:lsp-manager-start #:lsp-manager-close #:lsp-manager-diagnostics
                #:lsp-navigation-tool-handlers)
  (:import-from #:ailh-json
                #:json-error #:json-error-position #:invalid-json #:json-schema-error #:make-json-object #:json-object-p
                #:json-object-get #:json-object-has-key-p #:make-json-array #:json-array-p #:json-array-items #:json-decode
                #:json-encode #:json-key-to-keyword #:json-key-to-string #:json-value-to-lisp #:lisp-value-to-json #:json-to-cl-default
                #:validate-json-schema-value #:tool-args-to-json)
  (:import-from #:ailh-kernel
                #:kernel #:make-kernel #:kernel-context #:kernel-state #:kernel-running-p #:kernel-register-plugin
                #:kernel-find-plugin #:kernel-plugins #:kernel-start #:kernel-stop #:kernel-start-plugin #:kernel-stop-plugin
                #:kernel-unload-plugin #:kernel-replace-plugin #:kernel-add-observer #:kernel-remove-observer #:kernel-observers #:kernel-observer-errors
                #:plugin #:plugin-id #:plugin-name #:plugin-version #:plugin-required-dependencies #:plugin-state
                #:plugin-required-services #:plugin-optional-services
                #:plugin-config #:plugin-config-value #:plugin-config-spec #:plugin-initialize #:plugin-activate #:plugin-stop
                #:plugin-resolve #:plugin-deactivate #:plugin-unload #:plugin-health #:plugin-migrate #:plugin-upgrade-instance
                #:kernel-resolve-plugin #:kernel-health-check #:kernel-upgrade-plugin #:make-config-spec
                #:kernel-configuration-p #:kernel-configuration-dump
                #:with-cleanup-errors-ignored #:with-best-effort-value #:context #:make-context
                #:context-id #:context-runtime-id #:context-execution-id #:context-plugin-id
                #:context-active-scope #:context-cancellation-token #:context-trace-id #:context-correlation-id
                #:context-span-id #:context-trace-metadata #:context-metadata #:context-cancel #:context-cancelled-p
                #:context-diagnostics-sink
                #:context-service-registry #:context-kernel #:context-bind-service-registry
                #:context-resolve-service #:context-install-service #:context-parent #:context-children #:context-child #:context-ancestor-p #:context-isolated-p #:context-disposed-p #:context-dispose #:with-context #:current-context #:compare-versions #:lifecycle-event-type #:lifecycle-event-kernel
                #:lifecycle-event-plugin #:lifecycle-event-plugin-id #:lifecycle-event-condition #:lifecycle-event-data #:observe-lifecycle-event #:make-recording-observer #:recording-observer-events
                #:diagnostics-sink #:diagnostics-write #:null-diagnostics #:stream-diagnostics #:make-recording-diagnostics
                #:recording-diagnostics-entries #:recording-diagnostics-clear #:diagnostics-emit #:make-plugin-info #:plugin-info-id #:plugin-info-name
                #:plugin-info-version #:plugin-info-status #:plugin-info-state #:plugin-info-dependencies #:plugin-info-optional-dependencies #:plugin-info-version-requirements #:plugin-info-required-service-injections #:plugin-info-optional-service-injections #:plugin-info-waiting-reasons #:plugin-info-degraded-reasons #:plugin-info-service-providers #:plugin-info-owned-resources #:plugin-info-config
                #:plugin-info-class-name #:make-kernel-snapshot #:kernel-snapshot-state #:kernel-snapshot-plugins #:kernel-snapshot-start-order #:kernel-snapshot-context-metadata
                #:kernel-snapshot-plugin-states #:kernel-snapshot-service-graph #:kernel-snapshot-scoped-contributions
                #:kernel-snapshot-active-fibers #:kernel-snapshot-active-effects
                #:kernel-snapshot-pending-events #:kernel-snapshot-cleanup-failures
                #:kernel-snapshot-supervisor-failures #:kernel-snapshot-observer-errors
                #:kernel-snapshot-supervisor
                #:describe-plugin #:describe-kernel #:make-plugin-descriptor #:plugin-descriptor-id #:plugin-descriptor-system #:plugin-descriptor-factory
                #:plugin-descriptor-description #:plugin-descriptor-source #:plugin-descriptor-version #:plugin-descriptor-kernel-min-version #:plugin-descriptor-kernel-max-version #:plugin-descriptor-manifest-version
                #:plugin-descriptor-required-dependencies #:plugin-descriptor-optional-dependencies #:plugin-descriptor-dependency-requirements #:plugin-descriptor-provided-services #:plugin-descriptor-permissions #:kernel-register-protected-service #:kernel-protected-service-contract #:protected-service-violation #:protected-service-violation-service-id #:protected-service-violation-plugin-id #:protected-service-violation-required-permission #:protected-service-violation-trusted-p #:protected-service-violation-reason #:plugin-descriptor-required-services #:plugin-descriptor-optional-services #:plugin-descriptor-compatibility-report #:validate-plugin-descriptor-compatibility
                #:plugin-bundle-report #:validate-plugin-bundle #:load-plugin-descriptor #:discover-plugin-descriptors #:make-plugin-catalog #:catalog-register-descriptor
                #:catalog-find-descriptor #:catalog-descriptors #:catalog-plugin-ids #:catalog-load-plugin-system #:catalog-load-plugin
                #:scope-resource #:make-scope-resource #:scope-resource-dispose #:scope-resource-disposed-p #:scope-resource-failed-p #:scope-resource-condition #:scope-resource-description
                #:scope-resource-owner #:scope-resource-summary #:make-resource-owner #:resource-owner-id #:resource-owner-scope
                #:resource-owner-parent #:resource-owner-kind #:resource-owner-own #:own-resource-in-current-owner #:current-resource-owner #:with-resource-owner
                #:dispose-scope-resources #:scope #:make-scope #:scope-id #:scope-name #:scope-parent #:scope-status #:scope-closing-p
                #:scope-cancellation-token #:scope-cancel #:scope-cancelled-p #:scope-disposed-p #:scope-owned-resources #:scope-resource-summaries
                #:scope-children #:scope-child #:scope-ancestor-p #:scope-context #:scope-service-registry #:scope-isolated-p #:scope-lookup-ancestor-p #:scope-provide-service #:scope-register-cleanup #:scope-register #:scope-find
                #:scope-get #:scope-remove #:scope-keys #:scope-effective-entries #:scope-copy-view-entries #:scope-dispose #:with-scope
                #:isolate #:with-isolated-service
                #:current-kernel #:current-plugin-id #:current-plugin-scope #:make-service-registry #:service-registry-parent #:service-registry-isolated-p #:service-registry-register #:service-registry-find
                #:service-registry-ids #:service-registry-unregister #:service-registry-resolve #:service-inject #:service-registry-reset-cache #:service-definition-id
                #:service-definition-dependencies #:service-definition-inject #:service-definition-value #:service-definition-value-supplied-p #:service-definition-scope #:service-definition-owner
                #:service-definition #:service-definition-contract-version #:make-runtime-event #:runtime-event-type #:runtime-event-data #:runtime-event-source #:event-context
                #:service-definition-contract #:service-definition-interface #:service-definition-implementation
                #:service-definition-configuration #:service-definition-metadata #:service-definition-version
                #:service-definition-state #:service-definition-lifecycle-state #:service-definition-state-history
                #:service-definition-failure-condition #:service-definition-available-p
                #:service-definition-required-dependencies #:service-definition-optional-dependencies
                #:service-definition-required-dependency-declarations #:service-definition-optional-dependency-declarations
                #:service-definition-dependency-declarations
                #:service-registry-authorizer #:service-registry-state #:service-registry-available-p #:service-available-p
                #:service-registry-initialize #:service-registry-activate #:service-registry-deactivate #:service-registry-fail
                #:service-registry-consumer-impact #:service-registry-replace
                #:invalid-service-state-transition #:invalid-service-state-transition-service-id
                #:invalid-service-state-transition-from-state #:invalid-service-state-transition-to-state
                #:invalid-service-state-transition-operation #:service-unavailable #:service-unavailable-service-id
                #:service-unavailable-state #:service-compatibility-error #:service-compatibility-error-service-id
                #:service-compatibility-error-dependency #:service-compatibility-error-required-version
                #:service-compatibility-error-actual-version #:service-compatibility-error-reason
                #:service-replacement-incompatible #:service-replacement-incompatible-service-id
                #:service-replacement-incompatible-current-contract-version
                #:service-replacement-incompatible-proposed-contract-version
                #:service-replacement-incompatible-incompatible-consumers #:service-replacement-incompatible-reason
                #:service-authorization-denied #:service-authorization-denied-service-id
                #:service-authorization-denied-operation #:service-authorization-denied-reason
                #:service-has-dependents #:service-has-dependents-service-id
                #:service-has-dependents-dependents
                #:runtime-event-id #:runtime-event-version #:runtime-event-timestamp #:runtime-event-correlation-id
                #:runtime-event-causation-id #:runtime-event-payload #:runtime-event-kernel
                #:event-context-event #:event-context-value #:event-context-results #:event-context-errors #:event-context-stopped-p #:event-context-scope
                #:event-context-execution-context #:event-context-stop #:event-context-async-p #:event-context-pending-p #:event-context-wait #:event-context-cancel #:event-listener #:event-listener-priority
                #:event-listener-filter #:event-listener-effect #:event-bus-authorizer #:event-bus-unregister #:unsubscribe-event
                #:make-event-bus #:event-bus-register #:event-bus-listeners
                #:event-bus-listener-count #:event-bus-contract-registry #:dispatch-event #:kernel-dispatch-event #:kernel-event-listeners
                #:kernel-emit-event #:kernel-publish-event #:+event-dispatch-modes+
                #:event-authorization-denied #:event-authorization-denied-event-type
                #:event-authorization-denied-operation #:event-authorization-denied-reason
                #:event-contract #:event-contract-registry #:event-contract-registry-p #:make-event-contract-registry #:default-event-contract-registry #:register-event-contract #:find-event-contract #:event-contract-registry-types #:event-contract-registry-count #:context-bind-event-contract-registry #:context-event-contract-registry #:ensure-context-event-contract-registry #:scope-event-contract-registry #:kernel-event-contract-registry
                #:kernel-config #:kernel-service-registry #:kernel-event-bus #:kernel-effective-config #:kernel-plugin-scope #:kernel-root-scope #:kernel-transactions #:plugin-register-resource
                #:kernel-fiber-supervisor #:kernel-effect-pipeline #:kernel-governance-authorizer
                #:kernel-authorize #:kernel-on-failure #:kernel-report-failure #:kernel-failures
                #:kernel-clear-failures #:kernel-clear-observer-errors #:kernel-clear-transactions
                #:kernel-cleanup-failures #:kernel-clear-cleanup-failures
                #:kernel-clear-history #:kernel-history-limit
                #:fiber #:make-fiber #:fiber-id #:fiber-name #:fiber-parent #:fiber-children #:fiber-supervisor #:fiber-context #:fiber-scope #:fiber-resource-owner
                #:fiber-cancellation-token #:fiber-metadata #:fiber-status #:fiber-start #:fiber-join #:fiber-cancel #:fiber-result #:fiber-condition
                #:fiber-running-p #:fiber-completed-p #:fiber-failed-p #:fiber-cancelled-p #:fiber-execution-metadata #:current-fiber
                #:fiber-supervisor-p #:make-fiber-supervisor #:fiber-supervisor-id #:fiber-supervisor-fibers #:fiber-supervisor-failures #:fiber-supervisor-failure-limit
                #:fiber-supervisor-clear-failures #:fiber-supervisor-report-failure #:fiber-supervisor-cancel #:fiber-supervisor-wait
                #:+effect-type-service-call+ #:+effect-type-event-publish+ #:+effect-type-tool-execute+
                #:effect #:make-effect #:effect-id #:effect-type #:effect-payload #:effect-context #:effect-scope #:effect-cancellation-token
                #:effect-deadline #:effect-metadata #:effect-created-at #:make-service-call-effect #:make-event-publish-effect #:make-tool-execution-effect
                #:effect-handler #:effect-handler-id #:effect-handler-type #:effect-handler-description
                #:effect-handler-owner #:effect-handler-capabilities
                #:effect-handler-execution-requirements #:effect-handler-result-semantics
                #:effect-handler-error-semantics #:effect-handler-resource-ownership
                #:effect-handler-execute #:make-effect-handler
                #:effect-pipeline #:make-effect-pipeline #:effect-pipeline-register-handler
                #:effect-pipeline-unregister-handler #:effect-pipeline-handler #:effect-pipeline-handlers
                #:effect-pipeline-audit-records #:effect-pipeline-audit-limit
                #:effect-pipeline-audit-dropped-count #:effect-pipeline-audit-sink-errors
                #:effect-pipeline-clear-audit #:effect-pipeline-check-policy #:effect-pipeline-check-authorization
                #:effect-result #:effect-result-effect #:effect-result-status #:effect-result-value #:effect-result-condition #:effect-result-handler
                #:effect-result-context #:effect-result-audit-record #:effect-result-succeeded-p #:submit-effect
                #:effect-side-effect #:effect-handler-retry-policy #:effect-retry-eligible-p
                #:submit-effects-in-sequence #:submit-effects-in-parallel
                #:current-effect-cancellation-token #:effect-pipeline-active-effects
                #:effect-pipeline-active-effect-count #:effect-pipeline-cancel
                #:effect-pipeline-drain
                #:plugin-contribute #:plugin-contribution-validation-error #:plugin-provide-service #:plugin-listen-event #:service-handle-p #:service-handle-service-id #:service-handle-contract-version #:service-handle-required-p #:service-handle-owner-plugin-id #:service-handle-available-p #:service-handle-provider-id #:service-handle-resolve #:service-handle-report #:plugin-service-handles #:plugin-service-handle #:current-plugin-service-handle #:plugin-resolve-service #:plugin-transaction-operation #:plugin-transaction-plugin-id #:plugin-transaction-status
                #:plugin-transaction-condition #:plugin-transaction-rollback-errors #:plugin-transaction-owned-resources #:kernel-plugin-owned-resources #:invalid-context-metadata #:invalid-context-metadata-field #:invalid-context-metadata-value #:context-disposed #:context-disposed-context #:context-disposed-operation #:invalid-plugin-contribution #:invalid-plugin-contribution-namespace #:invalid-plugin-contribution-id #:invalid-plugin-contribution-reason #:invalid-kernel-state #:duplicate-plugin
                #:unknown-plugin #:kernel-stop-error #:kernel-stop-error-errors
                #:kernel-governance-denied #:kernel-governance-denied-operation
                #:kernel-governance-denied-plugin-id #:kernel-governance-denied-reason
                #:kernel-governance-denied-request #:kernel-failure #:kernel-failure-kernel
                #:kernel-failure-operation #:kernel-failure-reason #:kernel-failure-cause
                #:plugin-error-plugin #:plugin-dependency-error
                #:plugin-dependency-error-dependency #:plugin-dependency-error-dependencies #:plugin-dependency-not-started #:plugin-dependency-not-started-dependencies #:plugin-dependency-cycle #:plugin-dependency-cycle-plugin-ids
                #:plugin-has-dependents #:plugin-has-dependents-dependent-ids #:plugin-service-conflict #:plugin-service-conflict-service-id #:plugin-service-conflict-provider-ids #:plugin-service-conflict-reason #:plugin-service-cycle #:plugin-service-cycle-plugin-ids #:plugin-service-cycle-service-ids #:plugin-service-rebind-error #:plugin-service-rebind-error-service-ids #:plugin-service-rebind-error-consumer-ids #:plugin-service-rebind-error-reason #:plugin-id-mismatch #:plugin-id-mismatch-expected-id #:plugin-version-mismatch #:plugin-version-mismatch-dependency
                #:plugin-version-mismatch-actual-version #:plugin-version-mismatch-min-version #:plugin-version-mismatch-max-version #:invalid-plugin-configuration #:invalid-plugin-configuration-reason #:unknown-plugin-config-key #:unknown-plugin-config-key-key
                #:missing-plugin-config-key #:missing-plugin-config-key-key #:invalid-plugin-config-value #:invalid-plugin-config-value-key #:invalid-plugin-config-value-value #:invalid-plugin-config-value-expected-type
                #:invalid-plugin-config-spec #:invalid-plugin-descriptor #:invalid-plugin-descriptor-reason #:duplicate-plugin-descriptor #:unknown-plugin-descriptor #:plugin-load-error #:plugin-load-error-plugin-id
                #:plugin-load-error-system #:plugin-load-error-cause #:plugin-compatibility-error #:plugin-upgrade-error #:invalid-plugin-instance #:invalid-effect
                #:effect-error #:effect-handler-conflict #:effect-handler-conflict-effect-type #:effect-handler-conflict-existing-handler #:effect-handler-conflict-handler
                #:unknown-effect-handler #:unknown-effect-handler-type #:effect-denied #:effect-denied-effect #:effect-denied-reason
                #:effect-unauthorized #:effect-unauthorized-effect #:effect-unauthorized-reason #:effect-timeout #:effect-timeout-effect #:effect-timeout-seconds
                #:effect-cancelled #:effect-cancelled-effect #:effect-cancelled-reason
                #:event-handler-timeout #:event-handler-timeout-event-type
                #:event-handler-timeout-listener #:event-handler-timeout-timeout-seconds
                #:event-listener-timeout
                #:effect-drain-timeout #:effect-drain-timeout-plugin-id
                #:effect-drain-timeout-remaining-effects #:effect-drain-timeout-timeout-seconds
                #:fiber-error #:invalid-fiber #:invalid-fiber-reason
                #:fiber-cancelled #:fiber-cancelled-fiber #:fiber-cancelled-reason
                #:invalid-scope #:scope-disposed #:duplicate-scope-contribution #:missing-scope-contribution #:scope-disposal-error #:scope-disposal-error-scope
                #:scope-disposal-error-errors #:scope-cleanup-timeout #:scope-cleanup-timeout-scope #:scope-cleanup-timeout-operation #:scope-cleanup-timeout-timeout-seconds
                #:invalid-service-definition #:duplicate-service #:unknown-service #:missing-service-dependency #:missing-service-dependency-service-id
                #:missing-service-dependency-dependency #:service-dependency-cycle #:service-dependency-cycle-service-ids #:service-factory-error #:service-factory-error-service-id #:service-factory-error-cause
                #:invalid-event #:invalid-event-handler #:invalid-kernel-configuration
                #:plugin-transaction-error-operation #:plugin-transaction-error-plugin-id #:plugin-transaction-error-cause #:plugin-transaction-error-rollback-errors #:plugin-replace-error
                #:plugin-unload-error
                #:plugin-state-history #:plugin-manifest #:transition-plugin-state
                #:plugin-kernel-min-version #:plugin-kernel-max-version #:plugin-kernel-compatibility
                #:plugin-manifest-schema-version #:plugin-provided-services #:plugin-consumed-services
                #:plugin-published-events #:plugin-subscribed-events #:plugin-lifecycle-entry-points
                #:plugin-configuration-requirements #:plugin-capabilities #:plugin-permissions
                #:plugin-metadata #:plugin-manager #:make-plugin-manager #:plugin-manager-kernel
                #:plugin-manager-discover #:plugin-manager-register #:plugin-manager-resolve
                #:plugin-manager-initialize #:plugin-manager-activate #:plugin-manager-deactivate
                #:plugin-manager-stop #:plugin-manager-unload #:plugin-manager-restart
                #:plugin-manager-recover #:plugin-manager-list #:plugin-manager-find
                #:plugin-manager-health #:kernel-plugin-manager
                #:plugin-descriptor-kernel-compatibility #:plugin-descriptor-consumed-services
                #:plugin-descriptor-published-events #:plugin-descriptor-subscribed-events
                #:plugin-descriptor-lifecycle-entry-points
                #:plugin-descriptor-configuration-requirements #:plugin-descriptor-capabilities
                #:+supported-plugin-manifest-version+
                #:+default-plugin-lifecycle-entry-points+
                #:invalid-plugin-state-transition #:invalid-plugin-state-transition-from-state
                #:invalid-plugin-state-transition-to-state #:invalid-plugin-state-transition-operation
                #:plugin-shutdown-timeout #:plugin-shutdown-timeout-seconds
                #:plugin-shutdown-timeout-operation #:plugin-activation-blocked
                #:plugin-activation-blocked-service-ids #:plugin-activation-blocked-dependencies
                #:plugin-activation-blocked-reason #:plugin-recovery-error
                #:plugin-recovery-error-operation #:plugin-recovery-error-cause)
  (:import-from #:ailh-llm
                #:message #:make-message #:make-system-message #:make-developer-message #:make-user-message #:make-user-message-from-blocks
                #:make-assistant-message #:make-tool-message #:message-role #:message-content #:message-content-blocks #:message-tool-calls
                #:message-tool-call-id #:message-tool-name #:make-assistant-message-from-blocks #:content-block-kind #:content-block-text #:text-block
                #:make-text-block #:text-block-text #:reasoning-block #:make-reasoning-block #:reasoning-block-text #:image-block
                #:make-image-block #:image-block-uri #:image-block-media-type #:image-block-alt-text #:image-block-data #:file-block
                #:make-file-block #:file-block-uri #:file-block-media-type #:file-block-name #:file-block-size #:file-block-digest
                #:file-block-data #:make-audio-block #:audio-block-format #:audio-block-mode #:audio-block-transcript #:audio-block-duration
                #:audio-block-speaker-id #:audio-block-data #:make-video-frame #:video-frame-timestamp #:video-frame-metadata #:make-video-block
                #:video-block-frames #:make-document-block #:document-block-media-type #:document-block-filename #:document-block-text-extraction #:make-json-block
                #:json-block-value #:make-refusal-block #:refusal-block-text #:make-untrusted-text-block #:untrusted-text-block-text #:untrusted-text-block-source
                #:make-tool-result-block #:tool-result-block-tool-call-id #:tool-result-block-name #:tool-result-block-content #:tool-result-block-error-p #:tool-call-block
                #:make-tool-call-block #:tool-call-block-tool-call #:copy-content-block #:token-usage #:make-token-usage #:token-usage-prompt-tokens
                #:token-usage-completion-tokens #:token-usage-total-tokens #:make-completion-request #:completion-request-model #:completion-request-messages #:completion-request-temperature
                #:completion-request-max-tokens #:completion-request-tools #:completion-response #:make-completion-response #:completion-response-message #:completion-response-finish-reason
                #:completion-response-model #:completion-response-usage #:freeze-completion-request #:completion-request-digest #:stream-event #:stream-event-index
                #:stream-event-elapsed-seconds #:stream-event-kind #:block-start #:block-end #:text-delta #:make-text-delta #:text-delta-text #:text-delta-block-index
                #:make-block-start #:block-start-block-index #:block-start-block-type #:block-start-metadata #:make-block-end #:make-reasoning-delta
                #:reasoning-delta-block-index #:make-tool-call-delta #:tool-call-delta-tool-call-id #:tool-call-delta-tool-call-name #:tool-call-delta-arguments-delta #:usage-event
                #:make-usage-event #:usage-event-usage #:stream-finish #:make-stream-finish #:stream-finish-finish-reason #:stream-finish-usage
                #:stream-finish-error #:llm-stream #:llm-stream-next #:llm-stream-close #:llm-stream-cancel #:llm-cancellation-requested-p
                #:collect-llm-stream #:collect-llm-stream-accumulator #:make-stream-block-assembler #:stream-block-assembler-feed #:stream-block-assembler-blocks #:stream-block-assembler-finish
                #:make-assistant-stream-accumulator #:assistant-stream-accumulate #:assistant-stream-accumulator-events #:assistant-stream-accumulator-timing #:assistant-stream-accumulator-blocks #:assistant-stream-accumulator-terminal-p
                #:assistant-stream-accumulator-finish-reason #:assistant-stream-accumulator-usage #:assistant-stream-accumulator-message #:assistant-stream-accumulator-response #:llm-provider #:provider-id
                #:provider-complete #:provider-stream #:provider-registry #:make-provider-registry #:provider-registry-for-scope #:provider-registry-register
                #:provider-registry-find #:provider-registry-remove #:provider-registry-providers #:provider-registry-ids #:provider-registry-scope #:provider-registry-attach-scope
                #:context-provider-registry #:install-provider-registry #:resolve-provider #:retry-policy #:make-retry-policy #:retry-policy-max-attempts
                #:retry-policy-base-delay #:retry-policy-max-delay #:retry-policy-multiplier #:retry-policy-delay #:call-with-retry #:complete-with-context
                #:complete-once-with-context #:stream-with-context #:stream-once-with-context #:retryable-error-p #:map-provider-status
                #:make-provider-error #:fake-provider #:make-fake-provider #:fake-provider-calls #:fake-provider-clear-calls #:make-recording-provider
                #:recording-provider-calls #:recording-provider-fixture #:replay-provider #:make-replay-provider #:replay-provider-remaining #:replay-provider-rewind
                #:invalid-llm-message #:invalid-llm-message-reason #:invalid-completion-request #:invalid-completion-response #:invalid-stream-event #:invalid-retry-policy
                #:provider-registry-missing #:model-gateway-missing #:unknown-provider #:unknown-provider-id #:duplicate-provider #:duplicate-provider-id #:provider-error
                #:provider-error-provider-id #:provider-error-message #:provider-error-cause #:provider-error-status-code #:provider-error-kind #:provider-error-code
                #:provider-error-request-id #:provider-timeout-error #:provider-rate-limit-error #:provider-rate-limit-error-retry-after #:provider-transient-error #:provider-authentication-error
                #:provider-invalid-request-error #:provider-context-overflow-error #:provider-response-error #:provider-unexpected-error #:llm-stream-cancelled #:llm-stream-cancelled-provider-id
                #:llm-stream-cancelled-reason #:recorded-replay-mismatch #:recorded-replay-exhausted #:model-capability #:make-model-capability #:model-capability-model
                #:model-capability-context-window #:model-capability-supports-tools-p #:model-capability-supports-reasoning-p #:model-capability-supports-audio-p #:model-capability-supports-video-p #:model-capability-supports-documents-p
                #:model-capability-supports-system-prompt-p #:model-capability-supports-temperature-p #:model-capability-supports-max-tokens-p #:model-capability-supports-tool-choice-p #:model-capability-supports-parallel-tool-calls-p
                #:model-capability-feature-p #:model-capability-features #:model-capability-plist #:provider-model-capabilities #:provider-model-capability #:provider-config-summary
                #:provider-credential-available-p #:provider-capability-catalog #:invalid-model-route #:make-model-route-target #:routing-provider #:make-routing-provider
                #:make-routing-provider-from-config #:routing-provider-targets #:routing-provider-fallback-on #:routing-provider-default-model #:routing-provider-last-attempts #:install-model-route-from-config
                #:invalid-provider-config #:make-model-request-context #:request-context-kernel-context #:request-context-cancellation-token #:request-context-trace-id #:request-context-correlation-id #:call-with-model-request-fiber #:request-context-id #:model-request-context #:request-context-selected-provider #:request-context-selected-model #:request-context-attempts #:request-context-metadata
                #:request-context-usage #:request-context-usage-source #:request-context-cost #:request-context-finish-reason #:request-context-duration-seconds #:request-context-retry-count
                #:request-context-fallback-count #:request-context-stream-metrics #:request-context-ended-p #:model-request-context-data #:model-gateway #:make-model-gateway #:model-gateway-for-context
                #:model-gateway-name #:model-gateway-stats #:gateway-state #:gateway-complete #:gateway-stream #:gateway-resolve-model
                #:gateway-health #:gateway-close #:gateway-pricing #:gateway-stream-request-context #:context-model-gateway #:install-default-model-gateway #:make-function-middleware
                #:make-telemetry-middleware #:model-pricing #:make-model-pricing #:model-gateway-error #:model-capability-error #:model-capability-error-feature
                #:model-capability-error-model #:model-request-budget-error #:model-request-budget-error-kind #:model-request-budget-error-limit #:model-request-budget-error-observed
                #:stream-start #:stream-end #:stream-error-event #:stream-cancelled #:content-start #:content-end
                #:make-content-start #:make-content-end #:make-stream-start #:make-message-start #:make-message-end
                #:message-id #:message-name #:message-metadata #:message-extensions
                #:content-block-metadata #:content-block-extensions
                #:make-model-request #:make-model-response #:model-request #:model-response
                #:model-request-id #:model-request-messages #:model-request-model #:model-request-tools #:model-request-tool-choice
                #:model-request-response-format #:model-request-sampling #:model-request-limits #:model-request-modalities
                #:model-request-metadata #:model-request-extensions
                #:request-id #:request-messages #:request-model #:request-tools #:request-tool-choice #:request-response-format
                #:request-sampling #:request-limits #:request-modalities #:request-metadata #:request-extensions
                #:response-id #:response-model #:response-provider #:response-message #:response-finish-reason #:response-usage
                #:response-latency #:response-metadata #:response-extensions
                #:model-response-id #:model-response-model #:model-response-provider-id #:model-response-message
                #:model-response-finish-reason #:model-response-usage #:model-response-metadata #:model-response-extensions
                #:+model-finish-reasons+ #:+model-tool-choices+ #:+model-modalities+ #:+stream-finish-reasons+
                #:+sampling-parameter-keys+ #:+request-limit-keys+
                #:token-usage-input-tokens #:token-usage-output-tokens #:token-usage-cached-input-tokens
                #:token-usage-reasoning-tokens #:token-usage-audio-input-tokens #:token-usage-audio-output-tokens
                #:token-usage-image-input-tokens #:token-usage-estimated-p
                #:stream-event-request-id #:stream-event-sequence #:stream-event-timestamp #:stream-event-metadata
                #:event-request-id #:event-sequence #:event-timestamp #:event-metadata
                #:message-start #:message-end #:usage-update #:make-usage-update
                #:tool-call-start #:tool-call-complete #:make-tool-call-start #:make-tool-call-complete
                #:audio-delta #:make-audio-delta #:audio-transcript-delta #:make-audio-transcript-delta
                #:video-frame-event #:make-video-frame-event
                #:text-delta-event #:tool-call-delta-event #:usage-update-event #:stream-error-event
                #:model-stream #:stream-request-id #:stream-state #:stream-cancel-function #:stream-metadata
                #:stream-next #:cancel-stream #:close-stream #:event-error #:event-text #:event-usage #:event-tool-call-id
                #:provider-authorization-error #:provider-quota-exceeded-error #:provider-transport-error
                #:provider-internal-error #:provider-content-filter-error #:provider-unsupported-capability-error
                #:provider-parse-error #:provider-unavailable-error #:provider-server-error
                #:+model-error-categories+ #:model-error-category #:+provider-error-kinds+
                #:retry-policy-jitter #:retry-policy-retryable-errors #:retry-policy-respect-retry-after
                #:retry-policy-jittered-delay #:+retry-jitter-strategies+
                #:model-capabilities #:model-capability-supports-structured-output-p
                #:model-capability-input-modalities #:model-capability-output-modalities
                #:model-capability-input-modality-support #:model-capability-output-modality-support
                #:model-capability-sampling-parameters
                #:capabilities-input-modalities #:capabilities-output-modalities #:capabilities-tool-calling
                #:capabilities-structured-output #:capabilities-streaming #:capabilities-reasoning-output
                #:capabilities-context-window #:capabilities-max-output-tokens #:model-capability-modality-support
                #:validate-model-request
                #:provider-capabilities #:provider-health
                #:completion-request #:tool-result-block-metadata #:freeze-message)
  (:import-from #:ailh-llm-providers
                #:invalid-credential-reference #:credential-not-found #:credential-not-found-reference-label
                #:credential-provider-unavailable #:credential-reference-description #:credential-reference-label
                #:make-environment-credential-reference #:environment-credential-reference-variable
                #:make-named-credential-reference #:credential-provider #:credential-provider-resolve
                #:resolve-credential #:make-environment-credential-provider #:make-memory-credential-provider
                #:+credential-provider-service-contract-version+ #:install-credential-provider #:context-credential-provider
                #:credential-provider-core-plugin #:make-credential-provider-core-plugin
                #:credential-provider-plugin-provider
                #:make-http-request #:deepseek-default-model-capabilities
                #:anthropic-default-model-capabilities #:gemini-default-model-capabilities
                #:provider-diagnostics
                #:http-provider-base-url #:http-provider-model #:http-provider-credential-reference
                #:http-provider-credential-provider #:http-provider-attribution-headers #:http-provider-diagnostics
                #:deepseek-provider #:make-deepseek-provider #:openai-compatible-provider
                #:make-openai-compatible-provider #:anthropic-provider #:make-anthropic-provider
                #:gemini-provider #:make-gemini-provider
                #:anthropic-provider-plugin #:make-anthropic-provider-plugin
                #:gemini-provider-plugin #:make-gemini-provider-plugin
                #:make-provider-from-config #:install-provider-from-config)
  (:import-from #:ailh-management #:invalid-plugin-store #:plugin-store-error
                                 #:make-plugin-store #:plugin-store-descriptors
                                 #:plugin-store-find-descriptor #:plugin-install
                                 #:plugin-install-system #:plugin-remove #:plugin-why
                                 #:plugin-doctor #:plugin-reload #:plugin-restart
                                 #:plugin-store-upgrade)
  (:import-from #:ailh-observability
                #:observability-error #:invalid-otlp-config #:otlp-export-error #:make-otlp-exporter #:otlp-exporter-endpoint #:otlp-exporter-traces-endpoint #:otlp-exporter-metrics-endpoint
                #:otlp-export-events #:otlp-export-session-log #:otlp-trace-payload #:otlp-metrics-payload #:session-telemetry-summary #:otlp-export-traces
                #:otlp-export-metrics #:make-otlp-telemetry-exporter #:otlp-telemetry-span-payload #:otlp-telemetry-metrics-payload #:otlp-telemetry-logs-payload
                #:invalid-provenance-record #:invalid-cost-record #:invalid-observability-hook
                #:make-provenance-record #:provenance-record-id #:provenance-record-run-id #:provenance-record-source-type #:provenance-record-source-id
                #:provenance-record-source-version #:provenance-record-content-hash #:provenance-record-parent-references #:provenance-record-trust-level
                #:provenance-record-timestamp #:provenance-record-metadata #:provenance-record-data #:provenance-record-from-data #:provenance-record-attributes
                #:provenance-hook #:provenance-hook-id #:apply-provenance-hook #:make-function-provenance-hook #:normalize-provenance-hooks #:collect-provenance-records
                #:make-cost-record #:cost-record-id #:cost-record-run-id #:cost-record-operation-id #:cost-record-type #:cost-record-provider
                #:cost-record-quantity #:cost-record-unit #:cost-record-amount #:cost-record-currency #:cost-record-pricing-version
                #:cost-record-calculation-source #:cost-record-timestamp #:cost-record-metadata #:cost-record-data #:cost-record-from-data #:cost-record-attributes
                #:cost-hook #:cost-hook-id #:apply-cost-hook #:make-function-cost-hook #:normalize-cost-hooks #:collect-cost-records #:aggregate-cost-records)
  (:import-from #:ailh-orchestration
                #:subagent #:make-subagent #:subagent-id #:subagent-provider-id
                #:subagent-model #:subagent-system-prompt #:subagent-tool-registry #:subagent-scope #:subagent-tool-executor #:subagent-max-turns
                #:subagent-max-tool-calls #:subagent-temperature #:subagent-max-tokens #:subagent-retry-policy #:subagent-timeout #:subagent-run-result-subagent-id
                #:subagent-run-result-task #:subagent-run-result-status #:subagent-run-result-condition #:subagent-run-result-agent-run-result #:subagent-run-result-output #:subagent-run-result-stop-reason
                #:subagent-run-result-turns #:subagent-run-result-tool-call-count #:subagent-run-result-budget-exceeded-p #:subagent-run-result-agent #:subagent-run-result-context #:make-isolated-subagent-context
                #:run-subagent #:run-subagent-tasks #:subagent-run-result-name #:subagent-run-result-session-id #:subagent-run-result-depth #:subagent-run-result-forked-p
                #:task-result #:make-task-result #:task-result-status #:task-result-content
                #:task-result-artifacts #:task-result-metadata #:task-result-from-plist #:task-id #:task-status
                #:task-input #:task-assigned-agent-id #:task-parent-task-id #:task-blocked-by #:task-owner #:task-result-of
                #:task-error #:task-budget #:task-deadline #:task-created-at #:task-write-scopes #:task-revision
                #:task-metadata #:task-terminal-status-p #:valid-task-transition-p #:task-record-to-plist #:task-record-from-plist #:task-projection
                #:make-task-store #:task-store-create #:task-store-find #:task-store-tasks #:task-store-query #:task-store-update
                #:task-store-queue #:task-store-assign #:task-store-start #:task-store-wait #:task-store-pause #:task-store-resume
                #:task-store-block #:task-store-requeue #:task-store-complete #:task-store-fail #:task-store-cancel #:make-todo-item #:write-todos #:project-todos #:plan-mode-state #:plan-mode-p
                #:enter-plan-mode #:set-session-goal #:continue-session-goal #:complete-session-goal
                #:cancel-session-goal #:goal-continuation-message #:job-status #:job-result #:job-condition #:job-output-ring
                #:job-failed-p #:job-emit-output #:job-schedule-job-id #:job-schedule-due-at #:make-job-manager #:job-manager-register
                #:job-manager-find #:job-manager-run-job #:job-manager-schedule #:job-manager-schedules #:job-manager-run-due-jobs
                #:subagent-provider-ids #:managed-subagent-session-id #:managed-subagent-parent-name #:managed-subagent-depth #:managed-subagent-forked-from #:managed-subagent-status
                #:managed-subagent-result #:managed-subagent-session-handle #:managed-subagent-interrupted-p #:make-subagent-manager #:subagent-manager-providers #:subagent-manager-backend
                #:subagent-manager-active-count #:subagent-manager-names #:subagent-manager-session-ids #:subagent-manager-find #:subagent-manager-spawn #:subagent-manager-fork
                #:subagent-status #:subagent-wait #:subagent-cancel #:subagent-interrupt #:subagent-send-message
                #:invalid-subagent #:invalid-subagent-execution
                #:subagent-budget-exceeded #:subagent-budget-exceeded-kind #:subagent-budget-exceeded-limit #:subagent-budget-exceeded-used #:subagent-budget-exceeded-tool-id
                #:invalid-task #:invalid-task-transition #:unknown-task
                #:duplicate-task #:task-revision-conflict #:task-dependency-cycle #:invalid-planning-state #:invalid-job #:unknown-job
                #:duplicate-job #:unknown-subagent-provider #:subagent-capacity-exceeded #:subagent-depth-exceeded #:duplicate-managed-subagent #:make-orchestration-budget
                #:budget-id #:budget-parent #:budget-children #:budget-child #:budget-limit #:budget-used
                #:budget-remaining #:budget-deadline #:budget-expired-p #:budget-exceeded-p #:charge-budget #:check-budget
                #:budget-data #:orchestration-budget-exceeded #:orchestration-budget-exceeded-resource #:orchestration-budget-exceeded-limit #:orchestration-budget-exceeded-used #:orchestration-budget-exceeded-requested
                #:make-agent-descriptor #:agent-descriptor-id #:agent-descriptor-version #:agent-descriptor-capabilities #:agent-descriptor-tool-ids #:agent-descriptor-metadata
                #:agent-descriptor-content-hash #:agent-descriptor-data #:agent-descriptor-from-data #:agent-descriptor-valid-p #:make-agent-descriptor-registry #:register-agent-descriptor
                #:unregister-agent-descriptor #:find-agent-descriptor #:list-agent-descriptors #:discover-agent-descriptors #:agent-descriptor-registry-ids #:make-orchestration-message
                #:orchestration-message-id #:orchestration-message-kind #:orchestration-message-payload #:orchestration-message-timestamp #:orchestration-message-sequence #:orchestration-message-metadata
                #:message-subscription-id #:make-message-router #:message-router-subscribe #:message-router-unsubscribe #:message-router-publish #:message-router-history
                #:message-router-subscriptions #:make-delegation-context #:delegation-context-id #:delegation-context-parent #:delegation-context-root-id #:delegation-context-depth
                #:delegation-context-child #:delegation-context-can-delegate-p #:delegation-context-chain #:delegation-context-data #:request-handoff #:handoff-id
                #:handoff-from-agent #:handoff-to-agent #:handoff-context #:handoff-artifacts #:handoff-budget #:handoff-delegation-context
                #:handoff-status #:handoff-result #:handoff-history #:accept-handoff #:complete-handoff #:reject-handoff
                #:cancel-handoff #:project-handoffs #:make-orchestration-scheduler #:scheduler-history #:scheduler-plan #:scheduler-run-wave
                #:scheduler-run-task-graph #:supervisor-child-id #:supervisor-child-parent-id #:supervisor-child-task #:supervisor-child-depth #:supervisor-child-status
                #:supervisor-child-budget #:supervisor-child-cancellation-token #:supervisor-child-result #:supervisor-child-condition-text #:supervisor #:make-supervisor
                #:supervisor-id #:supervisor-cancellation-token #:supervisor-delegate #:supervisor-run-child #:supervisor-find-child #:supervisor-children
                #:supervisor-cancel #:project-supervisor-state #:restore-supervisor
                #:register-orchestration-persistence-codecs
                #:make-orchestration-coordinator #:coordinator-task-store
                #:coordinator-supervisor #:coordinator-cancellation-token #:coordinator-handoffs #:coordinator-submit-task #:coordinator-dispatch-task #:coordinator-run-ready-tasks
                #:coordinator-run-task-graph #:coordinator-cancel-task #:coordinator-cancel #:coordinator-record-agent-usage #:coordinator-report #:invalid-delegation-context
                #:delegation-depth-exceeded #:invalid-agent-descriptor #:duplicate-agent-descriptor #:unknown-agent-descriptor #:invalid-orchestration-message #:unknown-message-subscription
                #:invalid-handoff #:invalid-handoff-transition #:invalid-orchestration-scheduler #:invalid-supervisor #:duplicate-supervisor-child #:unknown-supervisor-child
                #:invalid-coordinator #:make-agent-result
                #:agent-result-id #:agent-result-task-id #:agent-result-agent-id #:agent-result-run-id #:agent-result-status #:agent-result-output
                #:agent-result-output-schema #:agent-result-artifacts #:agent-result-provenance #:agent-result-confidence #:agent-result-created-at #:agent-result-metadata
                #:agent-result-completed-p #:agent-result-to-plist #:agent-result-from-plist #:validate-agent-result #:validate-agent-results #:results-conflict-p
                #:resolve-result-conflicts #:aggregate-results #:shared-artifact-id #:shared-artifact-version #:shared-artifact-owner #:shared-artifact-access-policy
                #:shared-artifact-schema #:shared-artifact-provenance #:shared-artifact-trust-level #:shared-artifact-created-at #:shared-artifact-updated-at #:shared-artifact-content
                #:shared-artifact-metadata #:make-blackboard #:blackboard-id #:blackboard-default-access-policy #:blackboard-metadata #:blackboard-artifact
                #:blackboard-artifacts #:blackboard-snapshot #:blackboard-artifact-history #:blackboard-publish #:blackboard-update #:create-shared-context
                #:publish-task-artifact #:retrieve-task-artifact #:share-agent-context #:update-shared-context #:coordination-strategy #:make-sequential-coordination-strategy
                #:make-parallel-coordination-strategy #:make-hierarchical-coordination-strategy #:make-supervisor-worker-coordination-strategy #:make-debate-review-coordination-strategy #:make-blackboard-coordination-strategy #:make-dynamic-coordination-strategy
                #:coordination-strategy-name #:coordination-strategy-kind #:coordination-strategy-policy #:collect-coordination-results #:run-coordination-strategy #:agent-group-member
                #:make-agent-group-member #:agent-group-member-role #:agent-group-member-allowed-capabilities #:agent-group-member-communication-policy #:agent-group-member-task-assignment-policy #:agent-group-member-metadata
                #:agent-group-member-to-plist #:agent-group-member-from-plist #:make-agent-group #:create-agent-group #:agent-group-id #:agent-group-name
                #:agent-group-type #:agent-group-members #:agent-group-member-ids #:find-agent-group-member #:agent-group-coordinator #:agent-group-strategy
                #:agent-group-policy #:agent-group-metadata #:agent-group-state #:agent-group-revision #:agent-group-active-p #:agent-group-stopped-p
                #:agent-group-disposed-p #:valid-agent-group-transition-p #:add-agent-to-group #:remove-agent-from-group #:start-agent-group #:drain-agent-group
                #:stop-agent-group #:dispose-agent-group #:agent-group-report #:coordinate-agent-group #:make-agent-group-registry #:register-agent-group
                #:find-agent-group #:agent-group-registry-groups #:agent-group-registry-ids #:unregister-agent-group #:make-coordination-budget-feedback #:coordination-budget-feedback-snapshot
                #:coordination-budget-feedback-sync-execution-ledger #:coordinator-sync-execution-ledger #:project-agent-group #:restore-agent-group #:restore-blackboard
                #:project-coordination-run #:restore-coordination-run #:restore-coordination-runs #:invalid-blackboard #:unknown-blackboard-artifact #:blackboard-version-conflict
                #:blackboard-access-denied #:invalid-agent-result #:aggregation-conflict #:invalid-coordination #:agent-selection-denied #:agent-selection-denied-reason
                #:agent-selection-denied-agent-id #:agent-selection-denied-task-id #:agent-selection-denied-decision #:agent-selection-denied-denied-agent-ids #:invalid-agent-group #:duplicate-agent-group
                #:invalid-agent-group-transition)
  (:import-from #:ailh-orchestration
                #:subagent-run-result #:task-result-task-id #:task-record #:task-title
                #:task-description #:project-tasks #:task-store #:task-store-transition
                #:exit-plan-mode #:session-goal #:background-job #:job-id
                #:job-kind #:job-schedule #:job-manager #:job-manager-jobs
                #:subagent-provider #:local-subagent-provider #:subagent-provider-open-session #:subagent-provider-run
                #:subagent-provider-registry #:managed-subagent #:managed-subagent-name #:managed-subagent-provider-id
                #:managed-subagent-task #:managed-subagent-forked-p #:managed-subagent-scope #:managed-subagent-agent
                #:subagent-manager #:subagent-manager-max-active-subagents #:subagent-manager-max-depth #:subagent-manager-list
                #:subagent-lineage #:orchestration-error #:subagent-error #:unknown-managed-subagent
                #:orchestration-budget #:agent-descriptor #:agent-descriptor-name #:agent-descriptor-description
                #:agent-descriptor-supported-tasks #:orchestration-message #:message-router #:delegation-context
                #:handoff-request #:handoff-task #:handoff-metadata #:orchestration-scheduler
                #:supervisor-child #:project-supervisors #:orchestration-coordinator #:handoff-error
                #:agent-result #:shared-artifact #:blackboard #:make-coordination-strategy
                #:initialize-coordination #:plan-coordination #:dispatch-coordination #:aggregate-coordination-results
                #:finalize-coordination #:agent-group #:coordination-budget-feedback #:coordination-budget-feedback-record-execution-result
                #:evaluate-agent-selection-security #:authorize-agent-selection #:coordination-result-usage #:project-agent-groups
                #:project-blackboards #:project-coordination-runs #:+orchestration-scheduler-service-contract-version+ #:+subagent-manager-service-contract-version+
                #:orchestration-scheduler-core-plugin #:make-orchestration-scheduler-core-plugin #:subagent-manager-core-plugin #:make-subagent-manager-core-plugin
                #:+agent-message-types+ #:agent-message #:make-agent-message #:orchestration-message-sender
                #:orchestration-message-recipient #:orchestration-message-sender-agent-id #:orchestration-message-recipient-agent-id #:orchestration-message-message-type
                #:orchestration-message-session-id #:orchestration-message-group-id #:orchestration-message-conversation-id #:orchestration-message-recipient-group-id
                #:orchestration-message-correlation-id #:orchestration-message-causation-id #:orchestration-message-task-id #:orchestration-message-run-id
                #:orchestration-message-content-type #:orchestration-message-trust-level #:orchestration-message-expires-at #:orchestration-message-data
                #:orchestration-message-from-data #:message-router-register-agent #:message-router-register-group #:message-router-register-task-agent
                #:message-router-registered-agents #:message-router-dead-letters #:message-router-receipt #:message-router-inbox-count
                #:send-agent-message #:receive-agent-message #:route-agent-message #:acknowledge-agent-message
                #:retry-agent-message #:dead-letter-message #:subscribe-agent-messages #:unsubscribe-agent-messages
                #:project-agent-messages #:agent-descriptor-to-definition #:agent-definition-to-descriptor #:registry-agent-descriptor
                #:coordination-budget #:make-coordination-budget #:+budget-resources+ #:task-resource-requirements
                #:make-task-resource-requirements #:task-resource-requirements-data #:task-resource-requirements-from-data #:task-resource-requirements-model-class
                #:task-resource-requirements-max-model-concurrency #:task-resource-requirements-max-tool-concurrency #:task-resource-requirements-memory-budget #:task-resource-requirements-execution-profile
                #:task-resource-requirements-timeout #:task-resource-requirements-network-access #:task-assignment #:make-task-assignment
                #:task-assignment-id #:task-assignment-task-id #:task-assignment-agent-id #:task-assignment-assigned-at
                #:task-assignment-deadline #:task-assignment-capability-grants #:task-assignment-budget #:task-assignment-status
                #:task-assignment-idempotency-key #:task-assignment-metadata #:task-assignment-to-plist #:task-assignment-from-plist
                #:task-plan #:make-task-plan #:task-plan-id #:task-plan-root-task-id
                #:task-plan-tasks #:task-plan-dependencies #:task-plan-assignments #:task-plan-aggregation-policy
                #:task-plan-budget #:task-plan-metadata #:task-plan-status #:task-plan-to-plist
                #:task-plan-from-plist #:coordinator-assignments #:project-task-plans #:decompose-task
                #:validate-task-plan #:commit-task-plan #:create-task #:submit-task
                #:assign-task #:execute-task #:cancel-task #:retry-task
                #:get-task #:get-task-result #:coordinator-task-service #:coordinator-run-manager
                #:coordinator-tenant-id #:scheduler-max-concurrent #:scheduler-policy #:scheduler-max-concurrent-per-agent
                #:supervisor-policy #:supervisor-max-restarts #:supervisor-restart-backoff #:supervisor-child-restart-count
                #:supervisor-child-started-at #:supervisor-child-settled-at #:supervisor-detect-stuck-children #:supervisor-health
                #:+supervision-policies+ #:handoff-run-id #:handoff-capability-grants #:agent-handoff
                #:effective-delegated-capabilities #:check-capability-delegation #:tenant-isolation-allowed-p #:authorize-tenant-isolation
                #:validate-coordination-plan #:create-coordination-run #:execute-coordination #:suspend-coordination
                #:resume-coordination #:cancel-coordination #:coordination-status #:create-orchestration-run
                #:execute-orchestration-run #:make-run-manager-agent-executor #:agent-not-registered #:agent-not-registered-agent-id
                #:agent-not-registered-reason #:agent-unavailable #:agent-unavailable-agent-id #:agent-unavailable-reason
                #:task-dependency-error #:task-dependency-error-task-id #:task-dependency-error-dependency-id #:task-dependency-error-reason
                #:task-cycle-detected #:task-assignment-failed #:task-assignment-failed-task-id #:task-assignment-failed-agent-id
                #:task-assignment-failed-reason #:message-delivery-failed #:message-delivery-failed-message-id #:message-delivery-failed-reason
                #:message-expired #:message-expired-message-id #:message-expired-expires-at #:message-expired-now
                #:coordination-budget-exceeded #:delegation-denied #:delegation-denied-agent-id #:delegation-denied-reason
                #:delegation-denied-requested-capabilities #:handoff-failed #:handoff-failed-reason #:aggregation-failed
                #:aggregation-failed-reason #:agent-group-unavailable #:agent-group-unavailable-group-id #:agent-group-unavailable-reason
                #:task-result-invalid #:task-result-invalid-reason #:retry-task-assignment #:reassign-task
                #:skip-optional-task #:reduce-concurrency #:cancel-child-task #:escalate-to-coordinator
                #:request-human-approval #:abort-coordination
                #:agent-message-id #:agent-message-session-id #:agent-message-group-id #:agent-message-conversation-id
                #:agent-message-sender-agent-id #:agent-message-recipient-agent-id #:agent-message-recipient-group-id #:agent-message-message-type
                #:agent-message-correlation-id #:agent-message-causation-id #:agent-message-task-id #:agent-message-run-id
                #:agent-message-sequence #:agent-message-created-at #:agent-message-expires-at #:agent-message-content-type
                #:agent-message-payload #:agent-message-trust-level #:agent-message-metadata #:orchestration-message-created-at
                #:orchestration-error-run-id #:coordination-budget-max-child-tasks #:coordination-budget-max-agent-runs #:coordination-budget-max-model-requests
                #:coordination-budget-max-input-tokens #:coordination-budget-max-output-tokens #:coordination-budget-max-tool-calls #:coordination-budget-max-wall-clock
                #:coordination-budget-max-recursion-depth #:agent-descriptor-type #:agent-descriptor-input-schema #:agent-descriptor-output-schema
                #:agent-descriptor-resource-requirements #:define-agent-group)
  (:import-from #:ailh-skills
                #:context-skill-registry #:discover-skill-files #:duplicate-skill #:duplicate-skill-id
                #:inject-skill-catalog #:install-skill-loader #:install-skill-registry #:invalid-skill
                #:invalid-skill-descriptor #:invalid-skill-layer #:invalid-skill-selection #:load-skill-file
                #:load-skill-registry #:make-skill #:make-skill-catalog #:make-skill-layer #:skill-catalog-for-scope #:skill-catalog
                #:make-skill-registry #:render-skill-catalog #:render-skill-prompt
                #:resolve-skill #:select-skill #:select-skills #:skill
                #:skill-catalog-find #:skill-catalog-ids #:skill-catalog-layers #:skill-catalog-registry
                #:skill-catalog-reload #:skill-catalog-revision #:skill-description #:skill-id
                #:skill-instructions #:skill-keywords #:skill-layer-name #:skill-layer-priority
                #:skill-load-error #:skill-loader-tool-definition #:skill-metadata #:skill-name
                #:skill-registry #:skill-registry-attach-scope #:skill-registry-find #:skill-registry-ids
                #:skill-registry-missing #:skill-registry-register #:skill-registry-remove #:skill-registry-scope
                #:skill-registry-skills #:unknown-skill #:unknown-skill-id)
  (:import-from #:ailh-workflow
                #:duplicate-workflow #:duplicate-workflow-id #:duplicate-workflow-step #:duplicate-workflow-step-id
                #:duplicate-workflow-version #:invalid-workflow #:invalid-workflow-activity #:invalid-workflow-execution
                #:invalid-workflow-step #:invalid-workflow-template #:make-workflow #:make-workflow-activity
                #:make-workflow-registry #:make-workflow-step #:make-workflow-version #:make-workflow-version-registry
                #:project-workflow-run #:project-workflow-runs #:project-workflow-version-run #:render-workflow-prompt
                #:resume-workflow #:resume-workflow-version #:run-workflow #:run-workflow-version
                #:workflow #:workflow-activity-cycle #:workflow-activity-result-activity-id #:workflow-activity-result-attempts
                #:workflow-activity-result-output #:workflow-activity-result-status #:workflow-approval-denied #:workflow-approval-denied-reason
                #:workflow-cancelled #:workflow-description #:workflow-find-step #:workflow-id
                #:workflow-max-turns #:workflow-metadata #:workflow-registry-find #:workflow-registry-ids
                #:workflow-registry-register #:workflow-registry-remove #:workflow-registry-workflows #:workflow-run-result-condition
                #:workflow-run-result-final-output #:workflow-run-result-run-id #:workflow-run-result-step-results #:workflow-run-result-stop-reason
                #:workflow-run-result-structured-outputs #:workflow-run-result-workflow-id #:workflow-step-count #:workflow-step-description
                #:workflow-step-id #:workflow-step-max-turns #:workflow-step-metadata #:workflow-step-prompt
                #:workflow-step-result-agent-run-result #:workflow-step-result-condition #:workflow-step-result-index #:workflow-step-result-output
                #:workflow-step-result-prompt #:workflow-step-result-status #:workflow-step-result-step-id #:workflow-step-result-structured-output
                #:workflow-step-skill-id #:workflow-steps #:workflow-version-approval-decision #:workflow-version-content-hash
                #:workflow-version-data #:workflow-version-decide #:workflow-version-find #:workflow-version-from-data
                #:workflow-version-mismatch #:workflow-version-pin #:workflow-version-register #:workflow-version-registry-ids
                #:workflow-version-registry-remove #:workflow-version-registry-versions #:workflow-version-run-result-activity-results #:workflow-version-run-result-compensation-results
                #:workflow-version-run-result-definition-hash #:workflow-version-run-result-final-output #:workflow-version-run-result-outputs #:workflow-version-run-result-resume-at
                #:workflow-version-run-result-stop-reason #:workflow-version-run-result-structured-outputs #:workflow-version-run-result-version #:workflow-version-run-result-waiting-for
                #:workflow-version-run-result-waiting-kind #:workflow-version-run-result-workflow-id #:workflow-version-signal #:workflow-version-valid-p)
  (:import-from #:ailh-orchestration-runtime-protocol
                #:make-orchestration-runtime #:install-orchestration-runtime
                #:orchestration-tool-ids #:project-jobs #:project-orchestration-state
                #:run-orchestration-workflow #:resume-orchestration-workflow)
  (:import-from #:ailh-persistence
                #:invalid-persistence-config #:invalid-persistent-entity #:aggregate-version-mismatch #:event-sequence-conflict #:checkpoint-invalid #:checkpoint-incompatible
                #:definition-snapshot-conflict #:definition-snapshot-missing #:event-schema-invalid #:idempotency-conflict #:outbox-error #:runtime-lease-conflict #:runtime-lease-lost
                #:entity-id #:entity-version #:entity-created-at #:entity-updated-at #:make-persistent-record #:persistent-record-kind #:persistent-record-payload
                #:state-repository #:repository-get #:repository-save #:repository-delete #:repository-list #:repository-exists-p
                #:persist-state #:make-memory-state-repository #:make-file-state-repository #:runtime-lease-owner #:runtime-lease-epoch #:runtime-lease-heartbeat-at
                #:runtime-lease-expires-at #:runtime-lease-status #:make-memory-runtime-lease-store #:make-file-runtime-lease-store
                #:acquire-runtime-lease #:renew-runtime-lease #:release-runtime-lease
                #:current-runtime-lease #:runtime-lease-valid-p #:make-persistent-event #:persistent-event-id #:persistent-event-sequence #:persistent-event-event-type #:persistent-event-schema-version
                #:persistent-event-payload #:persistent-event-created-at #:event-store #:append-event #:get-event #:query-events
                #:get-event-position #:replay-events #:read-event-range #:upcast-event #:upcast-event-payload #:verify-event-chain
                #:make-memory-event-store #:make-session-event-store #:make-agent-checkpoint
                #:checkpoint-id #:checkpoint-run-id #:checkpoint-owner-id #:checkpoint-owner-type #:checkpoint-sequence-no #:checkpoint-definition-snapshot-id #:checkpoint-payload-hash #:checkpoint-payload
                #:checkpoint-status #:checkpoint-invalidated-reason #:checkpoint-store
                #:store-checkpoint-payload #:store-checkpoint-metadata #:load-checkpoint-payload #:load-checkpoint-metadata
                #:list-checkpoint-metadata #:verify-checkpoint-integrity #:mark-checkpoint-invalid #:delete-expired-checkpoints
                #:make-memory-checkpoint-store #:make-file-checkpoint-store
                #:make-definition-snapshot #:snapshot-id #:snapshot-content-hash #:snapshot-normalized-content #:create-definition-snapshot #:load-definition-snapshot
                #:find-definition-snapshot #:verify-definition-snapshot #:resolve-definition-dependencies #:make-memory-definition-snapshot-store #:make-file-definition-snapshot-store #:outbox-record
                #:outbox-record-id #:outbox-record-status #:outbox-record-attempts #:outbox-record-next-attempt-at #:outbox-record-locked-by
                #:outbox-record-locked-until #:outbox-record-published-at #:outbox-record-event-id #:outbox-record-destination
                #:make-memory-outbox-store #:enqueue-outbox #:outbox-pending #:claim-outbox #:mark-outbox-published #:mark-outbox-failed
                #:outbox-records #:outbox-count #:outbox-record-last-error #:inbox-record-status
                #:outbox-delivery-uncertain #:outbox-delivery-uncertain-reason
                #:make-outbox-dispatcher #:make-persistence-service-outbox-dispatcher
                #:make-outbox-inbox-handler #:dispatch-outbox
                #:persistence-service-outbox #:persistence-service-inbox
                #:persistence-service-idempotency-store #:persistence-service-reconciliation-service
                #:make-memory-inbox-store #:make-file-inbox-store
                #:inbox-receive #:find-inbox-record #:inbox-records #:inbox-process-once #:inbox-mark-processed #:inbox-mark-failed #:inbox-error
                #:idempotency-record-status #:idempotency-record-created-at #:idempotency-record-result #:make-memory-idempotency-store
                #:make-file-idempotency-store #:make-file-outbox-store
                #:idempotency-lookup #:idempotency-begin #:call-with-idempotency #:idempotency-records #:side-effect-record-id #:side-effect-record-idempotency-key
                #:side-effect-record-tool-call-id #:side-effect-record-status #:side-effect-record-evidence #:side-effect-record-result #:make-reconciliation-service
                #:make-file-reconciliation-service #:record-side-effect-intent #:side-effect-records #:find-side-effect-record
                #:unresolved-side-effects #:record-reconciliation-required #:side-effect-record-reconciliation-required-p #:persistence-now #:persistence-digest #:invalid-persistence-migration #:make-schema-migration #:schema-migration-version #:schema-migration-checksum #:schema-migration-checksum-for #:make-schema-migration-registry #:register-schema-migration #:find-schema-migration #:list-schema-migrations #:pending-schema-migrations #:verify-applied-schema-migrations
                #:call-with-transaction #:commit-state-transition #:make-persistence-service #:persistence-service-event-store #:persistence-service-state-repository #:register-state-repository
                #:make-memory-idempotency-store
                #:find-state-repository  #:install-persistence-service #:context-persistence-service #:find-incomplete-executions
                #:+incomplete-execution-statuses+
                #:persistence-codec-error #:persistence-codec-error-reason #:invalid-persistence-codec #:invalid-persistence-codec-reason
                #:duplicate-persistence-codec #:duplicate-persistence-codec-kind #:duplicate-persistence-codec-key
                #:duplicate-persistence-codec-version #:duplicate-persistence-codec-reason #:persistence-codec #:persistence-codec-kind
                #:persistence-codec-key #:persistence-codec-version #:persistence-codec-encoder #:persistence-codec-decoder
                #:persistence-codec-owner #:persistence-codec-metadata #:persistence-codec-registry #:make-persistence-codec-registry
                #:current-persistence-codec-registry #:with-persistence-codec-registry #:register-persistence-codec
                #:register-persistence-event-codec #:register-persistence-snapshot-codec #:find-persistence-codec
                #:find-persistence-event-codec #:find-persistence-snapshot-codec #:list-persistence-codecs #:persistence-codec-count
                #:encode-registered-persistence-value #:decode-registered-persistence-value #:persistent-event-data #:persistent-event-from-data
                #:persistence-session-adapter-p #:persistence-session-adapter-kind #:persistence-session-adapter-ids
                #:persistence-session-adapter-exists-p #:persistence-session-adapter-delete
                  #:persistence-session-backend-p
                #:persistence-session-backend-ids #:persistence-session-backend-exists-p
                #:persistence-session-read-events #:persistence-session-append-extension-event #:persistence-session-recover-backend
                #:persistence-session-event-record #:encode-persistent-event-payload #:decode-persistent-event-payload #:encode-definition-snapshot-content
                #:decode-definition-snapshot-content #:create-definition-snapshot-for-value)
  (:import-from #:ailh-recovery
                #:recovery-error #:create-checkpoint #:load-checkpoint #:latest-checkpoint #:validate-checkpoint
                #:restore-checkpoint #:invalidate-checkpoint #:checkpoint-store-list
                #:reconcile-side-effect #:reconciliation-decision #:reconcile-external-execution
                #:make-recovery-policy #:recovery-policy-value #:default-recovery-policy #:make-recovery-candidate
                #:recovery-candidate-id #:recovery-candidate-session-id #:recovery-candidate-decision #:recovery-candidate-metadata
                #:recovery-result-kind #:recovery-result-status #:recovery-result-metadata
                #:make-recovery-manager #:initialize-recovery-manager #:scan-incomplete-runs
                #:scan-incomplete-tasks #:scan-incomplete-workflows #:scan-incomplete-approvals
                #:validate-recovery-candidate #:select-recovery-checkpoint #:restore-agent-run
                #:recover-agent-run #:recover-task #:recover-workflow #:recover-approval
                #:run-recovery-cycle #:recovery-status #:recovery-runtime-epoch #:recovery-lease
                #:recovery-attempts #:recovery-last-report)
  (:import-from #:ailh-platform
                #:platform-timeout #:platform-unavailable #:invalid-platform-argument #:platform #:clock
                #:make-fake-platform #:default-native-platform #:with-platform #:fake-clock-advance
                #:fake-clock-sleeps #:fake-clock-now #:platform-now #:platform-universal-time #:platform-sleep
                #:platform-threading-supported-p #:fake-platform-timeout-function #:deadline #:make-platform-deadline
                #:deadline-expired-p #:deadline-remaining #:call-with-platform-timeout #:make-lock
                #:with-platform-lock #:with-lock #:make-atomic #:atomic-value #:atomic-swap #:atomic-compare-and-swap
                #:spawn-thread #:join-thread #:make-scheduler #:scheduler-submit #:scheduler-run-once
                #:scheduler-drain #:scheduler-wait #:scheduler-stop #:scheduler-pending-count #:scheduler-worker-count
                #:scheduler-stopped-p #:scheduler-task-completed-p #:scheduler-task-result #:scheduler-task-error
                #:make-fake-runtime-adapter #:current-runtime-adapter #:with-runtime-adapter
                #:runtime-implementation-name #:runtime-threading-supported-p #:host-program-supported-p
                #:utf8-string-to-octets #:utf8-octets-to-string #:utf8-octet-length #:environment-variable
                #:run-host-program #:cancel-cancellation-token #:cancellation-token #:cancellation-token-cancelled-p
                #:cancellation-token-reason #:make-cancellation-token
                #:cancellation-token-parent #:cancellation-token-children #:cancellation-token-register-callback
                #:check-cancellation-token #:platform-cancelled-token #:platform-cancelled-reason
                #:platform-fiber #:make-platform-fiber #:platform-fiber-id #:platform-fiber-name
                #:platform-fiber-status #:platform-fiber-start #:platform-fiber-join #:platform-fiber-cancel
                #:platform-fiber-cancelled-p #:platform-fiber-result #:platform-fiber-error
                #:platform-fiber-metadata #:platform-fiber-cancellation-token
                #:scheduler-task-cancelled-p)
  (:import-from #:ailh-plugin-hello
                #:+greet-event-type+ #:+greeting-service-contract-version+
                #:+greeting-service-id+
                #:format-greeting #:greeting-message #:greeting-service
                #:hello-plugin #:hello-plugin-greeting #:hello-plugin-service
                #:make-hello-plugin)
  (:import-from #:ailh-protocols
                #:protocol-control-error #:json-to-protocol-data #:protocol-data-to-json #:condition-to-json-rpc-error
                #:make-control-adapter #:control-adapter-service #:control-adapter-result #:sdk-server
                #:make-sdk-server #:sdk-serve-stream #:acp-server #:make-acp-server #:acp-serve-stream
                #:acp-server-sessions)
  (:import-from #:ailh-security
                #:invalid-security-request #:invalid-security-policy #:invalid-policy-decision #:capability-invalid #:capability-denied #:capability-expired
                #:capability-revoked #:capability-revoked-revocation-reason #:capability-revoked-ancestor-id #:capability-delegation-denied #:capability-delegation-denied-decision #:make-security-principal
                #:security-principal-id #:security-principal-kind #:security-principal-attributes #:make-security-request #:security-request-action #:security-request-resource
                #:security-request-tool-id #:security-request-data #:policy-decision #:make-policy-decision #:policy-decision-decision #:policy-decision-reason
                #:policy-decision-matched-rules #:policy-decision-obligations #:policy-decision-approval-required-p #:policy-decision-audit-level #:policy-decision-allowed-p #:policy-decision-denied-p #:policy-decision-indeterminate-p #:policy-decision-constraint #:policy-decision-data
                #:policy-decision-explanation #:make-security-policy #:+security-policy-event-type+ #:+security-approval-event-type+ #:security-manager #:make-security-manager #:security-manager-name #:security-manager-policies
                #:register-policy #:remove-policy #:find-policy #:evaluate-policy #:combine-policy-decisions #:explain-policy-decision #:default-security-manager
                #:capability #:make-capability #:capability-id #:capability-issuer #:capability-subject #:capability-resource
                #:capability-actions #:capability-constraints #:capability-issued-at #:capability-expires-at #:capability-delegation-policy #:capability-parent-id
                #:capability-revocation-id #:capability-revoked-p #:capability-revocation-reason #:capability-revocation-policy #:capability-metadata #:capability-constraint
                #:capability-active-p #:register-capability #:issue-capability #:find-capability #:list-capabilities #:revoke-capability
                #:delegate-capability #:validate-capability #:effective-capabilities #:register-capability-revocation-listener #:unregister-capability-revocation-listener
                #:install-security-manager #:context-security-manager #:install-default-security-manager #:security-manager-missing
                #:security-approval-request #:make-security-approval-request
                #:security-approval-request-request #:security-approval-request-decision
                #:security-approval-request-context #:security-approval-request-metadata
                #:security-approval-request-correlation-id
                #:security-approval-hook #:request-security-approval
                #:function-security-approval-hook #:make-function-security-approval-hook
                #:normalize-security-approval-hook
                #:security-governance-hook #:security-governance-hook-id
                #:apply-security-governance-hook
                #:make-function-security-governance-hook
                #:make-security-decision-pipeline #:authorize-security-request
                #:security-decision-result #:security-decision-result-request
                #:security-decision-result-initial-decision #:security-decision-result-decision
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
                #:security-audit-record-trace-data
                #:security-decision-result-trace-data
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
                #:security-decision-result-denied-p
                #:security-decision-result-data
                #:security-audit-record #:security-audit-record-correlation-id
                #:security-audit-record-outcome #:security-audit-record-data)
  (:import-from #:ailh-session
                #:session #:make-session #:session-id #:session-metadata #:session-messages #:session-steps
                #:session-message-count #:session-step-count #:session-from-agent #:session-summary #:describe-session
                #:restore-session-conversation #:restore-session-trace #:replay-session #:session-replay-session-id
                #:session-replay-metadata #:session-replay-conversation #:session-replay-trace
                #:encode-session-event #:decode-session-event #:encode-session-log #:decode-session-log
                #:session-backend #:open-session-handle #:session-backend-ids #:session-backend-exists-p
                #:session-backend-query #:session-backend-import-session #:session-backend-sync-count
                #:session-backend-append-count #:session-handle-id #:session-handle-metadata #:session-handle-log
                #:session-handle-generation #:session-handle-flushed-sequence #:session-handle-pending-count
                #:session-handle-closed-p #:session-handle-writable-p #:session-handle-torn-tail-p
                #:session-handle-recovered-p #:session-handle-flush-count
                #:session-handle-checkpoint-count #:session-handle-append-event #:session-handle-append-events
                #:session-handle-flush #:session-handle-checkpoint #:session-handle-materialize #:session-handle-close
                #:make-session-checkpoint-function
                #:session-handle-read-events #:session-handle-read-event-at #:session-fork #:session-handle-fork
                #:session-lineage #:session-handle-export-data #:session-handle-export-markdown
                #:make-memory-session-backend #:make-file-session-backend #:session-generation-id
                #:session-generation-metadata #:session-generation-log #:decode-session-generation
                #:session-log-tool-usage #:session-log-token-usage
                #:session-log-compaction-state #:project-session-log #:project-session-handle #:session-handle-search
                #:+compaction-state-metadata-key+ #:session-fixture-id #:session-fixture-metadata
                #:session-fixture-log #:session-fixture-provider-fixture #:capture-agent-session-fixture
                #:encode-session-fixture #:decode-session-fixture #:write-session-fixture
                #:load-session-fixture #:refresh-session-fixture #:session-fixture-replay
                #:make-fixture-replay-provider #:invalid-session-id #:invalid-session #:invalid-session-data
                #:invalid-session-store  #:unknown-session #:unknown-session-id
                #:session-persistence-error #:session-not-writable #:session-handle-closed #:session-write-locked
                #:session-already-exists
                #:invalid-session-query #:invalid-session-fixture
                #:session-replay-plugin-composition-report
                #:+session-plugin-composition-schema-version+
                #:+session-plugin-composition-metadata-key+
                #:session-plugin-composition-p #:validate-session-plugin-composition
                #:session-metadata-plugin-composition
                #:session-metadata-with-plugin-composition
                #:session-plugin-composition-report
                #:assert-session-plugin-composition-compatible
                #:invalid-session-plugin-composition
                #:session-plugin-composition-incompatible
                #:session-plugin-composition-incompatible-reason
                #:session-plugin-composition-incompatible-mismatches
                #:file-session-backend-directory
                #:session-backend-delete)
  (:import-from #:ailh-telemetry
                #:invalid-telemetry-record #:make-telemetry-context #:telemetry-context-trace-id #:telemetry-context-span-id #:telemetry-context-parent-span-id #:telemetry-context-correlation-id
                #:telemetry-context-session-id #:telemetry-context-agent-id #:telemetry-context-run-id #:telemetry-context-metadata #:telemetry-context-child #:telemetry-context-data
                #:with-telemetry-context #:make-telemetry-span #:make-telemetry-metric #:make-telemetry-log #:make-telemetry-collector #:telemetry-collector-spans
                #:telemetry-collector-metrics #:telemetry-collector-logs #:telemetry-collector-record-span #:telemetry-collector-record-metric #:telemetry-collector-record-log #:telemetry-collector-clear
                #:telemetry-collector-drop-counts #:telemetry-collector-health #:telemetry-collector-flush #:telemetry-collector-shutdown #:initialize-telemetry-exporter #:export-telemetry-spans
                #:export-telemetry-metrics #:export-telemetry-logs #:telemetry-exporter-health #:dispose-telemetry-exporter #:with-telemetry-collector #:record-telemetry-metric
                #:record-telemetry-log #:call-with-telemetry-span)
  (:import-from #:ailh-tools
                #:tool-definition-find-parameter #:validate-tool-arguments #:validate-tool-output
                #:project-tool-output #:tool-registry #:make-tool-registry #:tool-registry-for-scope #:tool-registry-register
                #:tool-registry-find #:tool-registry-remove #:tool-registry-definitions #:tool-registry-ids
                #:tool-registry-scope #:tool-registry-attach-scope #:make-tool-permission #:tool-permission-tool-id
                #:tool-permission-filesystem-read-roots #:tool-permission-filesystem-write-roots
                #:tool-permission-process-executables #:tool-permission-process-working-directories
                #:tool-permission-risk-level #:tool-permission-requires-approval-p #:approval-request
                #:make-approval-request #:approval-request-tool-call #:approval-request-definition
                #:approval-request-permission #:approval-request-arguments #:approval-request-correlation-id
                #:approval-request-execution-context #:approval-hook #:request-tool-approval #:function-approval-hook
                #:make-function-approval-hook #:function-approval-hook-function #:allow-all-approver
                #:deny-all-approver #:question-request #:question-request-prompt #:+tool-question-event-type+ #:question-hook #:make-tool-execution-context
                #:question-request-tool-call #:make-question-request #:request-user-question
                #:make-function-question-hook #:function-question-hook #:function-question-hook-function
                #:tool-question-error #:tool-question-error-tool-id #:tool-question-error-reason
                #:fail-closed-question-provider #:make-fail-closed-question-provider
                #:+tool-approval-provider-service-contract-version+
                #:+question-provider-service-contract-version+
                #:context-tool-approval-provider #:context-question-provider
                #:tool-hook-provider-plugin #:tool-approval-provider-plugin
                #:question-provider-plugin #:make-tool-approval-provider-plugin
                #:make-question-provider-plugin
                #:tool-execution-context-context #:tool-execution-context-definition
                #:tool-execution-context-permission #:tool-execution-context-question-hook
                #:tool-execution-context-sandbox-policy
                #:tool-execution-context-sandbox-enforcement #:tool-execution-context-timeout
                #:tool-execution-context-security-decision #:tool-execution-context-scope #:tool-executor #:make-tool-executor #:tool-executor-effect-pipeline #:tool-executor-enable-effect-pipeline #:tool-executor-event-bus
                #:tool-executor-register #:tool-executor-unregister #:tool-executor-find #:tool-executor-ids
                #:tool-executor-register-permission #:tool-executor-find-permission #:tool-executor-remove-permission
                #:tool-executor-permissions #:tool-executor-approval-hook #:tool-executor-set-approval-hook
                #:tool-executor-question-hook #:tool-executor-set-question-hook
                #:tool-executor-set-approval-policy #:tool-executor-set-sandbox #:tool-executor-metrics
                #:tool-executor-security-manager #:tool-executor-execution-service #:execute-tool-call
                #:freeze-tool-arguments #:sandbox-policy #:make-sandbox-policy #:sandbox-policy-mode
                #:sandbox-policy-workspace-roots #:sandbox-policy-additional-roots #:sandbox-policy-allow-network-p
                #:sandbox-policy-summary #:sandbox-authorize-path #:sandbox-backend #:sandbox-backend-name
                #:sandbox-backend-available-p #:sandbox-backend-enforcement #:sandbox-backend-wrap-command
                #:make-unavailable-sandbox-backend #:make-macos-seatbelt-sandbox-backend
                #:make-linux-bwrap-sandbox-backend #:make-windows-restricted-token-sandbox-backend
                #:make-platform-sandbox-backend #:read-tool-file #:write-tool-file #:tool-process-result
                #:tool-process-result-exit-code #:tool-process-result-stdout #:tool-process-result-stderr
                #:tool-process-result-stdout-truncated-p #:prepare-tool-process #:run-tool-process
                #:make-local-process-execution-service #:invalid-tool-arguments #:invalid-tool-arguments-tool-id
                #:invalid-tool-arguments-arguments #:invalid-tool-arguments-reason #:invalid-tool-handler
                #:duplicate-tool #:duplicate-tool-id #:unknown-tool #:unknown-tool-id #:duplicate-tool-handler
                #:unknown-tool-handler #:unknown-tool-handler-id #:invalid-tool-permission #:duplicate-tool-permission
                #:duplicate-tool-permission-id #:invalid-tool-approval-hook #:tool-approval-denied
                #:tool-approval-denied-tool-id #:tool-approval-denied-reason #:tool-permission-denied
                #:tool-permission-denied-tool-id #:tool-permission-denied-operation #:tool-permission-denied-target
                #:tool-permission-denied-reason #:security-policy-denied #:security-policy-denied-decision
                #:tool-process-error #:tool-process-error-tool-id #:tool-process-error-reason #:invalid-tool-output
                #:invalid-tool-pipeline #:tool-guard-denied #:tool-guard-denied-guard #:tool-guard-denied-tool-id
                #:tool-guard-denied-reason #:tool-timeout-error #:tool-timeout-error-timeout
                #:tool-timeout-error-reason #:tool-execution-cancelled #:tool-execution-cancelled-reason
                #:tool-outcome-unknown #:tool-outcome-unknown-cause #:invalid-sandbox-policy #:sandbox-unavailable
                #:sandbox-denied)
  (:import-from #:ailh-ir
                #:invalid-tool-call #:invalid-tool-definition #:invalid-tool-parameter #:make-tool-call
                #:make-tool-definition #:make-tool-parameter #:tool-call #:tool-call-arguments #:tool-call-id
                #:tool-call-name #:tool-definition-concurrency-safety #:tool-definition-content-projector
                #:tool-definition-description #:tool-definition-host-mode #:tool-definition-id
                #:tool-definition-output-type #:tool-definition-output-validator #:tool-definition-parameters
                #:tool-definition-side-effect-p #:tool-definition-timeout #:tool-parameter-default
                #:tool-parameter-default-supplied-p #:tool-parameter-description #:tool-parameter-name
                #:tool-parameter-required-p #:tool-parameter-type)
  (:import-from #:ailh-services #:make-headless-profile #:service-attachment-complete
                               #:service-ingest-attachments
                               #:headless-profile-composition
                               #:headless-profile-context
                               #:headless-profile-effective-plist
                               #:headless-profile-id #:headless-profile-kernel
                               #:headless-profile-max-turns #:headless-profile-model
                               #:headless-profile-plane
                               #:headless-profile-provider-id
                               #:headless-profile-runtime
                               #:headless-profile-bootstrap-host
                               #:headless-profile-path
                               #:headless-profile-session-backend
                               #:invalid-cli-arguments #:invalid-headless-profile
                               #:load-headless-profile #:close-service-hosts
                               #:application-mode-required-services
                               #:application-service-mode-services
                               #:application-service-resolve-host-service
                               #:+management-profile-keys+
                               #:+profile-file-model-keys+ #:+profile-keys+
                               #:+runtime-profile-keys+ #:composition-profile-dump
                               #:context-runtime-tool-executor
                               #:context-runtime-tool-registry
                               #:default-profile-config-dump #:format-health-report
                               #:format-plugin-report
                               #:headless-profile-composition-manager
                               #:headless-profile-composition-plan
                               #:headless-profile-lock-manifest
                               #:invalid-management-profile #:invalid-runtime-config
                               #:load-profile #:make-headless-composition-manager
                               #:make-runtime #:make-runtime-config
                               #:management-health-error #:management-health-report
                               #:profile-config-schema #:profile-configuration-dump
                               #:profile-configuration-names #:read-safe-profile-file
                               #:resolve-profile #:runtime #:runtime-run-manager #:runtime-agent-registry
                               #:runtime-attachment-store #:runtime-budget-registry
                               #:runtime-close #:runtime-closed-p
                               #:runtime-compaction-policy #:runtime-config
                               #:runtime-config-additional-roots
                               #:runtime-config-allow-network-p
                               #:runtime-config-approval-policy
                               #:runtime-config-artifact-directory
                               #:runtime-config-attachment-directory
                               #:runtime-config-attachment-max-file-bytes
                               #:runtime-config-attachment-max-files
                               #:runtime-config-attachment-max-image-bytes
                               #:runtime-config-attachment-max-total-bytes
                               #:runtime-config-disabled-tools
                               #:runtime-config-effective-plist
                               #:runtime-config-enabled-tools
                               #:runtime-config-from-profile-plist
                               #:runtime-config-id
                               #:runtime-config-instruction-filenames
                               #:runtime-config-instruction-max-file-bytes
                               #:runtime-config-instruction-max-total-bytes
                               #:runtime-config-run-code
                               #:runtime-config-sandbox-mode #:runtime-config-schema
                               #:runtime-config-subagent-max-active
                               #:runtime-config-subagent-max-depth
                               #:runtime-config-terminal
                               #:runtime-config-time-context
                               #:runtime-config-workspace-directory
                               #:runtime-config-workspace-root
                               #:runtime-config-worktrees #:runtime-content-store
                               #:runtime-context #:runtime-create-agent
                               #:runtime-diagnostics #:runtime-effective-config
                               #:runtime-execution #:runtime-execution-service
                               #:runtime-health-report #:runtime-lsp-manager
                               #:runtime-make-agent-factory #:runtime-mcp-manager
                               #:runtime-model-gateway #:runtime-model-report
                               #:runtime-orchestration #:runtime-orchestration-report
                               #:runtime-prompt-registry #:runtime-prompt-report
                               #:runtime-register-job #:runtime-register-workflow
                               #:runtime-reload-all #:runtime-reload-lsp
                               #:runtime-reload-mcp #:runtime-reload-skill-catalog
                               #:runtime-security-manager #:runtime-skill-catalog
                               #:runtime-skill-text #:runtime-spill-policy
                               #:runtime-subagent-manager #:runtime-tool-executor
                               #:runtime-tool-registry
                               #:runtime-workspace-instruction-loader
                               #:shipped-profile-configurations
                               #:time-context-config-effective-plist
                               #:time-context-prompt-text #:validate-profile-plist)
  (:import-from #:ailh-transport
                #:http-header-value #:http-request-body #:http-request-headers #:http-request-method
                #:http-request-url #:http-response #:http-transport #:http-transport-error #:http-transport-send
                #:json-rpc-client-notifications #:json-rpc-client-read-response #:json-rpc-encode-line
                #:json-rpc-error #:json-rpc-error-code #:json-rpc-invalid-request #:json-rpc-message-id
                #:json-rpc-message-kind #:json-rpc-message-method #:json-rpc-message-params #:json-rpc-message-result
                #:json-rpc-parse-error #:json-rpc-read-message #:make-curl-http-transport #:make-json-rpc-client
                #:make-json-rpc-error #:make-json-rpc-notification #:make-json-rpc-request #:make-json-rpc-result
                #:parse-json-rpc-message #:redact-secret #:redact-secrets)
  (:documentation "FiveAM test suite package for ailh.")
  (:export #:run-tests #:make-m21-fake-provider-plugin))
