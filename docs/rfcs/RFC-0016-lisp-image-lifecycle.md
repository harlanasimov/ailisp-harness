# RFC-0016: Development Environment and REPL Integration

| Field | Value |
| --- | --- |
| RFC | 0016 |
| Title | Development Environment and REPL Integration |
| Status | Draft |
| Implementation | Baseline |
| Category | Development Environment / REPL |
| Version | 1.1.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0007, RFC-0008, RFC-0009, RFC-0012, RFC-0014, RFC-0015, RFC-0023, RFC-0024, RFC-0025 |
| Related RFCs | RFC-0017, RFC-0018, RFC-0019, RFC-0028, RFC-0030 |
| Target Runtime | Common Lisp / SBCL |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |

---

## 1. Abstract

This RFC defines the development environment and REPL integration workflows of AILisp Harness.

It establishes how developers and authorized operators interactively inspect, develop, compile, load, debug, and operate AILisp Harness through Common Lisp sessions without redefining runtime lifecycle or live-programming contracts.

**Normative ownership boundary:** RFC-0025 is the sole normative owner for Lisp Image lifecycle, Live Programming, Definition change protocols, runtime introspection, image metadata/compatibility, and image consistency/recovery. RFC-0016 MUST NOT redefine an Image Manager, Image lifecycle, Live Programming model, Definition live-update lifecycle, CLOS hot-update lifecycle, or runtime state-migration lifecycle.

RFC-0016 defines only:

1. Development, Staging, and Production development-mode behavior.
2. REPL as a first-class development interface.
3. Development Session lifecycle and scoping.
4. Development compile/load workflows and their delegation to RFC-0014, RFC-0008, and RFC-0025.
5. Development-session thread/resource and debugging integration through kernel Fiber/Scope contracts.
6. Remote REPL and management-channel access controls.
7. Integration with the Workbench (RFC-0019), observability (RFC-0017), and deployment operations (RFC-0018).

Core principle:

> A Lisp Image is the runtime environment whose lifecycle is defined by RFC-0025; a development session is a governed REPL-based workflow over that environment and the active plugin tree. The REPL is a controlled system-programming interface, never an implicit authority to bypass lifecycle, definition, plugin, or security contracts.

## 2. Goals and Non-Goals

### 2.1 Goals

The system MUST support:

- Interactive development and inspection via the Common Lisp REPL.
- Development Sessions bound explicitly to a mode, profile/composition, Context, Scope, and project/workspace.
- Clear Development, Staging, and Production mode policies for REPL availability and runtime changes.
- Compile/build/load workflows using ASDF and explicit provenance.
- Controlled development evaluation with cancellation, deadlines, output bounds, authorization, and audit.
- Inspection of plugins, services, events, Fibers, Scopes, Effects, Runs, and Definitions through public introspection APIs.
- Development-session thread/resource inspection and cancellation through kernel Fiber/Supervisor and Scope contracts.
- Secure, audited remote REPL and management access for non-development modes.
- Integration with Workbench tooling and CLI/control interfaces.

### 2.2 Non-Goals

This RFC is not responsible for:

- Lisp Image lifecycle, Image Manager, image metadata/compatibility, image bootstrap, image save/restore, or image-based recovery (RFC-0025).
- Live Programming model, Definition live update, code live update, update objects, quiescence, atomic activation, or runtime change lifecycle (RFC-0025).
- CLOS class evolution, Generic Function hot update, or MOP policy (RFC-0025).
- Plugin manifests, plugin packaging/dependency resolution, or hot reload lifecycle (RFC-0008; lifecycle semantics RFC-0003).
- Kernel code or Kernel definition modification; Kernel code and definitions are immutable in a running Image (ADR D46).
- Definition DSL, versioning, and activation semantics (RFC-0014).
- Agent Run state machine or Agent Runtime execution loops (RFC-0007/RFC-0009).
- Persistence schema, event sourcing, or execution recovery semantics (RFC-0015/RFC-0028).
- Deployment rollout, blue-green switching, worker pools, or HA operations (RFC-0018).
- Providing a security boundary for arbitrary Common Lisp code (RFC-0012/RFC-0030).

## 3. Ownership Boundaries

| Concern | Normative Owner | RFC-0016 Role |
|---|---|---|
| Lisp Image lifecycle, metadata, compatibility, save/restore | RFC-0025 | Consume public RFC-0025 APIs from development sessions; do not redefine |
| Live Programming, Definition change lifecycle, introspection | RFC-0025 | Invoke public change/introspection APIs; provide REPL workflow |
| Definition DSL and versioned Definitions | RFC-0014 | Load and activate through RFC-0014 contracts |
| Plugin packaging, manifest v2, Plugin Manager | RFC-0008; lifecycle semantics RFC-0003 | Trigger lifecycle operations through Plugin Manager using RFC-0003 lifecycle |
| Runtime instance lifecycle (create/start/drain/stop/shutdown) | Bootstrap/application host `ailh-boot`/`ailh-services` (future `ailh-operations`) | Development sessions attach to a host-managed Runtime instance; no Runtime Manager or kernel runtime lifecycle APIs |
| Agent Run lifecycle and execution | RFC-0007/RFC-0009 | Inspect and debug Runs through public APIs |
| Persistence, event log, leases | RFC-0015 | Persist development audit references; no storage schema ownership |
| Execution checkpoint/undo/recovery | RFC-0028 | No recovery semantics; invoke public APIs where needed |
| Development workbench and consoles | RFC-0019 | Provide REPL/session integration points |
| Authorization, governance, isolation | RFC-0023/RFC-0024/RFC-0012/RFC-0030 | Enforce all development operations through these contracts |
| Deployment and operations | RFC-0018 | Consume deployment/image-artifact workflows |

RFC-0025 MUST remain the single specification of image/live-programming lifecycle. Any development tooling that creates, activates, inspects, or restores Images MUST delegate to RFC-0025 public contracts.

## 4. Development Modes

The runtime recognizes three modes, selected through validated Profiles/configuration (RFC-0005):

| Mode | Purpose | REPL and change policy |
|---|---|---|
| Development | Local authoring, debugging, and iteration | REPL enabled by default for authorized principals; compile/load and definition activation follow RFC-0008/RFC-0014/RFC-0025; failures reported with full diagnostics; secrets redacted |
| Staging | Production-like validation and controlled debugging | Production-like profile/composition; REPL restricted to authorized administrative channels; changes recorded and audited; higher-risk changes require RFC-0024 approval |
| Production | Serving production work | Interactive REPL disabled by default; only an explicitly configured secure management channel is allowed; runtime changes follow RFC-0025/RFC-0024 governance; Agents and Runs never receive unrestricted EVAL capability |

Mode configuration MUST fail closed when an invalid or unknown mode is supplied. Mode selection MUST NOT relax authorization, isolation, or Kernel immutability constraints.

Configuration updates in development sessions use RFC-0005 validation and, where runtime state changes are involved, the RFC-0025 controlled runtime-change contract. RFC-0016 owns only the development-session trigger/feedback workflow.

## 5. REPL as a First-Class Interface

### 5.1 REPL Philosophy

The REPL is the primary Lisp-native development interface. It SHOULD expose runtime capabilities through public APIs rather than requiring direct mutation of internal module state.

The REPL is a development interface, not an authority boundary:

- Evaluation is authorized for an explicit principal and development session.
- Evaluation executes within an explicit Context and Scope with cancellation, deadline, and output bounds.
- REPL access does not grant additional service permissions or approval bypasses.
- Agents, Runs, and tool executions MUST NOT receive unrestricted REPL/EVAL access.
- Kernel code and Kernel definitions remain immutable; Kernel mutation attempts fail closed.

### 5.2 Development Session

A Development Session is a bounded interactive workspace with:

- Session identity and owning principal.
- Mode (Development/Staging/Production).
- Active Profile/Composition reference.
- Project/Workspace reference where applicable.
- Execution Context and Scope.
- Package/namespace preferences and working directory.
- Authorization context and audit correlation metadata.
- Command/evaluation history bounded by retention policy.
- Startup, suspension, shutdown, and cleanup state.

Sessions SHOULD have an explicit lifecycle (`created → active → suspended → closed`, with failure outcome) and deterministic cleanup through Scope-owned resources.

### 5.3 Package and Namespace Isolation

A development session SHOULD make package context explicit. Package and symbol visibility are development organization mechanisms, not security boundaries. Development sessions MUST NOT modify Kernel packages/definitions or bypass ownership of plugin/application packages; definition changes flow through RFC-0014/RFC-0025 contracts.

### 5.4 REPL Commands

REPL tooling SHOULD provide structured commands for:

- Session open/close/switch and mode inspection.
- Package/symbol inspection and documentation lookup.
- System compile/load and test execution.
- Plugin/service/event/Effect inspection through public APIs.
- Fiber/Scope/resource inspection and cancellation through kernel APIs.
- Run/Context/Definition inspection through RFC-0007/RFC-0009/RFC-0014/RFC-0025 APIs.
- Image and live-change commands delegated explicitly to RFC-0025 public APIs.
- Trace/evaluation inspection through RFC-0017 APIs.
- Workbench navigation through RFC-0019 APIs.

Command execution MUST produce structured results/errors and audit records where privileged operations occur.

### 5.5 Evaluation Context

Every evaluation MUST have:

- An execution Context and Scope.
- Cancellation and timeout handling.
- Bounded input/output capture.
- Authorization and policy checks for privileged effects.
- Provenance metadata identifying session, principal, source, and correlation ID.

Definition activation, plugin lifecycle changes, and image changes MUST call their owning RFC APIs; the REPL MUST NOT bypass them with direct internal mutation.

## 6. Code Loading and Compilation Workflow

ASDF is responsible for system definitions and dependency loading. The development workflow MUST distinguish:

1. Locating and validating source.
2. Compiling source to FASLs or loadable artifacts.
3. Loading code into the runtime.
4. Registering or validating Definitions.
5. Activating definitions/plugins through their owning lifecycle.

Compilation and loading MUST NOT automatically imply activation or execution permission.

Development loading rules:

- Source revision, system names, and build provenance SHOULD be recorded.
- Plugin code loading/activation MUST follow RFC-0008 manifests and RFC-0003 lifecycle semantics.
- Definition validation/activation MUST follow RFC-0014 and RFC-0025.
- Kernel code is never dynamically loaded as a live change; Kernel evolution follows the offline versioned build and Image/process switch process in RFC-0025.
- FASLs and remote artifacts MUST be verified and MUST NOT be downloaded from untrusted remote addresses and executed.
- Load failures MUST be explicit and MUST NOT leave partial plugin/definition registrations active.

## 7. Development Session Resources and Debugging

Development sessions use kernel Fiber/Supervisor and Scope contracts for concurrent work and cleanup.

- Threads/Fibers are inspectable through runtime introspection; cancellation uses cancellation tokens and cooperative shutdown.
- `SB-THREAD:TERMINATE-THREAD` MUST NOT be the normal debugging control mechanism.
- Debugging hooks, breakpoints, tracing, and stepping MUST be explicit and authorized; they MUST NOT leave resources or suspended Fibers orphaned.
- Session-owned resources (processes, streams, temporary files, connections) MUST be released through Scope cleanup on close/failure.
- Development debugging and trace records integrate with RFC-0017 observability and redact secrets.

## 8. Remote REPL and Management Access

Remote REPL access is disabled in Production by default.

When enabled:

- Access MUST use a secure administrative channel (SSH, mTLS, or equivalent).
- Principals MUST be authenticated and authorized under RFC-0023 and RFC-0024.
- Commands/targets SHOULD be constrained by policy and audited.
- Session lifetime, idle timeout, concurrency, and output MUST be bounded.
- Remote access MUST NOT grant unrestricted EVAL to ordinary Agents, Runs, or tools.
- Transportation/control interfaces SHOULD reuse RFC-0019/RFC-0018 management surfaces.

## 9. Persistence, Observability and Security Integration

- Development session metadata and audit references MAY be persisted through RFC-0015 interfaces; persistence schema is owned by RFC-0015.
- Privileged development operations SHOULD emit structured events/audit records through RFC-0004/RFC-0017 and durable audit references through RFC-0015 where configured.
- Secrets MUST be redacted from REPL output, traces, session history, and diagnostics.
- Package separation, symbol visibility, lexical scope, and dynamic binding MUST NOT be treated as security boundaries.
- Untrusted code execution MUST use RFC-0012/RFC-0030 isolation.
- Attempts to mutate Kernel code/definitions through REPL or development APIs MUST fail closed and be auditable.

## 10. Common Lisp API Requirements

Conceptual development-session interfaces:

```lisp
(open-development-session ...)
(close-development-session ...)
(development-session-status ...)
(development-session-mode ...)
(eval-in-development-session ...)
(compile-and-load-system ...)
(inspect-development-session ...)
(connect-remote-repl ...)
(disconnect-remote-repl ...)
```

These interfaces describe architectural capabilities, not mandatory function signatures.

Image lifecycle, live programming, runtime introspection, and runtime change APIs are defined by RFC-0025. RFC-0016 MUST NOT expose duplicate Image Manager or Live Programming APIs. Runtime instance lifecycle/start/stop/drain/shutdown APIs belong to the bootstrap/application host (`ailh-boot`/`ailh-services`, future `ailh-operations`), not RFC-0016 or Kernel; development sessions consume host-owned Runtime instance services and do not define `create-runtime`/`start-runtime`/`stop-runtime` APIs. Development sessions do not expose legacy per-agent initialization or mutable Agent state APIs: Agent Definitions are registered through RFC-0009 `:agent-registry`, and execution creates Runs through RFC-0007 `:run-manager`.

## 11. Testing Strategy

Tests MUST cover:

- Development/Staging/Production mode policy enforcement.
- Development Session lifecycle, Context/Scope creation, and deterministic cleanup.
- Evaluation authorization, cancellation, deadline, output bounds, and audit behavior.
- Compile/load workflow delegation to RFC-0008/RFC-0014/RFC-0025 and rejection of direct Kernel mutation.
- Package/symbol workflow not being treated as a security boundary.
- Fiber/Scope resource cleanup and non-use of forced thread termination as normal control.
- Remote REPL disabled by default in Production and enforced authorization/bounds when enabled.
- Public introspection/image command delegation through RFC-0025 and RFC-0019 interfaces.

## 12. Acceptance Criteria

An implementation conforms to this RFC when:

1. REPL is available as a first-class development interface with explicit session and authorization context.
2. Development, Staging, and Production mode policies are enforced and fail closed.
3. Evaluations are bounded, cancelable, authorized, and auditable.
4. Compile/load and definition/plugin activation delegate to RFC-0008/RFC-0014/RFC-0025 contracts.
5. Development session resources are deterministically cleaned through Scope contracts.
6. Remote REPL is disabled by default in Production and secure/audited when explicitly enabled.
7. Kernel mutation attempts through development tools fail closed.
8. RFC-0016 defines no Image Manager, Image lifecycle, Live Programming model, Definition live-update lifecycle, CLOS hot-update lifecycle, or runtime state-migration lifecycle; all such behavior is owned by RFC-0025.
9. Workbench, CLI, and control tooling consume public RFC-0016 session APIs and RFC-0025/RFC-0014/RFC-0008 inspection APIs.
10. RFC-0016 defines no Runtime Manager or Runtime instance lifecycle APIs; sessions attach to host-managed Runtime instances owned by `ailh-boot`/`ailh-services` (future `ailh-operations`).

## 13. Relationship to Other RFCs

- **RFC-0002/0003:** Kernel fiber, context, scope, effect, plugin integration.
- **RFC-0004/0005:** Service registry/events and profile/composition selection for modes.
- **RFC-0008:** Plugin packaging, manifest v2, and Plugin Manager; lifecycle semantics are owned by RFC-0003 and plugin tools delegate to both.
- **RFC-0007/0009:** Agent Run execution and context runtime inspected/debugged by development sessions.
- **RFC-0012/0030:** Execution isolation and security boundaries for untrusted code.
- **RFC-0014:** Definition DSL and versioned Definition activation.
- **RFC-0015:** Persistence substrate for optional development audit references.
- **RFC-0017:** Observability, tracing, and debugging data integration.
- **RFC-0018:** Deployment/operations management surfaces and production REPL policy coordination.
- **RFC-0019:** Developer Workbench UI/CLI/control integration.
- **RFC-0023/0024:** Identity, authorization, approval, and audit governance.
- **RFC-0025:** Sole normative owner of Lisp Image lifecycle, Live Programming, Definition change protocols, and runtime introspection.
- **RFC-0028:** Execution checkpoint/undo/recovery semantics; development tooling invokes public APIs only.

## 14. Final Principles

Development tools MUST make the runtime inspectable and programmable through governed Lisp interfaces without duplicating lifecycle authorities.

- RFC-0025 owns Image and Live Programming behavior. RFC-0016 owns development workflows around it.
- REPL evaluation is not authorization; privileged operations require policy checks and audit.
- Kernel code and definitions are immutable in a running Image; development tools cannot bypass this boundary.
- Development resources are scope-owned and deterministically cleaned.
- Production access is secure, restricted, and auditable.

**AILisp Harness treats the Lisp development environment as a first-class, governed interface while preserving a single Image/Live Programming contract (RFC-0025) and an immutable Kernel.**
