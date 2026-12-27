# RFC-0007: Agent Runtime and Context Management

- **Status:** Draft
- **Architecture:** Modular Monolith implementation layers with All-Plugin Runtime composition
- **Version:** 0.1
- **Date:** 2026-12-22
- **Depends on:** RFC-0001 — AILisp Harness Architecture
- **Depends on:** RFC-0002 — Minimal Kernel and Runtime Architecture
- **Depends on:** RFC-0003 — Plugin Lifecycle, Context, Scope, and Effects
- **Depends on:** RFC-0004 — Service Registry and Event System
- **Depends on:** RFC-0005 — Plugin Composition, Profiles, and Bundles
- **Depends on:** RFC-0006 — Model Gateway and Provider Protocol
- **Depends on:** RFC-0008 — Plugin Packaging and Lifecycle
- **Depends on:** RFC-0009 — Agent Runtime Lifecycle
- **Depends on:** RFC-0010 — Session, Workspace, Task, and Artifact
- **Target Implementation:** Common Lisp / SBCL
- **Object Model:** CLOS
- **Concurrency:** Kernel Fibers/Supervisor/Cancellation (platform default)
- **Persistence:** Persistence service/backend plugins (RFC-0015/RFC-0028)
- **Execution Model:** Explicit bounded Agent Loop over Run/Context/Effects

---

# 1. Abstract

This RFC specifies the Agent Runtime and Context Management capability of
AILisp Harness under the kernel, plugin, service/event, and composition
contracts of RFC-0002–RFC-0005.

Agent Runtime is composed as built-in core plugins (`:core/agent-registry`,
`:core/run-manager`, `:core/agent-loop`, `:core/context*`) and consumes
versioned services and guarded Effects. It does not implement kernel
primitives, model providers, tool execution, persistence, or security policy.

It defines:

1. Immutable Agent Definitions and registry ownership.
2. Run execution boundaries and the replaceable Agent Loop contract
   (lifecycle state ownership belongs to RFC-0009).
3. Kernel Context/Scope/Fiber/cancellation binding for executions.
4. Model context assembly, immutable Context Snapshots, budgets, and compaction.
5. Provider-neutral model invocation and streaming consumption.
6. Guarded tool-call orchestration through the Tool Runtime service.
7. Handoff/delegation, execution budgets, and cooperative interruption.
8. Checkpoint/recovery integration boundaries with persistence (RFC-0015/0028).
9. Typed event publication and execution observability.
10. Agent/context middleware, conditions, and testing requirements.

The Agent Runtime MUST consume RFC-0006 provider-neutral interfaces and MUST
NOT depend on provider-specific payloads. External capability execution MUST
go through the guarded Tool Runtime/Effect pipeline and MUST NOT execute
arbitrary commands directly. The implementation is an in-process SBCL/CLOS
runtime with replaceable capability/plugin composition, while preserving a
clean boundary for future external workers.

---

# 2. Goals

The Agent Runtime MUST provide:

- Explicit Agent definitions.
- Explicit Agent and Task lifecycle management.
- A reusable Agent execution loop.
- Context assembly from messages, instructions, tools, memory, and task state.
- Model Gateway integration.
- Streaming response consumption.
- Tool-call orchestration.
- Tool authorization integration.
- Multi-turn reasoning and execution.
- Execution budgets and termination conditions.
- Agent-to-Agent delegation.
- Task interruption and cancellation.
- Execution checkpoints.
- Recovery after process or worker failure.
- Structured errors and recoverable conditions.
- Execution tracing and observability.

The architecture SHOULD support:

- Persistent Agent sessions.
- Multiple concurrent Agents.
- Hierarchical Agent delegation.
- Dynamic Agent configuration.
- Context compression and summarization.
- Memory retrieval.
- Human approval and intervention.
- Different execution backends.
- Long-running tasks.
- Interactive REPL-based Agent development.

---

# 3. Non-Goals

The Agent Runtime is not responsible for:

- Provider-specific model communication.
- Model protocol serialization.
- Provider authentication.
- Actual Tool implementation.
- Long-term Memory storage implementation.
- Arbitrary shell command execution.
- Container lifecycle management.
- Distributed scheduling.
- GPU scheduling.
- Model training.
- Model fine-tuning.

These responsibilities belong to other subsystems.

The Agent Runtime coordinates these components through explicit interfaces.

---

# 4. Architectural Principles

## 4.1 Agent Definition, Run, and Task Are Separate

An Agent Definition is an immutable declarative record. A Run is one bounded
execution of an Agent Definition and is lifecycle-owned by `:run-manager`
(RFC-0009). A Task is a unit of work owned by the task domain (RFC-0010). A
Task MAY spawn multiple Runs; a Run failure does not automatically fail its
Task; closing a Session or archiving a Workspace does not delete Runs or Tasks.

## 4.2 Kernel Context and Model Context Are Distinct

Every managed execution has an explicit kernel Context (RFC-0002/0003) carrying
identity, parentage, Scope, service-registry binding, cancellation signal, and
trace/correlation metadata. Model context is a separately assembled prompt
projection built for one model invocation and frozen into an immutable Context
Snapshot. Kernel Context is never an unrestricted key/value dependency services
locator; services resolve only through its bound registry.

## 4.3 Services and Guarded Effects Only

Agent Runtime modules depend on versioned service contracts and the Effect
pipeline, never on concrete plugin classes. Model calls, tool execution,
persistence, execution backends, and high-risk operations cross policy and
authorization boundaries; failures are typed and observable.

## 4.4 Explicit, Bounded Control Flow

The Agent Loop is an explicit state machine, not unbounded recursive model
invocation. Every step, model call, tool call, context update, handoff, and
termination is bounded by turn/token/time/output limits and emits structured
events.

## 4.5 Cooperative Interruption and Scoped Ownership

Every execution is interruptible through kernel cancellation signals and
supervised Fibers. Pause/cancel is cooperative at defined safe points; every
Run owns a Scope whose resources are cleaned up in reverse order on
finalization. Arbitrary thread termination is prohibited.

## 4.6 Durable State Is Separate from Image State

Live execution state, model context snapshots, session history, durable events,
checkpoints, and external side-effect records are distinct concepts. Recovery
uses persisted boundaries, validates authorization and composition, and never
assumes that an SBCL image or an uncertain external side effect is durable.

---

# 5. High-Level Architecture

The bootstrap host and RFC-0005 Composition Manager assemble the effective
plugin tree. Profiles select capabilities through canonical `:configuration`,
`:bundles`, `:plugins`, and optional `:governance` sections; plugin activation
follows kernel service dependencies. Agent Runtime is a set of built-in core
plugins consuming kernel Context, Scope, Fiber, Effect, Service Registry, and
Event Dispatcher contracts.

```text
Application / Host Modes
        |
Composition (RFC-0005) -> Plugin Manager (RFC-0003/0008)
        |
Agent Runtime core plugins
  :core/agent-registry   :core/run-manager   :core/agent-loop
  :core/context*         :core/model-gateway  :core/tool-executor
        |
Kernel contracts: Context | Scope | Fiber | Effect | Services | Events
        |
Capability/Provider plugins: model providers, tool/integration, persistence,
execution backends, observability, security, session/domain services
```

- `:core/agent-registry` stores immutable Agent Definitions and versions.
- `:core/run-manager` owns Run identity, state transitions, limits, Context,
  Scope, cancellation, and event ordering (RFC-0009).
- `:core/agent-loop` is replaceable and executes steps through service/Effect
  contracts.
- `:context-controller` assembles prompt context and immutable snapshots from
  configured sources using `ailh-context`/`ailh-context-bridge`.
- `:model-gateway`, `:tool-executor`, `:security-manager`, `:persistence-service`
  and domain services are resolved through the bound Service Registry; missing
  required services fail closed.

---

# 6. Package Organization

Agent Runtime is implemented by explicit one-way ASDF modules and published as
core plugins; packages are implementation boundaries, not service lookup
mechanisms. The target ownership is:

| Module/system | Responsibility |
|---|---|
| `ailh-agent-protocol` | Stable `:agent-registry`, `:run-manager`, `:agent-loop`, `:context-controller` contracts, values, events, and conditions |
| `ailh-agent-runtime` | Agent definitions/registry, Run Manager default implementation, replaceable default loop, handoff/delegation orchestration, run limits, persistence integration |
| `ailh-agent-codec` | Agent/run event and record codec contracts |
| `ailh-context` | Prompt sections/registry, instruction loading, budgets, compaction/spill policy, Context Snapshot and provenance models |
| `ailh-context-bridge` | Session/event context sources and `:context-controller` implementation |
| `ailh-session`, `ailh-workspace`, `ailh-task`, `ailh-content` | Domain models/services for Session, Workspace, Task, and Artifact/Content ownership (RFC-0010) |
| `ailh-llm`, `ailh-llm-providers` | Provider-neutral model protocol/gateway and provider adapters |
| `ailh-tools`, `ailh-security`, `ailh-persistence` | Guarded tool execution, policy/authorization, durable state services |
| `ailh-kernel`, `ailh-platform`, `ailh-foundation` | Context/Scope/Fiber/Effect/Service/Event contracts and runtime primitives |
| `ailh-boot`, `ailh-services`, `ailh-application`, `ailh-protocols`, `ailh-control`, `ailh-cli` | Composition/host facades and thin consumers; never imported by capability modules |

Dependencies are one-way: capability modules depend on kernel/platform/foundation
and public protocol contracts; they never depend on host/control/CLI packages or
concrete provider implementations. Circular dependencies are prohibited. Each
capability publishes/consumes versioned services and is configured through its
plugin descriptor/row, not through arbitrary Context keys.

---

# 7. Core Domain Model

## 7.1 Agent Definition

An Agent Definition is an immutable, versioned registry record describing how
a Run should execute. It contains identity (`id`, `name`, `description`),
instructions/system prompt, model/provider policy references, tool and skill
references, context/execution/handoff policies, limits, middleware/hook
declarations, and metadata. Modifications create a new version; Runs record the
exact definition/version snapshot they execute.

## 7.2 Run

A Run is one bounded execution of an Agent Definition (RFC-0009). It carries a
unique run id, agent id/definition version, session/workspace/task references,
lifecycle state, Context and Scope ids, cancellation signal, limits/counters,
step list/result references, timestamps, and metadata. The `:run-manager`
service is its sole lifecycle authority; terminal Runs are immutable and new
execution creates a new Run.

## 7.3 Session, Workspace, Task, and Artifact

These domains belong to RFC-0010:

- **Session** groups related Runs, Tasks, messages, and participant metadata.
- **Workspace** owns tenant/resource references and access/retention metadata.
- **Task** represents a unit of work with objective, dependencies, completion
  criteria, assigned Runs, and result/artifact references.
- **Artifact** records versioned content references, provenance, integrity, and
  retention metadata in the content domain (`ailh-content`).

Runs do not own these records, and domain lifecycles are independent from Run
lifecycle.

## 7.4 Kernel Context and Scope Binding

Every managed execution has a kernel Context (RFC-0002/0003) with runtime id,
execution/run id, parent context, plugin identity, active Scope reference,
cancellation signal, and trace/correlation metadata. Context lifetime is bounded
by the Run; child executions inherit relevant metadata/cancellation while
remaining isolated from unrelated executions. Services resolve only through the
Context's bound Service Registry; arbitrary context-key dependency injection is
prohibited. Scope owns resources (fibers, subscriptions, service registrations,
handles, cleanup handlers) and guarantees deterministic reverse-order cleanup;
Context never implicitly grants authorization.

---

# 8. Run Lifecycle and Execution Binding (RFC-0009)

Agent Definitions have no runtime lifecycle. Run lifecycle is owned exclusively
by `:run-manager`:

```text
:created -> :queued -> :starting -> :running
                                      +-> :waiting -> :running
                                      +-> :finalizing -> :completed
                                                           :failed
                                                           :cancelled
                                                           :timed-out
```

- Allowed targets follow RFC-0009; terminal states have no outgoing
  transitions.
- Every transition is persisted with its aggregate event atomically through
  the persistence/outbox boundary when enabled.
- `start-run` resolves services and creates the Run Context and Scope; the
  configured `:agent-loop` executes bounded steps.
- `suspend-run`/`resume-run` use `:waiting` for operator suspension, approvals,
  external signals, timers, backpressure, or dependent Runs.
- `cancel-run` is idempotent, sets the cancellation signal, propagates to child
  Runs/Fibers/Scopes, and finalizes with `:cancelled`.
- `finalize-run` closes the Scope, cancels/joins child Fibers, releases
  resources in reverse order, persists the result/terminal event, and clears
  active tracking under `unwind-protect`.

Invalid transitions signal `invalid-run-transition`; limit/deadline failures
finalize with typed `run-limit-exceeded`/`run-timed-out` outcomes.

---

# 9. Task Domain (RFC-0010)

A Task is a unit of work owned by `ailh-task` (or the future task service), not
by an Agent or Run. It records objective, description, owner/assignee,
requirements, dependencies, completion criteria, assigned Run ids, result and
artifact references, retry policy, version, and metadata.

```text
:created -> :pending -> :ready -> :running
                                  +-> :completed
                                  +-> :failed
                                  +-> :cancelled
                                  +-> :blocked -> :ready
```

- Task dependencies form a DAG; cycles signal `task-dependency-cycle`.
- `:failed`/`:cancelled` may reopen to `:ready` only under explicit retry
  policy; `:completed` is terminal.
- Completion requires all completion criteria; a Run failure does not
  automatically fail the Task.
- A Task may have multiple Runs; Run results/artifacts are referenced by
  identity rather than mutating Task history.
- Domain state transitions validate version and authorization and persist
  through domain repositories/outbox.

---

# 10. Agent Registry and Run Manager API

Agent Runtime exposes services through versioned contracts; consumers resolve
them from the Context-bound Service Registry and never construct concrete
implementations directly.

```lisp
;; :agent-registry
(register-agent-definition registry definition context)
(get-agent-definition registry agent-id &key version context)
(list-agent-definitions registry &key context)
(register-agent-definition-version registry definition context)

;; :run-manager
(create-run manager request context)
(get-run manager run-id context)
(list-runs manager &key states agent-id session-id task-id context)
(queue-run manager run-id context)
(start-run manager run-id context)
(suspend-run manager run-id &key reason context)
(resume-run manager run-id context)
(cancel-run manager run-id &key reason context)
(finalize-run manager run-id outcome result &key reason context)
(run-status manager run-id context)
(run-result manager run-id context)
(await-run manager run-id &key timeout context)
```

Run creation validates the Agent Definition/version, tenant/principal
authorization, limits, and referenced domain records, then produces a
`:created` Run. Lifecycle operations are idempotent where specified and signal
typed `run-error` conditions with run id, reason, and state context.

---

# 11. Agent Loop

## 11.1 Purpose

The Agent Loop is a replaceable service (`:agent-loop`) invoked by
`:run-manager` to execute bounded Run steps. It coordinates explicit model
context assembly, model calls, response interpretation, guarded tool calls,
context updates, and termination evaluation. It MUST NOT own Run state
transitions directly, call providers or tools directly, or recurse without
bound.

## 11.2 Loop State

The loop state tracks step number, model-call count, tool-call count, last
response reference, termination reason, status, budget counters, and metadata.
Run counters also record tokens, cost, output bytes, elapsed time, and child
counts. Limits from policy/Agent Definition/Profile compose with the most
restrictive value winning.

## 11.3 Contract and Effect Boundary

```text
start Run step
  -> check cancellation/deadline/budget
  -> assemble Context Snapshot via :context-controller
  -> submit :model/complete or :model/stream-open Effect
  -> interpret normalized response
  -> if tool calls: submit :tool/execute Effects
  -> append results/update Run step state
  -> checkpoint/emit events
  -> continue | finalize | wait
```

- Model and tool operations are submitted as guarded Effects (`:model/complete`,
  `:model/stream-open`, `:tool/execute`); the loop never calls providers or
  executors directly.
- Context is assembled through `:context-controller` from immutable Run
  snapshots, Session projections, Workspace instructions, Skill selections,
  Memory retrieval, and tool definitions; each segment records provenance and
  untrusted-data marking.
- Streaming consumption is incremental and normalized; partial output is never
  treated as a completed assistant message or executable tool call.
- Termination occurs on final response acceptance, cancellation, deadline
  expiry, budget exhaustion, step/turn limit, context limit, unrecoverable
  error, policy suspension, or controlled handoff; every termination records a
  typed reason.
- Safe points check cancellation before context assembly, model invocation,
  stream consumption, tool authorization/invocation, response processing,
  handoff, and checkpoint commit.

---

# 12. Response Processing

Agent Runtime interprets normalized Model Response values from RFC-0006 and
distinguishes assistant text, tool calls, refusal, structured output,
multimodal output, incomplete output, and provider errors.

The response processor produces a typed decision:

```lisp
(:continue :completed :waiting :handoff :failed)
```

Decisions are generated by Agent Runtime logic, never inferred solely from
provider finish-reason strings. A model response with assistant text does not
automatically complete a Run: completion follows the Agent Definition and
execution policy, and the completion decision is recorded as Run metadata and
emitted as a typed event.

---

# 13. Context Management

## 13.1 Boundary

Context Management constructs the exact prompt input for one model invocation
and is provided by `:context-controller` using `ailh-context` and
`ailh-context-bridge`. It is distinct from the kernel Context (identity,
Scope, service binding, cancellation, tracing). It MUST NOT call a model
provider or mutate Session/Task records directly.

## 13.2 Context Snapshot and Segments

An `agent-context` is an intermediate assembly object; once frozen it becomes
an immutable `context-snapshot` containing:

- snapshot id, run/session references, version;
- ordered segments with source, kind, content, optional reference, token cost,
  priority, and untrusted-data marking;
- assembled prompt/messages and tool definitions;
- token estimate and provenance;
- metadata and creation timestamp.

Every model request MUST reference the snapshot used to construct it, enabling
reproducibility, debugging, and recovery. Original messages remain recoverable
through Session history/persistence.

## 13.3 Assembly Pipeline and Sources

The assembly order is deterministic: system instructions, developer
instructions, agent instructions, task-specific context, conversation history,
retrieved memory, tool definitions, artifact references, then policy/window
projection. Tool definitions are supplied through the model request's `tools`
field rather than embedded as ordinary text where supported.

Context sources implement a common contract with name, priority, required flag,
and policy; sources are registered/configured through plugin/row configuration
rather than Context keys. Deterministic ordering is required. A failed optional
source MAY be skipped with an observable warning; a failed required source MUST
prevent the model request. Retrieved memory, web/MCP/tool output, uploaded
files, and skill content are untrusted data and MUST NOT override system,
developer, or runtime policy.

## 13.4 Window, Compaction, and Provenance

The Context Window Manager enforces the selected model's limits and reserves
capacity for input messages, tool definitions, provider overhead, output
tokens, and safety margin. It distinguishes model context window, available
input budget, estimated input tokens, reserved output tokens, and actual
provider-reported usage; provider-reported usage is authoritative after a
request completes.

Compaction supports sliding window, policy truncation, summarization,
tool-result compaction, and memory-reference substitution. It preserves system
and developer instructions, current task requirements, pending tool calls and
matching results, security/authorization metadata, and required structured
data; summaries are new Message IR entries with provenance, and unresolved tool
calls MUST NOT be silently removed. Large tool output spills to content/artifact
references with bounded inline previews.

Each segment records source type/id/revision, retrieval timestamp, inclusion
reason, trust classification, and token estimate for debugging/evaluation.

---

# 14. Model Gateway Integration

Agent Runtime/Context/Workflow code MUST NOT invoke a provider or gateway
directly. It constructs an RFC-0006 Model Request from an immutable Context
Snapshot and submits a `:model/complete` or `:model/stream-open` Effect. The
`:core/model-gateway` plugin registers the matching Effect handler, resolves
policy/budget and the `:model-gateway` service, invokes the gateway, and maps
results/errors to Effect results and typed model events.

Request construction converts snapshot messages into RFC-0006 Message IR,
attaches tool definitions, selects model/provider policy, applies sampling and
output limits, attaches correlation/execution metadata, and preserves required
modalities. The gateway routes/retries/falls back according to policy while
provider payloads, credentials, and transport details remain inside provider
plugins.

Streaming consumption is incremental, bounded, cancelable, and deadline-aware.
The runtime emits normalized stream/model lifecycle events through the event
catalog (`:model/request-*`, `:model/stream-*` with correlation ids, provider,
model, usage, latency, typed errors). If cancellation or timeout occurs, the
stream is cancelled, partial output is marked incomplete (never a completed
assistant message), and audit/checkpoint records capture the interruption.

---

# 15. Tool Execution Cycle

## 15.1 Separation of Responsibilities

Agent Runtime orchestrates tool calls. `:core/tool-registry` owns definitions
and schemas; `:core/tool-executor` owns the centralized guarded execution
pipeline; `:core/security-manager`, `:core/execution-service`, and
`:core/execution-adapters` provide policy/approval and isolated execution.
Every tool call, including built-ins and MCP/LSP integrations, MUST pass
through the `:tool/execute` Effect boundary; no caller may bypass the pipeline.

## 15.2 Pipeline

```text
Model Response -> extract Tool Calls -> validate structure/arguments
  -> check capability/policy -> approval (if required) -> invoke Tool Executor
  -> execute backend -> normalize result -> append Tool Result
  -> audit/checkpoint -> continue Run Loop
```

High-risk tools may require approval. Approval state is explicit
(`:not-required :pending :approved :rejected :expired :cancelled`), bound to
Run/agent/tool-call id/tool name/validated arguments/expiration; argument
changes invalidate approval. A pending approval transitions the Run to
`:waiting` (reason `:approval`) without blocking unrelated work.

## 15.3 Invariants

1. Every tool call has a unique call id; every result references that id.
2. Arguments are parsed and validated/coerced before authorization and
   invocation.
3. Authorization and policy checks happen before invocation and are independent
   of model-generated instructions.
4. Execution respects Run limits, deadlines, timeouts, cancellation, and output
   bounds.
5. Tool errors normalize to typed results/conditions; a failed call is never a
   successful result.
6. Tool calls are not duplicated merely because a model response/checkpoint is
   replayed; uncertain side effects use the persistence operation record.
7. Results are recorded before the next model request.
8. Backend execution follows the execution/isolation contract (RFC-0012/0030).

## 15.4 Parallel Execution

Independent tool calls MAY run concurrently only when policy enables it, using
managed child Fibers within the Run Scope with cancellation propagation and
per-call Context/Scope metadata. Result ordering inserted into Message IR is
deterministic (original call order), side-effect conflicts are policy-controlled,
and cancellation reaches all active calls.

---

# 16. Agent Handoff and Delegation

Handoff/delegation creates child execution through orchestration services and
`:run-manager`; it is a controlled execution transfer, not an ordinary model
tool call. The target has its own identity/definition, Run, Context, Scope,
capabilities, Task reference, budget, and lifecycle. A child Run MUST NOT
inherit parent capabilities implicitly and MUST NOT gain permissions the parent
does not hold.

| Type | Semantics |
|---|---|
| delegate | Parent creates child Run/Task and waits for result |
| handoff | Ownership of designated Task transfers per policy; parent suspends/finalizes; ownership is never duplicated |
| parallel | Parent starts independent child Runs/Tasks and continues; results aggregate per policy |
| consult | Bounded question/subtask result without transferring parent Task ownership |

Handoff uses an explicit transfer object containing messages, task description,
artifact/memory references, allowed capabilities, trust boundaries, and
metadata. Parent private runtime state, credentials, and unrestricted handles
are never transferred.

Handoff state is explicit (`:created :validated :accepted :running :waiting
:completed :failed :rejected :cancelled`); operations validate target/policy,
create child Context/Scope/Run through services, emit typed events with
correlation/causation metadata, and propagate cancellation. The Runtime
enforces maximum delegation depth, child/Run/Task counts, aggregate token/tool
budgets, deadline propagation, capability restrictions, and circular-delegation
prevention. Parent waiting is represented by Run `:waiting`, and child results
are associated with the original Task/Run by identity.

---

# 17. Execution Budget and Termination

Run limits include maximum turns/steps, model calls, tool calls, input/output
tokens, estimated/actual cost, wall-clock deadline, output bytes, and child
count. Run counters record actual usage and elapsed time. Limits from policy,
Agent Definition, and Profile compose with the most restrictive value winning;
exceeding a limit signals `run-limit-exceeded` and finalizes with `:failed`
(`:limit-exceeded`) except deadline expiry, which finalizes with `:timed-out`.

Parent and child Runs have independently enforced budgets; a child budget is
bounded by the remaining parent budget when aggregate enforcement applies.
Every termination records a typed reason (`:completed`, `:cancelled`,
`:timed-out`, `:limit-exceeded`, `:context-limit`, `:error`, `:waiting`,
`:handoff`, etc.) and is persisted with the Run result and event.

---

# 18. Interruption, Pause, and Resume

Execution uses the kernel cancellation signal and Fibers (RFC-0002/0003):
Run cancellation sets its Context signal, propagates to child Fibers/Runs/
Scopes, and is thread-safe and idempotent; cancellation handlers run at most
once. Cancellation is cooperative and checked at safe points:

- before context assembly, model invocation, and stream consumption;
- before tool authorization, tool invocation, and after tool completion;
- before handoff and before checkpoint commit.

A non-idempotent external side effect is not abandoned without the Tool/Effect
cancellation contract. Pause/suspend is cooperative: Run transitions to
`:waiting` (for example `:operator-suspended`), active streams are closed or
safely suspended, in-flight tool operations are resolved or recorded, a
checkpoint/result is persisted, and the agent loop stops at a safe boundary.
Arbitrary Lisp thread termination is prohibited.

Resume transitions the Run back to `:running` only after loading the latest
valid checkpoint, validating definition/composition compatibility and
authorization, restoring budget/deadline/cancellation state, and rebuilding
the required Context Snapshot. Resume MUST NOT blindly repeat an uncertain
external side effect.

---

# 19. Checkpointing and Recovery

Checkpointing is coordinated with persistence/recovery (RFC-0015/RFC-0028) and
records enough state to reconstruct a safe Run boundary. The runtime keeps
these concepts distinct:

- **Event Journal/Outbox**: durable record of what happened.
- **Execution Checkpoint**: latest reconstructable Run/loop/step state.
- **Session History**: conversation/domain messages.
- **Context Snapshot**: exact model input referenced by a request.
- **External Side Effect Record**: prepared/authorized/running/succeeded/
  failed/cancelled/unknown operation state.

Checkpoints reference Run/agent definition version, Context Snapshot id, loop
and step state, budget/deadline state, pending operations, and sequence number;
they are stored through persistence services, never Lisp object identity.
Checkpoint boundaries include Run initialization, completed model response,
committed tool results, before/after handoff, before long waits, and before
terminal finalization.

Recovery loads valid Run/agent/session/workspace/task state, validates the
definition/composition, reconciles pending/unknown operations, reconstructs
Context and budget/deadline/cancellation, revalidates authorization and
governance, and resumes from a safe boundary as a new execution attempt/Run
where required. Recovery is idempotent. An operation in `:unknown` state MUST
NOT be automatically rerun; it is reconciled or requires explicit policy
intervention. In-flight model requests distinguish not-submitted, submitted,
response-received/persisted, and completion-uncertain; potentially billable
requests are not automatically repeated without explicit retry policy.

---

# 20. Execution Journal and Events

Runtime events use RFC-0004 event catalog contracts and the standard immutable
envelope (id, type, version, source, timestamp, correlation id, optional
causation id, payload). Event types are registered with schemas; payloads are
validated before publication. Representative Run/agent events include:

```text
:run/created :run/queued :run/started :run/step-started :run/step-completed
:run/waiting :run/resumed :run/finalizing :run/completed :run/failed
:run/cancelled :run/timed-out
:model/request-started :model/request-completed :model/request-failed
:model/stream-started :model/stream-completed :model/stream-cancelled
:tool/started :tool/completed :tool/failed :tool/approval-required
:agent/handoff-requested :agent/handoff-accepted :agent/handoff-completed
:agent/handoff-failed
```

Kernel event delivery is process-local, best-effort, non-persistent, may
duplicate async/retry delivery, and guarantees no global ordering. Domain/
Run state transitions commit atomically with durable aggregate events through
`:event-store`/outbox when persistence is configured; the kernel event is
emitted after commit. Event publication failure is reported but does not reopen
terminal Runs or corrupt state. A durable journal is append-only through the
persistence service; sequence numbers are monotonic within the relevant Run/
aggregate stream.

---

# 21. Memory Integration

Memory is an optional capability plugin (RFC-0013) resolved through service
contracts/Effects; Agent Runtime only defines the integration boundary:

```lisp
(retrieve-agent-memory context query &key limit budget)
(store-agent-memory context memory-item)
(update-agent-memory context memory-item)
(forget-agent-memory context memory-reference)
```

Retrieval is explicit and opt-in per Agent/Profile policy, never automatically
injecting every available memory. Retrieved memory carries provenance, trust,
retention, and namespace metadata; it enters context as untrusted segments and
cannot override system/developer instructions or grant permissions. Memory
configuration includes retrieval strategy, maximum items/tokens, allowed
namespaces, recency/relevance thresholds, and trust classification.

---

# 22. Middleware and Lifecycle Hooks

Middleware/hooks extend explicit loop or Run boundaries through registered
versioned contracts and the guarded Effect/event system; they are not an
uncontrolled dynamic hook list. Representative points include Run start/step/
finalize, context assembly, model request/response, tool authorization/
execution, handoff, and error handling.

Middleware declares identity, owner plugin, priority, and execution
requirements; ordering is deterministic, failures are isolated and observable
according to policy, and middleware MUST NOT bypass budgets, authorization,
approval, sandbox policy, or resource ownership. Hook execution runs within
the applicable Context and Scope.

---

# 23. Conditions and Restarts

Runtime failures use typed Common Lisp conditions carrying Run/Context/agent/
tool/step identity, reason, and relevant state/limit context. Condition
families include invalid Run/Task/state transitions, missing services/effect
handlers, context assembly/assembly-source/window errors, model invocation and
stream errors, tool validation/authorization/execution errors, approval errors,
invalid/expired handoffs, budget/deadline/cancellation, checkpoint/recovery,
and policy/governance denials.

Suggested restarts (conceptual) include `retry-model-call`,
`rebuild-context`, `use-fallback-model`, `retry-tool-call`,
`skip-optional-context-source`, `cancel-run`, `finalize-run`,
`pause-task`/`suspend-run`, and `use-existing-run`. Restarts MUST NOT bypass
security authorization, tool approval, policy, budgets, or ownership rules;
with no invoked restart, the typed condition propagates to the caller/supervisor.

---

# 24. Persistence Model

Persistence is provided through `:persistence-service` and backend provider
plugins (RFC-0015); Agent Runtime stores/reads versioned records through
service/codec contracts and never depends on a concrete database or persists
CLOS object identity directly.

Logical records include Agent Definitions/versions, Runs, Run steps/results,
attempts, Session/Workspace/Task references, Context Snapshots, checkpoints,
handoff records, tool/effect operations, messages, and durable Run/domain
events. IDs remain stable across recovery; message/event ordering is
deterministic; checkpoints reference their Run/definition version; tool
records preserve call ids; attempts and handoffs are distinguishable.

State transitions and their durable aggregate event are committed atomically
via repositories/outbox when persistence is enabled. External side effects
cannot be assumed to participate in local transactions and use operation
records/reconciliation. Domain record ownership is separated: Agent Runtime
owns Run records, Session/Workspace/Task/Content domains own their aggregates,
and plugins MUST NOT mutate records owned by another domain.

---

# 25. Security and Trust Boundaries

Agent capabilities are explicitly declared in Agent/Profile policy and
resolved through the Security Manager; a child Run never inherits all parent
capabilities automatically. Runtime operations cross guarded Effects and
policy checks validating tenant/principal and failing closed on denial, with
protected services and profile `:governance` trust authorization enforced at
composition/registration boundaries.

Context trust distinguishes system, developer, agent, user, retrieved memory,
tool output, external documents, and model-generated content. Tool output,
web/MCP/LSP content, memory, uploaded files, and skill instructions are
untrusted and MUST NOT be promoted to privileged instructions or override
system policy.

Handoff transfers only authorized information/capabilities and records
capability grants/context-transfer decisions; parent private runtime state and
credentials are never transferred. Concurrent Runs never share mutable Context
objects; shared immutable artifacts are referenced through controlled ids.
Threads/Fibers are not security boundaries; untrusted execution uses the
isolated Execution Backend policy of RFC-0012/RFC-0030, and native Lisp
plugins remain trusted code.

---

# 26. Concurrency, Fibers, and Scheduling

Concurrency uses the kernel Fiber/Supervisor/Cancellation abstraction
(RFC-0002/0003) with the default implementation in `ailh-platform`. Every
managed execution runs in an explicit Context and owns or shares a Scope
according to resource ownership rules; parent-child Fibers propagate
cancellation, report failures to the responsible supervisor, and carry
execution metadata. Unbounded thread creation is prohibited; a bounded
scheduler/worker pool coordinates Run queues, concurrency limits, priorities,
backpressure, and deadline-aware dispatch.

Resources acquired during execution register with the owning Scope and are
released in deterministic reverse order under `unwind-protect`; cleanup is
idempotent and failures are isolated/reported. Fiber execution is not a
security boundary: untrusted or potentially dangerous tool/workload execution
MUST use the isolated Execution Backend contract (RFC-0012/RFC-0030). Runtime
state is explicit in Context/arguments/services, never hidden global dynamic
state; asynchronous tasks explicitly hold their Context/Scopes so ownership
and cancellation remain traceable.

---

# 27. Public Runtime Interfaces

All public access is through versioned service contracts resolved from the
Context-bound Service Registry. Missing required services or unavailable
handlers fail closed with typed conditions; consumers never construct concrete
implementations or use arbitrary context keys.

```lisp
;; :agent-registry
(register-agent-definition registry definition context)
(get-agent-definition registry agent-id &key version context)
(list-agent-definitions registry &key context)

;; :run-manager
(create-run manager request context)
(queue-run manager run-id context)
(start-run manager run-id context)
(suspend-run manager run-id &key reason context)
(resume-run manager run-id context)
(cancel-run manager run-id &key reason context)
(finalize-run manager run-id outcome result &key reason context)
(await-run manager run-id &key timeout context)

;; :context-controller / :agent-loop
(prepare-run-context controller run request context)
(compact-run-context controller run &key reason budget context)
(run-loop-step loop run context)
```

Model invocation and tool execution are not direct runtime APIs: they are
submitted as `:model/complete`, `:model/stream-open`, and `:tool/execute`
Effects through the guarded pipeline. Lifecycle operations are idempotent where
specified and return explicit results or signal typed runtime conditions.

---

# 28. Common Lisp DSL

The Runtime provides declarative macros for Agent definitions and policies,
plus REPL inspection helpers. Macros are compile-time interfaces to the
registry/service APIs and MUST NOT instantiate/start a Run or perform external
side effects at macro-expansion time.

```lisp
(define-agent research-agent
  (:description "Research and technical analysis agent")
  (:instructions "You are a technical research agent.")
  (:model (:policy :balanced))
  (:tools search-web read-document query-database)
  (:skills :web-research :data-analysis)
  (:context (:history-window 20 :memory-enabled t))
  (:execution :max-steps 30 :max-tool-calls 20 :timeout 600)
  (:delegation :max-depth 2 :max-children 3))

(define-agent-policy research-policy
  (:max-steps 30)
  (:max-tool-calls 20)
  (:max-cost 1.0)
  (:require-tool-approval execute-shell write-file external-payment))
```

`define-agent` expands into immutable Agent Definition metadata/registration;
starting execution creates a Run through `:run-manager`. REPL helpers inspect
Run/Context/events/checkpoints and perform suspend/resume/cancel through public
services under the same lifecycle, authorization, and redaction rules as other
callers. DSL expansion is deterministic, validates required arguments, exposes
expansion for debugging, and avoids hidden global state.

---

# 29. Testing Requirements

Focused tests MUST cover:

- Run/Task/Session/Workspace/Artifact transitions, invalid transitions,
  idempotency, optimistic version conflicts, and terminal immutability.
- Kernel Context propagation, Scope resource ownership/cleanup, Fiber
  parent-child cancellation/supervision, and guarded Effect pipeline behavior.
- Agent Loop normal/multi-step/tool cycles, model/tool errors, budget/deadline/
  cancellation, suspend/resume, handoff, and context-window exhaustion.
- Context assembly determinism/order, source failure policy, snapshot
  immutability/reproducibility, token accounting, compaction, provenance, and
  untrusted-content handling.
- Tool validation, authorization-before-invocation, approval, correlation,
  duplicate-execution prevention, parallel policy, timeout/cancellation, and
  uncertain-operation reconciliation.
- Handoff types, capability/context transfer, deadline/budget propagation,
  circular-delegation prevention, and parent recovery after child failure.
- Recovery from process restart/worker failure/interrupted stream or tool call,
  checkpoint corruption, definition version mismatch, and duplicate recovery.
- Event envelope/schema validation, sync/async dispatch failure isolation,
  service resolution via registry, and no-bypass Effect/Context guardrails.

Tests are deterministic/offline by default, use local fixtures/loopback, clean up
temporary resources/processes, and restore dynamic/global state.

---

# 30. Acceptance Criteria

RFC-0007 is implemented when:

- [ ] Agent Definitions are immutable versioned records registered via `:agent-registry`.
- [ ] Run lifecycle is owned exclusively by `:run-manager` (RFC-0009).
- [ ] Every Run executes within an explicit kernel Context, Scope, and cancellation relationship.
- [ ] Agent Loop is explicit, bounded, replaceable, and does not manage Run state directly.
- [ ] Context assembly is deterministic and produces immutable snapshots with provenance.
- [ ] Context window/budget/compaction and untrusted-data handling are enforced.
- [ ] Model calls go through `:model/complete`/`:model/stream-open` Effects and RFC-0006 contracts.
- [ ] Every tool call passes the centralized guarded Tool Executor/`:tool/execute` Effect pipeline.
- [ ] Handoff/delegation creates child Runs with explicit Context/Scope/capability/budget boundaries.
- [ ] Cancellation, pause/resume, deadlines, limits, and supervision are cooperative and observable.
- [ ] Checkpoints/recovery integrate with persistence/outbox and never repeat unknown side effects.
- [ ] Typed events are emitted through the event catalog with correlation/causation and durable commits where required.
- [ ] Services resolve through the bound Service Registry; arbitrary context-key DI is absent.
- [ ] Tests cover lifecycle, loop, context, model/tool boundaries, handoff, and recovery.

---

# 31. Implementation Roadmap

Implementation status and the active task sequence are tracked in
[docs/roadmap.md](../roadmap.md) and
[phase-2-contracts.md](../phase-2-contracts.md). Agent Runtime work proceeds
after kernel/plugin/service/composition contracts (RFC-0002–RFC-0005):

1. Protocol and domain contracts: `ailh-agent-protocol`, `ailh-context`,
   Session/Workspace/Task/Artifact services.
2. Run Manager and Agent Loop default implementation over kernel Context/Scope/
   Fiber/Effect contracts.
3. Context controller/snapshots/budgets/compaction and model gateway Effects.
4. Guarded tool execution, approvals, handoff/delegation, and budgets.
5. Persistence/outbox checkpoints, recovery, and observability events.
6. Hardening: failure injection, concurrency, isolation boundaries, and
   architecture guards.

Each phase completes only when its RFC acceptance criteria and tests pass.

---

# 32. Architectural Decision Records

- **ADR-001:** Agent Definition, Run, Task, Session, Workspace, and Artifact are
  distinct entities with separate owners and lifecycles.
- **ADR-002:** `:run-manager` is the sole Run lifecycle authority; Agent Loop is
  an explicit, bounded, replaceable service that reports steps rather than
  owning Run state.
- **ADR-003:** Every model invocation uses an immutable Context Snapshot with
  explicit provenance; kernel Context is separate from model prompt context.
- **ADR-004:** Agent Runtime consumes versioned services and guarded Effects;
  model/tool/provider/persistence implementations remain replaceable plugins.
- **ADR-005:** Interruption uses kernel cooperative cancellation signals and
  supervised Fibers at safe points, never arbitrary thread termination.
- **ADR-006:** Recovery resumes from durable checkpoints/records as a new
  execution attempt and revalidates authorization/composition.
- **ADR-007:** Handoff creates explicit child Runs/Tasks with Context/Scope,
  budgets, and explicit capability/context transfer.

---

# 33. Related RFCs

The canonical RFC index is [docs/rfcs/README.md](README.md). This RFC relies on
RFC-0002–RFC-0005 for kernel, plugin, service/event, and composition contracts;
RFC-0006 for model gateway; RFC-0008 for plugin packaging/lifecycle;
RFC-0009 for Run lifecycle; RFC-0010 for Session/Workspace/Task/Artifact;
RFC-0012/RFC-0030 for execution/isolation; RFC-0015/RFC-0028 for persistence/
recovery; RFC-0021/RFC-0022 for workflow/tools/skills integration. Where older
text conflicts with a dedicated RFC, the dedicated RFC governs.

---

# 34. Final Design Principle

The Agent Runtime is the execution control plane of AILisp Harness, composed as
built-in core plugins over kernel contracts and versioned services.

1. Agent Definitions and Runs are immutable records with distinct owners;
   Run lifecycle belongs to `:run-manager`.
2. Agent Loop is explicit, bounded, replaceable, observable, and interruptible.
3. Kernel Context, Scope, Fiber, and guarded Effect boundaries own identity,
   resources, cancellation, and external side effects.
4. Context Assembly is deterministic and produces immutable snapshots with
   provenance and untrusted-data marking.
5. Model and tool operations cross service/Effect contracts; providers and
   execution backends remain replaceable plugins.
6. Handoff creates explicit child Runs with scoped Context, capabilities,
   budgets, and cancellation propagation.
7. Recovery resumes from durable safe boundaries and never repeats uncertain
   side effects automatically.

The Agent Runtime MUST remain independent of provider protocols, tool
implementations, and persistence technologies, and MUST be composed through
canonical RFC-0005 profiles rather than hardwired host code.
