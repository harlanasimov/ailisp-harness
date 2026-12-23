(defpackage #:ailh-orchestration
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:context
                #:make-context
                #:context-get
                #:context-set
                #:compare-versions
                #:scope
                #:scope-find
                #:scope-effective-entries
                #:scope-register
                #:scope-child
                #:scope-disposed-p
                #:scope-dispose)
  (:import-from #:ailh-definition-registry
                #:+definition-default-version+
                #:definition-descriptor-of
                #:make-definition-descriptor)
  (:import-from #:ailh-security
                #:security-manager
                #:security-request
                #:security-principal
                #:security-approval-hook
                #:security-approval-request
                #:security-approval-request-correlation-id
                #:request-security-approval
                #:make-security-request
                #:evaluate-policy
                #:make-security-decision-pipeline
                #:authorize-security-request
                #:security-decision-result
                #:security-decision-result-initial-decision
                #:security-decision-result-decision
                #:security-decision-result-approval-required-p
                #:security-decision-result-approval-resolved-p
                #:security-decision-result-approval-approved-p
                #:security-decision-result-approval-reason
                #:security-decision-result-correlation-id
                #:security-decision-result-allowed-p
                #:security-decision-result-denied-p
                #:policy-decision-allowed-p
                #:policy-decision-denied-p
                #:policy-decision-approval-required-p
                #:policy-decision-reason
                #:policy-decision-data
                #:policy-decision-constraint
                #:security-manager-name)
  (:import-from #:ailh-execution-core
                #:execution-usage-ledger
                #:execution-usage-ledger-records
                #:execution-usage-ledger-agent-usage
                #:execution-usage-ledger-principal-usage
                #:execution-usage-ledger-snapshot
                #:execution-result-usage)
  (:import-from #:ailh-tools
                #:tool-executor
                #:make-tool-executor
                #:tool-registry
                #:make-tool-registry
                #:tool-registry-register
                #:make-tool-definition
                #:make-tool-parameter
                #:tool-definition-id
                #:tool-call
                #:tool-call-name
                #:tool-registry-definitions
                #:tool-registry-scope
                #:tool-registry-find
                #:tool-registry-ids
                #:tool-execution-context-agent
                #:tool-execution-context-context
                #:tool-execution-context-cancellation-token
                #:make-tool-permission
                #:tool-executor-register
                #:tool-executor-register-permission
                #:execute-tool-call)
  (:import-from #:ailh-llm
                #:message
                #:make-user-message
                #:message-content
                #:retry-policy
                #:make-retry-policy
                #:context-provider-registry
                #:provider-registry-providers
                #:provider-registry-missing
                #:make-provider-registry
                #:install-provider-registry)
  (:import-from #:ailh-agent
                #:agent
                #:make-agent
                #:run-agent
                #:agent-run-result
                #:agent-run-result-final-message
                #:agent-run-result-stop-reason
                #:agent-run-result-turns
                #:agent-conversation
                #:conversation-append-message
                #:agent-event-log
                #:agent-provider-id
                #:agent-model
                #:make-system-message
                #:make-message-event
                #:make-instruction-event
                #:instruction-event-source
                #:instruction-event-metadata
                #:instruction-event-supersedes
                #:session-event-sequence
                #:instruction-event
                #:extension-event
                #:make-extension-event
                #:extension-event-kind
                #:extension-event-data
                #:extension-event-source
                #:session-log
                #:make-session-log
                #:session-log-append
                #:session-log-events
                #:session-log-length
                #:session-log-model-messages
                #:cancellation-token
                #:make-cancellation-token
                #:cancel-cancellation-token
                #:cancellation-token-cancelled-p
                #:cancellation-token-reason
                #:agent-cancelled
                #:tool-execution-cancelled
                #:agent-run-result-final-message
                #:agent-run-result-stop-reason
                #:agent-run-result-turns)
  (:import-from #:ailh-session
                #:session-handle
                #:make-session-checkpoint-function
                #:session-handle-log
                #:session-handle-append-event
                #:session-handle-flush
                #:session-handle-close
                #:session-handle-id
                #:session-handle-metadata
                #:session-handle-closed-p
                #:open-session-handle
                #:session-fork
                #:session-backend-exists-p
                #:session-lineage
                #:session-backend
                #:memory-session-backend
                #:make-memory-session-backend)
  (:import-from #:ailh-persistence
                #:current-persistence-codec-registry
                #:register-persistence-event-codec
                #:register-persistence-snapshot-codec)
  (:import-from #:ailh-platform
                #:platform-sleep
                #:platform-now
                #:make-platform-deadline
                #:deadline-expired-p
                #:deadline-remaining
                #:spawn-thread
                #:platform-threading-supported-p
                #:join-thread
                #:platform-monotonic-seconds
                #:call-with-platform-timeout
                #:platform-timeout
                #:make-lock
                #:with-lock)
  (:documentation "Skills, workflow definitions/execution, and bounded subagent orchestration.")
  (:export
   ;; Skills
   #:skill #:make-skill #:skill-id #:skill-name
   #:skill-description #:skill-instructions #:skill-keywords #:skill-metadata
   #:skill-registry #:make-skill-registry #:skill-registry-register #:skill-registry-find
   #:skill-registry-remove #:skill-registry-skills #:skill-registry-ids #:skill-registry-scope
   #:skill-registry-attach-scope #:resolve-skill #:select-skill #:select-skills
   #:render-skill-prompt #:load-skill-file #:discover-skill-files #:load-skill-registry
   #:+skill-registry-context-key+ #:context-skill-registry #:install-skill-registry
   ;; Workflows
   #:workflow-step #:make-workflow-step #:workflow-step-id #:workflow-step-description
   #:workflow-step-prompt #:workflow-step-skill-id #:workflow-step-max-turns #:workflow-step-metadata
   #:workflow #:make-workflow #:workflow-id #:workflow-description
   #:workflow-steps #:workflow-metadata #:workflow-max-turns #:workflow-find-step
   #:workflow-step-count #:workflow-registry #:make-workflow-registry #:workflow-registry-register
   #:workflow-registry-find #:workflow-registry-remove #:workflow-registry-workflows #:workflow-registry-ids
   #:render-workflow-prompt #:workflow-step-result #:workflow-step-result-step-id #:workflow-step-result-index
   #:workflow-step-result-prompt #:workflow-step-result-output #:workflow-step-result-agent-run-result #:workflow-step-result-status
   #:workflow-step-result-condition #:workflow-run-result #:workflow-run-result-workflow-id #:workflow-run-result-stop-reason
   #:workflow-run-result-step-results #:workflow-run-result-final-output #:workflow-run-result-condition #:run-workflow
   ;; Subagents
   #:subagent #:make-subagent #:subagent-id #:subagent-provider-id
   #:subagent-model #:subagent-system-prompt #:subagent-tool-registry #:subagent-scope
   #:subagent-tool-executor #:subagent-max-turns #:subagent-max-tool-calls #:subagent-temperature
   #:subagent-max-tokens #:subagent-retry-policy #:subagent-timeout #:subagent-run-result
   #:subagent-run-result-subagent-id #:subagent-run-result-task #:subagent-run-result-status #:subagent-run-result-condition
   #:subagent-run-result-agent-run-result #:subagent-run-result-output #:subagent-run-result-stop-reason #:subagent-run-result-turns
   #:subagent-run-result-tool-call-count #:subagent-run-result-budget-exceeded-p #:subagent-run-result-agent #:subagent-run-result-context
   #:make-isolated-subagent-context #:run-subagent #:run-subagent-tasks #:subagent-run-result-name
   #:subagent-run-result-session-id #:subagent-run-result-depth #:subagent-run-result-forked-p
   ;; M15 skills catalog
   #:skill-layer #:make-skill-layer #:skill-layer-name #:skill-layer-directory
   #:skill-layer-priority #:skill-catalog #:make-skill-catalog #:skill-catalog-layers
   #:skill-catalog-registry #:skill-catalog-revision #:skill-catalog-add-layer #:skill-catalog-remove-layer
   #:skill-catalog-reload #:skill-catalog-skills #:skill-catalog-ids #:skill-catalog-find
   #:skill-catalog-layer-of #:render-skill-catalog #:skill-catalog-injected-p #:inject-skill-catalog
   #:invalidate-skill-catalog-visibility #:skill-loader-tool-definition #:install-skill-loader #:make-skill-loader-executor
   ;; M15 workflows durable
   #:workflow-step-result-structured-output #:workflow-run-result-run-id #:workflow-run-result-structured-outputs #:workflow-extension-events
   #:project-workflow-runs #:project-workflow-run #:resume-workflow
   ;; M15 task DAG and RFC-0003 task lifecycle
   #:task-result #:make-task-result #:task-result-task-id #:task-result-status
   #:task-result-content #:task-result-artifacts #:task-result-metadata #:task-result-from-plist
   #:task-record #:task-id #:task-description #:task-status
   #:task-state #:task-input #:task-assigned-agent-id #:task-parent-task-id
   #:task-blocked-by #:task-owner #:task-result-of #:task-error
   #:task-budget #:task-deadline #:task-created-at #:task-write-scopes
   #:task-revision #:task-metadata #:task-terminal-status-p #:valid-task-transition-p
   #:task-record-to-plist #:task-record-from-plist #:project-tasks #:task-projection
   #:task-store #:make-task-store #:task-store-create #:task-store-find
   #:task-store-tasks #:task-store-query #:task-store-update #:task-store-transition
   #:task-store-queue #:task-store-assign #:task-store-start #:task-store-wait
   #:task-store-pause #:task-store-resume #:task-store-block #:task-store-requeue
   #:task-store-complete #:task-store-fail #:task-store-cancel #:task-tool-definitions
   #:make-task-tool-executor
   ;; M15 planning and background jobs
   #:make-todo-item #:write-todos #:project-todos #:plan-mode-state
   #:plan-mode-p #:enter-plan-mode #:exit-plan-mode #:planning-tool-definitions
   #:planning-tool-handlers #:session-goal #:set-session-goal #:continue-session-goal
   #:complete-session-goal #:cancel-session-goal #:goal-continuation-message #:background-job
   #:job-id #:job-status #:job-result #:job-condition
   #:job-output-ring #:job-failed-p #:job-emit-output #:job-schedule
   #:job-schedule-job-id #:job-schedule-due-at #:job-manager #:make-job-manager
   #:job-manager-register #:job-manager-find #:job-manager-run-job #:job-manager-schedule
   #:job-manager-schedules #:job-manager-run-due-jobs #:job-tool-definitions #:job-tool-handlers
   ;; M23 productization
   #:+orchestration-runtime-context-key+ #:context-orchestration-runtime #:install-orchestration-runtime #:orchestration-runtime
   #:make-orchestration-runtime #:orchestration-runtime-skill-catalog #:orchestration-runtime-workflow-registry #:orchestration-runtime-subagent-manager
   #:orchestration-runtime-tool-registry #:orchestration-runtime-tool-executor #:orchestration-runtime-workflow-agent-factory #:orchestration-runtime-report
   #:orchestration-reload-skill-catalog #:orchestration-inject-skill-catalog #:orchestration-register-job #:orchestration-run-due-jobs
   #:orchestration-session-state-for #:orchestration-session-job-manager #:orchestration-tool-definitions #:orchestration-tool-ids
   #:orchestration-tool-id-p #:orchestration-register-tools #:project-jobs #:project-subagents
   #:project-orchestration-state #:load-workflow-file #:load-workflow-registry #:run-orchestration-workflow
   #:resume-orchestration-workflow #:orchestration-workflow-result-summary #:orchestration-runtime-subagent-list #:orchestration-cancel-subagent
   #:orchestration-interrupt-subagent #:orchestration-skill-text #:orchestration-register-workflow
   ;; M15 managed subagents
   #:subagent-provider #:local-subagent-provider #:subagent-provider-id #:subagent-provider-open-session
   #:subagent-provider-run #:subagent-provider-registry #:subagent-provider-ids #:managed-subagent
   #:managed-subagent-session-id #:managed-subagent-parent-name #:managed-subagent-depth #:managed-subagent-forked-from
   #:managed-subagent-status #:managed-subagent-result #:managed-subagent-session-handle #:managed-subagent-interrupted-p
   #:subagent-manager #:make-subagent-manager #:subagent-manager-providers #:subagent-manager-backend
   #:subagent-manager-active-count #:subagent-manager-list #:subagent-manager-names #:subagent-manager-session-ids
   #:subagent-manager-find #:subagent-manager-spawn #:subagent-manager-fork #:subagent-status
   #:subagent-wait #:subagent-cancel #:subagent-interrupt #:subagent-send-message
   #:subagent-lineage
   ;; Conditions
   #:orchestration-error #:skill-error #:invalid-skill #:duplicate-skill
   #:duplicate-skill-id #:unknown-skill #:unknown-skill-id #:skill-registry-missing
   #:invalid-skill-descriptor #:skill-load-error #:invalid-skill-selection #:workflow-error
   #:invalid-workflow #:invalid-workflow-step #:duplicate-workflow #:duplicate-workflow-id
   #:duplicate-workflow-step #:duplicate-workflow-step-id #:invalid-workflow-template #:invalid-workflow-execution
   #:subagent-error #:invalid-subagent #:invalid-subagent-execution #:subagent-budget-exceeded
   #:subagent-budget-exceeded-kind #:subagent-budget-exceeded-limit #:subagent-budget-exceeded-used #:subagent-budget-exceeded-tool-id
   #:invalid-skill-layer #:workflow-approval-denied #:workflow-approval-denied-reason #:workflow-cancelled
   #:task-error #:invalid-task #:invalid-task-transition #:unknown-task
   #:duplicate-task #:task-revision-conflict #:task-dependency-cycle #:invalid-planning-state
   #:invalid-job #:unknown-job #:duplicate-job #:unknown-subagent-provider
   #:subagent-capacity-exceeded #:subagent-depth-exceeded #:unknown-managed-subagent #:duplicate-managed-subagent
   ;; M35 budgets and deadlines
   #:orchestration-budget #:make-orchestration-budget #:budget-id #:budget-parent
   #:budget-children #:budget-child #:budget-limit #:budget-used
   #:budget-remaining #:budget-deadline #:budget-expired-p #:budget-exceeded-p
   #:charge-budget #:check-budget #:budget-data #:orchestration-budget-exceeded
   #:orchestration-budget-exceeded-resource #:orchestration-budget-exceeded-limit #:orchestration-budget-exceeded-used #:orchestration-budget-exceeded-requested
   ;; M35 agent descriptors
   #:agent-descriptor #:make-agent-descriptor #:agent-descriptor-id #:agent-descriptor-name
   #:agent-descriptor-description #:agent-descriptor-version #:agent-descriptor-capabilities #:agent-descriptor-supported-tasks
   #:agent-descriptor-tool-ids #:agent-descriptor-metadata #:agent-descriptor-content-hash #:agent-descriptor-data
   #:agent-descriptor-from-data #:agent-descriptor-valid-p #:make-agent-descriptor-registry #:register-agent-descriptor
   #:unregister-agent-descriptor #:find-agent-descriptor #:list-agent-descriptors #:discover-agent-descriptors
   #:agent-descriptor-registry-ids
   ;; M35 message protocol/router
   #:orchestration-message #:make-orchestration-message #:orchestration-message-id #:orchestration-message-kind
   #:orchestration-message-payload #:orchestration-message-timestamp #:orchestration-message-sequence #:orchestration-message-metadata
   #:message-subscription-id #:message-router #:make-message-router #:message-router-subscribe
   #:message-router-unsubscribe #:message-router-publish #:message-router-history #:message-router-subscriptions
   ;; M35 delegation and handoffs
   #:delegation-context #:make-delegation-context #:delegation-context-id #:delegation-context-parent
   #:delegation-context-root-id #:delegation-context-depth #:delegation-context-child #:delegation-context-can-delegate-p
   #:delegation-context-chain #:delegation-context-data #:handoff-request #:request-handoff
   #:handoff-id #:handoff-from-agent #:handoff-to-agent #:handoff-task
   #:handoff-context #:handoff-artifacts #:handoff-budget #:handoff-delegation-context
   #:handoff-status #:handoff-result #:handoff-metadata #:handoff-history
   #:handoff-request-transition #:accept-handoff #:complete-handoff #:reject-handoff
   #:cancel-handoff #:project-handoffs
   ;; M35 orchestration scheduler
   #:orchestration-scheduler #:make-orchestration-scheduler #:scheduler-history #:scheduler-plan
   #:scheduler-run-wave #:scheduler-run-task-graph
   ;; M35 supervisor
   #:supervisor-child #:supervisor-child-id #:supervisor-child-parent-id #:supervisor-child-task
   #:supervisor-child-depth #:supervisor-child-status #:supervisor-child-budget #:supervisor-child-cancellation-token
   #:supervisor-child-result #:supervisor-child-condition-text #:supervisor #:make-supervisor
   #:supervisor-id #:supervisor-cancellation-token #:supervisor-delegate #:supervisor-run-child
   #:supervisor-find-child #:supervisor-children #:supervisor-cancel #:project-supervisor-state
   #:project-supervisors #:restore-supervisor
   ;; M35 versioned workflow graph
   #:workflow-activity #:make-workflow-activity #:workflow-version #:make-workflow-version
   #:workflow-version-content-hash #:workflow-version-activity #:workflow-version-pin #:workflow-version-data
   #:register-orchestration-persistence-codecs
   #:workflow-version-from-data #:workflow-version-valid-p #:workflow-version-registry #:make-workflow-version-registry
   #:workflow-version-register #:workflow-version-find #:workflow-version-registry-versions #:workflow-version-registry-ids
   #:workflow-version-registry-remove #:workflow-activity-result-activity-id #:workflow-activity-result-status #:workflow-activity-result-attempts
   #:workflow-activity-result-output #:workflow-version-run-result-workflow-id #:workflow-version-run-result-version #:workflow-version-run-result-definition-hash
   #:workflow-version-run-result-stop-reason #:workflow-version-run-result-activity-results #:workflow-version-run-result-final-output #:workflow-version-run-result-outputs
   #:workflow-version-run-result-structured-outputs #:workflow-version-run-result-waiting-kind #:workflow-version-run-result-waiting-for #:workflow-version-run-result-resume-at
   #:workflow-version-run-result-compensation-results #:run-workflow-version #:resume-workflow-version #:workflow-version-decide
   #:workflow-version-signal #:project-workflow-version-runs #:project-workflow-version-run #:workflow-version-extension-events
   #:workflow-version-approval-decision #:workflow-version-signal-payload
   ;; M35 coordinator
   #:orchestration-coordinator #:make-orchestration-coordinator #:coordinator-task-store #:coordinator-supervisor
   #:coordinator-cancellation-token #:coordinator-handoffs #:coordinator-submit-task #:coordinator-dispatch-task
   #:coordinator-run-ready-tasks #:coordinator-run-task-graph #:coordinator-cancel-task #:coordinator-cancel
   #:coordinator-record-agent-usage #:coordinator-report
   ;; M35 conditions
   #:invalid-delegation-context #:delegation-depth-exceeded #:invalid-agent-descriptor #:duplicate-agent-descriptor
   #:unknown-agent-descriptor #:invalid-orchestration-message #:unknown-message-subscription #:handoff-error
   #:invalid-handoff #:invalid-handoff-transition #:invalid-orchestration-scheduler #:invalid-supervisor
   #:duplicate-supervisor-child #:unknown-supervisor-child #:invalid-workflow-activity #:duplicate-workflow-version
   #:workflow-version-mismatch #:workflow-activity-cycle #:invalid-coordinator
   ;; RFC-0005 result aggregation
   #:agent-result #:make-agent-result #:agent-result-id #:agent-result-task-id
   #:agent-result-agent-id #:agent-result-run-id #:agent-result-status #:agent-result-output
   #:agent-result-output-schema #:agent-result-artifacts #:agent-result-provenance #:agent-result-confidence
   #:agent-result-created-at #:agent-result-metadata #:agent-result-completed-p #:agent-result-to-plist
   #:agent-result-from-plist #:validate-agent-result #:validate-agent-results #:results-conflict-p
   #:resolve-result-conflicts #:aggregate-results
   ;; RFC-0005 shared blackboard
   #:shared-artifact #:shared-artifact-id #:shared-artifact-version #:shared-artifact-owner
   #:shared-artifact-access-policy #:shared-artifact-schema #:shared-artifact-provenance #:shared-artifact-trust-level
   #:shared-artifact-created-at #:shared-artifact-updated-at #:shared-artifact-content #:shared-artifact-metadata
   #:blackboard #:make-blackboard #:blackboard-id #:blackboard-default-access-policy
   #:blackboard-metadata #:blackboard-artifact #:blackboard-artifacts #:blackboard-snapshot
   #:blackboard-artifact-history #:blackboard-publish #:blackboard-update #:create-shared-context
   #:publish-task-artifact #:retrieve-task-artifact #:share-agent-context #:update-shared-context
   ;; RFC-0005 coordination strategies
   #:coordination-strategy #:make-sequential-coordination-strategy #:make-parallel-coordination-strategy #:make-hierarchical-coordination-strategy
   #:make-supervisor-worker-coordination-strategy #:make-debate-review-coordination-strategy #:make-blackboard-coordination-strategy #:make-dynamic-coordination-strategy
   #:make-coordination-strategy #:coordination-strategy-name #:coordination-strategy-kind #:coordination-strategy-policy
   #:initialize-coordination #:plan-coordination #:dispatch-coordination #:collect-coordination-results
   #:aggregate-coordination-results #:finalize-coordination #:run-coordination-strategy
   ;; RFC-0005 agent groups
   #:agent-group-member #:make-agent-group-member #:agent-group-member-role #:agent-group-member-allowed-capabilities
   #:agent-group-member-communication-policy #:agent-group-member-task-assignment-policy #:agent-group-member-metadata #:agent-group-member-to-plist
   #:agent-group-member-from-plist #:agent-group #:make-agent-group #:create-agent-group
   #:agent-group-id #:agent-group-name #:agent-group-type #:agent-group-members
   #:agent-group-member-ids #:find-agent-group-member #:agent-group-coordinator #:agent-group-strategy
   #:agent-group-policy #:agent-group-metadata #:agent-group-state #:agent-group-revision
   #:agent-group-active-p #:agent-group-stopped-p #:agent-group-disposed-p #:valid-agent-group-transition-p
   #:add-agent-to-group #:remove-agent-from-group #:start-agent-group #:drain-agent-group
   #:stop-agent-group #:dispose-agent-group #:agent-group-report #:coordinate-agent-group
   #:make-agent-group-registry #:register-agent-group #:find-agent-group #:agent-group-registry-groups
   #:agent-group-registry-ids #:unregister-agent-group
   ;; RFC-0005 security-aware selection and execution budget feedback
   #:coordination-budget-feedback #:make-coordination-budget-feedback #:coordination-budget-feedback-snapshot #:coordination-budget-feedback-sync-execution-ledger
   #:coordination-budget-feedback-record-execution-result #:coordinator-sync-execution-ledger #:evaluate-agent-selection-security #:authorize-agent-selection
   #:coordination-result-usage
   ;; RFC-0005 persistence projections and restore
   #:project-agent-groups #:project-agent-group #:restore-agent-group #:project-blackboards
   #:restore-blackboard #:coordination-run-extension-events #:project-coordination-runs #:project-coordination-run
   #:restore-coordination-run #:restore-coordination-runs
   ;; RFC-0005 conditions
   #:invalid-blackboard #:unknown-blackboard-artifact #:blackboard-version-conflict #:blackboard-access-denied
   #:invalid-agent-result #:aggregation-conflict #:invalid-coordination #:agent-selection-denied
   #:agent-selection-denied-reason #:agent-selection-denied-agent-id #:agent-selection-denied-task-id #:agent-selection-denied-decision
   #:agent-selection-denied-denied-agent-ids #:invalid-agent-group #:duplicate-agent-group #:invalid-agent-group-transition))
