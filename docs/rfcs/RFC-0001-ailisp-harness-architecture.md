# RFC-0001: AILisp Harness Architecture

**Title:** AILisp Harness — Architecture and Runtime Specification  
**RFC:** 0001  
**Version:** 0.1.0  
**Status:** Accepted
**Date:** 2026-12-22  
**Language:** Common Lisp  
**Primary Implementation:** SBCL  
**Architecture:** Modular Monolith implementation layers with All-Plugin Runtime composition
**Category:** Software Architecture / Agent Runtime  
**Target:** Long-term Personal Agent Computing Environment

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

An Agent definition describes identity, configuration, capabilities, and policies. An Agent Instance represents a concrete execution context.

### G4. Multi-Agent Orchestration

The system MUST support task delegation, message passing, concurrent execution, hierarchical orchestration, and shared task state.

### G5. Execution Environment Independence

The Tool Runtime MUST be independent of individual execution backends.

The same Tool abstraction MAY be implemented using local Lisp functions, external processes, containers, or remote services.

### G6. Long-Term Persistence

Important execution state MUST be recoverable after process termination.

Persistent task state, Agent state, sessions, memory, and execution history MUST NOT depend exclusively on Lisp Image memory.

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

## 3.8 Backward Compatibility

Public Kernel APIs MUST be versioned.

Breaking changes MUST be documented.

Experimental interfaces MUST be clearly marked.

Runtime composition uses profile plugin rows/bundles and kernel service
contracts directly. Flat profile composition fields, profile plugin-directory
discovery, and a runtime-capability registry bridge are not part of this
architecture.

---

# 4. High-Level Architecture

## 4.1 Logical Architecture

```text
+------------------------------------------------------------+
|              Bootstrap Host (non-plugin)                   |
|                                                            |
| Profile/bundle/patch composition | Kernel/context/catalog  |
| Plugin-tree boot/shutdown | Mode launch | Host diagnostics |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|     Kernel, Platform, Foundation & Protocol Libraries      |
|                       (non-plugin)                         |
|                                                            |
| Runtime Context | Service Registry  | Events | Effects      |
| Plugin Lifecycle | Service Contracts | Shared Primitives    |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|      Service-Driven Plugin Tree (profile-composed)         |
|                                                            |
| Built-in Core Plugins: security, execution, model gateway, |
| tools/skills, context, agent, orchestration, workflow,     |
| session/persistence, observability, control                |
|                                                            |
| Extension Plugins: providers, MCP/LSP, memory, custom tools |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|            Host-Launched Interfaces and Modes              |
|       REPL | CLI | TUI | Web UI | HTTP API | ACP | SDK      |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|                  Common Lisp Runtime                       |
|                                                            |
| SBCL | CLOS | MOP | Conditions | Threads | ASDF | REPL      |
+------------------------------------------------------------+
```

Profiles select the effective plugin tree through `:plugin-bundles`,
`:disabled-plugin-bundles`, `:trusted-plugins`, and `:plugins` rows. Security,
persistence, session, observability, memory, execution, and orchestration are
plugin-provided service domains rather than non-plugin cross-cutting
infrastructure.

## 4.2 Architectural Layers

These layers describe responsibility boundaries; they do not imply that
replaceable capabilities are hardwired into the runtime.

### Layer 1: Lisp Runtime (non-plugin)

Responsibilities:

- Lisp implementation.
- Object system.
- Thread management.
- System loading.
- Conditions and Restarts.
- Interactive development.

### Layer 2: Bootstrap Host, Runtime Kernel, and Protocol Libraries (non-plugin)

Responsibilities:

- Layered profile/bundle/patch composition and plugin-tree boot/shutdown.
- Runtime Context.
- Service Registry and service-driven plugin lifecycle.
- Event Bus.
- Effect Management.
- Dependency Resolution and Runtime Introspection.
- Protocol/service-definition libraries that define versioned contracts.

### Layer 3: Built-in Core Plugins

Responsibilities:

- Model Gateway and provider registry.
- Tool Registry, guarded execution pipeline, and built-in tools.
- Context assembly, prompt sections, budgets, compaction, and artifacts.
- Agent Loop, agent registry/manager, lifecycle, pause/resume, and recovery.
- Orchestration, workflow, skills, scheduler, and subagent coordination.
- Security, approval, policy, execution service, and execution backends.
- Session/persistence, observability, and host-control services.

### Layer 4: Extension Plugins

Responsibilities:

- Concrete model provider implementations.
- MCP/LSP and other external integrations.
- Alternate storage, memory, execution, or tool providers.
- Skills, workflows, and custom capability plugins.

### Layer 5: Host-Launched Modes and Applications

Responsibilities:

- REPL, CLI, TUI, Web UI, HTTP API, ACP/SDK protocol modes.
- Research, coding, quant, knowledge, and custom applications consuming
  versioned service contracts through the bootstrap host.

---

# 5. Runtime Kernel Specification

The Runtime Kernel is the most important foundational component.

It MUST be usable independently of the LLM and Agent subsystems. The kernel is
capability-free: it knows plugin lifecycle, services, contexts, events, scopes,
effects, and introspection, but MUST NOT know agents, model providers, tools,
sessions, workflows, or application concerns. Capabilities are supplied by
plugins in the service-driven plugin tree; plugin activation follows service
availability rather than hardwired module construction.

## 5.1 Kernel Modules

```text
kernel/
├── context.lisp
├── services.lisp
├── lifecycle.lisp
├── events.lisp
├── effects.lisp
├── conditions.lisp
├── dependencies.lisp
├── configuration.lisp
├── registry.lisp
└── introspection.lisp
```

## 5.2 Runtime Context

A Runtime Context is a scoped dependency-injection context owned by the kernel
or by a plugin/agent scope. It is not a service container: services are
published as versioned definitions in the kernel service registry, and each
context is bound to the authoritative registry or to a scoped registry overlay.

It provides:

- Scoped dependency-injection entries and a parent/child context chain.
- An authoritative service registry binding for service resolution.
- Kernel-managed Plugin Registry, Event Bus, Effect Registry, Runtime
  Configuration, Lifecycle State, and Runtime Metadata.

### CLOS Definition

Conceptual shape:

```lisp
(defclass context ()
  ((parent
    :initarg :parent
    :initform nil
    :reader context-parent)

   (children
    :initform nil
    :reader context-children)

   (service-registry
    :initarg :service-registry
    :initform nil
    :reader context-service-registry)

   (disposed-p
    :initform nil
    :reader context-disposed-p)))
```

### Kernel API

```lisp
(make-context &key parent)

(context-child parent)

(context-bind-service-registry context registry)

(context-service-registry context)

(ensure-context-service-registry context)

(context-install-service context service-id value
                         &key contract-version owner)

(context-resolve-service context service-id)
```

`context-resolve-service` resolves only through the context's bound service
registry and returns `(values value found-p)`. Contexts without a bound
registry resolve nothing; there is no context-key fallback.

Contexts, scopes, and service registries may be marked isolated (`:isolated t`)
as strict lookup boundaries. An isolated boundary keeps its parent link for
ownership and kernel inheritance but performs no parent fallback for key,
contribution, or service lookup. `isolate` returns a strictly isolated view of a
context, scope, or service registry (copying effective state when `:copy-p` is
true), and `with-isolated-service` runs a body with one service installed in an
isolated derived context.

Direct context-key helpers (`context-set`, `context-get`, `context-has-p`,
`context-remove`, `context-keys`) are not a service-resolution mechanism.
Service consumers MUST use `context-resolve-service` or a domain helper;
context-key operations remain only for reviewed infrastructure entries (the
kernel diagnostics sink). Direct operations on the diagnostics key are
restricted to the diagnostics implementation.

Kernel lifecycle is explicit: `kernel-start` activates the composed plugin
tree and `kernel-stop` stops it. Host/application code that needs a runtime
resolves the `:host/runtime` service through the bootstrap host's service
registry; there is no global runtime pointer stored under a context key.

### Dynamic Runtime Binding

Runtime and context values MUST NOT be stored as implicit global dynamic
pointers. Code receives the required context or runtime explicitly, or resolves
`:host/runtime` through the host service registry.

Dynamic bindings MUST NOT be assumed to propagate automatically across threads
or processes. Background tasks MUST explicitly capture and restore the required
context or runtime.

## 5.3 Service Registry

Services are versioned runtime dependencies published by plugins through the
kernel service registry. The registry is the single authoritative source for
service resolution; contexts bind to the registry rather than storing services
under context keys.

### API

```lisp
(make-service-registry &key parent)

(service-registry-register registry service-id
                           &key dependencies inject factory value
                                scope owner contract-version)

(service-registry-find registry service-id)

(service-registry-resolve registry service-id &key context)

(service-registry-unregister registry service-id)

(service-registry-ids registry &key include-inherited)

(context-bind-service-registry context registry)

(ensure-context-service-registry context)

(context-install-service context service-id value
                         &key contract-version owner)

(context-resolve-service context service-id)
```

### Service Ownership

Service definitions declare dependencies, an injection map, a factory or
constant value, a resolution scope (`:singleton` or `:transient`), an owner,
and a contract version. Plugins publish services during their lifecycle
through `plugin-provide-service` or `service-registry-register`, with
registration cleanup owned by the plugin scope effect. Service providers are
managed by plugin lifecycle and health; services do not have a separate
start/stop/health lifecycle.

### Requirements

1. Service IDs MUST be unique in the effective registry unless replacement or
   local overlay semantics explicitly authorize an override.
2. Duplicate local registration MUST fail unless replacement is explicitly
   authorized.
3. Service resolution MUST return the resolved service object; missing
   required services MUST fail closed.
4. Service dependencies MUST be validated and cycles MUST be rejected.
5. A child registry overlay MUST shadow parent definitions without mutating the
   parent; removing a local override restores parent resolution.
6. Services MUST declare lifecycle ownership and cleanup MUST be idempotent.
7. Protected service contracts MUST enforce contract version, permissions, and
   trust authorization on every registration path, including scoped overlays.

## 5.4 Dependency Injection

The Kernel MUST support explicit dependency injection.

A service MAY declare dependencies:

```lisp
(defclass market-data-service ()
  ((database
    :initarg :database
    :reader market-database)

   (http-client
    :initarg :http-client
    :reader market-http-client)))
```

A plugin descriptor declares service dependencies and injection mappings:

```lisp
(:required-service-injections
 ((:id :database :contract-version "1.0")
  (:id :http-client :contract-version "1.0")))

(:optional-service-injections
 ((:id :observability-hooks)))
```

The Dependency Resolver MUST:

1. Build a dependency graph.
2. Detect missing dependencies.
3. Detect cycles.
4. Verify service contract versions and compatibility.
5. Calculate initialization order.
6. Calculate reverse shutdown order.
7. Reject unresolved mandatory dependencies.

Optional service injections MUST NOT fail startup when absent; missing required
injections MUST fail closed in profile-composed runtimes.

## 5.5 Effect Management

An Effect represents a resource or side effect that must be cleaned up.

Examples:

- Event subscription.
- Background task.
- File watcher.
- Network connection.
- Service registration.
- Tool registration.

### CLOS Definition

```lisp
(defclass effect ()
  ((description
    :initarg :description
    :reader effect-description)

   (owner
    :initarg :owner
    :reader effect-owner)

   (disposed-p
    :initform nil
    :reader effect-disposed-p)

   (failed-p
    :initform nil
    :reader effect-failed-p)

   (condition
    :initarg :condition
    :initform nil
    :accessor effect-condition)))
```

### API

```lisp
(make-effect cleanup-function &key description owner)

(scope-add-effect scope effect)

(effect-dispose effect)

(dispose-effects effects)

(plugin-register-effect cleanup-function &key description)
```

`plugin-register-effect` attaches a cleanup effect to the current plugin scope.
Cleanup ordering and disposal are owned by the scope.

Requirements:

- Cleanup MUST be idempotent.
- Cleanup SHOULD execute in reverse registration order.
- Cleanup failures MUST be recorded.
- One cleanup failure MUST NOT prevent unrelated cleanup operations.
- Effects MUST have an identifiable owner.

---

# 6. Plugin Architecture

The bootstrap host owns composition: it resolves layered profiles, bundles, and
patches into an effective plugin tree, creates the kernel/context/catalog, and
activates plugins in service-dependency order. Built-in core plugins and
extension plugins use the same kernel lifecycle and publish or consume
versioned service contracts; the host, kernel, platform, foundation, and
protocol libraries are not plugins. Profiles select plugins only through
`:plugin-bundles` and `:plugins` rows; flat capability fields are not part of
the profile schema.

## 6.1 Plugin Definition

A Plugin is a runtime-managed extension package.

It MAY provide:

- Services.
- Tools.
- Agents.
- Skills.
- Event Handlers.
- Model Providers.
- Execution Backends.
- Workflow Components.
- UI Extensions.

### Base Class

```lisp
(defclass harness-plugin ()
  ((id
    :initarg :id
    :reader plugin-id)

   (name
    :initarg :name
    :reader plugin-name)

   (version
    :initarg :version
    :reader plugin-version)

   (dependencies
    :initarg :dependencies
    :initform nil
    :reader plugin-dependencies)

   (capabilities
    :initarg :capabilities
    :initform nil
    :reader plugin-capabilities)

   (state
    :initform :discovered
    :accessor plugin-state)

   (context
    :accessor plugin-context)

   (effects
    :initform nil
    :accessor plugin-effects)))
```

## 6.2 Plugin Lifecycle Generic Functions

```lisp
(defgeneric plugin-resolve (plugin resolver))

(defgeneric plugin-install-resources (plugin context))

(defgeneric plugin-initialize (plugin context))

(defgeneric plugin-start (plugin context))

(defgeneric plugin-stop (plugin context))

(defgeneric plugin-dispose (plugin context))

(defgeneric plugin-health (plugin context))
```

All lifecycle methods MUST be safe against repeated invocation or explicitly reject invalid repeated transitions.

## 6.3 Plugin Protocol

A plugin MUST implement the lifecycle protocol.

```text
DISCOVERED
    |
    v
RESOLVED
    |
    v
INSTALLED
    |
    v
INITIALIZED
    |
    v
STARTED
    |
    v
STOPPING
    |
    v
STOPPED
    |
    v
DISPOSED
```

Failure transitions:

```text
RESOLVED
    |
    v
INSTALLING
    |
    +------> FAILED
    |
    v
INITIALIZED
    |
    +------> FAILED
    |
    v
STARTED
    |
    +------> FAILED
```

A failed installation MUST trigger rollback of successfully acquired resources.

A failed shutdown MUST NOT prevent the remaining cleanup operations.

## 6.4 Plugin Package Format

Recommended package structure:

```text
example-plugin/
├── plugin.sexp
├── example-plugin.asd
├── src/
│   ├── package.lisp
│   ├── plugin.lisp
│   ├── services.lisp
│   └── tools.lisp
├── skills/
├── agents/
├── workflows/
├── hooks/
├── mcp/
├── resources/
└── README.md
```

### Manifest

The implementation uses `plugin.sexp` descriptors read safely with
`*read-eval*` NIL, bounded input, and no code evaluation during parsing.
Compiled-in core catalog descriptors use the same descriptor shape with source
type `:built-in`, while external descriptors default to `:external`.

```lisp
(:id :example
 :system "example-plugin"
 :factory "EXAMPLE-PLUGIN:MAKE-PLUGIN"
 :description "Example AILisp Harness plugin"
 :version "0.1.0"
 :runtime-min-version "0.3.1"
 :manifest-version 1
 :service-contracts ((:id :example/service :version "1.0"))
 :required-service-injections
 ((:id :model-gateway :contract-version "1.0"))
 :permissions (:filesystem.read))
```

### Plugin Compatibility

Plugin compatibility MUST be evaluated across three independent dimensions:

1. Manifest compatibility.
2. Service/contract compatibility.
3. Runtime compatibility.

External plugins MUST use the same descriptor contract and kernel plugin
lifecycle.

## 6.5 Plugin Isolation

Two plugin execution classes are defined.

### Native Plugin

Runs inside the trusted Lisp Image.

Requirements:

- Explicit trust.
- Version compatibility.
- Dependency validation.
- Lifecycle ownership.
- Effect cleanup.

### External Plugin

Runs outside the trusted Lisp Image.

Possible environments:

- Python.
- Node.js.
- Rust.
- Go.
- MCP Server.
- Container.
- Remote Process.

External plugins MUST communicate through defined protocol adapters.

---

# 7. Lifecycle State Machines

## 7.1 Runtime Lifecycle

```text
CREATED
   |
   v
INITIALIZING
   |
   v
READY
   |
   v
STARTING
   |
   v
RUNNING
   |
   v
STOPPING
   |
   v
STOPPED
   |
   v
DISPOSED
```

Failure state:

```text
INITIALIZING / STARTING
           |
           v
         FAILED
           |
           v
        CLEANUP
           |
           v
        STOPPED
```

Runtime invariants:

1. Services MUST NOT be exposed as ready before initialization succeeds.
2. New tasks MUST be rejected once shutdown begins, except explicitly permitted cleanup tasks.
3. Active tasks SHOULD be drained before resource disposal.
4. Disposal MUST be idempotent.
5. A disposed Runtime MUST NOT be restarted.

## 7.2 Agent Lifecycle

```text
CREATED
   |
   v
READY
   |
   v
RUNNING
   |
   +------> WAITING
   |
   +------> WAITING_APPROVAL
   |
   +------> RECOVERING
   |
   v
COMPLETED
```

Terminal alternatives:

```text
FAILED
CANCELLED
TIMED_OUT
```

Agent state and Task state MUST be separate.

An Agent MAY execute multiple tasks over its lifetime, subject to concurrency policy.

An Agent definition MUST NOT be confused with an Agent execution instance.

## 7.3 Task Lifecycle

```text
PENDING
   |
   v
QUEUED
   |
   v
ASSIGNED
   |
   v
RUNNING
   |
   +------> WAITING
   |
   +------> WAITING_APPROVAL
   |
   +------> RECOVERING
   |
   v
COMPLETED
```

Alternative terminal states:

```text
FAILED
CANCELLED
TIMED_OUT
```

Each Task MUST contain:

- Unique ID.
- Parent Task ID, if applicable.
- Assigned Agent ID.
- Creation timestamp.
- Deadline.
- Budget.
- Execution status.
- Result reference.
- Error information.
- Correlation ID.

---

# 8. Event System Specification

## 8.1 Event Architecture

The Event System provides decoupled communication between Runtime components.

It supports:

1. Synchronous events.
2. Asynchronous events.
3. Serial event handlers.
4. Parallel event handlers.
5. Waterfall middleware.
6. Decision events.
7. Lifecycle events.

## 8.2 Event Object

```lisp
(defclass harness-event ()
  ((id
    :initarg :id
    :reader event-id)

   (name
    :initarg :name
    :reader event-name)

   (payload
    :initarg :payload
    :reader event-payload)

   (timestamp
    :initarg :timestamp
    :reader event-timestamp)

   (correlation-id
    :initarg :correlation-id
    :reader event-correlation-id)

   (metadata
    :initarg :metadata
    :initform nil
    :reader event-metadata)))
```

## 8.3 Event Bus API

```lisp
(defgeneric subscribe-event
    (bus event-name handler
     &key priority once owner))

(defgeneric unsubscribe-event
    (bus subscription-id))

(defgeneric publish-event
    (bus event))

(defgeneric publish-event-async
    (bus event))

(defgeneric list-subscriptions
    (bus event-name))
```

## 8.4 Event Handler Semantics

Handlers MUST execute according to a deterministic ordering policy.

Default ordering:

1. Higher priority first.
2. Registration sequence as tie-breaker.

Handlers MUST NOT mutate the original event payload unless the event explicitly defines mutable semantics.

Default events SHOULD be immutable.

## 8.5 Error Handling

A handler failure MUST be recorded independently.

The Event Bus MUST support configurable policies:

- Continue.
- Stop current dispatch.
- Retry.
- Propagate condition.

Default behavior:

- Synchronous dispatch: propagate the first unhandled error.
- Asynchronous dispatch: record the failure and continue dispatching unrelated handlers.

## 8.6 Event Types

Core lifecycle events:

```text
runtime.created
runtime.initialized
runtime.started
runtime.stopping
runtime.stopped

plugin.discovered
plugin.installed
plugin.initialized
plugin.started
plugin.stopped
plugin.failed

agent.created
agent.started
agent.completed
agent.failed

task.created
task.assigned
task.started
task.completed
task.failed
task.cancelled

model.requested
model.responded
model.failed

tool.requested
tool.started
tool.completed
tool.failed

memory.created
memory.updated
memory.retrieved
```

Event names MUST use stable namespaces.

## 8.7 Conditions and Restarts

Conditions and Restarts SHOULD be used for recoverable runtime failures.

Examples:

- Model timeout.
- Provider unavailable.
- Tool execution failure.
- Missing optional service.
- Task cancellation.
- Resource exhaustion.

Possible recovery strategies:

```lisp
(restart-case
    (execute-operation)

  (retry ()
    (execute-operation))

  (use-fallback ()
    (execute-fallback-operation))

  (skip ()
    nil)

  (abort ()
    (throw 'operation-aborted nil)))
```

Restart policies MUST respect retry limits and execution budgets.

Conditions MUST NOT be used as a replacement for normal business return values.

---

# 9. Agent Runtime Architecture

## 9.1 Agent Object Model

The Agent model consists of:

```text
Agent Definition
      |
      v
Agent Instance
      |
      v
Agent Execution
      |
      v
Task Execution
```

### Base Agent Class

```lisp
(defclass agent ()
  ((id
    :initarg :id
    :reader agent-id)

   (name
    :initarg :name
    :accessor agent-name)

   (model-policy
    :initarg :model-policy
    :accessor agent-model-policy)

   (system-prompt
    :initarg :system-prompt
    :accessor agent-system-prompt)

   (tools
    :initarg :tools
    :initform nil
    :accessor agent-tools)

   (skills
    :initarg :skills
    :initform nil
    :accessor agent-skills)

   (memory
    :initarg :memory
    :accessor agent-memory)

   (policy
    :initarg :policy
    :accessor agent-policy)))
```

### Agent Generic Functions

```lisp
(defgeneric initialize-agent (agent context))

(defgeneric build-context (agent task))

(defgeneric run-agent (agent task))

(defgeneric execute-agent-step (agent state))

(defgeneric handle-agent-error (agent condition))

(defgeneric agent-handoff (agent target task))

(defgeneric stop-agent (agent))
```

## 9.2 Agent Loop

The Agent Loop MUST be implemented as an explicit state machine.

It MUST NOT depend on a provider-specific API format.

Required stages:

```text
Task Input
    |
    v
Task Planning
    |
    v
Context Construction
    |
    v
Model Request
    |
    v
Response Normalization
    |
    +------> Final Response
    |
    v
Tool Call Validation
    |
    v
Permission Check
    |
    v
Approval Check
    |
    v
Tool Execution
    |
    v
Result Processing
    |
    v
Context Update
    |
    +------> Next Model Request
```

## 9.3 Execution Constraints

Every Agent Execution MUST support:

- Maximum steps.
- Token budget.
- Time budget.
- Tool call budget.
- Cancellation.
- Deadline.
- Retry policy.
- Execution trace.

## 9.4 Context Engineering

The Context Manager MUST assemble:

- System instructions.
- User request.
- Conversation history.
- Relevant memory.
- Available tools.
- Skills.
- Agent state.
- Task state.
- Relevant external information.

Context assembly SHOULD be deterministic where possible.

Context compression MUST preserve critical constraints and references to original records.

---

# 10. Model Gateway

## 10.1 Architecture

```text
Agent Runtime
      |
      v
Model Gateway
      |
      +---- Provider Registry
      |
      +---- Model Router
      |
      +---- Request Normalizer
      |
      +---- Response Normalizer
      |
      +---- Streaming Adapter
      |
      +---- Usage Tracker
      |
      +---- Retry / Fallback
      |
      v
Provider Adapters
      |
      +---- OpenAI
      +---- Anthropic
      +---- DeepSeek
      +---- Ollama
      +---- llama.cpp
      +---- Other Providers
```

## 10.2 Provider Interface

```lisp
(defclass model-provider ()
  ((name
    :initarg :name
    :reader provider-name)

   (capabilities
    :initarg :capabilities
    :reader provider-capabilities)))

(defgeneric provider-health (provider))

(defgeneric provider-models (provider))

(defgeneric complete (provider request))

(defgeneric stream-complete
    (provider request callback))

(defgeneric normalize-request
    (provider request))

(defgeneric normalize-response
    (provider response))
```

## 10.3 Internal Message Representation

The system MUST define an internal normalized conversation model.

Supported message types:

```text
SYSTEM
USER
ASSISTANT
TOOL
```

Supported content types:

```text
TEXT
IMAGE
AUDIO
VIDEO
STRUCTURED_DATA
```

Supported assistant outputs:

```text
TEXT_RESPONSE
TOOL_CALL
STRUCTURED_OUTPUT
REFUSAL
```

The normalized model MUST preserve provider-specific metadata when needed.

Provider-specific extensions MUST NOT contaminate the generic Agent API.

## 10.4 Model Routing

Routing policies MAY consider:

- Task type.
- Model capability.
- Context window.
- Latency.
- Cost.
- Reliability.
- Privacy requirements.
- Provider availability.

Model fallback MUST distinguish between:

1. Request failure before execution.
2. Request failure after possible execution.
3. Response parsing failure.
4. Tool execution failure.

Non-idempotent operations MUST NOT be blindly replayed.

---

# 11. Tool and Skill Architecture

## 11.1 Tool Model

A Tool represents an executable capability.

```lisp
(defclass agent-tool ()
  ((name
    :initarg :name
    :reader tool-name)

   (description
    :initarg :description
    :reader tool-description)

   (input-schema
    :initarg :input-schema
    :reader tool-input-schema)

   (permission
    :initarg :permission
    :reader tool-permission)

   (execution-backend
    :initarg :execution-backend
    :reader tool-execution-backend)))
```

## 11.2 Tool API

```lisp
(defgeneric validate-tool-input (tool input))

(defgeneric authorize-tool (tool context))

(defgeneric invoke-tool (tool input context))

(defgeneric tool-result-schema (tool))
```

## 11.3 Tool Execution Pipeline

```text
Model Tool Call
      |
      v
Tool Registry
      |
      v
Input Validation
      |
      v
Authorization
      |
      v
Human Approval
      |
      v
Execution Backend
      |
      v
Result Normalization
      |
      v
Agent Context
```

Tool authorization MUST be independent of model-generated instructions.

Tool arguments MUST be validated before execution.

## 11.4 Skill Model

A Skill is a reusable package of instructions, references, and optional scripts.

Suggested structure:

```text
skills/
└── code-review/
    ├── SKILL.md
    ├── references/
    ├── scripts/
    └── assets/
```

The Skill Loader SHOULD support the external Agent Skills specification.

Skills MUST NOT automatically receive execution privileges merely because they are loaded.

## 11.5 Tool Registry

```lisp
(register-tool registry tool)

(unregister-tool registry tool-name)

(find-tool registry tool-name)

(list-tools registry)

(list-tools-for-agent registry agent)
```

Tool registration MUST validate name uniqueness and input schemas.

---

# 12. Multi-Agent Orchestration

## 12.1 Orchestrator Responsibilities

The Orchestrator manages:

- Agent Registry.
- Task Registry.
- Task Scheduling.
- Agent Delegation.
- Message Passing.
- Concurrency.
- Budget Management.
- Execution Cancellation.

## 12.2 Agent Communication

Agent communication MUST use explicit messages or task protocols.

Agents MUST NOT depend on direct access to another Agent's private mutable state.

### Message Types

```text
TASK_REQUEST
TASK_ACCEPTED
TASK_REJECTED
TASK_PROGRESS
TASK_RESULT
TASK_FAILED
TASK_CANCELLED
AGENT_HANDOFF
APPROVAL_REQUIRED
```

Each message MUST contain:

- Message ID.
- Sender ID.
- Recipient ID.
- Message Type.
- Correlation ID.
- Payload.
- Timestamp.

## 12.3 Coordination Models

The system SHOULD support:

1. Supervisor / Worker.
2. Hierarchical Agents.
3. Peer-to-Peer.
4. Pipeline.
5. Debate / Consensus.
6. Blackboard.

These models SHOULD reuse the same Task Scheduler and Agent Runtime.

## 12.4 Resource Governance

The Orchestrator MUST support:

- Maximum concurrent tasks.
- Maximum concurrent Agents.
- Per-Agent token budgets.
- Per-Task timeouts.
- Global resource budgets.
- Maximum delegation depth.
- Maximum retry count.

Unlimited recursive Agent delegation MUST be prohibited by default.

---

# 13. Execution Backend Architecture

## 13.1 Execution Backend Interface

```lisp
(defclass execution-backend ()
  ((name
    :initarg :name
    :reader backend-name)

   (capabilities
    :initarg :capabilities
    :reader backend-capabilities)))

(defgeneric execute (backend request))

(defgeneric cancel-execution (backend execution-id))

(defgeneric execution-status (backend execution-id))

(defgeneric terminate-backend (backend))
```

## 13.2 Required Backend Categories

### Local Backend

Runs trusted Lisp functions.

### Process Backend

Runs external commands.

### Python Backend

Runs Python programs in an external process or environment.

### Container Backend

Runs isolated workloads using OCI-compatible containers.

### Browser Backend

Provides browser automation through an external browser runtime.

### Remote Backend

Executes tasks on remote machines through RPC, SSH, or other supported transports.

### GPU Backend

Delegates inference and GPU workloads to external engines.

## 13.3 Execution Result

Every execution MUST produce a normalized result:

```text
ExecutionResult
├── execution_id
├── status
├── exit_code
├── stdout
├── stderr
├── artifacts
├── duration
├── resource_usage
└── error
```

Execution results SHOULD reference external artifacts instead of embedding arbitrarily large binary data.

## 13.4 Security Boundaries

The Local Backend MUST be restricted to trusted code.

External execution MUST support:

- Timeout.
- Cancellation.
- Resource limits.
- Working directory restrictions.
- Environment variable controls.
- Network policy.
- Filesystem restrictions.

---

# 14. Persistence and Memory

## 14.1 Persistence Architecture

PostgreSQL is the recommended primary database.

Core persistence domains:

```text
Persistence
├── Runtime Metadata
├── Agent Definitions
├── Agent Instances
├── Sessions
├── Messages
├── Tasks
├── Task Events
├── Tool Calls
├── Plugin Registry
├── Approvals
├── Memory
└── Model Usage
```

## 14.2 Event Log

Important state transitions SHOULD be recorded as append-only events.

The event log SHOULD support:

- Execution history.
- Audit.
- Recovery.
- Debugging.
- Replay.
- Cost analysis.

The event log MUST NOT be confused with the synchronous in-memory Event Bus.

## 14.3 Memory Layers

The Memory Runtime defines four logical memory categories.

### Working Memory

Current execution state and temporary context.

### Episodic Memory

Past tasks, decisions, outcomes, and experiences.

### Semantic Memory

Knowledge, documents, entities, and relationships.

### Procedural Memory

Skills, workflows, reusable procedures, and validated strategies.

## 14.4 Memory API

```lisp
(defgeneric remember (store item))

(defgeneric recall (store query))

(defgeneric search-memory (store query))

(defgeneric update-memory (store id item))

(defgeneric forget-memory (store id))

(defgeneric consolidate-memory (store))
```

Memory operations MUST preserve provenance where possible.

Memory consolidation SHOULD distinguish verified facts from model-generated interpretations.

---

# 15. Security and Permission Architecture

Security is a cross-cutting Runtime responsibility.

## 15.1 Capability-Based Security

Tools and Plugins MUST declare required capabilities.

Example capabilities:

```text
filesystem.read
filesystem.write
shell.execute
network.request
database.read
database.write
browser.navigate
browser.interact
container.execute
model.invoke
agent.delegate
```

Capabilities MUST be granted by policy.

A model-generated request MUST NOT grant itself additional permissions.

## 15.2 Permission Levels

Recommended execution levels:

```text
LEVEL 0: Read-only
LEVEL 1: Local reversible operation
LEVEL 2: External operation
LEVEL 3: Destructive operation
LEVEL 4: Financial or irreversible operation
```

Higher-risk operations SHOULD require explicit approval.

## 15.3 Approval API

```lisp
(defgeneric request-approval (policy request))

(defgeneric approve-request (approval))

(defgeneric reject-request (approval))

(defgeneric approval-status (approval))
```

Approval records MUST include:

- Request identity.
- Requested capability.
- Agent identity.
- Execution context.
- Decision.
- Timestamp.
- Expiration.

Approval MUST be bound to a specific operation and MUST NOT authorize unrelated future operations.

## 15.4 Secrets

Secrets MUST NOT be stored in:

- Agent prompts.
- Skill files.
- Plugin manifests.
- Ordinary event payloads.
- Unrestricted logs.

A dedicated Secret Provider interface SHOULD be implemented.

---

# 16. DSL Specification

The system provides declarative Lisp DSLs.

DSL macros are compile-time interfaces to Runtime APIs.

Macros MUST NOT contain hidden lifecycle side effects during ordinary macro expansion.

## 16.1 Plugin DSL

```lisp
(define-plugin :filesystem
  (:version "0.1.0")

  (:depends-on
    :runtime
    :security)

  (:provides
    :filesystem
    :filesystem-tools)

  (:initialize
    (initialize-filesystem))

  (:start
    (register-filesystem-tools))

  (:stop
    (shutdown-filesystem)))
```

The macro MUST expand into:

- Plugin metadata.
- CLOS class or constructor.
- Lifecycle methods.
- Dependency declarations.
- Registration metadata.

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

# 17. Configuration and Profiles

The Runtime MUST support layered configuration.

Recommended precedence:

```text
Schema Defaults and Shipped Composition
      |
      v
:extends Parent Profile Chain
      |
      v
Current Profile
      |
      v
Profile-local :patches
      |
      v
Explicit CLI --patch Overlays
```

Profiles are reusable runtime compositions resolved by the bootstrap host. A
profile MUST express plugin composition through `:plugin-bundles`,
`:disabled-plugin-bundles`, `:trusted-plugins`, and `:plugins` rows. Each
plugin row carries `:id`, `:plugin`, `:config`, `:disabled`, `:replace`, and an
optional `:service-binding`. Runtime selection and safety keys such as
`:provider-id`, `:model`, workspace paths, network/approval policy, and turn
limits remain profile settings; capability-specific settings live in plugin-row
`:config` or runtime-derived defaults for existing rows.

Example:

```lisp
(:id "research"
 :workspace-root "/path/to/workspace"
 :allow-network-p t
 :plugin-bundles (:core-base :core-tools :core-model)
 :plugins
 ((:id :core/model-gateway
   :plugin :core/model-gateway
   :config (:default-policy :balanced))
  (:id :provider/deepseek
   :plugin :provider/deepseek
   :config (:provider-id :deepseek
            :model "deepseek-chat"
            :credential-env "DEEPSEEK_API_KEY"))
  (:id :core/mcp
   :plugin :core/mcp
   :config (:start-p t :servers (...))))
 :provider-id :deepseek
 :model "deepseek-chat"
 :max-turns 24)
```

Agent definitions, skills, tool permissions, execution backends, memory
configuration, and resource budgets are supplied by those plugin rows/config or
runtime-derived defaults. Flat profile keys are not part of the profile schema;
profiles compose capabilities only through plugin rows/bundles and service
contracts.

Profiles MUST NOT override hard security restrictions.

---

# 18. ASDF System Architecture

ASDF is the primary system construction and code-loading mechanism. ASDF
systems, packages, and protocol libraries are the implementation substrate;
runtime composition is the bootstrap host plus the service-driven plugin tree
(RFC-0008). The system roles below define the required dependency direction;
the concrete system list is implementation-defined.

The project MUST be organized into independently loadable systems with one-way
dependencies.

## 18.1 System Roles

```text
Non-plugin infrastructure:
  ailh-kernel            Runtime Kernel primitives
  ailh-platform          OS/runtime adaptation
  ailh-foundation        Shared config, serialization, transport primitives
  ailh-boot              Capability-free bootstrap host
  protocol libraries     Versioned service contracts, generic functions,
                         event names, value objects, and conditions

Built-in core plugin systems:
  capability modules     Implementation modules wrapped by built-in core
                         plugins; each plugin publishes or consumes kernel
                         service contracts (for example :core/security-manager,
                         :core/execution-service, :core/model-gateway,
                         :core/tool-registry, :core/agent-loop, :core/workflow,
                         :core/orchestration, :core/observability)

Extension plugin systems:
  provider/integration   Model providers (:provider/*), MCP/LSP integrations,
                         storage/execution providers, external plugins with
                         plugin.sexp descriptors

Test systems:
  ailh-tests             Focused tests, architecture guards, profile/plugin-tree
                         boot matrices, and integration suites
```

The exact system list and package ownership are recorded in the architecture
inventory and verified by dependency guards.

## 18.2 Dependency Rules

The dependency graph MUST follow these principles:

1. Kernel, platform, and foundation MUST NOT depend on capabilities, runtime
   composition, services, management, control, CLI, or product packages.
2. The bootstrap host depends only on kernel/platform/foundation primitives and
   MUST NOT contain capability-specific business logic.
3. Protocol/service-definition libraries MUST NOT depend on concrete provider
   or capability implementations.
4. Built-in core plugins depend on kernel/platform/foundation and protocol
   contracts; they MUST NOT construct replaceable core implementations directly.
5. Extension/provider plugins depend on service contracts, not concrete core
   plugin classes, and are selected through profile plugin rows.
6. Consumers resolve services through the kernel service registry and scoped
   contexts; missing required services fail closed in profile-composed runtimes.
7. UI and control entrypoints depend on public application/service APIs and the
   bootstrap host, not internal implementation details.
8. Tests MAY depend on all relevant implementation systems and MUST boot
   through the bootstrap host/profile plugin tree or explicit test fixtures.

Circular dependencies between ASDF systems MUST be prohibited. The dependency
rules are enforced by the project architecture guards.

## 18.3 Bootstrap Host System Example

```lisp
(asdf:defsystem "ailh-boot"
  :description "Capability-free AILisp Harness Bootstrap Host"

  :version "0.3.1"

  :depends-on
  ("ailh-kernel"
   "ailh-platform"
   "ailh-foundation")

  :serial t

  :components
  ((:file "src/boot/package")
   (:file "src/boot/conditions")
   (:file "src/boot/service-protection")
   (:file "src/boot/core-catalog")
   (:file "src/boot/plugin-tree")
   (:file "src/boot/host")
   (:file "src/boot/diagnostics")
   (:file "src/boot/profile")
   (:file "src/boot/bootstrap")))
```

The actual dependency graph MUST be reflected in component dependencies and
verified by the project build process.

## 18.4 Package Organization

Packages follow the `ailh-*` repository naming convention and align with the
non-plugin, protocol, core-plugin, extension-plugin, and test roles above:

```text
ailh-kernel, ailh-platform, ailh-config   Non-plugin infrastructure
ailh-boot                                 Bootstrap host
ailh-agent-protocol, protocol packages    Service contracts and protocols
ailh-* capability module packages         Core plugin implementation substrate
ailh-llm-providers, ailh-plugin-hello     Extension/provider plugins
ailh-tests                                Test systems
```

Package naming MUST be consistent.

Internal symbols SHOULD NOT be exported.

Public APIs and service contracts MUST be exported deliberately.

## 18.5 Dependency Management

Quicklisp and Ultralisp MAY be used for dependency discovery and installation.

Production builds SHOULD use reproducible dependency versions.

The project MUST maintain a dependency inventory and document implementation-specific dependencies.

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

### A. Kernel Unit Tests

Required tests:

- Runtime Context creation.
- Runtime state transitions.
- Service registration.
- Service resolution.
- Duplicate service detection.
- Dependency resolution.
- Dependency cycle detection.
- Effect registration.
- Effect cleanup.
- Effect cleanup ordering.
- Cleanup failure handling.

### B. Plugin Tests

Required tests:

- Plugin discovery.
- Manifest parsing.
- Dependency validation.
- Plugin installation.
- Plugin initialization.
- Plugin startup.
- Plugin shutdown.
- Plugin disposal.
- Failed installation rollback.
- Failed startup rollback.
- Repeated lifecycle invocation.
- Plugin unload.
- Resource cleanup.

### C. Event System Tests

Required tests:

- Event subscription.
- Event unsubscription.
- Handler ordering.
- Priority ordering.
- One-shot subscriptions.
- Synchronous dispatch.
- Asynchronous dispatch.
- Handler failure.
- Cancellation.
- Concurrent publishing.
- Owner-based cleanup.

### D. Agent Runtime Tests

Required tests:

- Agent creation.
- Agent initialization.
- Context construction.
- Model request.
- Response normalization.
- Tool calling.
- Multi-step execution.
- Token budget enforcement.
- Step budget enforcement.
- Timeout.
- Cancellation.
- Recovery.
- Final response generation.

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

1. A disposed Effect MUST NOT execute cleanup more than once.
2. A stopped Plugin MUST NOT remain registered as started.
3. A dependency graph with a cycle MUST be rejected.
4. An unauthorized Tool MUST never execute.
5. A cancelled Task MUST NOT transition back to RUNNING.
6. A completed Task MUST have a terminal result.
7. Runtime disposal MUST leave no owned active Effects.
8. Repeated Runtime disposal MUST remain safe.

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

The initial Kernel release is acceptable only when:

1. Runtime Context can be created and disposed.
2. Multiple services can be registered and resolved.
3. Dependencies are resolved correctly.
4. Plugins can be loaded and unloaded.
5. Plugin failures trigger rollback.
6. Event subscriptions are correctly cleaned up.
7. Effects are disposed in reverse order.
8. Runtime introspection can inspect active services and plugins.
9. All Kernel tests pass.
10. The system can run without an LLM provider.

The first Agent Runtime release is acceptable only when:

1. At least two model providers can be used through the same Agent API.
2. Multi-turn Tool Calling works.
3. Streaming works.
4. Permissions are enforced.
5. Task budgets are enforced.
6. Sessions can be persisted.
7. Agent execution traces are available.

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

# 22. Initial Implementation Roadmap

## Phase 0: Runtime Kernel

Implement:

```text
Runtime Context
Service Registry
Dependency Resolver
Plugin Manager
Lifecycle Manager
Event Bus
Effect Manager
Runtime Inspector
```

Deliverable:

A standalone Lisp Runtime that can load, start, inspect, stop, and unload plugins without requiring any LLM integration.

## Phase 1: Single Agent Runtime

Implement:

```text
Model Gateway
Provider Adapters
Agent Object Model
Agent Loop
Tool Registry
Tool Calling
Skills Loader
Session Management
Permission System
```

Deliverable:

A functional single-Agent platform.

## Phase 2: Plugin Ecosystem

Implement:

```text
Plugin Manifest
Plugin Loader
Plugin Registry
Skills Compatibility
MCP Client
Bundle Manager
Profile Manager
```

Deliverable:

Installable and reusable Agent extensions.

## Phase 3: Multi-Agent

Implement:

```text
Agent Registry
Task Scheduler
Message Bus
Supervisor
Worker Agents
Delegation
Budget Manager
```

Deliverable:

A multi-Agent execution environment.

## Phase 4: Persistence and Execution Fabric

Implement:

```text
PostgreSQL
Event Store
Memory Runtime
Python Backend
Process Backend
Container Backend
Browser Backend
Remote Worker
```

Deliverable:

A persistent, recoverable Agent platform.

## Phase 5: Lisp-native Agent Environment

Implement:

```text
Agent DSL
Workflow DSL
Policy DSL
Live Programming
Advanced Inspector
ACP
TUI / Web UI
Plugin Distribution
```

Deliverable:

A programmable Agent Computing Environment.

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
| ADR-006 | Effects are registered and explicitly disposed | Accepted |
| ADR-007 | Event Bus is independent of persistent Event Log | Accepted |
| ADR-008 | Agent and Task states are separate | Accepted |
| ADR-009 | Model Gateway normalizes provider APIs | Accepted |
| ADR-010 | Tools use capability-based authorization | Accepted |
| ADR-011 | External execution is isolated from the Lisp Image | Accepted |
| ADR-012 | PostgreSQL is the initial persistence backend | Accepted |
| ADR-013 | MCP is the initial external Tool interoperability protocol | Accepted |
| ADR-014 | ACP is a planned Agent interoperability interface | Proposed |
| ADR-015 | DSLs are implemented using Common Lisp macros | Accepted |
| ADR-016 | Runtime state and persistent state are separate | Accepted |
| ADR-017 | Multi-Agent execution uses a shared Scheduler | Accepted |

---

# 24. Open Questions and Future RFCs

The following topics require separate design documents.

### RFC-0006: Model Gateway and Provider Protocol

Detailed normalized message representation, streaming protocol, tool calling, multimodal content, provider routing, and fallback.

### RFC-0007: Agent Runtime and Context Engineering

Detailed Agent state machine, Agent execution semantics, Context Builder, Token Budget, Hooks, and recovery.

### RFC-0008: Plugin Packaging and Distribution

Manifest schema, package installation, version resolution, dependency locking, signature verification, and external plugin compatibility.

### RFC-0011: Multi-Agent Orchestration

Task model, Scheduler, Agent Message Protocol, concurrency, delegation, coordination, and budgets.

### RFC-0012: Execution Backend and Security

Process isolation, container execution, filesystem policy, network restrictions, browser execution, and remote workers.

### RFC-0013: Memory and Knowledge Architecture

Working, episodic, semantic, and procedural memory; retrieval; consolidation; provenance; and long-term knowledge.

### RFC-0014: Lisp-native DSL

Agent DSL, Plugin DSL, Tool DSL, Workflow DSL, Policy DSL, macro expansion, validation, and compilation.

### RFC-0015: Persistence and Recovery

Database schema, Event Log, task checkpointing, crash recovery, migrations, and state restoration.

### RFC-0016: Live Programming and Lisp Image

REPL integration, runtime inspection, hot updates, transactional plugin upgrades, image deployment, and controlled Agent-assisted code evolution.

---

# 25. Final Architectural Statement

AILisp Harness is not intended to be merely another LLM Agent Framework implemented in Common Lisp.

It is intended to become a Lisp-native Agent Computing Environment.

The Bootstrap Host and Runtime Kernel provide a capability-free, programmable
foundation.

The service-driven plugin tree provides extensibility and composition.

Built-in core plugins provide autonomous Agent execution, multi-agent
orchestration, model access, guarded tool execution, security, persistence, and
observability.

Extension plugins provide concrete providers, integrations, and external
computational resources.

The Memory and DSL systems provide long-term knowledge and a native language
for describing and composing the entire environment.

Common Lisp is not simply the implementation language. It is the primary extension language, object system, configuration language, and interactive programming environment of the platform.

The long-term objective is to create a system in which humans and AI Agents can collaboratively inspect, program, extend, and evolve a persistent computing environment.

**Core architectural principle:**

> Build the Runtime as a programmable Lisp environment first. Build Agents as first-class Runtime participants. Build the Agent platform through composable Runtime capabilities rather than application-specific abstractions.

---

**End of RFC-0001**

**Version:** 0.1.0  
**Status:** Accepted
**Next Milestone:** RFC-0006 — Model Gateway and Provider Protocol
