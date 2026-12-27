# RFC-0030: Production Runtime Isolation and Security Boundaries

| Field | Value |
| --- | --- |
| RFC | 0030 |
| Title | Production Runtime Isolation and Security Boundaries |
| Status | Proposed |
| Implementation | Baseline |
| Category | Runtime Isolation / Security |
| Version | 1.0.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0005, RFC-0007, RFC-0008, RFC-0010, RFC-0012, RFC-0023, RFC-0024, RFC-0025, RFC-0028, RFC-0029 |
| Related RFCs | RFC-0001, RFC-0004, RFC-0009, RFC-0011, RFC-0014, RFC-0016, RFC-0018, RFC-0019, RFC-0026 |
| Project | AILisp Harness |

---

## 1. Abstract

This RFC defines production runtime isolation and security boundaries for AILisp Harness.

It establishes how trusted runtime components, plugins, Agents, dynamic code, and external resources are isolated and protected.

The architecture addresses:

- Runtime and plugin isolation.
- Tenant and execution isolation.
- Trusted and untrusted code boundaries.
- Resource and capability restrictions.
- Filesystem, process, and network access.
- Secret and credential protection.
- Production deployment security.
- Runtime compromise containment and recovery.

**Common Lisp provides a programmable runtime, but the operating system and external isolation mechanisms provide the actual security boundaries.**

**Ownership boundary:** RFC-0023 is the sole owner of Identity, Authorization, `auth-capability` issuance/validation/delegation/revocation, Trust, Tenant, and the Security Manager entry point; RFC-0012 owns execution backends/profiles and execution isolation; RFC-0024 owns governance, risk, approval, and policy lifecycle; RFC-0025 owns Image/Live Programming; RFC-0026 owns governed change validation/deployment; RFC-0028 owns execution recovery semantics. RFC-0030 owns production trust boundaries, isolation levels 0-4, provider trust, and isolation-provider contracts; it MUST NOT define a parallel authorization engine, capability issuance/revocation API, or policy lifecycle.

## 2. Design Principles

1. **Kernel Protection:** The Kernel and trusted runtime infrastructure MUST have stronger protection than application-level components.
2. **Least Privilege:** Every execution receives only the permissions and resources it requires.
3. **Default Isolation:** Untrusted code MUST NOT execute with unrestricted access to the production runtime.
4. **Explicit Trust:** Plugin installation, activation, and execution MUST follow defined trust policies.
5. **Defense in Depth:** Security MUST rely on multiple independent enforcement layers.
6. **Tenant Separation:** One tenant MUST NOT access another tenant's protected execution state or resources.
7. **External Enforcement:** Security boundaries MUST NOT depend exclusively on Lisp-level abstractions.
8. **Recoverability:** Security failures MUST support containment, auditing, and controlled recovery.

## 3. Security Boundary Model

AILisp Harness MUST distinguish the following security domains:

| Domain | Responsibility |
|---|---|
| Host Environment | Operating system, hardware, and infrastructure security. |
| Trusted Kernel | Core runtime mechanisms and protected execution infrastructure. |
| Trusted Plugins | Reviewed and authorized runtime extensions. |
| Untrusted Execution | User-provided code, experimental code, and untrusted extensions. |
| Agent Execution | Isolated Agent Runs and delegated operations. |
| Tenant Environment | Tenant-specific identity, configuration, and resources. |
| External Systems | Databases, APIs, filesystems, networks, and connected services. |

These domains MUST have explicit access boundaries.

A Lisp Package, Symbol, lexical environment, dynamic binding, or namespace MUST NOT be considered a security boundary.

## 4. Isolation Architecture

AILisp Harness SHOULD support multiple isolation levels.

| Level | Isolation Scope | Typical Use |
|---|---|---|
| Level 0 | Logical Context and Scope | Trusted internal operations |
| Level 1 | Separate execution environments | Cooperative plugin isolation |
| Level 2 | Separate OS processes | Untrusted or independently managed plugins |
| Level 3 | OS sandbox or container | Restricted code and Agent execution |
| Level 4 | VM or microVM | High-risk or strongly isolated workloads |

The required isolation level MUST be determined by trust level, execution risk, and resource sensitivity.

Logical isolation alone MUST NOT be used for untrusted code.

The architecture SHOULD allow isolation providers to be implemented through plugins without changing the Kernel contract.

## 5. Kernel and Trusted Runtime Protection

The Kernel MUST be treated as a privileged security boundary.

Requirements:

- Kernel code and definitions are immutable in a running Image; no component,
  plugin, Agent, or dynamically executed code may redefine, patch, or
  hot-reload Kernel code or definitions.
- Kernel evolution MUST occur only through offline source changes, versioned
  builds, and controlled switching to a new validated Image/process with
  compatibility validation (RFC-0025); it is not a runtime mutation operation.
- Kernel-level code MUST NOT be dynamically replaced by untrusted execution.
- Runtime configuration and security policies MUST be protected from unauthorized mutation.
- Production execution MUST NOT expose unrestricted Kernel introspection or mutation.
- Capability/runtime layers MUST NOT expose Kernel mutation APIs; attempted
  runtime Kernel modification MUST fail closed and be audited.
- Critical runtime services MUST remain available or fail safely when application plugins fail.

The trusted runtime SHOULD expose narrowly defined interfaces instead of unrestricted internal access.

## 6. Plugin Trust and Isolation

Plugins MUST declare their identity, version, dependencies, required capabilities, and trust requirements.

Plugin trust SHOULD be based on:

- Source and publisher identity.
- Signature or integrity verification.
- Review and validation status.
- Declared permissions.
- Runtime behavior and security history.
- Deployment environment policies.

The runtime MUST distinguish:

- Trusted and approved plugins.
- Restricted plugins.
- Untrusted plugins.
- Disabled or revoked plugins.

A plugin's registration MUST NOT automatically grant access to all runtime services.

Untrusted plugins MUST execute in an appropriate OS-level isolation boundary.

Plugin lifecycle operations MUST follow RFC-0003.

## 7. Agent and Tenant Isolation

Each Agent Run MUST have an explicit execution identity and security context.

The runtime MUST enforce:

- Tenant-level resource separation.
- Run-level execution permissions.
- Workspace access restrictions.
- Context and Artifact access controls.
- Tool and capability authorization.
- Controlled delegation between Agents.
- Cancellation and resource cleanup.

An Agent MUST NOT gain additional permissions merely by creating child Runs or delegating work.

Cross-tenant access MUST require explicit authorization and auditable policy decisions.

Tenant isolation MUST cover persistent storage and external integrations, not only in-memory Lisp objects.

## 8. Resource and Capability Security

All access to protected resources MUST be governed by explicit permissions.

Protected resources include:

- Files and directories.
- Processes and system calls.
- Network connections.
- Databases and external services.
- Model providers.
- Secrets and credentials.
- Runtime services and capabilities.
- Dynamic code execution.

The runtime MUST use `auth-capability` and authorization decisions issued/validated solely by RFC-0023; RFC-0030 isolation providers enforce the resulting constraints and MUST NOT issue or revoke `auth-capability` values themselves. Permissions SHOULD specify:

- Principal identity.
- Target resource.
- Allowed operations.
- Execution scope.
- Expiration or lifetime.
- Delegation constraints.

Capability discovery MUST NOT imply authorization, as defined in RFC-0029.

## 9. Filesystem, Process and Network Isolation

Untrusted execution MUST NOT inherit unrestricted host access.

Isolation providers SHOULD support:

### Filesystem

- Explicit workspace mounts.
- Read-only and writable path restrictions.
- Temporary storage.
- Path traversal protection.
- Tenant-specific storage boundaries.

### Process

- Process creation restrictions.
- Resource and process-count limits.
- Signal and termination controls.
- Execution time limits.

### Network

- Explicit network access policies.
- Destination and protocol restrictions.
- Inbound connection controls.
- DNS and outbound access restrictions.
- Network isolation between tenants where required.

These restrictions MUST be enforced outside the Lisp runtime.

## 10. Secrets and Credential Protection

Secrets MUST be managed independently of ordinary runtime configuration.

Requirements:

- Secrets MUST NOT be embedded in source code or plugin manifests.
- Secrets MUST NOT be exposed through unrestricted introspection.
- Credentials MUST be scoped to authorized execution identities.
- Secret access MUST be auditable.
- Sensitive values MUST be excluded from ordinary logs and traces.
- Untrusted execution MUST NOT inherit production credentials.
- Credential rotation and revocation MUST be supported.

Secrets SHOULD be provided through dedicated secret-management services or secure host integrations.

## 11. Production Deployment Security

Production deployments MUST enforce explicit security policies.

The deployment process SHOULD include:

- Plugin integrity verification.
- Dependency and version validation.
- Security configuration validation.
- Isolation policy enforcement.
- Least-privilege service identities.
- Protected configuration and secrets.
- Resource quotas.
- Audit logging.
- Health checks and recovery procedures.

Development and production environments MUST have separate trust and permission policies.

Production MUST NOT enable unrestricted REPL access, arbitrary evaluation, or unrestricted runtime mutation by default.

Administrative access MUST use explicit authorization and auditable operations.

## 12. Threat Detection and Incident Recovery

The runtime SHOULD detect and report:

- Unauthorized capability invocation.
- Isolation boundary violations.
- Unexpected process or network activity.
- Privilege escalation attempts.
- Suspicious dynamic code execution.
- Unauthorized plugin modification.
- Cross-tenant access attempts.
- Resource exhaustion and abnormal execution behavior.

On a security incident, the runtime SHOULD support:

1. Restricting or terminating the affected execution.
2. Revoking relevant capabilities and credentials.
3. Isolating the affected plugin or process.
4. Preserving security and execution evidence.
5. Identifying affected tenants and resources.
6. Restoring a known-good runtime or plugin version.
7. Revalidating the environment before returning to service.

Execution recovery MUST follow RFC-0028; code/runtime-change recovery follows RFC-0026 where applicable.

Restoring an older runtime Image MUST NOT automatically restore revoked credentials or outdated security permissions.

## 13. Common Lisp API Requirements

AILisp Harness SHOULD expose a Lisp-native production-isolation management interface. Identity, authorization, capability issuance/revocation, trust, and governance APIs belong exclusively to RFC-0023/RFC-0024 and MUST NOT be redefined here.

Conceptual isolation interfaces:

```lisp
(define-isolation-profile ...)

(create-isolated-execution ...)
(get-isolation-status ...)
(enforce-resource-limits ...)
(terminate-isolated-execution ...)

(inspect-isolation-event ...)
(report-isolation-incident ...)
(isolate-plugin ...)
```

These interfaces describe architectural capabilities, not mandatory function signatures.

Isolation APIs MUST consume RFC-0023 authorization/trust references and RFC-0024 governance decisions, and delegate actual enforcement to trusted runtime components and OS-level isolation providers where required.

## 14. Acceptance Criteria

An implementation conforms to this RFC when:

1. Trusted and untrusted execution environments are explicitly distinguished.
2. Untrusted code cannot rely on Lisp-level namespaces as its security boundary.
3. Isolation levels can be selected according to execution risk.
4. Kernel code and definitions are immutable at runtime; modification attempts fail closed, and Kernel evolution requires versioned offline Image build and process/Image switching.
5. Plugin trust and permissions are independently managed.
6. Agent Runs and tenants have enforceable resource boundaries.
7. Filesystem, process, and network access can be restricted externally.
8. Secrets are isolated from unauthorized execution contexts.
9. Production environments disable unrestricted runtime mutation by default.
10. Security incidents support containment, auditing, and controlled recovery.

## 15. Relationship to Other RFCs

- **RFC-0023:** Sole owner of Identity, Authorization, `auth-capability`, Trust, Tenant, and Security Manager.
- **RFC-0024:** Defines Governance, Human Oversight, and Policy Lifecycle Management.
- **RFC-0002:** Defines the Minimal Kernel and Runtime Architecture.
- **RFC-0003:** Defines Plugin Lifecycle, Context, Scope, and Effects.
- **RFC-0005:** Defines Plugin Composition, Profiles, and Bundles.
- **RFC-0007:** Defines Agent Execution Runtime and Run Lifecycle.
- **RFC-0008:** Defines Plugin Packaging and Plugin Manager (manifest/trust declarations).
- **RFC-0010:** Defines Session, Workspace, Task, and Artifact.
- **RFC-0012:** Defines Execution Backend and execution security/isolation behavior; RFC-0030 adds production isolation levels/providers.
- **RFC-0025:** Defines Lisp Image Lifecycle, Live Programming, and Runtime Introspection.
- **RFC-0026:** Defines Self-Modification, Code Validation, and Change Recovery (Related).
- **RFC-0028:** Defines Execution Checkpoint, Undo, and Recovery.
- **RFC-0029:** Defines Capability Discovery and Resolution (discovery never grants authorization).

This RFC establishes the production security boundaries within which all AILisp Harness runtime capabilities operate.

## 16. Final Principles

AILisp Harness MUST preserve the distinction between programmable runtime flexibility and enforceable security boundaries.

Common Lisp provides dynamic execution and introspection. Trusted runtime services provide policy enforcement. The operating system provides process, filesystem, network, and resource isolation.

**The runtime may be programmable, extensible, and self-modifying for plugins, definitions, configuration, and data, but no plugin, Agent, or dynamically executed code may modify Kernel code/definitions or bypass the security boundaries of the production environment.**
