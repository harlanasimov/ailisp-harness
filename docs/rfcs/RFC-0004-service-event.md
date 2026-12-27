# RFC-0004: Service Registry and Event System

| Field | Value |
| --- | --- |
| RFC | 0004 |
| Title | Service Registry and Event System |
| Status | Accepted |
| Implementation | Refactored |
| Category | Core Runtime |
| Version | 1.0.0 |
| Depends On | None |
| Related RFCs | RFC-0002, RFC-0003, RFC-0014, RFC-0022, RFC-0023, RFC-0024 |

---

## 1. Abstract

This RFC defines the Service Registry and Event System of AILisp Harness.

The Service Registry provides a unified mechanism for registering, discovering, resolving, and managing runtime services.

The Event System provides decoupled communication between plugins and runtime components through event publication and subscription.

Both systems are foundational Kernel facilities. They provide infrastructure mechanisms without imposing application-specific service or event semantics.

**Ownership:** This RFC is the sole lower-layer Service Registry and Event System for AILisp Harness. Service availability, service lifecycle, service dependencies, and service replacement are authoritative here. Capability discovery (RFC-0029), plugin composition (RFC-0005), and domain modules consume this registry and MUST NOT define a competing service registry, service lifecycle, or availability state.

## 2. Design Principles

The implementation MUST follow these principles:

1. **Explicit Registration:** Services and event handlers MUST be registered explicitly.
2. **Unique Identity:** Every service and event type MUST have a well-defined identity.
3. **Plugin Ownership:** Every registration MUST have an identifiable owner.
4. **Dependency Awareness:** Service dependencies MUST be validated before plugin activation.
5. **Loose Coupling:** Plugins SHOULD communicate through events when direct service invocation is unnecessary.
6. **Lifecycle Integration:** Registrations MUST follow their owner's lifecycle.
7. **Failure Isolation:** Individual handler failures MUST NOT silently disrupt unrelated handlers.
8. **Extensibility:** New service types and event types MUST NOT require Kernel modification.

## 3. Service Registry

### 3.1 Responsibilities

The Service Registry MUST provide:

- Service registration and unregistration.
- Service discovery and lookup.
- Dependency declaration and resolution.
- Service availability checks.
- Service ownership tracking.
- Lifecycle-aware service replacement.
- Service metadata and version information.

The Registry manages service instances and contracts, not application-specific business logic.

### 3.2 Service Definition

Every registered service MUST have:

- Unique service identifier.
- Service contract or interface.
- Implementation reference.
- Version.
- Owning plugin identifier.
- Lifecycle state.
- Dependency declarations.
- Optional configuration and metadata.

Service identifiers MUST be unique within their registry namespace.

### 3.3 Service Lifecycle

Services MUST follow a defined lifecycle:

```text
Registered
    |
Initialized
    |
Available
    |
Unavailable
    |
Unregistered
```

A service MAY enter `Failed` when initialization or execution cannot proceed safely.

Only `Available` services MAY be resolved for normal execution.

### 3.4 Registration and Resolution

The Service Registry MUST:

1. Validate service identifiers and contracts.
2. Reject conflicting registrations unless replacement is explicitly authorized.
3. Associate every service with its owning plugin.
4. Resolve required dependencies before plugin activation.
5. Prevent access to unavailable or unregistered services.
6. Respect service ownership during removal.

Service lookup MUST return an explicit result or a well-defined error condition.

### 3.5 Dependency Management

Service dependencies MUST support:

- Required dependencies.
- Optional dependencies.
- Version constraints.
- Dependency validation.
- Dependency-aware activation and shutdown.

Circular dependencies MUST be detected and rejected unless a separately defined lazy-resolution mechanism explicitly supports them.

### 3.6 Service Access

Plugins MUST access services through stable service contracts.

The Registry SHOULD support:

- Direct service lookup.
- Context-aware service resolution.
- Scoped service access.
- Service capability validation.

Service resolution MUST NOT implicitly grant authorization.

### 3.7 Service Replacement

The Registry SHOULD support controlled service replacement.

Replacement MUST:

- Validate compatibility.
- Respect active consumers.
- Prevent inconsistent service states.
- Preserve ownership information.
- Fail safely when replacement cannot complete.

Hot replacement MUST NOT be assumed to preserve the state of existing service instances.

## 4. Event System

### 4.1 Responsibilities

The Event System MUST provide:

- Event type registration.
- Event publication.
- Event subscription.
- Handler registration and removal.
- Event metadata and correlation.
- Handler execution management.
- Error reporting.
- Lifecycle-aware cleanup.

The Event System provides runtime communication infrastructure, not a durable messaging system.

### 4.2 Event Definition

Every event type SHOULD declare:

- Unique event identifier.
- Event schema or data contract.
- Version.
- Description.
- Optional metadata requirements.

Event identifiers MUST remain stable across compatible implementations.

Events SHOULD be immutable after publication.

### 4.3 Event Structure

An event SHOULD contain:

- Event identifier.
- Event type.
- Event version.
- Source plugin or runtime component.
- Creation timestamp.
- Correlation identifier.
- Optional causation identifier.
- Event payload.

The payload MUST conform to its declared event contract.

### 4.4 Event Publication

Event publishers MUST:

- Publish through the Event Dispatcher.
- Provide valid event metadata.
- Respect applicable authorization policies.
- Handle publication failures explicitly.

The Dispatcher MUST determine the eligible subscribers and execute their handlers according to the configured dispatch policy.

### 4.5 Event Subscription

Subscriptions MUST declare:

- Event type or supported event pattern.
- Handler identity.
- Owning plugin.
- Execution requirements.
- Optional filtering conditions.

The Event System SHOULD support:

- Multiple subscribers.
- Event type filtering.
- Subscription priorities.
- Handler cancellation.
- Controlled subscription removal.

Subscription priorities MAY influence dispatch order but MUST NOT imply transactionality.

### 4.6 Dispatch Semantics

The Event System MUST support at least two dispatch modes:

| Mode | Description |
|---|---|
| Synchronous | Handlers execute within the publisher's execution flow |
| Asynchronous | Handlers execute as managed runtime executions |

The selected mode MUST be explicit or defined by the event contract.

For synchronous dispatch, handler failures MUST be reported to the publisher.

For asynchronous dispatch, handler failures MUST be reported through runtime supervision and observability mechanisms.

The Event System MUST NOT silently discard handler failures.

### 4.7 Delivery Guarantees

The in-memory Event System MUST define its delivery semantics explicitly.

By default:

- Publication is process-local.
- Delivery is best-effort.
- Events are not guaranteed to survive process termination.
- Duplicate delivery is possible where asynchronous execution or retry is involved.
- Global event ordering is not guaranteed.

Durable delivery, replay, persistence, and cross-process messaging MUST be implemented by dedicated plugins.

## 5. Error Handling and Isolation

The Service Registry and Event System MUST provide consistent error reporting.

The following rules apply:

- Duplicate service registrations MUST be rejected or explicitly resolved.
- Missing required services MUST prevent dependent plugin activation.
- Unavailable services MUST NOT be silently returned as valid.
- Event handler failures MUST be isolated and observable.
- Invalid event payloads MUST be rejected.
- Unregistered subscriptions MUST NOT receive new events.
- Plugin failures MUST trigger appropriate registration cleanup.

Errors SHOULD include service or event identity, plugin ownership, execution Context, and correlation information.

## 6. Lifecycle Integration

Service and event registrations MUST integrate with the Plugin Lifecycle defined in RFC-0003.

### 6.1 Plugin Activation

During activation:

1. Validate plugin dependencies.
2. Register owned services.
3. Register event subscriptions.
4. Verify required runtime dependencies.
5. Make the plugin's capabilities available.

### 6.2 Plugin Deactivation

During deactivation:

1. Stop accepting new service requests.
2. Remove or disable event subscriptions.
3. Drain or cancel active handler executions.
4. Release service-owned resources.
5. Unregister plugin-owned services.
6. Complete plugin shutdown.

The Plugin Manager MUST ensure that registrations cannot outlive their owning plugin unintentionally.

## 7. Security and Governance

The Service Registry and Event System MUST expose governance integration points.

Policies SHOULD control:

- Service discovery and access.
- Service invocation.
- Service registration and replacement.
- Event publication.
- Event subscription.
- Access to sensitive event payloads.

The Event System MUST NOT assume that all subscribers are authorized to access every published event.

Authorization MUST be evaluated at the appropriate execution boundary, including when asynchronous handlers execute under a different execution Context.

## 8. Common Lisp API Requirements

The implementation SHOULD expose stable interfaces with the following conceptual APIs:

```lisp
(register-service ...)
(unregister-service ...)
(resolve-service ...)
(find-service ...)
(service-available-p ...)

(register-event-type ...)
(publish-event ...)
(subscribe-event ...)
(unsubscribe-event ...)
(dispatch-event ...)
```

These names define conceptual interfaces, not mandatory function signatures.

The implementation SHOULD support declarative registration through Common Lisp macros:

```lisp
(define-service ...)
(define-event ...)
```

Macro definitions and runtime registration MUST remain separate concerns.

The implementation MUST provide consistent conditions for registration conflicts, missing dependencies, invalid events, and handler failures.

## 9. Acceptance Criteria

The implementation is compliant when:

1. Services can be registered, resolved, and unregistered.
2. Service ownership and lifecycle states are tracked.
3. Required service dependencies are validated.
4. Incompatible and conflicting registrations are rejected.
5. Plugins can publish and subscribe to typed events.
6. Synchronous and asynchronous dispatch are supported.
7. Handler failures are observable and isolated.
8. Event delivery guarantees are explicitly documented.
9. Plugin deactivation cleans up owned services and subscriptions.
10. Service and event operations support governance enforcement.

## 10. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0002 | Defines the Minimal Kernel and foundational Runtime contracts |
| RFC-0003 | Defines Plugin Lifecycle, Context, Scope, and Effects |
| RFC-0014 | Defines Lisp-native DSL for service and event declarations |
| RFC-0022 | Defines Tools, Skills, and Capability Discovery |
| RFC-0023 | Defines Identity, Authorization, and Trust Management |
| RFC-0024 | Defines Governance and Policy Enforcement |

This RFC defines in-memory service and event infrastructure. Durable messaging, distributed event delivery, and application-level registries SHOULD be specified separately.

## 11. Final Principles

AILisp Harness MUST maintain the following guarantees:

- Services have explicit contracts, identities, and owners.
- Service dependencies are validated before activation.
- Events provide decoupled communication through typed contracts.
- Event delivery semantics are explicit.
- Handler failures are observable and isolated.
- Registrations follow plugin lifecycle boundaries.
- Service and event access remain subject to governance.

**Services provide explicit capabilities. Events provide decoupled communication. The Registry and Dispatcher provide the infrastructure that connects the plugin ecosystem.**
