# RFC-0029: Capability Discovery and Runtime Composition

- **Project:** AILisp Harness
- **Status:** Proposed
- **Category:** Core Architecture
- **Version:** 1.0
- **Depends On:** RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0022, RFC-0023, RFC-0024

## 1. Abstract

This RFC defines Capability Discovery and Runtime Composition for AILisp Harness.

It establishes how runtime capabilities are declared, discovered, evaluated, resolved, and composed into executable environments.

The architecture enables Agents, Plugins, and other runtime components to discover available capabilities dynamically without depending on specific implementations.

It supports:

- Capability declaration and registration.
- Runtime capability discovery.
- Capability matching and resolution.
- Dependency and compatibility analysis.
- Dynamic runtime composition.
- Permission-aware capability access.
- Composition validation and lifecycle management.

**Capability Discovery answers what the runtime can do; Runtime Composition determines how those capabilities are assembled into an executable environment.**

## 2. Design Principles

1. **Explicit Declaration:** Capabilities MUST have machine-readable contracts.
2. **Implementation Independence:** Consumers MUST depend on capability contracts rather than specific plugin implementations.
3. **Dynamic Discovery:** Capabilities SHOULD be discoverable at runtime.
4. **Permission Awareness:** Discovery MUST NOT imply authorization to invoke a capability.
5. **Deterministic Composition:** Composition MUST produce a validated and reproducible execution plan.
6. **Minimal Kernel:** Capability discovery and composition MUST remain above the Kernel.
7. **Lifecycle Integration:** Capability availability MUST reflect the lifecycle of its owning component.
8. **Extensibility:** New capability types MUST NOT require changes to the Kernel.

## 3. Core Domain Model

| Entity | Responsibility |
|---|---|
| Capability | A declared unit of functionality available to consumers. |
| Capability Contract | Defines the interface, requirements, and behavior of a capability. |
| Capability Provider | A Plugin or runtime component that implements a capability. |
| Capability Registry | Maintains registered capability declarations. |
| Capability Query | Describes a consumer's capability requirements. |
| Capability Resolution | Identifies compatible providers for a query. |
| Composition | Defines a set of capabilities and their dependencies. |
| Composition Plan | Describes how selected providers are configured and activated. |

A Capability Contract MUST define:

- Unique capability ID.
- Name and description.
- Capability type.
- Contract version.
- Input and output schemas, where applicable.
- Required dependencies.
- Required permissions and capabilities.
- Provider identity.
- Availability and lifecycle information.

Capability identity MUST remain independent of provider identity.

## 4. Capability Model

A Capability represents an independently discoverable runtime function or resource.

Examples include:

- Model Inference.
- Tool Execution.
- Web Search.
- File Operations.
- Memory Retrieval.
- Knowledge Search.
- Recursive Inference.
- Code Execution.
- Workspace Management.
- Artifact Storage.
- Runtime Inspection.

Capabilities MAY be classified by type:

| Type | Description |
|---|---|
| Service | A reusable runtime service. |
| Operation | An executable action. |
| Resource | An accessible runtime resource. |
| Provider | An implementation of an extensible interface. |
| Runtime Feature | A runtime-level functional capability. |

Capability classification is descriptive and MUST NOT replace the distinct domain models defined by other RFCs.

A Plugin MAY provide multiple capabilities. Multiple Plugins MAY implement the same capability contract.

## 5. Capability Registry and Discovery

The Capability Registry SHOULD be implemented as a runtime service or plugin.

It MUST support:

- Capability registration and removal.
- Contract and version lookup.
- Provider identification.
- Dependency declarations.
- Lifecycle-aware availability.
- Capability metadata queries.
- Compatibility filtering.
- Registry change notifications.

Discovery SHOULD support queries based on:

- Capability ID or type.
- Contract version.
- Functional requirements.
- Input and output compatibility.
- Required dependencies.
- Provider constraints.
- Environment and execution context.

Discovery results MUST distinguish between declared, available, compatible, and authorized capabilities.

The registry MUST NOT expose sensitive provider configuration or internal implementation details to unauthorized consumers.

## 6. Capability Resolution

Capability Resolution selects providers that satisfy a consumer's requirements.

The resolver MUST evaluate:

1. Capability identity and contract compatibility.
2. Provider availability and lifecycle state.
3. Required dependencies.
4. Version constraints.
5. Runtime and environment compatibility.
6. Execution permissions and trust policies.
7. Resource and execution constraints.

When multiple providers satisfy the same contract, the resolver MAY apply configurable selection policies, including:

- Explicit provider preference.
- Version compatibility.
- Reliability and health.
- Resource requirements.
- Execution cost.
- Trust level.

Provider selection MUST be explainable and recorded in the resulting Composition Plan.

Resolution MUST NOT silently substitute an incompatible implementation.

## 7. Runtime Composition

Runtime Composition assembles selected capabilities into an executable environment.

It builds upon RFC-0005, which defines Profiles, Bundles, and plugin composition.

The architecture distinguishes:

| Concept | Responsibility |
|---|---|
| Plugin | Provides an implementation. |
| Capability | Declares functionality available to consumers. |
| Bundle | Groups reusable Plugins. |
| Profile | Defines a predefined runtime configuration. |
| Composition | Resolves capabilities and providers for a particular execution environment. |

A Composition MAY include:

- Selected capability providers.
- Plugin dependencies.
- Service bindings.
- Configuration.
- Permission requirements.
- Resource constraints.
- Activation order.
- Execution policies.

Composition MUST validate dependencies, conflicts, versions, permissions, and compatibility before activation.

The resulting Composition Plan MUST identify the exact providers and versions selected.

## 8. Dynamic Composition Lifecycle

A Composition SHOULD follow this lifecycle:

`Requested → Discovering → Resolving → Validating → Prepared → Activating → Active`

Additional outcomes:

- Rejected
- Failed
- Deactivated
- Invalidated

Requirements:

- Composition MUST be validated before activation.
- Activation MUST respect plugin dependency ordering.
- Capability availability MUST reflect provider lifecycle changes.
- Provider failure MUST be observable by dependent consumers.
- Composition changes MUST NOT silently invalidate active executions.
- Runtime replacement MUST follow controlled lifecycle transitions.

Dynamic composition MAY occur at runtime, but changes MUST respect the execution boundaries and policies of affected Runs.

## 9. Capability Invocation and Governance

Discovery, resolution, authorization, and invocation are separate operations.

A successful discovery result MUST NOT grant execution permission.

Before invocation, the runtime MUST verify:

- Consumer identity.
- Provider identity and trust status.
- Required permissions.
- Capability-specific policies.
- Execution Context and Scope.
- Applicable approval requirements.

Capability invocation SHOULD use the unified Effect execution and governance mechanisms defined in RFC-0003 and RFC-0024.

Capability delegation MUST preserve identity and authorization constraints.

## 10. Observability and Consistency

The runtime SHOULD expose:

- Registered capabilities.
- Capability providers and versions.
- Discovery and resolution results.
- Active compositions.
- Provider availability.
- Dependency relationships.
- Activation and deactivation events.
- Resolution failures and compatibility conflicts.

Composition Plans SHOULD be reproducible from their declared inputs and version constraints.

Runtime capability changes SHOULD generate events through RFC-0004.

The registry MUST avoid exposing stale capabilities as available after their providers have been unloaded or deactivated.

## 11. Common Lisp API Requirements

AILisp Harness SHOULD expose a Lisp-native capability discovery and composition API.

Conceptual interfaces:

```lisp
(define-capability ...)
(register-capability ...)
(unregister-capability ...)
(get-capability ...)
(list-capabilities ...)
(discover-capabilities ...)
(query-capabilities ...)

(resolve-capability ...)
(validate-capability ...)
(select-capability-provider ...)

(create-composition ...)
(resolve-composition ...)
(validate-composition ...)
(prepare-composition ...)
(activate-composition ...)
(deactivate-composition ...)
(get-composition ...)
(composition-status ...)
```

These interfaces describe architectural capabilities, not mandatory function signatures.

Capability contracts SHOULD support Lisp-native definitions while remaining serializable for registry exchange and external integration.

## 12. Acceptance Criteria

An implementation conforms to this RFC when:

1. Plugins and runtime components can declare capabilities independently of their implementations.
2. Capabilities can be discovered through structured queries.
3. Discovery results distinguish availability, compatibility, and authorization.
4. Multiple providers can implement the same capability contract.
5. Provider resolution evaluates dependencies, versions, trust, and permissions.
6. Runtime compositions produce explicit and reproducible plans.
7. Composition activation follows plugin lifecycle rules.
8. Provider changes and failures are observable.
9. Capability invocation follows established governance and Effect mechanisms.
10. Capability discovery and composition operate independently of the Kernel.

## 13. Relationship to Other RFCs

- **RFC-0022:** Defines Agent Skills, Tool Discovery, and Capability Marketplace.
- **RFC-0023:** Defines Identity, Authorization, and Trust Management.
- **RFC-0024:** Defines Governance, Human Oversight, and Policy Lifecycle Management.
- **RFC-0002:** Defines the Minimal Kernel and Runtime Architecture.
- **RFC-0003:** Defines Plugin Lifecycle, Context, Scope, and Effects.
- **RFC-0004:** Defines Service Registry and Event System.
- **RFC-0005:** Defines Plugin Composition, Profiles, and Bundles.

This RFC provides the general capability discovery and composition infrastructure.

RFC-0022 defines how Agent-facing Skills and Tools use discoverable capabilities. RFC-0005 defines reusable runtime composition through Profiles and Bundles.

Neither Capability nor Composition replaces the domain-specific models defined by those RFCs.

## 14. Final Principles

AILisp Harness SHOULD treat capabilities as explicit, discoverable contracts rather than implicit properties of loaded Plugins.

Runtime Composition SHOULD dynamically assemble available and authorized capabilities into a validated execution environment.

**Plugins provide implementations. Capabilities expose functionality. Discovery finds possibilities. Composition builds the runtime. Governance controls access.**
