# RFC-0023: Agent Identity, Authorization and Trust Management

| Field | Value |
| --- | --- |
| RFC | 0023 |
| Title | Agent Identity, Authorization and Trust Management |
| Status | Accepted |
| Implementation | Refactored |
| Category | Identity / Authorization / Trust |
| Version | 0.1.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0008, RFC-0009, RFC-0010, RFC-0015 |
| Related RFCs | RFC-0001, RFC-0006, RFC-0007, RFC-0011, RFC-0012, RFC-0013, RFC-0014, RFC-0016, RFC-0017, RFC-0019, RFC-0020, RFC-0021, RFC-0022, RFC-0025, RFC-0029, RFC-0030 |
| Created | 2026-12-22 |
| Scope | Common Lisp-native Agent Harness |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |
| Core Modules | Identity, Authorization, Trust, Tenant, Delegation, Governance |

---

# 1. Abstract

This RFC defines a unified identity, authorization, and trust management system for the Agent Harness, addressing subject identification, permission control, and accountability in multi-agent, multi-tenant, cross-plugin, cross-runtime, cross-execution-environment, and cross-organization collaboration scenarios.

As Agent systems evolve from single-agent tool invocation to multi-Agent collaboration, dynamic task delegation, Skill composition, and external capability integration, traditional authorization models centered on user identity or API keys are no longer sufficient to describe complex Agent execution relationships.

The system must be able to answer the following questions:

1. Who is the subject currently performing the operation?
2. Which user, tenant, or parent Agent is the Agent acting on behalf of?
3. Where do the permissions obtained by the Agent come from?
4. Can an Agent delegate permissions to other Agents?
5. Are a child Agent's permissions constrained by the parent Agent and the original user's authorization?
6. Can one Agent access another Agent's Memory, Tools, Skills, and Artifacts?
7. How is identity and resource isolation implemented between different tenants?
8. How should trust relationships be established with external Agents, Plugins, Tool Providers, and Marketplace Publishers?
9. When an Agent identity is revoked, a tenant is disabled, or permissions change, how should in-progress tasks be handled?
10. How is every authorization decision, delegation, and cross-Agent access audited?

This RFC establishes the following unified model:

- **Identity**: Identifies subjects such as users, Agents, Runtimes, Plugins, Tool Providers, and external services.
- **Principal**: A security subject participating in authorization decisions.
- **Tenant**: Defines the boundary for data and resource isolation.
- **Authorization**: Determines whether a subject is permitted to perform a specific operation.
- **Capability**: Expresses a finite set of authorized operations.
- **Delegation**: Allows a subject to delegate a subset of its permissions to another subject within a restricted scope.
- **Trust**: Evaluates the trustworthiness of subjects, issuers, packages, services, and execution environments.
- **Governance**: Manages identity lifecycle, authorization policies, trust policies, and cross-Agent collaboration rules.

Core principle:

> Identity proves who the subject is; authorization determines what the subject can do; trust determines under what conditions the system accepts the subject and its behavior; and delegation determines how permissions are transferred in a constrained manner between subjects.

An Agent cannot declare its own identity, create permissions, elevate its trust level, or expand its delegation scope.

**0.6.0 implementation status (identity/trust scope):** RFC-0023 is
**Refactored** for the 0.6.0 identity/trust release-train scope. The
identity/principal/agent/workload/credential-reference/tenant/delegation/trust/
federation substrate, validated security inputs and policy-callback
composition, revocation epochs/cache keys, kill-switch cascades, agent handoff
authorization, authorization decision traces, and append-only hash-chained
security audit logs are implemented and covered by acceptance tests
(`t/identity/identity-acceptance-tests.lisp`,
`t/identity/identity-b3-security-tests.lisp`,
`t/security/audit-log-tests.lisp`). Phase 6 workbench visualization/policy
simulation and the RFC-0024 governance/policy-lifecycle responsibilities remain
with RFC-0024 and later workbench milestones.

**Ownership boundary:** RFC-0023 is the sole normative owner of identity, Principal, authentication, authorization decisions, `auth-capability` issuance/validation/delegation/revocation, Tenant, Trust, security policy decisions, and the Security Manager coordination entry point. RFC-0012 owns execution backends/profiles/isolation and consumes RFC-0023 authorization decisions and `auth-capability` contracts; RFC-0024 owns governance, risk, human approval, and policy lifecycle; RFC-0030 owns production isolation levels and providers. RFC-0012 and RFC-0030 MUST NOT define a second authorization engine, capability issuance API, or capability model.

---

# 2. Motivation

## 2.1 Problems Faced by Existing Agent Architectures

Existing Harness infrastructure includes Agent Runtime, Tools, Plugins, Memory, Workflow, Execution, Skills, and the Marketplace.

However, these modules require a unified security subject system.

For example:

```text
Human User
    |
    v
Tenant
    |
    v
Agent A
    |
    +---- Skill: Research
    |
    +---- Tool: Web Search
    |
    +---- Delegate Task
              |
              v
           Agent B
              |
              +---- Skill: Data Analysis
              |
              +---- Tool: Python Execution
```

There are multiple distinct security subjects here:

- Human User
- Tenant
- Agent A
- Agent B
- Tool Provider
- Execution Backend
- Plugin
- External MCP Server

Without a unified identity and authorization system, the following problems are likely to arise:

| Problem | Risk |
|---|---|
| Agents use shared API keys | The actual calling subject cannot be accurately identified |
| Child Agents inherit all permissions of parent Agents | Permission sprawl and privilege escalation |
| Agents identify other Agents by name alone | Identity spoofing |
| Multiple tenants share a Registry | Cross-tenant information leakage |
| A Skill automatically receives a permission simply by declaring that it needs it | Self-authorization |
| External MCP Servers are not identity-verified | Malicious service impersonation |
| Agents share Memory with one another | Unauthorized data access |
| Existing Tokens remain valid after permissions are revoked | Ineffective revocation |
| Agents use a user's identity to call external services | Proxy identity confusion |
| Agents declare their own trust levels | Trust model failure |

## 2.2 Design Goals

Establish a unified Identity and Trust Plane:

```text
                 Human / External User
                          |
                          v
                 Identity Provider
                          |
                          v
                 Identity Registry
                          |
                          v
                   Principal Model
                          |
              +-----------+-----------+
              |                       |
              v                       v
       Authorization Engine     Trust Engine
              |                       |
              +-----------+-----------+
                          |
                          v
                 Capability Manager
                          |
                          v
                  Delegation Manager
                          |
                          v
                   Agent Runtime
                          |
          +---------------+---------------+
          |               |               |
          v               v               v
        Agent           Tool           Workflow
          |
          v
      Child Agent
```

## 2.3 Non-Goals

This RFC does not redefine:

- Agent Loop and Agent lifecycle: RFC-0009.
- Plugin packaging and Plugin Manager implementation: RFC-0008; plugin lifecycle semantics: RFC-0003.
- Multi-Agent orchestration and collaboration protocols: RFC-0011.
- Execution Sandbox and execution isolation: RFC-0012.
- Memory data model: RFC-0013.
- Definition DSL: RFC-0014.
- Persistence storage substrate: RFC-0015; execution checkpoint/undo/recovery semantics: RFC-0028.
- Workflow execution semantics: RFC-0021.
- Skill and Tool Marketplace: RFC-0022.

This RFC provides these modules with unified identity, authorization, trust, and tenant governance interfaces.

---

# 3. Terminology

## 3.1 Identity

Identity is the identity record used in the system to uniquely identify an entity.

Identity itself does not represent any permissions.

For example:

```text
agent:researcher-001
user:alice
tenant:acme
runtime:production-01
plugin:github-integration
tool-provider:github-mcp
```

## 3.2 Principal

A Principal is a subject that the authorization system can recognize and that participates in permission decisions.

A Principal can be:

- Human User
- Agent
- Service
- Plugin
- Tool Provider
- Runtime
- External Agent
- System Process

Identity describes the entity's identity, while Principal describes the security authorization subject.

An entity can have multiple identity contexts, but each security operation must explicitly specify the current Principal.

## 3.3 Subject

Subject is the Principal that actually initiates the operation in the current request.

For example:

```text
Subject = Agent B
```

## 3.4 Actor

Actor is the subject that directly executes the operation.

For example:

Agent A delegates to Agent B to invoke Tool C:

```text
Original Actor = Agent A
Current Actor  = Agent B
Tool Executor  = Tool C
```

Actor and Subject are not necessarily the same.

## 3.5 Delegator / Delegate

- Delegator: The party granting the delegation.
- Delegate: The party accepting the delegation.

## 3.6 Resource

Resources that require access control include:

- Agent
- Tool
- Skill
- Workflow
- Memory
- Artifact
- File
- Database
- Runtime
- Plugin
- External API
- Tenant Resource

## 3.7 Capability

A Capability is an authorized capability credential with a defined scope and constraints.

A Capability is neither a permission requirement declaration nor an ordinary string label.

## 3.8 Trust

Trust represents the trust judgment formed by the system based on identity verification, origin, historical behavior, signatures, policies, and security assessments.

Trust is not equivalent to Authorization.

Even if an Agent's identity is trustworthy, that does not mean it is authorized to access all resources.

---

# 4. Design Principles

## 4.1 Identity Is Not Authority

Successful identity verification does not mean that access to a resource has been granted.

```text
Authentication != Authorization
```

## 4.2 Agent Is a First-Class Principal

An Agent must have an independent, stable, auditable identity.

The following must not be used alone:

- Agent Name
- Display Name
- Identity claims in a Prompt
- Runtime in-memory object address

as a security identity.

## 4.3 Least Privilege

Deny by default, authorize on demand.

An Agent receives only the minimum permissions necessary to complete the current task.

## 4.4 No Self-Authorization

An Agent must not:

- Create Capabilities on its own.
- Modify its own Trust Level.
- Elevate its own permissions.
- Modify authorization policies.
- Bypass the Security Manager.
- Delegate unauthorized permissions to child Agents.

## 4.5 Delegation Cannot Escalate Privilege

Delegation cannot expand the original authorization scope.

## 4.6 Tenant Isolation by Default

Different Tenants are fully isolated by default.

Cross-tenant access must have explicit authorization and audit records.

## 4.7 Trust Is Contextual

Trust judgments must combine:

- Subject identity
- Identity verification method
- Origin
- Resource type
- Operation type
- Execution environment
- Time
- Risk level
- Historical behavior
- Current security policy

A single permanent global trust score cannot be used simplistically.

## 4.8 Revocation Must Be Enforceable

Identities, permissions, delegations, and trust relationships must support revocation.

## 4.9 Policy Is Separate from Agent Instructions

Agent Prompts, Skill Instructions, Tool Descriptions, and external inputs must not override security policies.

## 4.10 Auditability

Every identity verification, authorization decision, permission delegation, cross-tenant access, and trust state change must be traceable.

---

# 5. Architecture

Under the All-Plugin Architecture (RFC-0008), identity,
authorization, trust, tenant, delegation, and governance capabilities are
provided by built-in core plugins and protected service contracts, principally
`:core/security-manager` (security, policy, approval, capability, and audit
contracts) plus the identity and trust service contracts defined by this RFC. External identity providers
and federation adapters are extension plugins. Kernel, platform, foundation,
protocol libraries, and the bootstrap host are non-plugin infrastructure;
consumers resolve security service contracts through scoped kernel lookups and
MUST NOT construct concrete implementations directly.

## 5.1 Identity and Trust Plane

The Identity and Trust Plane is the unified security control layer of the entire Agent Harness.

```text
+------------------------------------------------------+
|                  Agent Applications                  |
|                                                      |
| Agent Runtime | Workflow | Skills | Tools | Plugins  |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                Identity and Trust Plane              |
|                                                      |
|  +----------------+     +-------------------------+  |
|  | Identity       |     | Principal Registry      |  |
|  | Registry       |     |                         |  |
|  +----------------+     +-------------------------+  |
|                                                      |
|  +----------------+     +-------------------------+  |
|  | Authentication |     | Tenant Manager          |  |
|  | Manager        |     |                         |  |
|  +----------------+     +-------------------------+  |
|                                                      |
|  +----------------+     +-------------------------+  |
|  | Authorization  |     | Trust Engine             |  |
|  | Engine         |     |                         |  |
|  +----------------+     +-------------------------+  |
|                                                      |
|  +----------------+     +-------------------------+  |
|  | Delegation     |     | Capability Manager       |  |
|  | Manager        |     |                         |  |
|  +----------------+     +-------------------------+  |
|                                                      |
|  +------------------------------------------------+  |
|  | Policy Administration and Governance           |  |
|  +------------------------------------------------+  |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                Security Enforcement                  |
|                                                      |
| Tool Runtime | Memory | Execution | Artifact | API   |
+------------------------------------------------------+
```

## 5.2 Core Components

| Component | Responsibilities |
|---|---|
| Identity Registry | Identity creation, lookup, update, revocation |
| Principal Registry | Unified security subject management |
| Authentication Manager | Identity credential verification |
| Tenant Manager | Tenant boundaries and membership |
| Authorization Engine | Authorization decisions |
| Policy Registry | Policy storage and version management |
| Trust Engine | Trust evaluation and risk assessment |
| Delegation Manager | Permission delegation and delegation chain management |
| Capability Manager | Capability issuance, validation, and revocation |
| Governance Manager | Management policies, approvals, auditing, and governance |
| Identity Federation | External identity systems and cross-organization identity federation |

## 5.3 Control Plane and Data Plane

Control Plane:

- Identity registration
- Policy management
- Trust Policy
- Capability issuance
- Delegation management
- Tenant management
- Identity revocation

Data Plane:

- Agent Tool Invocation
- Memory Access
- Execution Request
- Workflow Execution
- Artifact Access
- Cross-Agent Communication

Every protected operation in the Data Plane must undergo authorization checks.

To reduce latency, authorization decisions can be cached with version constraints, but revocation checks and policy invalidation mechanisms must not be bypassed.

---

# 6. Identity Model

## 6.1 Identity Types

The system defines the following identity types:

| Type | Example | Description |
|---|---|---|
| `:human` | user:alice | Human user |
| `:agent` | agent:researcher | Agent |
| `:service` | service:memory | System service |
| `:runtime` | runtime:worker-01 | Runtime instance |
| `:plugin` | plugin:github | Plugin |
| `:tool-provider` | provider:github-mcp | Tool Provider |
| `:external-agent` | external:agent-123 | External Agent |
| `:system` | system:security | System-level subject |

## 6.2 Identity Identifier

All Identities must have a globally unique, stable ID.

It is recommended to use namespaced identifiers:

```text
urn:agent-harness:tenant:acme:agent:researcher
urn:agent-harness:tenant:acme:user:alice
urn:agent-harness:system:runtime:worker-01
```

Display names may change, but Identity IDs should not change arbitrarily.

## 6.3 Identity Object

```lisp
(defclass identity ()
  ((id
    :initarg :id
    :reader identity-id)

   (identity-type
    :initarg :identity-type
    :reader identity-type)

   (issuer
    :initarg :issuer
    :reader identity-issuer)

   (subject
    :initarg :subject
    :reader identity-subject)

   (tenant-id
    :initarg :tenant-id
    :initform nil
    :reader identity-tenant-id)

   (attributes
    :initarg :attributes
    :initform nil
    :accessor identity-attributes)

   (status
    :initarg :status
    :initform :active
    :accessor identity-status)

   (created-at
    :initarg :created-at
    :reader identity-created-at)

   (expires-at
    :initarg :expires-at
    :initform nil
    :accessor identity-expires-at)))
```

## 6.4 Principal Object

Principal is a core object of the authorization system.

```lisp
(defclass principal ()
  ((id
    :initarg :id
    :reader principal-id)

   (identity
    :initarg :identity
    :reader principal-identity)

   (principal-type
    :initarg :principal-type
    :reader principal-type)

   (tenant-context
    :initarg :tenant-context
    :reader principal-tenant-context)

   (attributes
    :initarg :attributes
    :initform nil
    :accessor principal-attributes)

   (status
    :initarg :status
    :initform :active
    :accessor principal-status)

   (trust-context
    :initarg :trust-context
    :initform nil
    :accessor principal-trust-context)))
```

## 6.5 Agent Identity

Each Agent Definition (RFC-0009) and execution Run (RFC-0007) must have an independent identity concept; there is no separate mutable runtime instance identity in the target security model.

```text
Agent Definition (RFC-0009)
      |
      v
Agent Definition Identity
      |
      v
Agent Run Identity (RFC-0007)
      |
      v
Security Context
```

The following must be distinguished:

- Agent Definition Identity: The logical identity and immutable version references of an Agent definition.
- Agent Run Identity: The identity context of one bounded execution and its security bindings.

An Agent Run must be bound to:

- Agent Definition Identity and immutable Definition version/snapshot
- Runtime Identity
- Tenant Context
- Original Principal
- Current Principal and Delegation Chain
- Effective `auth-capability`
- Policy Snapshot and Security Context Version

After an execution ends, a new Run identity can be created without changing the Agent Definition identity; the Definition's logical identity and historical audit records remain intact.

## 6.6 Identity Credentials

Identity Credentials are used to prove a subject's identity.

Supported credentials include:

- API Credential
- Public/Private Key
- Signed Identity Token
- Mutual TLS Certificate
- OAuth 2.0 Access Token
- Workload Identity
- Short-lived Service Credential

In production environments, long-lived keys must not be placed directly into Agent Prompts, Memory, Skill Manifests, or ordinary Runtime Contexts.

Credentials must be managed by the Credential Manager, with support for:

- Encrypted storage
- Rotation
- Revocation
- Expiration
- Scope restrictions
- Auditing

---

# 7. Tenant Isolation

## 7.1 Tenant Model

Tenant is the top-level logical security boundary in the system.

```text
Platform
  |
  +---- Tenant A
  |       |
  |       +---- Users
  |       +---- Agents
  |       +---- Skills
  |       +---- Tools
  |       +---- Memory
  |       +---- Workflows
  |       +---- Artifacts
  |
  +---- Tenant B
          |
          +---- Users
          +---- Agents
          +---- Skills
          +---- Tools
          +---- Memory
          +---- Workflows
          +---- Artifacts
```

## 7.2 Tenant Object

```lisp
(defclass tenant ()
  ((id
    :initarg :id
    :reader tenant-id)

   (name
    :initarg :name
    :accessor tenant-name)

   (status
    :initarg :status
    :initform :active
    :accessor tenant-status)

   (parent-tenant-id
    :initarg :parent-tenant-id
    :initform nil
    :reader tenant-parent-id)

   (isolation-mode
    :initarg :isolation-mode
    :initform :logical
    :reader tenant-isolation-mode)

   (policy-set
    :initarg :policy-set
    :initform nil
    :accessor tenant-policy-set)

   (quotas
    :initarg :quotas
    :initform nil
    :accessor tenant-quotas)))
```

## 7.3 Tenant Isolation Levels

Define three isolation levels:

| Level | Mode | Description |
|---|---|---|
| T1 | Logical Isolation | Shared infrastructure, isolated by Tenant ID and ACL |
| T2 | Dedicated Runtime | Independent Runtime or Worker Pool |
| T3 | Dedicated Infrastructure | Independent database, storage, and execution environment |

Initially adopt T1, with support for future upgrades to T2/T3.

The isolation level does not represent authorization strength. All levels must enforce the same identity and authorization rules.

## 7.4 Tenant Context

All requests involving tenant resources must carry a trusted Tenant Context.

```lisp
(defclass tenant-context ()
  ((tenant-id
    :initarg :tenant-id
    :reader context-tenant-id)

   (tenant-epoch
    :initarg :tenant-epoch
    :reader context-tenant-epoch)

   (isolation-mode
    :initarg :isolation-mode
    :reader context-isolation-mode)

   (policy-version
    :initarg :policy-version
    :reader context-policy-version)))
```

Tenant Context must be created by a trusted Runtime or Identity Service.

A Tenant ID supplied directly in an Agent Prompt, Tool parameter, or external request must not be trusted.

## 7.5 Tenant Isolation Rules

1. All tenant resources must have explicit Tenant Ownership.
2. Repository queries must automatically apply a Tenant Filter.
3. Memory Retrieval must enforce Tenant ACL.
4. Artifact downloads must enforce Tenant Authorization.
5. Tool Discovery must not leak private Tool metadata from other tenants.
6. Agent Handoff must verify the target Agent's Tenant Scope.
7. Cross-Tenant Operations are denied by default.
8. Cross-tenant access by a System Principal must also have explicit policy and auditing.
9. After a Tenant is disabled, its Agents, Capabilities, and delegation relationships must enter a controlled suspension process.
10. Cache keys must include the Tenant and authorization context to prevent cross-tenant cache pollution.

## 7.6 Cross-Tenant Federation

Cross-tenant collaboration must use an explicit Federation Policy.

```text
Tenant A
   |
   | Federation Request
   v
Identity Federation
   |
   v
Tenant B
   |
   | Trust Evaluation
   v
Authorization Decision
   |
   v
Limited Capability
```

Cross-tenant collaboration must not directly inherit all permissions of the source tenant.

The following must be explicit:

- Source Tenant
- Target Tenant
- Initiating Principal
- Target Principal
- Allowed Resources
- Allowed Actions
- Data transfer scope
- Validity period
- Revocation mechanism
- Audit responsibility

---

# 8. Authentication

## 8.1 Authentication Manager

The Authentication Manager is responsible for verifying identity credentials presented by subjects.

Core interfaces:

```lisp
(defgeneric authenticate-principal
    (credential authentication-context))

(defgeneric validate-identity-credential
    (credential identity))

(defgeneric rotate-identity-credential
    (identity credential))

(defgeneric revoke-identity-credential
    (credential reason))
```

## 8.2 Authentication Context

The authentication process must consider:

- Issuer
- Audience
- Subject
- Tenant
- Credential Expiration
- Credential Revocation
- Signature
- Authentication Method
- Requested Resource
- Authentication Strength

## 8.3 Workload Identity

Agents, Runtimes, Plugins, and Tool Providers should prefer Workload Identity over shared static API keys.

For example:

```text
Runtime Worker
      |
      v
Workload Identity Provider
      |
      v
Short-lived Identity Token
      |
      v
Agent Runtime
      |
      v
Tool Provider
```

Workload Identity must be bound to:

- Runtime Identity
- Workload Identity
- Tenant
- Audience
- Expiration
- Allowed Service Scope

## 8.4 Authentication vs Impersonation

The following must be distinguished:

- Authentication: Proves who the current subject is.
- Delegation: Allows another subject to act on its behalf within a limited scope.
- Impersonation: Executes a specific operation as another subject under explicit authorization.

Ordinary Agent Handoff must not be treated as Impersonation.

Impersonation must have an explicit authorization source, scope, and audit record.

---

# 9. Authorization Model

## 9.1 Authorization Engine

The Authorization Engine adopts a compositional authorization model:

- RBAC: Role-Based Access Control.
- ABAC: Attribute-Based Access Control.
- ReBAC: Relationship-Based Access Control.
- Capability-Based Authorization.

Not all scenarios are required to use complex graph databases.

In the initial phase, use CLOS Policy Objects and the persistence service/protocol (PostgreSQL is the initial default provider); introduce specialized indexes or graph storage only when relationships become complex.

## 9.2 Authorization Request

```lisp
(defclass authorization-request ()
  ((subject
    :initarg :subject
    :reader authorization-subject)

   (action
    :initarg :action
    :reader authorization-action)

   (resource
    :initarg :resource
    :reader authorization-resource)

   (tenant-context
    :initarg :tenant-context
    :reader authorization-tenant-context)

   (environment
    :initarg :environment
    :initform nil
    :reader authorization-environment)

   (capability
    :initarg :capability
    :initform nil
    :reader authorization-capability)

   (delegation-chain
    :initarg :delegation-chain
    :initform nil
    :reader authorization-delegation-chain)

   (request-context
    :initarg :request-context
    :initform nil
    :reader authorization-request-context)))
```

## 9.3 Authorization Decision

Authorization decisions must be structured results:

```lisp
(defclass authorization-decision ()
  ((decision
    :initarg :decision
    :reader decision-result)

   (reason-codes
    :initarg :reason-codes
    :initform nil
    :reader decision-reasons)

   (policy-versions
    :initarg :policy-versions
    :initform nil
    :reader decision-policy-versions)

   (constraints
    :initarg :constraints
    :initform nil
    :reader decision-constraints)

   (obligations
    :initarg :obligations
    :initform nil
    :reader decision-obligations)

   (expires-at
    :initarg :expires-at
    :initform nil
    :reader decision-expires-at)))
```

Allowed Decisions:

| Decision | Meaning |
|---|---|
| `:allow` | Allow |
| `:deny` | Deny |
| `:require-approval` | Requires human approval |
| `:allow-with-constraints` | Allow under specified constraints |
| `:indeterminate` | Decision cannot be reliably completed |

Security decision rules:

- An explicit Deny takes precedence over Allow.
- Deny when identity cannot be verified.
- Deny when the tenant boundary cannot be confirmed.
- Deny when the delegation chain cannot be confirmed.
- Return `:indeterminate` when critical authorization data is unavailable; do not allow by default.
- Human approval must not override hard security prohibition policies.

## 9.4 Policy Evaluation

Define a unified Policy Evaluation interface:

```lisp
(defgeneric evaluate-authorization
    (authorization-request policy-context))

(defgeneric evaluate-principal-policy
    (principal resource action policy-context))

(defgeneric evaluate-tenant-policy
    (tenant-context resource action policy-context))

(defgeneric evaluate-trust-policy
    (principal resource action trust-context))
```

## 9.5 Authorization Decision Pipeline

```text
Request
   |
   v
Authenticate Subject
   |
   v
Validate Tenant Context
   |
   v
Resolve Resource
   |
   v
Validate Capability
   |
   v
Validate Delegation Chain
   |
   v
Evaluate Trust Policy
   |
   v
Evaluate Authorization Policies
   |
   v
Check Constraints and Obligations
   |
   v
Authorization Decision
   |
   +---- DENY
   |
   +---- REQUIRE APPROVAL
   |
   +---- ALLOW
              |
              v
        Capability Issuance
```

---

# 10. Capability Management

## 10.1 Capability Definition

A Capability is an authorization credential issued by the Security Manager.

It must include:

- Subject
- Issuer
- Tenant
- Resource Scope
- Allowed Actions
- Constraints
- Expiration
- Delegation Policy
- Revocation Reference
- Policy Version

## 10.2 Capability Object

```lisp
(defclass capability ()
  ((id
    :initarg :id
    :reader capability-id)

   (issuer
    :initarg :issuer
    :reader capability-issuer)

   (subject
    :initarg :subject
    :reader capability-subject)

   (tenant-id
    :initarg :tenant-id
    :reader capability-tenant-id)

   (resources
    :initarg :resources
    :reader capability-resources)

   (actions
    :initarg :actions
    :reader capability-actions)

   (constraints
    :initarg :constraints
    :initform nil
    :reader capability-constraints)

   (delegation-policy
    :initarg :delegation-policy
    :initform nil
    :reader capability-delegation-policy)

   (expires-at
    :initarg :expires-at
    :reader capability-expires-at)

   (revocation-id
    :initarg :revocation-id
    :reader capability-revocation-id)

   (policy-version
    :initarg :policy-version
    :reader capability-policy-version)

   (status
    :initarg :status
    :initform :active
    :accessor capability-status)))
```

## 10.3 Capability Issuance

Only the Capability Manager can issue formal Capabilities.

Agents, Skills, Tools, and Plugins can only declare required capabilities; they cannot create authorization credentials themselves.

```lisp
(defgeneric issue-capability
    (principal authorization-decision))

(defgeneric validate-capability
    (capability request-context))

(defgeneric revoke-capability
    (capability reason))

(defgeneric narrow-capability
    (capability constraints))
```

## 10.4 Capability Constraints

The following constraints are supported:

- Time range
- Resource scope
- Action scope
- Tenant scope
- Invocation count
- Token or cost budget
- Network destination
- File path
- Data classification
- Execution environment
- Whether delegation is allowed
- Maximum delegation depth
- Whether human approval is required

## 10.5 Capability Intersection

Effective permissions must be determined jointly by constraints at every layer.

Conceptually:

```text
Effective Capability =
    User Grant
  ∩ Tenant Policy
  ∩ Runtime Policy
  ∩ Agent Policy
  ∩ Delegated Capability
  ∩ Skill Requirements
  ∩ Tool Requirements
  ∩ Execution Policy
```

The following points require attention:

- Skill Requirements and Tool Requirements are constraints, not authorization sources.
- If requirements are incompatible with authorized capabilities, the invocation must be denied.
- When any required authorization condition is missing, no additional permissions may be derived.
- Capability Intersection must not combine permissions that did not previously exist.

---

# 11. Delegation Management

## 11.1 Delegation Model

Delegation is a core security mechanism in Agent collaboration.

For example:

```text
Human User
    |
    | Authorizes
    v
Agent A
    |
    | Delegates limited task
    v
Agent B
    |
    | Requests limited capability
    v
Tool C
```

Agent B does not automatically obtain all of Agent A's permissions simply because it accepts Agent A's task.

## 11.2 Delegation Object

```lisp
(defclass delegation ()
  ((id
    :initarg :id
    :reader delegation-id)

   (delegator
    :initarg :delegator
    :reader delegation-delegator)

   (delegate
    :initarg :delegate
    :reader delegation-delegate)

   (tenant-id
    :initarg :tenant-id
    :reader delegation-tenant-id)

   (parent-delegation-id
    :initarg :parent-delegation-id
    :initform nil
    :reader delegation-parent-id)

   (capability-reference
    :initarg :capability-reference
    :reader delegation-capability-reference)

   (scope
    :initarg :scope
    :reader delegation-scope)

   (constraints
    :initarg :constraints
    :initform nil
    :reader delegation-constraints)

   (max-depth
    :initarg :max-depth
    :initform 0
    :reader delegation-max-depth)

   (expires-at
    :initarg :expires-at
    :reader delegation-expires-at)

   (status
    :initarg :status
    :initform :active
    :accessor delegation-status)))
```

## 11.3 Delegation Rules

Delegation must satisfy the following conditions:

1. The Delegator currently possesses the permission being delegated.
2. The original Capability explicitly allows delegation.
3. The Delegate's identity has been verified.
4. The Delegate satisfies Tenant and Trust Policy.
5. The new permission scope must not exceed the original permission scope.
6. The delegation validity period must not exceed that of the original Capability.
7. The delegation depth must not exceed the limit.
8. Delegation relationships can be revoked.
9. Delegation actions must be audited.
10. Delegation must not change the purpose or boundaries of the original user's authorization.

## 11.4 Delegation Chain

Every cross-Agent delegation must retain the complete delegation chain.

```text
User
  |
  v
Agent A
  |
  v
Agent B
  |
  v
Agent C
  |
  v
Tool X
```

Delegation Chain:

```lisp
(:principals
  ("user:alice"
   "agent:researcher"
   "agent:analyst"
   "agent:executor"))
```

Actual implementations must not rely solely on this list for security verification.

Each hop must contain a verified Delegation Record and Capability Reference.

## 11.5 Delegation Capability Derivation

A child Agent's effective permissions:

```text
Child Capability =
    Parent Capability
  ∩ Delegation Scope
  ∩ Child Agent Policy
  ∩ Target Tenant Policy
  ∩ Runtime Policy
  ∩ Trust Policy
```

No layer may expand permissions.

## 11.6 Delegation Revocation

Supported operations include:

- Revocation of a single delegation
- Revocation of all delegations for an Agent
- Revocation of all delegations for a Tenant
- Revocation of an ancestor in a delegation chain
- Invalidation of related delegations caused by identity revocation

After an ancestor delegation is revoked, subordinate delegations that depend on it must become invalid immediately, or their use must be blocked through mandatory online verification within an explicit short invalidation window.

Relying solely on long-lived cached delegation Tokens is not permitted.

## 11.7 Delegation API

```lisp
(defgeneric create-delegation
    (delegator delegate capability scope constraints))

(defgeneric validate-delegation
    (delegation request-context))

(defgeneric resolve-delegation-chain
    (delegation))

(defgeneric revoke-delegation
    (delegation reason))

(defgeneric list-delegations
    (principal query-context))
```

---

# 12. Trust Management

## 12.1 Trust Model

The Trust Engine is responsible for evaluating the trust state of subjects and resources.

Trust should not be designed as a simple permanent numeric score.

It is recommended to use:

**Trust Attributes + Trust Level + Contextual Risk Decision**

For example:

```text
Identity Verified
Publisher Verified
Package Signature Valid
Tenant Approved
Provider Healthy
Execution Environment Isolated
Behavior History Acceptable
```

These attributes jointly determine the trust judgment for the current request.

## 12.2 Trust Object

```lisp
(defclass trust-record ()
  ((subject-id
    :initarg :subject-id
    :reader trust-subject-id)

   (trust-domain
    :initarg :trust-domain
    :reader trust-domain)

   (trust-level
    :initarg :trust-level
    :reader trust-level)

   (evidence
    :initarg :evidence
    :initform nil
    :reader trust-evidence)

   (risk-attributes
    :initarg :risk-attributes
    :initform nil
    :reader trust-risk-attributes)

   (policy-version
    :initarg :policy-version
    :reader trust-policy-version)

   (evaluated-at
    :initarg :evaluated-at
    :reader trust-evaluated-at)

   (expires-at
    :initarg :expires-at
    :initform nil
    :reader trust-expires-at)))
```

## 12.3 Trust Levels

It is recommended to define:

| Trust Level | Name | Typical Subject |
|---|---|---|
| T0 | Unknown | Unknown external Agent |
| T1 | Identified | Identity has been identified |
| T2 | Verified | Identity and origin have been verified |
| T3 | Approved | Approved by a Tenant or administrator |
| T4 | Managed | Managed by the platform or organization |
| T5 | System Trusted | Trusted internal system subject of the platform |

These levels are trust attribute classifications, not permission levels.

T5 subjects must also comply with authorization policies; they cannot bypass Authorization because of their high Trust Level.

## 12.4 Trust Domains

Trust Domains describe the boundaries of trust relationships:

- Platform Domain
- Tenant Domain
- Organization Domain
- Plugin Domain
- Marketplace Domain
- External Service Domain
- Execution Domain

Trust relationships between different Trust Domains must be established explicitly through Federation Policy.

## 12.5 Trust Evidence

Trust Evidence can include:

- Identity Provider verification results
- Publisher signature
- Package Hash
- Plugin review results
- Tool Provider certification
- TLS identity verification
- Tenant administrator approval
- Security test results
- Historical violation records
- Runtime Attestation
- Vulnerability Advisory

Evidence must record its source, time, validity period, and verification method.

## 12.6 Trust Evaluation

```lisp
(defgeneric evaluate-trust
    (principal resource action trust-context))

(defgeneric collect-trust-evidence
    (principal trust-context))

(defgeneric verify-trust-evidence
    (evidence trust-policy))

(defgeneric update-trust-record
    (principal evidence))

(defgeneric revoke-trust
    (principal reason))
```

Trust Evaluation result:

```text
:trusted
:conditionally-trusted
:untrusted
:unknown
:revoked
:indeterminate
```

Trust judgments must be combined with the specific resource and operation.

For example:

```text
Agent A:
  Trust = :trusted for internal research
  Trust = :conditionally-trusted for external execution
  Trust = :untrusted for cross-tenant memory access
```

---

# 13. Cross-Agent Authorization

## 13.1 Agent-to-Agent Security

Cross-Agent collaboration must not address Agents solely by Agent ID or Agent Name.

Every collaboration request must include:

- Caller Principal
- Target Agent Identity
- Tenant Context
- Delegation Reference
- Requested Task Scope
- Capability Reference
- Correlation ID
- Expiration
- Trust Context

## 13.2 Agent Communication Policy

It is recommended to support the following permissions:

```text
agent:discover
agent:invoke
agent:delegate
agent:receive-delegation
agent:handoff
agent:read-profile
agent:read-memory
agent:write-memory
agent:share-artifact
agent:manage
```

These permissions should be further constrained by Resource Scope and Tenant Scope.

## 13.3 Cross-Agent Access Matrix

| Operation | Default Rule |
|---|---|
| Agent A discovers Agent B in the same tenant | Requires Discovery Policy |
| Agent A invokes Agent B | Requires Invoke Authorization |
| Agent A delegates a task to Agent B | Requires Delegation Capability |
| Agent B reads Agent A's Memory | Denied by default |
| Agent B writes to Agent A's Memory | Denied by default |
| Agent B accesses Agent A's Artifact | Requires Resource Authorization |
| Agent A accesses an Agent in another Tenant | Denied by default |
| External Agent invokes an internal Agent | Must pass Federation Policy |
| Agent invokes a System Agent | Requires explicit System Resource Policy |

## 13.4 Agent Discovery and Privacy

Agent Discovery must consider identity and tenant ACLs.

Discovery results must not expose by default:

- Internal Agent Prompts
- Private Skill lists
- Tool Credentials
- Memory contents
- Internal execution environments
- Detailed security policies
- Sensitive runtime status

The Agent Registry should distinguish:

- Public Metadata
- Tenant Metadata
- Private Metadata
- Security Metadata

## 13.5 Agent Handoff

RFC-0011 defines Agent Handoff and collaboration mechanisms.

RFC-0023 is responsible for verifying the security conditions of Handoff.

Handoff must complete the following:

1. Verify the source Agent's identity.
2. Verify the target Agent's identity.
3. Verify the Tenant relationship.
4. Verify task delegation permissions.
5. Compute the child Agent's effective Capability.
6. Check the target Agent's Trust Policy.
7. Restrict Context and Artifact access scope.
8. Generate a Delegation Record.
9. Create an audit event.
10. Hand over the security context to the target Agent Runtime.

Handoff must not automatically copy the source Agent's full Context, Memory, or Credentials.

---

# 14. Policy Management and Governance

## 14.1 Policy Categories

The system needs to support the following policies:

| Policy | Responsibility |
|---|---|
| Identity Policy | Identity registration and verification |
| Authentication Policy | Credential types and authentication strength |
| Tenant Policy | Tenant boundaries |
| Authorization Policy | Resource and operation permissions |
| Delegation Policy | Delegation rules |
| Trust Policy | Trust judgments |
| Federation Policy | Cross-organization identity federation |
| Capability Policy | Capability issuance and restrictions |
| Agent Governance Policy | Agent behavior governance |
| Data Access Policy | Memory, Artifact, and data access |
| Lifecycle Policy | Identity and permission lifecycle |

## 14.2 Policy Object

```lisp
(defclass security-policy ()
  ((id
    :initarg :id
    :reader policy-id)

   (name
    :initarg :name
    :reader policy-name)

   (policy-type
    :initarg :policy-type
    :reader policy-type)

   (version
    :initarg :version
    :reader policy-version)

   (scope
    :initarg :scope
    :reader policy-scope)

   (rules
    :initarg :rules
    :reader policy-rules)

   (priority
    :initarg :priority
    :initform 0
    :reader policy-priority)

   (status
    :initarg :status
    :initform :draft
    :accessor policy-status)))
```

## 14.3 Policy Precedence

It is recommended to use the following policy constraint order:

```text
Platform Hard Security Policy
           |
           v
Tenant Security Policy
           |
           v
Organization Policy
           |
           v
Agent Policy
           |
           v
Skill / Tool Requirement
           |
           v
Request-specific Constraint
```

This order expresses the hierarchy of security constraints; it does not mean that lower-level policies can override higher-level policies.

Specific decision rules:

- Hard Denies cannot be overridden.
- Lower-level policies can only further restrict permissions.
- Agent Policy cannot override Tenant Policy.
- Skills and Tools cannot modify authorization rules.
- Human approval cannot lift a hard prohibition.
- Deny execution when policy precedence cannot be determined.

## 14.4 Policy Administration

Policy management interfaces:

```lisp
(defgeneric register-policy
    (policy))

(defgeneric update-policy
    (policy changes))

(defgeneric publish-policy
    (policy))

(defgeneric evaluate-policy
    (policy authorization-request))

(defgeneric list-policies
    (scope query))

(defgeneric revoke-policy
    (policy reason))
```

Policies must have version numbers.

Every Agent Run should record the Policy Version used when it started.

However, for revocations, emergency prohibitions, and security patches, the system must support security override rules that take effect immediately. An old Run must not continue executing a prohibited operation merely because it pinned an old Policy Version.

## 14.5 Governance Roles

It is recommended to define:

- Platform Administrator
- Tenant Administrator
- Security Administrator
- Agent Owner
- Agent Operator
- Auditor
- Developer
- Read-only Observer

These Roles are only inputs to authorization policies; they are not special identities that bypass authorization.

High-risk management operations should support separation of duties, for example:

- Policy creation and policy approval are performed by different subjects.
- Publishing a high-risk Skill and approving its installation are performed by different subjects.
- Identity revocation and identity restoration are managed by independent processes.
- Production privilege escalation requires approval and auditing.

---

# 15. Identity Lifecycle

## 15.1 Identity State Machine

```text
UNREGISTERED
     |
     v
REGISTERED
     |
     v
PENDING_VERIFICATION
     |
     v
VERIFIED
     |
     v
ACTIVE
     |
     +------> SUSPENDED
     |            |
     |            v
     |         ACTIVE
     |
     +------> REVOKED
                  |
                  v
               RETIRED
```

Status descriptions:

| State | Meaning |
|---|---|
| UNREGISTERED | Not registered |
| REGISTERED | Registered |
| PENDING_VERIFICATION | Awaiting identity verification |
| VERIFIED | Verification completed |
| ACTIVE | In normal use |
| SUSPENDED | Temporarily suspended |
| REVOKED | Identity revoked |
| RETIRED | Permanently archived |

Identity restoration must go through an explicit authorization process.

`REVOKED` must not be restored directly to `ACTIVE` through an ordinary update operation.

## 15.2 Agent Identity Lifecycle

Agent Identity should be decoupled from the Agent Definition Lifecycle.

For example:

- An Agent Definition can update its version.
- A Run can end and a new Run can start for the same Agent Definition version or a new version.
- Agent Definition identity remains unchanged across Runs and restarts.

Deleting an Agent does not mean that its historical audit records and identity references must be deleted.

## 15.3 Credential Lifecycle

Credential lifecycle:

```text
CREATED
   |
   v
ACTIVE
   |
   +----> ROTATING
   |          |
   |          v
   |        ACTIVE
   |
   +----> EXPIRED
   |
   +----> REVOKED
```

Credential rotation must support a short dual-credential verification window, but the final revocation of the old credential must have a definite deadline.

---

# 16. Identity Federation

## 16.1 Federation Requirements

The system should support establishing trust relationships with external identity providers.

Candidate protocols and standards:

- OAuth 2.0
- OpenID Connect
- JWT
- Mutual TLS
- SPIFFE / SPIRE
- SAML 2.0 (when required for enterprise integration)
- External Agent Identity Protocol Adapter

Protocol support must be implemented through Adapters; the Agent Runtime must not directly depend on a specific identity vendor.

## 16.2 Federation Object

```lisp
(defclass identity-federation ()
  ((id
    :initarg :id
    :reader federation-id)

   (local-tenant
    :initarg :local-tenant
    :reader federation-local-tenant)

   (remote-domain
    :initarg :remote-domain
    :reader federation-remote-domain)

   (issuer
    :initarg :issuer
    :reader federation-issuer)

   (audience
    :initarg :audience
    :reader federation-audience)

   (trust-policy
    :initarg :trust-policy
    :reader federation-trust-policy)

   (mapping-rules
    :initarg :mapping-rules
    :reader federation-mapping-rules)

   (status
    :initarg :status
    :initform :pending
    :accessor federation-status)))
```

## 16.3 Federation Rules

1. External identities must not be mapped directly to internal System Principals.
2. External identities must be bound to an explicit Issuer and Audience.
3. External Tokens must have their signature, validity period, and revocation status verified.
4. Identity Mapping must go through explicit rules.
5. Federation does not propagate internal Capabilities by default.
6. Cross-domain delegation must create a new restricted Delegation.
7. Federation relationships can be revoked independently.
8. The Trust Level of an external Agent must not be declared by the external Agent itself.

---

# 17. Common Lisp Object Model

## 17.1 Package Organization

These packages are implementation substrate for the security/identity core
plugins and service contracts; runtime composition uses profile plugin rows and
the bootstrap host rather than direct package-level wiring.

It is recommended to use the following Packages:

```lisp
(defpackage #:agent-harness.identity
  (:use #:cl)
  (:export
   #:identity
   #:principal
   #:register-identity
   #:find-identity
   #:revoke-identity
   #:authenticate-principal))

(defpackage #:agent-harness.authorization
  (:use #:cl)
  (:export
   #:authorization-request
   #:authorization-decision
   #:evaluate-authorization
   #:authorize-resource))

(defpackage #:agent-harness.tenant
  (:use #:cl)
  (:export
   #:tenant
   #:tenant-context
   #:create-tenant
   #:resolve-tenant-context))

(defpackage #:agent-harness.capability
  (:use #:cl)
  (:export
   #:capability
   #:issue-capability
   #:validate-capability
   #:revoke-capability))

(defpackage #:agent-harness.delegation
  (:use #:cl)
  (:export
   #:delegation
   #:create-delegation
   #:validate-delegation
   #:revoke-delegation))

(defpackage #:agent-harness.trust
  (:use #:cl)
  (:export
   #:trust-record
   #:evaluate-trust
   #:collect-trust-evidence
   #:revoke-trust))

(defpackage #:agent-harness.governance
  (:use #:cl)
  (:export
   #:security-policy
   #:register-policy
   #:publish-policy
   #:evaluate-policy))
```

## 17.2 Generic Function Extension Points

Key Generic Functions:

```lisp
(defgeneric authenticate-principal
    (credential context))

(defgeneric resolve-principal
    (identity context))

(defgeneric authorize-resource
    (principal resource action context))

(defgeneric evaluate-authorization
    (request policy-context))

(defgeneric issue-capability
    (principal decision))

(defgeneric validate-capability
    (capability context))

(defgeneric create-delegation
    (delegator delegate capability scope constraints))

(defgeneric evaluate-trust
    (principal resource action context))

(defgeneric resolve-tenant-context
    (principal tenant-id context))

(defgeneric validate-federated-identity
    (credential federation-context))
```

## 17.3 Security Manager

The Security Manager is the unified coordination entry point for all identity, authorization, and delegation operations.

```lisp
(defclass security-manager ()
  ((identity-registry
    :initarg :identity-registry
    :reader security-identity-registry)

   (authorization-engine
    :initarg :authorization-engine
    :reader security-authorization-engine)

   (capability-manager
    :initarg :capability-manager
    :reader security-capability-manager)

   (delegation-manager
    :initarg :delegation-manager
    :reader security-delegation-manager)

   (trust-engine
    :initarg :trust-engine
    :reader security-trust-engine)

   (tenant-manager
    :initarg :tenant-manager
    :reader security-tenant-manager)

   (policy-registry
    :initarg :policy-registry
    :reader security-policy-registry)))
```

The Security Manager does not directly execute Tools, Workflows, or Execution Backends.

It is responsible for verification and authorization and for providing a verified security context to the corresponding execution modules.

---

# 18. Common Lisp DSL

## 18.1 Design

This RFC extends the Agent DSL from RFC-0014.

Additions:

- `define-identity`
- `define-principal`
- `define-tenant`
- `define-role`
- `define-security-policy`
- `define-trust-policy`
- `define-delegation-policy`
- `define-federation`
- `define-agent-identity`
- `define-capability-requirement`

The DSL is responsible only for definitions and static validation; it does not directly perform identity authentication, network access, credential reading, or permission issuance.

## 18.2 Define Tenant

```lisp
(define-tenant research-team
  (:id "tenant:research-team"
   :isolation :logical
   :policy-set
   ("policy:tenant-default"
    "policy:data-protection")
   :quotas
   (:max-agents 50
    :max-concurrent-runs 20
    :max-tool-invocations-per-minute 500)))
```

## 18.3 Define Agent Identity

```lisp
(define-agent-identity research-agent
  (:id "agent:research-agent"
   :tenant "tenant:research-team"
   :trust-domain :tenant
   :identity-type :agent
   :authentication :workload-identity
   :status :active))
```

## 18.4 Define Role

```lisp
(define-role research-operator
  (:permissions
   ((:resource :agent
     :actions (:discover :invoke))

    (:resource :skill
     :actions (:discover :invoke))

    (:resource :memory
     :actions (:read)
     :scope :own-agent))))
```

## 18.5 Define Security Policy

```lisp
(define-security-policy research-agent-policy
  (:id "policy:research-agent"
   :version "1.0.0"
   :scope :tenant

   :rules
   ((:effect :allow
     :subject (:type :agent
              :role :research-operator)
     :resource (:type :tool
                :category :public-information)
     :actions (:discover :invoke))

    (:effect :deny
     :subject (:type :agent)
     :resource (:type :memory
                :scope :other-tenant)
     :actions (:read :write))

    (:effect :require-approval
     :subject (:type :agent)
     :resource (:type :execution)
     :actions (:execute)
     :risk :high))))
```

## 18.6 Define Delegation Policy

```lisp
(define-delegation-policy research-delegation
  (:id "policy:research-delegation"

   :allowed t
   :max-depth 2

   :allowed-actions
   (:agent:invoke
    :tool:public-search)

   :resource-scope :task-bound

   :max-duration 3600

   :allow-further-delegation nil))
```

## 18.7 Define Federation

```lisp
(define-federation partner-research
  (:id "federation:partner-research"
   :local-tenant "tenant:research-team"
   :remote-domain "partner.example"

   :issuer "https://identity.partner.example"
   :audience "agent-harness"

   :trust-policy "trust:partner-default"

   :allowed-resources
   (:public-agent-endpoints)

   :allowed-actions
   (:agent:invoke)

   :default-delegation :none))
```

---

# 19. Integration with Existing RFCs

## 19.1 RFC-0001 Architecture

Add the Identity and Trust Plane as service contracts provided by built-in
core plugins in the All-Plugin tree (RFC-0008).

Runtime Context must carry a verified Principal Context and Tenant Context.

## 19.2 RFC-0009 Agent Runtime

Every Agent Run must be bound to:

- Agent Identity
- Original Principal
- Current Principal
- Tenant Context
- Delegation Chain
- Effective Capability
- Policy Snapshot
- Security Context Version

The Agent Loop must perform an authorization check before every Tool Invocation.

## 19.3 RFC-0008 Plugin

Plugins must have independent identities.

Installing a Plugin does not mean that runtime permissions are automatically granted.

A Plugin's Tool Providers and Skills must be registered and authorized separately.

## 19.4 RFC-0011 Multi-Agent

Agent Handoff must go through the Delegation Manager.

The Multi-Agent Orchestrator is responsible for collaboration scheduling, but it must not expand a child Agent's permissions on its own.

## 19.5 RFC-0012 Execution

The Execution Service must verify:

- Current Principal
- Capability
- Tenant
- Delegation Chain
- Execution Profile
- Resource Constraints

Execution Backends must not issue permissions on their own.

## 19.6 RFC-0013 Memory

Memory Access Control must support:

- Principal Scope
- Tenant Scope
- Agent Scope
- User Scope
- Shared Memory Scope
- Cross-Agent Access Policy

Memory Retrieval must use the currently valid authorization context.

## 19.7 RFC-0014 DSL

All identity, policy, and delegation DSL forms must be converted into Definition Objects.

Macro expansion must not directly perform permission changes.

## 19.8 RFC-0015 Persistence

Identity, Capability, Delegation, Trust, and Policy state must be persisted.

The database is the authoritative source of persistent state; Runtime Cache must not be the sole source of authorization truth.

## 19.9 RFC-0025 Lisp Image

After a Lisp Image restarts, identity and policy state must be restored from persistent storage.

Dynamic variables in the Lisp Image must not be relied upon as the sole security boundary.

## 19.10 RFC-0017 Observability

Add identity- and authorization-related Traces:

```text
Agent Run
   |
   +---- Authentication
   |
   +---- Principal Resolution
   |
   +---- Tenant Validation
   |
   +---- Trust Evaluation
   |
   +---- Authorization
   |
   +---- Capability Validation
   |
   +---- Delegation Validation
   |
   +---- Tool Invocation
```

## 19.11 RFC-0018 Deployment

Multi-Runtime deployment must support:

- Runtime Identity
- Workload Identity
- Credential Rotation
- Policy Synchronization
- Capability Revocation
- Tenant Isolation
- Runtime Lease and Epoch

## 19.12 RFC-0020 Testing

All authorization policies must undergo unit tests, integration tests, and security tests.

High-risk policy changes must undergo regression verification.

## 19.13 RFC-0021 Workflow

Each execution node in a Workflow must use an explicit Principal and Capability Context.

A Workflow must not automatically propagate the creator's permissions to all execution nodes.

## 19.14 RFC-0022 Skills and Tool Discovery

Skills and Tools can only declare permission requirements.

Whether a Capability is issued is determined by RFC-0023's Authorization Engine and Capability Manager.

The identity and package trust of Marketplace Publishers must also be verified by the Trust Engine.

---

# 20. Persistence Model

## 20.1 Default Provider Schema Example (PostgreSQL)

The schema below is an illustrative persistence-provider layout; identity/security modules depend only on RFC-0015 persistence protocols and never connect directly to PostgreSQL.

It is recommended to create the following tables:

| Table | Purpose |
|---|---|
| `identities` | Identity records |
| `identity_credentials` | Credential metadata and secure storage references |
| `principals` | Principal records |
| `principal_attributes` | Principal attributes |
| `principal_roles` | Principal-Role relationships |
| `tenants` | Tenants |
| `tenant_memberships` | Tenant memberships |
| `tenant_policies` | Tenant policy bindings |
| `security_policies` | Policy definitions |
| `security_policy_versions` | Policy versions |
| `authorization_decisions` | Authorization decision records |
| `capabilities` | Capability metadata |
| `capability_revocations` | Capability revocations |
| `delegations` | Delegation relationships |
| `delegation_chains` | Delegation chain indexes |
| `trust_records` | Trust state |
| `trust_evidence` | Trust evidence |
| `identity_federations` | Federated identity relationships |
| `identity_mappings` | External identity mappings |
| `security_audit_events` | Security audit |
| `security_revocation_epochs` | Revocation versions and invalidation control |

## 20.2 Tenant Data Isolation

All Tenant-owned data tables must have a `tenant_id`.

It is recommended to use:

- Repository-layer Tenant Filter
- PostgreSQL Row-Level Security
- Composite indexes
- Tenant-aware Cache Keys
- Tenant-aware Event Routing

Repository-layer filtering and database RLS should complement each other, not replace each other.

## 20.3 Credential Storage

The database must not store unprotected long-term Secrets.

It is recommended to use:

- Envelope Encryption
- KMS / Secret Manager
- Credential Reference
- Key Rotation
- Access Audit

The Identity Credential table primarily stores Credential Metadata and Secret References.

## 20.4 Transaction Boundaries

The following operations should have explicit transaction boundaries:

- Create Identity
- Register Principal
- Update Tenant Membership
- Create Delegation
- Revoke Capability
- Publish Policy
- Revoke Identity
- Update Trust Record

State changes and corresponding Outbox Events should be committed within the same database transaction.

Cross-service caches and Runtime state are propagated through events, with eventual consistency ensured through version and revocation checks.

---

# 21. Events and Audit

## 21.1 Event Types

Define the following events:

```text
identity.registered
identity.verified
identity.activated
identity.suspended
identity.revoked
identity.credential.rotated
identity.credential.revoked

principal.created
principal.updated
principal.disabled

tenant.created
tenant.updated
tenant.suspended
tenant.revoked
tenant.membership.created
tenant.membership.revoked

authorization.requested
authorization.allowed
authorization.denied
authorization.approval.required
authorization.indeterminate

capability.issued
capability.validated
capability.denied
capability.revoked

delegation.created
delegation.accepted
delegation.rejected
delegation.revoked

trust.evaluated
trust.updated
trust.revoked

federation.created
federation.verified
federation.revoked

policy.created
policy.updated
policy.published
policy.revoked
```

## 21.2 Audit Record

Each security audit record must contain at least:

```text
event_id
timestamp
tenant_id
actor_principal_id
subject_principal_id
resource_id
action
decision
reason_codes
policy_versions
capability_id
delegation_id
correlation_id
causation_id
trace_id
source_runtime_id
```

Audit logs must not record:

- Plaintext Secrets
- Private Keys
- Full Access Tokens
- Unnecessary Prompt content
- Unnecessary Memory content
- Sensitive personal information

## 21.3 Security Audit Immutability

Security audit records should use append-only writes.

Ordinary Agents, Plugins, and Tenant Administrators must not directly modify or delete security audit records that have already been generated.

Retention periods and data deletion requirements should be managed by platform governance policies.

---

# 22. Security Requirements

## 22.1 Threat Model

Focus on defending against the following attacks:

| Threat | Defense Mechanism |
|---|---|
| Agent Identity Spoofing | Signed credentials and identity verification |
| Credential Theft | Short-lived credentials, Secret Manager |
| Privilege Escalation | Capability Intersection |
| Delegation Abuse | Delegation depth and scope limits |
| Cross-Tenant Data Leakage | Tenant Isolation |
| Confused Deputy | Separation of Original Principal and Actor |
| Token Replay | Audience, Expiration, Nonce, and binding validation |
| Stale Authorization | Policy Version and Revocation Epoch |
| Malicious Agent | Trust Evaluation and Capability restrictions |
| Malicious Plugin | Independent Plugin Identity and execution isolation |
| Federation Abuse | Issuer/Audience validation |
| Policy Tampering | Policy Version, signatures, and administrative permissions |
| Audit Tampering | Append-only Audit |
| Cache Poisoning | Tenant-aware Cache Key |
| Identity Enumeration | Discovery ACL and information minimization |

## 22.2 Confused Deputy Protection

This is a problem that must be specifically defended against in multi-Agent systems.

For example:

```text
User A
  |
  v
Agent A
  |
  v
Agent B
  |
  v
External API
```

Agent B must not use Agent A's other permissions to perform operations solely on the basis of Agent A's request.

The following must be explicit:

- Original Principal
- Current Actor
- Delegation Chain
- Target Resource
- Requested Action
- Capability
- Purpose / Task Scope

The system must not treat "knowing the identity of an Agent" as "being able to act on behalf of that Agent".

## 22.3 Token Security

Capability Tokens must:

- Have a short validity period.
- Be bound to the Subject.
- Be bound to the Tenant.
- Be bound to the Audience.
- Have an explicit Scope.
- Support revocation.
- Prevent replay.
- Not contain unnecessary sensitive information.

If JWTs or similar self-contained credentials are used, it must not rely solely on the Token's own signature and expiration time.

High-risk operations must also check online revocation status or have equivalent short-term invalidation controls.

## 22.4 Identity and Trust Separation

The following cases must be clearly distinguished:

```text
Identity Verified
    !=
Trust Approved
    !=
Authorization Granted
    !=
Capability Issued
```

All four must be completed separately.

## 22.5 Fail-Closed

The following cases must be denied or result in `:indeterminate`:

- Identity cannot be verified.
- Tenant Context cannot be verified.
- Delegation Chain is incomplete.
- Capability has been revoked.
- Policy version is unclear.
- Trust Evidence cannot be verified.
- Resource Ownership is unclear.
- The authorization service is unavailable and cached decisions cannot be used safely.

## 22.6 Emergency Revocation

The platform must provide emergency revocation mechanisms:

- Identity Kill Switch
- Tenant Kill Switch
- Agent Kill Switch
- Capability Revocation
- Delegation Revocation
- Federation Revocation
- Credential Revocation
- Policy Emergency Deny

Revocation operations should support propagation to all Runtimes and prevent stale state from continuing to authorize through Runtime Epoch or Revocation Epoch.

---

# 23. Error Conditions and Restarts

## 23.1 Conditions

It is recommended to define:

```text
identity-error
identity-not-found
identity-invalid
identity-expired
identity-revoked
identity-credential-invalid
identity-authentication-failed

principal-not-found
principal-disabled
principal-tenant-mismatch

tenant-not-found
tenant-disabled
tenant-context-invalid
tenant-isolation-violation

authorization-denied
authorization-indeterminate
authorization-policy-conflict
authorization-policy-unavailable

capability-invalid
capability-expired
capability-revoked
capability-scope-exceeded
capability-issuer-invalid

delegation-invalid
delegation-not-permitted
delegation-depth-exceeded
delegation-scope-exceeded
delegation-revoked
delegation-chain-invalid

trust-evaluation-failed
trust-insufficient
trust-revoked
trust-evidence-invalid

federation-invalid
federation-untrusted
federation-issuer-mismatch

policy-invalid
policy-version-conflict
policy-activation-denied
```

## 23.2 Restarts

The following recovery methods are supported:

- `retry-authentication`
- `refresh-credential`
- `refresh-policy-context`
- `resolve-identity-again`
- `request-human-approval`
- `narrow-request-scope`
- `select-another-authorized-agent`
- `revoke-dependent-delegations`
- `suspend-principal`
- `abort-operation`

Restarts must not bypass a hard Deny, nor automatically grant missing permissions.

---

# 24. Observability

## 24.1 Metrics

It is recommended to add the following metrics:

```text
identity_authentication_total
identity_authentication_failure_total
identity_credential_expiration_total

authorization_request_total
authorization_allowed_total
authorization_denied_total
authorization_indeterminate_total
authorization_latency_ms

capability_issued_total
capability_revoked_total
capability_validation_failure_total

delegation_created_total
delegation_rejected_total
delegation_revoked_total
delegation_depth

trust_evaluation_total
trust_evaluation_failure_total

tenant_isolation_violation_total
cross_tenant_access_attempt_total

federation_authentication_failure_total
policy_evaluation_latency_ms
revocation_propagation_latency_ms
```

Metrics must not use high-cardinality Principal IDs, Token IDs, or Resource IDs as default labels.

## 24.2 Trace Context

The Trace should record:

- Identity Resolution
- Authentication
- Tenant Validation
- Trust Evaluation
- Authorization
- Capability Validation
- Delegation Validation
- Resource Access

Full Tokens or Secrets must not be placed in Trace Attributes.

## 24.3 Security Dashboard

The Workbench should support:

1. Identity Registry
2. Principal Inspector
3. Tenant Membership
4. Authorization Decision Explorer
5. Capability Inspector
6. Delegation Graph
7. Trust Evidence Explorer
8. Policy Version Explorer
9. Cross-Tenant Access Audit
10. Revocation Status
11. Agent Security Timeline

---

# 25. Testing and Reliability

All tests are included in the unified testing system of RFC-0020.

## 25.1 Unit Tests

Test:

- Identity ID uniqueness.
- Principal type validation.
- Credential expiration.
- Capability Scope.
- Delegation Scope.
- Trust Evaluation.
- Policy Precedence.
- Tenant Context validation.
- Revocation status.

## 25.2 Integration Tests

Test:

- Agent Runtime identity binding.
- Tool Invocation authorization.
- Memory ACL.
- Workflow node permissions.
- Plugin identity isolation.
- MCP Provider identity verification.
- Marketplace Publisher Trust.
- Cross-Agent Handoff.
- Federation Authentication.

## 25.3 Security Tests

Must include:

1. An Agent cannot impersonate another Agent.
2. An Agent cannot create a Capability on its own.
3. An Agent cannot raise its own Trust Level.
4. A child Agent cannot obtain permissions beyond those of the parent Agent.
5. After any ancestor in the delegation chain is revoked, child delegations become invalid.
6. Memory in different Tenants cannot be accessed across Tenants.
7. Forged Tenant IDs cannot bypass isolation.
8. Discovery must not leak private Agent information.
9. A Capability cannot be replayed by another Subject.
10. A Capability cannot be used across Audiences.
11. A revoked Credential must not continue to authenticate.
12. A revoked Capability must not continue to authorize.
13. Stale Policy Caches cannot override emergency Deny.
14. External Agents cannot be mapped to System Principals.
15. Trust Level cannot replace Authorization.
16. Agent Handoff must not automatically transfer all Context.
17. Skills cannot override Security Policy.
18. Plugins cannot directly invoke Capability Issuance.
19. Agents cannot directly modify Audit Records.
20. Cross-Tenant Federation must have explicit authorization.

## 25.4 Chaos and Recovery Tests

Simulate:

- Identity Provider unavailable.
- Authorization Engine unavailable.
- PostgreSQL temporarily unavailable.
- Runtime restart during policy update.
- Capability revocation event delay.
- Partial data corruption in the Delegation Chain.
- Runtime using a stale Tenant Context.
- Federation Provider key rotation.
- Multiple Runtimes executing emergency revocation simultaneously.

Key test metrics:

- Unauthorized operations must not succeed.
- Revocation propagation delay must be observable.
- Runtime must not continue using invalid security state after recovery.
- Authorization results must be auditable.

---

# 26. ASDF Module Structure

These modules are implementation substrate wrapped by built-in identity/security
core plugins and exposed through versioned kernel service contracts; external
identity providers and federation adapters are extension plugins. It is
recommended to add:

```text
ailisp-harness/
  src/
    identity/
      package.lisp
      identity.lisp
      principal.lisp
      credential.lisp
      authentication.lisp

    tenant/
      package.lisp
      tenant.lisp
      membership.lisp
      isolation.lisp

    authorization/
      package.lisp
      authorization-request.lisp
      authorization-decision.lisp
      authorization-engine.lisp
      policy-evaluation.lisp

    capability/
      package.lisp
      capability.lisp
      issuance.lisp
      validation.lisp
      revocation.lisp

    delegation/
      package.lisp
      delegation.lisp
      delegation-chain.lisp
      delegation-manager.lisp

    trust/
      package.lisp
      trust-record.lisp
      trust-evidence.lisp
      trust-engine.lisp

    federation/
      package.lisp
      federation.lisp
      identity-mapping.lisp
      federation-adapter.lisp

    governance/
      package.lisp
      policy-registry.lisp
      policy-administration.lisp
      audit.lisp

    security/
      package.lisp
      security-manager.lisp
      security-context.lisp

    dsl/
      identity-dsl.lisp
      tenant-dsl.lisp
      policy-dsl.lisp
      delegation-dsl.lisp

  tests/
    identity-tests.lisp
    tenant-tests.lisp
    authorization-tests.lisp
    capability-tests.lisp
    delegation-tests.lisp
    trust-tests.lisp
    federation-tests.lisp
    security-integration-tests.lisp
```

ASDF Systems:

```text
ailisp-harness-identity
ailisp-harness-tenant
ailisp-harness-authentication
ailisp-harness-authorization
ailisp-harness-capability
ailisp-harness-delegation
ailisp-harness-trust
ailisp-harness-federation
ailisp-harness-governance
ailisp-harness-security
ailisp-harness-security-dsl
ailisp-harness-security-tests
```

Dependency principles:

- Identity does not depend on Agent Runtime.
- Authorization does not depend on Tool implementations.
- Capability does not depend on Marketplace.
- Trust does not depend on specific Agent types.
- Tenant is provided by the built-in identity/security core plugin through a kernel service contract.
- Agent Runtime uses security capabilities through the Security Manager service contract; it does not construct security implementations directly.
- Execution Backend does not directly depend on Policy Administration.
- Marketplace does not have identity or permission issuance capabilities.
- External identity providers and federation adapters are extension plugins behind versioned service contracts; authorization is enforced through those service contracts.

---

# 27. Implementation Roadmap

Adopt an incremental implementation and do not introduce complex enterprise IAM infrastructure in the initial phase.

## Phase 1: Identity and Principal Foundation

Implement:

- Identity
- Principal
- Agent Identity
- Tenant
- Tenant Context
- Identity Registry
- PostgreSQL Persistence

Goal: All Agents and Runtimes have explicit identities.

## Phase 2: Authorization and Capability

Implement:

- Authorization Request
- Authorization Decision
- Policy Registry
- Capability Manager
- Capability Validation
- Revocation

Goal: All Tool, Memory, and Execution operations have a unified authorization entry point.

## Phase 3: Delegation and Cross-Agent Security

Implement:

- Delegation Object
- Delegation Chain
- Capability Narrowing
- Agent Handoff Authorization
- Cross-Agent Access Control

Goal: Child Agents cannot expand parent Agent permissions.

## Phase 4: Trust Management

Implement:

- Trust Record
- Trust Evidence
- Trust Policy
- Publisher Trust
- Tool Provider Trust
- External Agent Trust

Goal: Identity, origin, and behavioral trust can be evaluated independently.

## Phase 5: Tenant Governance and Federation

Implement:

- Tenant Administration
- Tenant Isolation
- Federation
- Identity Mapping
- Cross-Tenant Authorization
- Emergency Revocation

Goal: Support multi-tenancy and cross-organization collaboration.

## Phase 6: Workbench and Advanced Governance

Implement:

- Principal Inspector
- Delegation Graph
- Policy Explorer
- Trust Dashboard
- Security Audit Explorer
- Policy Simulation
- Authorization Explainability

Goal: Security policies can be observed, tested, debugged, and audited.

---

# 28. Acceptance Criteria

The first implementation of RFC-0023 must pass at least the following acceptance criteria:

| # | Acceptance Criterion |
|---:|---|
| 1 | All Agents have a stable Identity |
| 2 | Agent Definition and Run identities are separated |
| 3 | Agent Run is bound to Principal Context |
| 4 | Runtime has an independent Workload Identity |
| 5 | Identity and Principal are separated |
| 6 | Authentication and Authorization are separated |
| 7 | Tenant Context is created by a trusted system |
| 8 | All tenant resources have Tenant Ownership |
| 9 | Repository automatically applies Tenant Filter |
| 10 | Cross-tenant access is denied by default |
| 11 | Authorization Decision is structured |
| 12 | Support Allow, Deny, Approval, and Indeterminate |
| 13 | Support RBAC, ABAC, and basic ReBAC |
| 14 | Capabilities can only be issued by the Capability Manager |
| 15 | Capabilities have explicit Subject and Audience |
| 16 | Capabilities support expiration and revocation |
| 17 | Capabilities support Resource and Action Scope |
| 18 | Capabilities support constraints |
| 19 | Delegation has explicit delegating parties |
| 20 | Delegation must not expand original permissions |
| 21 | Support Delegation Chain |
| 22 | Support maximum delegation depth |
| 23 | Revocation of an ancestor delegation invalidates descendant delegations |
| 24 | Agent Handoff must perform authorization checks |
| 25 | Agent Discovery complies with Tenant ACL |
| 26 | An Agent cannot read another Agent's Memory unless authorized |
| 27 | Trust Level is not equivalent to permission level |
| 28 | Trust Evidence has source and validity period |
| 29 | Support external Identity Federation |
| 30 | External identities cannot be mapped directly to System Principals |
| 31 | Policy has version management |
| 32 | Support emergency Deny and revocation |
| 33 | Runtime Cache cannot bypass revocation |
| 34 | Credentials do not enter Prompts or ordinary logs |
| 35 | Security Audit uses append-only records |
| 36 | Support Identity Kill Switch |
| 37 | Support Tenant Kill Switch |
| 38 | Support Capability Kill Switch |
| 39 | Support Delegation Kill Switch |
| 40 | Security policy changes have audit records |
| 41 | All authorization decisions have Traces |
| 42 | Support cross-Agent permission inheritance tests |
| 43 | Support Tenant Isolation security tests |
| 44 | Support Credential Rotation |
| 45 | Support security state recovery after Runtime restart |
| 46 | Support Policy Simulation |
| 47 | Support Delegation Graph visualization |
| 48 | Support single-process deployment with All-Plugin Runtime composition |
| 49 | Authorization failures do not automatically degrade to execution without permission checks |
| 50 | Policies that fail security tests must not enter production active state |

**0.6.0 identity/trust exit gate:** The identity/trust acceptance criteria are
verified by `t/identity/identity-acceptance-tests.lisp` together with the B1–B3
identity/security suites and `t/security/audit-log-tests.lisp`: stable
identity/principal separation, agent definition/run identity and principal
context, workload identity, trusted tenant context/ownership/filtering,
structured Allow/Deny/Approval/Indeterminate decisions and RBAC/ABAC/ReBAC
policy composition, capability audience/scope/expiry/revocation, delegation
narrowing/depth/ancestor revocation, trust evidence/policy versioning and
trust-not-permission behavior, federation mapping and system-principal
rejection, tenant/identity/capability/delegation kill switches, revocation
epoch/cache-key safety, credential reference/rotation, append-only audit
records and authorization traces, state recovery after restart, and All-Plugin
service/event/config contracts. Policy lifecycle/policy simulation/delegation
graph workbench visualization and RFC-0024 governance/oversight behavior remain
out of the 0.6.0 identity/trust scope and are tracked by M38 governance/M44/
M46C milestones.

---

# 29. Performance and Scalability

Identity and authorization checks will enter the high-frequency execution path of Agents, so both security and performance must be considered.

It is recommended to use:

## 29.1 Authorization Cache

The cache key must include at least:

```text
principal_id
tenant_id
resource_id
action
capability_id
delegation_chain_hash
policy_version
revocation_epoch
```

Cache results must have an explicit TTL.

When the policy version, identity status, or revocation version changes, the related cache must be invalidated.

## 29.2 Local Verification

For short-lived credentials with a valid signature, cryptographic verification can be performed locally in the Runtime.

However, the following operations may still require online verification:

- High-risk resource access
- Capability revocation check
- Delegation ancestor revocation check
- Tenant status change
- Emergency security policy
- Cross-tenant access

## 29.3 Authorization Batching

For batch reads that are explicitly side-effect-free and have consistent permission conditions, authorization evaluation can be performed in batches.

Permission checks for different Resources must not be skipped to reduce latency.

## 29.4 Initial Performance Targets

The following are first-version engineering targets that must be verified through benchmarks, not preset performance commitments:

| Metric | Target |
|---|---:|
| Locally cached authorization check P95 | Within 5 ms |
| Single local identity resolution P95 | Within 10 ms |
| Ordinary database authorization query P95 | Within 30 ms |
| Local Capability signature verification P95 | Within 5 ms |
| Emergency revocation propagation | Within 5 seconds target |
| Authorization audit writes | Must not block side-effect-free low-risk read paths |

High-risk operations must prioritize security consistency over meeting latency targets by sacrificing revocation effectiveness.

---

# 30. Architectural Decisions

## AD-001: Principal Is the Unified Security Subject

All authorization judgments use Principal as the subject, rather than directly using Agent Name, Plugin Name, or Runtime Object as the subject.

## AD-002: Agent Has Independent Identity

An Agent is an independent security subject, not a simple extension of a User.

## AD-003: Tenant Is a First-Class Security Boundary

Tenant is not merely a business classification field, but a foundational boundary for authorization and data isolation.

## AD-004: Capability Is the Runtime Authorization Artifact

The actual execution permissions of Agents and Tools are expressed by Capability.

## AD-005: Delegation Uses Capability Narrowing

Delegation is implemented by tightening permissions; permission expansion is not allowed.

## AD-006: Trust Is Independent from Authorization

Trust is an input to authorization decisions, not authorization itself.

## AD-007: Security Manager Is the Sole Coordination Entry Point

All key operations on identity, authorization, Capability, and Delegation must go through the Security Manager.

## AD-008: Authorization Is Fail-Closed

When the security state cannot be confirmed, execution must not be allowed by default.

## AD-009: Policy Is Versioned and Auditable

Policies must be versioned, and all important changes must be audited.

## AD-010: Federation Is Explicit

External identities do not automatically become internal trusted identities.

## AD-011: Lisp Image Is Not a Security Boundary

Common Lisp Packages, CLOS objects, dynamic variables, and Runtime Contexts cannot serve as security isolation boundaries.

## AD-012: Start with a Single-Process All-Plugin Runtime

The first version uses SBCL + CLOS + the persistence service/protocol
(PostgreSQL as the initial default provider) to implement a single-process
layered Modular Monolith composed at runtime through the bootstrap host and
service-driven All-Plugin tree, without introducing independent IAM
microservices, specialized graph databases, or complex distributed policy
systems. Domain/security modules depend only on persistence protocols and never
connect directly to a database.

---

# 31. Final Architecture

Once RFC-0023 is complete, the security architecture of the Agent Harness will form the following structure:

```text
                       Human Users
                            |
                            v
                    Identity Providers
                            |
                            v
+------------------------------------------------------+
|                 Identity and Trust Plane             |
|                                                      |
|  Identity Registry     Principal Registry            |
|  Authentication        Tenant Manager                |
|  Authorization         Policy Registry               |
|  Capability Manager    Delegation Manager            |
|  Trust Engine          Federation Manager            |
|  Governance Manager    Security Audit                |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                    Agent Harness                     |
|                                                      |
|  Bootstrap Host + Kernel / Service Contracts         |
|    |                                                 |
|    +---- Service-Driven Plugin Tree                  |
|            |                                         |
|            +---- Built-in Core Plugins               |
|            |       Agent / Skill / Tool / Workflow   |
|            |       Memory / Execution / Security      |
|            |                                         |
|            +---- Extension Plugins                   |
|                    Providers / Integrations /        |
|                    Marketplace / External Tools      |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                 Execution and Data Plane             |
|                                                      |
|  Tool Runtime                                        |
|  Execution Backend                                   |
|  Memory Storage                                      |
|  Artifact Storage                                    |
|  External Services                                   |
+------------------------------------------------------+
                             |
                             v
                     Audit and Observability
```

The security closed loop that must ultimately be formed:

```text
Identity
   |
   v
Authentication
   |
   v
Principal Resolution
   |
   v
Tenant Isolation
   |
   v
Trust Evaluation
   |
   v
Authorization
   |
   v
Capability Issuance
   |
   v
Delegation
   |
   v
Execution
   |
   v
Audit
   |
   v
Revocation / Governance
```

**The core achievement of RFC-0023 is not adding an IAM module, but ensuring that every subject, every permission transfer, every cross-Agent call, and every resource access in the entire Agent Harness has a clear identity, authorization source, trust basis, and auditable chain of responsibility.**

A subsequent RFC can be developed: **RFC-0024: Agent Governance, Human Oversight and Policy Lifecycle Management**, to further unify human approval, policy changes, risk classification, Agent behavior boundaries, and production environment governance.
