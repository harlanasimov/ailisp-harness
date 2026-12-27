# RFC-0002: Minimal Kernel and Runtime Architecture

| Field | Value |
| --- | --- |
| RFC | 0002 |
| Title | Minimal Kernel and Runtime Architecture |
| Status | Accepted |
| Implementation | Refactored |
| Category | Core Architecture |
| Version | 1.0.0 |
| Depends On | None |
| Related RFCs | RFC-0000, RFC-0001, RFC-0003, RFC-0004, RFC-0014, RFC-0018, RFC-0022, RFC-0023, RFC-0024 |

---

## 1. Abstract

This RFC defines the Minimal Kernel and foundational Runtime architecture of Lisp Harness.

The Kernel provides only the essential mechanisms required to initialize and manage the runtime, including Context, Service Registry, Event Dispatcher, Fiber Management, Effect Handling, Scope Management, and Plugin Lifecycle.

All higher-level capabilities MUST be implemented as plugins.

The architecture aims to provide a small, stable foundation for extensibility, dynamic composition, fault isolation, and Lisp-native programmability.

**Ownership boundary:** This RFC defines Kernel contracts only. Runtime instance lifecycle orchestration belongs to the bootstrap/application host (`ailh-boot`/`ailh-services`, future `ailh-operations`) and is not a Kernel component. Kernel exposes single-Kernel start/stop plus Context/Scope/Fiber/Effect/Service/Event/Plugin mechanisms; it MUST NOT define a Runtime Manager or runtime lease/fencing, worker registry, or scheduler-recovery primitives (ADR D48).

## 2. Design Principles

The architecture MUST follow these principles:

1. **Minimal Kernel:** Keep the Kernel small and independent of application-specific capabilities.
2. **Plugin-First:** Implement all non-essential functionality as plugins.
3. **Explicit Dependencies:** Make plugin dependencies and runtime resources explicit.
4. **Lifecycle Management:** Provide predictable initialization, activation, shutdown, and failure handling.
5. **Dynamic Extensibility:** Support runtime plugin registration and controlled lifecycle changes.
6. **Resource Safety:** Ensure resources are scoped, tracked, and released deterministically.
7. **Lisp-Native:** Expose runtime capabilities through Common Lisp APIs and extensible programming interfaces.
8. **Governance Compatibility:** Provide enforcement points for authorization, policy evaluation, and execution control.

## 3. Kernel Boundary

The Kernel is responsible exclusively for foundational runtime mechanisms.

### 3.1 Kernel Responsibilities

The Kernel MUST provide:

- Kernel start/stop lifecycle for one Kernel mechanism instance.
- Runtime Context management and host-assigned runtime instance metadata.
- Service Registry.
- Event Dispatcher.
- Fiber execution and supervision interfaces.
- Effect handling interfaces.
- Scope and resource lifecycle management.
- Plugin registration and lifecycle mechanisms.
- Configuration and dependency resolution mechanisms.
- Kernel-level error propagation and reporting.

### 3.2 Kernel Exclusions

The following capabilities MUST NOT be implemented as mandatory Kernel components:

- Agent definitions and Agent Loops.
- LLM providers and model routing.
- Tool execution and tool registries.
- Skills and capability marketplaces.
- Conversation and session management.
- Memory and knowledge management.
- Workflow orchestration.
- User interfaces and API servers.
- Specific storage, messaging, or external integrations.
- Runtime instance orchestration (create/start/drain/stop/shutdown, host modes, health/readiness lifecycle; owned by bootstrap/application host and future `ailh-operations`).
- Runtime leases/fencing records, leader election, worker registry, or scheduler recovery (owned by `ailh-persistence` and future `ailh-operations` plugin services).

These capabilities MUST be provided through plugins or plugin compositions.

### 3.3 Architectural Rule

The Kernel MUST NOT depend on higher-level plugins.

Plugins MAY depend on Kernel contracts and other explicitly declared plugins.

No plugin may modify Kernel internals or bypass Kernel-managed lifecycle and governance boundaries.

## 4. Runtime Architecture

The runtime consists of the following conceptual components:

```text
+--------------------------------------------------+
|                  Applications                    |
+--------------------------------------------------+
|              Profiles and Bundles                |
+--------------------------------------------------+
|                  Plugin Layer                    |
|                                                  |
| Agent | Tool | Memory | Workflow | Provider      |
+--------------------------------------------------+
|                  Runtime Layer                   |
|                                                  |
| Context | Services | Events | Fibers             |
| Effects | Scopes | Plugin Lifecycle              |
+--------------------------------------------------+
|                   Kernel                         |
|                                                  |
| Bootstrap | Registry | Dispatcher | Supervisor  |
+--------------------------------------------------+
|              Common Lisp / SBCL                  |
+--------------------------------------------------+
```

The Runtime Layer in this diagram represents the Kernel's foundational mechanisms and their public contracts; it is not a separate Runtime Manager component or lifecycle layer. A deployed Runtime instance is one host-orchestrated composition containing one Kernel instance and one active plugin tree inside a Lisp Image (RFC-0001/RFC-0018).

The architecture MUST allow multiple plugin compositions to share the same Kernel implementation.

## 5. Context

Context provides the shared execution environment for runtime components and plugins.

### 5.1 Responsibilities

Context MUST:

- Carry the host-assigned runtime instance identifier as metadata (the Kernel does not own runtime instance lifecycle).
- Provide access to registered runtime services.
- Carry execution metadata and tracing information.
- Track parent-child execution relationships.
- Provide access to the active Scope.
- Support cancellation and execution state propagation.

### 5.2 Context Rules

- Context MUST have an explicit lifecycle.
- Child Contexts MUST preserve relevant parent metadata.
- Context MUST NOT become an unrestricted global service locator.
- Context access MUST respect plugin and execution boundaries.
- Context MUST NOT implicitly grant authorization.

## 6. Service Registry

The Service Registry manages runtime services and their availability.

### 6.1 Responsibilities

It MUST support:

- Service registration and lookup.
- Service ownership and lifecycle tracking.
- Dependency declaration and resolution.
- Service availability validation.
- Controlled service replacement and removal.

### 6.2 Service Rules

- Every service MUST have a unique identifier within its registry scope.
- Services MUST declare their owning plugin.
- Required dependencies MUST be resolved before plugin activation.
- Service removal MUST respect dependent services.
- Service contracts SHOULD remain independent of implementation details.

The Service Registry MUST NOT replace domain-specific registries such as Tool Registry, Agent Registry, or Skill Registry.

## 7. Event Dispatcher

The Event Dispatcher provides asynchronous communication between runtime components and plugins.

### 7.1 Responsibilities

It MUST support:

- Event publication and subscription.
- Multiple event handlers.
- Handler registration and removal.
- Event metadata and correlation identifiers.
- Error isolation and reporting.
- Controlled event dispatch and cancellation.

### 7.2 Event Rules

- Events SHOULD be immutable after publication.
- Event handlers MUST NOT assume execution order unless explicitly guaranteed.
- Handler failures MUST NOT silently terminate unrelated handlers.
- Plugin shutdown MUST remove its event subscriptions.
- Critical execution paths MUST NOT rely exclusively on asynchronous events.

Events are intended for decoupled communication, not as a replacement for explicit service calls.

## 8. Fiber Management

Fiber Management provides the execution abstraction for concurrent runtime operations.

### 8.1 Responsibilities

It MUST provide:

- Fiber creation and execution.
- Parent-child execution relationships.
- Cancellation and termination.
- Error propagation and supervision.
- Execution metadata and lifecycle tracking.

### 8.2 Fiber Rules

- Every managed Fiber MUST have an associated Context and Scope.
- Fiber termination MUST trigger appropriate cleanup.
- Cancellation MUST propagate according to explicit execution relationships.
- Unhandled failures MUST be observable by the responsible supervisor.
- Runtime APIs MUST NOT assume a specific concurrency implementation.

The Kernel MUST expose a stable execution interface while allowing different scheduling strategies.

## 9. Effect Handling

Effects represent controlled requests for operations that interact with runtime or external resources.

Examples include:

- Service invocation.
- Event publication.
- Tool execution.
- File and network access.
- External process execution.
- User approval requests.

### 9.1 Responsibilities

The Effect system MUST provide:

- Explicit effect representation.
- Effect execution through registered handlers.
- Context propagation.
- Error and result propagation.
- Cancellation support.
- Integration points for authorization and policy enforcement.

### 9.2 Effect Rules

- Effects MUST NOT execute implicitly when merely constructed.
- Effect execution MUST pass through the applicable runtime controls.
- Effects SHOULD be composable.
- External side effects MUST be distinguishable from pure computations.
- Effect execution MUST expose sufficient metadata for auditing.

The Kernel provides the effect mechanism, not implementations for every effect type.

## 10. Scope Management

Scope defines the lifetime and ownership boundary of runtime resources.

### 10.1 Responsibilities

Scope MUST:

- Track resources acquired during execution.
- Register cleanup operations.
- Support nested scopes.
- Release resources when a scope closes.
- Propagate cancellation and shutdown signals.
- Report cleanup failures.

### 10.2 Scope Rules

- Every plugin activation MUST have an associated Scope.
- Every managed Fiber MUST execute within a Scope.
- Resources MUST be registered with their owning Scope.
- Scope closure MUST release resources in a deterministic order.
- Cleanup MUST be idempotent where practical.
- Cleanup failures MUST NOT silently prevent other cleanup operations.

Scopes manage runtime resource lifetimes; they do not guarantee rollback of external side effects.

## 11. Plugin Lifecycle

Plugins are the primary units of runtime extension and capability composition.

### 11.1 Lifecycle States

Every plugin MUST follow a defined lifecycle:

```text
Discovered
    |
Registered
    |
Resolved
    |
Initialized
    |
Activated
    |
Deactivating
    |
Stopped
    |
Unloaded
```

A plugin MAY enter a Failed state from any lifecycle stage.

### 11.2 Lifecycle Responsibilities

| Stage | Responsibility |
|---|---|
| Discovered | Identify plugin metadata and entry point |
| Registered | Register plugin identity and manifest |
| Resolved | Validate dependencies and compatibility |
| Initialized | Allocate resources and register services |
| Activated | Make plugin capabilities available |
| Deactivating | Stop accepting new work and begin shutdown |
| Stopped | Complete execution shutdown and cleanup |
| Unloaded | Release plugin-owned runtime registrations |

### 11.3 Plugin Contract

Every plugin MUST declare:

- Unique plugin identifier.
- Version and compatibility requirements.
- Required and optional dependencies.
- Initialization entry point.
- Activation and shutdown hooks.
- Services and events it provides or consumes.
- Configuration requirements.
- Required capabilities and permissions.

### 11.4 Lifecycle Rules

- Plugins MUST NOT activate before required dependencies are resolved.
- Initialization failures MUST prevent activation.
- Plugin activation MUST be controlled by the Kernel.
- Plugin shutdown MUST stop new work before releasing resources.
- Plugin-owned services, subscriptions, and resources MUST be cleaned up.
- Dependency relationships MUST be respected during shutdown.
- Failed plugins MUST NOT remain partially available without an explicit degraded-state policy.
- Runtime plugin replacement MUST preserve consistency or fail safely.

The Kernel MUST support dependency-aware lifecycle management and failure reporting.

## 12. Error Handling and Failure Isolation

The runtime MUST provide consistent failure handling across all foundational components.

The following rules apply:

- Errors MUST preserve their execution context.
- Plugin failures MUST be attributable to the responsible plugin.
- Service and event handler failures MUST be observable.
- Fiber failures MUST be reported to their supervisor.
- Scope cleanup MUST continue when individual cleanup operations fail.
- Plugin failure MUST NOT automatically terminate the entire Runtime instance.
- Kernel failures MUST trigger controlled host-orchestrated Runtime instance shutdown when consistency cannot be maintained.

Automatic retries and recovery policies SHOULD be implemented by higher-level plugins unless they are essential to Kernel integrity.

## 13. Security and Governance Boundaries

The Kernel MUST provide enforcement integration points for higher-level governance components.

At minimum, the runtime MUST allow policies to control:

- Plugin activation and permissions.
- Service access.
- Effect execution.
- Resource acquisition.
- Dynamic code execution.
- Runtime modification.

The Kernel MUST NOT treat Lisp package isolation, symbol visibility, or lexical scope as security boundaries.

Untrusted code execution requires operating-system-level isolation or an equivalent external security boundary.

## 14. Common Lisp Implementation Requirements

The implementation SHOULD follow these rules:

- Use ASDF systems to organize Kernel components and plugin packages.
- Keep Kernel packages independent of application-level packages.
- Expose stable public interfaces through dedicated packages.
- Avoid unrestricted global mutable state.
- Use explicit lifecycle functions rather than implicit initialization side effects.
- Support SBCL development workflows, including compilation, debugging, and image-based execution.
- Keep implementation-specific concurrency mechanisms behind stable runtime interfaces.

Runtime introspection and dynamic redefinition MAY be supported, but MUST NOT bypass lifecycle, resource, or governance controls.

## 15. Acceptance Criteria

The implementation is considered compliant when:

1. The Kernel can start and stop without loading application-level plugins.
2. Plugins can be registered, dependency-resolved, initialized, activated, and unloaded.
3. Services can be registered and accessed through the Service Registry.
4. Events can be published and dispatched with observable handler failures.
5. Fibers support Context propagation, cancellation, and supervision.
6. Effects execute through registered handlers and applicable governance controls.
7. Scopes reliably manage resource cleanup.
8. Plugin failures do not silently corrupt unrelated runtime components.
9. Higher-level capabilities can be implemented without modifying Kernel internals.
10. The runtime exposes stable Common Lisp APIs for plugin development.
11. Kernel exposes no Runtime Manager, runtime instance create/start/stop/dispose, runtime lease/fencing, worker-registry, or scheduler-recovery APIs; those belong to bootstrap host/application services, `ailh-persistence`, and future `ailh-operations` (ADR D48).

## 16. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0000 | Engineering standards and implementation conventions |
| RFC-0014 | Lisp-native DSL built on Runtime contracts |
| RFC-0022 | Skills, tools, discovery, and capability registration |
| RFC-0023 | Identity, authorization, and trust enforcement |
| RFC-0024 | Governance, human oversight, and policy lifecycle |
| RFC-0003 | Plugin lifecycle and extension architecture |
| RFC-0004 | Service Registry and Event System |
| RFC-0001 | Runtime instance, Image, Kernel, and Plugin Tree relationship; host lifecycle orchestration |
| RFC-0018 | Runtime instance operations, leases/fencing, worker registry, scheduler recovery (host/operations/persistence, not Kernel) |

This RFC defines foundational contracts only. Detailed plugin packaging, dependency resolution, service semantics, event delivery guarantees, and scheduling strategies SHOULD be specified in their respective RFCs.

## 17. Final Principles

AILisp Harness MUST preserve the following architectural principles:

- The Kernel provides mechanisms, not business capabilities.
- Everything above the Kernel SHOULD be implemented as a plugin.
- Runtime contracts MUST remain stable while implementations remain replaceable.
- Context, Services, Events, Fibers, Effects, and Scopes form the foundational execution model.
- Plugin lifecycle MUST be explicit, dependency-aware, and failure-safe.
- Lisp dynamism MUST operate within defined lifecycle and governance boundaries.
- Kernel owns single-Kernel lifecycle and mechanisms only; Runtime instance orchestration, leases/fencing, worker registry, scheduler recovery, and operations services stay in host/operations/persistence layers (ADR D48).

**The Kernel should be small enough to understand, stable enough to trust, and extensible enough to support an entire Lisp-native Agent Platform.**
