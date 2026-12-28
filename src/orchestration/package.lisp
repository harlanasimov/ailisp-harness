(defpackage #:ailh-orchestration
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:context-resolve-service
                #:+ailisp-harness-version+
                #:harness-error
                #:context
                #:make-context
                #:compare-versions
                #:scope
                #:scope-child
                #:scope-disposed-p
                #:scope-dispose
                #:isolate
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
                #:*current-resource-owner*
                #:current-context
                #:current-fiber
                #:context-kernel
                #:context-cancellation-token
                #:context-disposed-p
                #:kernel-context
                #:kernel-fiber-supervisor
                #:kernel-service-registry
                #:make-fiber
                #:fiber-start
                #:fiber-join
                #:fiber-cancel
                #:fiber-completed-p
                #:fiber-condition
                #:fiber-context
                #:fiber-cancelled
                #:fiber-cancelled-reason
                #:service-registry-resolve)
  (:import-from #:ailh-definition-registry
                #:definition-descriptor-of
                #:make-definition-descriptor)
  (:import-from #:ailh-security
                #:security-manager
                #:security-principal
                #:security-principal-attributes
                #:make-security-request
                #:evaluate-policy
                #:policy-decision-allowed-p
                #:policy-decision-approval-required-p
                #:policy-decision-reason
                #:policy-decision-data
                #:security-manager-name
                #:make-policy-decision)
  (:import-from #:ailh-execution-core
                #:execution-usage-ledger
                #:execution-usage-ledger-records
                #:execution-usage-ledger-snapshot
                #:execution-result-usage)
  (:import-from #:ailh-tools
                #:tool-executor
                #:make-tool-executor
                #:tool-registry
                #:tool-registry-for-scope
                #:execute-tool-call)
  (:import-from #:ailh-llm
                #:message
                #:make-user-message
                #:message-content
                #:retry-policy
                #:make-retry-policy
                #:context-provider-registry
                #:provider-registry-missing
                #:provider-registry-for-scope
                #:install-provider-registry
                #:context-model-gateway
                #:model-gateway-missing
                #:model-gateway-for-context
                #:install-model-gateway)
  (:import-from #:ailh-agent-runtime
                #:agent
                #:agent-loop
                #:default-agent-loop
                #:make-default-agent-loop
                #:agent-loop-build-runtime
                #:agent-loop-run
                #:agent-run-result
                #:agent-run-result-final-message
                #:agent-run-result-stop-reason
                #:agent-run-result-turns
                #:make-system-message
                #:make-message-event
                #:extension-event
                #:make-extension-event
                #:extension-event-kind
                #:extension-event-data
                #:session-log
                #:make-session-log
                #:session-log-append
                #:session-log-events
                #:session-log-model-messages
                #:agent-cancelled
                #:tool-execution-cancelled)
  (:import-from #:ailh-task
                #:task-terminal-state-p)
  (:import-from #:ailh-session
                #:session-backend
                #:session-service
                #:session-service-backend
                #:session-handle
                #:make-session-checkpoint-function
                #:session-handle-log
                #:session-handle-append-event
                #:session-handle-flush
                #:session-handle-close
                #:session-handle-metadata
                #:session-handle-closed-p
                #:open-session-handle
                #:session-fork
                #:session-backend-exists-p
                #:session-lineage
                #:make-session-backend-for-directory
                #:make-memory-session-backend)
  (:import-from #:ailh-persistence
                #:current-persistence-codec-registry
                #:register-persistence-event-codec
                #:register-persistence-snapshot-codec)
  (:import-from #:ailh-platform
                #:platform-sleep
                #:platform-threading-supported-p
                #:platform-monotonic-seconds
                #:make-lock
                #:with-lock
                #:cancel-cancellation-token
                #:cancellation-token
                #:cancellation-token-cancelled-p
                #:cancellation-token-reason
                #:make-cancellation-token)
  (:import-from #:ailh-ir
                #:tool-call
                #:tool-call-name)
  (:documentation "Tasks, coordination, and bounded subagent orchestration.")
  (:export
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
   ;; Task DAG and RFC-0010 task lifecycle
   #:task-result #:make-task-result #:task-result-task-id #:task-result-status
   #:task-result-content #:task-result-artifacts #:task-result-metadata #:task-result-from-plist
   #:task-record #:task-id #:task-title #:task-description #:task-status
   #:task-input #:task-assigned-agent-id #:task-parent-task-id
   #:task-blocked-by #:task-owner #:task-result-of #:task-error
   #:task-budget #:task-deadline #:task-created-at #:task-write-scopes
   #:task-revision #:task-metadata #:task-terminal-status-p #:valid-task-transition-p
   #:task-record-to-plist #:task-record-from-plist #:project-tasks #:task-projection
   #:task-store #:make-task-store #:task-store-create #:task-store-find
   #:task-store-tasks #:task-store-query #:task-store-update #:task-store-transition
   #:task-store-queue #:task-store-assign #:task-store-start #:task-store-wait
   #:task-store-pause #:task-store-resume #:task-store-block #:task-store-requeue
   #:task-store-complete #:task-store-fail #:task-store-cancel
   ;; Planning and background jobs
   #:make-todo-item #:write-todos #:project-todos #:plan-mode-state
   #:plan-mode-p #:enter-plan-mode #:exit-plan-mode #:session-goal #:set-session-goal #:continue-session-goal
   #:complete-session-goal #:cancel-session-goal #:goal-continuation-message #:background-job
   #:job-id #:job-kind #:job-status #:job-result #:job-condition
   #:job-output-ring #:job-failed-p #:job-emit-output #:job-schedule
   #:job-schedule-job-id #:job-schedule-due-at #:job-manager #:make-job-manager
   #:job-manager-register #:job-manager-find #:job-manager-jobs #:job-manager-run-job #:job-manager-schedule
   #:job-manager-schedules #:job-manager-run-due-jobs
   ;; Managed subagents
   #:subagent-provider #:local-subagent-provider #:subagent-provider-open-session
   #:subagent-provider-run #:subagent-provider-registry #:subagent-provider-ids #:managed-subagent
   #:managed-subagent-name #:managed-subagent-provider-id #:managed-subagent-task #:managed-subagent-forked-p
   #:managed-subagent-scope #:managed-subagent-agent
   #:managed-subagent-session-id #:managed-subagent-parent-name #:managed-subagent-depth #:managed-subagent-forked-from
   #:managed-subagent-status #:managed-subagent-result #:managed-subagent-session-handle #:managed-subagent-interrupted-p
   #:subagent-manager #:make-subagent-manager #:subagent-manager-providers #:subagent-manager-backend
   #:subagent-manager-max-active-subagents #:subagent-manager-max-depth
   #:subagent-manager-active-count #:subagent-manager-list #:subagent-manager-names #:subagent-manager-session-ids
   #:subagent-manager-find #:subagent-manager-spawn #:subagent-manager-fork #:subagent-status
   #:subagent-wait #:subagent-cancel #:subagent-interrupt #:subagent-send-message
   #:subagent-lineage
   ;; Conditions
   #:orchestration-error
   #:subagent-error #:invalid-subagent #:invalid-subagent-execution #:subagent-budget-exceeded
   #:subagent-budget-exceeded-kind #:subagent-budget-exceeded-limit #:subagent-budget-exceeded-used #:subagent-budget-exceeded-tool-id
   #:invalid-task #:invalid-task-transition #:unknown-task
   #:duplicate-task #:task-revision-conflict #:task-dependency-cycle #:invalid-planning-state
   #:invalid-job #:unknown-job #:duplicate-job #:unknown-subagent-provider
   #:subagent-capacity-exceeded #:subagent-depth-exceeded #:unknown-managed-subagent #:duplicate-managed-subagent
   ;; Budgets and deadlines
   #:orchestration-budget #:make-orchestration-budget #:budget-id #:budget-parent
   #:budget-children #:budget-child #:budget-limit #:budget-used
   #:budget-remaining #:budget-deadline #:budget-expired-p #:budget-exceeded-p
   #:charge-budget #:check-budget #:budget-data #:orchestration-budget-exceeded
   #:orchestration-budget-exceeded-resource #:orchestration-budget-exceeded-limit #:orchestration-budget-exceeded-used #:orchestration-budget-exceeded-requested
   ;; Agent descriptors
   #:agent-descriptor #:make-agent-descriptor #:agent-descriptor-id #:agent-descriptor-name
   #:agent-descriptor-description #:agent-descriptor-version #:agent-descriptor-capabilities #:agent-descriptor-supported-tasks
   #:agent-descriptor-tool-ids #:agent-descriptor-metadata #:agent-descriptor-content-hash #:agent-descriptor-data
   #:agent-descriptor-from-data #:agent-descriptor-valid-p #:make-agent-descriptor-registry #:register-agent-descriptor
   #:unregister-agent-descriptor #:find-agent-descriptor #:list-agent-descriptors #:discover-agent-descriptors
   #:agent-descriptor-registry-ids
   ;; Message protocol/router
   #:orchestration-message #:make-orchestration-message #:orchestration-message-id #:orchestration-message-kind
   #:orchestration-message-payload #:orchestration-message-timestamp #:orchestration-message-sequence #:orchestration-message-metadata
   #:message-subscription-id #:message-router #:make-message-router #:message-router-subscribe
   #:message-router-unsubscribe #:message-router-publish #:message-router-history #:message-router-subscriptions
   ;; Delegation and handoffs
   #:delegation-context #:make-delegation-context #:delegation-context-id #:delegation-context-parent
   #:delegation-context-root-id #:delegation-context-depth #:delegation-context-child #:delegation-context-can-delegate-p
   #:delegation-context-chain #:delegation-context-data #:handoff-request #:request-handoff
   #:handoff-id #:handoff-from-agent #:handoff-to-agent #:handoff-task
   #:handoff-context #:handoff-artifacts #:handoff-budget #:handoff-delegation-context
   #:handoff-status #:handoff-result #:handoff-metadata #:handoff-history
   #:accept-handoff #:complete-handoff #:reject-handoff
   #:cancel-handoff #:project-handoffs
   ;; Orchestration scheduler
   #:orchestration-scheduler #:make-orchestration-scheduler #:scheduler-history #:scheduler-plan
   #:scheduler-run-wave #:scheduler-run-task-graph
   ;; Supervisor
   #:supervisor-child #:supervisor-child-id #:supervisor-child-parent-id #:supervisor-child-task
   #:supervisor-child-depth #:supervisor-child-status #:supervisor-child-budget #:supervisor-child-cancellation-token
   #:supervisor-child-result #:supervisor-child-condition-text #:supervisor #:make-supervisor
   #:supervisor-id #:supervisor-cancellation-token #:supervisor-delegate #:supervisor-run-child
   #:supervisor-find-child #:supervisor-children #:supervisor-cancel #:project-supervisor-state
   #:project-supervisors #:restore-supervisor
   ;; Persistence codecs
   #:register-orchestration-persistence-codecs
   ;; Coordinator
   #:orchestration-coordinator #:make-orchestration-coordinator #:coordinator-task-store #:coordinator-supervisor
   #:coordinator-cancellation-token #:coordinator-handoffs #:coordinator-submit-task #:coordinator-dispatch-task
   #:coordinator-run-ready-tasks #:coordinator-run-task-graph #:coordinator-cancel-task #:coordinator-cancel
   #:coordinator-record-agent-usage #:coordinator-report
   ;; Orchestration conditions
   #:invalid-delegation-context #:delegation-depth-exceeded #:invalid-agent-descriptor #:duplicate-agent-descriptor
   #:unknown-agent-descriptor #:invalid-orchestration-message #:unknown-message-subscription #:handoff-error
   #:invalid-handoff #:invalid-handoff-transition #:invalid-orchestration-scheduler #:invalid-supervisor
   #:duplicate-supervisor-child #:unknown-supervisor-child
   #:invalid-coordinator
   ;; RFC-0011 result aggregation
   #:agent-result #:make-agent-result #:agent-result-id #:agent-result-task-id
   #:agent-result-agent-id #:agent-result-run-id #:agent-result-status #:agent-result-output
   #:agent-result-output-schema #:agent-result-artifacts #:agent-result-provenance #:agent-result-confidence
   #:agent-result-created-at #:agent-result-metadata #:agent-result-completed-p #:agent-result-to-plist
   #:agent-result-from-plist #:validate-agent-result #:validate-agent-results #:results-conflict-p
   #:resolve-result-conflicts #:aggregate-results
   ;; RFC-0011 shared blackboard
   #:shared-artifact #:shared-artifact-id #:shared-artifact-version #:shared-artifact-owner
   #:shared-artifact-access-policy #:shared-artifact-schema #:shared-artifact-provenance #:shared-artifact-trust-level
   #:shared-artifact-created-at #:shared-artifact-updated-at #:shared-artifact-content #:shared-artifact-metadata
   #:blackboard #:make-blackboard #:blackboard-id #:blackboard-default-access-policy
   #:blackboard-metadata #:blackboard-artifact #:blackboard-artifacts #:blackboard-snapshot
   #:blackboard-artifact-history #:blackboard-publish #:blackboard-update #:create-shared-context
   #:publish-task-artifact #:retrieve-task-artifact #:share-agent-context #:update-shared-context
   ;; RFC-0011 coordination strategies
   #:coordination-strategy #:make-sequential-coordination-strategy #:make-parallel-coordination-strategy #:make-hierarchical-coordination-strategy
   #:make-supervisor-worker-coordination-strategy #:make-debate-review-coordination-strategy #:make-blackboard-coordination-strategy #:make-dynamic-coordination-strategy
   #:make-coordination-strategy #:coordination-strategy-name #:coordination-strategy-kind #:coordination-strategy-policy
   #:initialize-coordination #:plan-coordination #:dispatch-coordination #:collect-coordination-results
   #:aggregate-coordination-results #:finalize-coordination #:run-coordination-strategy
   ;; RFC-0011 agent groups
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
   ;; RFC-0011 security-aware selection and execution budget feedback
   #:coordination-budget-feedback #:make-coordination-budget-feedback #:coordination-budget-feedback-snapshot #:coordination-budget-feedback-sync-execution-ledger
   #:coordination-budget-feedback-record-execution-result #:coordinator-sync-execution-ledger #:evaluate-agent-selection-security #:authorize-agent-selection
   #:coordination-result-usage
   ;; RFC-0011 persistence projections and restore
   #:project-agent-groups #:project-agent-group #:restore-agent-group #:project-blackboards
   #:restore-blackboard #:project-coordination-runs #:project-coordination-run
   #:restore-coordination-run #:restore-coordination-runs
   ;; RFC-0011 conditions
   #:invalid-blackboard #:unknown-blackboard-artifact #:blackboard-version-conflict #:blackboard-access-denied
   #:invalid-agent-result #:aggregation-conflict #:invalid-coordination #:agent-selection-denied
   #:agent-selection-denied-reason #:agent-selection-denied-agent-id #:agent-selection-denied-task-id #:agent-selection-denied-decision
   #:agent-selection-denied-denied-agent-ids #:invalid-agent-group #:duplicate-agent-group #:invalid-agent-group-transition
   ;; Scheduler and subagent manager core plugins
   #:+orchestration-scheduler-service-contract-version+
   #:+subagent-manager-service-contract-version+
   #:orchestration-scheduler-core-plugin
   #:make-orchestration-scheduler-core-plugin
   #:subagent-manager-core-plugin
   #:make-subagent-manager-core-plugin

   ;; RFC-0011 target API, delivery, planning, policies, and conditions
   #:+agent-message-types+ #:agent-message #:make-agent-message #:orchestration-message-sender
   #:orchestration-message-recipient #:orchestration-message-sender-agent-id #:orchestration-message-recipient-agent-id #:orchestration-message-message-type
   #:orchestration-message-session-id #:orchestration-message-group-id #:orchestration-message-conversation-id #:orchestration-message-recipient-group-id
   #:orchestration-message-correlation-id #:orchestration-message-causation-id #:orchestration-message-task-id #:orchestration-message-run-id
   #:orchestration-message-content-type #:orchestration-message-trust-level #:orchestration-message-expires-at #:orchestration-message-data
   #:orchestration-message-from-data #:message-router-register-agent #:message-router-register-group #:message-router-register-task-agent
   #:message-router-registered-agents #:message-router-dead-letters #:message-router-receipt #:message-router-inbox-count
   #:send-agent-message #:receive-agent-message #:route-agent-message #:acknowledge-agent-message
   #:retry-agent-message #:dead-letter-message #:subscribe-agent-messages #:unsubscribe-agent-messages
   #:project-agent-messages #:register-agent-definition #:unregister-agent-definition #:find-agent-definition
   #:discover-agents #:list-agent-definitions #:agent-descriptor-to-definition #:agent-definition-to-descriptor
   #:registry-agent-descriptor #:coordination-budget #:make-coordination-budget
   #:+budget-resources+ #:task-resource-requirements #:make-task-resource-requirements #:task-resource-requirements-data
   #:task-resource-requirements-from-data #:task-resource-requirements-model-class #:task-resource-requirements-max-model-concurrency #:task-resource-requirements-max-tool-concurrency
   #:task-resource-requirements-memory-budget #:task-resource-requirements-execution-profile #:task-resource-requirements-timeout #:task-resource-requirements-network-access
   #:task-assignment #:make-task-assignment #:task-assignment-id #:task-assignment-task-id
   #:task-assignment-agent-id #:task-assignment-assigned-at #:task-assignment-deadline #:task-assignment-capability-grants
   #:task-assignment-budget #:task-assignment-status #:task-assignment-idempotency-key #:task-assignment-metadata
   #:task-assignment-to-plist #:task-assignment-from-plist #:task-plan #:make-task-plan
   #:task-plan-id #:task-plan-root-task-id #:task-plan-tasks #:task-plan-dependencies
   #:task-plan-assignments #:task-plan-aggregation-policy #:task-plan-budget #:task-plan-metadata
   #:task-plan-status #:task-plan-to-plist #:task-plan-from-plist #:coordinator-assignments
   #:project-task-plans #:decompose-task #:validate-task-plan #:commit-task-plan
   #:create-task #:submit-task #:assign-task #:execute-task
   #:cancel-task #:retry-task #:get-task #:get-task-result
   #:coordinator-task-service #:coordinator-run-manager #:coordinator-tenant-id #:scheduler-max-concurrent
   #:scheduler-policy #:scheduler-max-concurrent-per-agent #:supervisor-policy #:supervisor-max-restarts
   #:supervisor-restart-backoff #:supervisor-child-restart-count #:supervisor-child-started-at #:supervisor-child-settled-at
   #:supervisor-detect-stuck-children #:supervisor-health #:+supervision-policies+ #:handoff-run-id
   #:handoff-capability-grants #:agent-handoff #:effective-delegated-capabilities #:check-capability-delegation
   #:tenant-isolation-allowed-p #:authorize-tenant-isolation #:validate-coordination-plan #:create-coordination-run
   #:execute-coordination #:suspend-coordination #:resume-coordination #:cancel-coordination
   #:coordination-status #:create-orchestration-run #:execute-orchestration-run #:make-run-manager-agent-executor
   #:agent-not-registered #:agent-not-registered-agent-id #:agent-not-registered-reason #:agent-unavailable
   #:agent-unavailable-agent-id #:agent-unavailable-reason #:task-dependency-error #:task-dependency-error-task-id
   #:task-dependency-error-dependency-id #:task-dependency-error-reason #:task-cycle-detected #:task-assignment-failed
   #:task-assignment-failed-task-id #:task-assignment-failed-agent-id #:task-assignment-failed-reason #:message-delivery-failed
   #:message-delivery-failed-message-id #:message-delivery-failed-reason #:message-expired #:message-expired-message-id
   #:message-expired-expires-at #:message-expired-now #:coordination-budget-exceeded #:delegation-denied
   #:delegation-denied-agent-id #:delegation-denied-reason #:delegation-denied-requested-capabilities #:handoff-failed
   #:handoff-failed-reason #:aggregation-failed #:aggregation-failed-reason #:agent-group-unavailable
   #:agent-group-unavailable-group-id #:agent-group-unavailable-reason #:task-result-invalid #:task-result-invalid-reason
   #:retry-task-assignment #:reassign-task #:skip-optional-task #:reduce-concurrency
   #:cancel-child-task #:escalate-to-coordinator #:request-human-approval #:abort-coordination

   ;; RFC-0011 accessor aliases, descriptor fields, coordination budget, and group DSL
   #:agent-message-id #:agent-message-session-id #:agent-message-group-id
   #:agent-message-conversation-id #:agent-message-sender-agent-id #:agent-message-recipient-agent-id
   #:agent-message-recipient-group-id #:agent-message-message-type #:agent-message-correlation-id
   #:agent-message-causation-id #:agent-message-task-id #:agent-message-run-id
   #:agent-message-sequence #:agent-message-created-at #:agent-message-expires-at
   #:agent-message-content-type #:agent-message-payload #:agent-message-trust-level
   #:agent-message-metadata #:orchestration-message-created-at #:orchestration-error-run-id
   #:coordination-budget-max-child-tasks #:coordination-budget-max-agent-runs #:coordination-budget-max-model-requests
   #:coordination-budget-max-input-tokens #:coordination-budget-max-output-tokens #:coordination-budget-max-tool-calls
   #:coordination-budget-max-wall-clock #:coordination-budget-max-recursion-depth #:agent-descriptor-type
   #:agent-descriptor-input-schema #:agent-descriptor-output-schema #:agent-descriptor-resource-requirements
   #:define-agent-group
))
