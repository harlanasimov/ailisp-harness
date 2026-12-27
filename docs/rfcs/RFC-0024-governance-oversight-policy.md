# RFC-0024: Agent Governance, Human Oversight and Policy Lifecycle Management

| Field | Value |
| --- | --- |
| RFC | 0024 |
| Title | Agent Governance, Human Oversight and Policy Lifecycle Management |
| Status | Draft |
| Implementation | Baseline |
| Category | Governance / Oversight / Policy |
| Version | 0.1.0 |
| Depends On | RFC-0003, RFC-0004, RFC-0005, RFC-0007, RFC-0008, RFC-0009, RFC-0010, RFC-0014, RFC-0015, RFC-0023 |
| Related RFCs | RFC-0001, RFC-0006, RFC-0011, RFC-0013, RFC-0019, RFC-0021, RFC-0022, RFC-0025, RFC-0028 |
| Created | 2026-12-22 |
| Scope | Common Lisp-native Agent Harness |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |
| Core Modules | Governance, Human Oversight, Policy Lifecycle, Risk Management, Approval, Compliance |

---

# 1. Abstract

This RFC defines a unified governance system for the Agent Harness, addressing the coordination among autonomous Agent execution, human oversight, policy management, risk control, and production environment governance.

As Agents evolve from simple question-answering systems into autonomous execution systems with long-term memory, tool calling, code execution, workflow orchestration, multi-Agent collaboration, and external system operation capabilities, authentication, authorization checks, and execution sandboxing alone are no longer sufficient to form a complete production-grade security architecture.

The system must also be able to answer:

1. Which decisions can an Agent make autonomously?
2. Which operations must undergo human approval?
3. Which operations must never be executed under any circumstances?
4. How is operation risk defined and calculated?
5. Who may approve an Agent to perform high-risk operations?
6. How can an Agent be prevented from bypassing approval by splitting tasks?
7. How is the complete lifecycle of a Policy managed, from creation, testing, and approval to publication and revocation?
8. How can policy changes in production environments be made safe, rollback-capable, and auditable?
9. How are task state and permission changes handled while waiting for human approval?
10. How can an effective human oversight mechanism be established while preserving autonomy?

This RFC introduces the following core mechanisms:

- **Governance Framework**: Agent governance framework.
- **Human Oversight**: Human oversight and approval.
- **Risk Classification**: Risk classification and grading.
- **Policy Lifecycle**: Policy lifecycle management.
- **Policy Decision**: Unified policy decision-making.
- **Approval Workflow**: Approval workflow.
- **Behavior Boundary**: Agent behavior boundaries.
- **Production Governance**: Production environment governance.
- **Emergency Control**: Emergency pause, revocation, and recovery.
- **Governance Audit**: Governance auditing and accountability tracking.

Core principle:

> Agents may autonomously complete tasks that are authorized, have controllable risk, and comply with policy boundaries; when an operation exceeds the autonomous execution boundary, it must be paused and handed to a human decision-maker with the corresponding authority.

Governance mechanisms must not rely on the Agent voluntarily following rules in its Prompt; they must be enforced on the execution path by the Runtime, Policy Engine, Authorization Engine, and Execution Service.

---

# 2. Motivation

## 2.1 From Agent Security to Agent Governance

RFC-0023 establishes:

- Identity
- Principal
- Tenant
- Authentication
- Authorization
- Capability
- Delegation
- Trust

These mechanisms answer:

**Who is performing the operation, and does that principal have permission to perform it?**

However, they do not fully answer:

- Does this operation fall within the organization's risk tolerance?
- Does it require human approval?
- Does the current policy allow the Agent to decide autonomously?
- Does it violate business constraints?
- Does it require dual approval?
- Can it be executed in the production environment?
- Has the policy update been sufficiently tested?

Therefore, a Governance Plane must be established above the Identity and Trust Plane.

## 2.2 Governance Plane

```text
                    Human Governance
                           |
                           v
+------------------------------------------------------+
|                   Governance Plane                  |
|                                                      |
|  Governance Manager                                  |
|       |                                              |
|       +---- Policy Lifecycle Manager                 |
|       +---- Risk Classification Engine              |
|       +---- Human Oversight Manager                  |
|       +---- Approval Manager                         |
|       +---- Behavior Boundary Manager                |
|       +---- Production Governance                    |
|       +---- Emergency Control                        |
|       +---- Governance Audit                         |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                 Identity and Trust Plane             |
|                                                      |
| Identity | Tenant | Authorization | Capability       |
| Delegation | Trust | Federation                     |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                     Agent Runtime                    |
|                                                      |
| Agent | Tool | Skill | Workflow | Memory | Execution  |
+------------------------------------------------------+
```

## 2.3 Design Goals

The goals of this RFC are:

1. Establish a unified risk classification framework.
2. Define clear boundaries for autonomous Agent execution.
3. Support risk-based human approval.
4. Support single-person, multi-person, and separation-of-duties approval.
5. Support policy version management and approval before publication.
6. Support policy simulation, testing, canary rollout, and rollback.
7. Support global pause and emergency control in production environments.
8. Prevent Agents from bypassing governance through task fragmentation, delegation, or retries.
9. Support long-running Agents and Workflows.
10. Achieve an auditable, explainable, and recoverable governance loop.

## 2.4 Non-Goals

This RFC does not redefine:

- Agent Loop: RFC-0009.
- Multi-Agent Orchestration: RFC-0011.
- Execution Isolation: RFC-0012.
- Memory Architecture: RFC-0013.
- Workflow Execution: RFC-0021.
- Identity and Authorization: RFC-0023.

This RFC defines how these modules accept governance constraints and human oversight.

---

# 3. Terminology

## 3.1 Governance

Governance is the mechanism for unified management of an Agent's behavior boundaries, authorization rules, risk tolerance, approval requirements, and production operational state.

## 3.2 Policy

A Policy is a set of rules describing what the system permits, prohibits, or constrains.

A Policy must be a verifiable, versionable, and auditable structured object.

## 3.3 Risk

Risk represents the potential harm an operation may cause in a specific context and the likelihood of its occurrence.

Risk is not equivalent to operation permission.

An operation for which the principal holds valid permission may still require approval because its risk is too high.

## 3.4 Human Oversight

Human Oversight is the mechanism by which humans supervise, approve, restrict, pause, and intervene in Agent behavior.

## 3.5 Approval

Approval is an authorization decision made by a principal with the appropriate authority on a specific operation request.

Approval is not a general permanent permission and cannot automatically expand a Capability.

## 3.6 Behavior Boundary

A Behavior Boundary is the explicit scope within which an Agent can act autonomously.

It includes:

- Allowed task types
- Allowed tools
- Allowed data scopes
- Allowed external side effects
- Allowed cost and resource consumption
- Maximum execution time
- Delegation scope
- Human intervention conditions

## 3.7 Governance Profile

A Governance Profile is a reusable set of governance configurations used to define risk and oversight requirements for a class of Agents, Tenants, Workflows, or environments.

## 3.8 Production Governance

Production Governance is the mechanism for continuously controlling Agents, policies, tools, workflows, and execution behavior in production environments.

---

# 4. Design Principles

## 4.1 Human Accountability

Human organizations or system operators must be responsible for the authorization boundaries and governance policies of Agents.

Responsibility for policy-making and risk acceptance must not be shifted to the Agent itself.

## 4.2 Policy Enforcement Outside the Model

Governance rules must be enforced by an external Policy Engine.

Safety instructions in a Prompt cannot substitute for actual permission and execution controls.

## 4.3 Risk-Based Autonomy

The degree of autonomy must match the risk level.

Low-risk operations may execute automatically; high-risk operations must be subject to stricter constraints.

## 4.4 Explicit Human Approval

Operations requiring approval must be explicitly paused.

Approval must not be completed through default consent, automatic release upon approval timeout, or Agent self-confirmation.

## 4.5 Separation of Duties

Policy-making, policy approval, policy publication, and security auditing should support separation of duties.

## 4.6 Immutable Approval Context

Human approval must be bound to the specific request content, parameters, resources, risk assessment, and policy version.

If key parameters change after approval, the original approval must no longer remain valid.

## 4.7 Fail Closed

When the governance system cannot confirm a safe state, it must not automatically allow high-risk operations.

## 4.8 Continuous Governance

Governance does not occur only at Agent startup; it must run throughout:

- Agent Run
- Tool Invocation
- Workflow Step
- Agent Handoff
- Memory Access
- External Execution
- Long-running Task
- Production Deployment

## 4.9 Emergency Control

The platform must be able to rapidly pause Agents, revoke Capabilities, freeze Workflows, and enable an emergency Deny Policy.

## 4.10 Governance Must Be Testable

Policies must be verifiable through simulation, testing, and regression validation rather than relying solely on manual review.

---

# 5. Governance Architecture

Under the All-Plugin Architecture (RFC-0008), governance, risk, oversight,
approval, policy lifecycle, behavior-boundary, and emergency-control
capabilities are designed as service-provider domains composed as built-in core
plugins and protected service contracts. Approval, policy, and audit contracts are
protected by the kernel/host trust model; governance consumers resolve service
contracts through the kernel and scoped contexts rather than constructing
concrete implementations. The bootstrap host, kernel, platform, foundation,
protocol libraries, and ACP/SDK/control modes remain non-plugin infrastructure.

## 5.1 Core Components

| Component | Responsibility |
|---|---|
| Governance Manager | Governance coordination entry point |
| Policy Registry | Policy registration and version management |
| Policy Lifecycle Manager | Policy lifecycle |
| Policy Engine | Policy enforcement and decision-making |
| Risk Engine | Risk classification and assessment |
| Approval Manager | Human approval |
| Human Oversight Manager | Human oversight and intervention |
| Behavior Boundary Manager | Agent behavior boundaries |
| Governance Profile Manager | Governance configuration management |
| Production Governance Manager | Production environment governance |
| Emergency Control Manager | Emergency pause and recovery |
| Governance Audit Manager | Governance audit |

## 5.2 Governance Decision Pipeline

```text
Agent Action Request
        |
        v
Identity Resolution
        |
        v
Authorization Check
        |
        v
Behavior Boundary Check
        |
        v
Risk Classification
        |
        v
Governance Policy Evaluation
        |
        +---------------------+
        |          |          |
        v          v          v
      DENY      APPROVAL    ALLOW
                   |
                   v
             Human Approval
                   |
                   v
             Revalidation
                   |
                   v
             Execution Permit
                   |
                   v
                Execute
                   |
                   v
             Post-Execution
                Review
                   |
                   v
                 Audit
```

## 5.3 Decision Separation

The system must distinguish three independent decisions:

| Decision Layer | Question Addressed |
|---|---|
| Authorization | Does the principal have permission to perform the operation? |
| Governance | Does the operation comply with current governance rules? |
| Execution | Does the operation satisfy execution environment and resource constraints? |

Final execution condition:

```text
Executable =
    Authenticated
  AND Authorized
  AND GovernanceAllowed
  AND CapabilityValid
  AND ExecutionPolicySatisfied
```

If governance requires approval, approval and revalidation must be completed first.

---

# 6. Risk Classification Framework

## 6.1 Risk Model

The Risk Engine is responsible for determining the risk of an Agent operation.

Risk assessment must consider:

- Operation type
- Target resource
- Data sensitivity
- External side effects
- Reversibility
- Scope of impact
- Monetary or resource scale
- Principal trust state
- Execution environment
- Delegation depth
- Operation frequency
- Current security incidents

Risk must not be determined solely from the Tool Name or the Agent Prompt.

## 6.2 Risk Dimensions

The following risk dimensions are defined:

| Dimension | Description |
|---|---|
| Impact | Degree of potential harm |
| Likelihood | Probability of occurrence or uncertainty |
| Reversibility | Whether the operation can be undone |
| Scope | Scope of impact |
| Sensitivity | Degree of data sensitivity |
| Externality | Impact on external systems and third parties |
| Financial Exposure | Financial or monetary impact |
| Persistence | Whether the operation has long-term effects |
| Autonomy | Whether the operation is decided independently by the Agent |
| Uncertainty | Whether the objective and consequences are clear |

## 6.3 Risk Levels

Five risk levels are defined:

| Level | Name | Typical Scenarios |
|---|---|---|
| R0 | Negligible | Local computation and format conversion with no side effects |
| R1 | Low | Reversible low-impact reads, internal draft generation |
| R2 | Moderate | Modification of non-critical internal data, limited external API operations |
| R3 | High | Production data modification, external communication, important configuration changes |
| R4 | Critical | Large-scale irreversible operations, significant financial or security impact, core production control |

A risk level represents governance intensity, not whether the Agent holds permission.

## 6.4 Risk Classification Rules

The Risk Engine should prioritize deterministic rules:

```text
if operation is explicitly prohibited:
    DENY

else if resource is classified as critical:
    R4

else if operation is irreversible
        and impact is high:
    R4

else if operation modifies production state:
    at least R3

else if operation has external side effects:
    evaluate R2 or higher

else:
    evaluate based on impact, scope and sensitivity
```

Rules must be configurable, and high-risk minimums must not be lowered by the Agent itself.

## 6.5 Risk Score

A numeric score may be used to assist ranking and risk analysis, but a single score must not be used as the final basis for execution.

For example:

```text
Risk Score =
    Weighted Impact
  + Weighted Likelihood
  + Weighted Scope
  + Weighted Sensitivity
  + Weighted Irreversibility
  + Weighted Uncertainty
```

Each dimension may use a discrete scale from 0 to 5.

Risk Score must be stored separately from Risk Level.

The following cases must use rule overrides:

- Explicitly prohibited operations.
- Operations involving critical infrastructure.
- Operations involving highly sensitive data.
- Unauthorized cross-tenant access.
- Unapproved funds transfers.
- Identity, credential, and security policy changes.

These hard risks must not be offset by lower scores on other dimensions.

## 6.6 Risk Classification Object

```lisp
(defclass risk-assessment ()
  ((id
    :initarg :id
    :reader risk-assessment-id)

   (subject
    :initarg :subject
    :reader risk-subject)

   (action
    :initarg :action
    :reader risk-action)

   (resource
    :initarg :resource
    :reader risk-resource)

   (risk-level
    :initarg :risk-level
    :reader risk-level)

   (risk-score
    :initarg :risk-score
    :initform nil
    :reader risk-score)

   (risk-factors
    :initarg :risk-factors
    :initform nil
    :reader risk-factors)

   (mitigations
    :initarg :mitigations
    :initform nil
    :reader risk-mitigations)

   (assessment-version
    :initarg :assessment-version
    :reader risk-assessment-version)

   (assessed-at
    :initarg :assessed-at
    :reader risk-assessed-at)))
```

## 6.7 Risk Reassessment

Risk must be reassessed in the following situations:

- Request parameters change.
- Resource scope expands.
- An operation changes from reversible to irreversible.
- The Agent delegates to a new Agent.
- The Tool Provider changes.
- The execution environment changes.
- The Policy Version changes.
- The risk level of the target resource increases.
- The operation exceeds its original budget.
- A new security incident occurs while waiting for approval.

---

# 7. Agent Behavior Boundaries

## 7.1 Behavior Boundary Model

Every Agent must have an explicit Behavior Boundary.

A Behavior Boundary defines:

```text
Agent
  |
  +---- Allowed Tasks
  |
  +---- Allowed Tools
  |
  +---- Allowed Skills
  |
  +---- Allowed Resources
  |
  +---- Allowed Data Scopes
  |
  +---- Allowed External Effects
  |
  +---- Resource Budgets
  |
  +---- Delegation Limits
  |
  +---- Approval Requirements
  |
  +---- Stop Conditions
```

## 7.2 Behavior Boundary Object

```lisp
(defclass behavior-boundary ()
  ((id
    :initarg :id
    :reader behavior-boundary-id)

   (agent-id
    :initarg :agent-id
    :reader behavior-agent-id)

   (allowed-tasks
    :initarg :allowed-tasks
    :initform nil
    :reader behavior-allowed-tasks)

   (allowed-tools
    :initarg :allowed-tools
    :initform nil
    :reader behavior-allowed-tools)

   (allowed-skills
    :initarg :allowed-skills
    :initform nil
    :reader behavior-allowed-skills)

   (resource-scopes
    :initarg :resource-scopes
    :initform nil
    :reader behavior-resource-scopes)

   (data-scopes
    :initarg :data-scopes
    :initform nil
    :reader behavior-data-scopes)

   (external-effects
    :initarg :external-effects
    :initform nil
    :reader behavior-external-effects)

   (budgets
    :initarg :budgets
    :initform nil
    :reader behavior-budgets)

   (delegation-limits
    :initarg :delegation-limits
    :initform nil
    :reader behavior-delegation-limits)

   (approval-rules
    :initarg :approval-rules
    :initform nil
    :reader behavior-approval-rules)

   (stop-conditions
    :initarg :stop-conditions
    :initform nil
    :reader behavior-stop-conditions)))
```

## 7.3 Default Behavior Boundaries

New Agents use the following defaults:

- Only explicitly declared task types are allowed.
- Only explicitly authorized Tools and Skills are allowed.
- Read-only access by default.
- Unauthorized external side effects are prohibited.
- Modifying security policies is prohibited.
- Creating or expanding Capabilities is prohibited.
- Continuing execution beyond the budget is prohibited.
- Unlimited delegation is prohibited.
- High-risk operations require approval.
- Pause when the execution boundary cannot be confirmed.

## 7.4 Autonomy Profiles

Five autonomy profiles are defined:

| Profile | Name | Behavior |
|---|---|---|
| A0 | Observe | Can only read and analyze; does not perform external side effects |
| A1 | Assist | Can generate drafts and suggestions and wait for human confirmation |
| A2 | Supervised | Executes within a limited scope; critical operations require approval |
| A3 | Bounded Autonomous | Executes autonomously within strict budgets and policy boundaries |
| A4 | Restricted Critical | Only a small number of predefined operations are allowed; all others require human approval |

A4 does not mean the Agent gains higher privileges; it indicates a stricter governance mode for specific critical tasks.

An Autonomy Profile cannot override the authorization constraints of RFC-0023.

## 7.5 Budget Controls

Agents must support the following budgets:

- Maximum runtime
- Maximum number of model calls
- Maximum number of Tokens
- Maximum number of tool calls
- Maximum external API cost
- Maximum execution resources
- Maximum concurrent tasks
- Maximum delegation depth
- Maximum number of delegated Agents
- Maximum file and data access scope

When a budget is exhausted, the Agent must stop the related operation or enter the human approval process.

Execution must not be resumed automatically by increasing the budget.

## 7.6 Task Boundary

The Agent's task scope must be established when the Agent Run or Workflow starts.

The task scope must include at least:

- Task ID
- Task Owner
- Original Principal
- Objective
- Allowed Resources
- Allowed Actions
- Expected Outputs
- Time Budget
- Cost Budget
- Risk Profile
- Approval Requirements
- Stop Conditions

An Agent must not change the core objective of its task on its own in order to obtain additional permissions.

If the task objective changes substantially, a new governance decision must be created.

---

# 8. Human Oversight Framework

## 8.1 Human Oversight Modes

The system supports four human oversight modes:

| Mode | Name | Description |
|---|---|---|
| H0 | No Active Review | Low-risk tasks run automatically; auditing is retained |
| H1 | On-Demand Review | Requests human intervention when specified conditions are met |
| H2 | Mandatory Approval | Approval is required before specific operations are executed |
| H3 | Continuous Supervision | Critical tasks require continuous human supervision |

A Human Oversight Mode is an oversight requirement, not an identity or permission level.

## 8.2 Oversight Events

The following events may trigger human oversight:

- High-risk operations.
- Exceeding the budget.
- Accessing sensitive data.
- Cross-tenant operations.
- Accessing external services.
- Important production environment changes.
- Identity or permission changes.
- Agent delegation beyond the established scope.
- Tool output inconsistent with expectations.
- Repeated execution failures by the Agent.
- Uncertain external side effects.
- Major changes to the task objective.
- Detected policy violations.

## 8.3 Human Oversight Object

```lisp
(defclass oversight-session ()
  ((id
    :initarg :id
    :reader oversight-session-id)

   (tenant-id
    :initarg :tenant-id
    :reader oversight-tenant-id)

   (agent-run-id
    :initarg :agent-run-id
    :reader oversight-agent-run-id)

   (oversight-mode
    :initarg :oversight-mode
    :reader oversight-mode)

   (trigger
    :initarg :trigger
    :reader oversight-trigger)

   (risk-assessment
    :initarg :risk-assessment
    :reader oversight-risk-assessment)

   (status
    :initarg :status
    :initform :active
    :accessor oversight-status)

   (reviewer-assignments
    :initarg :reviewer-assignments
    :initform nil
    :accessor oversight-reviewer-assignments)

   (created-at
    :initarg :created-at
    :reader oversight-created-at)

   (closed-at
    :initarg :closed-at
    :initform nil
    :accessor oversight-closed-at)))
```

## 8.4 Oversight Actions

Human overseers can:

- Approve
- Reject
- Request Changes
- Narrow Scope
- Pause Agent
- Stop Agent Run
- Revoke Capability
- Revoke Delegation
- Require Additional Evidence
- Escalate to Security Administrator
- Escalate to Tenant Administrator

Human overseers cannot lift platform-level hard prohibitions based solely on ordinary approval authority.

---

# 9. Approval Management

## 9.1 Approval Model

An Approval is a governance decision bound to a specific request and having a validity period.

The approval object must include:

- Request ID
- Subject Principal
- Tenant
- Agent Run
- Resource
- Action
- Canonical Parameters
- Parameter Hash
- Risk Assessment
- Policy Version
- Capability Reference
- Delegation Chain
- Requested Constraints
- Expiration
- Approval Requirements

Approval is not a permanent authorization.

## 9.2 Approval Object

```lisp
(defclass approval-request ()
  ((id
    :initarg :id
    :reader approval-request-id)

   (tenant-id
    :initarg :tenant-id
    :reader approval-tenant-id)

   (requester
    :initarg :requester
    :reader approval-requester)

   (agent-run-id
    :initarg :agent-run-id
    :reader approval-agent-run-id)

   (action-request
    :initarg :action-request
    :reader approval-action-request)

   (parameter-hash
    :initarg :parameter-hash
    :reader approval-parameter-hash)

   (risk-assessment
    :initarg :risk-assessment
    :reader approval-risk-assessment)

   (policy-version
    :initarg :policy-version
    :reader approval-policy-version)

   (required-approvals
    :initarg :required-approvals
    :reader approval-required-approvals)

   (approval-records
    :initarg :approval-records
    :initform nil
    :accessor approval-records)

   (expires-at
    :initarg :expires-at
    :reader approval-expires-at)

   (status
    :initarg :status
    :initform :pending
    :accessor approval-status)))
```

## 9.3 Approval Decisions

The following are supported:

- `:approved`
- `:rejected`
- `:changes-requested`
- `:expired`
- `:cancelled`
- `:revoked`

Approval must record:

- Reviewer Identity
- Reviewer Role
- Decision
- Reason
- Timestamp
- Evidence
- Approval Scope
- Policy Version

## 9.4 Approval Types

| Type | Description |
|---|---|
| Single Approval | Single-person approval |
| Multi Approval | Multi-person approval |
| Quorum Approval | Reaching a specified number of approvers |
| Sequential Approval | Approval in sequence |
| Dual Control | Two-person control |
| Separation of Duties | Separation between requester and approver |
| Escalation Approval | Escalated approval |

## 9.5 Separation of Duties

For high-risk operations, the following rules are supported:

- The requester cannot approve their own request.
- An Agent Owner does not necessarily have approval authority.
- A Tenant Administrator cannot override a Platform Hard Deny.
- A Policy Author should not independently complete production policy publication.
- High-privilege operations by a Security Administrator require additional auditing.
- Critical policy changes may require two-person approval.

## 9.6 Approval State Machine

```text
CREATED
   |
   v
PENDING
   |
   +----> APPROVED
   |
   +----> REJECTED
   |
   +----> CHANGES_REQUESTED
   |
   +----> EXPIRED
   |
   +----> CANCELLED
```

After approval, it must also enter:

```text
APPROVED
   |
   v
REVALIDATING
   |
   +----> INVALIDATED
   |
   v
EXECUTION_PERMIT_ISSUED
   |
   v
CONSUMED
```

`APPROVED` does not equal `EXECUTED`.

## 9.7 Approval Binding

Approval must be bound to an immutable operation request.

Any of the following changes requires reassessment:

- Target resource changes.
- Key parameters change.
- Amount or resource scale changes.
- External recipient changes.
- Tool Provider changes.
- Agent Identity changes.
- Delegation Chain changes.
- Capability changes.
- Security-relevant changes to the Policy Version.

Request parameters must be canonicalized, and then a parameter digest must be calculated.

For sensitive data, appropriate digest and key management schemes should be used to prevent low-entropy sensitive parameters from being reverse-guessed through ordinary hashing.

## 9.8 Approval Timeout

An approval timeout must default to denial or remain paused.

Execution must not be automatically released merely because the approver did not respond in time.

## 9.9 Approval API

```lisp
(defgeneric create-approval-request
    (request governance-context))

(defgeneric submit-approval-decision
    (approval reviewer decision evidence))

(defgeneric validate-approval
    (approval action-request governance-context))

(defgeneric expire-approval
    (approval reason))

(defgeneric revoke-approval
    (approval reason))

(defgeneric list-pending-approvals
    (reviewer-context query))
```

---

# 10. Policy Lifecycle Management

## 10.1 Policy Lifecycle

Policies must use formal lifecycle management.

```text
DRAFT
  |
  v
VALIDATING
  |
  v
TESTING
  |
  v
REVIEW_PENDING
  |
  v
APPROVED
  |
  v
STAGED
  |
  v
CANARY
  |
  v
ACTIVE
  |
  +----> DEPRECATED
  |
  +----> REVOKED
  |
  +----> ROLLED_BACK
```

Failure states:

- `VALIDATION_FAILED`
- `TEST_FAILED`
- `REVIEW_REJECTED`
- `APPROVAL_EXPIRED`
- `ACTIVATION_FAILED`
- `ROLLBACK_FAILED`

## 10.2 Policy Object

```lisp
(defclass governance-policy ()
  ((id
    :initarg :id
    :reader governance-policy-id)

   (name
    :initarg :name
    :reader governance-policy-name)

   (version
    :initarg :version
    :reader governance-policy-version)

   (policy-type
    :initarg :policy-type
    :reader governance-policy-type)

   (scope
    :initarg :scope
    :reader governance-policy-scope)

   (rules
    :initarg :rules
    :reader governance-policy-rules)

   (risk-profile
    :initarg :risk-profile
    :initform nil
    :reader governance-policy-risk-profile)

   (content-hash
    :initarg :content-hash
    :reader governance-policy-content-hash)

   (status
    :initarg :status
    :initform :draft
    :accessor governance-policy-status)

   (created-by
    :initarg :created-by
    :reader governance-policy-created-by)

   (approved-by
    :initarg :approved-by
    :initform nil
    :accessor governance-policy-approved-by)))
```

## 10.3 Policy Versioning

Follow Semantic Versioning:

- Major: incompatible changes in governance behavior.
- Minor: new rules or new constraint capabilities.
- Patch: fixes that do not change governance semantics.

Every published version must be immutable.

Policy Aliases:

- `latest`
- `stable`
- `canary`
- `previous`

They may only serve as release channels and must not be used as the final policy reference for an Agent Run.

An Agent Run must bind to an exact Policy Version.

## 10.4 Policy Change Management

Every production policy change must include:

1. Reason for the change.
2. Scope of impact.
3. Risk assessment.
4. Difference between before and after the change.
5. Test results.
6. Compatibility analysis.
7. Approval records.
8. Rollback plan.
9. Owner.
10. Effective time.

## 10.5 Policy Simulation

Policies must support simulation before entering the production environment.

Simulation should answer:

- Which operations will the new policy allow?
- Which operations will the new policy deny?
- Which operations require human approval?
- How much has the authorization scope expanded compared with the old policy?
- Does it affect existing Agents?
- Does it affect existing Workflows?
- Are there potential policy conflicts?
- Does it introduce cross-tenant access risks?

Simulation results must not directly grant production permissions.

## 10.6 Policy Shadow Mode

Shadow Mode is supported:

- The new Policy receives real request contexts.
- It computes new Policy decisions.
- It does not affect current production execution decisions.
- It compares the results of the old Policy and the new Policy.
- It records differences.
- It is used to discover false denials and potential false allows.

Shadow Mode must not execute side effects unique to the new policy.

## 10.7 Policy Rollout

The following are supported:

- Development
- Staging
- Canary
- Production

Canary can be split by the following dimensions:

- Tenant
- Agent
- Agent Class
- Workflow
- Tool Category
- Runtime Group

Production releases must have explicit stop conditions.

## 10.8 Policy Rollback

A rollback must restore a previously validated policy version.

However:

- Credentials that have been revoked cannot be restored by a policy rollback.
- Revoked Capabilities cannot be automatically restored.
- An emergency security Deny cannot be lifted by an ordinary policy rollback.
- External side effects that have already occurred cannot be automatically undone by a policy rollback.
- Rollback operations must produce independent audit events.

---

# 11. Governance Profiles

## 11.1 Purpose

A Governance Profile combines a set of risk rules, oversight requirements, and behavior boundaries into a reusable configuration.

For example:

- Personal Assistant Profile
- Research Agent Profile
- Coding Agent Profile
- Data Analysis Profile
- Production Operations Profile
- Financial Operations Profile
- Security Administration Profile

These Profiles are governance templates, not objects that grant permissions.

## 11.2 Governance Profile Object

```lisp
(defclass governance-profile ()
  ((id
    :initarg :id
    :reader governance-profile-id)

   (name
    :initarg :name
    :reader governance-profile-name)

   (autonomy-profile
    :initarg :autonomy-profile
    :reader governance-autonomy-profile)

   (oversight-mode
    :initarg :oversight-mode
    :reader governance-oversight-mode)

   (risk-policy
    :initarg :risk-policy
    :reader governance-risk-policy)

   (behavior-boundary
    :initarg :behavior-boundary
    :reader governance-behavior-boundary)

   (approval-rules
    :initarg :approval-rules
    :reader governance-approval-rules)

   (budget-policy
    :initarg :budget-policy
    :reader governance-budget-policy)

   (policy-version
    :initarg :policy-version
    :reader governance-profile-policy-version)))
```

## 11.3 Profile Composition

```text
Platform Governance
        |
        v
Tenant Governance
        |
        v
Agent Governance Profile
        |
        v
Task Governance Profile
        |
        v
Action-specific Constraints
```

Lower-level Profiles may only further tighten higher-level restrictions.

## 11.4 Example Profiles

| Profile | Autonomy Mode | Oversight Mode | Typical Use |
|---|---|---|---|
| Research | A3 | H1 | Public information research |
| Coding | A2 | H1/H2 | Code generation and restricted testing |
| Data Analysis | A3 | H1 | Non-sensitive data analysis |
| Production Ops | A1/A2 | H2 | Production operations |
| Financial Ops | A1 | H2/H3 | Financial operations |
| Security Admin | A0/A1 | H3 | Security administration |

Actual permissions are still determined by RFC-0023.

---

# 12. Agent Action Governance

## 12.1 Governed Action

Every Agent operation with actual impact must have a unified governance description.

```lisp
(defclass governed-action ()
  ((id
    :initarg :id
    :reader governed-action-id)

   (principal
    :initarg :principal
    :reader governed-action-principal)

   (resource
    :initarg :resource
    :reader governed-action-resource)

   (action
    :initarg :action
    :reader governed-action-type)

   (parameters
    :initarg :parameters
    :reader governed-action-parameters)

   (risk-assessment
    :initarg :risk-assessment
    :initform nil
    :accessor governed-action-risk)

   (governance-decision
    :initarg :governance-decision
    :initform nil
    :accessor governed-action-decision)

   (approval-reference
    :initarg :approval-reference
    :initform nil
    :accessor governed-action-approval)

   (execution-permit
    :initarg :execution-permit
    :initform nil
    :accessor governed-action-permit)))
```

## 12.2 Action Categories

Operations are recommended to be classified as:

- Read
- Compute
- Generate
- Modify
- Delete
- Publish
- Communicate
- Transfer
- Execute
- Delegate
- Configure
- Administer

Specific risk is determined jointly by Resource, Action, and Context.

## 12.3 Governance Enforcement Point

Governance checks must occur at the execution entry point, not only in the Agent Planner.

```text
Agent Planner
    |
    v
Tool Runtime
    |
    v
Governance Enforcement Point
    |
    +---- Authorization
    |
    +---- Risk Assessment
    |
    +---- Policy Evaluation
    |
    +---- Approval Validation
    |
    v
Execution Service
    |
    v
Execution Backend
```

For Memory, Artifact, Workflow, and Agent Handoff, governance checks must also be placed at the corresponding resource access entry points.

## 12.4 No Hidden Side Effects

Tools must declare their side effects.

For example:

```lisp
(define-tool publish-document
  (:effects (:external-write
             :irreversible
             :public-visible)

   :risk-minimum :high

   :approval-required t))
```

Tool declarations are inputs to risk assessment and must not be used as a basis for lowering risk.

The runtime should also check whether the actual execution path matches the declaration.

Unknown side effects must be treated as uncertain risk and must not default to low risk.

---

# 13. Multi-Agent Governance

## 13.1 Governance Propagation

When a parent Agent delegates a task to a child Agent, it must also pass the governance context.

```text
Parent Agent
    |
    +---- Task Scope
    +---- Risk Profile
    +---- Governance Profile
    +---- Budget
    +---- Approval Constraints
    +---- Delegation Policy
    |
    v
Child Agent
```

A child Agent must not relax the parent Agent's constraints through its own Governance Profile.

## 13.2 Risk Aggregation

A multi-Agent workflow must not evaluate only the risk of individual Tools.

It must also evaluate:

- Overall task risk
- Cumulative risk of multiple subtasks
- Shared resource impact
- Delegation chain length
- Combinations of multiple external side effects
- Cross-Agent data flows
- Impact of publishing aggregated results externally

For example:

```text
Agent A:
  Read Internal Data

Agent B:
  Transform Data

Agent C:
  Publish Report
```

Reading and transformation alone may have lower risk, but final public publication may be a high-risk operation.

Therefore, the Workflow as a whole and its critical nodes must be evaluated separately.

## 13.3 Anti-Fragmentation

An Agent must not bypass risk controls by splitting tasks.

For example:

```text
Transfer 1: $500
Transfer 2: $500
Transfer 3: $500
```

The cumulative amount and task correlation must not be ignored merely because each individual operation has a small amount.

The Governance Manager should support:

- Task Correlation
- Cumulative Risk
- Cumulative Budget
- Shared Resource Scope
- Related Action Detection
- Approval Reuse Detection

Aggregation rules for related operations must be explicit, avoiding incorrectly merging unrelated tasks based solely on vague similarity.

## 13.4 Approval Inheritance

A child Agent may inherit the governance constraints of the parent task, but cannot automatically inherit the parent Agent's approval results.

Whether an approval covers a child Agent's specific operation must be explicitly specified by the Approval Policy, and the following must still be validated:

- Target resource
- Operation parameters
- Execution principal
- Delegation relationship
- Risk level
- Approval validity period

## 13.5 Cross-Agent Stop Propagation

The following events must support cross-Agent propagation:

- Parent Agent Suspended
- Parent Capability Revoked
- Delegation Revoked
- Tenant Suspended
- Workflow Cancelled
- Emergency Policy Activated

Child Agents should stop affected operations at their next security check.

For external side effects currently being executed, a status reconciliation process must be entered; they must not be blindly repeated or assumed to have been undone.

---

# 14. Long-Running Tasks and Durable Governance

## 14.1 Long-Running Governance

For Agent Runs and Workflows spanning minutes, hours, or even days, governance state must not be checked only once at startup.

The following must be supported:

- Periodic Revalidation
- Policy Change Detection
- Capability Expiration
- Approval Expiration
- Budget Reconciliation
- Delegation Revocation
- Tenant Status Revalidation
- Human Intervention

## 14.2 Governance Checkpoints

Governance checkpoints are recommended at the following points:

1. Agent Run Start
2. Task Plan Accepted
3. Before Tool Invocation
4. Before External Side Effect
5. Before Workflow Handoff
6. Before Delegation
7. Before Data Export
8. Before Publishing
9. Before Irreversible Operation
10. Before Task Completion

## 14.3 Policy Update During Execution

An Agent Run may bind to the Policy Snapshot from startup, but must simultaneously comply with:

- Emergency Deny.
- Identity revocation.
- Capability revocation.
- Tenant suspension.
- Delegation revocation.
- Applicable mandatory security policy updates.

General non-security policy changes may take effect at subsequent execution points according to compatibility rules.

The system must clearly distinguish:

- Snapshot-bound Policy
- Live Security Override
- Revocation State
- Pending Policy Update

## 14.4 Unknown Execution Outcome

If an external operation has been submitted but the system has not received a definite result:

```text
EXECUTION_UNKNOWN
       |
       v
RECONCILIATION_REQUIRED
       |
       +----> CONFIRMED_SUCCEEDED
       |
       +----> CONFIRMED_FAILED
       |
       +----> MANUAL_REVIEW
```

Operations that may cause duplicate side effects must not be retried automatically because of a timeout.

This mechanism is consistent with the execution recovery semantics owned by RFC-0028 (durable storage primitives RFC-0015) and the `INDETERMINATE` execution semantics of RFC-0012.

---

# 15. Production Governance

## 15.1 Environment Model

The following environments are defined:

- Development
- Test
- Staging
- Canary
- Production

Each environment has an independent Governance Profile and Policy Binding.

The production environment must have stricter:

- Authentication
- Permission management
- Approval requirements
- Risk thresholds
- Execution isolation
- Audit retention
- Change control

## 15.2 Production Agent Registration

Production Agents must complete:

1. Agent Identity registration.
2. Tenant binding.
3. Agent Owner designation.
4. Governance Profile binding.
5. Behavior Boundary configuration.
6. Capability Policy binding.
7. Tool and Skill review.
8. Risk assessment.
9. Test validation.
10. Production release approval.

## 15.3 Production Release

Production releases of Agent Definitions, Skills, Tools, Workflows, and Policies must have independent versions and release records.

Release process:

```text
DEVELOPMENT
     |
     v
VALIDATION
     |
     v
SECURITY TEST
     |
     v
STAGING
     |
     v
APPROVAL
     |
     v
CANARY
     |
     v
PRODUCTION
```

An Agent Definition update must not automatically expand the permissions of an existing Agent Identity.

## 15.4 Production Guardrails

The production environment must support:

- Agent Allowlist
- Tool Allowlist
- Skill Allowlist
- Model Allowlist
- Execution Profile Allowlist
- Network Egress Policy
- Data Classification Policy
- Budget Limits
- Approval Requirements
- Emergency Deny
- Rate Limits
- Concurrency Limits

## 15.5 Change Management

Production environment changes must record:

- Change ID
- Change Owner
- Target Environment
- Affected Agents
- Affected Tenants
- Policy Version
- Risk Assessment
- Approval Record
- Deployment Result
- Rollback Reference

High-risk changes should support two-person approval and change windows.

## 15.6 Production Readiness

Before an Agent enters the production environment, it must provide:

- A clear business owner.
- A clear security owner.
- A validated behavior boundary.
- Validated tools and skills.
- Tested failure handling.
- Configured budgets and rate limits.
- A configured emergency stop mechanism.
- Observable runtime metrics.
- Auditable operation records.
- An executable rollback plan.

---

# 16. Emergency Control

## 16.1 Emergency Controls

The platform must provide the following controls:

| Control | Function |
|---|---|
| Pause Agent | Pause an Agent |
| Stop Agent Run | Stop a specific execution |
| Freeze Workflow | Freeze a Workflow |
| Disable Tool | Disable a Tool |
| Disable Skill | Disable a Skill |
| Revoke Capability | Revoke a permission |
| Revoke Delegation | Revoke a delegation |
| Suspend Tenant | Suspend a Tenant |
| Emergency Deny | Publish an emergency deny rule |
| Runtime Isolation | Isolate a Runtime |

## 16.2 Kill Switch Levels

The following levels are defined:

- K0: A single Tool or Skill.
- K1: A single Agent Run.
- K2: A single Agent.
- K3: A Tenant.
- K4: A Runtime Group.
- K5: The entire Platform.

## 16.3 Emergency Control State Machine

```text
NORMAL
   |
   v
ALERTED
   |
   v
CONTAINMENT
   |
   v
INVESTIGATION
   |
   v
REMEDIATION
   |
   v
VALIDATION
   |
   v
RECOVERY
   |
   v
NORMAL
```

## 16.4 Emergency Authority

Emergency control authority should be managed by an independent Governance Policy.

The following must be explicitly defined:

- Who can trigger an emergency pause.
- Who can revoke identities and Capabilities.
- Who can publish an Emergency Deny.
- Who can lift a pause.
- Whether two-person confirmation is required.
- Which operations may be executed by a single person in an emergency.
- What validation is required before recovery.

Emergency stop may use rapid single-person triggering, but restoring production must undergo stricter checks and approval.

## 16.5 Emergency Execution Semantics

Pausing an Agent may not immediately stop operations already submitted to external systems.

Therefore, the system must distinguish:

- Operations not yet started: block directly.
- Operations not yet submitted: attempt cancellation.
- Operations already submitted: query execution status.
- Operations whose status cannot be determined: enter manual investigation.
- Compensable operations: handle according to an explicit compensation process.

Stopping an Agent must not be described as revoking all external side effects that have already occurred.

---

# 17. Governance DSL

## 17.1 New DSL Forms

Extend RFC-0014:

- `define-governance-profile`
- `define-risk-policy`
- `define-approval-policy`
- `define-oversight-policy`
- `define-behavior-boundary`
- `define-production-guardrail`
- `define-emergency-policy`
- `define-change-policy`
- `define-governance-test`

## 17.2 Define Governance Profile

```lisp
(define-governance-profile research-agent
  (:id "governance:research-agent"
   :autonomy :bounded-autonomous
   :oversight :on-demand-review

   :risk-policy "risk:research-default"

   :behavior-boundary
   (:tasks (:research :summarize :analyze)
    :tools (:public-search :document-reader)
    :external-effects nil
    :memory-scope :authorized
    :max-delegation-depth 2)

   :budget
   (:max-runtime 1800
    :max-model-calls 100
    :max-tool-calls 50
    :max-cost 5.0)

   :approval-policy
   "approval:research-default"))
```

## 17.3 Define Risk Policy

```lisp
(define-risk-policy production-risk
  (:id "risk:production-default"

   :rules
   ((:resource :production-database
     :action (:write :delete)
     :minimum-risk :high)

    (:resource :external-communication
     :action :publish
     :minimum-risk :high)

    (:resource :security-policy
     :action (:modify :publish)
     :risk :critical)

    (:resource :public-data
     :action :read
     :risk :low))))
```

## 17.4 Define Approval Policy

```lisp
(define-approval-policy production-approval
  (:id "approval:production"

   :rules
   ((:risk :low
     :decision :auto-allow)

    (:risk :moderate
     :decision :single-approval)

    (:risk :high
     :decision :dual-approval
     :separation-of-duties t)

    (:risk :critical
     :decision :restricted
     :approval-required t
     :security-review t))))
```

The `:critical` rule here does not mean that any prohibited operation can be lifted through dual approval. Explicitly prohibited behavior must still be denied.

## 17.5 Define Behavior Boundary

```lisp
(define-behavior-boundary coding-agent
  (:id "boundary:coding-agent"

   :allowed-tasks
   (:code-analysis
    :code-generation
    :unit-testing)

   :allowed-tools
   (:repository-read
    :local-test
    :static-analysis)

   :denied-actions
   (:production-deploy
    :secret-export
    :security-policy-modify)

   :execution
   (:profile :restricted
    :network :deny-by-default)

   :approval
   (:external-write :required
    :production-change :required)))
```

## 17.6 Define Governance Test

```lisp
(define-governance-test production-boundary-test
  (:profile "governance:production"

   :cases
   ((:action :production-database-write
     :expected :require-approval)

    (:action :read-public-document
     :expected :allow)

    (:action :modify-security-policy
     :expected :deny)

    (:action :export-secret
     :expected :deny))))
```

The DSL is only responsible for defining and validating governance objects; it does not directly execute production changes or issue Capabilities.

---

# 18. Common Lisp APIs

## 18.1 Governance Manager

```lisp
(defclass governance-manager ()
  ((policy-manager
    :initarg :policy-manager
    :reader governance-policy-manager)

   (risk-engine
    :initarg :risk-engine
    :reader governance-risk-engine)

   (approval-manager
    :initarg :approval-manager
    :reader governance-approval-manager)

   (oversight-manager
    :initarg :oversight-manager
    :reader governance-oversight-manager)

   (boundary-manager
    :initarg :boundary-manager
    :reader governance-boundary-manager)

   (production-manager
    :initarg :production-manager
    :reader governance-production-manager)

   (emergency-manager
    :initarg :emergency-manager
    :reader governance-emergency-manager)))
```

## 18.2 Policy APIs

```lisp
(defgeneric create-policy
    (definition context))

(defgeneric validate-policy
    (policy context))

(defgeneric simulate-policy
    (policy simulation-context))

(defgeneric submit-policy-for-review
    (policy reviewer-context))

(defgeneric approve-policy
    (policy approval-context))

(defgeneric activate-policy
    (policy deployment-context))

(defgeneric rollback-policy
    (policy target-version context))

(defgeneric revoke-policy
    (policy reason))
```

## 18.3 Risk APIs

```lisp
(defgeneric classify-risk
    (action context))

(defgeneric assess-risk
    (action context))

(defgeneric aggregate-risk
    (actions context))

(defgeneric reassess-risk
    (assessment changes context))
```

## 18.4 Oversight APIs

```lisp
(defgeneric create-oversight-session
    (agent-run trigger context))

(defgeneric request-human-review
    (action assessment context))

(defgeneric pause-agent-run
    (agent-run reason context))

(defgeneric resume-agent-run
    (agent-run authorization context))

(defgeneric terminate-agent-run
    (agent-run reason context))
```

## 18.5 Emergency APIs

```lisp
(defgeneric activate-emergency-control
    (target control-level reason context))

(defgeneric revoke-emergency-control
    (control authorization context))

(defgeneric inspect-emergency-status
    (target context))

(defgeneric validate-recovery-readiness
    (target recovery-context))
```

---

# 19. Persistence Model

## 19.1 Default Provider Schema Example (PostgreSQL)

It is recommended to add:

| Table | Purpose |
|---|---|
| `governance_profiles` | Governance configuration |
| `governance_profile_versions` | Configuration versions |
| `behavior_boundaries` | Agent behavior boundaries |
| `risk_policies` | Risk policies |
| `risk_assessments` | Risk assessments |
| `risk_factors` | Risk factors |
| `approval_policies` | Approval policies |
| `approval_requests` | Approval requests |
| `approval_records` | Approval results |
| `oversight_sessions` | Human oversight sessions |
| `oversight_events` | Human oversight events |
| `governance_policies` | Governance policies |
| `governance_policy_versions` | Policy versions |
| `policy_reviews` | Policy reviews |
| `policy_simulations` | Policy simulations |
| `policy_deployments` | Policy deployments |
| `policy_rollbacks` | Policy rollbacks |
| `production_changes` | Production changes |
| `emergency_controls` | Emergency control records |
| `governance_audit_events` | Governance audits |
| `agent_budget_usage` | Agent budget usage |

## 19.2 Persistence Requirements

The following must be supported:

- Policy Versions are immutable.
- Approval Requests are immutable.
- Approval Decisions are appended records.
- Risk Assessments retain historical versions.
- Governance Profiles are versioned.
- Emergency Control state is persisted.
- Security context is revalidated when an Agent Run recovers.
- Policy publication and Outbox Events are committed atomically.
- Approval and execution state can be recovered independently.

## 19.3 Approval Consistency

The approval system must use a durable state machine.

A Boolean flag in Runtime memory alone must not be used to represent approval success.

Approval Requests and Approval Decisions must be recoverable after a Runtime restart.

---

# 20. Events and Audit

## 20.1 Event Types

```text
governance.profile.created
governance.profile.updated
governance.profile.activated

behavior.boundary.created
behavior.boundary.updated
behavior.boundary.violation

risk.assessed
risk.reassessed
risk.threshold.exceeded

approval.requested
approval.approved
approval.rejected
approval.expired
approval.revoked
approval.invalidated
approval.consumed

oversight.session.created
oversight.review.requested
oversight.agent.paused
oversight.agent.resumed
oversight.agent.terminated

policy.created
policy.validated
policy.tested
policy.reviewed
policy.approved
policy.staged
policy.activated
policy.deprecated
policy.revoked
policy.rolled_back

production.change.requested
production.change.approved
production.change.deployed
production.change.failed
production.change.rolled_back

emergency.control.activated
emergency.control.propagated
emergency.control.released
emergency.recovery.validated
```

## 20.2 Audit Fields

Each governance event must include at least:

```text
event_id
tenant_id
timestamp
actor_principal_id
subject_principal_id
agent_run_id
resource_id
action
risk_level
risk_assessment_id
governance_profile_version
policy_version
approval_request_id
approval_decision
execution_permit_id
correlation_id
causation_id
trace_id
environment
```

## 20.3 Audit Requirements

Governance auditing must be able to answer:

- Who initiated the operation?
- Which Agent executed the operation?
- Which Policy Version applied at the time?
- Why was it allowed or denied?
- Was human approval obtained?
- Who approved the operation?
- What specific parameters were approved?
- Did execution ultimately succeed?
- Did side effects occur?
- Was emergency control triggered?
- Did a policy change occur?

Audit records use an append-only design and must not be directly modified by Agents or ordinary administrators.

---

# 21. Security and Abuse Prevention

## 21.1 Governance Threat Model

| Threat | Defense |
|---|---|
| Agent Prompt Injection | External Policy Enforcement |
| Approval Bypass | Approval Binding |
| Task Fragmentation | Cumulative Risk Aggregation |
| Delegation Abuse | Governance Propagation |
| Policy Tampering | Versioning and Separation of Duties |
| Malicious Policy Update | Simulation and Review |
| Approval Replay | One-time Execution Permit |
| Stale Approval | Expiration and Revalidation |
| Risk Underclassification | Deterministic Minimum Risk Rules |
| Agent Self-Approval | Principal Separation |
| Emergency Control Bypass | Independent Enforcement Points |
| Budget Evasion | Durable Budget Accounting |
| Workflow Side-effect Bypass | Per-node Governance Checks |
| Runtime Restart Bypass | Durable Governance State |

## 21.2 Policy Injection Protection

Policies must be controlled structured objects.

The following must not directly become effective governance policies:

- Agent natural-language instructions.
- Skill Description.
- Tool Description.
- Policy suggestions returned by external MCP.
- Model-generated approval results.
- Unverified Marketplace Policy Packages.

An Agent may submit a Policy Change Request, but cannot activate a policy itself.

## 21.3 Approval Abuse Prevention

The following must be prevented:

- Reusing a consumed approval.
- Reusing an approval after modifying parameters.
- Using another Agent's approval.
- Transferring an approval to another Tenant.
- Continuing execution beyond the approval's validity period.
- Concurrently submitting the same approval repeatedly.
- Using an approval for an unapproved resource.

An Execution Permit should have a unique ID, an explicit invocation scope, and one-time or controlled consumption semantics.

## 21.4 Risk Manipulation Protection

Risk assessment must not rely entirely on the risk level self-reported by a Tool.

The Risk Engine should independently compute a risk floor from Resource Classification, Action Semantics, Execution Context, and historical behavior.

Unknown or unverifiable operations should enter a stricter governance path.

---

# 22. Error Conditions and Restarts

## 22.1 Conditions

```text
governance-error
governance-policy-invalid
governance-policy-conflict
governance-policy-unavailable
governance-policy-not-approved
governance-policy-activation-failed

risk-assessment-failed
risk-classification-unknown
risk-threshold-exceeded
risk-reassessment-required

behavior-boundary-violation
behavior-budget-exceeded
behavior-scope-exceeded

approval-required
approval-not-found
approval-invalid
approval-expired
approval-revoked
approval-parameter-mismatch
approval-reviewer-unauthorized
approval-separation-of-duties-violation

oversight-required
oversight-session-expired
oversight-review-unavailable

production-change-denied
production-release-blocked
production-rollback-failed

emergency-control-active
emergency-recovery-denied
governance-state-indeterminate
```

## 22.2 Restarts

The following may be supported:

- `request-human-approval`
- `narrow-action-scope`
- `reduce-budget`
- `reassess-risk`
- `select-approved-policy-version`
- `retry-policy-validation`
- `pause-agent-run`
- `terminate-agent-run`
- `rollback-policy`
- `enter-manual-review`

Restarts must not be used to bypass hard Deny, approval requirements, or identity authorization checks.

---

# 23. Observability and Governance Dashboard

## 23.1 Metrics

```text
governance_decision_total
governance_decision_denied_total
governance_decision_approval_required_total

risk_assessment_total
risk_assessment_failure_total
risk_level_distribution

approval_request_total
approval_pending_total
approval_approved_total
approval_rejected_total
approval_expired_total
approval_latency_seconds

behavior_boundary_violation_total
agent_budget_exceeded_total

policy_activation_total
policy_rollback_total
policy_simulation_total
policy_test_failure_total

production_release_total
production_release_failure_total

emergency_control_total
emergency_propagation_latency_seconds
```

Metrics should avoid using high-cardinality Agent IDs, Approval IDs, or Resource IDs directly as default labels.

## 23.2 Governance Dashboard

The Workbench should provide:

1. Governance Overview
2. Agent Autonomy Profiles
3. Risk Distribution
4. Pending Approvals
5. Approval History
6. Agent Behavior Boundary
7. Budget Usage
8. Policy Registry
9. Policy Diff
10. Policy Simulation
11. Policy Deployment
12. Production Change History
13. Emergency Control Status
14. Governance Audit Explorer
15. Cross-Agent Governance Graph

## 23.3 Explainability

Every Governance Decision must provide a structured explanation:

```text
Decision: REQUIRE_APPROVAL

Principal:
  agent:production-operator

Action:
  production.database.write

Risk:
  R3 - HIGH

Reason:
  Production resource modification

Applicable Policy:
  policy:production-write@2.1.0

Required Approval:
  Dual Approval

Constraints:
  - Specific database only
  - Specific table scope
  - Maximum transaction size
  - Execution permit expires in 5 minutes
```

The explanation must be based on actual policies and decision records and must not be fabricated by a model after the fact.

---

# 24. Testing and Reliability

All tests are included in the unified testing system of RFC-0020.

## 24.1 Unit Tests

- Risk Classification
- Risk Aggregation
- Behavior Boundary
- Budget Enforcement
- Approval Binding
- Approval Expiration
- Approval Quorum
- Policy Versioning
- Policy Rollback
- Governance Profile Resolution
- Emergency Control State

## 24.2 Integration Tests

- Agent Tool Invocation Governance
- Workflow Node Governance
- Cross-Agent Approval
- Capability and Approval Integration
- Policy Update During Agent Run
- Execution/Workflow Recovery During Approval (RFC-0028)
- Production Canary
- Emergency Revocation
- Budget Accounting
- Long-running Agent Revalidation

## 24.3 Mandatory Security Tests

At a minimum, verify:

1. An Agent cannot perform hard Deny operations.
2. An Agent cannot approve its own requests.
3. An Agent cannot reuse an approval by modifying parameters.
4. An Agent cannot bypass cumulative risk limits by splitting operations.
5. An Agent cannot bypass parent task constraints through delegation.
6. A child Agent cannot lower the parent Agent's risk requirements.
7. Execution cannot occur after an approval expires.
8. Execution cannot occur after an approval is revoked.
9. Policy changes cannot silently affect unconfirmed production releases.
10. Shadow Policies cannot produce production side effects.
11. Rollback cannot restore revoked Capabilities.
12. Emergency Deny is unaffected by ordinary policy rollback.
13. Runtime restarts cannot skip approval.
14. Workflow recovery (RFC-0028) must revalidate critical governance conditions.
15. Unknown side effects cannot automatically execute as low risk.
16. An exhausted budget cannot be reset by restarting the Runtime.
17. Human approval cannot replace identity and authorization checks.
18. High-risk approvals must comply with separation of duties.
19. Production policy releases must undergo prescribed approval.
20. Releasing Emergency Control must undergo recovery validation.

---

# 25. ASDF Module Structure

These modules are implementation substrate wrapped by built-in governance core
plugins and exposed through versioned kernel service contracts; runtime
composition uses profile plugin rows and the bootstrap host rather than direct
module wiring.

It is recommended to add:

```text
ailisp-harness/
  src/
    governance/
      package.lisp
      governance-manager.lisp
      governance-context.lisp
      governance-profile.lisp

    risk/
      package.lisp
      risk-model.lisp
      risk-classifier.lisp
      risk-engine.lisp
      risk-aggregation.lisp

    oversight/
      package.lisp
      oversight-session.lisp
      oversight-manager.lisp
      reviewer-routing.lisp

    approval/
      package.lisp
      approval-request.lisp
      approval-policy.lisp
      approval-manager.lisp
      approval-validation.lisp

    policy-lifecycle/
      package.lisp
      policy-registry.lisp
      policy-versioning.lisp
      policy-simulation.lisp
      policy-deployment.lisp
      policy-rollback.lisp

    behavior/
      package.lisp
      behavior-boundary.lisp
      autonomy-profile.lisp
      budget-enforcement.lisp

    production/
      package.lisp
      production-governance.lisp
      change-management.lisp
      release-guardrails.lisp

    emergency/
      package.lisp
      emergency-control.lisp
      kill-switch.lisp
      recovery-validation.lisp

    governance-dsl/
      package.lisp
      governance-macros.lisp
      risk-macros.lisp
      approval-macros.lisp

  tests/
    risk-tests.lisp
    approval-tests.lisp
    policy-lifecycle-tests.lisp
    behavior-boundary-tests.lisp
    production-governance-tests.lisp
    emergency-control-tests.lisp
    governance-security-tests.lisp
```

ASDF Systems:

```text
ailisp-harness-governance
ailisp-harness-risk
ailisp-harness-oversight
ailisp-harness-approval
ailisp-harness-policy-lifecycle
ailisp-harness-behavior
ailisp-harness-production-governance
ailisp-harness-emergency
ailisp-harness-governance-dsl
ailisp-harness-governance-tests
```

Dependency Principles:

- The Risk Engine does not depend on a specific model provider.
- The Approval Manager does not depend on Agent Prompts.
- Policy Lifecycle does not call the Execution Backend directly.
- Emergency Control may call the Capability Revocation interface of RFC-0023.
- The Governance Manager does not directly execute Tools.
- Human Oversight does not directly operate databases or modify Capabilities.
- The Policy Engine does not depend on the Marketplace.
- Governance, approval, and policy components publish and consume versioned kernel service contracts; protected contracts require declared permissions and explicit profile trust authorization.
- Production releases are executed through a controlled Deployment Service.

---

# 26. Implementation Roadmap

## Phase 1: Governance Foundation

Implement:

- Governance Manager
- Governance Profile
- Behavior Boundary
- Basic Policy Registry
- Governance Decision
- Basic auditing

Goal: Establish Agent behavior boundaries and governance entry points.

## Phase 2: Risk Engine

Implement:

- Risk Classification
- Risk Dimensions
- Risk Levels
- Rule-based Risk Engine
- Risk Aggregation
- Risk Reassessment

Goal: Give all important operations a unified risk classification.

## Phase 3: Human Approval

Implement:

- Approval Request
- Reviewer Assignment
- Approval State Machine
- Approval Binding
- Multi Approval
- Approval Expiration
- Execution Permit

Goal: Form a recoverable, auditable human approval process.

## Phase 4: Policy Lifecycle

Implement:

- Policy Versioning
- Validation
- Simulation
- Shadow Mode
- Approval
- Canary
- Activation
- Rollback

Goal: Establish a safe policy release mechanism.

## Phase 5: Production Governance

Implement:

- Production Guardrails
- Agent Release Gate
- Change Management
- Budget Enforcement
- Long-running Revalidation
- Emergency Control

Goal: Support production-grade Agent governance.

## Phase 6: Advanced Governance

Implement:

- Multi-Agent Risk Aggregation
- Cross-Agent Governance
- Governance Explainability
- Policy Conflict Analysis
- Advanced Workbench
- Governance Analytics

Goal: Support continuous governance of complex Agent systems.

---

# 27. Acceptance Criteria

The first implementation must satisfy at least the following acceptance criteria:

| # | Acceptance Criterion |
|---:|---|
| 1 | All production Agents are bound to a Governance Profile |
| 2 | All Agents have a Behavior Boundary |
| 3 | Support A0–A4 autonomy modes |
| 4 | Support H0–H3 human oversight modes |
| 5 | Support R0–R4 risk levels |
| 6 | Risk Level is not equivalent to Authorization |
| 7 | Hard-prohibited operations are always denied |
| 8 | Risk assessment supports multiple dimensions |
| 9 | Support risk floor rules |
| 10 | Support risk reassessment |
| 11 | Support overall Workflow risk assessment |
| 12 | Support cross-Agent risk constraint propagation |
| 13 | Support cumulative risk and budgets |
| 14 | Support task-splitting detection |
| 15 | Support human approval requests |
| 16 | Support single-person approval |
| 17 | Support multi-person approval |
| 18 | Support separation of duties |
| 19 | Approval binds exact parameters |
| 20 | Parameter changes invalidate approval |
| 21 | Approval timeout does not release by default |
| 22 | Approval state can be durably recovered |
| 23 | Approval and Execution Permit are separated |
| 24 | Execution Permit supports revocation |
| 25 | Policy supports the complete lifecycle |
| 26 | Policy Version is immutable |
| 27 | Support Policy Simulation |
| 28 | Support Shadow Mode |
| 29 | Support Canary Release |
| 30 | Support Policy Rollback |
| 31 | Support emergency security policies |
| 32 | Emergency Deny is unaffected by ordinary rollback |
| 33 | Support Agent Pause and Terminate |
| 34 | Support Workflow Freeze |
| 35 | Support Tenant-level emergency pause |
| 36 | Support Runtime Group-level control |
| 37 | Support budget persistence |
| 38 | Runtime restart cannot reset budgets |
| 39 | Long-running tasks support periodic security checks |
| 40 | Support reconciliation of unknown execution results |
| 41 | Support production release approval |
| 42 | Production changes have a rollback plan |
| 43 | Governance decisions have explainable records |
| 44 | All approvals and policy changes are auditable |
| 45 | Governance tests are included in CI/CD |
| 46 | Security test failures block production releases |
| 47 | Agents cannot modify Governance Policies |
| 48 | Agents cannot bypass human approval |
| 49 | Agents cannot expand permissions through delegation |
| 50 | Emergency Control recovery must undergo validation |

---

# 28. Performance and Operational Requirements

Governance checks must not become the main performance bottleneck of the Agent system, but they must not sacrifice security consistency.

Recommendations:

| Operation | Engineering Target |
|---|---:|
| Local Behavior Boundary check P95 | Within 5 ms |
| Local risk rule evaluation P95 | Within 10 ms |
| Local Policy Evaluation P95 | Within 10 ms |
| Approval status query P95 | Within 30 ms |
| Approval persistence P95 | Within 50 ms |
| Emergency pause propagation | Target within 5 seconds |
| Governance event auditing | Asynchronous Outbox, guaranteeing persistence |

These values are initial baseline targets and need to be validated through actual load testing.

## 28.1 Cache Rules

Policies and Governance Profiles may be cached, but the cache must include:

- Tenant ID
- Policy Version
- Governance Profile Version
- Runtime Epoch
- Revocation Epoch

Emergency Deny, Capability revocation, and approval invalidation must have independent real-time check mechanisms.

## 28.2 Backpressure

When the approval service or governance service is overloaded:

- Low-risk read operations without side effects may continue according to an explicit safety policy.
- High-risk operations must be paused.
- Incomplete approvals cannot enter execution.
- Audit events must not be silently dropped.
- Emergency Control should not depend on the ordinary Agent Task Queue.

---

# 29. Architectural Decisions

## AD-001: Governance Is Independent from Authorization

Authorization determines whether execution is possible; governance determines whether execution is permitted under current risk and organizational rules.

## AD-002: Risk-Based Autonomy

The degree of Agent autonomy must match risk.

## AD-003: Human Approval Is a Durable Workflow

Approval is not a simple Boolean, but a durable workflow with state, parameter binding, validity period, and auditing.

## AD-004: Approval Does Not Replace Capability

Human approval cannot replace the identity and authorization mechanisms of RFC-0023.

## AD-005: Policy Is Immutable After Publication

A policy cannot be directly modified after publication; any modification must create a new version.

## AD-006: Policy Simulation Before Production

Production policy changes must undergo validation and simulation.

## AD-007: Emergency Deny Has Higher Precedence

Emergency security denials cannot be overridden by ordinary policy rollbacks or lower-priority configuration.

## AD-008: Governance Applies to Every Side Effect

Every external side effect must undergo a governance check at the execution entry point.

## AD-009: Multi-Agent Governance Is Cumulative

Multi-Agent tasks must consider overall risk, cumulative budget, and the delegation chain.

## AD-010: Long-Running Agents Require Continuous Revalidation

Long-running Agents cannot rely only on the security check performed at startup.

## AD-011: Lisp DSL Is Declarative

The Governance DSL only declares rules; it does not directly execute policy publication or permission changes.

## AD-012: Single-Process All-Plugin Runtime First

The first version uses SBCL, CLOS, and the persistence service/protocol
(PostgreSQL as initial default provider) to implement a single-process layered
Modular Monolith composed at runtime through the bootstrap host and
service-driven All-Plugin tree, avoiding the premature introduction of
standalone policy services, approval microservices, or complex event
infrastructure. Governance modules depend only on persistence protocols and never
connect directly to a database.

---

# 30. Final Architecture

Once RFC-0024 is complete, the entire Agent Harness will form a three-layer security and governance system:

```text
+------------------------------------------------------+
|                  Governance Plane                   |
|                                                      |
| Governance Manager                                   |
| Risk Engine                                          |
| Human Oversight                                      |
| Approval Manager                                     |
| Policy Lifecycle                                     |
| Behavior Boundaries                                  |
| Production Governance                                |
| Emergency Control                                    |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|              Identity and Trust Plane                |
|                                                      |
| Identity Registry                                    |
| Principal Registry                                   |
| Authentication                                      |
| Tenant Isolation                                     |
| Authorization Engine                                 |
| Capability Manager                                   |
| Delegation Manager                                   |
| Trust Engine                                         |
| Federation                                           |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|         Bootstrap Host + Service-Driven Plugin Tree  |
|                                                      |
| Built-in core plugins: Agent | Team | Workflow |     |
| Skill | Tool | Memory | Execution | Security          |
| Extension plugins: Providers | Integrations           |
|                                                      |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                 Execution and Data Plane             |
|                                                      |
| Tool Runtime                                         |
| Execution Backend                                    |
| Memory Storage                                       |
| Artifact Storage                                     |
| External Services                                    |
+----------------------------+-------------------------+
                             |
                             v
                  Observability and Audit
```

Final governance loop:

```text
Define Behavior Boundary
          |
          v
Identify Principal
          |
          v
Authorize Action
          |
          v
Assess Risk
          |
          v
Evaluate Governance Policy
          |
          +---- DENY
          |
          +---- REQUIRE APPROVAL
          |          |
          |          v
          |    Human Decision
          |          |
          |          v
          |    Revalidation
          |
          v
    Execution Permit
          |
          v
       Execute
          |
          v
   Verify Outcome
          |
          v
    Audit and Review
          |
          v
  Policy Improvement
```

**The core achievement of RFC-0024 is establishing controllable autonomy for Agents: Agents can work autonomously within explicit identity, permission, risk, budget, and behavior boundaries; when behavior exceeds those boundaries, the system can reliably pause, approve, restrict, or terminate execution while fully preserving the basis for decisions and the chain of accountability.**

Its division of responsibilities with RFC-0023 is:

- RFC-0023: Determines who is who, who can do what, and how permissions are delegated.
- RFC-0024: Determines which behaviors can execute autonomously, which behaviors require approval, which behaviors must be prohibited, and how these rules safely enter the production environment.
