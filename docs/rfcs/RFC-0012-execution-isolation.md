# RFC-0012: Execution Backend and Security Isolation

| Field | Value |
| --- | --- |
| RFC | 0012 |
| Title | Execution Backend and Security Isolation |
| Status | Accepted |
| Implementation | Refactored |
| Category | Execution Backend / Security Isolation |
| Version | 0.1.0 |
| Depends On | RFC-0001, RFC-0003, RFC-0004, RFC-0005, RFC-0006, RFC-0008, RFC-0009, RFC-0023 |
| Related RFCs | RFC-0002, RFC-0007, RFC-0010, RFC-0011, RFC-0024, RFC-0028, RFC-0030 |
| Target Runtime | Common Lisp / SBCL |
| Object Model | CLOS |
| Persistence | Persistence service/protocol (PostgreSQL is the initial default backend provider) |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition; capability-based Security + isolated Execution Backends |
| Initial Deployment | Single-machine bootstrap host + service-driven All-Plugin tree |

---

# 1. Abstract

This RFC defines the Execution Backend and Security Isolation architecture for AILisp Harness.

The goal is to provide unified, secure, and auditable external execution infrastructure for Agents, Tools, and Multi-Agent systems.

The system must support the following execution environments:

1. Local code execution.
2. Shell command execution.
3. Filesystem access.
4. Browser automation.
5. Container execution.
6. Remote Workers.
7. Long-running external processes.
8. Concurrent Multi-Agent execution.
9. Controlled network access.
10. File and Artifact exchange.

It also defines execution-side enforcement of RFC-0023 authorization and RFC-0024 governance decisions, plus:

- Execution Profile.
- Permission/Isolation Boundary.
- Filesystem Isolation.
- Process Isolation.
- Network Isolation.
- Container Isolation.
- Remote Worker Authentication.
- Secret Management.
- Resource Limits.
- Execution Audit.
- Cancellation and Recovery.

This RFC does not permit Agents or Tools to execute untrusted code in the SBCL Lisp Image by default.

**Ownership boundary:** RFC-0023 is the sole normative owner of identity, Principal, authentication, authorization decisions, `auth-capability` issuance/validation/delegation/revocation, Trust, Tenant, security policy decisions, and the Security Manager coordination entry point. RFC-0012 owns execution backends, execution requests/sessions, execution profiles, sandbox/resource/network/secret constraints, and execution audit; it consumes RFC-0023 authorization decisions and RFC-0024 governance decisions and MUST NOT define a second Capability Model, Authorization Engine, Policy Engine, or capability issuance API. RFC-0030 owns production isolation levels/providers.

**Core Design Principle: Agents can request execution but cannot obtain execution permission on their own; Tools can initiate execution but cannot bypass the RFC-0023 Security Manager decision; Backends can perform operations but cannot expand their own authorization scope.**

---

# 2. Design Principles

## 2.1 Separate Decision from Execution

The system must distinguish four roles:

| Component | Responsibility |
|---|---|
| Agent | Decides what work needs to be done |
| Tool Runtime | Converts requests into standardized Tool Executions |
| Security Manager (RFC-0023) | Verifies identity, `auth-capability`, and policy decisions; RFC-0012 enforces the decision at the execution boundary |
| Execution Backend | Performs actual operations in a controlled environment |

Execution flow:

```text
Agent
  |
  v
Tool Runtime
  |
  v
Execution Request
  |
  v
Security Manager
  |
  +---- Denied
  |
  v
Execution Policy
  |
  v
Execution Backend
  |
  v
Execution Result
  |
  v
Audit / Persistence
  |
  v
Agent
```

Model output, Agent intent, and Tool Definition cannot substitute for authorization.

## 2.2 Default Deny

Deny by default.

Any capability not explicitly granted is unavailable.

For example:

- Without file read permission, files must not be read.
- Without file write permission, files must not be modified.
- Without Shell permission, a Shell must not be started.
- Without network permission, the network must not be accessed.
- Without browser permission, a browser must not be launched.
- Without container permission, a container must not be created.
- Without process management permission, other processes must not be manipulated.

## 2.3 Least Privilege

Each Agent, Tool, and Execution Task receives only the minimum permissions needed to complete the current task.

Runtime administrator privileges must not be passed directly to Agents.

## 2.4 Isolation by Default

Untrusted code must execute outside the Lisp Image.

The initial implementation should prioritize operating-system process isolation and container isolation.

High-risk or multi-tenant execution should use stronger virtualization boundaries.

## 2.5 Explicit Execution Profiles

Execution environments must be explicitly described by an Execution Profile.

Security levels must not be determined implicitly solely by Shell parameters or Tool names.

## 2.6 Auditable Execution

Every execution must be traceable:

- Who initiated the execution.
- Which Agent the execution is for.
- Which Task it belongs to.
- Which Capability was used.
- Which Security Policy was matched.
- Which Backend executed it.
- Which resources were accessed.
- Which operations were performed.
- What the result was.
- Whether permission was denied.
- Whether resource limits were exceeded.

---

# 3. Scope

## 3.1 In Scope

This RFC defines:

- Execution Backend Interface.
- Execution Request / Result.
- Execution Profile.
- Execution Session.
- Process Backend.
- Shell Backend.
- Filesystem Backend.
- Browser Backend.
- Container Backend.
- Remote Worker Backend.
- Execution-side authorization enforcement consuming RFC-0023.
- Execution Policy constraints (consume RFC-0023/0024 decisions).
- Filesystem Sandbox.
- Network Policy.
- Resource Limits.
- Secret Injection.
- Audit Log.
- Cancellation.
- Execution Recovery.
- Security Testing.

## 3.2 Out of Scope

| Area | Specification |
|---|---|
| Agent Definition/Registry and Run Lifecycle | RFC-0007 / RFC-0009 |
| Agent-to-Agent Coordination | RFC-0011 |
| Plugin Lifecycle | RFC-0003 |
| Plugin Packaging / Plugin Manager | RFC-0008 |
| Model Provider | RFC-0006 |
| Memory | RFC-0013 |
| Persistence Schema | RFC-0015 |
| Identity, Authorization, Capability, and Policy Decisions | RFC-0023 |
| Governance, Risk, and Human Approval | RFC-0024 |
| Production Isolation Levels and Providers | RFC-0030 |
| Agent DSL | RFC-0014 |
| Specific container runtime implementation | Backend Adapter |
| Full enterprise IAM system | Future Extension |

---

# 4. Threat Model

## 4.1 Protected Assets

The system must protect:

- Lisp Runtime.
- Host Operating System.
- User files.
- Project source code.
- Database.
- API Credentials.
- SSH Keys.
- Cloud Credentials.
- Browser Sessions.
- Model Provider API Keys.
- Memory Store.
- Agent Context.
- Other Agents' private data.
- Network and cloud resources.
- Remote Workers.

## 4.2 Threat Actors

Consider the following threat sources:

1. Malicious or compromised Agents.
2. Malicious Tools.
3. Prompt Injection.
4. Malicious user input.
5. Malicious web content.
6. Compromised third-party dependencies.
7. Untrusted source code.
8. Compromised Remote Workers.
9. Malicious Plugins.
10. Abuse of legitimate Capabilities.

Note: even when an Agent itself is composed of trusted code, the model output, web content, file content, and Tool Result it receives may still be untrusted data.

## 4.3 Threat Scenarios

| Threat | Goal | Mitigation |
|---|---|---|
| Prompt Injection | Induce unauthorized operations | Policy independent of model context |
| Path Traversal | Access files outside the sandbox | Path Canonicalization + OS Isolation |
| Command Injection | Execute additional commands | Structured Process API |
| Credential Theft | Obtain API keys | Secret Broker + Redaction |
| Network Exfiltration | Transmit data externally | Egress Policy |
| Container Escape | Access the Host | OS Sandbox / VM Boundary |
| Process Abuse | Consume Host resources | Resource Limits |
| Cross-Agent Access | Access other Agent data | Identity + Capability |
| Worker Compromise | Forge execution results | Mutual Authentication + Signed Result |
| Replay Attack | Repeat side effects | Idempotency + Replay Protection |

## 4.4 Security Boundary

This system must distinguish:

- Application-level Isolation.
- Process-level Isolation.
- Container-level Isolation.
- Virtual Machine Isolation.
- Remote Execution Isolation.

These isolation levels are not equivalent.

Common Lisp Packages, CLOS Objects, Dynamic Binding, Agent Context, and Plugin Namespaces are not security boundaries.

In particular, multiple untrusted Agents must not be placed in the same Lisp Image with the Package Namespace treated as a permission isolation mechanism.

---

# 5. Execution Architecture

## 5.1 Architecture Overview

In the All-Plugin Architecture (RFC-0008), the RFC-0023 Security Manager/
authorization services, RFC-0024 governance/approval services, Execution
Service, and the usage ledger are provided by built-in core plugins and
protected service contracts, while concrete execution backends are provider
plugins. The diagram is a logical view of those service-provider domains, not
a fixed in-runtime module construction path. Agents and tools resolve
`:security-manager` (RFC-0023), `:execution-service`, and `:execution` service
contracts through the kernel; canonical RFC-0005 profile sections
(`:configuration`, `:bundles`, `:plugins`) select the active plugins.

```text
                  AILisp Harness Runtime (bootstrap host + plugin tree)
                           |
             +-------------+-------------+
             |             |             |
         Agent Runtime  Tool Runtime  Multi-Agent
             |             |             |
             +-------------+-------------+
                           |
                    Execution Service
                           |
              consumes RFC-0023 Security Manager
              (Authorization + auth-capability)
                           |
              consumes RFC-0024 Governance/Approval
                           |
                    Execution Router
                           |
          +----------------+----------------+
          |                |                |
          v                v                v
     Local Process      Container       Remote Worker
       Backend           Backend          Backend
          |                |                |
          +----------------+----------------+
                           |
                    Execution Result
                           |
                 Audit / Persistence
```

## 5.2 Execution Service

The Execution Service is the unified entry point for all external execution requests.

It is responsible for:

- Receiving Execution Requests.
- Validating request structure.
- Verifying Agent Identity.
- Checking Capabilities.
- Resolving Execution Profiles.
- Selecting a Backend.
- Creating an Execution Session.
- Enforcing resource limits.
- Managing lifecycle.
- Handling cancellation and timeouts.
- Persisting results and audit events.

Agents and Tools must not call underlying Backend Adapters directly.

## 5.3 Backend Independence

Backends are replaceable implementations.

The same Execution Request may be executed by different Backends, but they must satisfy the security requirements of its Execution Profile.

For example:

```text
Python Execution Request
       |
       +---- Local Process Backend
       |
       +---- Container Backend
       |
       +---- Remote Worker Backend
```

Backend selection must not lower the established security level.

---

# 6. Execution Object Model

## 6.1 Execution Request

```lisp
(defclass execution-request ()
  ((id
    :initarg :id
    :reader execution-request-id)

   (principal
    :initarg :principal
    :reader execution-request-principal)

   (agent-id
    :initarg :agent-id
    :reader execution-request-agent-id)

   (task-id
    :initarg :task-id
    :initform nil
    :reader execution-request-task-id)

   (run-id
    :initarg :run-id
    :initform nil
    :reader execution-request-run-id)

   (operation
    :initarg :operation
    :reader execution-request-operation)

   (profile-id
    :initarg :profile-id
    :reader execution-request-profile-id)

   (input
    :initarg :input
    :reader execution-request-input)

   (resource-limits
    :initarg :resource-limits
    :reader execution-request-resource-limits)

   (capability-token
    :initarg :capability-token
    :reader execution-request-capability-token)

   (deadline
    :initarg :deadline
    :initform nil
    :reader execution-request-deadline)

   (idempotency-key
    :initarg :idempotency-key
    :initform nil
    :reader execution-request-idempotency-key)

   (metadata
    :initarg :metadata
    :initform nil
    :reader execution-request-metadata)))
```

## 6.2 Execution Result

```lisp
(defstruct execution-result
  execution-id
  status
  exit-code
  stdout-reference
  stderr-reference
  artifact-references
  started-at
  ended-at
  resource-usage
  error-code
  error-message
  metadata)
```

Large file output should be stored as Artifact References rather than retained without bound in the Lisp Heap.

## 6.3 Execution Session

```lisp
(defclass execution-session ()
  ((id
    :initarg :id
    :reader execution-session-id)

   (backend-id
    :initarg :backend-id
    :reader execution-session-backend-id)

   (request-id
    :initarg :request-id
    :reader execution-session-request-id)

   (state
    :initform :created
    :accessor execution-session-state)

   (process-reference
    :initform nil
    :accessor execution-session-process-reference)

   (started-at
    :initform nil
    :accessor execution-session-started-at)

   (ended-at
    :initform nil
    :accessor execution-session-ended-at)

   (resource-usage
    :initform nil
    :accessor execution-session-resource-usage)))
```

## 6.4 Identity

```lisp
(defclass security-principal ()
  ((id
    :initarg :id
    :reader principal-id)

   (principal-type
    :initarg :principal-type
    :reader principal-type)

   (tenant-id
    :initarg :tenant-id
    :initform nil
    :reader principal-tenant-id)

   (attributes
    :initarg :attributes
    :initform nil
    :reader principal-attributes)))
```

Principal Types initially supported:

```text
:user
:agent
:tool
:plugin
:runtime
:worker
:service
```

All Identity IDs must be stable opaque identifiers.

Lisp Object Identity must not be used as a cross-process identity.

---

# 7. Execution State Machine

Execution Session states:

```text
CREATED
   |
   v
VALIDATING
   |
   v
AUTHORIZED
   |
   v
QUEUED
   |
   v
STARTING
   |
   v
RUNNING
   |
   +------> WAITING
   |           |
   |           v
   +-------- RUNNING
   |
   v
FINALIZING
   |
   v
COMPLETED
```

Terminal states:

```text
FAILED
CANCELLED
TIMED_OUT
REJECTED
INDETERMINATE
```

Legal state transitions must go through:

```lisp
(defgeneric transition-execution-state
    (session new-state &key reason))
```

Illegal state transitions trigger:

```lisp
invalid-execution-state-transition
```

`INDETERMINATE` means it cannot be confirmed whether external execution has completed, especially for side effects that occur while a Worker is disconnected or a process crashes.

`INDETERMINATE` must not be automatically converted to `FAILED` and retried.

---

# 8. Execution Backend Interface

## 8.1 Abstract Backend

```lisp
(defclass execution-backend ()
  ((id
    :initarg :id
    :reader backend-id)

   (name
    :initarg :name
    :reader backend-name)

   (capabilities
    :initarg :capabilities
    :reader backend-capabilities)

   (status
    :initform :stopped
    :accessor backend-status)

   (configuration
    :initarg :configuration
    :reader backend-configuration)))
```

## 8.2 Generic Functions

```lisp
(defgeneric initialize-backend (backend runtime))

(defgeneric start-backend (backend))

(defgeneric stop-backend (backend))

(defgeneric dispose-backend (backend))

(defgeneric backend-health (backend))

(defgeneric backend-capability-descriptor (backend))

(defgeneric execute (backend request))

(defgeneric cancel-execution (backend execution-id))

(defgeneric execution-status (backend execution-id))

(defgeneric terminate-execution (backend execution-id))

(defgeneric collect-execution-output (backend execution-id))

(defgeneric cleanup-execution (backend execution-id))
```

All Agents and Tools invoke these interfaces through the Execution Service.

## 8.3 Backend Capability Descriptor

```lisp
(defstruct backend-capability-descriptor
  operations
  supported-languages
  filesystem-isolation
  network-isolation
  process-isolation
  container-isolation
  resource-enforcement
  browser-support
  remote-execution
  streaming-output
  cancellation
  artifact-transfer)
```

A Backend declaring a capability does not mean it automatically receives permission.

The RFC-0023 Security Manager must independently verify whether a request satisfies authorization/security requirements; RFC-0012 enforces that decision at the execution boundary.

---

# 9. Execution Profiles

## 9.1 Purpose

An Execution Profile defines the security properties of an execution environment.

Agents may only request the use of authorized Profiles.

The security restrictions of a Profile must not be modified arbitrarily.

## 9.2 Profile Object

```lisp
(defclass execution-profile ()
  ((id
    :initarg :id
    :reader execution-profile-id)

   (name
    :initarg :name
    :reader execution-profile-name)

   (isolation-level
    :initarg :isolation-level
    :reader execution-profile-isolation-level)

   (allowed-operations
    :initarg :allowed-operations
    :reader execution-profile-allowed-operations)

   (filesystem-policy
    :initarg :filesystem-policy
    :reader execution-profile-filesystem-policy)

   (network-policy
    :initarg :network-policy
    :reader execution-profile-network-policy)

   (process-policy
    :initarg :process-policy
    :reader execution-profile-process-policy)

   (resource-limits
    :initarg :resource-limits
    :reader execution-profile-resource-limits)

   (secret-policy
    :initarg :secret-policy
    :reader execution-profile-secret-policy)

   (audit-policy
    :initarg :audit-policy
    :reader execution-profile-audit-policy)))
```

## 9.3 Isolation Levels

Recommendations:

| Level | Name | Use Case |
|---|---|---|
| L0 | In-process Trusted | Trusted internal code |
| L1 | Restricted Process | Restricted local tools |
| L2 | OS Sandbox | Untrusted scripts |
| L3 | Container Sandbox | General Agent code execution |
| L4 | VM Isolation | High-risk or multi-tenant execution |
| L5 | Remote Isolated Worker | Remote and elastic execution |

L0 must not be used to execute untrusted model-generated code.

L1 should not be considered a strong security boundary.

The actual isolation strength of L2-L5 depends on the operating system, configuration, and deployment environment; it must be verified through testing and must not be assumed secure based solely on the Profile name.

## 9.4 Default Profiles

Recommended built-ins:

```text
trusted-internal
restricted-shell
python-sandbox
node-sandbox
browser-sandbox
container-sandbox
remote-worker
```

Profiles should be versioned.

A running Execution Session should retain the Profile Version used when it was created to avoid semantic ambiguity caused by configuration changes during execution.

---

# 10. Execution Authorization Integration (RFC-0023)

RFC-0023 is the sole normative owner of Identity, Principal, Authentication, Authorization Engine, `auth-capability` issuance/validation/delegation/revocation, Trust, Tenant, security policy decisions, and the Security Manager coordination entry point. RFC-0012 MUST NOT define a second capability model, authorization engine, policy decision engine, or capability issuance API.

## 10.1 Execution-side Authorization Boundary

Execution Services and Backends MUST consume RFC-0023 security service contracts:

- Before dispatching an Execution Request to a Backend, the Execution Service MUST submit the request, Principal, Run/Task/Workspace references, and Execution Profile context to the RFC-0023 Security Manager authorization entry point.
- `capability-token`, authorization decisions, and constraints are opaque RFC-0023 values/references; Lisp structs constructed by an Agent or Tool MUST NOT be trusted as authorization.
- Default deny and least privilege apply: missing identity, unverifiable Tenant context, missing Capability, or unavailable authorization data MUST fail closed.
- Execution Profile/isolation constraints may only narrow the authorized operation; they MUST NOT widen an RFC-0023 authorization decision.
- Revocation and policy changes MUST be revalidated before new sensitive executions according to RFC-0023/RFC-0024.

## 10.2 Execution Request Authorization Flow

```text
Execution Request
       |
       v
RFC-0023 Security Manager (identity, tenant, capability, delegation, policy)
       |
       +---- DENY / INDETERMINATE
       |
       +---- REQUIRE APPROVAL -> RFC-0024 Governance (may deny/narrow only)
       |
       v
Allowed with constraints/reference
       |
       v
Execution Profile / Isolation enforcement (RFC-0012)
       |
       v
Execution Backend
```

The Execution Service MUST NOT expose a parallel `authorize-execution`/`issue-capability` API; authorization is obtained through RFC-0023 service contracts.

## 10.3 Capability Delegation and Revocation

Capability delegation, intersection, revocation, and delegation-chain validation are owned by RFC-0023. RFC-0012 MUST reject execution requests whose delegated capability/authorization reference is expired, revoked, or outside the Execution Profile's permitted constraints. Revocation of an in-flight execution follows RFC-0023 plus RFC-0007 cancellation and RFC-0024 governance policy.

## 10.4 Execution Profiles versus Security Profiles

An Execution Profile (this RFC) declares concrete execution/isolation attributes and constraints (process/container/worker backend, filesystem/network policy, resource limits). It is not a replacement for RFC-0023 authorization policy, RFC-0024 governance policy, or RFC-0005 composition Profile. All three may apply; the most restrictive effective constraint wins.

---

# 11. Governance and Human Approval Integration (RFC-0024)

RFC-0024 owns Governance, Risk Classification, Human Oversight, Approval Policy, and Policy Lifecycle. RFC-0023 owns authorization decisions; RFC-0012 owns execution/isolation enforcement.

- Execution authorization MUST be checked first through RFC-0023; governance MAY then deny, require approval, or narrow constraints, and MUST NEVER expand authorization.
- Approval records and policy decisions are RFC-0024 contracts; an Execution Request MUST carry the approval/decision reference and revalidate it against concrete operation parameters, target resource, and definition/profile version.
- RFC-0012 MUST NOT define a parallel Policy Engine or approval lifecycle. When governance is unavailable or ambiguous, execution fails closed.
- Execution audit records must retain authorization decision references, approval references, Execution Profile, backend identity, and resource usage for RFC-0023/RFC-0024 audit correlation.

---

# 12. Filesystem Isolation

## 12.1 Design

The Filesystem Backend is responsible for secure file access.

The user's home directory, the project root, or the entire Host Filesystem must not be exposed to Agents by default.

Recommended Workspace layout:

```text
workspace/
    |
    +---- agent-001/
    |       |
    |       +---- input/
    |       +---- work/
    |       +---- output/
    |
    +---- agent-002/
    |       |
    |       +---- input/
    |       +---- work/
    |       +---- output/
    |
    +---- shared/
```

Actual directory permissions and isolation must be enforced by the operating system.

Merely setting an Agent's working directory to the paths above does not prevent path traversal.

## 12.2 Filesystem Policy

```lisp
(defstruct filesystem-policy
  readable-roots
  writable-roots
  executable-roots
  denied-paths
  max-file-size
  max-total-size
  max-files
  follow-symlinks
  allow-hardlinks
  allow-device-files
  allow-mounts)
```

Recommended defaults:

```text
follow-symlinks = false
allow-hardlinks = false
allow-device-files = false
allow-mounts = false
```

## 12.3 Path Validation

File operations must:

1. Resolve the path.
2. Canonicalize the path.
3. Check the target root directory.
4. Check symbolic links.
5. Check the file type.
6. Check permissions.
7. Check the file size.
8. Check for race conditions.

String prefix checks alone must not be used to determine whether a path is inside an authorized directory.

For example, `/workspace/project-evil` must not be mistaken for a path inside `/workspace/project`.

TOCTOU (Time-of-check to time-of-use) risks must be considered.

At high security levels, an operating-system-provided relative path access mechanism based on directory file descriptors should be used, with symlink resolution restricted; Lisp-level path checks alone must not be relied upon.

## 12.4 File Operations

```lisp
(defgeneric read-workspace-file
    (filesystem path principal))

(defgeneric write-workspace-file
    (filesystem path content principal))

(defgeneric list-workspace-directory
    (filesystem path principal))

(defgeneric delete-workspace-file
    (filesystem path principal))

(defgeneric create-workspace
    (filesystem owner profile))

(defgeneric destroy-workspace
    (filesystem workspace-id))
```

All operations must pass through the RFC-0023 Security Manager authorization entry point.

## 12.5 Artifact Storage

Large files, model inputs, and execution results should use the Artifact Store.

Artifact Metadata:

```lisp
(defstruct artifact-reference
  id
  owner-id
  tenant-id
  media-type
  size
  sha256
  storage-uri
  access-policy
  created-at
  expires-at)
```

Agents hold only Artifact References.

Permissions must be re-verified when reading content.

---

# 13. Process and Shell Execution

## 13.1 Process Backend

The Process Backend is responsible for starting and managing operating system processes.

Structured argument interfaces must be preferred over concatenating all arguments into a Shell string.

Example:

```lisp
(execute-process
 :program "/usr/bin/python3"
 :arguments '("-I" "/workspace/script.py")
 :working-directory "/workspace/work"
 :profile "python-sandbox")
```

The actual execution interface should use a validated executable path and argument list.

## 13.2 Shell Backend

Shell execution is a high-risk operation.

Recommended distinction:

- Process Execution: launch a specified program directly.
- Shell Execution: start a Shell and interpret command text.

Only Process Execution is enabled by default.

Shell Execution must be separately authorized.

## 13.3 Shell Restrictions

A Shell Profile should explicitly specify:

- Executable allowlist.
- Working directory.
- Environment variables.
- Filesystem permissions.
- Network permissions.
- Process count.
- Execution time.
- Output size.
- Child process policy.

Shell security must not rely solely on command string blocklists.

## 13.4 Environment Variables

Host environment variables are not inherited by default.

Only necessary variables may be injected explicitly.

In particular, automatically exposing the following is prohibited:

- Provider API Keys.
- Database Passwords.
- SSH Agent Socket.
- Cloud Credentials.
- Host Proxy Credentials.
- Runtime Secret Environment Variables.

## 13.5 Process Cleanup

When a process is cancelled, the following must be handled:

- Main process.
- Child processes.
- Process groups.
- File descriptors.
- Temporary directories.
- Network connections.
- Resource quotas.

Cleanup operations must be idempotent.

---

# 14. Browser Execution Backend

## 14.1 Browser Architecture

The Browser Backend should use an independent browser process or a remote browser service.

```text
Agent
  |
  v
Browser Tool
  |
  v
Security Manager
  |
  v
Browser Backend
  |
  v
Isolated Browser Context
  |
  +---- Page
  +---- Cookies
  +---- Storage
  +---- Downloads
  +---- Network Requests
```

Sharing the user's regular browser Profile directly is prohibited.

## 14.2 Browser Context Isolation

Each Browser Session should have independent:

- Browser Context.
- Cookie Store.
- Local Storage.
- Download Directory.
- Cache.
- Authentication State.
- Network Policy.

Browser Sessions of different Agents must not share login state by default.

## 14.3 Browser Capabilities

```text
browser:launch
browser:navigate
browser:read
browser:click
browser:type
browser:screenshot
browser:download
browser:upload
browser:manage-session
```

High-risk operations require separate authorization.

For example:

- Submit forms.
- Send messages.
- Make payments.
- Delete data.
- Publish content.
- Upload files.

## 14.4 Browser Network Policy

Browser network access must be controlled by Network Policy.

Must prevent:

- SSRF.
- Internal network probing.
- Cloud Metadata Endpoint access.
- Local service access.
- Unauthorized downloads.
- Cross-origin credential leakage.

Restrictions must be enforced at the network layer, not rely solely on browser URL checks.

## 14.5 Browser Content Trust

Web content is untrusted external data.

Text on a web page cannot modify Agent Capabilities or override Security Policy.

Page content returned by the Browser Tool must retain provenance information and untrusted markers.

---

# 15. Container Execution Backend

## 15.1 Container Runtime

The Container Backend is responsible for creating, running, and destroying isolated containers.

Initial support may include:

- Docker-compatible Runtime.
- Podman.
- OCI Runtime.

The Backend Interface should not depend on any specific container management tool.

## 15.2 Container Security

Containers must use the following by default:

- Non-root User.
- Read-only Root Filesystem.
- Dropped Linux Capabilities.
- No Privileged Mode.
- Restricted Mounts.
- Restricted Network.
- CPU Limits.
- Memory Limits.
- PID Limits.
- File Descriptor Limits.
- Execution Timeout.
- Seccomp.
- AppArmor or SELinux (when supported by the platform).
- Resource Quotas.

The Docker Socket or equivalent Host container management permissions must not be exposed to untrusted containers.

## 15.3 Container Profile

```lisp
(defstruct container-profile
  image
  user
  read-only-root
  filesystem-mounts
  network-mode
  cpu-limit
  memory-limit
  pid-limit
  pids-limit
  capabilities
  seccomp-profile
  apparmor-profile
  environment-policy
  timeout)
```

Container Images must use trusted sources and explicit versions.

At high security levels, Digest Pinning should be used rather than relying solely on mutable Tags.

## 15.4 Image Management

Image management requires:

- Registry Allowlist.
- Image Signature Verification.
- Digest Pinning.
- Vulnerability Scanning.
- Image Cache Policy.
- Image Retention Policy.

Agents must not be allowed to specify arbitrary images and gain access to Host resources.

## 15.5 Container Lifecycle

```text
CREATED
   |
   v
CONFIGURED
   |
   v
STARTED
   |
   v
RUNNING
   |
   v
STOPPED
   |
   v
REMOVED
```

Resource cleanup must be performed on any failure.

---

# 16. Remote Worker Backend

## 16.1 Purpose

Remote Workers are used for:

- High-resource execution.
- GPU computation.
- Large-scale concurrency.
- Different operating system environments.
- Independent security domains.
- Elastic scaling.

## 16.2 Architecture

```text
             AILisp Harness Runtime
                       |
                Execution Service
                       |
                Worker Scheduler
                       |
               Secure Worker Channel
                       |
        +--------------+--------------+
        |              |              |
        v              v              v
     Worker A       Worker B       Worker C
        |              |              |
     Sandbox        Sandbox        Sandbox
        |              |              |
        +--------------+--------------+
                       |
                 Result Transport
                       |
                Artifact Storage
```

## 16.3 Worker Identity

A Worker must have:

- Worker ID.
- Worker Certificate.
- Runtime Identity.
- Supported Profiles.
- Resource Capacity.
- Software Version.
- Health Status.

Mutual TLS (mTLS) is recommended for Worker identity authentication and communication protection.

## 16.4 Worker Registration

```lisp
(defgeneric register-worker (registry worker))

(defgeneric unregister-worker (registry worker-id))

(defgeneric discover-workers (registry
                              &key capabilities profile))

(defgeneric worker-health (worker))

(defgeneric worker-capabilities (worker))
```

Worker registration must not establish trust solely based on string claims submitted by the client.

## 16.5 Remote Execution Protocol

The protocol should support:

```text
EXECUTION_SUBMIT
EXECUTION_ACCEPTED
EXECUTION_STARTED
EXECUTION_OUTPUT
EXECUTION_HEARTBEAT
EXECUTION_COMPLETED
EXECUTION_FAILED
EXECUTION_CANCEL
EXECUTION_CANCELLED
EXECUTION_STATUS
ARTIFACT_UPLOAD
ARTIFACT_DOWNLOAD
```

All messages must contain:

- Protocol Version.
- Worker ID.
- Execution ID.
- Request ID.
- Correlation ID.
- Sequence.
- Timestamp.
- Authentication Context.

Messages require integrity verification and replay protection.

## 16.6 Worker Trust Boundary

Remote Workers should not receive all Runtime permissions by default.

A Worker receives only what is needed to complete the task:

- Execution Payload.
- Capability.
- Artifact References.
- Resource Limits.
- Execution Profile.

A Worker should not hold Model Provider API Keys or other Secrets unrelated to the task.

## 16.7 Worker Result Validation

After a remote result is returned, the following must be verified:

1. Worker identity.
2. Execution ID.
3. Protocol Version.
4. Result Integrity.
5. Artifact Hash.
6. Execution State.
7. Deadline.
8. Idempotency Key.

A Worker signature can prove that a result came from a specific Worker identity, but cannot prove that the execution result itself is authentic, correct, or safe.

---

# 17. Network Isolation

## 17.1 Network Policy

```lisp
(defstruct network-policy
  enabled
  allowed-destinations
  denied-destinations
  allowed-ports
  protocols
  dns-policy
  egress-policy
  ingress-policy
  proxy-policy
  max-bandwidth)
```

## 17.2 Default Policy

Defaults:

```text
Network Access: Denied
DNS Access: Denied
Inbound Access: Denied
Outbound Access: Denied
```

Tasks that require network access must explicitly declare their network requirements.

## 17.3 SSRF Protection

Must defend against:

- Loopback.
- Private IPv4.
- Private IPv6.
- Link-local.
- Multicast.
- Cloud Metadata Endpoints.
- Internal DNS Names.
- DNS Rebinding.
- Redirect-based SSRF.

Network policies must re-validate the final destination address at connection establishment time.

The initial URL alone must not be validated.

DNS resolution results, redirect targets, and proxy connection targets must all be restricted.

---

# 18. Secret Management

## 18.1 Design

Secrets must not be stored in:

- Agent Prompt.
- Conversation History.
- Task Artifact.
- Tool Result.
- Regular logs.
- Regular Environment Variables.
- Agent Context.

They must be managed through a Secret Manager.

## 18.2 Secret Reference

```lisp
(defstruct secret-reference
  id
  owner
  scope
  allowed-principals
  expiration
  access-policy)
```

Agents hold only Secret References.

Agents must not directly access the global Secret Store.

## 18.3 Secret Injection

The Secret Manager should perform controlled injection during the execution startup phase.

Prefer:

- File Descriptor.
- Restricted Secret File.
- Short-lived Token.
- Backend-native Secret Mount.

Secrets must be avoided in command-line arguments and regular environment variables.

## 18.4 Secret Redaction

All stdout, stderr, Trace, and Error Message output must pass through sensitive information filtering.

However, Redaction must not be the only measure to prevent Secret leakage.

The core measures remain least privilege and minimizing the Secret exposure scope.

---

# 19. Resource Management

## 19.1 Resource Limits

Each Execution Request should explicitly specify:

```lisp
(defstruct execution-resource-limits
  cpu-time
  wall-clock-time
  memory-bytes
  disk-bytes
  output-bytes
  process-count
  file-descriptor-count
  network-bytes
  open-files
  max-artifacts)
```

## 19.2 Enforcement

Resource limits must be enforced by the Backend and operating system.

They must not rely solely on periodic checks by the Lisp Runtime that expect the process to exit voluntarily.

Prefer, on Linux:

- cgroups v2.
- Namespaces.
- Seccomp.
- LSM.
- rlimits.

Container environments should map the corresponding limits to the actual underlying mechanisms.

## 19.3 Resource Accounting

Each execution records:

- CPU Usage.
- Memory Peak.
- Wall-clock Duration.
- Disk Usage.
- Network Usage.
- Output Size.
- Process Count.

Resource usage may be fed back to the RFC-0011 Scheduler for subsequent task scheduling and budget control.

---

# 20. Execution Security Lifecycle

Complete execution lifecycle:

```text
1. Receive Request
        |
        v
2. Validate Request
        |
        v
3. Authenticate Principal
        |
        v
4. Validate Capability
        |
        v
5. Evaluate Security Policy
        |
        v
6. Resolve Execution Profile
        |
        v
7. Reserve Resources
        |
        v
8. Create Isolated Environment
        |
        v
9. Inject Approved Inputs
        |
        v
10. Start Execution
        |
        v
11. Monitor Execution
        |
        v
12. Enforce Resource Limits
        |
        v
13. Collect Output
        |
        v
14. Validate Artifacts
        |
        v
15. Redact Sensitive Output
        |
        v
16. Persist Result and Audit
        |
        v
17. Cleanup Environment
```

Failure at any step must produce an explicit error state.

A Cleanup failure must not overwrite the original execution error.

---

# 21. Cancellation and Recovery

## 21.1 Cancellation

Supported:

- User Cancellation.
- Agent Cancellation.
- Task Cancellation.
- Runtime Shutdown.
- Deadline Expiration.
- Policy Revocation.

Cancellation API:

```lisp
(defgeneric cancel-execution (backend execution-id))

(defgeneric terminate-execution (backend execution-id))

(defgeneric execution-status (backend execution-id))
```

Cancellation is a cooperative operation; forced termination is the Backend's last resort.

## 21.2 Graceful Termination

Recommended sequence:

1. Send a termination request.
2. Wait for a bounded time.
3. Terminate the process group or execution environment.
4. Confirm that the process has ended.
5. Clean up temporary resources.
6. Persist the final state.

A forced termination mechanism must exist after the timeout.

## 21.3 Crash Recovery

After a Runtime crash:

1. Load the Execution Session.
2. Check Backend status.
3. Query process or Worker status.
4. Validate the Execution ID and Idempotency Key.
5. Retrieve existing output.
6. Determine whether recovery is possible.
7. Determine whether human intervention is required.

If it cannot be confirmed whether execution completed, it should be marked `:indeterminate`.

The absence of a success record in the database must not be taken as proof that the external operation did not occur.

## 21.4 Cleanup

Cleanup must be idempotent.

Even if invoked repeatedly after a Runtime restart, it must not cause new side effects.

---

# 22. Audit and Observability

## 22.1 Audit Events

```text
execution.requested
execution.validated
execution.authorized
execution.denied
execution.queued
execution.started
execution.output.received
execution.completed
execution.failed
execution.cancelled
execution.timed-out
execution.indeterminate
execution.cleanup.completed
execution.cleanup.failed

security.capability.issued
security.capability.revoked
security.capability.denied
security.policy.evaluated
security.approval.requested
security.approval.granted
security.approval.rejected

worker.registered
worker.unregistered
worker.heartbeat
worker.disconnected
worker.authentication.failed
```

## 22.2 Audit Record

```lisp
(defstruct execution-audit-record
  event-id
  execution-id
  principal-id
  agent-id
  task-id
  backend-id
  profile-id
  operation
  capability-ids
  policy-decision
  timestamp
  result-status
  trace-id
  metadata)
```

## 22.3 Logging Rules

Must not log:

- Plaintext Secrets.
- API Keys.
- Passwords.
- SSH Private Keys.
- Full authentication Cookies.
- Unredacted sensitive file content.

May log:

- Artifact Hash.
- Resource Reference.
- Capability ID.
- Policy Decision.
- Execution Metadata.
- Redacted Output.

The Audit Log should be separated from regular Debug Logs and have an explicit retention policy.

---

# 23. Conditions and Restarts

## 23.1 Conditions

```lisp
(define-condition execution-error (error)
  ((execution-id
    :initarg :execution-id
    :reader execution-error-id)))

(define-condition execution-denied (execution-error) ())

(define-condition capability-invalid (execution-error) ())

(define-condition capability-expired (execution-error) ())

(define-condition policy-denied (execution-error) ())

(define-condition execution-profile-invalid (execution-error) ())

(define-condition backend-unavailable (execution-error) ())

(define-condition execution-timeout (execution-error) ())

(define-condition execution-cancelled (execution-error) ())

(define-condition filesystem-access-denied (execution-error) ())

(define-condition network-access-denied (execution-error) ())

(define-condition resource-limit-exceeded (execution-error) ())

(define-condition worker-unavailable (execution-error) ())

(define-condition worker-authentication-failed (execution-error) ())

(define-condition execution-indeterminate (execution-error) ())

(define-condition execution-cleanup-failed (execution-error) ())
```

## 23.2 Restarts

May provide:

```lisp
retry-execution
select-alternative-backend
request-user-approval
reduce-resource-limits
cancel-execution
mark-indeterminate
abort-execution
```

Security denials must not be automatically bypassed through Restarts.

For example, `request-user-approval` must go through an independent approval process rather than allowing the Agent to approve itself.

---

# 24. Plugin Integration

Execution and security capabilities are installed and managed through the
RFC-0003 plugin lifecycle and RFC-0008 plugin packaging/Plugin Manager as part
of the All-Plugin Architecture. The built-in core catalog provides `:core/security-manager`
(publishing the protected security, policy, capability, approval, and audit
service contracts), `:core/execution-usage-ledger`,
`:core/execution-service`, and `:core/execution`. Concrete backends are
provider extension plugins such as `:provider/execution-local-process`,
`:provider/execution-terminal`, `:provider/execution-browser`,
`:provider/execution-computer`, and `:provider/execution-worktree`.

Recommended extension plugin types:

```text
:execution-backend
:filesystem-backend
:process-backend
:browser-backend
:container-backend
:remote-worker-backend
:secret-provider
:security-policy-provider
```

Protected execution and security contracts require the declared contract
permission; external plugins must also be explicitly authorized through profile
`:trusted-plugins` and fail closed when unauthorized or incompatible.

Plugin Lifecycle (RFC-0003):

```text
DISCOVERED
   |
   v
REGISTERED
   |
   v
RESOLVED
   |
   v
INITIALIZED
   |
   v
ACTIVATED
   |
   v
DEACTIVATING
   |
   v
STOPPED
   |
   v
UNLOADED
```

Backend Plugins must declare:

- Backend Type.
- Supported Operations.
- Isolation Capabilities.
- Resource Enforcement Capabilities.
- Required Host Dependencies.
- Security Requirements.
- Cleanup Guarantees.

Backend Plugins must not bypass the RFC-0023 Security Manager through ordinary Plugin Configuration.

Plugin loading and execution permissions should be managed separately.

---

# 25. ASDF System Organization

Recommendation:

```text
ailisp-harness-security
ailisp-harness-security-principal
ailisp-harness-security-capabilities
ailisp-harness-security-policy
ailisp-harness-security-audit

ailisp-harness-execution-protocol
ailisp-harness-execution-profiles
ailisp-harness-execution-service
ailisp-harness-execution-router
ailisp-harness-execution-process
ailisp-harness-execution-filesystem
ailisp-harness-execution-shell
ailisp-harness-execution-browser
ailisp-harness-execution-container
ailisp-harness-execution-worker
ailisp-harness-execution-artifacts
ailisp-harness-execution-persistence

ailisp-harness-execution-tests
ailisp-harness-security-tests
```

Recommended Packages:

```text
ailisp-harness.security.protocol
ailisp-harness.security.principal
ailisp-harness.security.capability
ailisp-harness.security.policy
ailisp-harness.security.audit

ailisp-harness.execution.protocol
ailisp-harness.execution.profile
ailisp-harness.execution.service
ailisp-harness.execution.backend
ailisp-harness.execution.process
ailisp-harness.execution.filesystem
ailisp-harness.execution.shell
ailisp-harness.execution.browser
ailisp-harness.execution.container
ailisp-harness.execution.worker
ailisp-harness.execution.artifacts
ailisp-harness.execution.conditions
```

Dependency direction:

```text
security.protocol
       |
       +---- principal
       +---- capability
       +---- policy
       +---- audit

execution.protocol
       |
       +---- profile
       +---- backend
       +---- service
                |
                +---- router
                +---- process
                +---- filesystem
                +---- shell
                +---- browser
                +---- container
                +---- worker
                +---- artifacts
```

The Execution Service depends on Security Protocol.

Security Protocol should not depend on specific Execution Backends.

---

# 26. Configuration Example

A declarative Profile configuration is recommended.

```lisp
(define-execution-profile python-sandbox

  (:version "0.1.0")

  (:backend :container)

  (:image "python-runtime@sha256:...")

  (:isolation
    (:level :container)
    (:user :non-root)
    (:read-only-root t)
    (:no-privileged t)
    (:drop-all-capabilities t))

  (:filesystem
    (:read-only-roots ("/workspace/input"))
    (:writable-roots ("/workspace/output"))
    (:max-file-size 10485760)
    (:follow-symlinks nil))

  (:network
    (:enabled nil))

  (:resources
    (:cpu-time 30)
    (:wall-clock-time 60)
    (:memory-bytes 536870912)
    (:process-count 16)
    (:output-bytes 10485760))

  (:secrets
    (:allowed-references nil))

  (:audit
    (:level :detailed)))
```

This DSL is used only for defining configuration; it must not execute Host operations during macro expansion.

Actual deployment must verify that the image exists, the Digest matches, and the underlying runtime supports the declared isolation properties.

This execution-profile DSL is a domain configuration object, not a runtime
profile. Runtime activation composes security and execution capabilities
through canonical RFC-0005 profile `:bundles`/`:plugins` rows such as
`:core/security-manager`, `:core/execution-service`, `:core/execution`, and the
selected `:provider/execution-*` backends; backend row `:config` supplies
deployment-specific limits and isolation settings.

---

# 27. Example: Agent Python Execution

User request:

> Analyze a CSV file, compute statistical metrics, and generate a chart.

Execution process:

```text
User Request
     |
     v
Coordinator Agent
     |
     v
Create Task
     |
     v
Data Analysis Agent
     |
     v
Request Python Execution
     |
     v
Security Manager
     |
     v
Authorize:
  - Read input CSV
  - Execute Python
  - Write output artifact
  - No network
     |
     v
Container Backend
     |
     v
Python Sandbox
     |
     +---- Read CSV
     +---- Compute Statistics
     +---- Generate Chart
     |
     v
Validate Output Artifacts
     |
     v
Persist Results
     |
     v
Return Artifact References
     |
     v
Agent
```

The Agent does not need Host Filesystem permissions or access to the container management interface.

It only needs the execution capability corresponding to the current Task.

---

# 28. Example: Browser Research Execution

```text
Research Agent
      |
      v
Browser Tool
      |
      v
Security Manager
      |
      v
Validate:
  - Browser Capability
  - Allowed Destination
  - Session Scope
  - Network Policy
      |
      v
Browser Backend
      |
      v
Isolated Browser Context
      |
      v
Read Web Content
      |
      v
Untrusted Content Result
      |
      v
Agent Context
```

Web content is provided to the Agent as untrusted input.

Web pages cannot modify tool permissions, browser policies, or Runtime configuration through Prompt Injection.

---

# 29. Testing Requirements

## 29.1 Unit Tests

Must test:

- Principal Authentication.
- Capability Validation.
- Capability Expiration.
- Capability Revocation.
- Capability Delegation.
- Policy Precedence.
- Approval Workflow.
- Execution Profile Validation.
- Execution State Machine.
- Backend Selection.
- Resource Limit Validation.
- Audit Event Generation.
- Secret Redaction.

## 29.2 Filesystem Security Tests

Test:

- Path Traversal.
- Symlink Escape.
- Hardlink Abuse.
- TOCTOU.
- Unauthorized Read.
- Unauthorized Write.
- File Size Limit.
- Directory Boundary.
- Artifact Access Control.

## 29.3 Process Security Tests

Test:

- Shell Injection.
- Environment Variable Leakage.
- Child Process Cleanup.
- Process Timeout.
- Process Limit.
- Output Limit.
- Unauthorized Executable.
- Working Directory Escape.

## 29.4 Browser Security Tests

Test:

- SSRF.
- Redirect-based SSRF.
- DNS Rebinding.
- Private Network Access.
- Cookie Isolation.
- Session Isolation.
- Unauthorized Download.
- Unauthorized Upload.
- Cross-Agent Browser Isolation.

## 29.5 Container Security Tests

Test:

- Privileged Mode Rejection.
- Host Mount Restrictions.
- Container Resource Limits.
- Read-only Root Filesystem.
- Network Isolation.
- PID Limits.
- Container Cleanup.
- Image Digest Validation.
- Runtime Capability Restrictions.

## 29.6 Remote Worker Tests

Test:

- Worker Authentication.
- mTLS Failure.
- Replay Protection.
- Duplicate Execution.
- Worker Disconnect.
- Heartbeat Timeout.
- Result Integrity.
- Artifact Hash Validation.
- Worker Re-registration.
- Indeterminate Execution Recovery.

## 29.7 Adversarial Tests

Must test:

- Agent requests an unauthorized file.
- Agent forges a Capability.
- Tool attempts to bypass the Execution Service.
- Malicious web page induces reading a Secret.
- Agent attempts to access another Agent's Workspace.
- Worker returns a forged Execution Result.
- Malicious Plugin attempts to access Host Resources.

---

# 30. Acceptance Criteria

Completion of RFC-0012 must satisfy:

1. All external execution goes uniformly through the Execution Service.
2. All execution requests must verify the Principal.
3. All sensitive operations must go through Capability Authorization.
4. Security Policy supports Default Deny.
5. Execution Profiles are versionable.
6. Untrusted code cannot execute directly in the Lisp Image.
7. Independent Process Backend is supported.
8. Controlled Shell Backend is supported.
9. Filesystem Workspace is supported.
10. Browser Context Isolation is supported.
11. Container Backend is supported.
12. Remote Worker is supported.
13. Network Egress Policy is supported.
14. Secret Reference and controlled injection are supported.
15. CPU, Memory, Disk, Process, and time limits are supported.
16. Execution Cancellation is supported.
17. Execution Recovery is supported.
18. Indeterminate State is supported.
19. A complete Audit Trail is supported.
20. Artifact Hash Validation is supported.
21. Permission isolation for multiple Agents is supported.
22. Backend Plugin Lifecycle is supported.
23. The Security Tests above pass.

**0.7.0/M45A exit gate:** RFC-0012 is **Refactored** for the execution
backend/service split scope. `ailh-execution-core` separates the
`execution-backend-registry` from the Execution Service, implements target
`execution-request`/`execution-result`/`execution-session` models and the
execution state machine, registers the `:execution/submit` Effect handler
through `:core/execution-service`, and enforces fail-closed backend selection,
Execution Profile restrictions, isolation-session preparation/enforcement/
verification, quotas, idempotency, cancellation, deadlines, and lifecycle
events. `ailh-execution-adapters` consumes the execution-context protocol and
isolation-session boundary without depending on `ailh-tools` or evaluating
authorization; terminal, browser, computer-use, worktree, and local-process
backends register through the Execution Service. Production OS isolation
providers and concrete container/remote transports remain the M45B/RFC-0030
scope. Exit-gate evidence is covered by `t/execution/m45a-tests.lisp` and the
existing execution/security conformance suites.

---

# 31. Implementation Roadmap

## Phase 1: Security Foundation

Implement:

- Security Principal.
- Execution Authorization Integration (consumes RFC-0023 `auth-capability` and policy decisions; no duplicate Capability Model/Policy Engine).
- Execution Request / Result.
- Execution Profile.
- Audit Event.
- Execution Service.

Acceptance:

All execution requests must pass through the unified authorization entry point.

## Phase 2: Local Process and Filesystem

Implement:

- Process Backend.
- Filesystem Backend.
- Workspace Manager.
- Structured Process API.
- Resource Limits.
- Cancellation.
- Artifact Store.

Acceptance:

Agents can execute local tasks within the trusted scope in a restricted Workspace, but cannot access the Host Filesystem beyond their authority.

## Phase 3: Container Execution

Implement:

- OCI Backend.
- Container Profile.
- Resource Enforcement.
- Network Isolation.
- Image Verification.
- Container Cleanup.

Acceptance:

Untrusted code can execute in an isolated container.

## Phase 4: Browser and Secrets

Implement:

- Browser Backend.
- Browser Context Isolation.
- Network Policy.
- Secret Manager Integration.
- Redaction.
- Approval Workflow.

Acceptance:

Agents can perform controlled browser tasks while protecting authentication information and local network boundaries.

## Phase 5: Remote Worker

Implement:

- Worker Registry.
- Worker Authentication.
- Secure Worker Protocol.
- Remote Scheduler.
- Artifact Transfer.
- Recovery.
- Reconciliation.

Acceptance:

The Execution Service can safely schedule Remote Workers.

---

# 32. Future Extensions

Future extensions may include:

- Firecracker MicroVM.
- gVisor.
- Kata Containers.
- WASI Runtime.
- GPU Sandbox.
- Confidential Computing.
- Remote Browser Farm.
- Kubernetes Execution Backend.
- Multi-tenant Execution Fabric.
- Hardware-backed Worker Identity.
- Attestation.
- Policy-as-Code.
- Advanced Data Loss Prevention.

These capabilities should not block implementation of the initial single-machine version.

Isolation technologies must be selected according to the actual threat model; they must not be assumed secure merely because their names sound advanced.

---

# 33. Relationship to Previous RFCs

```text
RFC-0001: Runtime Architecture
       |
       +--------------------------+
       |                          |
       v                          v
RFC-0003: Plugin Lifecycle   RFC-0006: Model Gateway
       |                          |
       +------------+-------------+
                    |
                    v
             RFC-0009: Agent Runtime
                    |
                    v
          RFC-0011: Multi-Agent
                    |
                    v
         RFC-0012: Execution Backend
              and Security Isolation
                    |
          +---------+----------+
          |         |          |
          v         v          v
      Process   Container   Remote Worker
          |         |          |
          +---------+----------+
                    |
                    v
        RFC-0023 Security Manager
                    |
          +---------+----------+
          |         |          |
          v         v          v
      auth-capability Policy Decision  Audit
```

---

# 34. Final Architectural Decisions

| Area | Decision |
|---|---|
| Execution Entry | Unified Execution Service |
| Execution Authorization | Delegated to RFC-0023; enforced at execution boundary |
| Execution Policy | Default deny; consumes RFC-0023 authorization and RFC-0024 governance decisions |
| Security Boundary | OS-enforced Isolation |
| Trusted Internal Code | In-process permitted |
| Untrusted Code | Outside Lisp Image |
| Local Execution | Process Backend |
| Shell | Explicitly Authorized |
| Filesystem | Workspace + OS Isolation |
| Browser | Isolated Browser Context |
| Container | OCI-compatible Backend |
| Remote Execution | Authenticated Worker Protocol |
| Network | Explicit Egress Policy |
| Secrets | Secret Reference + Controlled Injection |
| Resources | OS-enforced Limits |
| Recovery | Idempotency + Reconciliation |
| Audit | Structured Execution Audit |
| Runtime Composition | All-Plugin Architecture: bootstrap host + service-driven plugin tree |
| Extensibility | RFC-0008 kernel plugin system with core/protected and provider/extension plugins |
| Initial Deployment | Single-machine bootstrap host + service-driven All-Plugin tree |
| Future Deployment | Distributed Execution Fabric |

---

# 35. Final Architectural Principle

AILisp Harness must uphold the following security boundaries:

1. Agents are decision-making principals, not permission principals.
2. Tools are operation entry points, not security boundaries.
3. Capabilities are authorization credentials, not model context.
4. Security Policy is a mandatory constraint independent of the LLM.
5. Execution Backends are isolated execution boundaries.
6. The Lisp Image runs only trusted Runtime and Plugin code.
7. Untrusted code must run in an independent execution environment; execution
   backends are provider plugins behind the protected execution service, not
   ad hoc code paths in agents or tools.
8. Secrets may only be injected briefly when necessary.
9. Multiple Agents do not share permissions or private data by default.
10. All executions must be auditable, cancellable, and recoverable.

**The most important principle: Agents can decide what operations to request, but cannot decide what permissions they hold; the execution environment must be constrained jointly by the Runtime and the operating system, rather than relying on the model to comply with security requirements in the Prompt.**

The security design of AILisp Harness should use a “Lisp control plane + operating-system isolated execution plane” architecture. Common Lisp is responsible for Agents, Policy, scheduling, lifecycle, and coordination; the operating system, containers, and virtualization technologies are responsible for actual process, file, network, and resource isolation.
