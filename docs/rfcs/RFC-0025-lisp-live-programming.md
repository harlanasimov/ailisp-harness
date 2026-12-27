# RFC-0025: Lisp Image, Live Programming and Runtime Introspection

| Field | Value |
| --- | --- |
| RFC | 0025 |
| Title | Lisp Image, Live Programming and Runtime Introspection |
| Status | Proposed |
| Implementation | Baseline |
| Category | Lisp Image / Live Programming / Introspection |
| Version | 1.0.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0007, RFC-0014, RFC-0023, RFC-0024 |
| Related RFCs | RFC-0000, RFC-0016 |

---

## 1. Abstract

This RFC defines the Lisp Image, Live Programming, and Runtime Introspection architecture of AILisp Harness.

It establishes how the runtime supports persistent Lisp environments, dynamic code development, runtime inspection, controlled redefinition, and image-based recovery.

Kernel code and definitions are immutable in a running Image. Live
Programming applies to plugin implementations, Agent/Workflow/Tool
Definitions, configuration, and data; Kernel evolution is performed only by
offline source changes, versioned builds, and switching to a new validated
Image/process.

RFC-0025 is the sole normative owner of Lisp Image lifecycle, Live Programming, Definition change protocols, and Runtime Introspection contracts. RFC-0016 is the companion development-environment/REPL integration specification and MUST NOT redefine these lifecycles.

The objective is to make Common Lisp a first-class programming and operational environment for AILisp Harness, rather than merely an implementation language.

## 2. Design Principles

The implementation MUST follow these principles:

1. **Live Runtime:** Support controlled modification of running Lisp environments.
2. **Image Persistence:** Support saving and restoring runtime images where the implementation permits.
3. **Runtime Introspection:** Expose structured inspection of runtime components and their relationships.
4. **Controlled Modification:** Dynamic code changes MUST pass through lifecycle and governance controls.
5. **Reproducibility:** Runtime changes SHOULD be traceable and reproducible.
6. **Implementation Independence:** Core interfaces MUST NOT depend directly on SBCL-specific APIs.
7. **State Awareness:** Image persistence MUST distinguish Lisp runtime state from external system state.
8. **Operational Safety:** Runtime modification and image restoration MUST preserve system integrity.

## 3. Lisp Image Architecture

### 3.1 Definition

A Lisp Image is a persistent representation of a Lisp runtime environment, including applicable compiled code, symbols, packages, and runtime data.

AILisp Harness SHOULD support image-based startup, persistence, and recovery.

### 3.2 Image Responsibilities

The Image Manager SHOULD provide:

- Image creation and saving.
- Image metadata and version tracking.
- Image restoration.
- Compatibility validation.
- Image integrity verification.
- Startup configuration.
- Recovery from known valid images.

### 3.3 Image Metadata

Every managed image SHOULD record:

- Image identifier.
- AILisp Harness version.
- Lisp implementation and version.
- Kernel and plugin versions.
- Loaded system information.
- Configuration fingerprint.
- Creation timestamp.
- Image format version.
- Integrity information.

### 3.4 Image Lifecycle

```text
Running Runtime
      |
Prepare Snapshot
      |
Validate State
      |
Save Image
      |
Verify Image
      |
Available Image
      |
Restore
      |
Validated Runtime
```

Image creation and restoration MUST report failures explicitly.

### 3.5 Image Portability

The image format MAY be implementation-specific.

The architecture MUST distinguish between:

- Native executable images.
- Portable source and system definitions.
- Runtime configuration.
- Persistent application data.

An image created by one Lisp implementation MUST NOT be assumed to be restorable by another.

## 4. Live Programming

### 4.1 Definition

Live Programming enables developers and authorized runtime operators to inspect, modify, compile, load, and redefine Lisp code without requiring a complete application restart.

It is a core programming capability of AILisp Harness.

### 4.2 Required Capabilities

The runtime SHOULD support:

- Interactive REPL access.
- Runtime compilation and loading.
- Function and macro redefinition for plugin/Definition-level code (Kernel definitions excluded).
- Package and symbol inspection.
- Controlled plugin reload.
- Runtime configuration updates.
- Definition version tracking.
- Change validation and rollback.

### 4.3 Modification Boundaries

Runtime modification MUST respect the following boundaries:

- Kernel code and definitions are immutable in a running Image; no live
  programming operation may redefine, patch, or hot-reload Kernel code or
  definitions.
- Kernel evolution MUST be performed through offline source changes, versioned
  builds, and controlled switching to a new validated Image/process; it is not
  a live-programming operation.
- Plugin modifications MUST follow plugin lifecycle rules.
- Active execution changes MUST define their impact on existing Runs.
- Shared service replacement MUST respect active consumers.
- Configuration changes MUST pass applicable validation.
- Untrusted code MUST NOT execute with unrestricted runtime privileges.

A code update MUST NOT silently bypass plugin registration, resource ownership, or governance controls. A runtime change API MUST reject any attempt to target Kernel definitions or packages.

### 4.4 Definition Management

AILisp Harness SHOULD maintain a Definition Registry for managed runtime definitions.

It SHOULD track:

- Definition identity.
- Package and symbol.
- Definition type.
- Owning plugin.
- Source or source reference.
- Version.
- Modification timestamp.
- Modification origin.

The registry SHOULD support change inspection and controlled redefinition.

## 5. Runtime Introspection

### 5.1 Definition

Runtime Introspection provides structured access to the internal state and metadata of AILisp Harness.

It enables developers, administrators, and authorized Agents to understand runtime composition and execution behavior.

### 5.2 Introspection Capabilities

The runtime SHOULD support inspection of:

| Area | Inspection Capabilities |
|---|---|
| Kernel | Components, configuration, and runtime status |
| Plugins | Identity, dependencies, lifecycle, and failures |
| Services | Registrations, availability, and ownership |
| Events | Event types, subscriptions, and dispatch status |
| Fibers | Execution state and supervision relationships |
| Scopes | Resource ownership and lifecycle |
| Effects | Registered handlers and execution records |
| Agents | Definitions and runtime configuration |
| Runs | Execution state, steps, and outcomes |
| Images | Version, compatibility, and integrity |

### 5.3 Introspection Interfaces

Introspection MUST use structured APIs rather than requiring direct access to internal implementation details.

The runtime SHOULD provide:

- Metadata queries.
- Definition inspection.
- Dependency graph inspection.
- Lifecycle state inspection.
- Execution tracing.
- Resource ownership inspection.
- Runtime health information.

Sensitive data MUST be filtered according to authorization policies.

## 6. Dynamic Compilation and Code Loading

The runtime SHOULD provide controlled interfaces for dynamic code compilation and loading.

The implementation MUST distinguish:

- Source evaluation.
- Compilation.
- Code loading.
- Definition registration.
- Runtime activation.

Code compilation MUST NOT automatically imply permission to execute the resulting code.

Dynamic code loading MUST identify its source, ownership, and applicable permissions.

Plugin code MUST follow plugin lifecycle and compatibility requirements. Kernel code is not dynamically changed in a running Image; Kernel changes follow the offline versioned build/Image compatibility process above.

## 7. Runtime Change Management

All managed runtime modifications SHOULD follow a controlled change lifecycle:

```text
Proposed
   |
Authorized
   |
Validated
   |
Prepared
   |
Applied
   |
Verified
   |
Committed
```

A modification MAY enter `Rejected` or `Failed` at any stage.

The runtime SHOULD support:

- Change previews.
- Dependency impact analysis.
- Validation before application.
- Change history.
- Controlled rollback.
- Audit records.

Rollback MUST restore definitions and runtime registrations where possible.

It MUST NOT imply automatic reversal of external side effects.

The runtime change lifecycle applies only to plugin, Definition, configuration,
and data changes. Kernel changes are rejected as runtime changes and MUST follow
the versioned offline Image build and deployment process.

## 8. Image Consistency and Recovery

Image persistence MUST account for resources that cannot safely be serialized.

Examples include:

- Open network connections.
- Active file handles.
- External processes.
- Running threads and execution state.
- External database transactions.
- Remote service sessions.

The Image Manager MUST NOT assume these resources can be restored merely by saving a Lisp Image.

Before snapshot creation, the runtime SHOULD coordinate with Plugin Scopes and lifecycle hooks to prepare or release incompatible resources.

Restoration MUST reinitialize external resources through their owning plugins.

The runtime SHOULD support recovery from a known valid image followed by controlled plugin and service initialization.

## 9. Security and Governance

Live Programming and Runtime Introspection MUST integrate with RFC-0023 and RFC-0024.

The implementation MUST support policies controlling:

- REPL access.
- Source evaluation and compilation.
- Dynamic loading.
- Function and macro redefinition.
- Package and symbol modification.
- Plugin reload.
- Image creation and restoration.
- Runtime inspection.
- Attempted runtime Kernel modification (which MUST fail closed; Kernel changes
  are handled by offline build/Image deployment).

Every privileged modification MUST have an identifiable execution principal and auditable origin.

AILisp Harness MUST NOT treat Common Lisp package separation, symbol visibility, or lexical scope as security boundaries.

Untrusted code execution MUST use operating-system-level isolation or an equivalent external security boundary.

## 10. Common Lisp API Requirements

The implementation SHOULD expose stable interfaces with the following conceptual APIs:

```lisp
(save-runtime-image ...)
(restore-runtime-image ...)
(list-runtime-images ...)
(inspect-runtime ...)

(inspect-plugin ...)
(inspect-service ...)
(inspect-run ...)
(inspect-definition ...)

(compile-runtime-code ...)
(load-runtime-code ...)
(redefine-runtime-definition ...)

(validate-runtime-change ...)
(apply-runtime-change ...)
(rollback-runtime-change ...)
```

These names define conceptual interfaces, not mandatory function signatures.
`redefine-runtime-definition` and related change APIs MUST reject Kernel
definitions/packages; Kernel changes are not exposed as runtime mutation APIs.

Implementation-specific image operations MUST remain behind an Image Manager abstraction.

## 11. Acceptance Criteria

The implementation is compliant when:

1. Runtime images can be created and restored through managed interfaces.
2. Images contain sufficient metadata for compatibility validation.
3. Live code modification is supported through controlled interfaces for non-Kernel plugin/Definition/configuration/data targets.
4. Runtime definitions can be inspected and tracked.
5. Plugin modifications respect plugin lifecycle contracts.
6. Runtime introspection exposes structured component and execution metadata.
7. Privileged operations are subject to authorization and auditing.
8. Image recovery accounts for external resource limitations.
9. Runtime changes support validation and failure reporting.
10. Core image and introspection interfaces remain independent of a specific Lisp implementation.
11. Kernel code and definitions are immutable at runtime: attempts to redefine or patch them are rejected, and Kernel evolution requires a versioned offline Image build and process/Image switch with compatibility validation.
12. RFC-0016 development environment/REPL workflows consume these Image/Live Programming/Introspection contracts without defining a second Image Manager, image lifecycle, or live-update lifecycle.

## 12. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0000 | Defines Common Lisp engineering standards |
| RFC-0014 | Defines Lisp-native DSL and runtime declarations |
| RFC-0023 | Defines Identity, Authorization, and Trust Management |
| RFC-0024 | Defines Governance and Policy Lifecycle |
| RFC-0002 | Defines the Minimal Kernel and Runtime Architecture |
| RFC-0003 | Defines Plugin Lifecycle, Context, Scope, and Effects |
| RFC-0005 | Defines Plugin Composition, Profiles, and Bundles |
| RFC-0007 | Defines Agent Execution Runtime and Run Lifecycle |
| RFC-0016 | Defines Development Environment and REPL integration over this RFC's image/live-programming contracts |

This RFC is the sole normative specification of image, live-programming, and runtime-introspection contracts. RFC-0016 defines development environment, REPL, mode, and session workflows that consume these contracts and MUST NOT define a parallel image or live-programming lifecycle. Agent self-modification, autonomous code evolution, and advanced recovery strategies SHOULD be specified separately.

## 13. Final Principles

AILisp Harness MUST preserve the following capabilities:

- Lisp Images provide persistent runtime environments.
- Live Programming enables controlled runtime evolution.
- Runtime Introspection makes system state inspectable.
- Dynamic compilation and loading remain governed operations.
- Image recovery respects external resource boundaries.
- Runtime modifications remain traceable and recoverable.
- Kernel code and definitions remain immutable within a running Image; Kernel evolution is an offline, versioned deployment operation.

**AILisp Harness treats the Lisp runtime as a living, inspectable, and programmable environment, while preserving an immutable, versioned Kernel contract.**
