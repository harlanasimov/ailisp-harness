# RFC-0029: Capability Discovery and Resolution

| Field | Value |
| --- | --- |
| RFC | 0029 |
| Title | Capability Discovery and Resolution |
| Status | Proposed |
| Implementation | Baseline |
| Category | Core Architecture / Capability Discovery |
| Version | 1.2.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0008, RFC-0023, RFC-0024 |
| Related RFCs | RFC-0012, RFC-0014, RFC-0022 |
| Project | AILisp Harness |

---

## 1. Abstract

This RFC defines the plugin-layer Capability Catalog, capability queries, and provider resolution for AILisp Harness.

It establishes how runtime capabilities are declared, indexed, queried, and resolved into candidate provider recommendations without depending on specific plugin implementations.

Single ownership is explicit:

- **RFC-0004** is the sole lower-layer Service Registry and Event System.
- **RFC-0008** is the sole plugin manifest/package and Plugin Manager contract; **RFC-0003** owns plugin lifecycle semantics.
- **RFC-0005** is the sole authority for Profiles, Bundles, Composition Manager, Composition Plan, Composition Lock Manifest, and composition activation/deactivation.
- **RFC-0029** defines only the plugin-layer Capability Catalog, capability queries, and provider resolution. It MUST NOT create a second Kernel Registry, Service Registry, plugin lifecycle, composition lifecycle, Composition Plan, or Composition Lock Manifest.
- **RFC-0022** owns the Agent-facing Skills, Tools, Tool Providers, Skill Packages, Capability Bundles, and Marketplace domain model. RFC-0029 supplies generic capability metadata/catalog/query/resolution consumed by RFC-0022 and other upper layers; it MUST NOT define a parallel Skill/Tool/Provider/Marketplace domain model or domain registry.

The Capability Catalog is a derived query index over authoritative metadata from RFC-0004, RFC-0008, and domain definition registries (including the RFC-0022 Skill/Tool/Provider domain registries). Resolution returns explainable candidate provider selections; composition and activation decisions flow through RFC-0005.

Both RFC-0022 and RFC-0029 reuse the RFC-0004 Service Registry, RFC-0005 Composition Manager, RFC-0008 packaging/Plugin Manager, RFC-0003 plugin lifecycle and Effect/governance boundaries; neither creates a second runtime registry or execution authorization path.

**Capability discovery answers what the runtime can do and which providers may satisfy a query; RFC-0005 determines how the runtime is composed and activated.**

## 2. Design Principles

1. **Explicit Declaration:** Capabilities MUST have machine-readable contracts.
2. **Implementation Independence:** Consumers MUST depend on capability contracts rather than specific plugin implementations.
3. **Dynamic Query:** Capabilities SHOULD be discoverable at runtime from current authoritative metadata.
4. **Permission Awareness:** Discovery MUST NOT imply authorization to invoke a capability.
5. **Derived, Not Authoritative:** The Capability Catalog MUST NOT become an independent source of service availability, plugin lifecycle state, or composition state.
6. **Deterministic Resolution:** Resolution MUST produce explainable and reproducible candidate provider sets for declared inputs.
7. **Minimal Kernel:** Capability catalog, query, and resolution MUST remain above the Kernel.
8. **Lifecycle Integration:** Capability availability MUST reflect RFC-0004 service state and the RFC-0003 plugin lifecycle (implemented by RFC-0008 Plugin Manager) without maintaining parallel lifecycle state.
9. **No Duplicate Composition:** Composition planning, validation, and activation MUST remain owned by RFC-0005.
10. **Extensibility:** New capability types MUST NOT require changes to the Kernel.

## 3. Core Domain Model

| Entity | Responsibility |
|---|---|
| Capability | A declared unit of functionality available to consumers. |
| Capability Contract | Defines the interface, requirements, and behavior of a capability. |
| Capability Provider Reference | A reference to the Plugin, Service, or Definition that implements a capability. |
| Capability Catalog | A plugin-layer derived query index of capability declarations and provider metadata. |
| Capability Query | Describes a consumer's capability requirements. |
| Capability Resolution Result | Ordered candidate provider references, compatibility checks, and explainability metadata. |

A Capability Contract MUST define:

- Unique capability ID.
- Name and description.
- Capability type.
- Contract version.
- Input and output schemas, where applicable.
- Required dependencies.
- Required permissions and capabilities.
- Provider declaration reference.
- Compatibility and availability metadata source.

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
| Service | A reusable runtime service published through RFC-0004. |
| Operation | An executable action. |
| Resource | An accessible runtime resource. |
| Provider | An implementation of an extensible interface. |
| Runtime Feature | A runtime-level functional capability. |

Capability classification is descriptive and MUST NOT replace the distinct domain models defined by other RFCs.

A Plugin or Service MAY provide multiple capabilities. Multiple Plugins or Services MAY implement the same capability contract.

## 5. Capability Catalog and Discovery

The Capability Catalog MUST be implemented as a plugin-layer service, never as a Kernel primitive.

It is a derived query index that consumes:

- RFC-0004 Service Registry definitions, service ownership, lifecycle state, and event notifications.
- RFC-0008 plugin manifests/Plugin Manager metadata for provided capabilities, versions, permissions, and RFC-0003 lifecycle state.
- Domain definition registries for capability declarations owned by Definitions where applicable.

The Catalog MAY maintain search, filtering, and explainability metadata. It MUST NOT maintain authoritative service availability, plugin lifecycle, or composition state. Stale capability entries MUST be invalidated or filtered when RFC-0004 reports service unavailability/unregistration or RFC-0003/RFC-0008 report plugin deactivation/unload/failure.

The Catalog MUST support:

- Capability declaration registration and removal tied to an owning plugin/service identity.
- Contract and version lookup.
- Provider reference identification.
- Dependency declarations.
- Lifecycle-aware projected availability.
- Capability metadata queries.
- Compatibility filtering.
- Catalog change notifications published through RFC-0004 events.

Discovery SHOULD support queries based on:

- Capability ID or type.
- Contract version.
- Functional requirements.
- Input and output compatibility.
- Required dependencies.
- Provider constraints.
- Environment and execution context.

Discovery results MUST distinguish between declared, available, compatible, and authorized capabilities.

The Catalog MUST NOT expose sensitive provider configuration or internal implementation details to unauthorized consumers.

## 6. Capability Resolution

Capability Resolution selects candidate providers that satisfy a consumer's requirements.

The resolver MUST evaluate:

1. Capability identity and contract compatibility.
2. Provider availability from authoritative RFC-0004 Service Registry state and RFC-0003/RFC-0008 plugin lifecycle state.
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

A Capability Resolution Result MUST contain ordered candidate provider references and explanation metadata. It MUST NOT activate plugins, plan runtime composition, create lock manifests, or mutate runtime state.

Provider selection MUST be explainable. When resolution is performed for composition, RFC-0005 Composition Manager records the chosen providers and constraints in the RFC-0005 Composition Plan and Composition Lock Manifest.

Resolution MUST NOT silently substitute an incompatible implementation.

## 7. Integration with RFC-0004, RFC-0005, and RFC-0008

Responsibilities are split as follows:

| Concern | Sole Owner |
|---|---|
| Service availability, service lifecycle, service dependencies, service replacement | RFC-0004 Service Registry |
| Plugin manifest/package, Plugin Manager, dependency ordering | RFC-0008 |
| Plugin lifecycle semantics and failure isolation | RFC-0003 |
| Profile, Bundle, Composition Manager, Composition Plan, Composition Lock Manifest, activation/deactivation, profile switching | RFC-0005 |
| Capability contracts, catalog queries, capability resolution results | RFC-0029 |
| Definition DSL/model and validation | RFC-0014 |
| Definition change/live-programming protocols and Runtime Introspection | RFC-0025 |
| Definition Snapshot persistence | RFC-0015 |

Capability discovery and resolution feed RFC-0005; they do not replace it. Composition planning and activation MUST use the RFC-0005 Composition Manager and produce the RFC-0005 Composition Plan and Composition Lock Manifest.

RFC-0029 MUST NOT define a parallel composition lifecycle. RFC-0005 is the only model for composition states and transitions. RFC-0029 resolution operations are query-style operations and MUST NOT introduce an independent composition state machine, composition request lifecycle, or persisted composition state for a runtime composition.

Dynamic capability availability changes MUST be realized through the RFC-0003 plugin lifecycle implemented by RFC-0008 Plugin Manager and RFC-0005 composition/profile switching. Active executions remain protected according to RFC-0005, RFC-0003, and RFC-0007.

## 8. Capability Invocation and Governance

Discovery, resolution, authorization, and invocation are separate operations.

A successful discovery or resolution result MUST NOT grant execution permission.

Before invocation, the runtime MUST verify:

- Consumer identity.
- Provider identity and trust status.
- Required permissions.
- Capability-specific policies.
- Execution Context and Scope.
- Applicable approval requirements.

Capability invocation SHOULD use the unified Effect execution and governance mechanisms defined in RFC-0003 and RFC-0024.

Capability delegation MUST preserve identity and authorization constraints.

## 9. Observability and Consistency

The runtime SHOULD expose:

- Declared capabilities and their owning providers.
- Capability contracts and versions.
- Discovery and resolution results with explanations.
- Provider projected availability.
- Dependency relationships.
- Resolution failures and compatibility conflicts.

Active compositions and composition plans MUST be observed through RFC-0005, not through a second capability-owned composition model.

Runtime capability changes SHOULD generate events through RFC-0004. The Catalog MUST NOT expose stale capabilities as available after their providers have been unregistered, deactivated, failed, or unloaded.

## 10. Common Lisp API Requirements

AILisp Harness SHOULD expose a Lisp-native capability catalog and resolution API.

Conceptual interfaces:

```lisp
(define-capability ...)
(register-capability-declaration ...)
(unregister-capability-declaration ...)
(get-capability ...)
(list-capabilities ...)
(discover-capabilities ...)
(query-capabilities ...)

(resolve-capability ...)
(explain-capability-resolution ...)
(select-capability-provider ...)
(capability-available-p ...)
```

These interfaces describe architectural capabilities, not mandatory function signatures.

Composition APIs such as resolve/validate/activate/deactivate composition belong to RFC-0005 and MUST NOT be redefined or shadowed by RFC-0029.

Capability contracts SHOULD support Lisp-native definitions while remaining serializable for catalog exchange and external integration.

## 11. Acceptance Criteria

An implementation conforms to this RFC when:

1. Plugins and services can declare capabilities independently of their implementations.
2. Capabilities can be discovered through structured queries.
3. Discovery results distinguish declared, available, compatible, and authorized capabilities.
4. Multiple providers can implement the same capability contract.
5. Resolution evaluates dependencies, versions, trust, permissions, and authoritative service/plugin state.
6. Resolution results are explainable and side-effect-free, with no activation or composition planning behavior.
7. The Capability Catalog is derived from RFC-0004/RFC-0008 metadata and never becomes an authoritative second Service Registry or plugin lifecycle; RFC-0003 remains lifecycle semantics owner.
8. No second composition lifecycle, Composition Plan, or Composition Lock Manifest exists in RFC-0029; RFC-0005 owns those contracts.
9. Provider changes and failures are observable through RFC-0004 events, and stale capabilities are not reported as available.
10. Capability invocation follows RFC-0003/RFC-0024 governance and Effect mechanisms.
11. Capability catalog, query, and resolution operate independently of the Kernel.
12. Agent-facing Skills, Tools, Tool Providers, Capability Bundles, and Marketplace remain owned by RFC-0022; RFC-0029 does not replace those domain registries or models.

## 12. Relationship to Other RFCs

- **RFC-0002:** Defines the Minimal Kernel and Runtime Architecture.
- **RFC-0003:** Defines Plugin Lifecycle, Context, Scope, and Effects.
- **RFC-0004:** Defines the sole Service Registry and Event System.
- **RFC-0005:** Defines the sole Profile, Bundle, Composition Manager, Composition Plan, and Composition Lock Manifest authority.
- **RFC-0008:** Defines Plugin Packaging and Plugin Manager metadata consumed by the catalog; lifecycle semantics are owned by RFC-0003.
- **RFC-0014:** Defines Lisp-native DSL and Definition versioning where capabilities are declared by Definitions.
- **RFC-0022:** Defines the upper-layer Agent-facing Skills, Tools, Tool Providers, Skill Packages, Capability Bundles, and Marketplace domain model; it consumes RFC-0029 generic capability metadata/catalog/resolution.
- **RFC-0023:** Defines Identity, Authorization, and Trust Management.
- **RFC-0024:** Defines Governance, Human Oversight, and Policy Lifecycle Management.

RFC-0029 is the generic lower capability metadata/discovery layer; RFC-0022 is an upper Agent-facing domain model that consumes it. RFC-0022 owns Skill/Tool/Provider domain registries and Marketplace distribution; RFC-0029 does not depend on RFC-0022 and does not define Skills, Tools, Tool Providers, Capability Bundles, or Marketplace. RFC-0004 owns service availability; RFC-0005 owns runtime composition and activation; RFC-0003 owns plugin lifecycle semantics; RFC-0008 owns plugin packaging/Plugin Manager; RFC-0003 owns the Effect pipeline; RFC-0023 owns authorization and auth-capability; RFC-0024 owns governance. Neither RFC-0029 Capability Resolution nor RFC-0022 discovery grants execution permission.

## 13. Final Principles

AILisp Harness SHOULD treat capabilities as explicit, discoverable contracts rather than implicit properties of loaded Plugins.

Capability discovery and resolution SHOULD remain derived, explainable, and side-effect-free. Runtime composition MUST be performed by RFC-0005 using authoritative RFC-0004 service state, RFC-0003 lifecycle semantics, and RFC-0008 packaging/Plugin Manager metadata.

**Plugins and services provide implementations. Capabilities declare contracts. The Capability Catalog indexes metadata. Resolution selects candidates. RFC-0005 builds and activates the runtime. Governance controls access.**
