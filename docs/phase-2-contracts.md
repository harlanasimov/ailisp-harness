# Phase 2 Contract Design (R6)

| Field | Value |
| --- | --- |
| Work package | R6 — Phase 2 contract design |
| Status | Accepted design contract |
| Scope | RFC-0006, RFC-0007, RFC-0009, RFC-0010, RFC-0012, RFC-0015, RFC-0021, RFC-0022, RFC-0028, RFC-0030 |
| Normative kernel/runtime contracts | RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0008 |
| Implementation status | Design frozen; M37 implements RFC-0007/0009/0010 (Run Manager, Agent Runtime/Context, Session/Workspace/Task/Artifact); M38A implements RFC-0015 persistence substrate (Refactored); M38 implements RFC-0023 identity/trust substrate (Refactored for the 0.6.0 identity/trust scope; governance remains RFC-0024); post-0.6.0 packages implement RFC-0011/0012/0013/0014/0021/0022 at Refactored status; remaining Phase 2 implementation is tracked by roadmap milestones M37–M48 |

## 1. Purpose and Contract Rules

This document freezes the Phase 2 service, event, effect, domain, and module
ownership contracts on top of the implemented kernel/runtime contracts
(R1–R5). It is a greenfield contract: Phase 2 implementations must satisfy
these interfaces directly and must not preserve legacy Run, domain, gateway,
execution, persistence, workflow, tool, or skill compatibility surfaces.

RFC-0003 is the sole plugin lifecycle semantics owner; RFC-0008 owns plugin
packaging, manifest v2, and Plugin Manager implementation. RFC-0023 owns
identity/authorization/auth-capability/Trust/Tenant and the Security Manager;
RFC-0007 owns Run/Step lifecycle, RFC-0009 owns immutable Agent
Definitions/Registry and Context, and RFC-0010 owns Session/Workspace/Task/
Artifact. The frozen Kernel/Plugin/Service/Event/Composition baseline and
Kernel change gate are recorded in ADR D51; cross-RFC ownership, dependency
order, and terminology normalization are recorded in ADR D52.

Every Phase 2 capability follows these rules:

1. **Service contract ownership:** a protocol package owns the versioned
   contract (classes, conditions, generic functions, service ID, event
   descriptors). A core or extension plugin provides the implementation through
   the kernel service registry. Consumers resolve only `Available` services from
   their Context/Scope registry and never construct concrete providers.
2. **Explicit plugin lifecycle:** every registry, handler, listener, repository
   binding, and provider contribution is owned by a plugin Scope and released
   deterministically on deactivation, replacement, or shutdown.
3. **Controlled external effects:** model calls, tool invocations, external
   execution, filesystem/process/network access, artifact/checkpoint storage
   writes, recovery restoration, and workflow activity dispatch go through the
   kernel Effect Pipeline. Constructing an Effect never executes it; execution
   requires a registered `effect-handler`, deadline/cancellation checks,
   authorization/policy checks, and bounded result/error reporting.
4. **Durable vs. in-memory events:** kernel event dispatch is process-local,
   best-effort, non-durable, unordered across publishers, and may duplicate.
   Durable domain events are appended to the persistence event store through the
   transactional outbox; the outbox publisher may then dispatch a kernel event.
   No capability treats kernel event delivery as durable persistence.
5. **Structured Context, Scope, and cancellation:** every Run, Task execution,
   Workflow activity, Execution session, and Recovery operation has a dedicated
   Scope, a Context carrying runtime/execution/correlation metadata, and a
   cancellation token inherited from its parent. Finalization/cleanup is
   idempotent and reverse-ordered.
6. **Fail closed and no policy bypass:** missing services, incompatible
   contracts, unknown schema keys, unavailable isolation levels, expired
   leases, invalid state transitions, and uncertain external outcomes fail
   closed with structured conditions. Authorization and governance are never
   replaced by service discovery, plugin registration, or Lisp package
   boundaries.
7. **Stable identities:** persistent/domain identities and cross-entity links
   use opaque stable identifiers (UUIDv7 for business entities; content hashes
   for immutable content). Lisp object identity is never a persistent or
   cross-process identity.

### 1.1 Service contract catalog (Phase 2)

| Domain | Service ID | Version | Owner protocol system | Provider plugin | Notes |
| --- | --- | --- | --- | --- | --- |
| Run lifecycle | `:run-manager` | `1.0` | `ailh-agent-protocol` | `:core/run-manager` | Replaces the retired `:agent-manager` Run state ownership |
| Agent definitions | `:agent-registry` | `1.0` | `ailh-agent-protocol` | `:core/agent-registry` | Agent definitions and lookup only |
| Agent loop | `:agent-loop` | `1.0` | `ailh-agent-protocol` | `:core/agent-loop` | Replaceable execution strategy |
| Context control | `:context-controller` | `1.0` | `ailh-agent-protocol` | `:core/context` | Context assembly/recovery bridge |
| Prompt/context | `:prompt-registry`, `:context-budgets`, `:context-compaction`, `:context-spill` | `1.0` | `ailh-context` | `:core/prompt-registry`, `:core/context-budgets`, `:core/context-compaction` | Prompt sections, budgets, compaction, spill |
| Model gateway | `:model-gateway`, `:provider-registry` | `1.0` | `ailh-llm` | `:core/model-gateway`, `:core/credential-provider` | Provider-neutral gateway and provider registration |
| Session | `:session-service`, `:session-persistence` | `1.0` | `ailh-session` | `:core/session` | Session aggregate and durable session store |
| Workspace | `:workspace-service` | `1.0` | `ailh-workspace` | `:core/workspace` | Workspace identity, lifecycle, ownership, resource references |
| Task | `:task-service` | `1.0` | `ailh-task` | `:core/task` | Task identity, dependencies, state, completion criteria |
| Artifact | `:artifact-service` | `1.0` | `ailh-content` | `:core/content-store`, `:core/attachment-store` | Artifact metadata/versions/provenance over content store |
| Execution | `:execution-service`, `:execution-backend-registry` | `1.0` | `ailh-execution-core` | `:core/execution-service` | Unified external execution gateway |
| Isolation | `:isolation-provider-registry` | `1.0` | `ailh-isolation` | `:core/isolation` | Isolation levels 0–4 and OS enforcement providers |
| Persistence | `:persistence-service`, `:event-store`, `:checkpoint-store`, `:definition-snapshot-store` | `1.0` | `ailh-persistence` | `:core/persistence` | Durable storage, event log, outbox, leases |
| Recovery/undo | `:checkpoint-service`, `:recovery-service`, `:undo-service` | `1.0` | `ailh-recovery` | `:core/recovery` | Checkpoint policy, recovery plans, undo/compensation |
| Workflow | `:workflow-service`, `:workflow-registry` | `1.0` | `ailh-workflow` | `:core/workflow` | Durable workflow instance/step/activity engine |
| Tools | `:tool-registry`, `:tool-provider-registry`, `:tool-executor` | `1.0` | `ailh-tools` | `:core/tool-registry`, `:core/tool-executor` | Definitions, provider bindings, guarded execution |
| Skills | `:skill-registry`, `:skill-catalog` | `1.0` | `ailh-skills` | `:core/skills` | Skill definitions, catalogs, selection |

The legacy `:agent-manager` contract was removed in M37A; Run lifecycle
belongs exclusively to `:run-manager`, while definition registration belongs to
`:agent-registry` and execution strategy belongs to `:agent-loop`.

### 1.2 Effect type reservations

Phase 2 reserves the following effect types. Every type has a registered handler
and a contract-specific payload; unknown types fail closed.

| Effect type | Handler owner | Payload summary |
| --- | --- | --- |
| `:model/complete`, `:model/stream-open` | `:core/model-gateway` | Provider-neutral `model-request`, Context, deadline, budget |
| `:tool/execute` | `:core/tool-executor` | Tool call, arguments, execution context, approval policy |
| `:execution/submit` | `:core/execution-service` | `execution-request`, profile, capability token, idempotency key |
| `:workspace/read`, `:workspace/write`, `:workspace/list` | Workspace provider/effect handler | Workspace ID, resource reference, bounded operation |
| `:artifact/put`, `:artifact/version` | `:core/content-store` | Artifact metadata, content reference/hash, provenance |
| `:checkpoint/create`, `:checkpoint/restore` | `:core/recovery` | Execution owner, checkpoint snapshot reference, integrity metadata |
| `:recovery/restore`, `:undo/execute` | `:core/recovery` | Recovery/undo plan/operation, authorization context |
| `:workflow/activity-dispatch` | Workflow activity handler | Activity type, input references, idempotency key |
| `:event/publish-durable` | Persistence outbox handler | Aggregate, durable event, transaction context |

## 2. RFC-0007 — Run Manager, State Machine, Events, and API

### 2.1 Module ownership and dependency direction

- `ailh-agent-protocol` (L2 protocol) owns Run value objects, state predicates,
  transition validation, Run Manager/Agent Loop/Context Controller generic
  protocols, conditions, and event descriptor registration.
- `ailh-agent-runtime` (L2 capability; merged from baseline `ailh-agent` and
  `ailh-agent-lifecycle` in M37A) owns the default Run Manager, default Agent
  Loop, Run/Step execution, limits, and core plugins `:core/run-manager`,
  `:core/agent-registry`, `:core/agent-loop`.
- `ailh-agent-runtime` consumes `:model-gateway`, `:context-controller`,
  `:tool-executor`, `:security-manager`, `:persistence-service`, and
  `:event-store` through service handles. It must not depend on concrete
  provider/integration modules or mutate Kernel registries directly.
- `ailh-agent-codec` owns Run/session event and result serialization codecs.
- `ailh-context`/`ailh-context-bridge` own context assembly and controller
  implementations; the Run Manager stores only the Context reference and
  execution metadata, never arbitrary context-key state.

The baseline `agent-run-state` struct and legacy Run state were replaced,
not adapted, and their registry/manager implementations were removed in
M37A. Phase 2 Run identity, state, limits, events, and results are defined by
the contracts below.

### 2.2 Run object model

```lisp
(defclass run-limits ()
  ((max-turns            :initarg :max-turns :reader run-limits-max-turns)
   (max-steps            :initarg :max-steps :reader run-limits-max-steps)
   (max-model-invocations :initarg :max-model-invocations
                          :reader run-limits-max-model-invocations)
   (max-tool-invocations :initarg :max-tool-invocations
                         :reader run-limits-max-tool-invocations)
   (max-tokens           :initarg :max-tokens :reader run-limits-max-tokens)
   (max-cost             :initarg :max-cost :reader run-limits-max-cost)
   (deadline             :initarg :deadline :initform nil
                          :reader run-limits-deadline)
   (max-output-bytes     :initarg :max-output-bytes
                         :reader run-limits-max-output-bytes)
   (max-children         :initarg :max-children :reader run-limits-max-children)))

(defclass run-request ()
  ((agent-id        :initarg :agent-id :reader run-request-agent-id)
   (agent-version   :initarg :agent-version :initform nil
                    :reader run-request-agent-version)
   (session-id      :initarg :session-id :initform nil
                    :reader run-request-session-id)
   (task-id         :initarg :task-id :initform nil
                    :reader run-request-task-id)
   (workspace-id    :initarg :workspace-id :initform nil
                    :reader run-request-workspace-id)
   (parent-run-id   :initarg :parent-run-id :initform nil
                    :reader run-request-parent-run-id)
   (input           :initarg :input :reader run-request-input)
   (limits          :initarg :limits :initform nil
                    :reader run-request-limits)
   (metadata        :initarg :metadata :initform nil
                    :reader run-request-metadata)
   (correlation-id  :initarg :correlation-id :initform nil
                    :reader run-request-correlation-id)))

(defclass agent-run ()
  ((run-id          :initarg :run-id :reader run-id)
   (agent-id        :initarg :agent-id :reader run-agent-id)
   (state           :initarg :state :initform :created :reader run-state)
   (state-history   :initarg :state-history :initform '(:created)
                    :reader run-state-history)
   (context-id      :initarg :context-id :reader run-context-id)
   (scope-id        :initarg :scope-id :reader run-scope-id)
   (cancellation-token :initarg :cancellation-token
                       :reader run-cancellation-token)
   (limits          :initarg :limits :reader run-limits)
   (counters        :initarg :counters :initform nil :reader run-counters)
   (current-step    :initarg :current-step :initform nil
                    :reader run-current-step)
   (wait-reason     :initarg :wait-reason :initform nil
                    :reader run-wait-reason)
   (result          :initarg :result :initform nil :reader run-result)
   (terminal-reason :initarg :terminal-reason :initform nil
                    :reader run-terminal-reason)
   (started-at      :initarg :started-at :initform nil
                    :reader run-started-at)
   (ended-at        :initarg :ended-at :initform nil :reader run-ended-at)
   (version         :initarg :version :initform 1 :reader run-version)
   (metadata        :initarg :metadata :initform nil :reader run-metadata)))

(defclass run-step ()
  ((step-id         :initarg :step-id :reader run-step-id)
   (run-id          :initarg :run-id :reader run-step-run-id)
   (sequence        :initarg :sequence :reader run-step-sequence)
   (kind            :initarg :kind :reader run-step-kind) ; :model :tool :control
   (state           :initarg :state :initform :pending :reader run-step-state)
   (request-ref     :initarg :request-ref :initform nil
                    :reader run-step-request-ref)
   (result-ref      :initarg :result-ref :initform nil
                    :reader run-step-result-ref)
   (started-at      :initarg :started-at :initform nil
                    :reader run-step-started-at)
   (ended-at        :initarg :ended-at :initform nil
                    :reader run-step-ended-at)))

(defclass run-result ()
  ((run-id          :initarg :run-id :reader run-result-run-id)
   (outcome         :initarg :outcome :reader run-result-outcome)
   (final-message   :initarg :final-message :initform nil
                    :reader run-result-final-message)
   (output          :initarg :output :initform nil :reader run-result-output)
   (artifact-refs   :initarg :artifact-refs :initform nil
                    :reader run-result-artifact-refs)
   (usage           :initarg :usage :initform nil :reader run-result-usage)
   (error           :initarg :error :initform nil :reader run-result-error)
   (started-at      :initarg :started-at :initform nil
                    :reader run-result-started-at)
   (ended-at        :initarg :ended-at :initform nil
                    :reader run-result-ended-at)
   (metadata        :initarg :metadata :initform nil
                    :reader run-result-metadata)))
```

`run-result-outcome` is one of `:completed`, `:failed`, `:cancelled`,
`:timed-out`. `run-counters` records turns, steps, model/tool invocations,
tokens, cost, output bytes, and child count. Policy limits that are more
restrictive than Agent/Profile limits win; every limit violation signals
`run-limit-exceeded` and finalizes with `:failed` (`:limit-exceeded`), except a
deadline expiry which finalizes with `:timed-out`.

### 2.3 Run state machine

Canonical states:

```text
:created -> :queued -> :starting -> :running
                                      |
                                      +-> :waiting -> :running
                                      |
                                      +-> :finalizing -> :completed
                                                        :failed
                                                        :cancelled
                                                        :timed-out
```

Allowed transitions:

| From | Allowed targets |
| --- | --- |
| `:created` | `:queued`, `:cancelled` |
| `:queued` | `:starting`, `:cancelled` |
| `:starting` | `:running`, `:failed`, `:cancelled`, `:timed-out` |
| `:running` | `:waiting`, `:finalizing`, `:failed`, `:cancelled`, `:timed-out` |
| `:waiting` | `:running`, `:finalizing`, `:failed`, `:cancelled`, `:timed-out` |
| `:finalizing` | `:completed`, `:failed`, `:cancelled`, `:timed-out` |
| terminal | none |

Terminal states are `:completed`, `:failed`, `:cancelled`, and `:timed-out`.
Terminal Runs are immutable; a new execution always creates a new Run.

- **Suspend/Resume:** `suspend-run` transitions `:running` to `:waiting` with
  `run-wait-reason :operator-suspended`; `resume-run` returns `:waiting` to
  `:running`. Wait reasons also include `:approval`, `:external-signal`,
  `:timer`, `:backpressure`, and `:dependent-run`.
- **Cancellation:** `cancel-run` is idempotent. It sets the Run cancellation
  token, propagates cancellation to child Runs/Fibers/Scopes, records a
  cancellation request, and moves active Runs to `:finalizing` (or directly to
  `:cancelled` from `:created`/`:queued`). The terminal outcome must be
  `:cancelled`.
- **Timeout:** deadline expiry cancels remaining work and finalizes with
  `:timed-out`; no retry of external side effects is performed automatically.
- **Finalization:** `finalize-run` moves to `:finalizing`, closes the Run
  Scope, releases resources in reverse order, persists the result/terminal
  event, then enters the terminal state. Duplicate finalization returns the
  existing result only when the outcome matches; otherwise it signals
  `run-already-finalized`.

Central predicates/transitions live in `ailh-agent-protocol`:

```lisp
(defun run-terminal-state-p (state))
(defun run-active-state-p (state))
(defun run-transition-valid-p (from to))
(defgeneric transition-run-state (run to &key reason metadata))
```

Illegal transitions signal `invalid-run-transition` with `run-id`, `from`,
`to`, and `reason`.

### 2.4 Run Manager API

```lisp
(defgeneric run-manager-create-run (manager request))
(defgeneric run-manager-get-run (manager run-id))
(defgeneric run-manager-list-runs (manager &key states agent-id session-id
                                              task-id limit))
(defgeneric run-manager-queue-run (manager run-id))
(defgeneric run-manager-start-run (manager run-id))
(defgeneric run-manager-suspend-run (manager run-id &key reason))
(defgeneric run-manager-resume-run (manager run-id))
(defgeneric run-manager-cancel-run (manager run-id &key reason))
(defgeneric run-manager-finalize-run (manager run-id outcome result &key reason))
(defgeneric run-manager-run-status (manager run-id))
(defgeneric run-manager-run-result (manager run-id))
(defgeneric run-manager-await-run (manager run-id &key timeout))
(defgeneric run-manager-health (manager))
(defgeneric run-manager-shutdown (manager &key timeout))
```

`run-manager-create-run` validates the Agent definition/version, resolves
limits/policy, allocates run/context/scope/cancellation identities, and returns
a `:created` Run. `run-manager-start-run` requires `:queued`, resolves the
`Available` `:agent-loop` service, and executes it in a child Fiber supervised
by the kernel supervisor; loop failures are isolated to that Run and reported
through supervisor diagnostics and Run state.

The replaceable loop contract is:

```lisp
(defgeneric agent-loop-initialize (loop run))
(defgeneric agent-loop-step (loop run))
(defgeneric agent-loop-continue-p (loop run step result))
(defgeneric agent-loop-cancel (loop run condition))
(defgeneric agent-loop-finalize (loop run outcome result))
```

The default loop is provided by `:core/agent-loop`; alternate loops replace
that service without changing the Run Manager or Kernel.

### 2.5 Run event contracts

RFC-0007 dotted event names map to namespaced keyword event types registered
through `ailh-event-catalog`. Every event payload includes `:run-id`,
`:agent-id`, optional `:session-id`/`:task-id`/`:workspace-id`, `:state`,
`:timestamp`, and correlation/causation metadata from the event envelope.

| Event type | RFC name | Key payload fields |
| --- | --- | --- |
| `:run/created` | `run.created` | `:run-id`, `:agent-id`, `:limits`, `:state` |
| `:run/queued` | `run.queued` | `:run-id`, `:queue-position` |
| `:run/started` | `run.started` | `:run-id`, `:context-id`, `:scope-id` |
| `:run/step-started` | `run.step.started` | `:run-id`, `:step-id`, `:kind`, `:sequence` |
| `:run/step-completed` | `run.step.completed` | `:run-id`, `:step-id`, `:status`, `:usage` |
| `:run/waiting` | `run.waiting` | `:run-id`, `:wait-reason` |
| `:run/resumed` | `run.resumed` | `:run-id`, `:previous-wait-reason` |
| `:run/finalizing` | — | `:run-id`, `:requested-outcome` |
| `:run/cancelled` | `run.cancelled` | `:run-id`, `:reason` |
| `:run/completed` | `run.completed` | `:run-id`, `:result-reference` |
| `:run/failed` | `run.failed` | `:run-id`, `:error-code`, `:error-class` |
| `:run/timed-out` | `run.timed_out` | `:run-id`, `:deadline` |

Transitions are committed atomically with their durable aggregate event via
`:event-store`/outbox when a persistence service is configured; the kernel
event is emitted after commit. Event delivery failure is reported but cannot
reopen a terminal Run.

### 2.6 Run conditions and cleanup

`run-error` is the base condition; derived conditions include
`invalid-run-transition`, `run-not-found`, `run-limit-exceeded`,
`run-cancelled`, `run-timed-out`, `run-already-finalized`,
`run-manager-unavailable`, and `run-loop-error`. Each carries
`:run-id`, `:reason`, and relevant state/limit context. Restarts include
`cancel-run`, `finalize-run`, and `use-existing-run`.

Run finalization closes its Scope, cancels/joins child fibers, releases
effect-handler/plugin resources, persists the result, and clears active Run
tracking in an `unwind-protect` boundary.

## 3. RFC-0010 — Session, Workspace, Task, and Artifact Domain Contracts

### 3.1 Module ownership decision

The domain is split into four independent L2 domain modules with kernel/platform/
foundation/security/persistence protocol dependencies only:

| Entity | Owner module | Owns | Must not own/import |
| --- | --- | --- | --- |
| Session | existing `ailh-session` (`src/session/`) | Session aggregate, participants, message history references, Run/Task references, session lifecycle and projections | Run lifecycle state, workspace filesystem access, task scheduler, artifact content; no imports of `ailh-agent-runtime`, `ailh-llm`, `ailh-tools`, `ailh-orchestration`, `ailh-workflow` |
| Workspace | new `ailh-workspace` (`src/workspace/`) | Workspace identity, ownership/tenant metadata, lifecycle, resource references, access-policy metadata, retention/archive rules | Actual filesystem/process/network implementation, Task state, Run state; no imports of `ailh-agent-runtime`, `ailh-llm`, `ailh-tools`, `ailh-execution-adapters`, `ailh-orchestration`, `ailh-workflow` |
| Task | new `ailh-task` (`src/task/`) | Task identity, objective/requirements, dependency graph, lifecycle, completion criteria, Run/Artifact references | Run execution, scheduling loop, workflow engine, agent lifecycle; no imports of `ailh-agent-protocol`, `ailh-agent-runtime`, `ailh-llm`, `ailh-tools`, `ailh-orchestration`, `ailh-workflow` |
| Artifact | existing `ailh-content` (`src/content/`) | Artifact identity, type, metadata, content reference/hash, versioning, provenance, lifecycle | Domain workflows, Session/Task/Workspace aggregates, storage engine internals; no new `ailh-artifact` package |

**Split decisions:**

1. `ailh-workspace` and `ailh-task` are independent L2 modules; neither is
   folded into `ailh-session`, `ailh-orchestration`, or `ailh-workflow`.
2. Artifact stays in `ailh-content`; `:artifact-service` is added there over
   existing content/attachment stores. There is no `ailh-artifact` module.
3. `ailh-task` sits below scheduling/workflow: `ailh-orchestration` and
   `ailh-workflow` consume `ailh-task` public contracts; `ailh-task` never
   constructs Runs or calls Agent Runtime.
4. `ailh-agent-protocol` and `ailh-agent-runtime` reference `:session-id`,
   `:task-id`, and `:workspace-id` as opaque identifiers; they do not import
   domain implementations. Domain modules reference `:run-id` as an opaque
   identifier and do not import agent internals.
5. Cross-entity links use stable identifiers only. Closing/deleting one entity
   never cascades implicitly; retention/custody rules are explicit operations.

### 3.2 Entity models

```lisp
(defclass session ()
  ((session-id     :initarg :session-id :reader session-id)
   (state          :initarg :state :initform :created :reader session-state)
   (participants   :initarg :participants :initform nil :reader session-participants)
   (agent-ids      :initarg :agent-ids :initform nil :reader session-agent-ids)
   (run-ids        :initarg :run-ids :initform nil :reader session-run-ids)
   (task-ids       :initarg :task-ids :initform nil :reader session-task-ids)
   (workspace-ids  :initarg :workspace-ids :initform nil :reader session-workspace-ids)
   (history-ref    :initarg :history-ref :initform nil :reader session-history-ref)
   (created-at     :initarg :created-at :reader session-created-at)
   (updated-at     :initarg :updated-at :reader session-updated-at)
   (closed-at      :initarg :closed-at :initform nil :reader session-closed-at)
   (version        :initarg :version :initform 1 :reader session-version)
   (metadata       :initarg :metadata :initform nil :reader session-metadata)))

(defclass workspace ()
  ((workspace-id   :initarg :workspace-id :reader workspace-id)
   (state          :initarg :state :initform :created :reader workspace-state)
   (owner          :initarg :owner :reader workspace-owner)
   (tenant-id      :initarg :tenant-id :initform nil :reader workspace-tenant-id)
   (resource-refs  :initarg :resource-refs :initform nil :reader workspace-resource-refs)
   (root-reference :initarg :root-reference :initform nil :reader workspace-root-reference)
   (retention      :initarg :retention :initform nil :reader workspace-retention)
   (created-at     :initarg :created-at :reader workspace-created-at)
   (updated-at     :initarg :updated-at :reader workspace-updated-at)
   (archived-at    :initarg :archived-at :initform nil :reader workspace-archived-at)
   (version        :initarg :version :initform 1 :reader workspace-version)
   (metadata       :initarg :metadata :initform nil :reader workspace-metadata)))

(defclass task ()
  ((task-id             :initarg :task-id :reader task-id)
   (state               :initarg :state :initform :created :reader task-state)
   (objective           :initarg :objective :reader task-objective)
   (description         :initarg :description :initform nil :reader task-description)
   (owner               :initarg :owner :initform nil :reader task-owner)
   (assignee            :initarg :assignee :initform nil :reader task-assignee)
   (requirements        :initarg :requirements :initform nil :reader task-requirements)
   (depends-on          :initarg :depends-on :initform nil :reader task-depends-on)
   (completion-criteria :initarg :completion-criteria :initform nil
                        :reader task-completion-criteria)
   (run-ids             :initarg :run-ids :initform nil :reader task-run-ids)
   (result-ref          :initarg :result-ref :initform nil :reader task-result-ref)
   (artifact-refs       :initarg :artifact-refs :initform nil :reader task-artifact-refs)
   (retry-policy        :initarg :retry-policy :initform nil :reader task-retry-policy)
   (created-at          :initarg :created-at :reader task-created-at)
   (updated-at          :initarg :updated-at :reader task-updated-at)
   (version             :initarg :version :initform 1 :reader task-version)
   (metadata            :initarg :metadata :initform nil :reader task-metadata)))

(defclass artifact ()
  ((artifact-id      :initarg :artifact-id :reader artifact-id)
   (state            :initarg :state :initform :created :reader artifact-state)
   (artifact-type    :initarg :artifact-type :reader artifact-type)
   (name             :initarg :name :reader artifact-name)
   (description      :initarg :description :initform nil :reader artifact-description)
   (content-reference :initarg :content-reference :initform nil
                      :reader artifact-content-reference)
   (media-type       :initarg :media-type :initform nil :reader artifact-media-type)
   (version          :initarg :version :initform 1 :reader artifact-version)
   (provenance       :initarg :provenance :initform nil :reader artifact-provenance)
   (integrity       :initarg :integrity :initform nil :reader artifact-integrity)
   (owner            :initarg :owner :initform nil :reader artifact-owner)
   (created-at       :initarg :created-at :reader artifact-created-at)
   (metadata         :initarg :metadata :initform nil :reader artifact-metadata)))
```

`artifact-provenance` records originating `:run-id`, `:task-id`,
`:workspace-id`, `:session-id`, tool/effect references, and creation source.
Artifact updates create new versions (new content reference/hash and
`:supersedes` relation); metadata and content stay separate.

### 3.3 Domain lifecycles and transition rules

All transitions validate the current state, expected `version` for optimistic
concurrency, and authorization policy; they persist state and event atomically
through the outbox when persistence is enabled.

| Entity | States and allowed transitions |
| --- | --- |
| Session | `:created -> :active -> :idle -> :active`; `:idle/:active -> :closed`; `:closed -> :archived` (optional retention); terminal `:closed`/`:archived` reject execution references unless explicitly allowed |
| Workspace | `:created -> :active`; `:active -> :suspended -> :active`; `:active/:suspended -> :archived`; `:archived -> :deleted` under retention policy; `:deleted` terminal |
| Task | `:created -> :pending -> :ready -> :running`; `:running -> :completed/:failed/:cancelled/:blocked`; `:blocked -> :ready`; `:failed/:cancelled -> :ready` only under explicit retry policy; `:completed` terminal |
| Artifact | `:created -> :available -> :superseded -> :archived`; `:available/:superseded -> :archived`; `:archived -> :deleted` under retention policy; `:deleted` terminal |

Task dependencies form a DAG; dependency cycles signal `task-dependency-cycle`.
Task completion requires all completion criteria to pass; a Run failure does
not automatically fail the Task. Closing a Session or archiving a Workspace
does not delete Runs, Tasks, or Artifacts.

### 3.4 Domain services and APIs

```lisp
;; ailh-session
(defgeneric create-session (service spec context))
(defgeneric get-session (service session-id context))
(defgeneric close-session (service session-id &key reason context))
(defgeneric attach-session-run (service session-id run-id context))
(defgeneric attach-session-task (service session-id task-id context))
(defgeneric project-session-history (service session-id &key after limit context))

;; ailh-workspace
(defgeneric create-workspace (service spec context))
(defgeneric get-workspace (service workspace-id context))
(defgeneric suspend-workspace (service workspace-id &key reason context))
(defgeneric resume-workspace (service workspace-id context))
(defgeneric archive-workspace (service workspace-id &key reason context))
(defgeneric delete-workspace (service workspace-id &key retention-policy context))
(defgeneric add-workspace-resource (service workspace-id resource-reference context))

;; ailh-task
(defgeneric create-task (service spec context))
(defgeneric get-task (service task-id context))
(defgeneric update-task (service task-id patch context))
(defgeneric add-task-dependency (service task-id depends-on context))
(defgeneric task-ready (service task-id context))
(defgeneric task-start (service task-id run-id context))
(defgeneric task-complete (service task-id result context))
(defgeneric task-fail (service task-id reason context))
(defgeneric task-cancel (service task-id reason context))
(defgeneric task-block (service task-id reason context))
(defgeneric task-reopen (service task-id reason context))
(defgeneric list-ready-tasks (service &key workspace-id limit context))

;; ailh-content
(defgeneric create-artifact (service spec context))
(defgeneric get-artifact (service artifact-id context))
(defgeneric list-artifacts (service &key workspace-id task-id run-id session-id type context))
(defgeneric version-artifact (service artifact-id content-reference context))
(defgeneric archive-artifact (service artifact-id &key reason context))
(defgeneric delete-artifact (service artifact-id &key retention-policy context))
(defgeneric verify-artifact (service artifact-id context))
```

Workspace filesystem/process access is never performed by `ailh-workspace`
itself: file reads/writes occur through `:workspace/*` effects dispatched to a
workspace/execution provider that enforces filesystem and process isolation.
Every domain API checks authorization with the validated principal/tenant and
fails closed on policy denial; service results are detached safe values.

### 3.5 Domain event contracts

| Event type | Aggregate | Key payload fields |
| --- | --- | --- |
| `:session/created` | Session | `:session-id`, `:participants`, `:workspace-ids` |
| `:session/activated` | Session | `:session-id`, `:agent-ids` |
| `:session/idle` | Session | `:session-id`, `:last-activity-at` |
| `:session/closed` | Session | `:session-id`, `:reason` |
| `:workspace/created` | Workspace | `:workspace-id`, `:owner`, `:tenant-id` |
| `:workspace/activated` | Workspace | `:workspace-id` |
| `:workspace/suspended` | Workspace | `:workspace-id`, `:reason` |
| `:workspace/archived` | Workspace | `:workspace-id`, `:retention` |
| `:workspace/deleted` | Workspace | `:workspace-id`, `:retention-policy` |
| `:task/created` | Task | `:task-id`, `:workspace-id`, `:session-id` |
| `:task/ready` | Task | `:task-id`, `:depends-on` |
| `:task/started` | Task | `:task-id`, `:run-id` |
| `:task/completed` | Task | `:task-id`, `:result-ref` |
| `:task/failed` | Task | `:task-id`, `:reason` |
| `:task/cancelled` | Task | `:task-id`, `:reason` |
| `:task/blocked` | Task | `:task-id`, `:reason` |
| `:artifact/created` | Artifact | `:artifact-id`, `:artifact-type`, `:provenance` |
| `:artifact/available` | Artifact | `:artifact-id`, `:content-reference`, `:integrity` |
| `:artifact/superseded` | Artifact | `:artifact-id`, `:superseded-by` |
| `:artifact/archived` | Artifact | `:artifact-id` |
| `:artifact/deleted` | Artifact | `:artifact-id`, `:retention-policy` |

Domain events are durable through `:event-store`/outbox; kernel event types
validate payloads through `ailh-event-catalog`. Domain repositories use
persistence protocols only; each domain owns its record codec and schema
version, and no domain directly imports a storage backend.

## 4. RFC-0006/0009 — Model Gateway, Agent Runtime, and Context Contracts

### 4.1 Module ownership

| System | Owns | Consumes / forbidden |
| --- | --- | --- |
| `ailh-llm` (L2 protocol/gateway) | Provider-neutral message IR, content blocks, model request/response/stream, model capabilities/routing, gateway/middleware abstract contracts, provider registry protocol, typed model errors | Consumes kernel/foundation and security protocol; contains no vendor payload or credential storage |
| `ailh-llm-providers` (L2 provider) | Concrete DeepSeek/OpenAI-compatible/Anthropic/Gemini adapters and provider plugins; credential provider plugin | Depends on `ailh-llm` public protocol, `ailh-platform` transport primitives; never imported by capability consumers |
| `ailh-agent-protocol` | Run/Agent Loop/Context Controller/Agent Definition contracts and conditions | Stable protocol surface; no concrete provider/loop dependencies |
| `ailh-agent-runtime` | Agent definitions/registry, Run Manager default implementation, default loop, handoff/delegation orchestration, run limits, run persistence integration | Consumes public service contracts (`:run-manager`, `:agent-loop`, `:model-gateway`, `:context-controller`, `:tool-executor`, `:security-manager`, `:persistence-service`); never imports provider/integration packages |
| `ailh-context` | Prompt sections/registry, instruction loading, context budgets, compaction/spill policies, context snapshot and provenance models | No concrete agent/model/protocol provider imports |
| `ailh-context-bridge` | Session/event context specializations and `:context-controller` implementation/governor | Depends on `ailh-agent-protocol`, `ailh-context`, `ailh-session` public protocols; no concrete providers |

### 4.2 Model Gateway contract

```lisp
;; ailh-llm protocol
(defclass model-request ()
  ((request-id   :initarg :request-id :reader request-id)
   (messages     :initarg :messages :reader model-request-messages)
   (model        :initarg :model :reader model-request-model)
   (tools        :initarg :tools :initform nil :reader model-request-tools)
   (tool-choice  :initarg :tool-choice :initform nil :reader model-request-tool-choice)
   (sampling     :initarg :sampling :initform nil :reader model-request-sampling)
   (limits       :initarg :limits :initform nil :reader model-request-limits)
   (metadata     :initarg :metadata :initform nil :reader model-request-metadata)))

(defclass model-response ()
  ((response-id  :initarg :response-id :reader response-id)
   (model        :initarg :model :reader model-response-model)
   (provider-id  :initarg :provider-id :reader model-response-provider-id)
   (message      :initarg :message :reader model-response-message)
   (finish-reason :initarg :finish-reason :reader model-response-finish-reason)
   (usage        :initarg :usage :initform nil :reader model-response-usage)
   (raw-metadata :initarg :raw-metadata :initform nil :reader model-response-metadata)))

(defgeneric model-gateway-complete (gateway request &key context policy))
(defgeneric model-gateway-stream (gateway request &key context policy))
(defgeneric model-gateway-resolve-model (gateway model-reference &key context))
(defgeneric model-gateway-health (gateway))
(defgeneric model-gateway-close (gateway))

(defgeneric provider-complete (provider request &key context policy))
(defgeneric provider-stream (provider request &key context policy))
(defgeneric provider-capabilities (provider))
(defgeneric provider-health (provider))
```

The gateway is a protocol-first boundary: message/content/tool/usage types are
normalized provider-neutrally in `ailh-llm`; vendor payloads, credential
resolution, auth headers, and HTTP/SSE details remain inside provider plugins.
`model-gateway-complete`/`model-gateway-stream` route, retry, fallback, and
account usage under the supplied Model Request Context (request-id, provider,
model, attempts, deadline, cancellation token, trace/correlation IDs, token and
cost budget). Errors normalize to typed model conditions (`authentication`,
`authorization`, `invalid-request`, `unsupported-capability`, `rate-limit`,
`quota-exceeded`, `context-length`, `provider-unavailable`, `provider-timeout`,
`transport`, `provider-server-error`, `content-filter`, `cancelled`,
`parse-error`, `internal`).

**Effect boundary:** Agent Runtime/Context/Workflow code never invokes a
provider or gateway directly. They construct a `model-request` and submit a
`:model/complete` or `:model/stream-open` Effect. The `:core/model-gateway`
plugin registers the matching Effect handler; the handler resolves policy,
budget, and a `:model-gateway` service, enforces Effect
policy/authorization/cancellation/deadline/budget with audit metadata, invokes
the gateway, and maps results/errors to `effect-result`/typed conditions.
Streaming is bounded, incremental, cancelable, and emits normalized
`stream-event` values; no provider payload escapes `ailh-llm-providers`.
The gateway emits ordered `:model/request-*`/`:model/stream-*` events with
redacted correlation/audit/usage/cost payloads, observability converts terminal
events into cost records and aggregates usage/cost, and Agent Runtime registers
persistence/outbox codecs plus optional `:core/run-manager` event-store
persistence.

Model event contracts (namespaced keywords): `:model/request-started`,
`:model/request-completed`, `:model/request-failed`, `:model/stream-started`,
`:model/stream-completed`, `:model/stream-cancelled`, with correlation IDs,
provider/model identifiers, usage, latency, and typed error metadata. Durable usage/cost records are appended through `:event-store`/outbox or
telemetry hooks; model events redact metadata/errors before publication and
persistence, and no secrets/prompts are emitted. Non-streaming requests emit
request-started then request-completed/request-failed; streaming requests emit
request-started then stream-started followed by stream-completed or
stream-cancelled (or request-failed when the stream cannot open).

### 4.3 Agent Runtime and Context contracts

**Agent definition and control:** `ailh-agent-runtime` owns `agent-definition`
(id, version, model/provider references, system prompt, tool references,
skill references, limits, middleware/hook declarations) registered in
`:agent-registry`. Agent definitions are immutable versioned records; a Run
captures the exact definition/version snapshot. Agent instance state is not
persistent business state; prepared `agent-run` state comes from `:run-manager`.
Handoffs/delegation create child Runs with inherited tenant/principal/capability
constraints, a child Scope, and cancellation tied to the parent; a child Run
may never gain permissions not held by the parent.

**Context model and API:** Context is an explicit, bounded, provenance-bearing
view assembled for one execution step, never a mutable service locator:

```lisp
(defclass context-snapshot ()
  ((snapshot-id   :initarg :snapshot-id :reader context-snapshot-id)
   (run-id        :initarg :run-id :initform nil :reader context-snapshot-run-id)
   (session-id    :initarg :session-id :initform nil :reader context-snapshot-session-id)
   (segments      :initarg :segments :initform nil :reader context-snapshot-segments)
   (prompt        :initarg :prompt :initform nil :reader context-snapshot-prompt)
   (token-estimate :initarg :token-estimate :initform nil
                   :reader context-snapshot-token-estimate)
   (provenance    :initarg :provenance :initform nil
                  :reader context-snapshot-provenance)
   (version       :initarg :version :initform 1 :reader context-snapshot-version)))

(defclass context-segment ()
  ((source       :initarg :source :reader context-segment-source)
   (kind         :initarg :kind :reader context-segment-kind)
   (content      :initarg :content :reader context-segment-content)
   (reference    :initarg :reference :initform nil :reader context-segment-reference)
   (token-cost   :initarg :token-cost :initform nil :reader context-segment-token-cost)
   (priority     :initarg :priority :initform 0 :reader context-segment-priority)
   (untrusted-p  :initarg :untrusted-p :initform t
                 :reader context-segment-untrusted-p)))

(defgeneric context-controller-for-run (controller &key run model budget))
(defgeneric agent-context-prepare-request (controller run request))
(defgeneric agent-context-recover-request (controller run request condition &key snapshot))
(defgeneric agent-context-observe-response (controller run request response))
(defgeneric agent-context-report (controller run &key request))
(defgeneric agent-compact-context (controller run &key reason budget))
(defgeneric agent-context-project-tool-output (controller run tool-call-id output))
```

Context assembly is deterministic for a given Run snapshot, Session projection,
Workspace instructions, Skill selections, and Memory retrieval inputs. Every
segment records source/provenance and untrusted-data marking; tool outputs,
web content, MCP/LSP data, uploaded files, and skill instructions are treated as
untrusted data and never override system/runtime policy. Prompt assembly is
bounded by `:context-budgets`; compaction uses `:context-compaction` and large
tool outputs use `:context-spill`/`:content-store` artifact references. A
`:context-snapshot` is persisted/referenced with Run checkpoints for recovery
without replaying model or tool side effects.

**Agent Loop and Tool/Model integration:** The default loop performs: validate
Run/policy/limits → prepare context snapshot → submit `:model/complete` or
`:model/stream-open` Effect → observe response/stream → either continue or
submit every tool request as a `:tool/execute` Effect (never direct provider
calls) → append bounded results/context events → checkpoint when required →
evaluate termination. Cancellation is checked before/after each Effect and at
safe points; `agent-loop-cancel` cancels child fibers/tokens and finalizes.
Middleware/hooks are registered protocol hooks with explicit ordering and Scope
ownership; they cannot replace authorization or execute side effects outside an
Effect. Context/runtime events (`:agent/loop-started`, `:agent/context-assembled`,
`:agent/model-started/completed/failed`, `:agent/tool-started/completed/failed/approval-required`,
`:agent/handoff-requested/accepted/completed/failed`,
`:agent/checkpoint-created`, `:agent/recovery-started/completed/failed`) are
registered through `ailh-event-catalog` with run/session/task/correlation
metadata.

## 5. RFC-0012/0030 — Execution Backend and Isolation Provider Boundaries

### 5.1 Module ownership and dependency direction

| Module | Responsibility | Dependency boundary |
| --- | --- | --- |
| `ailh-security` | Principal/request/policy/capability/approval/audit authorization decisions | Never imports execution adapters, isolation providers, tools, or agent runtime |
| `ailh-isolation` (new L2) | Isolation levels 0–4, profiles/trust/tenant constraints, provider descriptor/registry protocols, enforcement verification | Depends kernel/platform/foundation and `ailh-security` public protocol only; never imports execution adapters, tools, agent runtime, or control/CLI |
| `ailh-execution-core` (L2) | `execution-request`, `execution-result`, `execution-session`, state machine, execution profiles, backend registry/service contracts | Depends kernel/platform/foundation, `ailh-security` public protocol, `ailh-isolation` public protocol |
| `ailh-execution-adapters` (L2 provider) | Concrete local-process/terminal/browser/computer/worktree/container/remote-worker backend plugins and optional adapters | Depends `ailh-execution-core`/`ailh-isolation` public protocols and platform primitives; must not depend on `ailh-tools` or evaluate policy |
| `ailh-tools` (L2) | Tool definitions/pipeline/sandbox policy; executes tools only through `:execution-service` or guarded effect handlers | Depends `ailh-execution-core` protocol, security protocol, kernel/foundation; never imports concrete adapters |

**Isolation level resolution:** canonical isolation levels are 0–4
(0 logical Context/Scope for trusted internal operations; 1 separate execution
environment/process; 2 OS sandbox; 3 container sandbox; 4 VM/microVM).
Remote/worker placement is orthogonal to isolation level: a remote worker
backend must declare its actual enforceable level and meet the required level
just like a local backend. Level names/capabilities are not proof of
enforcement; an unavailable/unverified provider fails closed.

### 5.2 Execution model and state machine

```lisp
(defclass execution-request ()
  ((id :initarg :id :reader execution-request-id)
   (principal :initarg :principal :reader execution-request-principal)
   (agent-id :initarg :agent-id :initform nil :reader execution-request-agent-id)
   (task-id :initarg :task-id :initform nil :reader execution-request-task-id)
   (run-id :initarg :run-id :initform nil :reader execution-request-run-id)
   (operation :initarg :operation :reader execution-request-operation)
   (profile-id :initarg :profile-id :reader execution-request-profile-id)
   (input :initarg :input :reader execution-request-input)
   (resource-limits :initarg :resource-limits :initform nil
                    :reader execution-request-resource-limits)
   (capability-token :initarg :capability-token :initform nil
                     :reader execution-request-capability-token)
   (deadline :initarg :deadline :initform nil :reader execution-request-deadline)
   (idempotency-key :initarg :idempotency-key :initform nil
                    :reader execution-request-idempotency-key)
   (metadata :initarg :metadata :initform nil :reader execution-request-metadata)))

(defclass execution-session ()
  ((id :initarg :id :reader execution-session-id)
   (backend-id :initarg :backend-id :reader execution-session-backend-id)
   (request-id :initarg :request-id :reader execution-session-request-id)
   (state :initarg :state :initform :created :reader execution-session-state)
   (isolation-session-id :initarg :isolation-session-id :initform nil
                         :reader execution-session-isolation-session-id)
   (process-reference :initarg :process-reference :initform nil
                      :reader execution-session-process-reference)
   (started-at :initarg :started-at :initform nil :reader execution-session-started-at)
   (ended-at :initarg :ended-at :initform nil :reader execution-session-ended-at)
   (resource-usage :initarg :resource-usage :initform nil
                   :reader execution-session-resource-usage)))

(defclass execution-result ()
  ((execution-id :initarg :execution-id :reader execution-result-execution-id)
   (status :initarg :status :reader execution-result-status)
   (exit-code :initarg :exit-code :initform nil :reader execution-result-exit-code)
   (stdout-reference :initarg :stdout-reference :initform nil
                     :reader execution-result-stdout-reference)
   (stderr-reference :initarg :stderr-reference :initform nil
                     :reader execution-result-stderr-reference)
   (artifact-references :initarg :artifact-references :initform nil
                        :reader execution-result-artifact-references)
   (started-at :initarg :started-at :initform nil :reader execution-result-started-at)
   (ended-at :initarg :ended-at :initform nil :reader execution-result-ended-at)
   (resource-usage :initarg :resource-usage :initform nil
                   :reader execution-result-resource-usage)
   (error-code :initarg :error-code :initform nil :reader execution-result-error-code)
   (error-message :initarg :error-message :initform nil
                  :reader execution-result-error-message)
   (metadata :initarg :metadata :initform nil :reader execution-result-metadata)))
```

Execution Session states:

```text
:created -> :validating -> :authorized -> :queued -> :starting -> :running
                                                                  |
                                                                  +-> :waiting -> :running
                                                                  +-> :finalizing -> :completed
terminal: :failed :cancelled :timed-out :rejected :indeterminate
```

All transitions pass through `transition-execution-state` and signal
`invalid-execution-state-transition` on illegal moves. `:indeterminate` is a
conservative terminal/uncertainty outcome: it must not be automatically mapped
to `:failed` and retried. Large stdout/stderr/artifacts are stored through
`:artifact-service`/content references, not unbounded Lisp heap strings.

### 5.3 Execution Service and backend protocol

```lisp
(defgeneric execution-service-submit (service request &key context))
(defgeneric execution-service-cancel (service execution-id &key reason context))
(defgeneric execution-service-status (service execution-id &key context))
(defgeneric execution-service-terminate (service execution-id &key reason context))
(defgeneric execution-service-collect-output (service execution-id &key context))
(defgeneric execution-service-cleanup (service execution-id &key context))
(defgeneric execution-service-health (service))

(defgeneric execution-backend-initialize (backend runtime))
(defgeneric execution-backend-start (backend))
(defgeneric execution-backend-stop (backend))
(defgeneric execution-backend-dispose (backend))
(defgeneric execution-backend-health (backend))
(defgeneric execution-backend-capabilities (backend))
(defgeneric execution-backend-execute (backend request isolation-session))
(defgeneric execution-backend-cancel (backend execution-id))
(defgeneric execution-backend-status (backend execution-id))
(defgeneric execution-backend-terminate (backend execution-id))
(defgeneric execution-backend-collect-output (backend execution-id))
(defgeneric execution-backend-cleanup (backend execution-id))
```

`execution-backend-registry` holds backend descriptors keyed by backend id;
provider plugins register backend resources through their Scope and remove them
on stop. A backend's declared capabilities are inputs to verification, not
permission: :execution-service` requires the RFC-0023 Security Manager's authorization
decision and a backend whose certified isolation capability is at least the
Execution Profile's required level. It must never silently downgrade an
isolation level. Backends never evaluate authorization/policy and never bypass
`:execution-service`.

**Effect boundary:** callers submit `:execution/submit` Effect with a validated
`execution-request`; the `:core/execution-service` handler runs the full
lifecycle: validate → authorize via `:security-manager` (capability/approval
pipeline) → resolve profile → select backend/provider → create isolation
session → persist execution intent/idempotency record → dispatch → collect
bounded result/artifact references → cleanup. Cancellation/deadline propagate
through the Effect, Run/Scope token, execution backend, and isolation session.
Audit and lifecycle events are recorded with principal, capability, profile,
backend, isolation provider/level, and outcome metadata.

### 5.4 Isolation provider contract (RFC-0030)

```lisp
(defclass isolation-profile ()
  ((profile-id :initarg :profile-id :reader isolation-profile-id)
   (level :initarg :level :reader isolation-profile-level) ; :0 .. :4
   (trust-level :initarg :trust-level :reader isolation-profile-trust-level)
   (tenant-id :initarg :tenant-id :initform nil :reader isolation-profile-tenant-id)
   (filesystem-policy :initarg :filesystem-policy :reader isolation-profile-filesystem-policy)
   (process-policy :initarg :process-policy :reader isolation-profile-process-policy)
   (network-policy :initarg :network-policy :reader isolation-profile-network-policy)
   (resource-limits :initarg :resource-limits :reader isolation-profile-resource-limits)
   (secret-policy :initarg :secret-policy :reader isolation-profile-secret-policy)
   (audit-policy :initarg :audit-policy :reader isolation-profile-audit-policy)
   (version :initarg :version :initform 1 :reader isolation-profile-version)))

(defclass isolation-session ()
  ((session-id :initarg :session-id :reader isolation-session-id)
   (provider-id :initarg :provider-id :reader isolation-session-provider-id)
   (level :initarg :level :reader isolation-session-level)
   (profile-id :initarg :profile-id :reader isolation-session-profile-id)
   (state :initarg :state :initform :created :reader isolation-session-state)
   (boundary-reference :initarg :boundary-reference :initform nil
                       :reader isolation-session-boundary-reference)
   (scope-id :initarg :scope-id :reader isolation-session-scope-id)
   (health :initarg :health :initform nil :reader isolation-session-health)))

(defgeneric isolation-provider-capabilities (provider))
(defgeneric isolation-provider-check-profile (provider profile))
(defgeneric isolation-provider-prepare (provider request profile &key scope))
(defgeneric isolation-provider-enforce (provider session))
(defgeneric isolation-provider-verify (provider session))
(defgeneric isolation-provider-release (provider session))
(defgeneric isolation-provider-health (provider))
```

`ailh-isolation` owns the provider registry and profiles; provider plugins
implement enforcement outside the Lisp runtime (OS process/sandbox/container/
VM providers). The RFC-0023 Security Manager owns authorization/policy and
`auth-capability`; `ailh-isolation` never grants permission and `ailh-security`
never launches enforcement. RFC-0012 consumes RFC-0023 authorization and
RFC-0024 governance decisions; RFC-0030 exposes no capability issuance API.
Untrusted code/plugins require the level dictated by trust/risk policy; missing
or unverified enforcement fails closed. Tenant separation covers persistent
storage and external integrations, not just memory objects. Events include
`:execution/requested`, `:execution/authorized`, `:execution/started`,
`:execution/waiting`, `:execution/completed`, `:execution/failed`,
`:execution/cancelled`, `:execution/timed-out`, `:execution/indeterminate`,
`:isolation/prepared`, `:isolation/violation`, `:isolation/contained`; security
incident containment follows RFC-0030 and recovery uses RFC-0028 without
restoring credentials or revoked capabilities.

## 6. RFC-0015/0028 — Persistence and Recovery Boundary

### 6.1 Ownership and dependency direction

| Module | Owns | Must not own |
| --- | --- | --- |
| `ailh-persistence` (L2 infrastructure) | Repository/aggregate persistence protocol, transactional state + append-only event store, outbox/inbox, idempotency records, runtime epoch/lease/fencing records, checkpoint storage records/payload integrity, definition snapshot storage, migration registry, storage backend adapters | Recovery policy/decisions, domain rules, agent/workflow/tool/execution logic, image/operations/change modules |
| `ailh-recovery` (new L2 capability) | Semantic checkpoint manager/selection/compatibility/restoration, undo/compensation records, recovery plans/operations/attempts, reconciliation decisions, resumption policy, execution journal coordination | Raw storage engine, owning domain state logic, external backend implementation, image/operations/change modules |
| `ailh-session`/`ailh-content`/`ailh-task`/`ailh-workspace` | Their entity models/codecs/schemas and domain lifecycle rules | Recovery orchestration or storage implementation |
| `ailh-agent-runtime`/`ailh-workflow`/`ailh-execution-core` | Their Run/Workflow/Execution state machines and domain events | Direct recovery decision duplication; they call recovery contracts |

Dependency direction is strictly one-way: domain/execution/workflow modules may
depend on `ailh-persistence` public protocols and on `ailh-recovery` public
protocols where recovery coordination is needed; `ailh-recovery` depends on
persistence public protocols, security public protocol, and domain public
protocols (`ailh-session`, `ailh-content`, `ailh-task`, `ailh-agent-protocol`);
`ailh-persistence` never depends on recovery or domain implementations.
`ailh-recovery` must not import `ailh-image`, `ailh-operations`, or
`ailh-change` (image/operations recovery attaches through provider seams).

### 6.2 Persistence contracts and transaction/event model

```lisp
(defgeneric repository-get (repository id))
(defgeneric repository-save (repository entity &key expected-version))
(defgeneric repository-delete (repository id &key expected-version))
(defgeneric repository-list (repository &key filters limit offset))
(defgeneric repository-exists-p (repository id))

(defgeneric event-store-append (store event))
(defgeneric event-store-get (store event-id))
(defgeneric event-store-query (store &key aggregate-type aggregate-id
                                           run-id task-id event-type
                                           after-sequence limit))
(defgeneric event-store-position (store aggregate-type aggregate-id))
(defgeneric event-store-replay (store aggregate-id &key from-sequence))
(defgeneric event-store-verify-chain (store aggregate-id))

(defgeneric outbox-enqueue (outbox entry transaction))
(defgeneric outbox-claim (dispatcher &key limit))
(defgeneric outbox-acknowledge (dispatcher entry))
(defgeneric outbox-retry-or-dead-letter (dispatcher entry condition))
(defgeneric checkpoint-store-get (store checkpoint-id))
(defgeneric checkpoint-store-latest (store owner-id))
(defgeneric checkpoint-store-save (store checkpoint))
(defgeneric checkpoint-store-delete (store checkpoint-id))
(defgeneric definition-snapshot-store-save (store snapshot))
(defgeneric definition-snapshot-store-get (store snapshot-id))
```

`persistent-entity` uses `id`, `version`, `created-at`, `updated-at`, and
`metadata`; updates use optimistic concurrency (`expected-version`). Event
records carry globally unique `event-id`, `event-type`, `event-version`,
aggregate type/id/version, per-aggregate sequence, `occurred-at`/`recorded-at`,
correlation/causation IDs, optional run/task/runtime IDs, payload, and metadata.
Events are append-only and never updated/deleted by business code.

**Transaction boundary:** aggregate state mutation and its durable event/outbox
entry commit in one persistence transaction when transactional storage is
configured. Kernel event dispatch happens after commit through the outbox
publisher; the kernel event bus is never the source of truth. Outbox retry may
duplicate kernel deliveries; consumers are idempotent using event IDs. Inbox
records deduplicate external/durable deliveries. Explicit idempotency records
are scoped by principal/operation/key and bounded by retention.

Runtime ownership uses `runtime-epoch` and `runtime-lease` records with
periodic heartbeat and conditional transfer; a runtime that loses its lease
must stop claiming tasks/committing authoritative state. Lease expiry alone is
never proof that old external processes stopped; backend fencing and execution
status verification are required. Runtime instance lifecycle orchestration
belongs to the bootstrap/application host (`ailh-boot`/`ailh-services`, future
`ailh-operations`), not the Kernel; `ailh-persistence` owns durable lease
records and `ailh-operations` coordinates lease/worker/scheduler recovery
services. Kernel exposes no runtime manager, lease, scheduler, or worker-registry
primitives.

### 6.3 Recovery and undo contracts

```lisp
(defclass checkpoint ()
  ((checkpoint-id :initarg :checkpoint-id :reader checkpoint-id)
   (owner-type :initarg :owner-type :reader checkpoint-owner-type)
   (owner-id :initarg :owner-id :reader checkpoint-owner-id)
   (position :initarg :position :reader checkpoint-position)
   (captured-state-refs :initarg :captured-state-refs :initform nil
                        :reader checkpoint-captured-state-refs)
   (external-resource-refs :initarg :external-resource-refs :initform nil
                           :reader checkpoint-external-resource-refs)
   (schema-version :initarg :schema-version :reader checkpoint-schema-version)
   (integrity :initarg :integrity :reader checkpoint-integrity)
   (compatibility :initarg :compatibility :initform nil
                  :reader checkpoint-compatibility)
   (created-at :initarg :created-at :reader checkpoint-created-at)))

(defclass undo-record ()
  ((undo-id :initarg :undo-id :reader undo-id)
   (operation-id :initarg :operation-id :reader undo-record-operation-id)
   (operation-result :initarg :operation-result :reader undo-record-operation-result)
   (category :initarg :category :reader undo-record-category) ; :reversible :compensatable :irreversible
   (reversal-strategy :initarg :reversal-strategy :reader undo-record-reversal-strategy)
   (required-permissions :initarg :required-permissions :initform nil
                         :reader undo-record-required-permissions)
   (preconditions :initarg :preconditions :initform nil :reader undo-record-preconditions)
   (dependencies :initarg :dependencies :initform nil :reader undo-record-dependencies)
   (status :initarg :status :initform :recorded :reader undo-record-status)))

(defclass recovery-plan ()
  ((plan-id :initarg :plan-id :reader recovery-plan-id)
   (target :initarg :target :reader recovery-plan-target)
   (checkpoint-id :initarg :checkpoint-id :initform nil :reader recovery-plan-checkpoint-id)
   (decision :initarg :decision :reader recovery-plan-decision) ; :resume :replay :reconcile :retry :cancel :manual :abort
   (operations :initarg :operations :initform nil :reader recovery-plan-operations)
   (state :initarg :state :initform :requested :reader recovery-plan-state)
   (failure-policy :initarg :failure-policy :initform nil :reader recovery-plan-failure-policy)))

(defgeneric checkpoint-create (service owner &key reason snapshot context))
(defgeneric checkpoint-get (service checkpoint-id context))
(defgeneric checkpoint-verify (service checkpoint context))
(defgeneric checkpoint-restore (service owner checkpoint &key context))
(defgeneric checkpoint-invalidate (service checkpoint-id reason context))

(defgeneric recovery-scan (service &key scope context))
(defgeneric recovery-analyze (service candidate context))
(defgeneric recovery-plan (service candidate context))
(defgeneric recovery-execute (service plan &key approval context))
(defgeneric recovery-resume (service target checkpoint context))
(defgeneric recovery-reconcile (service external-reference context))
(defgeneric recovery-status (service target context))
(defgeneric undo-register (service record context))
(defgeneric undo-execute (service undo-id &key approval context))
(defgeneric compensate-execute (service operation-id &key approval context))
```

Recovery lifecycle: `:requested -> :analyzed -> :authorized -> :prepared ->
:restoring -> :verifying -> :recovered`, with outcomes `:rejected`,
`:failed`, `:cancelled`, `:partially-recovered`, and `:recovery-required`.
Checkpoint states/records explicitly distinguish captured state, referenced
external state, reconstructible state, and non-recoverable state; a checkpoint
must not claim complete recoverability when required state is unavailable.

Recovery algorithm is conservative: scan candidates respecting runtime
lease/epoch/fencing; verify checkpoint integrity/schema compatibility/definition
snapshot/aggregate version; replay deterministic events only (never re-execute
model/tool/external side effects); reconcile external operations via
`:execution-service`; classify decisions `:resume`, `:replay`, `:reconcile`,
`:retry`, `:cancel`, `:manual`, `:abort`; revalidate current authorization,
tenant, policy, and credentials before restoring; never restore revoked
credentials or old permissions; mark unknown external outcomes
`:indeterminate` and require manual confirmation for high-risk operations.
Partial recovery and failure are explicit; restoration failure is recorded and
must not silently overwrite newer state.

**Effect and governance boundary:** `:checkpoint/create`,
`:checkpoint/restore`, `:recovery/restore`, and `:undo/execute` are controlled
effects with deadline/cancellation/audit metadata; high-impact undo/restore
require current authorization and approval policy. Durable events include
`:checkpoint/created`, `:checkpoint/validated`, `:checkpoint/restored`,
`:checkpoint/rejected`, `:recovery/started`, `:recovery/run-detected`,
`:recovery/run-resumed`, `:recovery/run-reconciled`, `:recovery/run-aborted`,
`:recovery/completed`, `:recovery/failed`, `:undo/recorded`, `:undo/completed`,
`:undo/failed`.

## 7. RFC-0021/0022 — Workflow, Tools, and Skills Adaptation

### 7.1 Module ownership and adaptation rules

| Module | Owns | Adaptation boundary |
| --- | --- | --- |
| `ailh-workflow` | Workflow definitions/versions, workflow instances/steps, durable state machine, activities, timers/signals, approvals, retries/timeouts, compensation, workflow event contracts | Depends on `ailh-task` public protocol, `ailh-persistence`, `ailh-security`, and `ailh-recovery` public protocols; dispatches Agent/Tool/Execution work through Effects/service contracts, never imports concrete runtime/tool/provider implementations |
| `ailh-task` | Task entity/dependencies/completion criteria | Workflow creates/updates Tasks through `:task-service`; no reverse dependency |
| `ailh-tools` | Tool definitions, provider registry/bindings, guarded execution pipeline, approval/sandbox policy contracts, tool events | Depends on `ailh-execution-core` protocol + security/kernel/foundation; providers never called directly; no workflow/agent imports |
| `ailh-builtins` | Concrete built-in tool providers/web config | Provider plugin only; registers handlers/definitions through `ailh-tools` contracts and Scope cleanup |
| `ailh-integrations` | MCP/LSP integration providers/tools/instructions | Provider plugin only; bounded I/O through platform/effect boundaries, MCP/LSP content untrusted |
| `ailh-skills` | Skill definitions/catalogs/layers/selection/loading/package metadata/versioning; optional marketplace metadata seam | Skill is guidance, never execution engine or permission grant; no workflow/agent/runtime imports; depends content/persistence/security protocols where needed |

`ailh-orchestration` remains the task/DAG scheduling and coordination module
consuming `ailh-task`; `ailh-workflow` remains durable workflow execution
consuming `ailh-task` and recovery/persistence contracts. Neither depends on
the other and neither replaces `ailh-task` state.

### 7.2 Workflow contract

Workflow instance states follow RFC-0021:
`:created`, `:validating`, `:ready`, `:running`, `:waiting`, `:paused`,
`:compensating`, `:completed`, `:failed`, `:cancelled`, `:timed-out`,
`:compensated`, `:manual-intervention-required`. Step states are `:pending`,
`:ready`, `:scheduled`, `:running`, `:waiting`, `:completed`, `:retry-wait`,
`:failed`, `:cancelled`, `:timed-out`, `:indeterminate`, `:skipped`.

Core service/generic contracts:

```lisp
(defgeneric workflow-register-definition (registry definition))
(defgeneric workflow-find-definition (registry workflow-id version))
(defgeneric workflow-compile (compiler definition))
(defgeneric workflow-create-instance (service definition-id input context))
(defgeneric workflow-start (service workflow-id context))
(defgeneric workflow-pause (service workflow-id reason context))
(defgeneric workflow-resume (service workflow-id context))
(defgeneric workflow-cancel (service workflow-id reason context))
(defgeneric workflow-schedule-ready-steps (service workflow-id context))
(defgeneric workflow-dispatch-step (service step context))
(defgeneric workflow-execute-activity (service activity context))
(defgeneric workflow-transition-state (workflow to-state &key reason expected-version context))
(defgeneric workflow-transition-step-state (step to-state &key reason expected-version context))
(defgeneric workflow-compensate (service workflow-id reason context))
(defgeneric workflow-classify-recovery (service workflow recovery-context))
(defgeneric workflow-reconcile (service workflow recovery-context))
(defgeneric workflow-recover (service workflow-id recovery-context))
```

Durable steps persist state through `:persistence-service`; each step/activity
engine boundary follows `pending -> claimed -> starting -> executing ->
result-recorded -> committed` with a durable step result persisted before
dependent steps become executable. Activities are dispatched through
`:workflow/activity-dispatch` Effects with stable logical idempotency key
(`workflow-id + step-id + logical-operation-id`, excluding attempt ID);
handlers register by activity type (Agent Run, Tool, Execution, Lisp function,
sub-workflow, approval, timer, signal, external event). Exactly-once external
side effects are never assumed: at-least-once dispatch + idempotency/reconcile
+ explicit `:indeterminate` state + compensation rules apply. Workflow approvals
use `:security-manager` approval services/governance and durable approval
records; timers/signals are persisted and restored during recovery. Workflow
recovery pipeline classifies `:safe-to-resume`, `:safe-to-retry`,
`:wait-for-signal`, `:reconcile-required`, `:manual-intervention-required`,
`:terminal-failure`, revalidating current security/policies and never
bypassing them.

Workflow event contracts include `:workflow/created`, `:workflow/ready`,
`:workflow/started`, `:workflow/waiting`, `:workflow/resumed`,
`:workflow/step-scheduled`, `:workflow/step-started`, `:workflow/step-completed`,
`:workflow/step-failed`, `:workflow/step-retry-wait`,
`:workflow/step-indeterminate`, `:workflow/completed`, `:workflow/failed`,
`:workflow/cancelled`, `:workflow/compensating`, `:workflow/compensated`,
`:workflow/manual-intervention-required`, `:workflow/timer-fired`,
`:workflow/signal-received`, plus durable event-store records and outbox
dispatch.

### 7.3 Tools contract

Tool definitions are separate from providers/bindings and carry stable tool id,
version, input/output schema, operation contract, error contract, timeout,
side-effect class (`:read-only`, `:local-write`, `:external-write`,
`:financial`, `:destructive`, `:administrative`), idempotency class
(`:idempotent`, `:idempotency-key-supported`, `:non-idempotent`, `:unknown`),
required capabilities, security profile, and metadata. Provider bindings
record tool id/version, provider id/version, contract hash, status, and config
reference; selection respects health, policy, isolation, and data-residency
constraints and never relaxes security for cost/latency.

```lisp
(defgeneric tool-registry-register (registry definition &key provider context))
(defgeneric tool-registry-find (registry tool-id &key version context))
(defgeneric tool-registry-list (registry &key capability side-effect context))
(defgeneric tool-provider-register (registry provider &key context))
(defgeneric tool-provider-bind (registry tool-id provider-id &key configuration context))
(defgeneric tool-provider-select (registry tool-id &key constraints context))
(defgeneric tool-provider-health (provider))
(defgeneric tool-executor-execute (executor tool-call &key context))
```

Every invocation submits a `:tool/execute` Effect whose handler performs schema
validation/coercion, resolves definition/binding/provider, runs authorization
and approval policy, enforces timeout/cancellation/output bounds, executes the
provider inside the guarded pipeline, stores oversized outputs via
`:artifact-service`, and emits `:tool/invocation-started`,
`:tool/invocation-completed`, `:tool/invocation-failed`, and
`:tool/approval-required` events with run/tool-call/correlation metadata.
Built-ins/integrations/plugins cannot bypass `:tool-executor` and may not write
directly to registries outside Scope-owned registration.

### 7.4 Skills contract

Skill definitions carry id, version, name/description, instructions,
preconditions, required/recommended tools/workflows, input/output schemas,
constraints, quality criteria, failure handling, security requirements, and
package/integrity metadata. Skill packages may depend on plugin packages;
capability bundles group skills/tools/workflows without granting permission.
Skill loading validates version/status/integrity/dependencies/compatibility,
resolves references, checks capability requirements, and builds a bounded
`skill-context`; instructions are injected as reference segments with source
markers and untrusted-content marking under context budgets. Skill selection
records provenance and never executes code itself.

```lisp
(defgeneric skill-registry-register (registry definition &key context))
(defgeneric skill-registry-find (registry skill-id &key version context))
(defgeneric skill-catalog-select (catalog request context))
(defgeneric skill-catalog-load (catalog skill-id &key budget context))
(defgeneric skill-context-build (skill &key tools workflows constraints context))
(defgeneric skill-packager-install (packager package &key approval context))
(defgeneric skill-packager-uninstall (packager package-id &key context))
```

Skill event contracts: `:skill/registered`, `:skill/activated`,
`:skill/deprecated`, `:skill/selected`, `:skill/loaded`, `:skill/rejected`,
`:skill/package-installed`, `:skill/package-removed`. Skills and tool
definitions remain in their existing registries; there is no parallel
marketplace/runtime registry. External packages require trust/signing,
authorization, and OS-isolation boundaries when they contain executable code.

## 8. Implementation Order and Acceptance

Phase 2 implementation should follow the contract dependencies:

1. Kernel-facing Run Manager protocol/value objects/state machine/events and
   domain base modules (`ailh-workspace`, `ailh-task`, artifact service in
   `ailh-content`). **Implemented in M37** (`ailh-agent-protocol` Run
   contracts, `ailh-agent-runtime` Run Manager, `ailh-workspace`/`ailh-task`
   domains, and `:artifact-service` in `ailh-content`; legacy
   `:agent-manager` and the old agent systems were removed in M37A).
2. Model gateway/context controller contracts and Effect handlers; replace
   baseline Run state in `ailh-agent-runtime` and context bridge integration.
   **Implemented in M37A** (`:model/complete`/`:model/stream-open` Effects,
   request/stream lifecycle events, observability usage/cost aggregation, and
   persistence/outbox codecs; multimodal media limits remain follow-up).
3. Isolation provider protocol and execution backend registry/service split;
   adapt execution adapters to isolation sessions and effect boundaries.
4. Persistence service contracts (`event-store`, outbox, checkpoints,
   definition snapshots, leases) and recovery/undo contracts. **Persistence
   portion implemented in M38A (RFC-0015 Refactored)** with memory/file/
   PostgreSQL/SQLite providers, owning-domain codecs/snapshots, transactional
   outbox dispatcher, and conformance tests; RFC-0028 recovery/undo contracts
   remain M44.
5. Workflow durable engine/activity dispatch and tool provider/executor/skills
   integration; migrate built-ins/integrations to provider contracts.

Status note: step 1 is implemented by M37 (RFC-0007/0009/0010), the
RFC-0006 model gateway/Effect/event/accounting boundary by M37A (Refactored in
0.5.0; non-blocking multimodal conversion/media-limit hardening is tracked in
the RFC-0006 gap matrix), the RFC-0015 persistence substrate by M38A
(Refactored), and RFC-0023 identity/trust by M38 (Refactored for the 0.6.0
identity/trust scope; RFC-0024 governance remains). Release `0.7.0`
synchronizes `VERSION`, release notes, README, architecture, and contract
inventories with these implementations; M48A and M48 implement RFC-0021
workflow/tool/skill adaptation (`:workflow-service`, `:tool-provider-registry`,
versioned skill/tool definitions, discovery/selection, capability composition,
marketplace signing/trust, and guarded package lifecycle); execution/isolation
and RFC-0028 recovery/undo remain pending as tracked in the roadmap and
[RFC refactor status](roadmap.md#rfc-refactor-status). Each contract work
package must add offline contract tests for:

- service lifecycle/resolution/replacement neutrality and missing-service
  fail-closed behavior;
- state transition validation, terminal immutability, cancellation/deadline
  propagation, Scope cleanup, and supervisor failure isolation;
- event payload schema validation, correlation/causation, outbox durability
  boundary, duplicate-delivery idempotency, and no reliance on in-memory
  ordering;
- Effect pipeline authorization/policy/cancellation/deadline/audit ordering
  and prohibition of direct provider/backend/tool/execution bypass;
- schema validation/serialization round-trips, optimistic concurrency, stable
  ID references, migration/upcasting, and retention/delete rules;
- fail-closed security boundaries (untrusted skill/tool content, missing
  isolation level, unauthorized protected provider, expired lease, unknown
  external outcome, revoked capability after restore);
- deterministic replay/recovery without re-executing model/tool/external side
  effects and explicit indeterminate/partial-recovery outcomes.
