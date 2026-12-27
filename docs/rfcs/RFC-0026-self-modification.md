# RFC-0026: Self-Modification, Code Validation and Recovery

| Field | Value |
| --- | --- |
| RFC | 0026 |
| Title | Self-Modification, Code Validation and Recovery |
| Status | Proposed |
| Implementation | Planned |
| Category | Lisp Runtime / Governance |
| Version | 1.0.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0007, RFC-0008, RFC-0012, RFC-0014, RFC-0015, RFC-0023, RFC-0024, RFC-0025 |
| Related RFCs | RFC-0016, RFC-0019, RFC-0028, RFC-0030 |
| Project | AILisp Harness |

---

## 1. Abstract

This RFC defines the architecture for controlled self-modification in AILisp Harness.

It establishes how the runtime can propose, generate, validate, apply, monitor, and recover code changes to its own environment.

Self-modification includes:

- Creating or modifying plugin-level Lisp functions, macros, classes, and definitions.
- Modifying plugin implementations and configurations.
- Updating Agent, Workflow, and Tool definitions and execution logic.
- Creating or modifying runtime components above the Kernel.
- Kernel code and Kernel definitions are excluded from runtime self-modification; Kernel evolution is handled through offline versioned builds and new Images/processes (RFC-0025).

The objective is to support a continuously evolving Lisp environment without sacrificing runtime integrity, security, or operational stability.

**Self-modification is a governed runtime capability, not unrestricted code execution.**

## 2. Design Principles

1. **Explicit Change Management:** Every managed modification must be represented as a traceable Change.
2. **Validation Before Execution:** Changes must pass applicable validation gates before activation.
3. **Least Privilege:** A modification may only affect resources and capabilities authorized for its execution identity.
4. **Isolation by Default:** Untrusted or experimental code must not execute inside the trusted runtime without appropriate isolation.
5. **Recoverability:** Every production modification must have a defined recovery strategy.
6. **Incremental Deployment:** Changes should be applied in bounded scopes rather than modifying the entire runtime at once.
7. **Auditable Evolution:** Every change must retain its origin, authorization, validation results, and execution history.
8. **Kernel Immutability:** Kernel code and Kernel definitions are immutable in a running Image. Runtime self-modification MUST NOT target Kernel definitions/packages; Kernel evolution requires offline source change, versioned build, new Image/process switch, and compatibility validation with release-level controls.

## 3. Core Domain Model

The architecture defines the following entities:

| Entity | Responsibility |
|---|---|
| Change | Represents a proposed runtime modification. |
| ChangeSet | Groups related changes into one managed operation. |
| Validation | Records validation procedures and results. |
| Approval | Records authorization and human approval decisions. |
| Deployment | Represents the application of an approved change. |
| Recovery Plan | Defines how to restore a known-good state. |
| Change Record | Maintains the complete modification history. |

A Change MUST identify:

- Unique ID and description.
- Target component and affected definitions.
- Source code or configuration changes.
- Originating Agent, Plugin, or human identity.
- Required capabilities and permissions.
- Dependencies and expected effects.
- Validation requirements.
- Recovery strategy.

A ChangeSet MAY contain multiple Changes but MUST define their dependencies and application boundaries.

No Change or ChangeSet MAY target Kernel code, Kernel packages, or Kernel definitions as a runtime modification target. Attempts to do so MUST be rejected by the change API and by any underlying definition-loading safeguards.

## 4. Self-Modification Architecture

Self-modification is implemented above the Kernel through cooperating plugins.

| Component | Responsibility |
|---|---|
| Change Manager | Creates and manages Changes and ChangeSets. |
| Code Generator | Produces candidate code modifications. |
| Code Validator | Performs static, structural, and behavioral validation. |
| Change Policy Engine | Evaluates permissions, risk, and approval requirements. |
| Deployment Manager | Applies approved changes. |
| Change Recovery Manager | Restores previous definitions or known-good runtime states for managed changes; distinct from RFC-0028 execution Recovery Manager. |
| Audit Manager | Records modification history and decisions. |

These components MAY be implemented as independent plugins or composed into larger runtime services.

The Kernel provides execution, lifecycle, context, scope, and effect mechanisms. It MUST NOT implement application-specific self-modification logic.

Self-modification is restricted to plugins, Agent/Workflow/Tool Definitions, configuration, and data above the Kernel. Kernel code and definitions are fixed build artifacts for the lifetime of an Image/process; Kernel evolution requires an offline source build and controlled Image/process replacement with compatibility validation. Capability/runtime layers MUST NOT expose or invoke Kernel mutation APIs.

## 5. Change Lifecycle

Every managed Change MUST follow an explicit lifecycle:

`Proposed → Analyzed → Authorized → Validated → Prepared → Applied → Verified → Committed`

Additional terminal or recovery states:

- Rejected
- Failed
- Cancelled
- Rolled Back
- Recovery Required

Lifecycle requirements:

- **Proposed:** A modification is submitted with its intended outcome.
- **Analyzed:** Dependencies, affected components, risk, and required permissions are identified.
- **Authorized:** Applicable policies and approval requirements are satisfied.
- **Validated:** Required validation checks have passed.
- **Prepared:** The target environment and recovery strategy are ready.
- **Applied:** The modification is activated within its authorized scope.
- **Verified:** Runtime behavior and post-deployment conditions are checked.
- **Committed:** The change is accepted as the new known-good state.

A failed or rejected Change MUST NOT be treated as successfully committed.

## 6. Code Validation

Validation MUST be performed before production activation.

The validation pipeline SHOULD support:

| Validation Stage | Purpose |
|---|---|
| Syntax Validation | Verify valid Common Lisp syntax. |
| Compilation | Detect compilation errors and warnings. |
| Structural Validation | Check packages, symbols, definitions, and dependencies. |
| Contract Validation | Verify required interfaces and compatibility. |
| Static Analysis | Detect suspicious patterns and unsafe operations. |
| Unit Testing | Verify individual definitions and components. |
| Integration Testing | Verify interactions with dependent services and plugins. |
| Security Validation | Check permissions, capabilities, and policy compliance. |
| Runtime Testing | Evaluate behavior in an isolated execution environment. |
| Regression Testing | Detect unintended changes to existing behavior. |

Validation requirements MUST be configurable according to change risk.

Passing validation does not automatically authorize deployment. Authorization and validation are separate decisions.

## 7. Risk Classification and Approval

Changes MUST be classified according to their potential impact.

| Risk Level | Examples | Required Controls |
|---|---|---|
| Low | Local function changes, isolated configuration updates | Automated validation and policy authorization |
| Medium | Plugin behavior changes, Agent logic updates | Full validation and controlled deployment |
| High | Shared runtime services, permission changes, execution infrastructure | Explicit approval and staged deployment |
| Critical | Security boundaries, governance mechanisms, shared runtime infrastructure | Human approval, isolated testing, and recovery readiness |

Kernel code and definitions are not a runtime Change risk class: they are changed only through the offline versioned build/Image deployment process (RFC-0025).

The Change Policy Engine MUST support:

- Identity and authorization checks.
- Capability restrictions.
- Risk-based approval requirements.
- Environment-specific policies.
- Separation of code generation and deployment authority.
- Human approval and rejection.
- Audit records for all decisions.

An Agent that generates a modification MUST NOT automatically gain authority to approve or deploy that modification.

## 8. Controlled Application and Deployment

Changes MUST be applied through the Deployment Manager rather than arbitrary direct mutation of production state.

The deployment process SHOULD support:

- Isolated staging environments.
- Definition-level replacement.
- Plugin-level deployment.
- Dependency-aware activation.
- Limited-scope rollout.
- Runtime health checks.
- Deployment cancellation.
- Recovery on verification failure.

Changes MUST declare their application scope. Kernel code/definitions MUST NOT be accepted as an application/deployment target; Kernel changes use the versioned Image build and process/Image replacement path.

The Deployment Manager SHOULD minimize the period during which dependent components observe inconsistent definitions.

For multi-component changes, dependency ordering and activation boundaries MUST be explicit.

## 9. Recovery and Rollback

Recovery MUST be designed before a production Change is applied.

The Change Recovery Manager SHOULD support three complementary strategies (execution recovery semantics belong to RFC-0028):

### 9.1 Definition Recovery

Restore previous versions of affected plugin/Definition-level functions, macros, classes, packages, or configurations. Kernel recovery is performed only by restoring/starting a compatible known-good Image per RFC-0025, not by runtime definition rollback.

### 9.2 Plugin Recovery

Deactivate the affected plugin and restore a previously validated plugin version or composition.

### 9.3 Image Recovery

Restore a compatible runtime image or restart from a known-good image according to RFC-0025.

Recovery requirements:

- Preserve the last known-good state.
- Track the exact definitions and components affected.
- Record recovery attempts and outcomes.
- Prevent repeated deployment of a failed Change.
- Verify runtime health after recovery.
- Require explicit authorization for recovery operations where appropriate.

**Rollback is not equivalent to undoing all side effects.**

Database writes, network requests, external API calls, spawned processes, and other external operations cannot generally be reversed by restoring Lisp definitions or an Image.

External recovery MUST be handled through the owning plugins and their compensating operations.

If recovery cannot establish a known-good state, the runtime MUST enter a controlled degraded or recovery-required state rather than silently continuing.

## 10. Security and Governance

Self-modification MUST integrate with RFC-0023 and RFC-0024.

The following operations MUST be governed:

- Runtime code generation and evaluation.
- Compilation and loading.
- Function, macro, class, and package modification.
- Plugin installation, replacement, and removal.
- Service and event registration changes.
- Agent execution logic modification.
- Permission and policy modification.
- Runtime image creation and restoration.
- Runtime Kernel modification attempts (which MUST fail closed; Kernel changes are handled by offline versioned build/Image deployment).

Additional security requirements:

1. Package and symbol separation MUST NOT be treated as a security boundary.
2. Untrusted code MUST execute within appropriate OS-level isolation.
3. Dynamic evaluation MUST NOT bypass authorization or execution policies.
4. Code generation and code execution MUST be separate operations.
5. Production credentials and secrets MUST NOT be exposed to untrusted validation environments.
6. Changes to governance mechanisms MUST require stronger authorization than ordinary application changes.
7. Every modification MUST retain sufficient provenance for auditing.

## 11. Common Lisp API Requirements

AILisp Harness SHOULD expose a Lisp-native API for managed self-modification.

Conceptual interfaces:

```lisp
(propose-change ...)
(create-change-set ...)
(analyze-change ...)
(authorize-change ...)
(validate-change ...)
(prepare-change ...)
(apply-change ...)
(verify-change ...)
(commit-change ...)
(reject-change ...)
(rollback-change ...)
(recover-runtime ...)
(get-change ...)
(list-changes ...)
(change-status ...)
```

These interfaces describe architectural capabilities, not mandatory function signatures.

Direct operations such as `eval`, `compile`, `load`, and definition replacement remain available where appropriate, but MUST be subject to the applicable runtime security and governance policies. They MUST reject attempts to redefine Kernel code/packages or expose Kernel mutation APIs in capability/runtime layers.

## 12. Observability and Audit

The runtime MUST maintain an auditable record of managed modifications.

Each record SHOULD include:

- Change and ChangeSet identifiers.
- Source and target versions.
- Originating identity.
- Authorization and approval decisions.
- Validation results.
- Deployment scope and timestamps.
- Runtime verification results.
- Recovery actions and outcomes.

The system SHOULD expose structured events for change lifecycle transitions, validation failures, deployment failures, and recovery operations.

Audit records SHOULD be protected against unauthorized modification.

## 13. Acceptance Criteria

An implementation conforms to this RFC when:

1. Runtime modifications can be represented as explicit Changes.
2. Changes follow a defined lifecycle.
3. Code validation is independent of deployment authorization.
4. Risk-based policies control modification and deployment.
5. Production changes have identifiable recovery strategies.
6. Failed deployments can trigger controlled recovery.
7. External side effects are not incorrectly represented as automatically reversible.
8. All managed modifications have auditable provenance.
9. Kernel code and definitions are immutable at runtime; Kernel modification attempts are rejected, and Kernel evolution requires a versioned offline Image build and process/Image switch with compatibility validation.
10. Self-modification cannot bypass runtime security and governance controls.

## 14. Relationship to Other RFCs

- **RFC-0002:** Defines the Minimal Kernel and Runtime Architecture.
- **RFC-0003:** Defines Plugin Lifecycle, Context, Scope, and Effects.
- **RFC-0008:** Defines Plugin Packaging and Plugin Manager.
- **RFC-0012:** Defines Execution Backend and Security Isolation.
- **RFC-0014:** Defines Definition DSL and Definition Model.
- **RFC-0015:** Defines Persistence substrate and Definition Snapshot storage.
- **RFC-0023:** Defines Identity, Authorization, and Trust Management.
- **RFC-0024:** Defines Governance, Human Oversight, and Policy Lifecycle Management.
- **RFC-0007:** Defines Agent Execution Runtime and Run Lifecycle.
- **RFC-0025:** Defines Lisp Image, Live Programming, and Runtime Introspection.
- **RFC-0028:** Defines Execution Checkpoint, Undo, and Recovery semantics (Related; code-change recovery is distinct from execution recovery).

This RFC builds upon RFC-0025 by defining how runtime evolution is validated, authorized, deployed, and recovered.

## 15. Final Principles

AILisp Harness MUST treat self-modification as a first-class, governed runtime capability.

The system should support continuous evolution without allowing unrestricted mutation of its own execution environment.

**The runtime may modify its plugins, definitions, configuration, and data under governance, but every production modification must be authorized, validated, observable, and recoverable. Kernel code and definitions remain immutable build artifacts in a running Image.**

