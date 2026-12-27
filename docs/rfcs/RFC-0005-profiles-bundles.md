# RFC-0005: Plugin Composition, Profiles and Bundles

| Field | Value |
| --- | --- |
| RFC | 0005 |
| Title | Plugin Composition, Profiles and Bundles |
| Status | Accepted |
| Implementation | Refactored |
| Category | Core Architecture |
| Version | 1.0.0 |
| Depends On | None |
| Related RFCs | RFC-0000, RFC-0002, RFC-0003, RFC-0004, RFC-0014, RFC-0022, RFC-0023, RFC-0024 |

---

## 1. Abstract

This RFC defines how plugins are composed into reusable runtime configurations through Profiles and Bundles in AILisp Harness.

A Plugin provides an individual capability. A Bundle groups related plugins into a reusable distribution unit. A Profile defines the plugins, configuration, and runtime policies required for a specific execution environment.

This architecture enables AILisp Harness to support multiple applications and deployment scenarios without maintaining separate Kernel implementations or product-specific codebases.

**Ownership:** This RFC is the sole authority for Profiles, Bundles, Composition Manager, Composition Plan, Composition Lock Manifest, profile switching, and activation/deactivation. Capability discovery and resolution (RFC-0029) may supply side-effect-free candidate provider selections, but MUST NOT define a second composition lifecycle, plan, lock manifest, or activation API. Service availability is owned by RFC-0004. Composition and activation occur inside a host-owned Runtime instance (RFC-0001/RFC-0018); this RFC does not define Runtime instance, Lisp Image (RFC-0025), or Kernel lifecycle and does not introduce a Runtime Manager.

## 2. Design Principles

The implementation MUST follow these principles:

1. **Plugin-Based Composition:** Capabilities are assembled from independently managed plugins.
2. **Reusable Bundles:** Common plugin combinations SHOULD be packaged and reused.
3. **Declarative Profiles:** Runtime configurations MUST be expressible declaratively.
4. **Dependency Validation:** Composition MUST validate plugin dependencies and compatibility.
5. **Configuration Separation:** Plugin code MUST remain independent of environment-specific configuration.
6. **Reproducibility:** The same composition and configuration SHOULD produce a predictable runtime.
7. **No Kernel Variants:** Different application profiles MUST share the same Kernel implementation.
8. **Governed Activation:** Plugin activation MUST respect runtime security and governance policies.

## 3. Plugin Composition

### 3.1 Definition

Plugin Composition is the process of assembling multiple plugins into a functional runtime.

A composition defines:

- Selected plugins.
- Plugin versions and compatibility constraints.
- Required and optional dependencies.
- Plugin configuration.
- Activation order.
- Runtime policies.
- Composition metadata.

### 3.2 Composition Rules

The Composition Manager MUST:

- Resolve all required plugin dependencies.
- Detect dependency conflicts and cycles.
- Validate plugin compatibility.
- Identify missing dependencies.
- Determine a valid initialization order.
- Reject invalid compositions before activation.

Optional dependencies MAY be omitted when the dependent plugin supports degraded operation.

### 3.3 Composition Lifecycle

A composition MUST follow a controlled lifecycle:

```text
Declared
    |
Resolved
    |
Validated
    |
Prepared
    |
Activated
    |
Deactivated
```

Failed operations MUST produce an observable error and MUST NOT leave the runtime in an undocumented partial state.

## 4. Bundles

### 4.1 Definition

A Bundle is a reusable, versioned collection of plugins and associated composition metadata.

Bundles provide a distribution and reuse mechanism. They do not introduce a separate runtime or Kernel.

### 4.2 Bundle Contents

A Bundle SHOULD contain:

- Bundle identifier and version.
- Plugin references and version constraints.
- Dependency metadata.
- Default configuration.
- Compatibility requirements.
- Optional initialization metadata.
- Documentation and distribution metadata.

A Bundle MAY reference other Bundles.

### 4.3 Bundle Rules

- Bundle identifiers MUST be unique.
- Bundle versions MUST follow a defined versioning policy.
- Bundle dependencies MUST be resolved recursively.
- Circular Bundle dependencies MUST be rejected.
- Bundles MUST NOT bypass plugin dependency validation.
- Bundle updates MUST preserve compatibility information.
- Bundle composition MUST be reproducible from its resolved plugin versions.

A Bundle MUST NOT directly modify Kernel internals.

## 5. Profiles

### 5.1 Definition

A Profile defines a complete runtime composition for a specific application, environment, or operational purpose.

A Profile combines:

- One or more Bundles.
- Additional plugin references.
- Plugin configuration.
- Runtime configuration.
- Governance policies.
- Environment-specific settings.

Profiles define how AILisp Harness is assembled and operated, not how its Kernel is implemented.

### 5.2 Profile Examples

Typical profiles MAY include:

| Profile | Purpose |
|---|---|
| Development | Local development, debugging, and experimentation |
| Agent Runtime | Core Agent execution and tool integration |
| Coding Agent | Code analysis, editing, and execution |
| Research Agent | Research, retrieval, and knowledge workflows |
| Production | Governed and monitored production execution |
| Minimal | Lightweight runtime with essential capabilities |

These profiles are illustrative. They MUST NOT become separate Kernel implementations.

### 5.3 Profile Configuration

A Profile MUST declare:

- Unique profile identifier.
- Profile version.
- Required Bundles and plugins.
- Plugin configuration.
- Runtime settings.
- Governance requirements.
- Environment compatibility.

Canonical Profile files use `:id` and `:version` plus:

- `:configuration` for runtime selection/safety keys;
- `:bundles` for selected built-in or registered Bundles;
- `:plugins` for plugin rows (`:id`, `:plugin`, `:config`, `:disabled`, `:replace`, optional `:service-binding`);
- optional `:extends`, `:patches`, and `:governance` (`:trusted-plugins`) control sections.

Flat composition fields and legacy profile keys are not part of the canonical schema; composition is expressed only through these sections, profiles, bundles, and service contracts.

Secrets and sensitive credentials MUST be supplied through secure configuration mechanisms rather than embedded in Profile definitions.

## 6. Composition Resolution

The Composition Manager MUST resolve a Profile into an executable runtime plan.

The resolution process MUST:

1. Load the Profile definition.
2. Resolve referenced Bundles.
3. Collect plugin declarations.
4. Resolve plugin dependencies and versions.
5. Detect conflicts and circular dependencies.
6. Merge configuration according to defined precedence rules.
7. Validate governance and compatibility requirements.
8. Produce a deterministic activation plan.

### 6.1 Configuration Precedence

Configuration MUST follow a predictable precedence model:

```text
Plugin Defaults
      |
Bundle Configuration
      |
Profile Configuration
      |
Environment Configuration
      |
Explicit Runtime Overrides
```

Higher-priority configuration MAY override lower-priority values unless a field is immutable or restricted by governance policy.

Secret values MUST NOT be exposed through ordinary configuration inspection.

### 6.2 Composition Lock

The resolved composition SHOULD produce a lock manifest containing:

- Profile and Bundle versions.
- Exact plugin versions.
- Resolved dependencies.
- Configuration fingerprints.
- Compatibility information.

The lock manifest enables reproducible deployments and runtime diagnostics.

## 7. Runtime Activation and Updates

The Composition Manager MUST coordinate with the Plugin Manager implemented by RFC-0008 using lifecycle semantics owned by RFC-0003. It is invoked by the bootstrap/application host inside a host-owned Runtime instance; composition resolution/activation is not a Runtime instance lifecycle owner and does not create Kernel lifecycle APIs.

### 7.1 Activation

A composition MUST be validated before plugin activation.

Plugins MUST be initialized and activated in dependency order.

The runtime MUST NOT expose a composition as fully active until all required plugins have been activated successfully.

### 7.2 Profile Switching

The runtime SHOULD support controlled Profile switching.

Profile switching MUST:

- Validate the target composition.
- Identify shared, added, and removed plugins.
- Respect active execution and resource ownership.
- Apply lifecycle operations in dependency-safe order.
- Preserve runtime consistency if switching fails.

A Profile switch MUST NOT silently terminate unrelated active executions.

### 7.3 Updates

Plugin, Bundle, and Profile updates MUST be version-aware.

Updates SHOULD support:

- Compatibility validation.
- Change inspection.
- Controlled activation.
- Failure reporting.
- Rollback to a previously valid composition.

Rollback restores a known composition where possible; it does not automatically reverse external side effects.

## 8. Security and Governance

Composition and Profile activation MUST respect governance policies.

The system MUST support controls for:

- Plugin allowlists and denylists.
- Approved plugin versions.
- Required security capabilities.
- Environment-specific restrictions.
- Plugin configuration permissions.
- Runtime activation approval.

Untrusted Bundles MUST NOT be activated without appropriate validation and authorization.

Profiles MUST NOT grant capabilities beyond those permitted by the active governance policies.

## 9. Common Lisp API Requirements

The implementation SHOULD expose stable interfaces with the following conceptual APIs:

```lisp
(define-bundle ...)
(define-profile ...)

(register-bundle ...)
(register-profile ...)

(resolve-composition ...)
(validate-composition ...)
(activate-composition ...)
(deactivate-composition ...)

(switch-profile ...)
```

These names define conceptual interfaces, not mandatory function signatures.

The implementation SHOULD support declarative definitions through Common Lisp macros while keeping composition resolution separate from runtime activation.

## 10. Acceptance Criteria

The implementation is compliant when:

1. Multiple plugins can be assembled into a validated composition.
2. Bundles can package reusable plugin combinations.
3. Profiles can define complete runtime configurations.
4. Dependency conflicts and cycles are detected.
5. Configuration precedence is deterministic.
6. Resolved compositions can produce lock manifests.
7. Profiles share the same Kernel implementation.
8. Runtime activation respects plugin lifecycle contracts.
9. Profile switching preserves runtime consistency.
10. Governance policies control plugin composition and activation.

## 11. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0002 | Defines the Minimal Kernel and Runtime architecture |
| RFC-0003 | Defines Plugin Lifecycle, Context, Scope, and Effects |
| RFC-0004 | Defines Service Registry and Event System |
| RFC-0000 | Defines engineering and project conventions |
| RFC-0014 | Defines Lisp-native declarative DSL |
| RFC-0022 | Defines Skills, Tools, and Capability Discovery |
| RFC-0023 | Defines Identity, Authorization, and Trust Management |
| RFC-0024 | Defines Governance and Policy Lifecycle |

This RFC defines composition and configuration contracts. Plugin packaging formats, repositories, distribution protocols, and marketplace operations SHOULD be specified separately.

## 12. Final Principles

AILisp Harness MUST preserve the following architectural model:

- Plugins provide independent capabilities.
- Bundles package reusable plugin combinations.
- Profiles define complete runtime compositions.
- Composition resolution validates dependencies and configuration.
- Runtime activation is managed by the Plugin Lifecycle.
- All Profiles share one stable Kernel implementation.

**Plugins define capabilities. Bundles organize capabilities. Profiles assemble capabilities into complete runtime environments.**
