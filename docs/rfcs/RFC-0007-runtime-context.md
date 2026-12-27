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
- **Depends on:** RFC-0009 — Agent Execution Runtime and Run Lifecycle
- **Depends on:** RFC-0010 — Session, Workspace, Task, and Artifact
- **Target Implementation:** Common Lisp / SBCL
- **Object Model:** CLOS
- **Concurrency:** Kernel Fibers/Supervisor/Cancellation (platform default)
- **Persistence:** Persistence service/backend plugins (RFC-0015/RFC-0028)
- **Execution Model:** Explicit bounded Agent Loop over Run/Context/Effects

---

# 1. Abstract

This RFC specifies the Agent Runtime and Context Management capability of
AILisp Harness, built on the lower-level Run execution contract of RFC-0009 and
the kernel/plugin/service/composition contracts of RFC-0002–RFC-0005.

RFC-0009 owns Run identity, Run Manager, Run state transitions, Run Context/
Scope binding, execution limits, Run lifecycle events, and finalization. This
RFC owns the Agent-level runtime and context orchestration above that contract:

1. Immutable Agent Definitions and the `:agent-registry` contract.
2. Model Context Management: context sources, assembly, immutable Context
   Snapshots, segments, provenance, window budgets, and compaction.
3. Default Agent Loop orchestration behavior over the RFC-0009 Agent Loop
   service contract: response processing, model gateway integration, tool-call
   cycle, continuation/termination decisions, and Effect boundaries.
4. Handoff/delegation contracts and their Run/Context/Scope interactions.
5. Agent Loop budget consumption, cancellation/suspension handling, middleware,
   memory/security/persistence integration, and agent-domain observability.
6. Agent/Context/Registry APIs, Agent DSL, conditions, persistence records,
   testing, and acceptance criteria.

The Agent Runtime MUST consume RFC-0006 provider-neutral interfaces and MUST
NOT depend on provider-specific payloads. External capability execution MUST
go through the guarded Tool Runtime/Effect pipeline and MUST NOT execute
arbitrary commands directly. The implementation is an in-process SBCL/CLOS
runtime with replaceable capability/plugin composition, while preserving a
clean boundary for future external workers.

---

# 2. Goals

The Agent Runtime MUST provide:

- Immutable Agent Definitions and versioned registry management.
- Model Context assembly, snapshots, budgets, compaction, and provenance.
- A default Agent Loop orchestration strategy implementing the RFC-0009 Agent Loop contract.
- Model Gateway integration and streaming response consumption.
- Tool-call orchestration and authorization integration through guarded Effects.
- Multi-turn reasoning, continuation, and termination decisions within Run limits.
- Agent-to-Agent handoff/delegation contracts.
- Cooperation with RFC-0009 Run cancellation, suspension, limits, and finalization.
- Checkpoint/recovery record boundaries, structured conditions, and observability.
- Agent/context/orchestration events and tracing.

The architecture SHOULD support:

- Persistent Agent sessions through RFC-0010/persistence boundaries.
- Multiple concurrent Runs using explicit Context/Scope/cancellation.
- Hierarchical Agent delegation.
- Dynamic Agent configuration through versioned definitions and profiles.
- Context compression and summarization.
- Memory retrieval.
- Human approval and intervention.
- Different execution backends.
- Long-running Runs.
- Interactive REPL-based Agent development.

---

# 3. Non-Goals

The Agent Runtime is not responsible for:

- Run identity, Run state machine, Run Manager ownership, or Run lifecycle events/API (RFC-0009).
- Session, Workspace, Task, or Artifact lifecycle/storage ownership (RFC-0010).
- Kernel Context/Scope/Fiber/Effect/Service/Event primitives (RFC-0002–RFC-0004).
- Provider-specific model communication, protocol serialization, or authentication (RFC-0006).
- Actual Tool implementation or vendor integration (RFC-0022).
- Long-term Memory storage implementation (RFC-0013).
- Arbitrary shell command execution or container lifecycle (RFC-0012/RFC-0030).
- Distributed scheduling, GPU scheduling, model training, or fine-tuning.
- Multi-Agent orchestration policy/implementation (RFC-0011), except explicit handoff/context transfer contracts.

These responsibilities belong to the cited subsystems. This RFC coordinates
them through versioned services and explicit Effect boundaries.

---

# 4. Architectural Principles

## 4.1 Agent Definition, Run, and Task Are Separate

An Agent Definition is an immutable declarative record owned by this RFC. A Run
is one bounded execution of an Agent Definition and is owned by RFC-0009. A Task
is a unit of work owned by the task domain (RFC-0010). A Task MAY spawn multiple
Runs; a Run failure does not automatically fail its Task; closing a Session or
archiving a Workspace does not delete Runs or Tasks.

## 4.2 Kernel Context and Model Context Are Distinct

Every managed execution has an explicit kernel Context (RFC-0002/0003) and
Run Scope binding (RFC-0009) carrying identity, parentage, service-registry
binding, cancellation signal, and trace/correlation metadata. Model context is
a separately assembled prompt projection built for one model invocation and
frozen into an immutable Context Snapshot by this RFC. Kernel Context is never
an unrestricted key/value service locator; services resolve through its bound
registry.

## 4.3 Services and Guarded Effects Only

Agent Runtime modules depend on versioned service contracts and the Effect
pipeline, never on concrete plugin classes. Model calls, tool execution,
context retrieval, persistence, execution backends, and high-risk operations
cross policy and authorization boundaries; failures are typed and observable.

## 4.4 Explicit, Bounded Orchestration

The default Agent Loop is an explicit bounded orchestration strategy executed
under the RFC-0009 Agent Loop service contract. Run limits, state transitions,
cancellation, and finalization remain Run Manager authority; the loop reports
step outcomes/termination decisions and never owns Run lifecycle directly.

## 4.5 Cooperative Interruption and Scoped Ownership

Interruption uses the RFC-0003 kernel cancellation signals/Fibers and the
RFC-0009 Run lifecycle. The Agent Loop checks cancellation at safe points and
cancels model streams/tool Effects cooperatively. Arbitrary thread termination
is prohibited; resources belong to Run/child Scopes.

## 4.6 Durable State Is Separate from Image State

Live execution state, model Context Snapshots, Session history, durable events,
checkpoints, and external side-effect records are distinct concepts. Recovery
uses persisted boundaries defined by RFC-0015/RFC-0028, validates authorization
and composition, and never assumes that an SBCL image or uncertain external
side effect is durable.

---

# 5. High-Level Architecture

The bootstrap host and RFC-0005 Composition Manager assemble the effective
plugin tree. Profiles select capabilities through canonical `:configuration`,
`:bundles`, `:plugins`, and optional `:governance` sections. This RFC's Agent
Runtime/Context capabilities are built-in core plugins layered above RFC-0009's
Run execution contract and kernel contracts.

```text
Application / Host Modes
        |
Composition (RFC-0005) -> Plugin Manager (RFC-0003/0008)
        |
RFC-0007 Agent Runtime / Context core plugins
  :core/agent-registry   :core/agent-loop (default loop)
  :core/context*         :core/prompt-registry / budgets / compaction
        |
RFC-0009 Run execution contract (consumed)
  :core/run-manager      Run lifecycle/state/events/limits
  :agent-loop service    replaceable loop contract
        |
Kernel contracts: Context | Scope | Fiber | Effect | Services | Events
        |
Capability/Provider plugins: model gateway/providers, tool executor,
security, persistence, session/domain services, observability
```

- `:core/agent-registry` stores immutable Agent Definitions and versions.
- `:core/context-controller` assembles prompt context and immutable snapshots
  from configured sources using `ailh-context`/`ailh-context-bridge`.
- `:core/agent-loop` provides the default loop implementation that Run Manager
  resolves through RFC-0009's Agent Loop contract; alternate loop plugins may
  replace it without changing Run Manager or Kernel.
- `:run-manager`, Run state machine, Run Manager API, Run lifecycle events, Run
  Context/Scope binding, cancellation/timeout transitions, and finalization are
  owned by RFC-0009 and consumed here.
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
| `ailh-agent-protocol` | Shared protocol contracts: follows RFC-0009 for Run/run-manager/agent-loop/condition/event values; follows RFC-0007 for Agent Definition/Registry and Context Controller contracts |
| `ailh-agent-runtime` | Agent definitions/registry, default Agent Loop implementation, context integration, handoff/delegation orchestration, agent runtime middleware/limits integration; consumes RFC-0009 Run Manager/loop contracts |
| `ailh-agent-codec` | Agent/run event and record codec contracts |
| `ailh-context` | Prompt sections/registry, instruction loading, budgets, compaction/spill policy, Context Snapshot and provenance models |
| `ailh-context-bridge` | Session/event context sources and `:context-controller` implementation |
| `ailh-session`, `ailh-workspace`, `ailh-task`, `ailh-content` | Domain models/services for Session, Workspace, Task, and Artifact/Content ownership (RFC-0010) |
| `ailh-llm`, `ailh-llm-providers` | Provider-neutral model protocol/gateway (RFC-0006) and provider adapters |
| `ailh-tools`, `ailh-security`, `ailh-persistence` | Guarded tool execution, policy/authorization, durable state services |
| `ailh-kernel`, `ailh-platform`, `ailh-foundation` | Context/Scope/Fiber/Effect/Service/Event contracts and runtime primitives |
| `ailh-boot`, `ailh-services`, `ailh-application`, `ailh-protocols`, `ailh-control`, `ailh-cli` | Composition/host facades and thin consumers; never imported by capability modules |

Ownership boundaries between the two agent RFCs:

- RFC-0009 owns Run value objects, Run Manager, Run lifecycle/state machine,
  Run lifecycle events/conditions, Run Context/Scope binding, cancellation/
  timeout/finalization, and limits enforcement.
- RFC-0007 owns Agent Definition/registry content, Context Management, default
  Agent Loop orchestration behavior, model/tool/handoff/middleware behavior, and
  Agent-domain records/events above the Run contract.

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
declarations, and metadata. Modifications create a new version; Runs capture
the exact definition/version snapshot they execute.

## 7.2 Run Boundary

A Run is one bounded execution of an Agent Definition. Its object model, state
machine, lifecycle operations, Run Manager API, lifecycle events, Context/Scope
binding, cancellation/timeout transitions, and finalization are defined by
RFC-0009. This RFC references Run identity/version/Context/Scope/result values
but MUST NOT redefine Run lifecycle state or Run Manager ownership.

## 7.3 Session, Workspace, Task, and Artifact

These domains belong to RFC-0010:

- **Session** groups related Runs, Tasks, messages, and participant metadata.
- **Workspace** owns tenant/resource references and access/retention metadata.
- **Task** represents a unit of work with objective, dependencies, completion
  criteria, assigned Runs, and result/artifact references.
- **Artifact** records versioned content references, provenance, integrity, and
  retention metadata in the content domain (`ailh-content`).

Runs do not own these records, and domain lifecycles are independent from Run
lifecycle. This RFC defines only Agent Runtime integration boundaries with these
domains.

## 7.4 Kernel Context and Run Scope Binding

Run Context/Scope binding is owned by RFC-0009: each Run has a kernel Context
with runtime/execution ids, parent context, plugin identity, active Scope,
cancellation signal, and trace/correlation metadata. This RFC consumes that
binding for model-context assembly and Agent Loop orchestration; model context
is defined in §13. Services resolve only through the Context-bound Service
Registry; arbitrary context-key dependency injection is prohibited. Context
never implicitly grants authorization.

---

# 8. Agent Definition Registry and Run Integration

## 8.1 Agent Definition Registration

The `:agent-registry` service owns immutable Agent Definition records and
version lookup. Registration validates required fields, unique id/version,
model/tool/skill references, policy/limit structure, and compatibility with the
active profile composition. Definitions are immutable; updating creates a new
version. Run creation receives the resolved definition snapshot from Run
Manager (RFC-0009) and MUST NOT observe later definition mutations.

```lisp
(register-agent-definition registry definition context)
(get-agent-definition registry agent-id &key version context)
(list-agent-definitions registry &key context)
(register-agent-definition-version registry definition context)
```

## 8.2 Run Integration Boundary (RFC-0009)

- RFC-0009 Run Manager owns Run creation, lifecycle transitions, state/history,
  Context/Scope/cancellation binding, limits/counters, Run events, and
  finalization/cleanup.
- Run creation validates the Agent definition/version through `:agent-registry`
  and captures the definition snapshot.
- Run Manager starts the Run by resolving the Available `:agent-loop` service
  and executing it within the Run's supervised Fiber and Scope.
- The default Agent Loop (this RFC) consumes the Run/Context/Scope values,
  prepares model context snapshots, submits model/tool Effects, processes
  responses, handles handoff/middleware, and reports step outcomes/termination
  decisions to Run Manager through the RFC-0009 loop contract.
- The Agent Loop MUST NOT mutate Run state directly; Run Manager performs all
  transitions and finalization. Context/Scope cleanup and child Fiber joining
  are Run Manager/finalization responsibilities.

## 8.3 Responsibility Matrix

| Responsibility | RFC-0009 (Run execution substrate) | RFC-0007 (Agent runtime/context) |
|---|---|---|
| Run identity/state machine/transitions/finalization | Authoritative | Consumes |
| Run Manager API/lifecycle events/conditions | Authoritative | Consumes |
| Run Context/Scope/cancellation binding | Authoritative | Consumes for orchestration |
| Limits/counters/outcome mapping | Authoritative | Enforces/consumes in loop behavior |
| Agent Definition/Registry | Opaque id/version boundary | Authoritative content/API |
| Model Context assembly/snapshots/compaction | Not owned | Authoritative |
| Agent Loop service contract | Authoritative | Implements default loop |
| Default loop orchestration/model/tool/response/handoff | Not owned | Authoritative |
| Model gateway/tool execution integration | Boundary only | Orchestration behavior |

---

# 9. Task and Domain Boundary (RFC-0010)

Task, Session, Workspace, and Artifact lifecycle, storage, and ownership belong
to RFC-0010. This RFC's Agent Runtime MAY reference Task/Session/Workspace ids
in Run requests/metadata and pass them through Run/correlation context, but MUST
NOT own their state transitions or mutate their records. A Task may spawn
multiple Runs; a Run failure does not automatically fail a Task; Task completion
and retry/reopen policy belong to RFC-0010.

---

# 10. Agent Definition Registry API

Agent Runtime exposes the Agent Registry contract through the Context-bound
Service Registry; consumers never construct concrete implementations directly.

```lisp
;; :agent-registry
(register-agent-definition registry definition context)
(get-agent-definition registry agent-id &key version context)
(list-agent-definitions registry &key context)
(register-agent-definition-version registry definition context)
(validate-agent-definition registry definition context)
```

Run Manager and Run lifecycle APIs are defined by RFC-0009 §14; this RFC does
not duplicate Run Manager operations. Run creation requests reference the
registered agent id/version; the resolved immutable definition is supplied to
the Run/Loop boundary and recorded with the Run context metadata. All registry
operations validate authorization and return explicit results or typed
conditions (`agent-definition-invalid`, `agent-definition-not-found`,
`agent-definition-version-conflict`).

---

# 11. Default Agent Loop Orchestration

## 11.1 Purpose and Authority

The Agent Loop is a replaceable service contract owned by RFC-0009. This RFC
defines the default Agent Loop implementation behavior invoked by Run Manager
for a Run: context preparation, model/tool orchestration, response processing,
continuation/termination decisions, and Effect submission. The default loop
MUST NOT own Run state transitions, lifecycle events, limits bookkeeping, or
finalization; those remain RFC-0009 Run Manager authority.

## 11.2 Loop State

Loop-local state tracks step sequence, model/tool invocation counts, last
response reference, termination reason, loop status, and metadata. Run
counters/limits/history are owned by RFC-0009; the loop reads/uses effective
limits and reports usage/step results to Run Manager without storing duplicate
authoritative Run state.

## 11.3 Orchestration Contract and Effect Boundary

```text
loop step
  -> check Run cancellation/deadline/limits via RFC-0009 state/context
  -> assemble Context Snapshot via :context-controller
  -> submit :model/complete or :model/stream-open Effect
  -> interpret normalized RFC-0006 response
  -> if tool calls: submit :tool/execute Effects
  -> append results/update loop step state
  -> report step outcome/continuation decision to Run Manager
  -> continue | suspend | finalize/terminate
```

- Model and tool operations are submitted as guarded Effects (`:model/complete`,
  `:model/stream-open`, `:tool/execute`); the loop never calls providers or
  executors directly.
- Context is assembled through `:context-controller` from immutable Run/Agent
  definition snapshots, Session projections, Workspace instructions, Skill
  selections, Memory retrieval, and tool definitions; each segment records
  provenance and untrusted-data marking.
- Streaming consumption is incremental and normalized; partial output is never
  treated as a completed assistant message or executable tool call.
- Termination decisions are returned through the Agent Loop contract; Run
  Manager performs the corresponding Run transition/finalization per RFC-0009.
- Safe points check cancellation before context assembly, model invocation,
  stream consumption, tool authorization/invocation, response processing,
  handoff, and checkpoint commit; Run lifecycle/cancellation semantics are
  RFC-0009/kernel authority.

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

# 17. Loop Budget Enforcement and Termination Decisions

Run limits, counters, governance precedence, and terminal outcome mapping are
owned by RFC-0009. The default Agent Loop reads effective limits through the
Run/Agent Definition context, checks them at step boundaries/safe points, and
reports usage/step outcomes through the RFC-0009 Agent Loop contract; it MUST
NOT maintain or mutate duplicate authoritative Run counters/state.

The loop returns a termination/continuation decision for Run Manager:

- accepted final response -> `:completed` candidate;
- Run cancellation -> `:cancelled`;
- deadline expiry -> `:timed-out`;
- turn/step/model/tool/token/cost/output/child limit violation ->
  `:failed` with `:limit-exceeded`;
- context-window/impossible assembly failure -> `:failed` with
  `:context-limit` unless bounded compaction resolves it;
- handoff/suspension/approval/external signal -> `:waiting` or handoff decision;
- unrecoverable loop/model/tool error -> `:failed`.

The loop records its termination reason and context/usage metadata; Run Manager
performs the state transition, persists the result/event, and finalizes the
Scope per RFC-0009. Parent/child budget boundaries and aggregate enforcement are
defined by RFC-0009/RFC-0011.

---

# 18. Agent Loop Cancellation and Suspension Handling

Run cancellation/suspend/resume transitions, cancellation signals, deadlines,
and Run state ownership are defined by RFC-0009 and kernel cancellation/Fiber
contracts (RFC-0002/RFC-0003). This section defines how the default Agent Loop
cooperates with them.

The loop checks cancellation/deadline/suspension at safe points: before context
assembly, model invocation, stream consumption, tool authorization/invocation,
response processing, handoff, and checkpoint commit. On cancellation it stops
issuing new Effects, cancels active model streams, propagates cancellation to
child Fibers/Effects/Scopes, marks partial output incomplete, records the
interruption, and returns control to Run Manager. It MUST NOT call external
side effects directly or prevent Run finalization.

On suspension/wait (approval, external signal, timer, operator suspension), the
loop resolves or safely pauses the current operation, records any in-flight
operation/stream state, returns a waiting decision to Run Manager, and does not
start a new step. After RFC-0009 resumes the Run, the loop rebuilds the Context
Snapshot, validates the Agent Definition/composition and authorization state,
and restores effective limits/cancellation state before continuing. Resume MUST
NOT blindly repeat an uncertain external side effect.

---

# 19. Checkpointing and Recovery

Run identity/finalization and Run state/result persistence are owned by
RFC-0009; durable checkpoint/undo/recovery semantics and storage are owned by
RFC-0015/RFC-0028. This RFC defines the Agent Runtime records and boundaries
they consume:

- **Agent Definition/version snapshot** captured by each Run.
- **Context Snapshot** referenced by model requests (exact input/provenance).
- **Loop/step state** (step sequence, pending tool/model calls, budget/counters
  reference, last response reference).
- **External Side Effect Record** (prepared/authorized/running/succeeded/
  failed/cancelled/unknown) for model/tool operations.
- **Session history/messages** and checkpoint references owned by Session/
  persistence domains.

Checkpoints record Run identity/definition version, Context Snapshot id, loop/
step state, effective limits/deadline state, pending operations, and sequence;
they are stored through persistence services, never Lisp object identity.
Checkpoint boundaries include Run initialization, completed model response,
committed tool results, before/after handoff, before long waits, and before
finalization.

Recovery loads valid Run/Agent/Session/Workspace/Task state, validates
definition/composition compatibility and authorization/governance, reconciles
pending/unknown operations, reconstructs model Context and limits/deadline/
cancellation, and resumes from a safe boundary as a new execution attempt/Run
when required. Recovery is idempotent. Operations in `:unknown` state MUST NOT
be automatically rerun; potentially billable in-flight model requests are not
automatically repeated without explicit retry policy.

---

# 20. Agent, Context, and Orchestration Events

Run lifecycle events (`:run/created`, `:run/queued`, `:run/started`,
`:run/step-started`, `:run/step-completed`, `:run/waiting`, `:run/resumed`,
`:run/finalizing`, `:run/completed`, `:run/failed`, `:run/cancelled`,
`:run/timed-out`) and Run event ownership are defined by RFC-0009 §12. This RFC
does not redefine them.

Agent Runtime publishes typed events through the RFC-0004 Event System and
registered event catalog for its own domains, including:

- Model invocation/stream events: `:model/request-started`,
  `:model/request-completed`, `:model/request-failed`,
  `:model/stream-started`, `:model/stream-completed`,
  `:model/stream-cancelled`.
- Tool orchestration events: `:tool/started`, `:tool/completed`, `:tool/failed`,
  `:tool/approval-required` (Tool Runtime may also emit backend events).
- Context events: `:context/assembled`, `:context/compacted`,
  `:context/source-failed`, `:context/snapshot-created`.
- Handoff events: `:agent/handoff-requested`, `:agent/handoff-accepted`,
  `:agent/handoff-completed`, `:agent/handoff-failed`.
- Agent definition events: `:agent/definition-registered`,
  `:agent/definition-version-registered`.

Every event uses the RFC-0004 envelope (id, type, version, source, timestamp,
correlation id, optional causation id, validated payload) with Run/Agent/Step/
Context correlation metadata. Kernel delivery is process-local best-effort and
non-persistent; durable audit/outbox records use persistence/event-store
services when required. Events MUST NOT expose unredacted prompts/credentials/
tool results; sensitive fields follow data-protection policies.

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
namespaces, recency/relevance thresholds, and trust classification. Memory
operations invoked during a Run remain bound to the Run Context/Scope and obey
RFC-0009 limits/cancellation.

---

# 22. Middleware and Lifecycle Hooks

Middleware/hooks extend explicit Agent Loop orchestration boundaries through
registered versioned contracts and the guarded Effect/event system; they are
not an uncontrolled dynamic hook list. Representative points include loop
step/context assembly/model request-response, tool-call orchestration, handoff,
and error handling.

Middleware declares identity, owner plugin, priority, and execution
requirements; ordering is deterministic, failures are isolated and observable
according to policy, and middleware MUST NOT bypass Run/Effect budgets,
authorization, approval, sandbox policy, or resource ownership. Hook execution
runs within the applicable Run Context and Scope. Run lifecycle hooks/events
belong to RFC-0009.

---

# 23. Conditions and Restarts

Run conditions/restarts (invalid Run transition, Run not found, limit exceeded,
cancelled/timed-out, already finalized, Run Manager unavailable, loop error,
and `cancel-run`/`finalize-run`/`use-existing-run` restarts) are defined by
RFC-0009 §13. This RFC adds typed conditions for its scope:

- Agent Definition/registry invalid, not found, duplicate/version conflict;
- Context source/assembly/window/provenance/compaction failures;
- Model invocation/stream/provider/routing failures (normalized RFC-0006
  conditions);
- Tool definition validation/authorization/approval/execution failures;
- Handoff validation/acceptance/transfer/cancellation/cycle/depth failures;
- Middleware/hook failures;
- Checkpoint/recovery record/validation/reconciliation failures;
- Policy/governance/authorization denials.

Conditions carry Run/Agent/Context/Step/tool/handoff identity, reason, and
relevant state/limit metadata. Suggested restarts include `retry-model-call`,
`rebuild-context`, `use-fallback-model`, `retry-tool-call`,
`skip-optional-context-source`, `cancel-handoff`, and `reconcile-operation`.
Restarts MUST NOT bypass security authorization, tool approval, policy,
budgets, or resource ownership; without an invoked restart the typed condition
propagates to the caller/supervisor/loop boundary.

---

# 24. Persistence Model

Run lifecycle state/results/lifecycle events persistence is owned by RFC-0009;
Session/Workspace/Task/Artifact record ownership is RFC-0010; durable storage,
transactions, outbox, codecs, and migrations are RFC-0015/RFC-0028. This RFC
owns or defines logical records within that storage boundary:

- Agent Definition records/versions;
- Context Snapshot/segment/provenance records;
- default Agent Loop/step/request/response reference records;
- handoff records and capability/context transfer decisions;
- tool/model operation references and external side-effect records;
- checkpoint references linking Run/Context/Loop/Operation state.

Records are versioned DTOs/codecs stored through `:persistence-service`; CLOS
objects and Lisp image identity are never persisted directly. IDs remain stable
across recovery; message/event ordering is deterministic; checkpoints reference
their Run/definition version; tool records preserve call ids; attempts and
handoffs are distinguishable. Plugins MUST NOT mutate records owned by another
domain. State transitions and durable aggregate events commit atomically via
repositories/outbox when persistence is enabled; external side effects use
operation records/reconciliation.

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

# 26. Agent Loop Concurrency and Scoped Effects

Run execution is started by RFC-0009 Run Manager in a managed Fiber supervised
by the kernel supervisor. The default Agent Loop executes within that Run
Context/Scope; it MUST NOT create unmanaged long-lived threads. Run queueing,
concurrency limits, and scheduler policy belong to RFC-0009/RFC-0011.

When policy permits parallel tool calls, the loop creates managed child Fibers
inside the Run Scope or tool execution Scope according to the guarded Tool
Executor contract, with deterministic result ordering and cancellation
propagation. Every model/tool/context operation carries its Run/Step identity
and uses explicit Context/Scope arguments; hidden global dynamic state is
prohibited. Asynchronous operations explicitly hold their Context/Scope so
ownership and cancellation remain traceable.

Resources acquired during loop orchestration register with the owning Scope and
are released in deterministic reverse order under `unwind-protect`; cleanup is
idempotent and failures are isolated/reported. Fiber/thread isolation is not a
security boundary; untrusted workloads use RFC-0012/RFC-0030 isolation.

---

# 27. Public Runtime Interfaces

This RFC exposes only Agent Runtime/Context contracts; Run Manager/Agent Loop
service contracts are defined by RFC-0009 §14 and resolved through the
Context-bound Service Registry.

```lisp
;; :agent-registry (see §10)
(register-agent-definition registry definition context)
(get-agent-definition registry agent-id &key version context)
(list-agent-definitions registry &key context)

;; :context-controller
(context-controller-for-run controller run &key model budget context)
(prepare-run-context controller run request context)
(compact-run-context controller run &key reason budget context)
(agent-context-project-tool-output controller run tool-call-id output context)
(agent-context-observe-response controller run request response context)
(agent-context-report controller run &key request context)
```

The default `:agent-loop` implementation registers through RFC-0009's Agent
Loop contract. Model invocation and tool execution are not direct runtime APIs:
they are submitted as `:model/complete`, `:model/stream-open`, and
`:tool/execute` Effects through the guarded pipeline. Missing required
`Available` services or unavailable handlers fail closed with typed conditions;
consumers never construct concrete implementations or use arbitrary context
keys.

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
starting execution creates a Run through RFC-0009 `:run-manager` APIs. Loop DSL
and Agent Loop registration follow RFC-0009/RFC-0014. REPL helpers inspect
Run/Context/events/checkpoints and perform suspend/resume/cancel through public
services under the same lifecycle, authorization, and redaction rules as other
callers. DSL expansion is deterministic, validates required arguments, exposes
expansion for debugging, and avoids hidden global state.

---

# 29. Testing Requirements

Run state machine/Run Manager/lifecycle tests belong to RFC-0009; Task/Session/
Workspace/Artifact lifecycle tests belong to RFC-0010. RFC-0007 focused tests
MUST cover:

- Agent Definition validation/versioning/registry and immutable snapshot
  resolution at Run creation.
- Context assembly determinism/order, source failure policy, snapshot
  immutability/reproducibility, token accounting, compaction, provenance, and
  untrusted-content handling.
- Default Agent Loop orchestration over the RFC-0009 loop contract: normal/
  multi-step/tool cycles, model/tool errors, response processing, budget/
  deadline/cancellation/suspension decisions, handoff, and context-window
  exhaustion.
- Model gateway integration via `:model/complete`/`:model/stream-open` Effects
  and normalized RFC-0006 responses/streams.
- Tool-call orchestration via the guarded Tool Executor/`:tool/execute` Effect
  pipeline, authorization/approval, correlation, duplicate-execution prevention,
  parallel policy, timeout/cancellation, and uncertain-operation reconciliation.
- Handoff types, capability/context transfer, deadline/budget propagation,
  circular-delegation prevention, and parent recovery after child failure.
- Recovery integration: interrupted stream/tool call, checkpoint corruption,
  definition version mismatch, duplicate recovery, and no automatic replay of
  unknown side effects.
- Agent/context/tool/handoff/model event envelope/schema validation and failure
  isolation; service resolution via registry; no-bypass Effect/Context
  guardrails.

Tests are deterministic/offline by default, use local fixtures/loopback, clean
up temporary resources/processes, and restore dynamic/global state. RFC-0007
tests MUST include integration checks against RFC-0009 Run Manager/lifecycle
contracts.

---

# 30. Acceptance Criteria

RFC-0007 is implemented when:

- [ ] Agent Definitions are immutable versioned records registered via `:agent-registry`.
- [ ] RFC-0009 Run lifecycle/manager ownership is consumed without duplicating Run state or APIs in RFC-0007.
- [ ] Context assembly is deterministic and produces immutable snapshots with provenance and untrusted-data marking.
- [ ] Context window/budget/compaction and required/optional source failure policies are enforced.
- [ ] Default Agent Loop implements the RFC-0009 Agent Loop contract and never mutates Run state directly.
- [ ] Model calls go through `:model/complete`/`:model/stream-open` Effects and RFC-0006 contracts.
- [ ] Every tool call passes the centralized guarded Tool Executor/`:tool/execute` Effect pipeline.
- [ ] Handoff/delegation creates child Runs with explicit Context/Scope/capability/budget boundaries through RFC-0009 Run Manager.
- [ ] Loop cancellation/suspension/deadline/limit handling is cooperative and reports decisions/usage to RFC-0009 Run Manager.
- [ ] Checkpoint/recovery records integrate with persistence/outbox and never repeat unknown side effects.
- [ ] Typed Agent/Context/Model/Tool/Handoff events are emitted through the event catalog with correlation/causation metadata.
- [ ] Services resolve through the bound Service Registry; arbitrary context-key DI is absent.
- [ ] Tests cover Agent Definitions, context, default loop orchestration, model/tool boundaries, handoff, recovery, and RFC-0009 integration.

---

# 31. Implementation Roadmap

Implementation status and the active task sequence are tracked in
[docs/roadmap.md](../roadmap.md) and
[phase-2-contracts.md](../phase-2-contracts.md). Dependency order is explicit:

1. Kernel/plugin/service/composition contracts (RFC-0002–RFC-0005).
2. RFC-0009 execution substrate: Run model, Run Manager, canonical lifecycle,
   Agent Loop service contract, Run Context/Scope/limits/events/finalization.
3. RFC-0007 Agent Runtime/Context: Agent Definition/registry, Context
   controller/snapshots/budgets/compaction, default Agent Loop orchestration.
4. Domain boundaries (RFC-0010) and model/tool Effect integration
   (RFC-0006/RFC-0022).
5. Handoff/delegation, middleware, persistence/outbox checkpoints, recovery,
   and observability.
6. Hardening: failure injection, concurrency, isolation boundaries, and
   architecture guards.

RFC-0007 implementation MUST NOT begin its Run lifecycle pieces independently;
it consumes RFC-0009 contracts. Each phase completes only when its RFC
acceptance criteria and tests pass.

---

# 32. Architectural Decision Records

- **ADR-001:** Agent Definition (RFC-0007), Run/Run lifecycle (RFC-0009), Task/
  Session/Workspace/Artifact (RFC-0010), and kernel Context/Scope (RFC-0002/0003)
  are distinct entities with explicit owners.
- **ADR-002:** RFC-0009 `:run-manager` is the sole Run lifecycle authority;
  RFC-0009 defines the Agent Loop service contract; RFC-0007 defines the default
  loop orchestration behavior and never mutates Run state directly.
- **ADR-003:** Every model invocation uses an immutable Context Snapshot with
  explicit provenance; kernel Run Context is separate from model prompt context.
- **ADR-004:** Agent Runtime consumes versioned services and guarded Effects;
  model/tool/provider/persistence implementations remain replaceable plugins.
- **ADR-005:** Interruption uses RFC-0009 Run lifecycle plus kernel cooperative
  cancellation signals and supervised Fibers at safe points, never arbitrary
  thread termination.
- **ADR-006:** Recovery resumes from durable checkpoints/records as a new
  execution attempt and revalidates authorization/composition.
- **ADR-007:** Handoff creates explicit child Runs/Tasks through RFC-0009 Run
  Manager with Context/Scope, budgets, and explicit capability/context transfer.

---

# 33. Related RFCs

The canonical RFC index is [docs/rfcs/README.md](README.md). This RFC builds on
RFC-0002–RFC-0005 for kernel, plugin, service/event, and composition contracts;
RFC-0006 for model gateway; RFC-0008 for plugin packaging/lifecycle; and
**RFC-0009 for Run identity, Run Manager, Run lifecycle, Agent Loop service
contract, Run Context/Scope binding, execution limits, Run events, and
finalization**. RFC-0010 owns Session/Workspace/Task/Artifact domains;
RFC-0011 owns multi-Agent orchestration; RFC-0012/RFC-0030 own execution/
isolation; RFC-0015/RFC-0028 own persistence/recovery; RFC-0021/RFC-0022 own
workflow/tools/skills integration; RFC-0014 owns the DSL.

RFC-0009 is the lower execution contract and MUST NOT depend on RFC-0007.
RFC-0007 consumes RFC-0009 without redefining its Run lifecycle/manager/event/
condition contracts. Where older text conflicts with a dedicated RFC, the
dedicated RFC governs.

---

# 34. Final Design Principle

The Agent Runtime is the Agent-level orchestration and context layer of AILisp
Harness, composed as built-in core plugins over kernel contracts, RFC-0009 Run
execution contracts, and versioned services.

1. Agent Definitions (RFC-0007), Run/Run lifecycle (RFC-0009), Task/domains
   (RFC-0010), and kernel Context/Scope (RFC-0002/0003) have distinct owners.
2. RFC-0009 owns the Run lifecycle, Run Manager, Agent Loop service contract,
   Run events/conditions, limits, and finalization.
3. RFC-0007 owns Agent Definition/registry, Context Management, default Agent
   Loop orchestration, model/tool response handling, handoff, and middleware.
4. Agent Loop is explicit, bounded, replaceable, observable, and interruptible.
5. Context Assembly is deterministic and produces immutable snapshots with
   provenance and untrusted-data marking.
6. Model and tool operations cross service/Effect contracts; providers and
   execution backends remain replaceable plugins.
7. Handoff creates explicit child Runs through RFC-0009 with scoped Context,
   capabilities, budgets, and cancellation propagation.
8. Recovery resumes from durable safe boundaries and never repeats uncertain
   side effects automatically.

The Agent Runtime MUST remain independent of provider protocols, tool
implementations, and persistence technologies, and MUST be composed through
canonical RFC-0005 profiles rather than hardwired host code.
