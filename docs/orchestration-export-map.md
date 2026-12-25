# Orchestration Export and Module Map

This document records the current export ownership and package budgets for
`ailh-orchestration`, `ailh-workflow`, `ailh-skills`, and the
`ailh-product-adapter` compatibility facade for the core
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
| `protocol` | `ailh-orchestration` core | `budget.lisp`, `message.lisp`, `handoff.lisp`, `agent-result.lisp`, `result-conflicts.lisp`, `result-aggregation.lisp`, `shared-artifact.lisp`, `blackboard.lisp`, `blackboard-projection.lisp`, `persistence-codecs.lisp`, protocol/shared conditions in `conditions.lisp` |
| `task/registry` | `ailh-orchestration` core | `task.lisp`, `task-projection.lisp`, `task-store.lisp`, `planning.lisp`, `agent-registry.lisp`, task/planning/job/descriptor conditions in `conditions.lisp` |
| `coordination` | `ailh-orchestration` core | `coordinator.lisp`, `scheduler.lisp`, `supervisor.lisp`, `group-member.lisp`, `group.lisp`, `group-registry.lisp`, `group-projection.lisp`, `coordination-strategy.lisp`, `coordination-strategy-selection.lisp`, `coordination-strategy-dispatch.lisp`, `coordination-strategies.lisp`, `coordination-strategies-review.lisp`, `coordination-strategies-blackboard.lisp`, `coordination-strategies-dynamic.lisp`, `coordination-run.lisp`, `selection.lisp`, `budget-feedback.lisp`, coordination/group/selection conditions |
| `workflow` | `ailh-workflow` | `src/workflow/` (`workflow-definition.lisp`, `workflow-run.lisp`, `workflow-version-definition.lisp`, `workflow-version-events.lisp`, `workflow-version-activity.lisp`, `workflow-version-run.lisp`, `persistence-codecs.lisp`, workflow conditions, and support) |
| `skills` | `ailh-skills` | `src/skills/` (`skill.lisp`, `skill-catalog.lisp`, skill conditions, and local support) |
| `subagent` | `ailh-orchestration` | `subagent.lisp`, `subagent-provider.lisp`, `subagent-runtime.lisp`, `subagent-local-provider.lisp`, `subagent-handles.lisp`, subagent conditions |
| `product-adapter` | `ailh-orchestration-runtime` | `src/orchestration-runtime/` (`runtime.lisp`, `projection.lisp`, `planning-tools.lisp`, `subagent-tools.lisp`, `workflow-tools.lisp`, `job-task-tools.lisp`, `tools.lisp`, `support.lisp`, plus internal task/job tool builders); `ailh-product-adapter` is a plugin-free compatibility facade re-exporting the same symbols |

## 2. Package export budgets

<!-- r401-package-budgets:start -->

| Package or module | Current exports | Approved target budget |
| --- | ---: | ---: |
| `ailh-orchestration` | 482 | 482 |
| `ailh-product-adapter` | 38 | 38 |
| `ailh-workflow` | 106 | 106 |
| `ailh-skills` | 58 | 58 |

<!-- r401-package-budgets:end -->

The `ailh-orchestration` budget is the sum of the approved protocol (132),
task/registry (120), coordination (138), and retained subagent (92) facades.
The core-only orchestration facade without subagent is 390 exports. The
`ailh-product-adapter` package owns the 38-symbol product adapter facade; five
model-tool builders are internal to it. The `ailh-workflow` package owns the
106-symbol workflow facade; three internal durable-event/payload helpers remain
internal.

## 3. Export ownership mapping

This mapping is exhaustive and disjoint. The current `ailh-orchestration`
external set is this mapping minus the product-adapter group, the five internal
product tool builders, the workflow group owned by `ailh-workflow`, the skills
group owned by `ailh-skills`, and the two excluded internal helpers
`handoff-request-transition` and `coordination-run-extension-events`; those
482 symbols are checked by the architecture export-budget test.

<!-- r401-mapping:start -->

### protocol

Current unique exports: 133

```text
accept-handoff agent-result agent-result-agent-id agent-result-artifacts
agent-result-completed-p agent-result-confidence agent-result-created-at
agent-result-from-plist agent-result-id agent-result-metadata
agent-result-output agent-result-output-schema agent-result-provenance
agent-result-run-id agent-result-status agent-result-task-id
agent-result-to-plist aggregate-results aggregation-conflict blackboard
blackboard-access-denied blackboard-artifact blackboard-artifact-history
blackboard-artifacts blackboard-default-access-policy blackboard-id
blackboard-metadata blackboard-publish blackboard-snapshot blackboard-update
blackboard-version-conflict budget-child budget-children budget-data
budget-deadline budget-exceeded-p budget-expired-p budget-id budget-limit
budget-parent budget-remaining budget-used cancel-handoff charge-budget
check-budget complete-handoff create-shared-context delegation-context
delegation-context-can-delegate-p delegation-context-chain
delegation-context-child delegation-context-data delegation-context-depth
delegation-context-id delegation-context-parent delegation-context-root-id
delegation-depth-exceeded handoff-artifacts handoff-budget handoff-context
handoff-delegation-context handoff-error handoff-from-agent handoff-history
handoff-id handoff-metadata handoff-request handoff-request-transition
handoff-result handoff-status handoff-task handoff-to-agent
invalid-agent-result invalid-blackboard invalid-delegation-context
invalid-handoff invalid-handoff-transition invalid-orchestration-message
make-agent-result make-blackboard make-delegation-context make-message-router
make-orchestration-budget make-orchestration-message message-router
message-router-history message-router-publish message-router-subscribe
message-router-subscriptions message-router-unsubscribe message-subscription-id
orchestration-budget orchestration-budget-exceeded
orchestration-budget-exceeded-limit orchestration-budget-exceeded-requested
orchestration-budget-exceeded-resource orchestration-budget-exceeded-used
orchestration-error orchestration-message orchestration-message-id
orchestration-message-kind orchestration-message-metadata
orchestration-message-payload orchestration-message-sequence
orchestration-message-timestamp project-blackboards project-handoffs
publish-task-artifact register-orchestration-persistence-codecs reject-handoff
request-handoff resolve-result-conflicts restore-blackboard results-conflict-p
retrieve-task-artifact share-agent-context shared-artifact
shared-artifact-access-policy shared-artifact-content
shared-artifact-created-at shared-artifact-id shared-artifact-metadata
shared-artifact-owner shared-artifact-provenance shared-artifact-schema
shared-artifact-trust-level shared-artifact-updated-at shared-artifact-version
unknown-blackboard-artifact unknown-message-subscription update-shared-context
validate-agent-result validate-agent-results
```

### task/registry

Current unique exports: 125

```text
agent-descriptor agent-descriptor-capabilities agent-descriptor-content-hash
agent-descriptor-data agent-descriptor-description agent-descriptor-from-data
agent-descriptor-id agent-descriptor-metadata agent-descriptor-name
agent-descriptor-registry-ids agent-descriptor-supported-tasks
agent-descriptor-tool-ids agent-descriptor-valid-p agent-descriptor-version
background-job cancel-session-goal complete-session-goal continue-session-goal
discover-agent-descriptors duplicate-agent-descriptor duplicate-job
duplicate-task enter-plan-mode exit-plan-mode find-agent-descriptor
goal-continuation-message invalid-agent-descriptor invalid-job
invalid-planning-state invalid-task invalid-task-transition job-condition
job-emit-output job-failed-p job-id job-kind job-manager job-manager-find
job-manager-jobs job-manager-register job-manager-run-due-jobs
job-manager-run-job job-manager-schedule job-manager-schedules job-output-ring
job-result job-schedule job-schedule-due-at job-schedule-job-id job-status
job-tool-definitions job-tool-handlers list-agent-descriptors
make-agent-descriptor make-agent-descriptor-registry make-job-manager
make-task-result make-task-store make-todo-item
plan-mode-p plan-mode-state planning-tool-definitions planning-tool-handlers
project-tasks project-todos register-agent-descriptor session-goal
set-session-goal task-assigned-agent-id task-blocked-by task-budget
task-created-at task-deadline task-dependency-cycle task-description task-error
task-id task-input task-metadata task-owner task-parent-task-id task-projection
task-record task-record-from-plist task-record-to-plist task-result
task-result-artifacts task-result-content task-result-from-plist
task-result-metadata task-result-of task-result-status task-result-task-id
task-revision task-revision-conflict task-state task-status task-store
task-store-assign task-store-block task-store-cancel task-store-complete
task-store-create task-store-fail task-store-find task-store-pause
task-store-query task-store-queue task-store-requeue task-store-resume
task-store-start task-store-tasks task-store-transition task-store-update
task-store-wait task-terminal-status-p task-title task-tool-definitions
task-write-scopes unknown-agent-descriptor unknown-job unknown-task
unregister-agent-descriptor valid-task-transition-p write-todos
```

### coordination

Current unique exports: 139

```text
+orchestration-scheduler-context-key+
+orchestration-scheduler-service-contract-version+ add-agent-to-group
agent-group agent-group-active-p agent-group-coordinator agent-group-disposed-p
agent-group-id agent-group-member agent-group-member-allowed-capabilities
agent-group-member-communication-policy agent-group-member-from-plist
agent-group-member-ids agent-group-member-metadata agent-group-member-role
agent-group-member-task-assignment-policy agent-group-member-to-plist
agent-group-members agent-group-metadata agent-group-name agent-group-policy
agent-group-registry-groups agent-group-registry-ids agent-group-report
agent-group-revision agent-group-state agent-group-stopped-p
agent-group-strategy agent-group-type agent-selection-denied
agent-selection-denied-agent-id agent-selection-denied-decision
agent-selection-denied-denied-agent-ids agent-selection-denied-reason
agent-selection-denied-task-id aggregate-coordination-results
authorize-agent-selection collect-coordination-results coordinate-agent-group
coordination-budget-feedback
coordination-budget-feedback-record-execution-result
coordination-budget-feedback-snapshot
coordination-budget-feedback-sync-execution-ledger coordination-result-usage
coordination-run-extension-events coordination-strategy
coordination-strategy-kind coordination-strategy-name
coordination-strategy-policy coordinator-cancel coordinator-cancel-task
coordinator-cancellation-token coordinator-dispatch-task coordinator-handoffs
coordinator-record-agent-usage coordinator-report coordinator-run-ready-tasks
coordinator-run-task-graph coordinator-submit-task coordinator-supervisor
coordinator-sync-execution-ledger coordinator-task-store create-agent-group
dispatch-coordination dispose-agent-group drain-agent-group
duplicate-agent-group duplicate-supervisor-child
evaluate-agent-selection-security finalize-coordination find-agent-group
find-agent-group-member initialize-coordination invalid-agent-group
invalid-agent-group-transition invalid-coordination invalid-coordinator
invalid-orchestration-scheduler invalid-supervisor make-agent-group
make-agent-group-member make-agent-group-registry
make-blackboard-coordination-strategy make-coordination-budget-feedback
make-coordination-strategy make-debate-review-coordination-strategy
make-dynamic-coordination-strategy make-hierarchical-coordination-strategy
make-orchestration-coordinator make-orchestration-scheduler
make-orchestration-scheduler-core-plugin make-parallel-coordination-strategy
make-sequential-coordination-strategy make-supervisor
make-supervisor-worker-coordination-strategy orchestration-coordinator
orchestration-scheduler orchestration-scheduler-core-plugin plan-coordination
project-agent-group project-agent-groups project-coordination-run
project-coordination-runs project-supervisor-state project-supervisors
register-agent-group remove-agent-from-group restore-agent-group
restore-coordination-run restore-coordination-runs restore-supervisor
run-coordination-strategy scheduler-history scheduler-plan
scheduler-run-task-graph scheduler-run-wave start-agent-group stop-agent-group
supervisor supervisor-cancel supervisor-cancellation-token supervisor-child
supervisor-child-budget supervisor-child-cancellation-token
supervisor-child-condition-text supervisor-child-depth supervisor-child-id
supervisor-child-parent-id supervisor-child-result supervisor-child-status
supervisor-child-task supervisor-children supervisor-delegate
supervisor-find-child supervisor-id supervisor-run-child
unknown-supervisor-child unregister-agent-group valid-agent-group-transition-p
```

### workflow

Current unique exports: 109

```text
+workflow-registry-context-key+ +workflow-registry-service-contract-version+
duplicate-workflow duplicate-workflow-id duplicate-workflow-step
duplicate-workflow-step-id duplicate-workflow-version invalid-workflow
invalid-workflow-activity invalid-workflow-execution invalid-workflow-step
invalid-workflow-template make-workflow make-workflow-activity
make-workflow-registry make-workflow-registry-core-plugin make-workflow-step
make-workflow-version make-workflow-version-registry project-workflow-run
project-workflow-runs project-workflow-version-run
project-workflow-version-runs render-workflow-prompt resume-workflow
resume-workflow-version run-workflow run-workflow-version workflow
workflow-activity workflow-activity-cycle workflow-activity-result-activity-id
workflow-activity-result-attempts workflow-activity-result-output
workflow-activity-result-status workflow-approval-denied
workflow-approval-denied-reason workflow-cancelled workflow-description
workflow-error workflow-extension-events workflow-find-step workflow-id
workflow-max-turns workflow-metadata workflow-registry
workflow-registry-core-plugin workflow-registry-find workflow-registry-ids
workflow-registry-register workflow-registry-remove workflow-registry-workflows
workflow-run-result workflow-run-result-condition
workflow-run-result-final-output workflow-run-result-run-id
workflow-run-result-step-results workflow-run-result-stop-reason
workflow-run-result-structured-outputs workflow-run-result-workflow-id
workflow-step workflow-step-count workflow-step-description workflow-step-id
workflow-step-max-turns workflow-step-metadata workflow-step-prompt
workflow-step-result workflow-step-result-agent-run-result
workflow-step-result-condition workflow-step-result-index
workflow-step-result-output workflow-step-result-prompt
workflow-step-result-status workflow-step-result-step-id
workflow-step-result-structured-output workflow-step-skill-id workflow-steps
workflow-version workflow-version-activity workflow-version-approval-decision
workflow-version-content-hash workflow-version-data workflow-version-decide
workflow-version-extension-events workflow-version-find
workflow-version-from-data workflow-version-mismatch workflow-version-pin
workflow-version-register workflow-version-registry
workflow-version-registry-ids workflow-version-registry-remove
workflow-version-registry-versions workflow-version-run-result-activity-results
workflow-version-run-result-compensation-results
workflow-version-run-result-definition-hash
workflow-version-run-result-final-output workflow-version-run-result-outputs
workflow-version-run-result-resume-at workflow-version-run-result-stop-reason
workflow-version-run-result-structured-outputs
workflow-version-run-result-version workflow-version-run-result-waiting-for
workflow-version-run-result-waiting-kind
workflow-version-run-result-workflow-id workflow-version-signal
workflow-version-signal-payload workflow-version-valid-p
```

### skills

Current unique exports: 64

```text
+skill-catalog-context-key+ +skill-registry-context-key+ context-skill-catalog
context-skill-registry discover-skill-files duplicate-skill duplicate-skill-id
inject-skill-catalog install-skill-loader install-skill-registry invalid-skill
invalid-skill-descriptor invalid-skill-layer invalid-skill-selection
invalidate-skill-catalog-visibility load-skill-file load-skill-registry
make-skill make-skill-catalog make-skill-layer
make-skill-registry render-skill-catalog render-skill-prompt resolve-skill
select-skill select-skills skill skill-catalog skill-catalog-add-layer
skill-catalog-find skill-catalog-for-scope skill-catalog-ids skill-catalog-injected-p
skill-catalog-layer-of skill-catalog-layers skill-catalog-registry
skill-catalog-reload skill-catalog-remove-layer skill-catalog-revision
skill-catalog-skills skill-description skill-error skill-id skill-instructions
skill-keywords skill-layer skill-layer-directory skill-layer-name
skill-layer-priority skill-load-error skill-loader-tool-definition
skill-metadata skill-name skill-registry skill-registry-attach-scope
skill-registry-find skill-registry-ids skill-registry-missing
skill-registry-register skill-registry-remove skill-registry-scope
skill-registry-skills unknown-skill unknown-skill-id
```

### subagent

Current unique exports: 92

```text
+subagent-manager-context-key+ +subagent-manager-service-contract-version+
duplicate-managed-subagent invalid-subagent invalid-subagent-execution
local-subagent-provider make-isolated-subagent-context make-subagent
make-subagent-manager make-subagent-manager-core-plugin managed-subagent
managed-subagent-agent managed-subagent-depth managed-subagent-forked-from
managed-subagent-forked-p managed-subagent-interrupted-p managed-subagent-name
managed-subagent-parent-name managed-subagent-provider-id
managed-subagent-result managed-subagent-scope managed-subagent-session-handle
managed-subagent-session-id managed-subagent-status managed-subagent-task
run-subagent run-subagent-tasks subagent subagent-budget-exceeded
subagent-budget-exceeded-kind subagent-budget-exceeded-limit
subagent-budget-exceeded-tool-id subagent-budget-exceeded-used subagent-cancel
subagent-capacity-exceeded subagent-depth-exceeded subagent-error subagent-id
subagent-interrupt subagent-lineage subagent-manager
subagent-manager-active-count subagent-manager-backend
subagent-manager-core-plugin subagent-manager-find subagent-manager-fork
subagent-manager-list subagent-manager-max-active-subagents
subagent-manager-max-depth subagent-manager-names subagent-manager-providers
subagent-manager-session-ids subagent-manager-spawn subagent-max-tokens
subagent-max-tool-calls subagent-max-turns subagent-model subagent-provider
subagent-provider-id subagent-provider-ids subagent-provider-open-session
subagent-provider-registry subagent-provider-run subagent-retry-policy
subagent-run-result subagent-run-result-agent
subagent-run-result-agent-run-result subagent-run-result-budget-exceeded-p
subagent-run-result-condition subagent-run-result-context
subagent-run-result-depth subagent-run-result-forked-p subagent-run-result-name
subagent-run-result-output subagent-run-result-session-id
subagent-run-result-status subagent-run-result-stop-reason
subagent-run-result-subagent-id subagent-run-result-task
subagent-run-result-tool-call-count subagent-run-result-turns subagent-scope
subagent-send-message subagent-status subagent-system-prompt
subagent-temperature subagent-timeout subagent-tool-executor
subagent-tool-registry subagent-wait unknown-managed-subagent
unknown-subagent-provider
```

### product-adapter

Current unique exports: 38

```text
+orchestration-runtime-context-key+
+orchestration-runtime-service-contract-version+ context-orchestration-runtime
install-orchestration-runtime load-workflow-file load-workflow-registry
make-orchestration-runtime make-orchestration-runtime-core-plugin
orchestration-cancel-subagent orchestration-inject-skill-catalog
orchestration-interrupt-subagent orchestration-register-job
orchestration-register-tools orchestration-register-workflow
orchestration-reload-skill-catalog orchestration-run-due-jobs
orchestration-runtime orchestration-runtime-core-plugin
orchestration-runtime-report orchestration-runtime-skill-catalog
orchestration-runtime-subagent-list orchestration-runtime-subagent-manager
orchestration-runtime-tool-executor orchestration-runtime-tool-registry
orchestration-runtime-workflow-agent-factory
orchestration-runtime-workflow-registry orchestration-session-job-manager
orchestration-session-state-for orchestration-skill-text
orchestration-tool-definitions orchestration-tool-id-p orchestration-tool-ids
orchestration-workflow-result-summary project-jobs project-orchestration-state
project-subagents resume-orchestration-workflow run-orchestration-workflow
```

<!-- r401-mapping:end -->

## 4. Approved facade and export budgets

The facade inclusion rule is: keep public record types and their constructors,
primary operations, registry/provider extension protocols, durable
projection/restore/serialization entry points, and structured condition
classes/readers; exclude implementation transition helpers, model tool wiring
owned by the product adapter, and internal diagnostic/payload helpers.

The architecture export-budget check parses these lists and budgets, verifies
they are subsets of the mapping, and fails on drift.

Excluded from the target facade (16 symbols, retained as internal or owned by
the corresponding module):

- `protocol`: `handoff-request-transition` — internal transition helper;
  callers use `accept-handoff`, `complete-handoff`, `reject-handoff`, and
  `cancel-handoff`.
- `task/registry`: `task-tool-definitions`,
  `planning-tool-definitions`, `planning-tool-handlers`,
  `job-tool-definitions`, `job-tool-handlers` — model-facing tool wiring owned
  by the product adapter and internal there; core task, planning, and job store
  operations remain public.
- `coordination`: `coordination-run-extension-events` — projection/diagnostic
  event-log helper used only by module projections and tests.
- `workflow`: `workflow-extension-events`,
  `workflow-version-extension-events`, `workflow-version-signal-payload` —
  internal durable-event/payload helpers; public projections, decisions,
  resume, and workflow types remain in the facade.
- `skills`: `+skill-registry-context-key+`, `skill-catalog-add-layer`,
  `skill-catalog-remove-layer`, `skill-catalog-layer-of`,
  `skill-catalog-injected-p`, `invalidate-skill-catalog-visibility` —
  internal context key and catalog-mutation/introspection helpers; public
  context helpers, `skill-catalog-reload`, and `inject-skill-catalog` remain.

<!-- r401-facade:start -->

### protocol

Target facade budget: 132

```text
accept-handoff agent-result agent-result-agent-id agent-result-artifacts
agent-result-completed-p agent-result-confidence agent-result-created-at
agent-result-from-plist agent-result-id agent-result-metadata
agent-result-output agent-result-output-schema agent-result-provenance
agent-result-run-id agent-result-status agent-result-task-id
agent-result-to-plist aggregate-results aggregation-conflict blackboard
blackboard-access-denied blackboard-artifact blackboard-artifact-history
blackboard-artifacts blackboard-default-access-policy blackboard-id
blackboard-metadata blackboard-publish blackboard-snapshot blackboard-update
blackboard-version-conflict budget-child budget-children budget-data
budget-deadline budget-exceeded-p budget-expired-p budget-id budget-limit
budget-parent budget-remaining budget-used cancel-handoff charge-budget
check-budget complete-handoff create-shared-context delegation-context
delegation-context-can-delegate-p delegation-context-chain
delegation-context-child delegation-context-data delegation-context-depth
delegation-context-id delegation-context-parent delegation-context-root-id
delegation-depth-exceeded handoff-artifacts handoff-budget handoff-context
handoff-delegation-context handoff-error handoff-from-agent handoff-history
handoff-id handoff-metadata handoff-request handoff-result handoff-status
handoff-task handoff-to-agent invalid-agent-result invalid-blackboard
invalid-delegation-context invalid-handoff invalid-handoff-transition
invalid-orchestration-message make-agent-result make-blackboard
make-delegation-context make-message-router make-orchestration-budget
make-orchestration-message message-router message-router-history
message-router-publish message-router-subscribe message-router-subscriptions
message-router-unsubscribe message-subscription-id orchestration-budget
orchestration-budget-exceeded orchestration-budget-exceeded-limit
orchestration-budget-exceeded-requested orchestration-budget-exceeded-resource
orchestration-budget-exceeded-used orchestration-error orchestration-message
orchestration-message-id orchestration-message-kind
orchestration-message-metadata orchestration-message-payload
orchestration-message-sequence orchestration-message-timestamp
project-blackboards project-handoffs publish-task-artifact
register-orchestration-persistence-codecs reject-handoff request-handoff
resolve-result-conflicts restore-blackboard results-conflict-p
retrieve-task-artifact share-agent-context shared-artifact
shared-artifact-access-policy shared-artifact-content
shared-artifact-created-at shared-artifact-id shared-artifact-metadata
shared-artifact-owner shared-artifact-provenance shared-artifact-schema
shared-artifact-trust-level shared-artifact-updated-at shared-artifact-version
unknown-blackboard-artifact unknown-message-subscription update-shared-context
validate-agent-result validate-agent-results
```

### task/registry

Target facade budget: 120

```text
agent-descriptor agent-descriptor-capabilities agent-descriptor-content-hash
agent-descriptor-data agent-descriptor-description agent-descriptor-from-data
agent-descriptor-id agent-descriptor-metadata agent-descriptor-name
agent-descriptor-registry-ids agent-descriptor-supported-tasks
agent-descriptor-tool-ids agent-descriptor-valid-p agent-descriptor-version
background-job cancel-session-goal complete-session-goal continue-session-goal
discover-agent-descriptors duplicate-agent-descriptor duplicate-job
duplicate-task enter-plan-mode exit-plan-mode find-agent-descriptor
goal-continuation-message invalid-agent-descriptor invalid-job
invalid-planning-state invalid-task invalid-task-transition job-condition
job-emit-output job-failed-p job-id job-kind job-manager job-manager-find
job-manager-jobs job-manager-register job-manager-run-due-jobs
job-manager-run-job job-manager-schedule job-manager-schedules job-output-ring
job-result job-schedule job-schedule-due-at job-schedule-job-id job-status
list-agent-descriptors make-agent-descriptor make-agent-descriptor-registry
make-job-manager make-task-result make-task-store make-todo-item plan-mode-p
plan-mode-state project-tasks project-todos register-agent-descriptor
session-goal set-session-goal task-assigned-agent-id task-blocked-by
task-budget task-created-at task-deadline task-dependency-cycle
task-description task-error task-id task-input task-metadata task-owner
task-parent-task-id task-projection task-record task-record-from-plist
task-record-to-plist task-result task-result-artifacts task-result-content
task-result-from-plist task-result-metadata task-result-of task-result-status
task-result-task-id task-revision task-revision-conflict task-state task-status
task-store task-store-assign task-store-block task-store-cancel
task-store-complete task-store-create task-store-fail task-store-find
task-store-pause task-store-query task-store-queue task-store-requeue
task-store-resume task-store-start task-store-tasks task-store-transition
task-store-update task-store-wait task-terminal-status-p task-title
task-write-scopes unknown-agent-descriptor unknown-job unknown-task
unregister-agent-descriptor valid-task-transition-p write-todos
```

### coordination

Target facade budget: 138

```text
+orchestration-scheduler-context-key+
+orchestration-scheduler-service-contract-version+ add-agent-to-group
agent-group agent-group-active-p agent-group-coordinator agent-group-disposed-p
agent-group-id agent-group-member agent-group-member-allowed-capabilities
agent-group-member-communication-policy agent-group-member-from-plist
agent-group-member-ids agent-group-member-metadata agent-group-member-role
agent-group-member-task-assignment-policy agent-group-member-to-plist
agent-group-members agent-group-metadata agent-group-name agent-group-policy
agent-group-registry-groups agent-group-registry-ids agent-group-report
agent-group-revision agent-group-state agent-group-stopped-p
agent-group-strategy agent-group-type agent-selection-denied
agent-selection-denied-agent-id agent-selection-denied-decision
agent-selection-denied-denied-agent-ids agent-selection-denied-reason
agent-selection-denied-task-id aggregate-coordination-results
authorize-agent-selection collect-coordination-results coordinate-agent-group
coordination-budget-feedback
coordination-budget-feedback-record-execution-result
coordination-budget-feedback-snapshot
coordination-budget-feedback-sync-execution-ledger coordination-result-usage
coordination-strategy coordination-strategy-kind coordination-strategy-name
coordination-strategy-policy coordinator-cancel coordinator-cancel-task
coordinator-cancellation-token coordinator-dispatch-task coordinator-handoffs
coordinator-record-agent-usage coordinator-report coordinator-run-ready-tasks
coordinator-run-task-graph coordinator-submit-task coordinator-supervisor
coordinator-sync-execution-ledger coordinator-task-store create-agent-group
dispatch-coordination dispose-agent-group drain-agent-group
duplicate-agent-group duplicate-supervisor-child
evaluate-agent-selection-security finalize-coordination find-agent-group
find-agent-group-member initialize-coordination invalid-agent-group
invalid-agent-group-transition invalid-coordination invalid-coordinator
invalid-orchestration-scheduler invalid-supervisor make-agent-group
make-agent-group-member make-agent-group-registry
make-blackboard-coordination-strategy make-coordination-budget-feedback
make-coordination-strategy make-debate-review-coordination-strategy
make-dynamic-coordination-strategy make-hierarchical-coordination-strategy
make-orchestration-coordinator make-orchestration-scheduler
make-orchestration-scheduler-core-plugin make-parallel-coordination-strategy
make-sequential-coordination-strategy make-supervisor
make-supervisor-worker-coordination-strategy orchestration-coordinator
orchestration-scheduler orchestration-scheduler-core-plugin plan-coordination
project-agent-group project-agent-groups project-coordination-run
project-coordination-runs project-supervisor-state project-supervisors
register-agent-group remove-agent-from-group restore-agent-group
restore-coordination-run restore-coordination-runs restore-supervisor
run-coordination-strategy scheduler-history scheduler-plan
scheduler-run-task-graph scheduler-run-wave start-agent-group stop-agent-group
supervisor supervisor-cancel supervisor-cancellation-token supervisor-child
supervisor-child-budget supervisor-child-cancellation-token
supervisor-child-condition-text supervisor-child-depth supervisor-child-id
supervisor-child-parent-id supervisor-child-result supervisor-child-status
supervisor-child-task supervisor-children supervisor-delegate
supervisor-find-child supervisor-id supervisor-run-child
unknown-supervisor-child unregister-agent-group valid-agent-group-transition-p
```

### workflow

Target facade budget: 106

```text
+workflow-registry-context-key+ +workflow-registry-service-contract-version+
duplicate-workflow duplicate-workflow-id duplicate-workflow-step
duplicate-workflow-step-id duplicate-workflow-version invalid-workflow
invalid-workflow-activity invalid-workflow-execution invalid-workflow-step
invalid-workflow-template make-workflow make-workflow-activity
make-workflow-registry make-workflow-registry-core-plugin make-workflow-step
make-workflow-version make-workflow-version-registry project-workflow-run
project-workflow-runs project-workflow-version-run
project-workflow-version-runs render-workflow-prompt resume-workflow
resume-workflow-version run-workflow run-workflow-version workflow
workflow-activity workflow-activity-cycle workflow-activity-result-activity-id
workflow-activity-result-attempts workflow-activity-result-output
workflow-activity-result-status workflow-approval-denied
workflow-approval-denied-reason workflow-cancelled workflow-description
workflow-error workflow-find-step workflow-id workflow-max-turns
workflow-metadata workflow-registry workflow-registry-core-plugin
workflow-registry-find workflow-registry-ids workflow-registry-register
workflow-registry-remove workflow-registry-workflows workflow-run-result
workflow-run-result-condition workflow-run-result-final-output
workflow-run-result-run-id workflow-run-result-step-results
workflow-run-result-stop-reason workflow-run-result-structured-outputs
workflow-run-result-workflow-id workflow-step workflow-step-count
workflow-step-description workflow-step-id workflow-step-max-turns
workflow-step-metadata workflow-step-prompt workflow-step-result
workflow-step-result-agent-run-result workflow-step-result-condition
workflow-step-result-index workflow-step-result-output
workflow-step-result-prompt workflow-step-result-status
workflow-step-result-step-id workflow-step-result-structured-output
workflow-step-skill-id workflow-steps workflow-version
workflow-version-activity workflow-version-approval-decision
workflow-version-content-hash workflow-version-data workflow-version-decide
workflow-version-find workflow-version-from-data workflow-version-mismatch
workflow-version-pin workflow-version-register workflow-version-registry
workflow-version-registry-ids workflow-version-registry-remove
workflow-version-registry-versions workflow-version-run-result-activity-results
workflow-version-run-result-compensation-results
workflow-version-run-result-definition-hash
workflow-version-run-result-final-output workflow-version-run-result-outputs
workflow-version-run-result-resume-at workflow-version-run-result-stop-reason
workflow-version-run-result-structured-outputs
workflow-version-run-result-version workflow-version-run-result-waiting-for
workflow-version-run-result-waiting-kind
workflow-version-run-result-workflow-id workflow-version-signal
workflow-version-valid-p
```

### skills

Target facade budget: 58

```text
+skill-catalog-context-key+ context-skill-catalog context-skill-registry
discover-skill-files duplicate-skill duplicate-skill-id inject-skill-catalog
install-skill-loader install-skill-registry invalid-skill
invalid-skill-descriptor invalid-skill-layer invalid-skill-selection
load-skill-file load-skill-registry make-skill make-skill-catalog
make-skill-layer make-skill-registry
render-skill-catalog render-skill-prompt resolve-skill select-skill
select-skills skill skill-catalog skill-catalog-find skill-catalog-for-scope
skill-catalog-ids skill-catalog-layers skill-catalog-registry skill-catalog-reload
skill-catalog-revision skill-catalog-skills skill-description skill-error
skill-id skill-instructions skill-keywords skill-layer skill-layer-directory
skill-layer-name skill-layer-priority skill-load-error
skill-loader-tool-definition skill-metadata skill-name skill-registry
skill-registry-attach-scope skill-registry-find skill-registry-ids
skill-registry-missing skill-registry-register skill-registry-remove
skill-registry-scope skill-registry-skills unknown-skill unknown-skill-id
```

### subagent

Target facade budget: 92

```text
+subagent-manager-context-key+ +subagent-manager-service-contract-version+
duplicate-managed-subagent invalid-subagent invalid-subagent-execution
local-subagent-provider make-isolated-subagent-context make-subagent
make-subagent-manager make-subagent-manager-core-plugin managed-subagent
managed-subagent-agent managed-subagent-depth managed-subagent-forked-from
managed-subagent-forked-p managed-subagent-interrupted-p managed-subagent-name
managed-subagent-parent-name managed-subagent-provider-id
managed-subagent-result managed-subagent-scope managed-subagent-session-handle
managed-subagent-session-id managed-subagent-status managed-subagent-task
run-subagent run-subagent-tasks subagent subagent-budget-exceeded
subagent-budget-exceeded-kind subagent-budget-exceeded-limit
subagent-budget-exceeded-tool-id subagent-budget-exceeded-used subagent-cancel
subagent-capacity-exceeded subagent-depth-exceeded subagent-error subagent-id
subagent-interrupt subagent-lineage subagent-manager
subagent-manager-active-count subagent-manager-backend
subagent-manager-core-plugin subagent-manager-find subagent-manager-fork
subagent-manager-list subagent-manager-max-active-subagents
subagent-manager-max-depth subagent-manager-names subagent-manager-providers
subagent-manager-session-ids subagent-manager-spawn subagent-max-tokens
subagent-max-tool-calls subagent-max-turns subagent-model subagent-provider
subagent-provider-id subagent-provider-ids subagent-provider-open-session
subagent-provider-registry subagent-provider-run subagent-retry-policy
subagent-run-result subagent-run-result-agent
subagent-run-result-agent-run-result subagent-run-result-budget-exceeded-p
subagent-run-result-condition subagent-run-result-context
subagent-run-result-depth subagent-run-result-forked-p subagent-run-result-name
subagent-run-result-output subagent-run-result-session-id
subagent-run-result-status subagent-run-result-stop-reason
subagent-run-result-subagent-id subagent-run-result-task
subagent-run-result-tool-call-count subagent-run-result-turns subagent-scope
subagent-send-message subagent-status subagent-system-prompt
subagent-temperature subagent-timeout subagent-tool-executor
subagent-tool-registry subagent-wait unknown-managed-subagent
unknown-subagent-provider
```

### product-adapter

Target facade budget: 38

```text
+orchestration-runtime-context-key+
+orchestration-runtime-service-contract-version+ context-orchestration-runtime
install-orchestration-runtime load-workflow-file load-workflow-registry
make-orchestration-runtime make-orchestration-runtime-core-plugin
orchestration-cancel-subagent orchestration-inject-skill-catalog
orchestration-interrupt-subagent orchestration-register-job
orchestration-register-tools orchestration-register-workflow
orchestration-reload-skill-catalog orchestration-run-due-jobs
orchestration-runtime orchestration-runtime-core-plugin
orchestration-runtime-report orchestration-runtime-skill-catalog
orchestration-runtime-subagent-list orchestration-runtime-subagent-manager
orchestration-runtime-tool-executor orchestration-runtime-tool-registry
orchestration-runtime-workflow-agent-factory
orchestration-runtime-workflow-registry orchestration-session-job-manager
orchestration-session-state-for orchestration-skill-text
orchestration-tool-definitions orchestration-tool-id-p orchestration-tool-ids
orchestration-workflow-result-summary project-jobs project-orchestration-state
project-subagents resume-orchestration-workflow run-orchestration-workflow
```

<!-- r401-facade:end -->

## 5. Module boundaries and conformance

- `ailh-orchestration` owns protocol, task/registry, coordination, and
  subagent modules. It does not import workflow, skills, product-adapter,
  runtime, or control internals.
- `ailh-workflow` depends on capability protocols and public contracts,
  including kernel/foundation/llm/tools/agent/session/security/llm, and
  `ailh-skills`; it imports no orchestration internals and no control layer.
- `ailh-skills` depends on kernel/foundation/llm/tools/agent/session protocols
  only and has no control/runtime/orchestration dependency. Workflow imports
  the skill facade for step/activity skill resolution; product-adapter and
  runtime import the skill facade for catalog/tool wiring.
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
  `ailh-orchestration` external set equals the mapping minus the product
  adapter, five internal product tool builders, workflow, skills, and excluded
  internal helper groups;
- `src/orchestration/package.lisp`, `src/workflow/package.lisp`, and
  `src/skills/package.lisp` have no duplicate `:export` entries,
  orchestration matches its approved 482-symbol facade, workflow matches its
  approved 106-symbol facade, and skills matches its approved 59-symbol
  facade;
- `ailh-product-adapter` exports exactly its approved 38-symbol compatibility facade
  (re-exporting `ailh-orchestration-runtime`);
- every approved facade symbol is a member of its group mapping, every group
  budget matches its facade list, and every target package budget matches the
  corresponding facade totals;
- this map remains linked from architecture, contract-inventory, and developer
  documentation and stays consistent with `:ailh-orchestration-conformance`.
