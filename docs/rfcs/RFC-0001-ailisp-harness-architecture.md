# RFC-0001: AILisp Harness Architecture

| Field | Value |
| --- | --- |
| RFC | 0001 |
| Title | AILisp Harness Architecture |
| Status | Accepted |
| Implementation | Partial |
| Category | Software Architecture / Agent Runtime |
| Version | 0.1.0 |
| Depends On | None |
| Related RFCs | RFC-0002, RFC-0005, RFC-0006, RFC-0007, RFC-0010, RFC-0030 |
| Target Runtime | Common Lisp / SBCL |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |
| Target | Long-term Personal Agent Computing Environment |

---

# 1. Abstract

AILisp Harness is a Lisp-native, extensible, multi-agent computing environment implemented primarily in Common Lisp.

Its purpose is to provide a unified runtime for building, operating, extending, and evolving personal AI Agent systems.

The platform supports:

- Multiple LLM providers and model routing.
- Multiple autonomous Agents and multi-agent orchestration.
- Extensible Tools, Skills, Plugins, and Workflows.
- Multiple execution environments, including local processes, containers, browsers, and remote workers.
- Persistent memory, context engineering, and knowledge management.
- Runtime introspection, live programming, and controlled hot updates.
- Interoperability with external Agent ecosystems and protocols.

AILisp Harness draws architectural inspiration from:

- Cordis: Runtime Context, Service Injection, Typed Events, Lifecycle Management, and Effects.
- Claude Code: Agent Loop, Hooks, Skills, Subagents, Context Engineering, and Permission Management.
- OpenAI Codex: Plugin Packaging, Skills Distribution, and Extensible Tool Ecosystems.
- Modern Agent interoperability: MCP, ACP, JSON-RPC, and external execution environments.

Its primary architectural distinction is the use of Common Lisp as the native language for the Runtime, Agent Object System, Plugin System, and Domain-Specific Languages.

Common Lisp capabilities are treated as architectural primitives rather than implementation details:

- CLOS for extensible runtime objects.
- Generic Functions for polymorphic dispatch.
- Macros for declarative DSLs.
- Conditions and Restarts for recoverable execution.
- MOP for controlled runtime introspection and extension.
- REPL for interactive development.
- ASDF for modular system construction.
- Lisp Images for long-running interactive computing environments.

The project is designed to evolve from a modular single-process Runtime into a distributed Agent Computing Environment without requiring fundamental changes to its core object model.

---

# 2. Goals and Non-Goals

## 2.1 Goals

AILisp Harness MUST provide the following capabilities.

### G1. Runtime Extensibility

The Runtime MUST support dynamically registering, initializing, starting, stopping, and unloading plugins.

Plugins MUST be able to provide services, tools, event handlers, agents, skills, and execution backends.

### G2. Model Independence

Agent implementations MUST NOT depend directly on individual LLM provider APIs.

All model interactions MUST go through a normalized Model Gateway.

### G3. Agent Independence

Agent definitions MUST be independent of their execution instances.

An Agent Definition describes identity, configuration, capabilities, and immutable policy-bound versions (RFC-0009). Each execution is a Run (RFC-0007) with its own identity, Context, Scope, cancellation, limits, and outcome; there is no separate mutable Agent Instance state.

### G4. Multi-Agent Orchestration

The system MUST support task delegation, message passing, concurrent execution, hierarchical orchestration, and shared task state.

### G5. Execution Environment Independence

The Tool Runtime MUST be independent of individual execution backends.

The same Tool abstraction MAY be implemented using local Lisp functions, external processes, containers, or remote services.

### G6. Long-Term Persistence

Important execution state MUST be recoverable after process termination.

Persistent Task/Session state, Run/Step execution state, memory, and execution history MUST NOT depend exclusively on Lisp Image memory.

### G7. Security and Governance

The platform MUST provide:

- Capability-based authorization.
- Tool execution policies.
- Human approval.
- Secret management.
- Execution isolation.
- Audit logging.
- Resource budgets.

### G8. Lisp-native Programming

The system SHOULD expose declarative Lisp DSLs for defining:

- Plugins.
- Agents.
- Tools.
- Skills.
- Workflows.
- Policies.
- Runtime profiles.

### G9. Ecosystem Interoperability

The platform SHOULD support MCP, ACP, external Skills, and the versioned
plugin descriptor/service-contract model.

### G10. Incremental Evolution

The architecture MUST allow modules to be implemented, replaced, and upgraded independently.

## 2.2 Non-Goals

The following are explicitly outside the scope of v0.1:

1. Implementing an operating system kernel.
2. Implementing an LLM or training foundation models.
3. Implementing a GPU inference engine.
4. Implementing a browser engine.
5. Implementing a complete distributed database.
6. Implementing a new programming language.
7. Providing unrestricted autonomous code modification.
8. Requiring all plugins to be written in Common Lisp.
9. Requiring all execution tasks to run inside the Lisp Image.
10. Implementing a fully distributed Agent cluster in the initial release.

The system will reuse mature external infrastructure wherever appropriate.

---

# 3. Architectural Principles

## 3.1 Lisp-native First

Common Lisp is the primary implementation and extension language.

The system SHOULD use CLOS, Generic Functions, Macros, Conditions, and Restarts wherever they provide meaningful architectural value.

It MUST NOT introduce unnecessary abstraction layers merely to imitate architectures from other programming languages.

## 3.2 Runtime-first

The Runtime Kernel MUST be independent of concrete Agent applications.

Agent applications are consumers of Runtime services, not part of the Kernel.

## 3.3 Layered Modular Monolith with All-Plugin Composition

The implementation substrate MUST remain an in-process Modular Monolith.

Replaceable product capabilities MUST be composed at runtime as built-in core
plugins or extension plugins through the bootstrap host and kernel service
contracts (RFC-0008). Except for the minimal bootstrap host,
kernel/platform/foundation code, and protocol/service-definition libraries,
every product capability is provided by a plugin in a service-driven plugin
tree.

Internal components communicate through:

- Versioned service contracts and kernel service lookups.
- Scoped runtime context.
- CLOS objects and Generic Functions.
- Event Bus.
- Explicit interfaces.

External process communication uses defined protocols.

Modules SHOULD NOT be split into network services without a concrete operational
requirement.

## 3.4 Explicit Lifecycle

Every resource-owning component MUST have an explicit lifecycle.

Resource creation MUST establish an associated cleanup mechanism.

## 3.5 Explicit Dependency Management

Dependencies MUST be declared and resolved before component initialization.

Circular dependencies MUST be rejected unless a future RFC explicitly defines a supported cycle-resolution mechanism.

## 3.6 Explicit Execution Boundaries

Untrusted code MUST NOT execute inside the trusted Runtime merely because the implementation language supports dynamic loading.

Native Lisp plugins are trusted-code extensions.

Untrusted or third-party code MUST use isolated execution backends.

## 3.7 Persistent State Is Not Runtime State

Runtime objects and persistent domain state MUST be separated.

CLOS instances MAY contain transient operational state, but durable state MUST be represented through explicit persistence interfaces.

## 3.8 Versioned Contracts

Kernel APIs, plugin descriptors, service and event contracts, profiles, and
session formats are versioned compatibility surfaces. Breaking changes require
version negotiation or migration and documentation. Runtime composition uses
the canonical contracts in RFC-0002–RFC-0005 only; legacy profile aliases and
superseded composition entrypoints are not architectural contracts.

---

# 4. High-Level Architecture

## 4.1 Logical Architecture

```text
+------------------------------------------------------------+
|              Bootstrap Host (non-plugin)                   |
| Composition Manager (Profile/Bundle/Plan/Lock) | Kernel    |
| Plugin-tree boot/shutdown | Mode launch | Host diagnostics |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|     Kernel, Platform, Foundation & Protocol Libraries      |
|                       (non-plugin)                         |
| Context | Scopes | Fibers | Effects | Services | Events    |
| Plugin Manager & Lifecycle | Versioned Contracts           |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|             Composed Plugin Tree (RFC-0005)                |
| Built-in core plugins (:core/*) + extension plugins        |
| model/provider/tool/context/agent/workflow/integrations    |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|            Host-Launched Interfaces and Modes              |
|       REPL | CLI | TUI | Web UI | HTTP API | ACP | SDK      |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|                  Common Lisp Runtime                       |
| SBCL | CLOS | MOP | Conditions | Threads | ASDF | REPL      |
+------------------------------------------------------------+
```

Profiles compose the effective runtime through canonical `:configuration`,
`:bundles`, `:plugins`, and optional `:governance` sections. Plugin rows merge
by `:id` and capabilities are resolved only through kernel service contracts;
security, persistence, session, observability, memory, execution, and
orchestration are plugin-provided domains rather than hardwired runtime layers.

---

## 4.2 Architectural Layers

These layers describe responsibility boundaries; they do not imply that
replaceable capabilities are hardwired into the runtime.

### Layer 1: Lisp Runtime (non-plugin)

Lisp implementation, object system, threads, system loading, conditions and
restarts, and interactive development.

### Layer 2: Bootstrap Host, Runtime Kernel, and Protocol Libraries (non-plugin)

`ailh-boot` owns RFC-0005 composition resolution, composition plans/locks,
host-owned Runtime instance lifecycle orchestration (start/drain/stop/shutdown
through `bootstrap-start`/`bootstrap-shutdown`), plugin-tree boot/shutdown, and
mode launch. `ailh-services` supplies host runtime assembly/close facades over
that composition; future `ailh-operations` may coordinate deployment and
operations services without moving lifecycle into the Kernel. `ailh-kernel`
provides only single-Kernel start/stop and structured Context, Fibers, Scopes,
guarded Effects, Service Registry, Event Dispatcher, Plugin Manager, and
introspection. Platform/foundation primitives and protocol/service-definition
libraries provide OS adaptation, safe config/schema, and versioned contracts.
None of these layers contain product capabilities.

A Runtime instance is one host-orchestrated execution of a composition inside a
Lisp Image/process: one Kernel instance plus one active plugin tree, with host
services, Scope resources, health, and lifecycle state. The Lisp Image is the
RFC-0025 environment/build artifact; the Plugin Tree is the RFC-0005/0008
active plugin set inside that Runtime instance. Normal deployment runs one
primary Runtime instance per process; multiple isolated instances are limited
to embedding/tests. Runtime instance lifecycle, runtime leases/fencing, worker
registry, and scheduler recovery are never Kernel primitives (ADR D48).

### Layer 3: Built-in Core Plugins

Replaceable product capabilities composed through `:core/*` plugin rows and
versioned service contracts: model gateway, agent runtime, context, tools and
skills, workflow/orchestration, security, execution, session/persistence,
content/artifacts, integrations, observability, and control-facing services.

### Layer 4: Extension Plugins

Provider/integration plugins (`:provider/*`, MCP/LSP, storage, execution,
custom tools) implementing service contracts through the same kernel lifecycle.

### Layer 5: Host-Launched Modes and Applications

REPL, CLI, TUI, Web UI, HTTP API, ACP/SDK protocol modes, and product
applications consuming public host/application services and protocol contracts.

---

# 5. Kernel and Core Runtime Contracts (RFC-0002–RFC-0005)

The kernel (`ailh-kernel`) is capability-free: it provides only Context,
Fiber/Supervisor/Cancellation, Scope/resource ownership, Effect pipeline,
Service Registry, Event Dispatcher, Plugin Manager, and introspection. It MUST
NOT know agents, model providers, tools, sessions, workflows, or application
concerns. Higher-level capabilities are plugins selected by composition.

## 5.1 Context

- Structured fields: runtime id, execution id, parent context, plugin identity,
  active Scope, cancellation signal, trace/correlation metadata, and explicit
  execution metadata.
- Child contexts inherit parent metadata and cancellation relationships but
  remain isolated between unrelated executions.
- Context resolves services only through its bound kernel Service Registry;
  arbitrary context-key dependency injection is prohibited.
- Context never implicitly grants authorization, and its lifetime is bounded by
  its owning execution.

## 5.2 Scope, Fiber, and Cancellation

Scope is the sole resource ownership boundary. It has a unique id, optional
parent, resource records, cleanup handlers, lifecycle
`Created -> Active -> Closing -> Closed`, and cancellation relationships.
Resources register with their owning Scope; closure rejects new acquisition,
cancels related work, runs cleanup in deterministic reverse order, isolates and
reports failures, and is idempotent.

Fibers are explicit managed executions provided by the kernel interface with a
default implementation in `ailh-platform`. They support parent-child
relationships, cancellation propagation, failure reporting to a supervisor, and
execution metadata. `effect-fiber` denotes resource ownership by a Scope, not
execution semantics.

## 5.3 Effect Pipeline

An Effect is a constructed request for a controlled operation; construction MUST
NOT execute it. Execution follows one pipeline:

```text
construct -> submit -> resolve Context -> policy/authorization
 -> resolve EffectHandler -> execute -> result/error -> audit/trace
```

The pipeline supports cancellation and deadlines. Every handler declares its
effect type, identity/owner, required capabilities, execution requirements,
result/error contract, and resource-ownership requirements. External side
effects are auditable, retry behavior is explicit, and handlers execute inside
the applicable Context and Scope.

## 5.4 Service Registry

Every service definition includes a unique id, contract/interface,
implementation, version, owning plugin, lifecycle state, dependency
declarations, and optional configuration/metadata. Service lifecycle is
`Registered -> Initialized -> Available -> Unavailable -> Unregistered`, with
`Failed` reachable on unsafe initialization or execution; only `Available`
services resolve for normal work. The registry supports required/optional
dependencies, version constraints, cycle detection, controlled replacement,
compatibility validation, and consumer-impact analysis. Registration and
resolution are scoped and lifecycle-owned; removal respects dependents.

## 5.5 Event Dispatcher

Event contracts are registered in the event catalog. An event carries id, type,
version, source, timestamp, correlation id, optional causation id, and payload.
Subscriptions declare type/pattern, handler identity, owning plugin, execution
requirements, optional filters, priority, and dispatch mode. The dispatcher
supports synchronous and asynchronous dispatch, isolates and reports handler
failures, and automatically removes plugin subscriptions through Scope cleanup.

In-memory delivery is explicitly process-local and best-effort: it does not
persist across process termination, duplicate delivery is possible with async or
retry, and no global ordering is guaranteed. Durable delivery, replay, and
cross-process messaging belong to persistence/event-store plugins, never the
kernel event bus.

## 5.6 Plugin Lifecycle and Composition

Plugin lifecycle, manifest rules, and lifecycle operations are specified by
RFC-0003/RFC-0008; profile, bundle, composition plan/lock, and profile-switching
rules are specified by RFC-0005. The bootstrap host owns composition, while the
Plugin Manager owns lifecycle transitions. Neither is a plugin.

---

# 6. Plugin Architecture (RFC-0003, RFC-0008)

All product capabilities are composed as built-in core plugins (`:core/*`) or
extension/provider plugins through the same kernel lifecycle. The bootstrap
host is non-plugin and only resolves composition, creates the kernel, boots the
plugin tree, and launches modes.

## 6.1 Manifest v2 and Definition

Plugins are described by the versioned `plugin.sexp` manifest (manifest version
2 for external descriptors; built-in descriptors use the same shape with source
type `:built-in`). The safe reader binds `*read-eval*` NIL and bounds input.
Canonical fields are:

- `:id`, `:version`, `:system`, `:factory`, `:description`
- `:kernel-compatibility` (`:min-version`, `:max-version`)
- `:dependencies` (`:required`, `:optional`)
- `:lifecycle` entry points
- `:provides` and `:consumes` (`:services`, `:events`)
- `:configuration`, `:capabilities`, `:permissions`, `:metadata`

Legacy manifest fields and aliases are rejected. Built-in and external
descriptors share one contract; external manifests cannot claim built-in source
type. The static `plugin-definition` is immutable and the runtime
`plugin-instance` owns state, Context, Scope, configuration, services,
dependencies, and health.

## 6.2 Lifecycle States and Operations

```text
Discovered -> Registered -> Resolved -> Initialized -> Activated
                                                          |
                                                          v
Deactivating -> Stopped -> Unloaded
```

A plugin MAY enter `Failed` from any stage. Operations are `discover`,
`register`, `resolve`, `initialize`, `activate`, `deactivate`, `stop`, `unload`,
with deterministic dependency order, cycle rejection, bounded shutdown timeout,
failure isolation, and controlled restart/replacement/reinitialization through
normal dependency and governance checks. Jumping directly from discovery to
activation is prohibited.

Lifecycle-generic protocol is `plugin-resolve`, `plugin-initialize`,
`plugin-activate`, `plugin-deactivate`, `plugin-stop`, `plugin-unload`, and
`plugin-health`. Default methods do nothing except report `:healthy`. Every
activated plugin owns a Scope; resources and service/event registrations are
cleaned up deterministically on deactivation/stop, and unload happens only after
cleanup completes.

## 6.3 Packaging and Trust

A plugin package contains `plugin.sexp`, an ASDF system, source, optional
resources/migrations, and tests. ASDF handles code loading; the Plugin Manager
handles registration, resolution, configuration, lifecycle, services, resource
ownership, and unloading. ASDF and plugin dependency graphs remain distinct.

Native Lisp plugins are trusted-code extensions. Untrusted code MUST NOT execute
in the trusted Lisp image and MUST use an isolated execution boundary. Manifest
permissions are requests only; the Security Manager authorizes them, and
protected services additionally require explicit profile `:governance` trust
authorization where specified.

---

# 7. Lifecycle State Machines

## 7.1 Runtime Instance, Kernel, and Host Lifecycle

The bootstrap/application host (`ailh-boot`/`ailh-services`, future
`ailh-operations` orchestration) owns Runtime instance lifecycle: it resolves a
composition plan, creates one Kernel and Context, initializes/activates the
plugin tree in dependency order, and exposes the Runtime instance only after
required plugins are active and operationally ready. Shutdown stops accepting
new work, drains or preserves active work, deactivates/stops plugins in reverse
dependency order with bounded timeouts, closes scopes, and reports unresolved
failures. Kernel and platform packages start and stop independently without
loading any product plugin.

The Kernel exposes only single-Kernel start/stop and Context/Scope/Fiber/Effect/
Service/Event/Plugin lifecycle mechanisms. It MUST NOT provide a Runtime
Manager or `create-runtime`/`start-runtime`/`stop-runtime`/`dispose-runtime`
APIs. Runtime leases/fencing, worker registry, and scheduler recovery are
RFC-0015 persistence records plus future `ailh-operations` plugin services
(RFC-0018), not new Kernel primitives.

## 7.2 Run Lifecycle (RFC-0007)

Agent definitions are immutable registry records, not execution state. The
`:run-manager` service is the sole authority for bounded Agent execution (Run)
lifecycle:

```text
:created -> :queued -> :starting -> :running
                                      +-> :waiting -> :running
                                      +-> :finalizing -> :completed
                                                           :failed
                                                           :cancelled
                                                           :timed-out
```

Every Run owns a unique identity, Context, Scope, cancellation relationship,
limits, and event sequence. Terminal Runs are immutable; new execution creates
a new Run. Agent Loop implementations are replaceable and MUST NOT manage Run
state directly.

## 7.3 Task and Domain Lifecycle (RFC-0010)

Task is distinct from Run and follows
`:created -> :pending -> :ready -> :running`,
`:running -> :completed/:failed/:cancelled/:blocked`, and
`:blocked -> :ready` (reopen from failed/cancelled only under explicit retry
policy). Task dependencies form a DAG. Session, Workspace, Task, and Artifact
lifecycles and ownership boundaries are defined by RFC-0010; closing a Session
or archiving a Workspace does not delete Runs, Tasks, or Artifacts.

---

# 8. Event System Specification (RFC-0004)

Event types are declared in the event catalog with schema, version, and stable
identifier; payloads are validated against the declared contract before
publication. Events are immutable and carry an envelope with id, type, version,
source, timestamp, correlation id, optional causation id, and payload.

Subscriptions bind handler identity, owning plugin, event type/pattern,
optional filters, priority, execution requirements, and dispatch mode.
Synchronous handlers run in the publisher's execution flow and report failures
to the publisher; asynchronous handlers run as managed Fibers and report
failures through supervision/observability. Handler failures are isolated; one
failure MUST NOT terminate unrelated handlers or silently disappear.

```text
Synchronous dispatch:  publisher -> handler(s) in execution flow
Asynchronous dispatch: publisher -> managed Fiber per subscription -> report
```

Plugin deactivation removes its subscriptions through Scope cleanup; invalid
payloads and unregistered subscriptions receive no delivery. The kernel event
bus is process-local, best-effort, non-persistent, may duplicate async/retry
delivery, and guarantees no global ordering. Durable event logging, replay, and
cross-process delivery are provided by persistence plugins/event-store/outbox,
not by the Event Dispatcher.

Plugin lifecycle events (`:plugin/discovered`, `:plugin/registered`,
`:plugin/resolved`, `:plugin/initialized`, `:plugin/activated`,
`:plugin/deactivating`, `:plugin/stopped`, `:plugin/unloaded`,
`:plugin/failed`, and service/event registration changes) are observational and
MUST NOT block cleanup when publication fails.

---

# 9. Agent Runtime Architecture (RFC-0007, RFC-0009)

Agent Runtime is a composed capability implemented by built-in plugins, not a
kernel component. Core contracts are:

- `:agent-registry`: immutable Agent Definitions and version lookup.
- `:run-manager`: sole Run lifecycle authority (RFC-0007).
- `:agent-loop`: replaceable loop strategy consuming a Run, Context, limits,
  model gateway, tool executor, and context controller.
- `:context-controller`: context assembly, snapshots, budgets, and compaction.
- `:model-gateway`, `:tool-executor`, `:security-manager`: capability services
  consumed through contracts and guarded Effects, never concrete plugin classes.

The Agent Loop is an explicit, bounded state machine. It assembles context from
explicit sources, invokes model/tool capabilities through service/Effect
boundaries, records usage and steps, checks cancellation/deadlines/budgets at
safe points, and emits typed events through the event catalog. It MUST NOT call
providers or execute tools directly, and it MUST NOT recurse without bounds.

Agent Definitions are independent from Sessions, Workspaces, Tasks, and Runs.
Sessions/Workspaces/Tasks/Artifacts are domain services (RFC-0010); context
manager modules and snapshots are specified by RFC-0009.

---

# 10. Model Gateway (RFC-0006)

The Model Gateway is a built-in core plugin publishing `:model-gateway` and
`:provider-registry` service contracts. Provider plugins (`:provider/*`) adapt
vendor APIs behind the provider-neutral Model Request/Response/Stream IR and
register through the provider registry; capability modules never import
provider implementations.

Model requests are built from immutable Context Snapshots and include messages,
tools, model policy, sampling/output limits, and correlation metadata. Streaming
is incremental, normalized, bounded, cancelable, and respects deadlines via
kernel cancellation signals and Scopes. Provider errors, retries, fallback,
usage accounting, and credential references are handled inside provider/gateway
contracts. The runtime invokes model operations through guarded Effect/service
boundaries and records audit/trace metadata.

---

# 11. Tool and Skill Architecture (RFC-0009, RFC-0022)

Tool definitions are separated from execution. `:core/tool-registry` publishes
definitions with name, description, input schema, permission requirements, and
capability metadata; `:core/tool-executor` owns the centralized guarded
execution pipeline: schema validation/coercion, capability and policy
authorization, approval, sandbox/execution backend selection, timeout and
cancellation, output bounds, audit, and result normalization. Every tool call,
including built-ins and integrations, MUST pass this pipeline through the
`:tool/execute` Effect contract; no caller may bypass it.

Tools execute within the Run's Context/Scope; independent calls may run as
managed child Fibers only when policy enables parallelism, with deterministic
result ordering and cancellation propagation. Approval suspends the Run rather
than blocking unrelated work.

Skills are declarative guidance and resource definitions loaded by the skills
registry/plugins. They may contribute prompt sections, tool references, and
workflow guidance but cannot grant permissions, bypass policy, or execute code
directly.

---

# 12. Multi-Agent Orchestration

Orchestration is provided by plugins publishing `:orchestration-runtime`,
`:orchestration-scheduler`, `:subagent-manager`, and related domain services.
The scheduler coordinates Task DAGs, child Runs, delegation depth, concurrency,
and resource budgets through Run manager, Session/Workspace/Task services, and
kernel Fibers. Unlimited recursive delegation is prohibited by default.

Agents communicate only through explicit service calls or typed events with
correlation/causation metadata; they MUST NOT access another Agent's private
mutable state. Every child execution receives its own Context/Scope and
canonical agent/run identifiers; cancellation propagates along parent-child
links. Coordination models (supervisor/worker, hierarchical, pipeline, etc.)
reuse the same scheduler and execution contracts rather than adding private
runtime loops.

---

# 13. Execution Backend Architecture (RFC-0012, RFC-0030)

Execution is a replaceable plugin domain. `:core/execution-service` publishes
protected execution contracts and owns backend selection, authorization
integration, quotas, normalization, and audit; provider plugins
(`:provider/execution-local-process`, terminal, browser, computer, worktree and
future container/remote providers) implement the backend interface through the
same lifecycle. `ailh-execution-core` owns contracts, while provider adapters
remain implementation packages.

Execution requests support cancellation, deadline, resource limits, working
directory/environment controls, network/filesystem policy, and output bounds.
Results are normalized (execution id, status, exit code, output/artifact refs,
duration, usage, error); large output stays in content/artifact stores. Local
execution is restricted to trusted code; untrusted or untrusted-generated
workloads require an isolated execution boundary, with authorization and
isolation policy enforced before dispatch.

---

# 14. Persistence and Memory

Persistence is provided through `:persistence-service` contracts and backend
provider plugins (`:provider/persistence-*`, `:provider/session-*`,
`:provider/content-*`, `:provider/attachment-*`). Durable state is stored as
versioned records/DTOs through codecs and migrations; CLOS objects and Lisp
image identity are never persisted directly. Transaction boundaries and
outbox/event-store commit state transitions with durable domain events.

Session/Workspace/Task/Artifact domain ownership and state are defined by
RFC-0010. Durable event logging, replay, checkpointing, and recovery semantics
belong to persistence/recovery (RFC-0015/RFC-0028), not the kernel event bus.
Record ownership is isolated by domain; plugins must not mutate another
domain's tables.

Memory is an optional capability core plugin (RFC-0013) providing working,
episodic, semantic, and procedural memory through explicit retrieval/store
interfaces. Retrieval is opt-in and bounded, preserves provenance and trust
metadata, never silently overrides system/developer instructions, and treats
memory content as untrusted data.

---

# 15. Security and Permission Architecture

The `:core/security-manager` core plugin publishes protected security,
policy, capability, approval, audit, and decision-pipeline contracts. Security
authorization is independent of model output and is enforced at every guarded
boundary (tool execution, Effects, plugin registration, execution backends,
profile/composition governance, and high-risk file/network/process actions).

Capabilities are declared by plugins and tools, then granted by validated
policy; declarations are requests, never grants. Execution risk levels are 0
(read-only) through 4 (financial/irreversible), with explicit approval for
higher-risk or policy-required operations. Approval records bind request,
capability, principal/agent, Context/Run identity, validated arguments, and
expiration; changing arguments invalidates approval.

Secrets are credential references resolved through a credential/secret provider,
never literal manifest/profile/prompt values or unredacted logs/events. Native
Lisp plugins share the trusted image and are not a security sandbox; untrusted
plugins or generated code must run behind process/container/execution isolation
with least-privilege policy and explicit profile `:governance` trust where
protected services are involved.

---

# 16. DSL Specification

The system provides declarative Lisp DSLs.

DSL macros are compile-time interfaces to Runtime APIs.

Macros MUST NOT contain hidden lifecycle side effects during ordinary macro expansion.

## 16.1 Plugin DSL

Declarative plugin macros expand into a manifest v2 descriptor and lifecycle
entry points without executing lifecycle code or external side effects at
expansion time:

```lisp
(define-plugin :filesystem
  (:version "0.1.0")
  (:kernel-compatibility (:min-version "0.3.1"))
  (:dependencies (:required (:service :security)))
  (:provides (:services ((:id :filesystem :version "1.0"))
                        :events ((:type :filesystem/changed))))
  (:consumes (:services ((:id :security-manager :version "1.0"))))
  (:configuration (:optional (:root :read-only-p)))
  (:capabilities (:filesystem-read :filesystem-write))
  (:lifecycle (:resolve ... :initialize ... :activate ...
              :deactivate ... :stop ... :unload ... :health ...)))
```

Macro expansion produces descriptor metadata and class/factory bindings only;
validation, resolution, activation, service publication, and Scope resource
ownership occur through explicit Plugin Manager lifecycle operations.

## 16.2 Agent DSL

```lisp
(define-agent research-agent

  (:model :deepseek-reasoner)

  (:role
    "Research and analysis agent")

  (:skills
    :web-research
    :data-analysis)

  (:tools
    :web-search
    :market-data)

  (:memory
    :session
    :long-term)

  (:policy
    :read-only)

  (:budget
    :max-steps 30
    :max-tokens 50000))
```

## 16.3 Tool DSL

```lisp
(define-tool :filesystem-read

  (:description
    "Read a file from an authorized workspace")

  (:input-schema
    filesystem-read-schema)

  (:permission
    :filesystem.read)

  (:handler
    #'read-authorized-file))
```

## 16.4 Workflow DSL

```lisp
(define-workflow research-workflow

  (:input symbol)

  (step collect-data
    :agent data-agent)

  (step analyze-data
    :agent analyst-agent
    :after collect-data)

  (step review
    :agent reviewer-agent
    :after analyze-data)

  (step report
    :agent report-agent
    :after review))
```

The Workflow Compiler MUST validate:

- Step uniqueness.
- Dependency existence.
- Dependency cycles.
- Input and output compatibility.
- Execution policy.

## 16.5 Policy DSL

```lisp
(define-policy research-policy

  (allow :filesystem.read)

  (allow :network.request)

  (deny :shell.execute)

  (require-approval :filesystem.write)

  (limit :max-tool-calls 50)

  (limit :max-execution-time 600))
```

Policy evaluation MUST occur at execution time.

Compile-time validation does not replace runtime authorization.

## 16.6 DSL Implementation Rules

All DSLs MUST:

1. Have documented syntax.
2. Have deterministic macro expansion.
3. Validate required arguments.
4. Produce meaningful compilation errors.
5. Expose expansion for debugging.
6. Avoid unnecessary global state.
7. Support programmatic construction where appropriate.

Public DSL macros SHOULD be tested using macroexpansion tests.

---

# 17. Configuration and Profiles (RFC-0005)

Profiles, Bundles, and the Composition Manager are the only runtime composition
model. A canonical profile has:

```lisp
(:id "local"
 :version "1.0.0"
 :configuration (:provider-id :deepseek
                 :model "deepseek-chat"
                 :allow-network-p t
                 :max-turns 24)
 :bundles (:core-base :core-tools :core-model)
 :plugins
 ((:id :provider/deepseek
   :plugin :provider/deepseek
   :config (:credential-env "DEEPSEEK_API_KEY")))
 :governance (:trusted-plugins ...))
```

Canonical fields are `:id`, `:version`, `:configuration`, `:bundles`,
`:plugins`, plus optional `:extends`, `:patches`, and `:governance`. Plugin rows
merge by `:id` and carry `:plugin`, `:config`, `:disabled`, `:replace`, and
optional `:service-binding`. Flat composition fields and legacy bundle/plugin
aliases are not part of the schema.

Configuration precedence is fixed and deterministic:

```text
Plugin Defaults
  -> Bundle Configuration
  -> Profile Configuration
  -> Environment Configuration
  -> Explicit Runtime Overrides
```

The Composition Manager recursively resolves bundles with version constraints
and cycle detection, validates plugin dependencies and conflicts, applies
governance, and produces a deterministic Composition Plan and Lock Manifest
(profile/bundle/plugin versions, resolved dependencies, configuration
fingerprints, compatibility data). Activation initializes/activates in
dependency order only after validation; profile switching computes
shared/added/removed plugin differences, protects active executions and
resource ownership, applies lifecycle operations in dependency-safe order, and
preserves consistency on failure. All profiles share one kernel.

Secrets are references (environment variables or secret providers), never
literal values in profiles/manifests; diagnostics and lock manifests redact
sensitive values while retaining fingerprints.

---

# 18. ASDF System Architecture

ASDF systems and packages are the code-loading and implementation substrate;
runtime composition is the bootstrap host plus the composed plugin tree.
Systems have one-way dependencies and circular dependencies are prohibited.
The authoritative module/system disposition lives in
[architecture.md](../architecture.md) and
[future-module-map.md](../future-module-map.md); architecture guards enforce
the boundary.

## 18.1 System Roles

```text
Non-plugin infrastructure:
  ailh-kernel, ailh-platform, ailh-foundation, ailh-config
      kernel contracts, OS/runtime adaptation, safe config/schema/primitives
  protocol/service-definition libraries
      ailh-agent-protocol, ailh-event-catalog, ailh-definition-registry,
      ailh-ir, versioned event/service/value/condition contracts
  ailh-boot
      capability-free bootstrap host and RFC-0005 Composition Manager
      (Bundle/Profile/Composition/Plan/Lock, plugin-tree activation)

Built-in core plugin substrate (L2 capability modules):
  ailh-llm, ailh-llm-providers, ailh-security, ailh-execution-core,
  ailh-execution-adapters, ailh-tools, ailh-builtins, ailh-persistence,
  ailh-session, ailh-content, ailh-agent-runtime, ailh-context,
  ailh-context-bridge, ailh-workflow, ailh-skills, ailh-orchestration*,
  ailh-integrations, ailh-observability, and Phase 2 domain modules
  (ailh-workspace, ailh-task); each exposes :core/* plugin rows/services

Host/application layer (L3):
  ailh-services   canonical profile-file/runtime-config and host Runtime
                  instance assembly/close facades
  ailh-application application service facades
  ailh-protocols, ailh-control control/ACP/SDK protocol adapters
  ailh-management narrow plugin-store management (no composition ownership)
  ailh-runtime    deleted; responsibilities live in ailh-boot/ailh-services

Experience layer (L4):
  ailh-cli, and future devtools/workbench; thin clients over public services

Extension/provider packages:
  examples/plugins/*, ailh-plugin-hello, future external plugin packages with
  plugin.sexp descriptors implementing service contracts

Tests:
  ailh-tests architecture guards, contract tests, profile/plugin-tree matrices
```

`ailh-boot` depends only on kernel/platform/foundation primitives and protocol
contracts; capability modules never depend on `ailh-boot`, `ailh-services`,
`ailh-application`, `ailh-control`, or `ailh-management`. `ailh-services`
resolves canonical profiles through the Composition Manager and publishes host
facades; `ailh-application` and control/CLI/Emacs consume public services and
protocols only. Service/application resolution uses the kernel service registry
and scoped Context, never concrete core plugin construction. The concrete
system list, ownership, and dependency direction are recorded by the
architecture inventory and enforced by tests.

---

# 19. Observability

The system MUST provide structured operational visibility.

## 19.1 Logging

Logs SHOULD include:

- Timestamp.
- Severity.
- Component.
- Runtime ID.
- Agent ID.
- Task ID.
- Trace ID.
- Correlation ID.
- Message.
- Structured metadata.

Sensitive information MUST be redacted.

## 19.2 Metrics

Recommended metrics:

```text
runtime_uptime
plugin_loaded_total
plugin_failed_total

agent_execution_total
agent_execution_duration
agent_execution_failed_total

model_request_total
model_request_duration
model_token_usage
model_cost

tool_execution_total
tool_execution_duration
tool_execution_failed_total

task_queue_depth
task_execution_duration
task_retry_total

memory_retrieval_total
memory_retrieval_duration
```

## 19.3 Tracing

Every Task MUST have a Trace ID.

Model requests, Tool executions, Agent delegations, and external executions SHOULD be represented as spans.

Trace context MUST propagate across process boundaries through explicit metadata.

---

# 20. Testing Specification

Testing is a mandatory part of the architecture.

The system MUST support unit tests, integration tests, contract tests, property-based tests, and end-to-end tests.

## 20.1 Testing Framework

FiveAM is the recommended initial testing framework.

Tests SHOULD be organized by ASDF system.

## 20.2 Test Categories

### A. Kernel Contract Tests

Required tests:

- Structured Context fields, parent-child propagation, service registry binding, and no context-key DI.
- Scope ownership, nested closure, deterministic reverse cleanup, idempotency, and failure isolation.
- Fiber parent-child relationships, cancellation propagation, and supervisor failure reporting.
- Effect construction/execution separation, handler resolution, authorization, deadline/cancellation, and audit metadata.
- Service lifecycle states, availability resolution, dependency/version checks, replacement, and consumer impact.
- Event catalog/schema validation, subscription filters/priorities, sync/async dispatch, failure isolation, and in-memory delivery semantics.

### B. Plugin Tests

Required tests:

- Plugin manifest v2 safe parsing, legacy-field rejection, and source-type checks.
- Discovery, registration, dependency/version/kernel compatibility resolution, and cycle/conflict rejection.
- Resolve/initialize/activate/deactivate/stop/unload transitions and deterministic dependency order.
- Reverse dependency shutdown, bounded timeout, failure isolation, controlled restart/replacement/recovery.
- Failed-stage rollback, Scope cleanup, health checks, protected-service governance, and no stale registrations.
- Repeated lifecycle invocation, concurrent start/stop serialization, and resource cleanup.

### C. Event System Tests

Required tests:

- Event type registration and payload schema validation.
- Event subscription/unsubscription and scope-based cleanup.
- Subscription filters, priority ordering, and one-shot subscriptions.
- Synchronous and asynchronous dispatch.
- Handler failure isolation/reporting and cancellation.
- Concurrent publishing and in-memory delivery semantics.

### D. Agent Runtime Tests

Required tests:

- Agent Definition registration/versioning and Run manager lifecycle transitions.
- Kernel Context/Scope binding and cancellation propagation for Runs.
- Context assembly/snapshot immutability, model request construction, and response normalization.
- Model/tool Effect boundaries, guarded tool authorization/approval, multi-step execution, and budgets.
- Timeout, suspend/resume, cancellation, handoff/delegation, recovery, and final outcome.

### E. Model Gateway Tests

Required tests:

- Request normalization.
- Response normalization.
- Provider selection.
- Provider fallback.
- Streaming.
- Tool call normalization.
- Provider errors.
- Timeout.
- Usage tracking.
- Cost calculation.

### F. Tool Tests

Required tests:

- Tool registration.
- Input schema validation.
- Permission enforcement.
- Approval requirement.
- Execution timeout.
- Cancellation.
- Result normalization.
- Failure reporting.

### G. Multi-Agent Tests

Required tests:

- Task creation.
- Task assignment.
- Task delegation.
- Message delivery.
- Concurrent execution.
- Budget enforcement.
- Delegation depth.
- Task cancellation.
- Worker failure.
- Result aggregation.

### H. Persistence Tests

Required tests:

- Session persistence.
- Task persistence.
- Event persistence.
- Memory persistence.
- Transaction rollback.
- Process restart recovery.
- Schema migration.

### I. DSL Tests

Required tests:

- Macro expansion.
- Invalid syntax.
- Missing required fields.
- Duplicate declarations.
- Dependency validation.
- Workflow cycle detection.
- Policy compilation.
- Runtime registration.

## 20.3 Property-Based Testing

The following invariants SHOULD be tested with generated inputs.

1. A constructed Effect MUST NOT execute until submitted through a registered handler.
2. A closed Scope MUST NOT execute cleanup more than once.
3. A dependency graph with a cycle MUST be rejected.
4. A service in a non-Available state MUST NOT resolve for normal execution.
5. An unauthorized Tool MUST never execute.
6. A terminal Run or Task MUST NOT transition or mutate.
7. A completed Task MUST have a terminal result.
8. Runtime shutdown MUST leave no active owned resources.

## 20.4 Concurrency Testing

Concurrency tests MUST cover:

- Simultaneous service lookup.
- Concurrent event dispatch.
- Concurrent task submission.
- Plugin shutdown during active task execution.
- Cancellation races.
- Duplicate task scheduling.
- Resource cleanup races.

Tests MUST use deterministic synchronization primitives where possible rather than relying on arbitrary sleeps.

## 20.5 Integration Testing

External systems MUST be replaceable by test doubles.

Required integration environments:

- Mock LLM Provider.
- Local HTTP Server.
- Temporary PostgreSQL Database.
- Mock MCP Server.
- Temporary Filesystem Workspace.
- Mock Execution Backend.

Real external API tests MUST be optional and MUST NOT be required for ordinary CI.

## 20.6 Acceptance Criteria

The kernel/plugin release is acceptable only when:

1. Kernel starts/stops without loading product plugins.
2. Context, Scope, Fiber/cancellation, guarded Effect pipeline, Service Registry, and Event Dispatcher contracts pass their RFC-0002–RFC-0004 tests.
3. Plugin Manager/manifest v2 lifecycle and deterministic dependency handling pass RFC-0003/RFC-0008 tests.
4. Composition Manager resolves canonical Profiles/Bundles to deterministic plans/locks and profile switching preserves active execution/resources.
5. Runtime introspection can inspect active services, plugins, resources, and health.
6. Failure isolation, cleanup, and shutdown timeout behavior are verified.

The first Agent Runtime release is acceptable only when:

1. At least two model providers can be used through the provider-neutral gateway.
2. Run lifecycle, Agent Loop, Context Snapshots, and guarded tool calling work.
3. Streaming, cancellation, budgets/deadlines, and handoff/delegation are enforced.
4. Session/Task/Workspace/Artifact boundaries and persistence/outbox are implemented.
5. Typed events and execution traces are observable.

---

# 21. Development and Implementation Guidelines

## 21.1 Coding Standards

All source code MUST follow consistent Common Lisp conventions.

Recommended:

- Lowercase symbol names.
- Hyphen-separated identifiers.
- Explicit package definitions.
- Exported public interfaces.
- Small, composable functions.
- Generic Functions for meaningful polymorphism.
- Macros only where they provide genuine declarative value.
- Explicit resource ownership.
- Conditions for exceptional states.

## 21.2 Error Handling

The system SHOULD distinguish:

- Domain Errors.
- Runtime Errors.
- Integration Errors.
- Recoverable Conditions.
- Fatal Conditions.

`handler-case` SHOULD be used for ordinary local error handling.

`handler-bind` and Restarts SHOULD be used where dynamic recovery is meaningful.

Errors MUST NOT be silently swallowed.

## 21.3 Concurrency

Bordeaux-Threads is the initial portability abstraction.

The implementation MUST document any SBCL-specific concurrency behavior.

Thread-local or dynamically bound state MUST NOT be assumed to propagate automatically.

## 21.4 External Dependencies

External dependencies MUST be isolated behind interfaces.

Replacing an HTTP client, database backend, or concurrency implementation SHOULD NOT require changes to Agent business logic.

## 21.5 Documentation

Every public module MUST document:

- Purpose.
- Public API.
- Object model.
- Lifecycle.
- Dependencies.
- Error behavior.
- Thread-safety guarantees.
- Usage examples.
- Tests.

---

# 22. Implementation Roadmap

Implementation status, completion definitions, and the active task sequence
are tracked in [docs/roadmap.md](../roadmap.md). The architecture follows
RFC-0002–RFC-0005 in dependency order: kernel baseline and naming,
Fiber/Context/Scope/Effect execution model, Plugin Manager and manifest v2,
Service Registry and Event System, Profiles/Bundles/Composition Manager, host
and protocol convergence, then Phase 2 domain contracts and capability
plugins. Each step is complete only when its RFC acceptance criteria and
architecture guards pass.

---

# 23. Architectural Decision Records

The following decisions are binding for v0.1 unless superseded by a later RFC.

| ADR | Decision | Status |
|---|---|---|
| ADR-001 | SBCL is the primary implementation | Accepted |
| ADR-002 | CLOS is the native Runtime object model | Accepted |
| ADR-003 | Initial deployment is an in-process Modular Monolith; runtime composition is All-Plugin | Accepted |
| ADR-004 | Kernel scopes and contexts define resource ownership boundaries | Accepted |
| ADR-005 | Plugins use explicit lifecycle protocols | Accepted |
| ADR-006 | Effects execute only through registered handlers and the guarded pipeline; resources are Scope-owned | Accepted |
| ADR-007 | Event Bus is in-memory and independent of persistent Event Log | Accepted |
| ADR-008 | Agent and Task states are separate | Accepted |
| ADR-009 | Model Gateway normalizes provider APIs | Accepted |
| ADR-010 | Tools use capability-based authorization | Accepted |
| ADR-011 | External execution is isolated from the Lisp Image | Accepted |
| ADR-012 | PostgreSQL is the initial default persistence backend provider | Accepted |
| ADR-013 | MCP is the initial external Tool interoperability protocol | Accepted |
| ADR-014 | ACP is a planned Agent interoperability interface | Proposed |
| ADR-015 | DSLs are implemented using Common Lisp macros | Accepted |
| ADR-016 | Runtime state and persistent state are separate | Accepted |
| ADR-017 | Multi-Agent execution uses a shared Scheduler | Accepted |
| ADR-018 | Kernel execution model uses Fibers, structured Context, Scope ownership, and guarded Effects (RFC-0002/0003) | Accepted |
| ADR-019 | Plugin lifecycle and manifest v2 follow RFC-0003/0008; composition follows RFC-0005 | Accepted |
| ADR-020 | Service and event semantics follow RFC-0004; kernel event delivery is in-memory best-effort | Accepted |

---

# 24. Related RFCs

The canonical RFC index is [docs/rfcs/README.md](README.md). RFC-0002–RFC-0005
define kernel execution, plugin lifecycle, service/event, and composition
contracts that this document summarizes. RFC-0006–RFC-0030 define model,
agent, session/workspace/task, orchestration, execution/isolation,
persistence/recovery, workflow/tools/skills, security/governance, DSL,
observability, and experience domains. RFC-0007 is authoritative for Run
lifecycle; RFC-0010 for Session/Workspace/Task/Artifact ownership. Where an
older summary in this document conflicts with a dedicated RFC, the dedicated
RFC governs.

---

# 25. Final Architectural Statement

AILisp Harness is a Lisp-native Agent Computing Environment built on a small,
capability-free kernel. The kernel provides structured Context, Fibers,
Scopes, guarded Effects, a Service Registry, an Event Dispatcher, and Plugin
Manager; all product capabilities are composed plugins.

The bootstrap host resolves canonical RFC-0005 profiles into a deterministic
composition plan, activates plugins through RFC-0003/0008 lifecycle contracts,
and never carries capability business logic. Built-in core plugins provide
model access, agent runtime, tools, memory, execution, persistence, security,
workflows, and observability through versioned services and scoped resources.
Extension plugins supply providers and integrations through the same contracts.

Every execution is bounded, observable, cancelable, and recoverable: Fibers and
Scopes own work and resources, Effects route external operations through
policy and authorization, Events communicate without becoming a durable queue,
and persistence owns durable state. Common Lisp remains the native language for
the runtime, object model, configuration, DSLs, and interactive environment.

**Core principle:** build the kernel as a small programmable runtime, compose
capabilities as lifecycle-managed plugins, and route every side effect through
explicit scope, service, effect, and governance boundaries.

---

**End of RFC-0001**

**Version:** 0.1.0  
**Status:** Accepted
**Next Milestone:** RFC-0006 — Model Gateway and Provider Protocol
