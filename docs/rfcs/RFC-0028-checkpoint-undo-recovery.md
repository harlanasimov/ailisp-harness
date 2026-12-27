# RFC-0028: Execution Checkpoint, Undo and Recovery

- **Project:** AILisp Harness
- **Status:** Proposed
- **Category:** Runtime Execution and Reliability
- **Version:** 1.0
- **Depends On:** RFC-0002, RFC-0003, RFC-0007, RFC-0009, RFC-0010, RFC-0015, RFC-0023, RFC-0024, RFC-0025, RFC-0026, RFC-0027

## 1. Abstract

This RFC defines the execution checkpoint, undo, and recovery architecture for AILisp Harness.

It establishes how the runtime captures execution state, restores previous execution points, reverses eligible operations, and recovers interrupted or failed executions.

The architecture supports:

- Run and Task checkpoints.
- Execution state snapshots.
- Explicit undo operations.
- Recovery after failures or interruptions.
- Controlled resumption of suspended executions.
- Coordination between runtime state and external resources.

**A checkpoint captures recoverable execution state; undo reverses eligible operations; recovery restores execution to a valid operational state.**

These are distinct capabilities and MUST NOT be treated as interchangeable.

## 2. Design Principles

1. **Explicit State Capture:** Checkpoints MUST define exactly which execution state they preserve.
2. **Consistent Snapshots:** Captured state MUST represent a valid execution boundary.
3. **Deterministic Recovery:** Recovery MUST identify the checkpoint and execution state being restored.
4. **Explicit Undo:** Operations MUST declare whether and how they can be reversed.
5. **External State Awareness:** Runtime restoration MUST NOT imply automatic rollback of external side effects.
6. **Provenance Preservation:** Checkpoints and recovery operations MUST remain traceable.
7. **Bounded Retention:** Checkpoint storage and retention MUST follow configurable policies.
8. **Governed Restoration:** Restore, undo, and recovery operations MUST pass applicable authorization policies.

## 3. Core Domain Model

| Entity | Responsibility |
|---|---|
| Checkpoint | A recoverable representation of execution state. |
| Execution Snapshot | Captured runtime state associated with a checkpoint. |
| Undo Record | Describes an operation and its reversal strategy. |
| Recovery Plan | Defines procedures for restoring execution. |
| Recovery Operation | Represents an individual restoration or compensation action. |
| Execution Journal | Records execution transitions and relevant operations. |
| Recovery Point | Identifies a valid point from which execution can resume. |

A Checkpoint MUST identify:

- Unique checkpoint ID.
- Associated Run, Task, or other execution owner.
- Execution position or logical sequence.
- Creation timestamp.
- Snapshot format and version.
- Captured state references.
- External resource references.
- Integrity metadata.
- Recovery compatibility information.

## 4. Checkpoint Architecture

Checkpointing SHOULD be implemented through a Checkpoint Manager plugin.

Its responsibilities include:

- Creating and managing checkpoints.
- Coordinating execution-state capture.
- Persisting checkpoint metadata and payloads.
- Verifying checkpoint integrity.
- Resolving compatible recovery points.
- Enforcing retention policies.

The Kernel provides lifecycle, Context, Scope, and resource-management mechanisms but MUST NOT implement application-specific checkpoint persistence.

The architecture SHOULD support:

- Manual checkpoints.
- Automatic checkpoints.
- Periodic checkpoints.
- Pre-operation checkpoints.
- Failure-triggered checkpoints.
- Task-boundary checkpoints.

Checkpoint creation MUST occur at a defined execution boundary or use an explicitly supported consistent-snapshot mechanism.

## 5. Checkpoint Scope

A checkpoint MAY capture the following state:

| State Category | Examples |
|---|---|
| Execution State | Run status, execution position, pending operations. |
| Agent State | Agent configuration and relevant working state. |
| Context State | Variables, execution context, and references. |
| Task State | Progress, dependencies, and completion status. |
| Workspace State | Relevant files, versions, and resource references. |
| Inference State | Inference nodes, results, and recursive execution progress. |
| Lisp Runtime State | Selected definitions or compatible Image references. |
| Resource State | Managed resource identifiers and recovery metadata. |

Checkpoint implementations MUST distinguish between:

- Captured state.
- Referenced external state.
- Reconstructible state.
- Non-recoverable state.

A checkpoint MUST NOT claim complete recoverability when required state is missing or unavailable.

## 6. Undo Model

Undo reverses a previously executed operation when a valid reversal strategy exists.

Each reversible operation SHOULD declare:

- Original operation identity.
- Execution result.
- Reversal strategy.
- Required permissions.
- Preconditions.
- Reversal dependencies.
- Compensation limitations.

The runtime SHOULD support three operation categories:

| Category | Behavior |
|---|---|
| Reversible | Can be directly reversed. |
| Compensatable | Requires a new operation to compensate for the original effect. |
| Irreversible | Cannot be reliably reversed or compensated. |

Undo MUST be explicit and auditable.

For dependent operations, undo SHOULD follow reverse dependency order.

If an operation cannot be reversed, the runtime MUST report the limitation rather than silently claiming successful undo.

## 7. Execution Journal

The Execution Journal records state transitions and operations relevant to recovery.

It SHOULD record:

- Run and Task lifecycle transitions.
- Checkpoint creation and restoration.
- Tool and Effect execution references.
- External operation identifiers.
- Undo and compensation records.
- Errors, cancellation, and timeout events.
- Recovery decisions and outcomes.

The journal MUST preserve sufficient ordering and provenance information to reconstruct the execution history.

The journal is not necessarily a complete event-sourcing system. Durable execution history and replay capabilities MAY be provided by dedicated plugins.

## 8. Recovery Model

Recovery restores execution to a valid state using a compatible checkpoint and, where necessary, additional reconstruction or compensation operations.

The Recovery Manager SHOULD support:

### 8.1 Runtime Recovery

Restore selected execution state, Lisp definitions, or a compatible runtime Image.

### 8.2 Run Recovery

Resume an interrupted Run from a compatible Recovery Point.

### 8.3 Task Recovery

Restore Task progress and continue unfinished work through a new or resumed Run.

### 8.4 Workspace Recovery

Restore files and workspace resources to a known version using the owning storage or workspace provider.

### 8.5 External Resource Recovery

Coordinate restoration or compensation through the plugins that own external resources.

Recovery MUST validate checkpoint compatibility, integrity, permissions, and resource availability before proceeding.

## 9. Recovery Lifecycle

A Recovery Operation MUST follow an explicit lifecycle:

`Requested → Analyzed → Authorized → Prepared → Restoring → Verifying → Recovered`

Additional outcomes:

- Rejected
- Failed
- Cancelled
- Partially Recovered
- Recovery Required

Requirements:

- Recovery MUST identify its target execution and checkpoint.
- Required external resources MUST be checked before restoration.
- Restoration failures MUST be recorded.
- Partial recovery MUST be distinguishable from complete recovery.
- Execution MUST NOT resume until required consistency checks pass.
- Recovery MUST NOT silently overwrite newer state without an explicit policy.

## 10. Execution Resumption

Resuming an execution requires more than restoring its previous in-memory state.

The runtime MUST verify:

- The Run or Task is eligible for resumption.
- The checkpoint is compatible with current runtime and plugin versions.
- Required Workspace and Artifact versions are available.
- Pending operations have known execution outcomes.
- External resources can be re-established.
- Applicable policies and permissions remain valid.

An operation with an unknown outcome MUST NOT be blindly repeated when doing so could duplicate external side effects.

The runtime SHOULD support idempotency keys and operation-status reconciliation where available.

If safe continuation is impossible, the runtime SHOULD create a new Run using recovered Task and Artifact state rather than pretending the original execution can continue.

## 11. Storage and Retention

Checkpoint storage MUST be independent of the Kernel.

The storage implementation SHOULD support:

- Persistent checkpoint metadata.
- Snapshot integrity verification.
- Incremental or differential snapshots.
- Content-addressed storage.
- Retention and expiration policies.
- Version compatibility checks.
- Access control and encryption.

Checkpoint payloads MAY reuse Artifact storage mechanisms defined in RFC-0010.

Runtime Image snapshots MUST follow RFC-0025.

## 12. Security and Governance

Checkpoint, undo, and recovery operations MUST integrate with RFC-0023 and RFC-0024.

The runtime MUST enforce:

1. Authorization before checkpoint inspection or restoration.
2. Resource-level access control.
3. Approval policies for high-impact undo and recovery operations.
4. Protection against unauthorized checkpoint modification.
5. Integrity verification before restoration.
6. Audit records for all recovery operations.
7. Secret-handling policies for captured runtime state.
8. Isolation between tenants and execution identities.

Restoring an older checkpoint MUST NOT automatically restore outdated permissions or bypass current governance policies.

## 13. Common Lisp API Requirements

AILisp Harness SHOULD expose a Lisp-native API for checkpointing and recovery.

Conceptual interfaces:

```lisp
(create-checkpoint ...)
(get-checkpoint ...)
(list-checkpoints ...)
(verify-checkpoint ...)
(restore-checkpoint ...)
(delete-checkpoint ...)

(register-undo-handler ...)
(create-undo-record ...)
(undo-operation ...)
(compensate-operation ...)

(create-recovery-plan ...)
(analyze-recovery ...)
(prepare-recovery ...)
(execute-recovery ...)
(resume-run ...)
(recovery-status ...)
```

These interfaces describe architectural capabilities, not mandatory function signatures.

## 14. Acceptance Criteria

An implementation conforms to this RFC when:

1. Executions can create identifiable, persistent checkpoints.
2. Checkpoints explicitly declare their captured and external state.
3. Checkpoint integrity and compatibility can be verified.
4. Operations distinguish reversible, compensatable, and irreversible behavior.
5. Undo follows declared dependencies and reversal strategies.
6. Interrupted executions can recover from compatible checkpoints.
7. External operations are reconciled before potentially unsafe repetition.
8. Partial recovery is explicitly reported.
9. Current authorization policies remain effective after restoration.
10. Recovery operations are observable and auditable.

## 15. Relationship to Other RFCs

- **RFC-0002:** Defines the Minimal Kernel and Runtime Architecture.
- **RFC-0003:** Defines Plugin Lifecycle, Context, Scope, and Effects.
- **RFC-0007:** Defines Agent Execution Runtime and Run Lifecycle.
- **RFC-0010:** Defines Session, Workspace, Task, and Artifact.
- **RFC-0025:** Defines Lisp Image, Live Programming, and Runtime Introspection.
- **RFC-0026:** Defines Self-Modification, Code Validation, and Recovery.
- **RFC-0027:** Defines RLM and Recursive Inference Runtime.

This RFC complements RFC-0026:

- RFC-0026 governs recovery from code and runtime modifications.
- RFC-0028 governs recovery from execution state changes and operational side effects.

RFC-0025 provides runtime Image capabilities, while this RFC defines when and how those capabilities participate in execution recovery.

## 16. Final Principles

AILisp Harness MUST distinguish checkpointing, undo, and recovery as separate runtime capabilities.

Checkpoints preserve recoverable state. Undo reverses eligible operations. Recovery restores a valid execution state and coordinates external resources.

**Every recoverable execution must have a known recovery point, an explicit recovery strategy, and a verifiable recovery outcome.**
