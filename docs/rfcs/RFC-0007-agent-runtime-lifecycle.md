# RFC-0007: Agent Execution Runtime and Run Lifecycle

| Field | Value |
| --- | --- |
| RFC | 0007 |
| Title | Agent Execution Runtime and Run Lifecycle |
| Status | Accepted |
| Implementation | Refactored |
| Category | Agent Runtime Execution Substrate |
| Version | 1.1.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0006 |
| Related RFCs | RFC-0008, RFC-0009, RFC-0010, RFC-0011, RFC-0014, RFC-0022, RFC-0023, RFC-0024, RFC-0028 |

---

## 1. Abstract

This RFC defines the Agent Execution Runtime and Run Lifecycle of AILisp
Harness: the lower-level execution substrate for running bounded Agent
executions (Runs) on top of the kernel and composition contracts of
RFC-0002–RFC-0005.

It owns the Run contract and authority:

1. Run identity, value model, execution steps, and bounded outcome.
2. Run Manager and the canonical Run state machine/transitions.
3. Run lifecycle operations and finalization/cleanup.
4. Run Context/Scope/cancellation binding and execution limits.
5. The replaceable Agent Loop service contract.
6. Run-level events, failures, conditions, and persistence boundaries.

Agent Definitions, model context assembly/snapshots, default Agent Loop
orchestration behavior (response processing, model/tool cycles, handoff,
middleware), and Agent Runtime integration are specified by RFC-0009 and
build on this RFC. Session, Workspace, Task, and Artifact domains are specified
by RFC-0010. This RFC defines no Kernel dependency on Agent capabilities; the
execution runtime is implemented as a plugin/plugin composition.

## 2. Design Principles

1. **Runtime Independence:** Agent execution MUST remain independent of Kernel
   implementation; the Kernel MUST NOT import or require Agent modules.
2. **Explicit Execution:** Every bounded Agent execution MUST be represented by
   a Run with explicit identity, lifecycle, Context, Scope, and outcome.
3. **Sole Lifecycle Authority:** `:run-manager` is the sole authority for Run
   state transitions and finalization.
4. **Replaceable Agent Loop:** Agent Loop implementations MUST be replaceable
   through a stable service contract without modifying Run Manager or Kernel.
5. **Controlled External Operations:** Model, tool, storage, and external
   operations MUST pass through Effect, service, and governance boundaries.
6. **Bounded Execution:** Every Run MUST have explicit limits and termination
   conditions.
7. **Observable Execution:** Transitions, steps, failures, and outcomes MUST be
   traceable through typed events and audit metadata.
8. **Structured Cancellation and Failure Isolation:** Cancellation MUST
   propagate through managed execution components; one Run failure MUST NOT
   silently terminate unrelated Runs.

## 3. Scope and Authority

### 3.1 In Scope

Run value objects and identities; Run Manager; Run lifecycle states and
transitions; lifecycle operations and APIs; Run Context/Scope binding;
Run-level cancellation/timeout/limits; Agent Loop service interface and
replaceability; run-level execution pipeline; Run lifecycle events; Run failure
handling/cleanup; Run Manager persistence/outbox boundary; Run acceptance
criteria.

### 3.2 Out of Scope

| Area | Authoritative RFC |
|---|---|
| Kernel Context, Scope, Fiber, Effect, Service/Event primitives | RFC-0002, RFC-0003, RFC-0004 |
| Profiles, Bundles, Composition Manager, configuration precedence | RFC-0005 |
| Model Gateway, provider protocol, model request/response IR | RFC-0006 |
| Agent Definition/Registry, model Context assembly/snapshots/compaction, default Agent Loop orchestration, response/tool-cycle/handoff/middleware behavior | RFC-0009 |
| Plugin package format/Plugin Manager; lifecycle semantics | RFC-0008 / RFC-0003 |
| Session, Workspace, Task, Artifact domains | RFC-0010 |
| Multi-Agent orchestration and delegation policies | RFC-0011 |
| Tool/skill definitions and marketplace contracts | RFC-0022 |
| Identity, authorization, governance policy lifecycle | RFC-0023, RFC-0024 |
| Checkpoint/undo/recovery semantics and durable storage format | RFC-0015, RFC-0028 |

This RFC treats an Agent Definition as an immutable definition identity/version
resolved through the `:agent-registry` service boundary; the full definition
content and registration contract belong to RFC-0009. This allows Run Manager
and Run lifecycle to be specified, implemented, and tested independently with
test/alternate loop implementations.

## 4. Core Execution Concepts

The runtime MUST distinguish the following concepts:

| Concept | Responsibility | Owner |
|---|---|---|
| Agent | Identity/definition of an executable entity | Definition contract RFC-0009; Run binds agent id/version |
| Run | One bounded execution instance of an Agent | RFC-0007 |
| Execution Step | One logical step within a Run | RFC-0007 |
| Model Invocation | One interaction with a model provider | RFC-0007 identity/trace; protocol RFC-0006; orchestration RFC-0009 |
| Tool Invocation | One requested tool operation | RFC-0007 identity/trace; guarded contract RFC-0003/RFC-0022; orchestration RFC-0009 |
| Run Context | Kernel Context binding for one Run execution | RFC-0007 binding; primitives RFC-0002/0003 |
| Run Scope | Kernel Scope owning Run resources | RFC-0007 binding; primitives RFC-0002/0003 |
| Run Result | Final immutable outcome and result references of a Run | RFC-0007 |

Each concept has independent identity and traceability. A Run MAY contain
multiple execution steps, model invocations, and tool invocations. Execution
steps reference their Run and sequence; model/tool invocation records reference
their owning Run/Step and correlation/causation metadata.

## 5. Agent Execution Architecture

The execution runtime is implemented as a plugin or plugin composition (for
example core plugins `:core/run-manager` and `:core/agent-loop`) and consumes
Kernel and capability services through versioned contracts.

```text
+-----------------------------------------------+
|              Agent Definition                 |  (RFC-0009 registry)
+-----------------------------------------------+
|             Agent Execution Runtime           |
|                                               |
| Run Manager | Agent Loop Contract | Control   |  (RFC-0007)
+-----------------------------------------------+
|         Execution Capability Services         |
|                                               |
| Model Gateway | Tool Executor | Context       |  (RFC-0006/0009/0022)
| Security/Policy | Persistence | Events        |
+-----------------------------------------------+
|               Kernel Runtime                  |
|                                               |
| Context | Scope | Fibers | Effects | Services |  (RFC-0002–0004)
+-----------------------------------------------+
```

- `:run-manager` owns Run creation/tracking/transitions/finalization, Run
  Context/Scope/cancellation binding, execution limits, and Run lifecycle
  events.
- `:agent-loop` is a replaceable service implementing the Agent Loop contract;
  the default loop strategy and its model/context/tool orchestration behavior
  are defined by RFC-0009.
- Capability services are resolved from the Context-bound Service Registry and
  invoked through guarded Effects; missing required services fail closed.

The execution runtime MUST NOT introduce mandatory Agent-specific dependencies
into the Kernel and MUST NOT hardcode a provider, model, loop algorithm, or
orchestration strategy.

## 6. Run Lifecycle

### 6.1 Lifecycle States

Every Run MUST follow this canonical lifecycle:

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
|---|---|
| `:created` | `:queued`, `:cancelled` |
| `:queued` | `:starting`, `:cancelled` |
| `:starting` | `:running`, `:failed`, `:cancelled`, `:timed-out` |
| `:running` | `:waiting`, `:finalizing`, `:failed`, `:cancelled`, `:timed-out` |
| `:waiting` | `:running`, `:finalizing`, `:failed`, `:cancelled`, `:timed-out` |
| `:finalizing` | `:completed`, `:failed`, `:cancelled`, `:timed-out` |
| terminal | none |

Terminal states are `:completed`, `:failed`, `:cancelled`, and `:timed-out`.
Terminal Runs are immutable and MUST NOT transition back to active states. A
new execution MUST create a new Run. Illegal transitions signal
`invalid-run-transition` carrying `run-id`, `from`, `to`, and `reason`.

### 6.2 Lifecycle Operations

| Operation | Responsibility |
|---|---|
| Create | Validate Agent definition/version reference, resolve limits/policy, allocate Run/Context/Scope/cancellation identities |
| Queue | Schedule the Run for execution |
| Start | Require `:queued`, resolve required services/`:agent-loop`, initialize execution resources |
| Execute | Run the selected Agent Loop within the Run's Context/Scope/Fiber |
| Suspend | Move `:running` to `:waiting` with explicit wait reason |
| Resume | Return `:waiting` to `:running` after validation/context restoration |
| Cancel | Idempotently request controlled termination and propagate cancellation |
| Finalize | Close Scope, release/cleanup resources, persist result/final event, enter terminal state |

Every transition validates current state and optimistic `version` (when
persisted), is observable, and is recorded with state history/event metadata.
Duplicate finalization returns the existing result only when the outcome
matches; otherwise it signals `run-already-finalized`.

### 6.3 Wait, Cancellation, Timeout, and Finalization Semantics

- **Suspend/Resume:** `suspend-run` transitions `:running` to `:waiting` with
  `run-wait-reason` (for example `:operator-suspended`); `resume-run` returns
  `:waiting` to `:running`. Wait reasons include approval, external signal,
  timer, backpressure, and dependent Run.
- **Cancellation:** `cancel-run` is idempotent. It sets the Run cancellation
  token, propagates cancellation to child Runs/Fibers/Scopes, records the
  request, and moves active Runs to `:finalizing` (or directly `:cancelled`
  from `:created`/`:queued`). Terminal outcome MUST be `:cancelled`.
- **Timeout:** Deadline expiry cancels remaining work and finalizes with
  `:timed-out`; external side effects are not automatically retried.
- **Finalization:** `finalize-run` enters `:finalizing`, closes the Run Scope,
  cancels/joins child Fibers, releases resources in reverse order, persists the
  result/terminal event through persistence/outbox when configured, and clears
  active tracking in an `unwind-protect` boundary. Event delivery failure is
  reported but cannot reopen a terminal Run.

## 7. Run Manager

The Run Manager (`:run-manager` service) owns Run creation, lookup, scheduling
coordination, state transitions, cancellation/timeout, active Run tracking,
result reporting, and Run-level cleanup. It MUST validate agent identity/version
through the `:agent-registry` service boundary and resolve effective limits from
Agent/Profile/Policy/Run inputs (most restrictive policy wins).

Run Manager responsibilities:

- allocate unique Run identity and immutable `run-request`/definition snapshot;
- allocate/attach Run Context, Run Scope, and cancellation signal;
- enforce the Run state machine and prevent duplicate finalization;
- coordinate scheduling/queue and resolve the `Available` `:agent-loop` service;
- supervise loop execution in a managed Fiber, isolating Loop failures to the
  Run and reporting them through supervisor diagnostics and Run state;
- coordinate suspend/resume/cancel/timeout and finalization cleanup;
- persist Run records/results and emit lifecycle events via RFC-0004 contracts
  and persistence/outbox boundaries.

Run persistence MAY be delegated to persistence/event-store plugins; Run Manager
must not depend on a concrete database. The Run Manager MUST NOT own Agent
Definition registration, Context Snapshot assembly, or default model/tool
orchestration algorithms (RFC-0009).

## 8. Agent Loop Contract

The Agent Loop is a replaceable service (`:agent-loop`) invoked by Run Manager
for a Run. The service contract includes conceptual operations:

```lisp
(agent-loop-initialize loop run)
(agent-loop-step loop run)
(agent-loop-continue-p loop run step result)
(agent-loop-cancel loop run condition)
(agent-loop-finalize loop run outcome result)
```

Run Manager owns Run state transitions; the Agent Loop reports step outcomes
and continuation/termination decisions through the contract and MUST NOT mutate
Run state directly. Loop implementations may use ReAct, tool-calling,
workflow-driven, multi-Agent, or custom Lisp strategies. The default loop and
its context/model/tool/handoff orchestration behavior are defined by RFC-0009;
alternate loop implementations may be provided by plugins without modifying Run
Manager or Kernel.

## 9. Execution Pipeline

A Run follows the Run-level pipeline:

```text
Run Creation (validate identity/limits)
  -> Context/Scope/Cancellation Initialization
  -> Loop Initialization
  -> Execution Step(s) (via Agent Loop contract)
       -> Model/Tool/Effect invocations (orchestrated per RFC-0009/0006/0022)
  -> Result/Continuation Decision
  -> Run Finalization (Scope close, cleanup, persistence, terminal event)
```

Not every Run requires model or tool invocation. Every external operation MUST
pass through the applicable Effect Handler and governance controls; the Run
records step/invocation identities, effects, usage, and errors. Detailed
context assembly, model request/stream handling, tool-call cycle, response
processing, and handoff orchestration are RFC-0009 responsibilities.

## 10. Run Context, Scope, Cancellation, and Limits

Every Run MUST have:

- a unique execution/run identifier and agent identity/definition version;
- a kernel Context bound to services and metadata;
- a dedicated Run Scope owning Run resources;
- a cancellation signal propagated to child Fibers/Runs/Scopes;
- execution metadata and applicable resource/execution limits.

All Run-owned resources MUST be registered with the Run Scope and released on
finalization. Child operations inherit the appropriate Context/cancellation
relationships while remaining isolated from unrelated Runs.

Execution controls MUST include:

| Control | Requirement |
|---|---|
| Timeout | Enforce Run-level deadline and finalize `:timed-out` |
| Cancellation | Explicit idempotent termination request propagated to children |
| Step Limit | Restrict excessive execution steps |
| Invocation Limit | Restrict model/tool invocation counts |
| Resource Limit | Execution resource/token/cost/output constraints |
| Concurrency Limit | Control simultaneous Runs |
| Policy Check | Enforce applicable security/governance policy |

Limits MAY be configured at Agent, Profile, Policy, or Run level; more
restrictive governance policy takes precedence. Limit violation signals
`run-limit-exceeded` and finalizes with `:failed` (`:limit-exceeded`) except
deadline expiry (`:timed-out`). `run-counters` records turns, steps, model/tool
invocations, tokens, cost, output bytes, and child count.

## 11. Model and Tool Invocation Boundary

Run Manager/Execution Runtime MUST NOT call providers or execute tools directly.
Model access MUST use the RFC-0006 Model Gateway contract through guarded
Effects (for example `:model/complete`/`:model/stream-open`); tool execution
MUST use the centralized guarded Tool Executor/Effect contract (RFC-0003,
RFC-0022, RFC-0009 reference orchestration). Authorization, policy, approval,
sandbox, timeouts, cancellation, and output bounds MUST NOT be bypassed.

Every model/tool invocation MUST be independently identifiable and traceable
to its parent Run/Step with provider/model or tool identity, request/response
references, usage, latency, errors/retries, and correlation metadata. Sensitive
prompts/credentials/tool results follow data-protection and redaction rules.

## 12. Events, Observability, and Persistence Boundaries

Run state transitions and execution steps MUST publish typed events through the
RFC-0004 Event System and registered event catalog. Every event uses the
standard envelope (id, type, version, source, timestamp, correlation id,
optional causation id, validated payload) and includes Run/agent identity,
state, and optional session/task/workspace references.

Representative Run lifecycle event contracts:

| Event type | RFC name | Key payload fields |
|---|---|---|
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

Transitions and durable aggregate events MUST be committed atomically through
persistence/event-store/outbox when a persistence service is configured; the
kernel event is emitted after commit. Kernel event delivery is process-local,
best-effort, non-persistent, may duplicate async/retry, and guarantees no global
ordering. Durable Run records/results/events use persistence/event-store
services (RFC-0015/RFC-0028); Run Manager persists Run state/results and keeps
Run records separate from Agent Definition/Context Snapshot/Session/Workspace/
Task domain records. Runtime diagnostics expose execution traces, metrics, and
structured logs for Run/Step/model/tool invocations; sensitive data is redacted.

## 13. Failure Handling, Conditions, and Cleanup

Run Manager MUST distinguish model invocation failures, tool execution
failures, policy/authorization violations, Agent Loop failures, resource
exhaustion, cancellation, and timeout. Recoverable failures MAY trigger bounded
retry/continuation policy; retries MUST NOT automatically repeat non-idempotent
external operations. Unrecoverable failure transitions the Run to `:failed` and
triggers cleanup/finalization. Loop failures are isolated to their Run and
reported through supervisor diagnostics; unrelated Runs continue.

Conditions derive from `run-error` and include `invalid-run-transition`,
`run-not-found`, `run-limit-exceeded`, `run-cancelled`, `run-timed-out`,
`run-already-finalized`, `run-manager-unavailable`, and `run-loop-error`,
carrying `:run-id`, `:reason`, and relevant state/limit context. Suggested
restarts include `cancel-run`, `finalize-run`, and `use-existing-run`; restarts
MUST NOT bypass authorization, governance, budgets, or ownership safety.

Run finalization closes the Scope, cancels/joins child Fibers, releases
effect-handler/plugin resources in reverse order, persists the final result and
event, and clears active Run tracking under `unwind-protect`. Checkpoint/undo/
recovery semantics are defined by RFC-0028 and persistence by RFC-0015; Run
Manager exposes the stable Run identity/state boundary they consume.

## 14. Common Lisp API Requirements

Conceptual Run Manager APIs (names are conceptual, not mandatory signatures):

```lisp
(run-manager-create-run manager request context)
(run-manager-get-run manager run-id context)
(run-manager-list-runs manager &key states agent-id session-id task-id limit context)
(run-manager-queue-run manager run-id context)
(run-manager-start-run manager run-id context)
(run-manager-suspend-run manager run-id &key reason context)
(run-manager-resume-run manager run-id context)
(run-manager-cancel-run manager run-id &key reason context)
(run-manager-finalize-run manager run-id outcome result &key reason context)
(run-manager-run-status manager run-id context)
(run-manager-run-result manager run-id context)
(run-manager-await-run manager run-id &key timeout context)
(run-manager-health manager context)
(run-manager-shutdown manager &key timeout context)
```

The Agent Loop service contract (`agent-loop-initialize`, `agent-loop-step`,
`agent-loop-continue-p`, `agent-loop-cancel`, `agent-loop-finalize`) is
defined in §8. Agent Definition/registry and `define-agent` DSL APIs belong to
RFC-0009/RFC-0014; this RFC provides `define-agent-loop`/loop registration
conceptually. All APIs resolve services through the Context-bound Service
Registry and return explicit results or signal typed conditions.

## 15. Acceptance Criteria

The implementation is compliant when:

1. Agents can execute through the Agent Runtime without Kernel modification.
2. Every execution has a unique Run identity and immutable terminal outcome.
3. Run lifecycle states and transitions are explicitly managed by `:run-manager`; illegal transitions and duplicate finalization are rejected.
4. Agent Loop implementations are replaceable through the service contract without changing Run Manager or Kernel.
5. Every Run has an associated Context, Scope, cancellation signal, and effective limits.
6. Suspend/resume, cancellation, timeout, and step/invocation/resource/concurrency controls work and propagate cancellation.
7. Model and tool invocations are independently identifiable/traceable and pass through Effect/governance boundaries.
8. Run failures are isolated, classified, observable, and trigger cleanup/finalization.
9. Run lifecycle events carry identity/correlation metadata and durable transitions commit atomically with outbox/event-store records where configured.
10. Run persistence/cleanup leaves no active owned resources and does not depend on a concrete provider/database implementation.

## 16. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0002 | Minimal Kernel and Runtime Architecture (Context, Scope, Fiber, Effect, services) |
| RFC-0003 | Plugin lifecycle, Context, Scope, Effects, resource ownership |
| RFC-0004 | Service Registry and Event System contracts |
| RFC-0005 | Profiles, Bundles, Composition Manager, configuration precedence |
| RFC-0006 | Model Gateway and Provider Protocol boundary for model invocations |
| RFC-0009 | Agent Runtime and Context Management; **builds on this RFC** for Run lifecycle/manager/API and owns Agent Definition/Registry, Context Management, default Agent Loop orchestration, model/tool response-handoff behavior |
| RFC-0008 | Plugin packaging/manifest/Plugin Manager for execution runtime core/provider plugins; lifecycle semantics from RFC-0003 |
| RFC-0010 | Session/Workspace/Task/Artifact domains reference Run identity/outcomes |
| RFC-0011 | Multi-Agent orchestration composes child Runs/delegation |
| RFC-0014 | DSL for Agent definitions and Agent Loop registration |
| RFC-0022 | Tool/Skill definitions and guarded execution contracts |
| RFC-0023/RFC-0024 | Agent identity/authorization and governance policy |
| RFC-0028 | Checkpoint/undo/recovery consuming Run lifecycle/state boundaries |

This RFC is the lower execution contract. RFC-0009 MUST NOT redefine Run
states, Run Manager ownership, Run lifecycle events, cancellation/timeout
transitions, or finalization semantics; it consumes and extends them for agent
orchestration and context management.

## 17. Final Principles

AILisp Harness MUST preserve these execution guarantees:

- Agents define behavior; Runs execute behavior.
- Every Run has an explicit lifecycle and bounded execution context.
- Run Manager is the sole Run lifecycle authority.
- Agent Loops remain replaceable.
- Model and tool integrations remain provider-independent and flow through guarded Effects.
- Every Run owns a Context, Scope, cancellation signal, limits, and observable outcome.
- Execution failures and outcomes remain isolated and observable.
- Run finalization reliably releases owned resources.

**An Agent defines what can execute. A Run defines one execution. This RFC defines how that execution is managed; RFC-0009 defines how the Agent Runtime prepares and orchestrates its context, model, tool, and handoff behavior.**

## Implementation status (0.5.0)

RFC-0007 is **Accepted** and **Refactored** in the 0.5.0 release.
`ailh-agent-runtime` owns the canonical Run Manager and default Agent Loop,
legacy agent modules and `:agent-manager` contracts are removed, and model/tool
invocations pass through the Kernel Effect/governance boundaries. Run
lifecycle, limits/timeout/cancellation, persistence/events, and Agent
Definition registry/context handoff behavior are accepted by the offline
runtime contract suites and `./scripts/check.sh`.
