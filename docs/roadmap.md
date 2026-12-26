# Roadmap

The roadmap is organized into bounded milestones that can be planned,
implemented, tested, and reviewed independently. RFC numbering now follows
architecture and implementation dependency order (see the
[RFC index](rfcs/README.md)). The current runtime follows the All-Plugin
architecture described in [Architecture](architecture.md); future ownership and
dependency boundaries are recorded in the
[Future RFC Module Map](future-module-map.md).

Status vocabulary:

- **Complete** — implemented and covered by automated tests/quality gates.
- **Partial** — core subset implemented; remaining work is listed as unchecked
  tasks below.
- **Planned** — no implementation yet; prerequisites and owner boundaries exist.

## Current product scope

AILisp Harness is a personal Agent platform focused on session-level chat and
automation. **Session is the sole business persistence core**; Context is
provided by core context plugin services over session event projections rather
than a separate persistent business model. The runtime composes capabilities
from built-in core plugins and extension plugins through layered profiles,
versioned service contracts, and the capability-free bootstrap host.

Version `0.4.0` is the completed baseline (milestones M0–M35): plugin kernel and
All-Plugin composition, provider-independent model gateway and block streaming,
guarded tools and integrations, bounded agent/context runtime, durable
sessions, skills, workflows, orchestration, observability, and
CLI/control/Emacs interfaces.

## Completed baseline (M0–M35, complete)

| Milestone group | Status | Delivered scope |
| --- | --- | --- |
| M0–M7 | Complete | Engineering bootstrap; plugin kernel; model gateway abstraction; agent loop; tool permissions; session persistence/replay; skills/workflows/subagents; Emacs control interface |
| M8–M18 | Complete | Event-sourced runtime; durable persistence/recovery; context governance/compaction; guarded tool pipeline/sandbox; streaming v2; concrete providers; plugin kernel 2.0; orchestration 2.0; control protocol/CLI; MCP/LSP; observability/hardening |
| M19–M25 | Complete | Default runtime assembly/profile v2; built-in tools; interactive CLI/TUI; headless sessions/NDJSON; orchestration productization; plugin/profile management; ACP/SDK, multimodal attachments, advanced execution |
| M26–M35 | Complete | Shared IR/JSON/config/application/events/platform foundation; model gateway telemetry; unified execution/security manager; persistence/checkpoints/recovery/leases; agent lifecycle; orchestration/workflow decomposition |

## RFC completion status

| RFC | Area | Status | Current evidence and remaining gap |
| --- | --- | --- | --- |
| RFC-0000 | Common Lisp engineering standard | Complete | Engineering, naming, and documentation standards enforced by architecture/compliance suites |
| RFC-0001 | AILisp Harness architecture | Complete | All-Plugin runtime: bootstrap host, kernel/platform/foundation, core and extension plugins, host modes |
| RFC-0002 | Minimal kernel and runtime | Partial | Context, service registry, typed events, scopes, effect fibers, plugin lifecycle, introspection exist in `ailh-kernel`/`ailh-platform`; generic fiber/supervision contract and generalized effect-handler pipeline remain |
| RFC-0003 | Plugin lifecycle, context, scope, effects | Partial | Transactional lifecycle, scopes, effect ownership, context propagation, replace/upgrade exist; full Discovered→Unloaded state contract and manifest event/service declarations remain |
| RFC-0004 | Service registry and event system | Partial | Scoped service registry, dependency resolution, provider replacement, typed event catalog and sync/async/cascade dispatch exist; explicit service lifecycle states and delivery-guarantee documentation remain |
| RFC-0005 | Plugin composition, profiles, bundles | Partial | Layered profiles/patches, `:plugin-bundles`, core bundles, trusted plugins, composition metadata and plugin management exist; lock manifest and profile-switch API remain |
| RFC-0006 | Model Gateway and provider protocol | Complete | Gateway, message IR, block streaming, providers, credentials, routing/fallback, retries, capability catalogs, token/cost, multimodal blocks |
| RFC-0007 | Agent Runtime and context management | Complete | Event-sourced agent loop, state machine, hooks/controls, context governance/budgets/compaction/artifacts, runtime protocol |
| RFC-0008 | Plugin packaging and lifecycle | Complete | `plugin.sexp`/catalog manifests, safe parsing, dependencies/versions, transactional boot/replace/upgrade, plugin store/management |
| RFC-0009 | Agent run lifecycle | Partial | Agent definitions/instances/runs, manager, scheduler, pause/resume, checkpoints, recovery, middleware exist; full Run Manager state set/events (starting/waiting/finalizing/timed out) remain |
| RFC-0010 | Session/Workspace/Task/Artifact domain | Partial | Session log/projections/replay/fork/export, content/artifact stores, task records exist; first-class Workspace domain/lifecycle and retention policy remain |
| RFC-0011 | Multi-agent orchestration | Complete | Task DAGs, planning/jobs, groups, coordination strategies, budgets, handoffs, supervisors, blackboard, security-aware selection |
| RFC-0012 | Execution backend and security isolation | Partial | Execution service/backends/profiles/quotas, container/remote protocol models, sandbox policy, terminal/browser/computer/worktree adapters exist; concrete container/remote transports and OS-enforced quotas remain |
| RFC-0013 | Memory and knowledge | Planned | Session-level persistence only; no `ailh-memory` subsystem |
| RFC-0014 | Lisp-native DSL and definition versioning | Partial | `ailh-definition-registry` descriptors/versions and `ailh-config` schema validation exist; `ailh-dsl` macros, expansion introspection, activation/audit helpers remain |
| RFC-0015 | Persistence, event sourcing and recovery | Complete | State/event/checkpoint/definition stores, outbox/inbox, idempotency, reconciliation, leases, recovery manager, memory/file backends; optional relational backends documented |
| RFC-0016 | Lisp image lifecycle and live programming | Partial | Kernel introspection, plugin upgrade/rollback, REPL/CLI workflows exist; Image Manager, build manifest/compatibility, hot update/rollback and state migration remain |
| RFC-0017 | Observability, tracing, evaluation, quality | Partial | Telemetry, spans/metrics/logs, provenance/cost records, OTLP exporters, session-event bridge exist; evaluation datasets/evaluators/scoring/regression/quality gates remain |
| RFC-0018 | Deployment, operations and HA | Partial | Runtime leases/epoch fencing, recovery manager, health/readiness reports, shutdown/recovery exist; deployment/upgrade/backup/restore, worker registration and HA failover remain |
| RFC-0019 | Developer experience and workbench | Partial | CLI/TUI, control protocol, ACP/SDK, Emacs, diagnostics, inspect/replay tools exist; workbench read models and consoles remain |
| RFC-0020 | Testing, simulation and reliability | Partial | Deterministic offline suites, recorded-provider fixtures, fault-injection/security/stress/property/portability tests exist; reusable `ailh-testing` simulation DSL and scenario contracts remain |
| RFC-0021 | Workflow, planning and durable execution | Complete | Sequential and versioned DAG workflows, durable events/projections, approvals, timers/signals, retries/compensation; documented parser limitation |
| RFC-0022 | Skills, tool discovery and marketplace | Partial | Skills catalog/selection/lazy loading, guarded tool registry/pipeline, built-ins, MCP/LSP integrations exist; external marketplace distribution/signing/trust remain |
| RFC-0023 | Identity, authorization and trust | Partial | Security principal/request/policy decision/capability delegation/revocation/audit pipeline exists; identity/authentication/tenant/trust evidence/federation providers remain |
| RFC-0024 | Governance, oversight and policy lifecycle | Partial | Governance/approval hooks, risk level, decision audit, durable workflow approvals exist; policy lifecycle/simulation/rollback, dual approval, oversight sessions, emergency control remain |
| RFC-0025 | Lisp image, live programming and introspection | Partial | Kernel introspection, definition registry, plugin upgrade/rollback, REPL/CLI exist; image lifecycle, definition management and controlled redefinition APIs remain |
| RFC-0026 | Self-modification, validation and recovery | Planned | No `ailh-change`; Change/ChangeSet lifecycle, validation pipeline, deployment and recovery managers not implemented |
| RFC-0027 | RLM and recursive inference runtime | Planned | No `ailh-inference`; recursive inference runtime not implemented |
| RFC-0028 | Execution checkpoint, undo and recovery | Partial | Persistence checkpoints/snapshots/idempotency/reconciliation/leases/recovery manager and agent run checkpoint/resume exist; undo/compensation records, recovery plans/operations, execution journal API remain |
| RFC-0029 | Capability discovery and runtime composition | Partial | Kernel service registry, plugin/service contracts and runtime composition exist; `ailh-capability` capability contracts, discovery/resolution queries and composition plans remain |
| RFC-0030 | Production runtime isolation and security boundaries | Partial | Security manager, execution isolation/quota plans, sandbox policy, protected plugin trust, redaction exist; `ailh-isolation` isolation levels, tenant isolation, OS sandbox/container/VM providers and incident containment remain |

## Remaining milestones

### M36 — Core runtime contract convergence (partial)

- [x] Context, service registry, typed events, scopes, effect fibers, plugin
  lifecycle, introspection, transactional startup/replace/upgrade.
- [x] Layered profiles/patches, core bundles, trusted plugins, composition
  metadata, plugin store and health management.
- [ ] Define generic runtime Fiber/supervision and cancellation propagation
  contracts behind `ailh-platform`.
- [ ] Align plugin lifecycle state names/transitions and manifest
  provides/consumes service/event declarations with RFC-0003.
- [ ] Add explicit service lifecycle states and event delivery-guarantee
  metadata for RFC-0004.
- [ ] Add generalized effect-handler pipeline contracts and audit metadata.
- [ ] Add composition lock manifests, profile-switch API, and bundle version
  validation for RFC-0005.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M37 — Agent run lifecycle and domain model convergence (partial)

- [x] Agent definitions/instances/runs, manager, scheduler, middleware,
  pause/resume/checkpoint/recovery.
- [x] Session log/projections/replay/fork/export, content/artifact stores, task
  records.
- [ ] Align Run lifecycle states/events with RFC-0009
  (created/queued/starting/running/waiting/finalizing/terminal including
  timed-out) and independent Run Manager API.
- [ ] Add first-class `ailh-workspace` domain entity, ownership/access rules,
  lifecycle, and cross-entity stable references/retention policies for
  RFC-0010.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M38 — Identity, authorization, trust, and governance (partial)

- [x] Security principal/request/policy decision, capability
  issue/delegate/revoke, approval/governance hooks, correlated audit pipeline.
- [x] Protected service contracts, external provider trust, and fail-closed
  authorization boundaries.
- [ ] Add `ailh-identity`: identity/principal registry, authentication and
  credential providers, tenant/scope boundaries, delegation-chain/trust
  evidence/federation adapters.
- [ ] Add `ailh-governance`: risk classification, behavior boundaries, policy
  lifecycle/versioning/simulation/rollback, dual approval, oversight sessions,
  emergency control.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M39 — Capability discovery and runtime composition (partial)

- [x] Kernel service registry, plugin/service dependency contracts, runtime
  service composition, contract inventory and protected contracts.
- [ ] Add `ailh-capability`: capability contracts/registry, discovery queries,
  provider resolution and composition plans with explainable selection.
- [ ] Keep discovery distinct from authorization and route invocation through
  the Effect/governance pipeline.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M40 — Memory and knowledge (planned)

- [ ] Add `ailh-memory`: working/episodic/semantic/procedural memory models,
  scopes, provenance, permissions, retention/consolidation, hybrid retrieval,
  knowledge graph and backend protocols.
- [ ] Integrate opt-in retrieval with session/context/artifact seams without
  making memory authoritative over instructions or policy.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M41 — Lisp-native DSL and definition versioning (partial)

- [x] Versioned definition descriptors/registry and declarative configuration
  schema/validation foundation.
- [ ] Add `ailh-dsl` macros for agents, tools, workflows, models, policies,
  memory, plugins and runtimes over public CLOS APIs.
- [ ] Add compile-time validation, expansion introspection, immutable versions,
  activation and audit hooks; keep direct CLOS/GF APIs first-class.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M42 — Lisp image, live programming, and self-modification (partial)

- [x] Kernel introspection, Definition Registry, plugin upgrade/rollback,
  REPL/CLI development workflows.
- [ ] Add `ailh-image`: image lifecycle/metadata/compatibility, image
  bootstrap, build manifest/artifact compatibility, hot update/rollback and
  state migration (RFC-0016/RFC-0025).
- [ ] Add runtime definition management, controlled redefinition, structured
  introspection protocols and change history (RFC-0025).
- [ ] Add `ailh-change`: Change/ChangeSet lifecycle, validation pipeline,
  risk approval, controlled deployment, recovery and audit (RFC-0026).
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M43 — Recursive inference runtime (planned)

- [ ] Add `ailh-inference`: Inference/Inference Node/Child Inference,
  programmable Context Environment, recursive executor, result manager,
  inference budgets and traces.
- [ ] Inherit identity/policy/budget constraints for child inferences and route
  model/tool calls through authorized adapters and Effect/governance controls.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M44 — Execution checkpoint, undo, and recovery (partial)

- [x] Persistence checkpoint stores, definition snapshots, idempotency,
  outbox/inbox, reconciliation, runtime leases and recovery manager.
- [x] Agent run pause/resume/checkpoint/recovery and session replay/fork.
- [ ] Add `ailh-recovery`: Undo records, reversible/compensatable/irreversible
  operation categories, recovery plans/operations, execution journal API and
  cross-domain checkpoint compatibility.
- [ ] Add explicit captured/referenced/reconstructible state declarations,
  integrity/compatibility validation, and unknown-outcome reconciliation before
  resumption (RFC-0028).
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M45 — Production runtime isolation and security boundaries (partial)

- [x] Security manager, execution profiles/backends, quota/isolation plans,
  sandbox policy, protected plugin trust, secret reference redaction.
- [x] Abstract container/remote isolation models and L3/L5 profiles.
- [ ] Add `ailh-isolation`: isolation levels 0–4, trust/security boundary
  profiles and OS process/sandbox/container/VM enforcement providers.
- [ ] Add concrete container/remote-worker transports and OS-enforced quotas;
  complete filesystem/process/network isolation, tenant separation, secret
  isolation and incident containment (RFC-0012/RFC-0030).
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M46 — Evaluation, testing, and development workbench (partial)

- [x] Telemetry/spans/metrics/logs, provenance/cost records, OTLP exporters;
  deterministic offline fixtures and comprehensive test suites; CLI/TUI,
  control protocol, ACP/SDK, Emacs and diagnostics.
- [ ] Add `ailh-evaluation`: datasets, evaluators, scoring, regression
  comparison, quality gates and human feedback over trace/event records.
- [ ] Add `ailh-testing`: reusable simulation DSL, deterministic
  clock/provider/tool/environment fixtures, fault scenarios and contract
  suites.
- [ ] Add `ailh-devtools`: workbench read models/commands, trace explorer,
  agent inspector, definition studio, model playground, tool/memory/evaluation
  consoles.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M47 — Deployment, operations, and high availability (planned)

- [ ] Add `ailh-operations`: deployment/upgrade/backup/restore/rolling/
  blue-green primitives, supervision, worker registration, scheduler recovery
  coordination and explicit HA ownership/failover.
- [ ] Promote runtime leases/epoch fencing and health/readiness into
  lifecycle-coordinated operations while keeping single-node local execution
  the default; optional relational persistence backends remain opt-in.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M48 — Skills, tool discovery, and capability marketplace (partial)

- [x] Skills definitions/catalogs/selection/lazy loading, guarded tool
  registry/pipeline, built-in tools, MCP/LSP integrations.
- [ ] Add marketplace distribution/install/update metadata, signing/trust
  verification, and identity/governance integration for external skill/tool
  packages.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

The [Future RFC Module Map](future-module-map.md) is the authoritative ownership
and dependency guide for all M36–M48 work; each implementation milestone must
satisfy its RFC acceptance criteria, documentation requirements, and the
quality gate in `./scripts/check.sh`.
