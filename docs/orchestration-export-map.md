# Orchestration Export and Module Map

This document records the current export ownership and package budgets for
`ailh-orchestration`, `ailh-workflow`, `ailh-skills`, and the core
`ailh-orchestration-runtime` implementation. It is a current architecture
reference; the code and package definitions remain the source of truth.

Related documents:

- [Architecture](architecture.md)
- [Developer Guide](developer-guide.md)
- [Cross-Domain Contract Inventory](contract-inventory.md)
- [Package Dependency Graph](package-dependencies.md)
- [Service Contract Inventory](service-contract-inventory.md)

## 1. Module ownership

| Group | Module / package | Source ownership |
| --- | --- | --- |
| `protocol` | `ailh-orchestration` core | `budget.lisp`, `message.lisp`, `message-delivery.lisp`, `handoff.lisp`, `capability-delegation.lisp`, `agent-result.lisp`, `result-conflicts.lisp`, `result-aggregation.lisp`, `shared-artifact.lisp`, `blackboard.lisp`, `blackboard-projection.lisp`, `persistence-codecs.lisp`, protocol/shared conditions in `conditions.lisp` |
| `task/registry` | `ailh-orchestration` core | `task.lisp`, `task-projection.lisp`, `task-store.lisp`, `task-store-actions.lisp`, `planning.lisp`, `task-planning.lisp`, `task-api.lisp`, `agent-registry.lisp`, `registry-api.lisp`, `run-execution.lisp`, task/planning/job/descriptor conditions in `conditions.lisp` |
| `coordination` | `ailh-orchestration` core | `coordinator.lisp`, `coordinator-selection.lisp`, `coordinator-dispatch.lisp`, `scheduler.lisp`, `supervisor.lisp`, `restarts.lisp`, `group-member.lisp`, `group.lisp`, `group-dsl.lisp`, `group-registry.lisp`, `group-projection.lisp`, `coordination-strategy.lisp`, `coordination-strategy-selection.lisp`, `coordination-strategy-dispatch.lisp`, `coordination-strategies.lisp`, `coordination-strategies-review.lisp`, `coordination-strategies-blackboard.lisp`, `coordination-strategies-dynamic.lisp`, `coordination-run.lisp`, `coordination-run-api.lisp`, `selection.lisp`, `budget-feedback.lisp`, coordination/group/selection conditions |
| `workflow` | `ailh-workflow` | `src/workflow/` (legacy workflow definitions/runs, versioned DAG definitions and execution, RFC-0021 planning/state/DSL/service/Effect dispatch/approvals/waits/durable recovery files, persistence codecs, conditions, and support) |
| `skills` | `ailh-skills` | `src/skills/` (`skill.lisp`, `skill-catalog.lisp`, `skill-discovery.lisp`, `capability.lisp`, `skill-package.lisp`, `marketplace.lisp`, `package-manager.lisp`, `skill-dsl.lisp`, persistence/event contracts, conditions, and local support) |
| `subagent` | `ailh-orchestration` | `subagent.lisp`, `subagent-provider.lisp`, `subagent-runtime.lisp`, `subagent-local-provider.lisp`, `subagent-handles.lisp`, subagent conditions |
| `product-runtime` | `ailh-orchestration-runtime` | `src/orchestration-runtime/` (`runtime.lisp`, `projection.lisp`, `planning-tools.lisp`, `subagent-tools.lisp`, `workflow-tools.lisp`, `job-task-tools.lisp`, `tools.lisp`, `support.lisp`, plus internal task/job tool builders) |

## 2. Package export budgets

<!-- r401-package-budgets:start -->

| Package or module | Current exports | Approved target budget |
| --- | ---: | ---: |
| `ailh-orchestration` | 688 | 688 |
| `ailh-workflow` | 635 | 635 |
| `ailh-skills` | 480 | 480 |

<!-- r401-package-budgets:end -->

The `ailh-orchestration` budget is the sum of the approved protocol (244),
task/registry (184), coordination (169), and retained subagent (91) facades.
The core-only orchestration facade without subagent is 597 exports. The
`ailh-orchestration-runtime` package owns the 37-symbol product-runtime
mapping group; five model-tool builders are internal to it. The
`ailh-workflow` package owns the 635-symbol workflow facade; three internal
durable-event/payload helpers remain internal. The `ailh-skills` package owns
the 480-symbol skills facade covering the RFC-0022 skill, discovery, capability
composition, package, marketplace, and DSL APIs.

## 3. Export ownership mapping

This mapping is exhaustive and disjoint. The current `ailh-orchestration`
external set is this mapping minus the product-runtime group, the five internal
product tool builders, the workflow group owned by `ailh-workflow`, the skills
group owned by `ailh-skills`, and the seven excluded internal helpers; those
688 symbols are checked by the architecture export-budget test.

<!-- r401-mapping:start -->

### protocol

Current unique exports: 245

```text
+agent-message-types+ +budget-resources+ accept-handoff acknowledge-agent-message
agent-group-unavailable agent-group-unavailable-group-id agent-group-unavailable-reason
agent-handoff agent-message agent-message-causation-id agent-message-content-type
agent-message-conversation-id agent-message-correlation-id agent-message-created-at
agent-message-expires-at agent-message-group-id agent-message-id agent-message-message-type
agent-message-metadata agent-message-payload agent-message-recipient-agent-id
agent-message-recipient-group-id agent-message-run-id agent-message-sender-agent-id
agent-message-sequence agent-message-session-id agent-message-task-id agent-message-trust-level
agent-not-registered agent-not-registered-agent-id agent-not-registered-reason agent-result
agent-result-agent-id agent-result-artifacts agent-result-completed-p agent-result-confidence
agent-result-created-at agent-result-from-plist agent-result-id agent-result-metadata
agent-result-output agent-result-output-schema agent-result-provenance agent-result-run-id
agent-result-status agent-result-task-id agent-result-to-plist agent-unavailable
agent-unavailable-agent-id agent-unavailable-reason aggregate-results aggregation-conflict
aggregation-failed aggregation-failed-reason authorize-tenant-isolation blackboard
blackboard-access-denied blackboard-artifact blackboard-artifact-history blackboard-artifacts
blackboard-default-access-policy blackboard-id blackboard-metadata blackboard-publish
blackboard-snapshot blackboard-update blackboard-version-conflict budget-child budget-children
budget-data budget-deadline budget-exceeded-p budget-expired-p budget-id budget-limit budget-parent
budget-remaining budget-used cancel-handoff charge-budget check-budget check-capability-delegation
complete-handoff coordination-budget coordination-budget-exceeded coordination-budget-max-agent-runs
coordination-budget-max-child-tasks coordination-budget-max-input-tokens
coordination-budget-max-model-requests coordination-budget-max-output-tokens
coordination-budget-max-recursion-depth coordination-budget-max-tool-calls
coordination-budget-max-wall-clock create-shared-context dead-letter-message delegation-context
delegation-context-can-delegate-p delegation-context-chain delegation-context-child
delegation-context-data delegation-context-depth delegation-context-id delegation-context-parent
delegation-context-root-id delegation-denied delegation-denied-agent-id delegation-denied-reason
delegation-denied-requested-capabilities delegation-depth-exceeded effective-delegated-capabilities
handoff-artifacts handoff-budget handoff-capability-grants handoff-context
handoff-delegation-context handoff-error handoff-failed handoff-failed-reason handoff-from-agent
handoff-history handoff-id handoff-metadata handoff-request handoff-request-transition
handoff-result handoff-run-id handoff-status handoff-task handoff-to-agent invalid-agent-result
invalid-blackboard invalid-delegation-context invalid-handoff invalid-handoff-transition
invalid-orchestration-message make-agent-message make-agent-result make-blackboard
make-coordination-budget make-delegation-context make-message-router make-orchestration-budget
make-orchestration-message message-delivery-failed message-delivery-failed-message-id
message-delivery-failed-reason message-expired message-expired-expires-at message-expired-message-id
message-expired-now message-router message-router-dead-letters message-router-history
message-router-inbox-count message-router-publish message-router-receipt
message-router-register-agent message-router-register-group message-router-register-task-agent
message-router-registered-agents message-router-subscribe message-router-subscriptions
message-router-unsubscribe message-subscription-id orchestration-budget
orchestration-budget-exceeded orchestration-budget-exceeded-limit
orchestration-budget-exceeded-requested orchestration-budget-exceeded-resource
orchestration-budget-exceeded-used orchestration-error orchestration-error-run-id
orchestration-message orchestration-message-causation-id orchestration-message-content-type
orchestration-message-conversation-id orchestration-message-correlation-id
orchestration-message-created-at orchestration-message-data orchestration-message-expires-at
orchestration-message-from-data orchestration-message-group-id orchestration-message-id
orchestration-message-kind orchestration-message-message-type orchestration-message-metadata
orchestration-message-payload orchestration-message-recipient
orchestration-message-recipient-agent-id orchestration-message-recipient-group-id
orchestration-message-run-id orchestration-message-sender orchestration-message-sender-agent-id
orchestration-message-sequence orchestration-message-session-id orchestration-message-task-id
orchestration-message-timestamp orchestration-message-trust-level project-agent-messages
project-blackboards project-handoffs publish-task-artifact receive-agent-message
register-orchestration-persistence-codecs reject-handoff request-handoff resolve-result-conflicts
restore-blackboard results-conflict-p retrieve-task-artifact retry-agent-message route-agent-message
send-agent-message share-agent-context shared-artifact shared-artifact-access-policy
shared-artifact-content shared-artifact-created-at shared-artifact-id shared-artifact-metadata
shared-artifact-owner shared-artifact-provenance shared-artifact-schema shared-artifact-trust-level
shared-artifact-updated-at shared-artifact-version subscribe-agent-messages task-assignment-failed
task-assignment-failed-agent-id task-assignment-failed-reason task-assignment-failed-task-id
task-cycle-detected task-dependency-error task-dependency-error-dependency-id
task-dependency-error-reason task-dependency-error-task-id task-result-invalid
task-result-invalid-reason tenant-isolation-allowed-p unknown-blackboard-artifact
unknown-message-subscription unsubscribe-agent-messages update-shared-context validate-agent-result
validate-agent-results
```

### task/registry

Current unique exports: 189

```text
agent-definition-to-descriptor agent-descriptor agent-descriptor-capabilities
agent-descriptor-content-hash agent-descriptor-data agent-descriptor-description
agent-descriptor-from-data agent-descriptor-id agent-descriptor-input-schema
agent-descriptor-metadata agent-descriptor-name agent-descriptor-output-schema
agent-descriptor-registry-ids agent-descriptor-resource-requirements
agent-descriptor-supported-tasks agent-descriptor-to-definition agent-descriptor-tool-ids
agent-descriptor-type agent-descriptor-valid-p agent-descriptor-version assign-task background-job
cancel-session-goal cancel-task commit-task-plan complete-session-goal continue-session-goal
coordinator-assignments coordinator-task-service create-task decompose-task
discover-agent-descriptors discover-agents duplicate-agent-descriptor duplicate-job duplicate-task
enter-plan-mode execute-task exit-plan-mode find-agent-definition find-agent-descriptor get-task
get-task-result goal-continuation-message invalid-agent-descriptor invalid-job
invalid-planning-state invalid-task invalid-task-transition job-condition job-emit-output
job-failed-p job-id job-kind job-manager job-manager-find job-manager-jobs job-manager-register
job-manager-run-due-jobs job-manager-run-job job-manager-schedule job-manager-schedules
job-output-ring job-result job-schedule job-schedule-due-at job-schedule-job-id job-status
job-tool-definitions job-tool-handlers list-agent-definitions list-agent-descriptors
make-agent-descriptor make-agent-descriptor-registry make-job-manager make-task-assignment
make-task-plan make-task-resource-requirements make-task-result make-task-store make-todo-item
plan-mode-p plan-mode-state planning-tool-definitions planning-tool-handlers project-task-plans
project-tasks project-todos register-agent-definition register-agent-descriptor
registry-agent-descriptor retry-task retry-task-assignment session-goal set-session-goal submit-task
task-assigned-agent-id task-assignment task-assignment-agent-id task-assignment-assigned-at
task-assignment-budget task-assignment-capability-grants task-assignment-deadline
task-assignment-from-plist task-assignment-id task-assignment-idempotency-key
task-assignment-metadata task-assignment-status task-assignment-task-id task-assignment-to-plist
task-blocked-by task-budget task-created-at task-deadline task-dependency-cycle task-description
task-error task-id task-input task-metadata task-owner task-parent-task-id task-plan
task-plan-aggregation-policy task-plan-assignments task-plan-budget task-plan-dependencies
task-plan-from-plist task-plan-id task-plan-metadata task-plan-root-task-id task-plan-status
task-plan-tasks task-plan-to-plist task-projection task-record task-record-from-plist
task-record-to-plist task-resource-requirements task-resource-requirements-data
task-resource-requirements-execution-profile task-resource-requirements-from-data
task-resource-requirements-max-model-concurrency task-resource-requirements-max-tool-concurrency
task-resource-requirements-memory-budget task-resource-requirements-model-class
task-resource-requirements-network-access task-resource-requirements-timeout task-result
task-result-artifacts task-result-content task-result-from-plist task-result-metadata task-result-of
task-result-status task-result-task-id task-revision task-revision-conflict task-status task-store
task-store-assign task-store-block task-store-cancel task-store-complete task-store-create
task-store-fail task-store-find task-store-pause task-store-query task-store-queue
task-store-requeue task-store-resume task-store-start task-store-tasks task-store-transition
task-store-update task-store-wait task-terminal-status-p task-title task-tool-definitions
task-write-scopes unknown-agent-descriptor unknown-job unknown-task unregister-agent-definition
unregister-agent-descriptor valid-task-transition-p validate-task-plan write-todos
```

### coordination

Current unique exports: 170

```text
+orchestration-scheduler-service-contract-version+ +supervision-policies+ abort-coordination
add-agent-to-group agent-group agent-group-active-p agent-group-coordinator agent-group-disposed-p
agent-group-id agent-group-member agent-group-member-allowed-capabilities
agent-group-member-communication-policy agent-group-member-from-plist agent-group-member-ids
agent-group-member-metadata agent-group-member-role agent-group-member-task-assignment-policy
agent-group-member-to-plist agent-group-members agent-group-metadata agent-group-name
agent-group-policy agent-group-registry-groups agent-group-registry-ids agent-group-report
agent-group-revision agent-group-state agent-group-stopped-p agent-group-strategy agent-group-type
agent-selection-denied agent-selection-denied-agent-id agent-selection-denied-decision
agent-selection-denied-denied-agent-ids agent-selection-denied-reason agent-selection-denied-task-id
aggregate-coordination-results authorize-agent-selection cancel-child-task cancel-coordination
collect-coordination-results coordinate-agent-group coordination-budget-feedback
coordination-budget-feedback-record-execution-result coordination-budget-feedback-snapshot
coordination-budget-feedback-sync-execution-ledger coordination-result-usage
coordination-run-extension-events coordination-status coordination-strategy
coordination-strategy-kind coordination-strategy-name coordination-strategy-policy
coordinator-cancel coordinator-cancel-task coordinator-cancellation-token coordinator-dispatch-task
coordinator-handoffs coordinator-record-agent-usage coordinator-report coordinator-run-manager
coordinator-run-ready-tasks coordinator-run-task-graph coordinator-submit-task
coordinator-supervisor coordinator-sync-execution-ledger coordinator-task-store
coordinator-tenant-id create-agent-group create-coordination-run create-orchestration-run
define-agent-group dispatch-coordination dispose-agent-group drain-agent-group duplicate-agent-group
duplicate-supervisor-child escalate-to-coordinator evaluate-agent-selection-security
execute-coordination execute-orchestration-run finalize-coordination find-agent-group
find-agent-group-member initialize-coordination invalid-agent-group invalid-agent-group-transition
invalid-coordination invalid-coordinator invalid-orchestration-scheduler invalid-supervisor
make-agent-group make-agent-group-member make-agent-group-registry
make-blackboard-coordination-strategy make-coordination-budget-feedback make-coordination-strategy
make-debate-review-coordination-strategy make-dynamic-coordination-strategy
make-hierarchical-coordination-strategy make-orchestration-coordinator make-orchestration-scheduler
make-orchestration-scheduler-core-plugin make-parallel-coordination-strategy
make-run-manager-agent-executor make-sequential-coordination-strategy make-supervisor
make-supervisor-worker-coordination-strategy orchestration-coordinator orchestration-scheduler
orchestration-scheduler-core-plugin plan-coordination project-agent-group project-agent-groups
project-coordination-run project-coordination-runs project-supervisor-state project-supervisors
reassign-task reduce-concurrency register-agent-group remove-agent-from-group request-human-approval
restore-agent-group restore-coordination-run restore-coordination-runs restore-supervisor
resume-coordination run-coordination-strategy scheduler-history scheduler-max-concurrent
scheduler-max-concurrent-per-agent scheduler-plan scheduler-policy scheduler-run-task-graph
scheduler-run-wave skip-optional-task start-agent-group stop-agent-group supervisor
supervisor-cancel supervisor-cancellation-token supervisor-child supervisor-child-budget
supervisor-child-cancellation-token supervisor-child-condition-text supervisor-child-depth
supervisor-child-id supervisor-child-parent-id supervisor-child-restart-count
supervisor-child-result supervisor-child-settled-at supervisor-child-started-at
supervisor-child-status supervisor-child-task supervisor-children supervisor-delegate
supervisor-detect-stuck-children supervisor-find-child supervisor-health supervisor-id
supervisor-max-restarts supervisor-policy supervisor-restart-backoff supervisor-run-child
suspend-coordination unknown-supervisor-child unregister-agent-group valid-agent-group-transition-p
validate-coordination-plan
```

### workflow

Current unique exports: 638

```text
+approval-decisions+ +approval-statuses+ +human-task-statuses+ +plan-risk-levels+
+plan-statuses+ +signal-statuses+ +timer-statuses+ +workflow-activity-dispatch-effect-type+
+workflow-activity-statuses+ +workflow-backoff-kinds+ +workflow-event-types+
+workflow-output-parser-types+ +workflow-reconciliation-results+
+workflow-registry-service-contract-version+ +workflow-service-contract-version+
+workflow-state-transition-table+ +workflow-states+ +workflow-step-kinds+
+workflow-step-state-transition-table+ +workflow-step-states+ +workflow-step-terminal-states+
+workflow-terminal-states+ acquire-workflow-step-lease activate-plan-revision activity-attempt
activity-completed-at activity-external-reference activity-id activity-idempotency-key
activity-input-reference activity-metadata activity-record-data activity-result-reference
activity-started-at activity-status activity-step-id activity-type activity-workflow-id
approval-action-hash approval-action-parameters approval-action-summary
approval-approver-policy approval-capability-scope approval-decided-at approval-decided-by
approval-decision approval-decision-p approval-decision-reason approval-definition-version
approval-expires-at approval-id approval-manager approval-manager-event-log
approval-manager-find approval-manager-id approval-manager-requests approval-metadata
approval-principal-id approval-request approval-request-binding-matches-p approval-request-data
approval-request-expired-p approval-request-from-data approval-requested-by approval-status
approval-status-p approval-step-id approval-target-resource approval-workflow-id approve-plan
approve-request assess-plan-risk budget-current-usage budget-max-concurrency
budget-max-duration budget-max-model-cost budget-max-model-tokens budget-max-tool-calls
cancel-workflow-timer charge-workflow-budget check-workflow-budget checkpoint-created-at
checkpoint-definition-hash checkpoint-event-position checkpoint-id checkpoint-metadata
checkpoint-sequence checkpoint-state-reference checkpoint-workflow-id
classify-workflow-recovery compile-plan compile-workflow-definition
compute-approval-action-hash create-approval-request create-workflow-checkpoint define-activity
define-approval-policy define-compensation define-plan define-workflow deliver-workflow-signal
deterministic-planner duplicate-workflow duplicate-workflow-id duplicate-workflow-step
duplicate-workflow-step-id duplicate-workflow-version execution-plan execution-plan-from-data
expire-approval extract-constraints fire-due-workflow-timers generate-candidate-plans
human-task human-task-assignment human-task-created-at human-task-due-date
human-task-escalation-policy human-task-id human-task-input-schema human-task-metadata
human-task-output-schema human-task-priority human-task-result human-task-status
human-task-step-id human-task-updated-at human-task-workflow-id inspect-activity-status
install-workflow-activity-effect-handler interpret-goal invalid-workflow
invalid-workflow-activity invalid-workflow-execution invalid-workflow-step
invalid-workflow-template make-approval-manager make-approval-request
make-deterministic-planner make-execution-plan make-human-task make-plan-approval-manager
make-plan-compiler make-plan-optimizer make-plan-revision make-plan-validator make-retry-policy
make-workflow make-workflow-activity make-workflow-activity-dispatch-effect
make-workflow-activity-record make-workflow-budget make-workflow-checkpoint
make-workflow-definition make-workflow-instance make-workflow-registry
make-workflow-registry-core-plugin make-workflow-service make-workflow-signal
make-workflow-signal-service make-workflow-step make-workflow-step-definition
make-workflow-step-lease make-workflow-step-lease-store make-workflow-timer
make-workflow-timer-service make-workflow-version make-workflow-version-registry
normalize-workflow-output-parser optimize-plan optimizer-id parse-workflow-output
plan-approval-manager plan-approval-manager-id plan-assumptions plan-compiler plan-compiler-id
plan-constraints plan-data plan-dependencies plan-estimated-cost plan-estimated-duration
plan-goal plan-id plan-metadata plan-optimizer plan-revision plan-revision-base
plan-revision-data plan-revision-id plan-revision-plan plan-revision-status
plan-revision-summary plan-revision-validation plan-revision-workflow-id plan-risk-assessment
plan-status plan-steps plan-validator plan-version planner-id planner-steps planner-templates
process-workflow-signal project-workflow project-workflow-instance project-workflow-instances
project-workflow-run project-workflow-runs project-workflow-version-run
project-workflow-version-runs reconcile-activity reconcile-workflow recover-workflow
register-workflow-activity-handler register-workflow-event-contracts reject-request
release-workflow-step-lease render-workflow-prompt renew-workflow-step-lease
restore-workflow-checkpoint resume-workflow resume-workflow-version retry-activity
retry-backoff retry-deadline retry-delay-for-attempt retry-errors retry-initial-delay
retry-jitter retry-max-attempts retry-max-delay retry-policy retry-policy-data
retry-policy-from-data retry-policy-metadata retryable-error-p revise-workflow-plan
run-workflow run-workflow-version schedule-workflow-timer signal-id signal-idempotency-key
signal-name signal-payload signal-received-at signal-service-event-log signal-source
signal-status signal-workflow-id step-definition-agent step-definition-approval-expires-at
step-definition-approval-id step-definition-compensation step-definition-condition
step-definition-dependencies step-definition-due-at step-definition-handler step-definition-id
step-definition-idempotency step-definition-input-mapping step-definition-kind
step-definition-max-attempts step-definition-max-iterations step-definition-max-turns
step-definition-metadata step-definition-name step-definition-output
step-definition-output-parser step-definition-output-schema step-definition-retry-delay
step-definition-retry-if step-definition-retry-policy step-definition-run-after-skip-p
step-definition-signal-id step-definition-skill-id step-definition-subworkflow-id
step-definition-timeout step-definition-timeout-policy step-definition-tool-id
step-definition-until step-instance-attempt step-instance-completed-at
step-instance-definition-step-id step-instance-error step-instance-execution-reference
step-instance-id step-instance-idempotency-key step-instance-input step-instance-metadata
step-instance-output step-instance-resume-at step-instance-started-at
step-instance-state-version step-instance-status step-instance-waiting-for
step-instance-waiting-kind step-instance-workflow-id submit-workflow-activity-effect
terminate-activity timer-created-at timer-due-at timer-fired-at timer-id timer-idempotency-key
timer-service-event-log timer-status timer-step-id timer-workflow-id transition-human-task
uninstall-workflow-activity-effect-handler valid-approval-transition-p
valid-workflow-state-transition-p valid-workflow-step-state-transition-p validate-approval
validate-plan validate-plan-revision validate-workflow-step-lease validator-id workflow
workflow-activity workflow-activity-agent workflow-activity-approval-expires-at
workflow-activity-approval-id workflow-activity-compensation workflow-activity-condition
workflow-activity-cycle workflow-activity-depends-on workflow-activity-description
workflow-activity-dispatch-effect-handler workflow-activity-dispatch-service
workflow-activity-due-at workflow-activity-handler workflow-activity-id
workflow-activity-idempotency-key workflow-activity-indeterminate
workflow-activity-indeterminate-activity-id workflow-activity-indeterminate-idempotency-key
workflow-activity-indeterminate-reason workflow-activity-indeterminate-workflow-id
workflow-activity-invalid workflow-activity-invalid-reason workflow-activity-kind
workflow-activity-max-attempts workflow-activity-max-iterations workflow-activity-max-turns
workflow-activity-metadata workflow-activity-output workflow-activity-output-parser
workflow-activity-prompt workflow-activity-record workflow-activity-result-activity-id
workflow-activity-result-attempts workflow-activity-result-output
workflow-activity-result-status workflow-activity-retry-delay workflow-activity-retry-if
workflow-activity-retry-policy workflow-activity-run-after-skip-p workflow-activity-signal-id
workflow-activity-skill-id workflow-activity-subworkflow-id workflow-activity-timeout
workflow-activity-tool-id workflow-activity-until workflow-approval-denied
workflow-approval-denied-reason workflow-approval-expired workflow-approval-expired-approval-id
workflow-approval-expired-expires-at workflow-approval-expired-reason
workflow-approval-expired-workflow-id workflow-budget workflow-budget-data
workflow-budget-exceeded workflow-budget-exceeded-p workflow-budget-exceeded-reason
workflow-budget-exceeded-workflow-id workflow-budget-from-spec workflow-cancel
workflow-cancelled workflow-checkpoint workflow-checkpoint-data workflow-checkpoint-from-data
workflow-classify-recovery workflow-compensate workflow-compensation-failed
workflow-compensation-failed-activity-id workflow-compensation-failed-reason
workflow-compensation-failed-workflow-id workflow-compile workflow-completed-at
workflow-condition-text workflow-correlation-id workflow-create-instance workflow-created-at
workflow-current-state workflow-deadline workflow-deadline-exceeded
workflow-deadline-exceeded-deadline workflow-deadline-exceeded-now
workflow-deadline-exceeded-reason workflow-deadline-exceeded-workflow-id workflow-definition
workflow-definition-budget workflow-definition-data workflow-definition-deadline
workflow-definition-dependencies workflow-definition-description workflow-definition-hash
workflow-definition-id workflow-definition-id-of workflow-definition-input-schema
workflow-definition-invalid workflow-definition-max-parallel workflow-definition-max-turns
workflow-definition-metadata workflow-definition-name workflow-definition-output-schema
workflow-definition-parallel-p workflow-definition-policies workflow-definition-steps
workflow-definition-timeout workflow-definition-version workflow-delegation-chain
workflow-dependency-cycle workflow-description workflow-dispatch-step workflow-error
workflow-execute-activity workflow-execution-principal workflow-find-definition
workflow-find-step workflow-id workflow-idempotency-key workflow-initiating-principal
workflow-input workflow-instance workflow-instance-data workflow-instance-definition
workflow-instance-from-data workflow-instance-id workflow-instance-key-string
workflow-instance-result workflow-lease-lost workflow-lease-lost-owner
workflow-lease-lost-reason workflow-lease-lost-step-id workflow-lease-lost-workflow-id
workflow-max-turns workflow-metadata workflow-output workflow-output-parser-spec
workflow-output-parser-spec-p workflow-pause workflow-plan-invalid
workflow-plan-invalid-plan-id workflow-plan-invalid-reason workflow-reconcile workflow-recover
workflow-recovery-failed workflow-recovery-failed-reason workflow-recovery-failed-workflow-id
workflow-register-definition workflow-registry workflow-registry-core-plugin
workflow-registry-find workflow-registry-ids workflow-registry-register
workflow-registry-remove workflow-registry-workflows workflow-require-manual-intervention
workflow-resume workflow-resume-at workflow-run-result workflow-run-result-condition
workflow-run-result-final-output workflow-run-result-run-id workflow-run-result-step-results
workflow-run-result-stop-reason workflow-run-result-structured-outputs
workflow-run-result-workflow-id workflow-schedule-ready-steps workflow-security-denied
workflow-security-denied-reason workflow-security-denied-step-id
workflow-security-denied-workflow-id workflow-service workflow-service-activity-effect-handler
workflow-service-activity-handler workflow-service-activity-handlers
workflow-service-activity-record workflow-service-activity-records
workflow-service-agent-factory workflow-service-append-event workflow-service-approval-hook
workflow-service-approval-manager workflow-service-checkpoint workflow-service-checkpoints
workflow-service-compiler workflow-service-effect-pipeline workflow-service-event-log
workflow-service-event-sink workflow-service-execute-effect-activity workflow-service-health
workflow-service-id workflow-service-instance workflow-service-instances
workflow-service-legacy-registry workflow-service-optimizer workflow-service-planner
workflow-service-reconciler workflow-service-report workflow-service-security-manager
workflow-service-security-pipeline workflow-service-signal-service
workflow-service-skill-registry workflow-service-step-leases workflow-service-task-service
workflow-service-timer-service workflow-service-validator workflow-service-version-registry
workflow-signal workflow-signal-find workflow-signal-invalid workflow-signal-invalid-reason
workflow-signal-invalid-signal-id workflow-signal-invalid-workflow-id workflow-signal-service
workflow-signals workflow-start workflow-started-at workflow-state-conflict
workflow-state-conflict-actual-version workflow-state-conflict-expected-version
workflow-state-conflict-from workflow-state-conflict-reason workflow-state-conflict-to
workflow-state-conflict-workflow-id workflow-state-p workflow-state-version workflow-status
workflow-step workflow-step-count workflow-step-definition workflow-step-definition-data
workflow-step-description workflow-step-failed workflow-step-failed-reason
workflow-step-failed-step-id workflow-step-failed-workflow-id workflow-step-id
workflow-step-instance workflow-step-instance-data workflow-step-instance-from-data
workflow-step-instance-id workflow-step-instances workflow-step-lease workflow-step-lease-epoch
workflow-step-lease-expires-at workflow-step-lease-fencing-token
workflow-step-lease-heartbeat-at workflow-step-lease-owner workflow-step-lease-step-id
workflow-step-lease-store workflow-step-lease-valid-p workflow-step-lease-workflow-id
workflow-step-max-turns workflow-step-metadata workflow-step-prompt workflow-step-result
workflow-step-result-agent-run-result workflow-step-result-condition workflow-step-result-index
workflow-step-result-output workflow-step-result-prompt workflow-step-result-status
workflow-step-result-step-id workflow-step-result-structured-output workflow-step-skill-id
workflow-step-state-p workflow-step-terminal-state-p workflow-steps workflow-tenant-id
workflow-terminal-state-p workflow-timer workflow-timer-find workflow-timer-service
workflow-timers workflow-transition-state workflow-transition-step-state workflow-version
workflow-version-activities workflow-version-activity workflow-version-activity-count
workflow-version-approval-decision workflow-version-budget workflow-version-content-hash
workflow-version-data workflow-version-deadline workflow-version-decide
workflow-version-description workflow-version-find workflow-version-from-data
workflow-version-id workflow-version-max-parallel workflow-version-max-turns
workflow-version-metadata workflow-version-mismatch workflow-version-of
workflow-version-parallel-p workflow-version-pin workflow-version-register
workflow-version-registry workflow-version-registry-ids workflow-version-registry-remove
workflow-version-registry-versions workflow-version-run-result-activity-results
workflow-version-run-result-compensation-results workflow-version-run-result-definition-hash
workflow-version-run-result-final-output workflow-version-run-result-outputs
workflow-version-run-result-resume-at workflow-version-run-result-stop-reason
workflow-version-run-result-structured-outputs workflow-version-run-result-version
workflow-version-run-result-waiting-for workflow-version-run-result-waiting-kind
workflow-version-run-result-workflow-id workflow-version-signal workflow-version-timeout
workflow-version-valid-p workflow-version-version workflow-waiting-for workflow-waiting-kind
workflow-extension-events workflow-version-extension-events workflow-version-signal-payload
```

### skills

Current unique exports: 485

```text
+installation-statuses+ +marketplace-trust-levels+ +skill-default-instruction-budget+
+skill-discovery-modes+ +skill-event-types+ +skill-package-manifest-version+
+skill-package-max-file-bytes+ +skill-package-max-files+ +skill-package-max-total-bytes+
+skill-statuses+ activate-package activate-skill assess-package-security build-capability-bundle
bundle-capability-requirements bundle-constraints bundle-dependencies bundle-description
bundle-id bundle-metadata bundle-name bundle-skills bundle-tools bundle-version bundle-workflows
capability-authorization-denied capability-authorization-denied-capability
capability-authorization-denied-reason capability-bundle capability-bundle-data
capability-bundle-from-data capability-composition capability-composition-bundles
capability-composition-constraints capability-composition-dependencies
capability-composition-dependency-lock capability-composition-graph capability-composition-id
capability-composition-invalid capability-composition-invalid-reason
capability-composition-metadata capability-composition-requirements
capability-composition-skills capability-composition-tools capability-composition-workflows
capability-dependency-conflict capability-dependency-conflict-id
capability-dependency-conflict-reason capability-dependency-lock capability-dependency-lock-data
capability-dependency-lock-from-data capability-discovery-failed
capability-discovery-failed-reason capability-error capability-graph capability-graph-add-edge
capability-graph-add-node capability-graph-circular-p capability-graph-data
capability-graph-edge-from capability-graph-edge-kind capability-graph-edge-to
capability-graph-edges capability-graph-node-id capability-graph-node-kind
capability-graph-node-metadata capability-graph-node-version capability-graph-nodes
capability-lock-bundle-id capability-lock-bundle-version capability-lock-created-at
capability-lock-entries capability-lock-hash capability-lock-metadata capability-lock-version
capability-permission-expansion capability-permission-expansion-id
capability-permission-expansion-reason capability-publisher capability-requirement
capability-requirement-capabilities capability-requirement-data capability-requirement-from-data
capability-requirement-id capability-requirement-kind capability-requirement-metadata
capability-requirement-permissions capability-requirement-required-p
capability-requirement-unsatisfied capability-requirement-unsatisfied-id
capability-requirement-unsatisfied-reason capability-requirement-version-constraint
capability-version-unavailable capability-version-unavailable-id
capability-version-unavailable-reason coerce-skill-discovery-request
coerce-skill-selection-request compose-capabilities constant-time-string-equal-p
context-skill-catalog context-skill-registry deactivate-skill define-capability-bundle
define-discovery-policy define-skill define-skill-package discover-capability-bundles
discover-package discover-skill-files discover-skills download-package duplicate-skill
duplicate-skill-id evaluate-skill-fit find-marketplace-package find-publisher find-skill
hmac-sha256-hex inject-skill-catalog install-package install-skill-catalog install-skill-loader
install-skill-registry installation-activated-at installation-artifact-reference
installation-content-hash installation-dependency-lock installation-id installation-installed-at
installation-metadata installation-package-id installation-skills installation-status
installation-tools installation-version invalid-capability-bundle
invalid-capability-bundle-reason invalid-skill invalid-skill-descriptor invalid-skill-layer
invalid-skill-package invalid-skill-package-reason invalid-skill-selection
invalidate-skill-catalog-visibility list-installations list-publishers list-skills
load-marketplace-directory load-skill-file load-skill-package-directory load-skill-registry
make-capability-bundle make-capability-bundle-from-form make-capability-composition
make-capability-dependency-lock make-capability-graph make-capability-publisher
make-capability-requirement make-marketplace make-package-dependency-lock
make-package-installation make-package-quality-report make-skill make-skill-catalog
make-skill-discovery-request make-skill-from-form make-skill-layer make-skill-package
make-skill-package-manifest make-skill-package-manifest-from-form make-skill-package-signature
make-skill-packager make-skill-registry make-skill-selection-request marketplace
marketplace-directory marketplace-entries marketplace-entry-metadata marketplace-entry-package
marketplace-entry-package-id marketplace-entry-publisher-id marketplace-entry-quality-report
marketplace-entry-revocation-reason marketplace-entry-revoked-p marketplace-entry-trust-level
marketplace-entry-version marketplace-kind marketplace-metadata marketplace-name
marketplace-package-entry marketplace-package-revoked-p package-authorization-denied
package-authorization-denied-id package-authorization-denied-reason package-dependency-conflict
package-dependency-conflict-dependency-id package-dependency-conflict-id
package-dependency-conflict-reason package-dependency-lock package-dependency-lock-created-at
package-dependency-lock-data package-dependency-lock-entries package-dependency-lock-from-data
package-dependency-lock-hash package-dependency-lock-metadata package-dependency-lock-root-id
package-dependency-lock-root-version package-incompatible package-incompatible-id
package-incompatible-reason package-installation package-installation-data
package-installation-from-data package-integrity-failed package-integrity-failed-id
package-integrity-failed-reason package-manifest-compatibility package-manifest-contents
package-manifest-data package-manifest-dependencies package-manifest-dependency-entries
package-manifest-description package-manifest-from-data package-manifest-hash
package-manifest-id package-manifest-license package-manifest-metadata package-manifest-name
package-manifest-publisher-id package-manifest-publisher-name package-manifest-security
package-manifest-skills package-manifest-tests package-manifest-tools package-manifest-type
package-manifest-version package-manifest-version-string package-manifest-workflows
package-not-found package-not-found-id package-not-found-version package-quality-report
package-revoked package-revoked-id package-revoked-reason package-signature-algorithm
package-signature-content-hash package-signature-data package-signature-from-data
package-signature-invalid package-signature-invalid-id package-signature-invalid-reason
package-signature-key-id package-signature-manifest-hash package-signature-metadata
package-signature-signed-at package-signature-value package-signing-payload package-status
publish-package publisher-id publisher-key-record publisher-keys publisher-metadata
publisher-name publisher-status publisher-trust-level quality-report-findings
quality-report-metadata quality-report-package-id quality-report-review-status
quality-report-score quality-report-test-status quality-report-version register-publisher
register-skill register-skill-event-contracts register-skill-persistence-codecs
render-skill-catalog render-skill-context render-skill-prompt resolve-capability-dependencies
resolve-package-dependencies resolve-skill resolve-skill-requirements revoke-package
revoke-publisher revoke-skill search-marketplace select-skill select-skills sha256-hex
sign-skill-package skill skill-catalog skill-catalog-add-layer skill-catalog-find
skill-catalog-for-scope skill-catalog-ids skill-catalog-injected-p skill-catalog-layer-of
skill-catalog-layers skill-catalog-load skill-catalog-registry skill-catalog-reload
skill-catalog-remove-layer skill-catalog-revision skill-catalog-select skill-catalog-skills
skill-categories skill-category skill-constraints skill-content-hash skill-context
skill-context-bounded-p skill-context-build skill-context-constraints skill-context-instructions
skill-context-integrity skill-context-metadata skill-context-name skill-context-provenance
skill-context-skill-id skill-context-source skill-context-source-marker skill-context-tools
skill-context-truncated-p skill-context-untrusted-p skill-context-version
skill-context-workflows skill-definition skill-definition-invalid
skill-definition-invalid-reason skill-dependencies skill-dependency-unresolved
skill-dependency-unresolved-id skill-dependency-unresolved-reason skill-description
skill-discovery-request skill-discovery-request-discovery-mode
skill-discovery-request-include-inactive-p skill-discovery-request-include-incompatible-p
skill-error skill-failure-handling skill-from-data skill-id skill-incompatible
skill-incompatible-id skill-incompatible-reason skill-input-schema skill-instructions
skill-keywords skill-layer skill-layer-directory skill-layer-name skill-layer-priority
skill-load-error skill-loader-tool-definition skill-metadata skill-name skill-not-active
skill-not-active-id skill-not-active-reason skill-not-active-status skill-not-found
skill-not-found-id skill-output-schema skill-package skill-package-artifact-reference
skill-package-content-hash skill-package-data skill-package-error
skill-package-expected-content-hash skill-package-file skill-package-files
skill-package-from-data skill-package-id skill-package-integrity-valid-p skill-package-manifest
skill-package-manifest-hash skill-package-metadata skill-package-publisher-id
skill-package-revocation-reason skill-package-revoked-p skill-package-signature
skill-package-source skill-package-trust-level skill-package-version skill-packager
skill-packager-approval-hook skill-packager-artifact-owner skill-packager-artifact-service
skill-packager-authorization-hook skill-packager-catalog skill-packager-event-sink
skill-packager-install skill-packager-marketplace skill-packager-metadata skill-packager-policy
skill-packager-registry skill-packager-security-pipeline skill-packager-tool-provider-registry
skill-packager-tool-registry skill-packager-uninstall skill-provenance skill-quality-criteria
skill-registry skill-registry-all-skills skill-registry-attach-scope skill-registry-find
skill-registry-ids skill-registry-missing skill-registry-register skill-registry-remove
skill-registry-scope skill-registry-skills skill-registry-versions-for skill-requirements
skill-requirements-unmet skill-requirements-unmet-id skill-requirements-unmet-reason
skill-security-requirements skill-selection-request skill-selection-request-allow-non-active-p
skill-selection-request-available-capabilities skill-selection-request-available-tools
skill-selection-request-available-workflows skill-selection-request-capabilities
skill-selection-request-category skill-selection-request-max-instructions-chars
skill-selection-request-max-results skill-selection-request-metadata
skill-selection-request-mode skill-selection-request-policy skill-selection-request-query
skill-selection-request-required-tools skill-selection-request-required-workflows
skill-selection-request-runtime-version skill-selection-request-tags skill-selection-result
skill-selection-result-compatible-p skill-selection-result-metadata
skill-selection-result-missing-capabilities skill-selection-result-missing-tools
skill-selection-result-missing-workflows skill-selection-result-plist
skill-selection-result-provenance skill-selection-result-reasons
skill-selection-result-required-capabilities skill-selection-result-required-tools
skill-selection-result-required-workflows skill-selection-result-requirements-met-p
skill-selection-result-score skill-selection-result-skill skill-selection-result-skill-id
skill-selection-result-version skill-status skill-status-reason skill-tags skill-to-data
skill-tool-references skill-version skill-version-conflict skill-version-conflict-id
skill-workflow-references transition-skill-status uninstall-package unknown-skill
unknown-skill-id unregister-skill update-package valid-skill-status-p valid-skill-transition-p
valid-version-string-p validate-capability-composition validate-skill-compatibility
verify-package verify-package-integrity verify-package-signature verify-skill-package-integrity
version-compare version-equal-p version-greater-or-equal-p version-greater-p version-satisfies-p
```

### subagent

Current unique exports: 91

```text
+subagent-manager-service-contract-version+ duplicate-managed-subagent invalid-subagent
invalid-subagent-execution local-subagent-provider make-isolated-subagent-context make-subagent
make-subagent-manager make-subagent-manager-core-plugin managed-subagent managed-subagent-agent
managed-subagent-depth managed-subagent-forked-from managed-subagent-forked-p
managed-subagent-interrupted-p managed-subagent-name managed-subagent-parent-name
managed-subagent-provider-id managed-subagent-result managed-subagent-scope
managed-subagent-session-handle managed-subagent-session-id managed-subagent-status
managed-subagent-task run-subagent run-subagent-tasks subagent subagent-budget-exceeded
subagent-budget-exceeded-kind subagent-budget-exceeded-limit subagent-budget-exceeded-tool-id
subagent-budget-exceeded-used subagent-cancel subagent-capacity-exceeded subagent-depth-exceeded
subagent-error subagent-id subagent-interrupt subagent-lineage subagent-manager
subagent-manager-active-count subagent-manager-backend subagent-manager-core-plugin
subagent-manager-find subagent-manager-fork subagent-manager-list
subagent-manager-max-active-subagents subagent-manager-max-depth subagent-manager-names
subagent-manager-providers subagent-manager-session-ids subagent-manager-spawn subagent-max-tokens
subagent-max-tool-calls subagent-max-turns subagent-model subagent-provider subagent-provider-id
subagent-provider-ids subagent-provider-open-session subagent-provider-registry
subagent-provider-run subagent-retry-policy subagent-run-result subagent-run-result-agent
subagent-run-result-agent-run-result subagent-run-result-budget-exceeded-p
subagent-run-result-condition subagent-run-result-context subagent-run-result-depth
subagent-run-result-forked-p subagent-run-result-name subagent-run-result-output
subagent-run-result-session-id subagent-run-result-status subagent-run-result-stop-reason
subagent-run-result-subagent-id subagent-run-result-task subagent-run-result-tool-call-count
subagent-run-result-turns subagent-scope subagent-send-message subagent-status
subagent-system-prompt subagent-temperature subagent-timeout subagent-tool-executor
subagent-tool-registry subagent-wait unknown-managed-subagent unknown-subagent-provider
```

### product-runtime

Current unique exports: 37

```text
+orchestration-runtime-service-contract-version+ context-orchestration-runtime
install-orchestration-runtime load-workflow-file load-workflow-registry make-orchestration-runtime
make-orchestration-runtime-core-plugin orchestration-cancel-subagent
orchestration-inject-skill-catalog orchestration-interrupt-subagent orchestration-register-job
orchestration-register-tools orchestration-register-workflow orchestration-reload-skill-catalog
orchestration-run-due-jobs orchestration-runtime orchestration-runtime-core-plugin
orchestration-runtime-report orchestration-runtime-skill-catalog orchestration-runtime-subagent-list
orchestration-runtime-subagent-manager orchestration-runtime-tool-executor
orchestration-runtime-tool-registry orchestration-runtime-workflow-agent-factory
orchestration-runtime-workflow-registry orchestration-session-job-manager
orchestration-session-state-for orchestration-skill-text orchestration-tool-definitions
orchestration-tool-id-p orchestration-tool-ids orchestration-workflow-result-summary project-jobs
project-orchestration-state project-subagents resume-orchestration-workflow
run-orchestration-workflow
```

<!-- r401-mapping:end -->

## 4. Approved facade and export budgets

The facade inclusion rule is: keep public record types and their constructors,
primary operations, registry/provider extension protocols, durable
projection/restore/serialization entry points, and structured condition
classes/readers; exclude implementation transition helpers, model tool wiring
owned by the product runtime, and internal diagnostic/payload helpers.

The architecture export-budget check parses these lists and budgets, verifies
they are subsets of the mapping, and fails on drift.

Excluded from the target facade (15 symbols, retained as internal or owned by
the corresponding module):

- `protocol`: `handoff-request-transition` — internal transition helper;
  callers use `accept-handoff`, `complete-handoff`, `reject-handoff`, and
  `cancel-handoff`.
- `task/registry`: `task-tool-definitions`,
  `planning-tool-definitions`, `planning-tool-handlers`,
  `job-tool-definitions`, `job-tool-handlers` — model-facing tool wiring owned
  by the product runtime and internal there; core task, planning, and job store
  operations remain public.
- `coordination`: `coordination-run-extension-events` — projection/diagnostic
  event-log helper used only by module projections and tests.
- `workflow`: `workflow-extension-events`,
  `workflow-version-extension-events`, `workflow-version-signal-payload` —
  internal durable-event/payload helpers; public projections, decisions,
  resume, and workflow types remain in the facade.
- `skills`: `skill-catalog-add-layer`, `skill-catalog-remove-layer`,
  `skill-catalog-layer-of`, `skill-catalog-injected-p`,
  `invalidate-skill-catalog-visibility` — internal catalog-mutation and
  introspection helpers; public service helpers, `skill-catalog-reload`, and
  `inject-skill-catalog` remain.

<!-- r401-facade:start -->

### protocol

Target facade budget: 244

```text
+agent-message-types+ +budget-resources+ accept-handoff acknowledge-agent-message
agent-group-unavailable agent-group-unavailable-group-id agent-group-unavailable-reason
agent-handoff agent-message agent-message-causation-id agent-message-content-type
agent-message-conversation-id agent-message-correlation-id agent-message-created-at
agent-message-expires-at agent-message-group-id agent-message-id agent-message-message-type
agent-message-metadata agent-message-payload agent-message-recipient-agent-id
agent-message-recipient-group-id agent-message-run-id agent-message-sender-agent-id
agent-message-sequence agent-message-session-id agent-message-task-id agent-message-trust-level
agent-not-registered agent-not-registered-agent-id agent-not-registered-reason agent-result
agent-result-agent-id agent-result-artifacts agent-result-completed-p agent-result-confidence
agent-result-created-at agent-result-from-plist agent-result-id agent-result-metadata
agent-result-output agent-result-output-schema agent-result-provenance agent-result-run-id
agent-result-status agent-result-task-id agent-result-to-plist agent-unavailable
agent-unavailable-agent-id agent-unavailable-reason aggregate-results aggregation-conflict
aggregation-failed aggregation-failed-reason authorize-tenant-isolation blackboard
blackboard-access-denied blackboard-artifact blackboard-artifact-history blackboard-artifacts
blackboard-default-access-policy blackboard-id blackboard-metadata blackboard-publish
blackboard-snapshot blackboard-update blackboard-version-conflict budget-child budget-children
budget-data budget-deadline budget-exceeded-p budget-expired-p budget-id budget-limit budget-parent
budget-remaining budget-used cancel-handoff charge-budget check-budget check-capability-delegation
complete-handoff coordination-budget coordination-budget-exceeded coordination-budget-max-agent-runs
coordination-budget-max-child-tasks coordination-budget-max-input-tokens
coordination-budget-max-model-requests coordination-budget-max-output-tokens
coordination-budget-max-recursion-depth coordination-budget-max-tool-calls
coordination-budget-max-wall-clock create-shared-context dead-letter-message delegation-context
delegation-context-can-delegate-p delegation-context-chain delegation-context-child
delegation-context-data delegation-context-depth delegation-context-id delegation-context-parent
delegation-context-root-id delegation-denied delegation-denied-agent-id delegation-denied-reason
delegation-denied-requested-capabilities delegation-depth-exceeded effective-delegated-capabilities
handoff-artifacts handoff-budget handoff-capability-grants handoff-context
handoff-delegation-context handoff-error handoff-failed handoff-failed-reason handoff-from-agent
handoff-history handoff-id handoff-metadata handoff-request handoff-result handoff-run-id
handoff-status handoff-task handoff-to-agent invalid-agent-result invalid-blackboard
invalid-delegation-context invalid-handoff invalid-handoff-transition invalid-orchestration-message
make-agent-message make-agent-result make-blackboard make-coordination-budget
make-delegation-context make-message-router make-orchestration-budget make-orchestration-message
message-delivery-failed message-delivery-failed-message-id message-delivery-failed-reason
message-expired message-expired-expires-at message-expired-message-id message-expired-now
message-router message-router-dead-letters message-router-history message-router-inbox-count
message-router-publish message-router-receipt message-router-register-agent
message-router-register-group message-router-register-task-agent message-router-registered-agents
message-router-subscribe message-router-subscriptions message-router-unsubscribe
message-subscription-id orchestration-budget orchestration-budget-exceeded
orchestration-budget-exceeded-limit orchestration-budget-exceeded-requested
orchestration-budget-exceeded-resource orchestration-budget-exceeded-used orchestration-error
orchestration-error-run-id orchestration-message orchestration-message-causation-id
orchestration-message-content-type orchestration-message-conversation-id
orchestration-message-correlation-id orchestration-message-created-at orchestration-message-data
orchestration-message-expires-at orchestration-message-from-data orchestration-message-group-id
orchestration-message-id orchestration-message-kind orchestration-message-message-type
orchestration-message-metadata orchestration-message-payload orchestration-message-recipient
orchestration-message-recipient-agent-id orchestration-message-recipient-group-id
orchestration-message-run-id orchestration-message-sender orchestration-message-sender-agent-id
orchestration-message-sequence orchestration-message-session-id orchestration-message-task-id
orchestration-message-timestamp orchestration-message-trust-level project-agent-messages
project-blackboards project-handoffs publish-task-artifact receive-agent-message
register-orchestration-persistence-codecs reject-handoff request-handoff resolve-result-conflicts
restore-blackboard results-conflict-p retrieve-task-artifact retry-agent-message route-agent-message
send-agent-message share-agent-context shared-artifact shared-artifact-access-policy
shared-artifact-content shared-artifact-created-at shared-artifact-id shared-artifact-metadata
shared-artifact-owner shared-artifact-provenance shared-artifact-schema shared-artifact-trust-level
shared-artifact-updated-at shared-artifact-version subscribe-agent-messages task-assignment-failed
task-assignment-failed-agent-id task-assignment-failed-reason task-assignment-failed-task-id
task-cycle-detected task-dependency-error task-dependency-error-dependency-id
task-dependency-error-reason task-dependency-error-task-id task-result-invalid
task-result-invalid-reason tenant-isolation-allowed-p unknown-blackboard-artifact
unknown-message-subscription unsubscribe-agent-messages update-shared-context validate-agent-result
validate-agent-results
```

### task/registry

Target facade budget: 184

```text
agent-definition-to-descriptor agent-descriptor agent-descriptor-capabilities
agent-descriptor-content-hash agent-descriptor-data agent-descriptor-description
agent-descriptor-from-data agent-descriptor-id agent-descriptor-input-schema
agent-descriptor-metadata agent-descriptor-name agent-descriptor-output-schema
agent-descriptor-registry-ids agent-descriptor-resource-requirements
agent-descriptor-supported-tasks agent-descriptor-to-definition agent-descriptor-tool-ids
agent-descriptor-type agent-descriptor-valid-p agent-descriptor-version assign-task background-job
cancel-session-goal cancel-task commit-task-plan complete-session-goal continue-session-goal
coordinator-assignments coordinator-task-service create-task decompose-task
discover-agent-descriptors discover-agents duplicate-agent-descriptor duplicate-job duplicate-task
enter-plan-mode execute-task exit-plan-mode find-agent-definition find-agent-descriptor get-task
get-task-result goal-continuation-message invalid-agent-descriptor invalid-job
invalid-planning-state invalid-task invalid-task-transition job-condition job-emit-output
job-failed-p job-id job-kind job-manager job-manager-find job-manager-jobs job-manager-register
job-manager-run-due-jobs job-manager-run-job job-manager-schedule job-manager-schedules
job-output-ring job-result job-schedule job-schedule-due-at job-schedule-job-id job-status
list-agent-definitions list-agent-descriptors make-agent-descriptor make-agent-descriptor-registry
make-job-manager make-task-assignment make-task-plan make-task-resource-requirements
make-task-result make-task-store make-todo-item plan-mode-p plan-mode-state project-task-plans
project-tasks project-todos register-agent-definition register-agent-descriptor
registry-agent-descriptor retry-task retry-task-assignment session-goal set-session-goal submit-task
task-assigned-agent-id task-assignment task-assignment-agent-id task-assignment-assigned-at
task-assignment-budget task-assignment-capability-grants task-assignment-deadline
task-assignment-from-plist task-assignment-id task-assignment-idempotency-key
task-assignment-metadata task-assignment-status task-assignment-task-id task-assignment-to-plist
task-blocked-by task-budget task-created-at task-deadline task-dependency-cycle task-description
task-error task-id task-input task-metadata task-owner task-parent-task-id task-plan
task-plan-aggregation-policy task-plan-assignments task-plan-budget task-plan-dependencies
task-plan-from-plist task-plan-id task-plan-metadata task-plan-root-task-id task-plan-status
task-plan-tasks task-plan-to-plist task-projection task-record task-record-from-plist
task-record-to-plist task-resource-requirements task-resource-requirements-data
task-resource-requirements-execution-profile task-resource-requirements-from-data
task-resource-requirements-max-model-concurrency task-resource-requirements-max-tool-concurrency
task-resource-requirements-memory-budget task-resource-requirements-model-class
task-resource-requirements-network-access task-resource-requirements-timeout task-result
task-result-artifacts task-result-content task-result-from-plist task-result-metadata task-result-of
task-result-status task-result-task-id task-revision task-revision-conflict task-status task-store
task-store-assign task-store-block task-store-cancel task-store-complete task-store-create
task-store-fail task-store-find task-store-pause task-store-query task-store-queue
task-store-requeue task-store-resume task-store-start task-store-tasks task-store-transition
task-store-update task-store-wait task-terminal-status-p task-title task-write-scopes
unknown-agent-descriptor unknown-job unknown-task unregister-agent-definition
unregister-agent-descriptor valid-task-transition-p validate-task-plan write-todos
```

### coordination

Target facade budget: 169

```text
+orchestration-scheduler-service-contract-version+ +supervision-policies+ abort-coordination
add-agent-to-group agent-group agent-group-active-p agent-group-coordinator agent-group-disposed-p
agent-group-id agent-group-member agent-group-member-allowed-capabilities
agent-group-member-communication-policy agent-group-member-from-plist agent-group-member-ids
agent-group-member-metadata agent-group-member-role agent-group-member-task-assignment-policy
agent-group-member-to-plist agent-group-members agent-group-metadata agent-group-name
agent-group-policy agent-group-registry-groups agent-group-registry-ids agent-group-report
agent-group-revision agent-group-state agent-group-stopped-p agent-group-strategy agent-group-type
agent-selection-denied agent-selection-denied-agent-id agent-selection-denied-decision
agent-selection-denied-denied-agent-ids agent-selection-denied-reason agent-selection-denied-task-id
aggregate-coordination-results authorize-agent-selection cancel-child-task cancel-coordination
collect-coordination-results coordinate-agent-group coordination-budget-feedback
coordination-budget-feedback-record-execution-result coordination-budget-feedback-snapshot
coordination-budget-feedback-sync-execution-ledger coordination-result-usage coordination-status
coordination-strategy coordination-strategy-kind coordination-strategy-name
coordination-strategy-policy coordinator-cancel coordinator-cancel-task
coordinator-cancellation-token coordinator-dispatch-task coordinator-handoffs
coordinator-record-agent-usage coordinator-report coordinator-run-manager
coordinator-run-ready-tasks coordinator-run-task-graph coordinator-submit-task
coordinator-supervisor coordinator-sync-execution-ledger coordinator-task-store
coordinator-tenant-id create-agent-group create-coordination-run create-orchestration-run
define-agent-group dispatch-coordination dispose-agent-group drain-agent-group duplicate-agent-group
duplicate-supervisor-child escalate-to-coordinator evaluate-agent-selection-security
execute-coordination execute-orchestration-run finalize-coordination find-agent-group
find-agent-group-member initialize-coordination invalid-agent-group invalid-agent-group-transition
invalid-coordination invalid-coordinator invalid-orchestration-scheduler invalid-supervisor
make-agent-group make-agent-group-member make-agent-group-registry
make-blackboard-coordination-strategy make-coordination-budget-feedback make-coordination-strategy
make-debate-review-coordination-strategy make-dynamic-coordination-strategy
make-hierarchical-coordination-strategy make-orchestration-coordinator make-orchestration-scheduler
make-orchestration-scheduler-core-plugin make-parallel-coordination-strategy
make-run-manager-agent-executor make-sequential-coordination-strategy make-supervisor
make-supervisor-worker-coordination-strategy orchestration-coordinator orchestration-scheduler
orchestration-scheduler-core-plugin plan-coordination project-agent-group project-agent-groups
project-coordination-run project-coordination-runs project-supervisor-state project-supervisors
reassign-task reduce-concurrency register-agent-group remove-agent-from-group request-human-approval
restore-agent-group restore-coordination-run restore-coordination-runs restore-supervisor
resume-coordination run-coordination-strategy scheduler-history scheduler-max-concurrent
scheduler-max-concurrent-per-agent scheduler-plan scheduler-policy scheduler-run-task-graph
scheduler-run-wave skip-optional-task start-agent-group stop-agent-group supervisor
supervisor-cancel supervisor-cancellation-token supervisor-child supervisor-child-budget
supervisor-child-cancellation-token supervisor-child-condition-text supervisor-child-depth
supervisor-child-id supervisor-child-parent-id supervisor-child-restart-count
supervisor-child-result supervisor-child-settled-at supervisor-child-started-at
supervisor-child-status supervisor-child-task supervisor-children supervisor-delegate
supervisor-detect-stuck-children supervisor-find-child supervisor-health supervisor-id
supervisor-max-restarts supervisor-policy supervisor-restart-backoff supervisor-run-child
suspend-coordination unknown-supervisor-child unregister-agent-group valid-agent-group-transition-p
validate-coordination-plan
```

### workflow

Target facade budget: 635

```text
+approval-decisions+ +approval-statuses+ +human-task-statuses+ +plan-risk-levels+
+plan-statuses+ +signal-statuses+ +timer-statuses+ +workflow-activity-dispatch-effect-type+
+workflow-activity-statuses+ +workflow-backoff-kinds+ +workflow-event-types+
+workflow-output-parser-types+ +workflow-reconciliation-results+
+workflow-registry-service-contract-version+ +workflow-service-contract-version+
+workflow-state-transition-table+ +workflow-states+ +workflow-step-kinds+
+workflow-step-state-transition-table+ +workflow-step-states+ +workflow-step-terminal-states+
+workflow-terminal-states+ acquire-workflow-step-lease activate-plan-revision activity-attempt
activity-completed-at activity-external-reference activity-id activity-idempotency-key
activity-input-reference activity-metadata activity-record-data activity-result-reference
activity-started-at activity-status activity-step-id activity-type activity-workflow-id
approval-action-hash approval-action-parameters approval-action-summary
approval-approver-policy approval-capability-scope approval-decided-at approval-decided-by
approval-decision approval-decision-p approval-decision-reason approval-definition-version
approval-expires-at approval-id approval-manager approval-manager-event-log
approval-manager-find approval-manager-id approval-manager-requests approval-metadata
approval-principal-id approval-request approval-request-binding-matches-p approval-request-data
approval-request-expired-p approval-request-from-data approval-requested-by approval-status
approval-status-p approval-step-id approval-target-resource approval-workflow-id approve-plan
approve-request assess-plan-risk budget-current-usage budget-max-concurrency
budget-max-duration budget-max-model-cost budget-max-model-tokens budget-max-tool-calls
cancel-workflow-timer charge-workflow-budget check-workflow-budget checkpoint-created-at
checkpoint-definition-hash checkpoint-event-position checkpoint-id checkpoint-metadata
checkpoint-sequence checkpoint-state-reference checkpoint-workflow-id
classify-workflow-recovery compile-plan compile-workflow-definition
compute-approval-action-hash create-approval-request create-workflow-checkpoint define-activity
define-approval-policy define-compensation define-plan define-workflow deliver-workflow-signal
deterministic-planner duplicate-workflow duplicate-workflow-id duplicate-workflow-step
duplicate-workflow-step-id duplicate-workflow-version execution-plan execution-plan-from-data
expire-approval extract-constraints fire-due-workflow-timers generate-candidate-plans
human-task human-task-assignment human-task-created-at human-task-due-date
human-task-escalation-policy human-task-id human-task-input-schema human-task-metadata
human-task-output-schema human-task-priority human-task-result human-task-status
human-task-step-id human-task-updated-at human-task-workflow-id inspect-activity-status
install-workflow-activity-effect-handler interpret-goal invalid-workflow
invalid-workflow-activity invalid-workflow-execution invalid-workflow-step
invalid-workflow-template make-approval-manager make-approval-request
make-deterministic-planner make-execution-plan make-human-task make-plan-approval-manager
make-plan-compiler make-plan-optimizer make-plan-revision make-plan-validator make-retry-policy
make-workflow make-workflow-activity make-workflow-activity-dispatch-effect
make-workflow-activity-record make-workflow-budget make-workflow-checkpoint
make-workflow-definition make-workflow-instance make-workflow-registry
make-workflow-registry-core-plugin make-workflow-service make-workflow-signal
make-workflow-signal-service make-workflow-step make-workflow-step-definition
make-workflow-step-lease make-workflow-step-lease-store make-workflow-timer
make-workflow-timer-service make-workflow-version make-workflow-version-registry
normalize-workflow-output-parser optimize-plan optimizer-id parse-workflow-output
plan-approval-manager plan-approval-manager-id plan-assumptions plan-compiler plan-compiler-id
plan-constraints plan-data plan-dependencies plan-estimated-cost plan-estimated-duration
plan-goal plan-id plan-metadata plan-optimizer plan-revision plan-revision-base
plan-revision-data plan-revision-id plan-revision-plan plan-revision-status
plan-revision-summary plan-revision-validation plan-revision-workflow-id plan-risk-assessment
plan-status plan-steps plan-validator plan-version planner-id planner-steps planner-templates
process-workflow-signal project-workflow project-workflow-instance project-workflow-instances
project-workflow-run project-workflow-runs project-workflow-version-run
project-workflow-version-runs reconcile-activity reconcile-workflow recover-workflow
register-workflow-activity-handler register-workflow-event-contracts reject-request
release-workflow-step-lease render-workflow-prompt renew-workflow-step-lease
restore-workflow-checkpoint resume-workflow resume-workflow-version retry-activity
retry-backoff retry-deadline retry-delay-for-attempt retry-errors retry-initial-delay
retry-jitter retry-max-attempts retry-max-delay retry-policy retry-policy-data
retry-policy-from-data retry-policy-metadata retryable-error-p revise-workflow-plan
run-workflow run-workflow-version schedule-workflow-timer signal-id signal-idempotency-key
signal-name signal-payload signal-received-at signal-service-event-log signal-source
signal-status signal-workflow-id step-definition-agent step-definition-approval-expires-at
step-definition-approval-id step-definition-compensation step-definition-condition
step-definition-dependencies step-definition-due-at step-definition-handler step-definition-id
step-definition-idempotency step-definition-input-mapping step-definition-kind
step-definition-max-attempts step-definition-max-iterations step-definition-max-turns
step-definition-metadata step-definition-name step-definition-output
step-definition-output-parser step-definition-output-schema step-definition-retry-delay
step-definition-retry-if step-definition-retry-policy step-definition-run-after-skip-p
step-definition-signal-id step-definition-skill-id step-definition-subworkflow-id
step-definition-timeout step-definition-timeout-policy step-definition-tool-id
step-definition-until step-instance-attempt step-instance-completed-at
step-instance-definition-step-id step-instance-error step-instance-execution-reference
step-instance-id step-instance-idempotency-key step-instance-input step-instance-metadata
step-instance-output step-instance-resume-at step-instance-started-at
step-instance-state-version step-instance-status step-instance-waiting-for
step-instance-waiting-kind step-instance-workflow-id submit-workflow-activity-effect
terminate-activity timer-created-at timer-due-at timer-fired-at timer-id timer-idempotency-key
timer-service-event-log timer-status timer-step-id timer-workflow-id transition-human-task
uninstall-workflow-activity-effect-handler valid-approval-transition-p
valid-workflow-state-transition-p valid-workflow-step-state-transition-p validate-approval
validate-plan validate-plan-revision validate-workflow-step-lease validator-id workflow
workflow-activity workflow-activity-agent workflow-activity-approval-expires-at
workflow-activity-approval-id workflow-activity-compensation workflow-activity-condition
workflow-activity-cycle workflow-activity-depends-on workflow-activity-description
workflow-activity-dispatch-effect-handler workflow-activity-dispatch-service
workflow-activity-due-at workflow-activity-handler workflow-activity-id
workflow-activity-idempotency-key workflow-activity-indeterminate
workflow-activity-indeterminate-activity-id workflow-activity-indeterminate-idempotency-key
workflow-activity-indeterminate-reason workflow-activity-indeterminate-workflow-id
workflow-activity-invalid workflow-activity-invalid-reason workflow-activity-kind
workflow-activity-max-attempts workflow-activity-max-iterations workflow-activity-max-turns
workflow-activity-metadata workflow-activity-output workflow-activity-output-parser
workflow-activity-prompt workflow-activity-record workflow-activity-result-activity-id
workflow-activity-result-attempts workflow-activity-result-output
workflow-activity-result-status workflow-activity-retry-delay workflow-activity-retry-if
workflow-activity-retry-policy workflow-activity-run-after-skip-p workflow-activity-signal-id
workflow-activity-skill-id workflow-activity-subworkflow-id workflow-activity-timeout
workflow-activity-tool-id workflow-activity-until workflow-approval-denied
workflow-approval-denied-reason workflow-approval-expired workflow-approval-expired-approval-id
workflow-approval-expired-expires-at workflow-approval-expired-reason
workflow-approval-expired-workflow-id workflow-budget workflow-budget-data
workflow-budget-exceeded workflow-budget-exceeded-p workflow-budget-exceeded-reason
workflow-budget-exceeded-workflow-id workflow-budget-from-spec workflow-cancel
workflow-cancelled workflow-checkpoint workflow-checkpoint-data workflow-checkpoint-from-data
workflow-classify-recovery workflow-compensate workflow-compensation-failed
workflow-compensation-failed-activity-id workflow-compensation-failed-reason
workflow-compensation-failed-workflow-id workflow-compile workflow-completed-at
workflow-condition-text workflow-correlation-id workflow-create-instance workflow-created-at
workflow-current-state workflow-deadline workflow-deadline-exceeded
workflow-deadline-exceeded-deadline workflow-deadline-exceeded-now
workflow-deadline-exceeded-reason workflow-deadline-exceeded-workflow-id workflow-definition
workflow-definition-budget workflow-definition-data workflow-definition-deadline
workflow-definition-dependencies workflow-definition-description workflow-definition-hash
workflow-definition-id workflow-definition-id-of workflow-definition-input-schema
workflow-definition-invalid workflow-definition-max-parallel workflow-definition-max-turns
workflow-definition-metadata workflow-definition-name workflow-definition-output-schema
workflow-definition-parallel-p workflow-definition-policies workflow-definition-steps
workflow-definition-timeout workflow-definition-version workflow-delegation-chain
workflow-dependency-cycle workflow-description workflow-dispatch-step workflow-error
workflow-execute-activity workflow-execution-principal workflow-find-definition
workflow-find-step workflow-id workflow-idempotency-key workflow-initiating-principal
workflow-input workflow-instance workflow-instance-data workflow-instance-definition
workflow-instance-from-data workflow-instance-id workflow-instance-key-string
workflow-instance-result workflow-lease-lost workflow-lease-lost-owner
workflow-lease-lost-reason workflow-lease-lost-step-id workflow-lease-lost-workflow-id
workflow-max-turns workflow-metadata workflow-output workflow-output-parser-spec
workflow-output-parser-spec-p workflow-pause workflow-plan-invalid
workflow-plan-invalid-plan-id workflow-plan-invalid-reason workflow-reconcile workflow-recover
workflow-recovery-failed workflow-recovery-failed-reason workflow-recovery-failed-workflow-id
workflow-register-definition workflow-registry workflow-registry-core-plugin
workflow-registry-find workflow-registry-ids workflow-registry-register
workflow-registry-remove workflow-registry-workflows workflow-require-manual-intervention
workflow-resume workflow-resume-at workflow-run-result workflow-run-result-condition
workflow-run-result-final-output workflow-run-result-run-id workflow-run-result-step-results
workflow-run-result-stop-reason workflow-run-result-structured-outputs
workflow-run-result-workflow-id workflow-schedule-ready-steps workflow-security-denied
workflow-security-denied-reason workflow-security-denied-step-id
workflow-security-denied-workflow-id workflow-service workflow-service-activity-effect-handler
workflow-service-activity-handler workflow-service-activity-handlers
workflow-service-activity-record workflow-service-activity-records
workflow-service-agent-factory workflow-service-append-event workflow-service-approval-hook
workflow-service-approval-manager workflow-service-checkpoint workflow-service-checkpoints
workflow-service-compiler workflow-service-effect-pipeline workflow-service-event-log
workflow-service-event-sink workflow-service-execute-effect-activity workflow-service-health
workflow-service-id workflow-service-instance workflow-service-instances
workflow-service-legacy-registry workflow-service-optimizer workflow-service-planner
workflow-service-reconciler workflow-service-report workflow-service-security-manager
workflow-service-security-pipeline workflow-service-signal-service
workflow-service-skill-registry workflow-service-step-leases workflow-service-task-service
workflow-service-timer-service workflow-service-validator workflow-service-version-registry
workflow-signal workflow-signal-find workflow-signal-invalid workflow-signal-invalid-reason
workflow-signal-invalid-signal-id workflow-signal-invalid-workflow-id workflow-signal-service
workflow-signals workflow-start workflow-started-at workflow-state-conflict
workflow-state-conflict-actual-version workflow-state-conflict-expected-version
workflow-state-conflict-from workflow-state-conflict-reason workflow-state-conflict-to
workflow-state-conflict-workflow-id workflow-state-p workflow-state-version workflow-status
workflow-step workflow-step-count workflow-step-definition workflow-step-definition-data
workflow-step-description workflow-step-failed workflow-step-failed-reason
workflow-step-failed-step-id workflow-step-failed-workflow-id workflow-step-id
workflow-step-instance workflow-step-instance-data workflow-step-instance-from-data
workflow-step-instance-id workflow-step-instances workflow-step-lease workflow-step-lease-epoch
workflow-step-lease-expires-at workflow-step-lease-fencing-token
workflow-step-lease-heartbeat-at workflow-step-lease-owner workflow-step-lease-step-id
workflow-step-lease-store workflow-step-lease-valid-p workflow-step-lease-workflow-id
workflow-step-max-turns workflow-step-metadata workflow-step-prompt workflow-step-result
workflow-step-result-agent-run-result workflow-step-result-condition workflow-step-result-index
workflow-step-result-output workflow-step-result-prompt workflow-step-result-status
workflow-step-result-step-id workflow-step-result-structured-output workflow-step-skill-id
workflow-step-state-p workflow-step-terminal-state-p workflow-steps workflow-tenant-id
workflow-terminal-state-p workflow-timer workflow-timer-find workflow-timer-service
workflow-timers workflow-transition-state workflow-transition-step-state workflow-version
workflow-version-activities workflow-version-activity workflow-version-activity-count
workflow-version-approval-decision workflow-version-budget workflow-version-content-hash
workflow-version-data workflow-version-deadline workflow-version-decide
workflow-version-description workflow-version-find workflow-version-from-data
workflow-version-id workflow-version-max-parallel workflow-version-max-turns
workflow-version-metadata workflow-version-mismatch workflow-version-of
workflow-version-parallel-p workflow-version-pin workflow-version-register
workflow-version-registry workflow-version-registry-ids workflow-version-registry-remove
workflow-version-registry-versions workflow-version-run-result-activity-results
workflow-version-run-result-compensation-results workflow-version-run-result-definition-hash
workflow-version-run-result-final-output workflow-version-run-result-outputs
workflow-version-run-result-resume-at workflow-version-run-result-stop-reason
workflow-version-run-result-structured-outputs workflow-version-run-result-version
workflow-version-run-result-waiting-for workflow-version-run-result-waiting-kind
workflow-version-run-result-workflow-id workflow-version-signal workflow-version-timeout
workflow-version-valid-p workflow-version-version workflow-waiting-for workflow-waiting-kind
```

### skills

Target facade budget: 480

```text
+installation-statuses+ +marketplace-trust-levels+ +skill-default-instruction-budget+
+skill-discovery-modes+ +skill-event-types+ +skill-package-manifest-version+
+skill-package-max-file-bytes+ +skill-package-max-files+ +skill-package-max-total-bytes+
+skill-statuses+ activate-package activate-skill assess-package-security build-capability-bundle
bundle-capability-requirements bundle-constraints bundle-dependencies bundle-description
bundle-id bundle-metadata bundle-name bundle-skills bundle-tools bundle-version bundle-workflows
capability-authorization-denied capability-authorization-denied-capability
capability-authorization-denied-reason capability-bundle capability-bundle-data
capability-bundle-from-data capability-composition capability-composition-bundles
capability-composition-constraints capability-composition-dependencies
capability-composition-dependency-lock capability-composition-graph capability-composition-id
capability-composition-invalid capability-composition-invalid-reason
capability-composition-metadata capability-composition-requirements
capability-composition-skills capability-composition-tools capability-composition-workflows
capability-dependency-conflict capability-dependency-conflict-id
capability-dependency-conflict-reason capability-dependency-lock capability-dependency-lock-data
capability-dependency-lock-from-data capability-discovery-failed
capability-discovery-failed-reason capability-error capability-graph capability-graph-add-edge
capability-graph-add-node capability-graph-circular-p capability-graph-data
capability-graph-edge-from capability-graph-edge-kind capability-graph-edge-to
capability-graph-edges capability-graph-node-id capability-graph-node-kind
capability-graph-node-metadata capability-graph-node-version capability-graph-nodes
capability-lock-bundle-id capability-lock-bundle-version capability-lock-created-at
capability-lock-entries capability-lock-hash capability-lock-metadata capability-lock-version
capability-permission-expansion capability-permission-expansion-id
capability-permission-expansion-reason capability-publisher capability-requirement
capability-requirement-capabilities capability-requirement-data capability-requirement-from-data
capability-requirement-id capability-requirement-kind capability-requirement-metadata
capability-requirement-permissions capability-requirement-required-p
capability-requirement-unsatisfied capability-requirement-unsatisfied-id
capability-requirement-unsatisfied-reason capability-requirement-version-constraint
capability-version-unavailable capability-version-unavailable-id
capability-version-unavailable-reason coerce-skill-discovery-request
coerce-skill-selection-request compose-capabilities constant-time-string-equal-p
context-skill-catalog context-skill-registry deactivate-skill define-capability-bundle
define-discovery-policy define-skill define-skill-package discover-capability-bundles
discover-package discover-skill-files discover-skills download-package duplicate-skill
duplicate-skill-id evaluate-skill-fit find-marketplace-package find-publisher find-skill
hmac-sha256-hex inject-skill-catalog install-package install-skill-catalog install-skill-loader
install-skill-registry installation-activated-at installation-artifact-reference
installation-content-hash installation-dependency-lock installation-id installation-installed-at
installation-metadata installation-package-id installation-skills installation-status
installation-tools installation-version invalid-capability-bundle
invalid-capability-bundle-reason invalid-skill invalid-skill-descriptor invalid-skill-layer
invalid-skill-package invalid-skill-package-reason invalid-skill-selection list-installations
list-publishers list-skills load-marketplace-directory load-skill-file
load-skill-package-directory load-skill-registry make-capability-bundle
make-capability-bundle-from-form make-capability-composition make-capability-dependency-lock
make-capability-graph make-capability-publisher make-capability-requirement make-marketplace
make-package-dependency-lock make-package-installation make-package-quality-report make-skill
make-skill-catalog make-skill-discovery-request make-skill-from-form make-skill-layer
make-skill-package make-skill-package-manifest make-skill-package-manifest-from-form
make-skill-package-signature make-skill-packager make-skill-registry
make-skill-selection-request marketplace marketplace-directory marketplace-entries
marketplace-entry-metadata marketplace-entry-package marketplace-entry-package-id
marketplace-entry-publisher-id marketplace-entry-quality-report
marketplace-entry-revocation-reason marketplace-entry-revoked-p marketplace-entry-trust-level
marketplace-entry-version marketplace-kind marketplace-metadata marketplace-name
marketplace-package-entry marketplace-package-revoked-p package-authorization-denied
package-authorization-denied-id package-authorization-denied-reason package-dependency-conflict
package-dependency-conflict-dependency-id package-dependency-conflict-id
package-dependency-conflict-reason package-dependency-lock package-dependency-lock-created-at
package-dependency-lock-data package-dependency-lock-entries package-dependency-lock-from-data
package-dependency-lock-hash package-dependency-lock-metadata package-dependency-lock-root-id
package-dependency-lock-root-version package-incompatible package-incompatible-id
package-incompatible-reason package-installation package-installation-data
package-installation-from-data package-integrity-failed package-integrity-failed-id
package-integrity-failed-reason package-manifest-compatibility package-manifest-contents
package-manifest-data package-manifest-dependencies package-manifest-dependency-entries
package-manifest-description package-manifest-from-data package-manifest-hash
package-manifest-id package-manifest-license package-manifest-metadata package-manifest-name
package-manifest-publisher-id package-manifest-publisher-name package-manifest-security
package-manifest-skills package-manifest-tests package-manifest-tools package-manifest-type
package-manifest-version package-manifest-version-string package-manifest-workflows
package-not-found package-not-found-id package-not-found-version package-quality-report
package-revoked package-revoked-id package-revoked-reason package-signature-algorithm
package-signature-content-hash package-signature-data package-signature-from-data
package-signature-invalid package-signature-invalid-id package-signature-invalid-reason
package-signature-key-id package-signature-manifest-hash package-signature-metadata
package-signature-signed-at package-signature-value package-signing-payload package-status
publish-package publisher-id publisher-key-record publisher-keys publisher-metadata
publisher-name publisher-status publisher-trust-level quality-report-findings
quality-report-metadata quality-report-package-id quality-report-review-status
quality-report-score quality-report-test-status quality-report-version register-publisher
register-skill register-skill-event-contracts register-skill-persistence-codecs
render-skill-catalog render-skill-context render-skill-prompt resolve-capability-dependencies
resolve-package-dependencies resolve-skill resolve-skill-requirements revoke-package
revoke-publisher revoke-skill search-marketplace select-skill select-skills sha256-hex
sign-skill-package skill skill-catalog skill-catalog-find skill-catalog-for-scope
skill-catalog-ids skill-catalog-layers skill-catalog-load skill-catalog-registry
skill-catalog-reload skill-catalog-revision skill-catalog-select skill-catalog-skills
skill-categories skill-category skill-constraints skill-content-hash skill-context
skill-context-bounded-p skill-context-build skill-context-constraints skill-context-instructions
skill-context-integrity skill-context-metadata skill-context-name skill-context-provenance
skill-context-skill-id skill-context-source skill-context-source-marker skill-context-tools
skill-context-truncated-p skill-context-untrusted-p skill-context-version
skill-context-workflows skill-definition skill-definition-invalid
skill-definition-invalid-reason skill-dependencies skill-dependency-unresolved
skill-dependency-unresolved-id skill-dependency-unresolved-reason skill-description
skill-discovery-request skill-discovery-request-discovery-mode
skill-discovery-request-include-inactive-p skill-discovery-request-include-incompatible-p
skill-error skill-failure-handling skill-from-data skill-id skill-incompatible
skill-incompatible-id skill-incompatible-reason skill-input-schema skill-instructions
skill-keywords skill-layer skill-layer-directory skill-layer-name skill-layer-priority
skill-load-error skill-loader-tool-definition skill-metadata skill-name skill-not-active
skill-not-active-id skill-not-active-reason skill-not-active-status skill-not-found
skill-not-found-id skill-output-schema skill-package skill-package-artifact-reference
skill-package-content-hash skill-package-data skill-package-error
skill-package-expected-content-hash skill-package-file skill-package-files
skill-package-from-data skill-package-id skill-package-integrity-valid-p skill-package-manifest
skill-package-manifest-hash skill-package-metadata skill-package-publisher-id
skill-package-revocation-reason skill-package-revoked-p skill-package-signature
skill-package-source skill-package-trust-level skill-package-version skill-packager
skill-packager-approval-hook skill-packager-artifact-owner skill-packager-artifact-service
skill-packager-authorization-hook skill-packager-catalog skill-packager-event-sink
skill-packager-install skill-packager-marketplace skill-packager-metadata skill-packager-policy
skill-packager-registry skill-packager-security-pipeline skill-packager-tool-provider-registry
skill-packager-tool-registry skill-packager-uninstall skill-provenance skill-quality-criteria
skill-registry skill-registry-all-skills skill-registry-attach-scope skill-registry-find
skill-registry-ids skill-registry-missing skill-registry-register skill-registry-remove
skill-registry-scope skill-registry-skills skill-registry-versions-for skill-requirements
skill-requirements-unmet skill-requirements-unmet-id skill-requirements-unmet-reason
skill-security-requirements skill-selection-request skill-selection-request-allow-non-active-p
skill-selection-request-available-capabilities skill-selection-request-available-tools
skill-selection-request-available-workflows skill-selection-request-capabilities
skill-selection-request-category skill-selection-request-max-instructions-chars
skill-selection-request-max-results skill-selection-request-metadata
skill-selection-request-mode skill-selection-request-policy skill-selection-request-query
skill-selection-request-required-tools skill-selection-request-required-workflows
skill-selection-request-runtime-version skill-selection-request-tags skill-selection-result
skill-selection-result-compatible-p skill-selection-result-metadata
skill-selection-result-missing-capabilities skill-selection-result-missing-tools
skill-selection-result-missing-workflows skill-selection-result-plist
skill-selection-result-provenance skill-selection-result-reasons
skill-selection-result-required-capabilities skill-selection-result-required-tools
skill-selection-result-required-workflows skill-selection-result-requirements-met-p
skill-selection-result-score skill-selection-result-skill skill-selection-result-skill-id
skill-selection-result-version skill-status skill-status-reason skill-tags skill-to-data
skill-tool-references skill-version skill-version-conflict skill-version-conflict-id
skill-workflow-references transition-skill-status uninstall-package unknown-skill
unknown-skill-id unregister-skill update-package valid-skill-status-p valid-skill-transition-p
valid-version-string-p validate-capability-composition validate-skill-compatibility
verify-package verify-package-integrity verify-package-signature verify-skill-package-integrity
version-compare version-equal-p version-greater-or-equal-p version-greater-p version-satisfies-p
```

### subagent

Target facade budget: 91

```text
+subagent-manager-service-contract-version+ duplicate-managed-subagent invalid-subagent
invalid-subagent-execution local-subagent-provider make-isolated-subagent-context make-subagent
make-subagent-manager make-subagent-manager-core-plugin managed-subagent managed-subagent-agent
managed-subagent-depth managed-subagent-forked-from managed-subagent-forked-p
managed-subagent-interrupted-p managed-subagent-name managed-subagent-parent-name
managed-subagent-provider-id managed-subagent-result managed-subagent-scope
managed-subagent-session-handle managed-subagent-session-id managed-subagent-status
managed-subagent-task run-subagent run-subagent-tasks subagent subagent-budget-exceeded
subagent-budget-exceeded-kind subagent-budget-exceeded-limit subagent-budget-exceeded-tool-id
subagent-budget-exceeded-used subagent-cancel subagent-capacity-exceeded subagent-depth-exceeded
subagent-error subagent-id subagent-interrupt subagent-lineage subagent-manager
subagent-manager-active-count subagent-manager-backend subagent-manager-core-plugin
subagent-manager-find subagent-manager-fork subagent-manager-list
subagent-manager-max-active-subagents subagent-manager-max-depth subagent-manager-names
subagent-manager-providers subagent-manager-session-ids subagent-manager-spawn subagent-max-tokens
subagent-max-tool-calls subagent-max-turns subagent-model subagent-provider subagent-provider-id
subagent-provider-ids subagent-provider-open-session subagent-provider-registry
subagent-provider-run subagent-retry-policy subagent-run-result subagent-run-result-agent
subagent-run-result-agent-run-result subagent-run-result-budget-exceeded-p
subagent-run-result-condition subagent-run-result-context subagent-run-result-depth
subagent-run-result-forked-p subagent-run-result-name subagent-run-result-output
subagent-run-result-session-id subagent-run-result-status subagent-run-result-stop-reason
subagent-run-result-subagent-id subagent-run-result-task subagent-run-result-tool-call-count
subagent-run-result-turns subagent-scope subagent-send-message subagent-status
subagent-system-prompt subagent-temperature subagent-timeout subagent-tool-executor
subagent-tool-registry subagent-wait unknown-managed-subagent unknown-subagent-provider
```

<!-- r401-facade:end -->

## 5. Module boundaries and conformance

- `ailh-orchestration` owns protocol, task/registry, coordination, and
  subagent modules. It does not import workflow, skills, runtime, or control
  internals.
- `ailh-workflow` depends on capability protocols and public contracts,
  including kernel/foundation/llm/tools/agent/session/security/llm, and
  `ailh-skills`; it imports no orchestration internals and no control layer.
- `ailh-skills` depends on kernel/foundation/llm/tools/agent/session protocols
  only and has no control/runtime/orchestration dependency. Workflow imports
  the skill facade for step/activity skill resolution; runtime imports the
  skill facade for catalog/tool wiring.
- `ailh-orchestration-runtime` owns product runtime, projection, and model tool
  wiring over public orchestration/workflow/skills/tool/session protocols;
  orchestration core does not import runtime, control, or product modules.
- Durable workflow/task/orchestration events, projections, codecs, and
  sequential/versioned workflow formats are owned by their domain modules.
- `t/conformance/orchestration-conformance-tests.lisp`
  (`:ailh-orchestration-conformance`) covers deterministic scheduling, DAG
  validation, durable recovery, approvals, skill selection, and the
  cross-module dependency boundaries above.

## 6. Verification

`t/architecture/orchestration-export-budget-tests.lisp` checks that:

- the ownership mapping is exhaustive and disjoint, and the expected current
  `ailh-orchestration` external set equals the mapping minus the product-runtime
  group, five internal product tool builders, workflow, skills, and excluded
  internal helper groups;
- `src/orchestration/package.lisp`, `src/workflow/package.lisp`, and
  `src/skills/package.lisp` have no duplicate `:export` entries,
  orchestration matches its approved 688-symbol facade, workflow matches its
  approved 635-symbol facade, and skills matches its approved 58-symbol
  facade;
- every approved facade symbol is a member of its group mapping, every group
  budget matches its facade list, and every target package budget matches the
  corresponding facade totals;
- this map remains linked from architecture, contract-inventory, and developer
  documentation and stays consistent with `:ailh-orchestration-conformance`.
