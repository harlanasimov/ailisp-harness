# RFC-0003: Plugin Lifecycle, Context, Scope and Effects

| Field | Value |
| --- | --- |
| RFC | 0003 |
| Title | Plugin Lifecycle, Context, Scope and Effects |
| Status | Accepted |
| Implementation | Refactored |
| Category | Core Runtime |
| Version | 1.0.0 |
| Depends On | None |
| Related RFCs | RFC-0002, RFC-0004, RFC-0014, RFC-0022, RFC-0023, RFC-0024 |

---

## 1. Abstract

This RFC defines the operational contracts for plugin lifecycle management, execution Context, resource Scope, and Effect handling in AILisp Harness.

It establishes how plugins are initialized, activated, executed, deactivated, and unloaded; how execution state and resources are propagated; and how runtime operations are controlled.

These contracts build upon the Minimal Kernel defined in RFC-0002.

## 2. Design Principles

The implementation MUST follow these principles:

1. **Explicit Lifecycle:** Every plugin and runtime resource has a defined lifecycle.
2. **Dependency Awareness:** Plugin activation and shutdown respect dependency relationships.
3. **Context Propagation:** Execution metadata and cancellation propagate through explicit Context relationships.
4. **Structured Resource Ownership:** Resources belong to identifiable Scopes.
5. **Controlled Effects:** Side effects execute through registered handlers and applicable governance controls.
6. **Failure Isolation:** Plugin failures MUST NOT silently compromise unrelated runtime components.
7. **Deterministic Cleanup:** Shutdown and resource release follow predictable rules.
8. **Runtime Extensibility:** Plugins can be dynamically managed without compromising runtime consistency.

## 3. Plugin Lifecycle

**Lifecycle semantics authority:** RFC-0003 is the sole normative owner of plugin lifecycle states, legal transitions, lifecycle operation semantics, dependency-ordered activation/deactivation, failure isolation/recovery, and lifecycle event semantics. RFC-0008 owns plugin packaging, manifest v2, and Plugin Manager implementation details and delegates lifecycle semantics to this RFC. Other RFCs MUST reference this lifecycle contract and MUST NOT define a competing plugin state model or transition table.

### 3.1 Lifecycle States

Every plugin MUST implement the following lifecycle:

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

A plugin MAY enter `Failed` when a lifecycle operation cannot complete successfully.

### 3.2 Lifecycle Operations

| Operation | Responsibility |
|---|---|
| Discover | Identify plugin metadata and entry point |
| Register | Register plugin identity and manifest |
| Resolve | Validate dependencies and compatibility |
| Initialize | Allocate resources and register internal components |
| Activate | Make plugin capabilities available |
| Deactivate | Stop accepting new work |
| Stop | Terminate active execution and release resources |
| Unload | Remove plugin-owned runtime registrations |

Each operation MUST have an explicit success or failure result.

### 3.3 Plugin Manifest

Every plugin MUST declare:

- Unique plugin identifier.
- Plugin version and Kernel compatibility.
- Required and optional dependencies.
- Initialization and lifecycle entry points.
- Provided and consumed services.
- Published and subscribed events.
- Configuration requirements.
- Required capabilities and permissions.

The manifest MUST be available before plugin initialization.

### 3.4 Dependency Management

The Plugin Manager MUST:

- Resolve dependencies before initialization.
- Detect dependency cycles.
- Initialize dependencies before dependent plugins.
- Deactivate dependent plugins before their dependencies.
- Reject incompatible plugin combinations.
- Distinguish required dependencies from optional integrations.

Dependency resolution MUST produce a deterministic execution order.

### 3.5 Activation and Deactivation

Activation MUST occur only after successful initialization and dependency validation.

Deactivation MUST:

1. Stop accepting new work.
2. Prevent new plugin-owned operations.
3. Cancel or drain active executions according to shutdown policy.
4. Release plugin-owned resources.
5. Remove services, subscriptions, and registrations.
6. Report the final lifecycle state.

The Plugin Manager MUST support graceful shutdown and bounded shutdown timeouts.

### 3.6 Failure and Recovery

Plugin failures MUST be isolated and observable.

The Plugin Manager SHOULD support:

- Failed-state reporting.
- Dependency impact analysis.
- Controlled restart.
- Plugin replacement.
- Recovery through reinitialization.

Automatic recovery MUST NOT bypass dependency validation or governance policies.

## 4. Execution Context

Context represents the execution environment associated with a runtime operation.

### 4.1 Context Structure

A Context SHOULD contain:

- Runtime identifier.
- Execution identifier.
- Parent Context reference.
- Plugin identity.
- Active Scope reference.
- Cancellation signal.
- Trace and correlation metadata.
- Execution-specific metadata.

Identity and authorization information MAY be referenced by Context, but MUST be validated by the corresponding governance components.

### 4.2 Context Propagation

- Every managed execution MUST have an explicit Context.
- Child executions MUST inherit relevant parent metadata.
- Child Contexts MAY override execution-specific metadata.
- Cancellation MUST propagate according to defined parent-child relationships.
- Context MUST remain isolated between unrelated executions.
- Context MUST NOT implicitly grant permissions.

### 4.3 Context Lifetime

Context lifetime MUST NOT exceed its owning execution unless explicitly transferred through a supported mechanism.

Completed executions MUST release Context-owned resources and references.

Context MUST NOT be used as an unrestricted global mutable state container.

## 5. Scope and Resource Management

Scope defines the ownership and lifetime of resources acquired during execution.

### 5.1 Scope Hierarchy

The runtime SHOULD support nested Scopes:

```text
Runtime Scope
    |
Plugin Scope
    |
Execution Scope
    |
Child Execution Scope
```

Each Scope MUST have:

- Unique identifier.
- Parent Scope reference, when applicable.
- Resource ownership records.
- Cleanup handlers.
- Lifecycle state.
- Cancellation relationship.

### 5.2 Resource Ownership

Resources MUST be registered with their owning Scope.

Examples include:

- Event subscriptions.
- Service registrations.
- Fiber handles.
- File and network handles.
- Temporary storage.
- External process handles.
- Cleanup callbacks.

Resource ownership MUST be explicit and traceable.

### 5.3 Scope Lifecycle

A Scope MUST support:

```text
Created -> Active -> Closing -> Closed
```

Scope closure MUST:

1. Reject new resource acquisition.
2. Signal cancellation where applicable.
3. Execute registered cleanup operations.
4. Release owned resources.
5. Record cleanup failures.
6. Mark the Scope as closed.

Cleanup MUST be idempotent where practical.

One cleanup failure MUST NOT prevent other cleanup operations from running.

### 5.4 Scope Isolation

A child Scope MUST NOT release resources owned by its parent.

Resource transfer between Scopes MUST be explicit.

Scope closure MUST NOT be treated as a transaction rollback for external side effects.

## 6. Effect System

Effects represent explicit requests to perform operations that may interact with runtime state or external resources.

### 6.1 Effect Categories

The runtime SHOULD support the following categories:

| Category | Examples |
|---|---|
| Runtime | Service invocation, event publication |
| I/O | File access, network requests |
| Execution | Fiber creation, process execution |
| Integration | Tool invocation, external API calls |
| Governance | Authorization checks, approval requests |
| Modification | Plugin changes, dynamic code execution |

Effect categories are extensible and MUST NOT be hardcoded into the Kernel.

### 6.2 Effect Execution Model

Every Effect MUST follow a controlled execution pipeline:

```text
Effect Construction
        |
Effect Submission
        |
Context Resolution
        |
Policy and Authorization Checks
        |
Handler Resolution
        |
Effect Execution
        |
Result or Error
        |
Audit and Tracing
```

The pipeline MUST support cancellation and execution deadlines.

### 6.3 Effect Handler Contract

Each Effect Handler MUST declare:

- Supported Effect type.
- Handler identity and ownership.
- Required capabilities.
- Execution requirements.
- Result and error semantics.
- Resource ownership requirements.

Handlers MUST execute within an appropriate Context and Scope.

### 6.4 Effect Safety

- Constructing an Effect MUST NOT execute it.
- Effects MUST execute only through registered handlers.
- Applicable authorization and policy checks MUST occur before execution.
- External side effects MUST be identifiable.
- Execution results and failures MUST be observable.
- Retry behavior MUST be explicitly defined for each Effect type.

The runtime MUST NOT assume that external operations are reversible or idempotent.

## 7. Plugin and Runtime Integration

The Plugin Manager, Context, Scope, and Effect System MUST operate as one coordinated execution model.

The following rules apply:

1. Every activated plugin MUST own a Plugin Scope.
2. Every managed execution MUST have a Context and an associated Scope.
3. Plugin-created resources MUST belong to an identifiable Scope.
4. Effects MUST inherit the applicable execution Context.
5. Effect Handlers MUST respect resource ownership.
6. Plugin deactivation MUST prevent new plugin-owned Effects.
7. Active Effects MUST be cancelled or drained according to shutdown policy.
8. Scope closure MUST release plugin-owned resources.
9. Plugin unloading MUST occur only after lifecycle cleanup is complete.

## 8. Common Lisp API Requirements

The implementation SHOULD expose stable APIs with the following conceptual interfaces:

```lisp
(register-plugin ...)
(initialize-plugin ...)
(activate-plugin ...)
(deactivate-plugin ...)
(unload-plugin ...)

(make-context ...)
(child-context ...)

(make-scope ...)
(register-resource ...)
(close-scope ...)

(make-effect ...)
(register-effect-handler ...)
(execute-effect ...)
```

These names define conceptual interfaces, not mandatory function signatures.

The implementation MUST provide consistent error conditions and lifecycle results.

Macros MAY be introduced to simplify plugin declarations and lifecycle hooks.

## 9. Acceptance Criteria

The implementation is compliant when:

1. Plugins follow a validated lifecycle.
2. Dependency resolution detects cycles and incompatible versions.
3. Failed initialization prevents plugin activation.
4. Context propagates correctly across managed executions.
5. Context does not implicitly grant authorization.
6. Scopes track ownership and reliably release resources.
7. Effect construction is separate from execution.
8. Effects execute through registered handlers and governance checks.
9. Plugin shutdown prevents new work and cleans up owned resources.
10. Failures are observable and do not silently corrupt unrelated plugins.

## 10. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0002 | Defines the Minimal Kernel and foundational Runtime contracts |
| RFC-0014 | Defines Lisp-native DSL for declaring runtime components |
| RFC-0022 | Defines Skills, Tools, and Capability Discovery |
| RFC-0023 | Defines Identity, Authorization, and Trust Management |
| RFC-0024 | Defines Governance and Human Oversight |
| RFC-0004 | Defines Service Registry and Event System |

This RFC defines lifecycle and execution semantics. Detailed service discovery, event delivery guarantees, and plugin packaging SHOULD be specified separately.

## 11. Final Principles

AILisp Harness MUST maintain four fundamental guarantees:

- **Lifecycle Integrity:** Plugins have explicit, dependency-aware lifecycle management governed by this RFC.
- **Execution Integrity:** Context preserves execution identity and propagation boundaries.
- **Resource Integrity:** Scopes guarantee clear resource ownership and deterministic cleanup.
- **Effect Integrity:** Side effects pass through controlled execution and governance mechanisms.

**Every plugin has a lifecycle. Every execution has a Context. Every resource has an owner. Every side effect has an explicit execution path.**
