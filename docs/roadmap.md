# Roadmap

The roadmap is organized into bounded milestones that can be planned,
implemented, tested, and reviewed independently. RFC numbering now follows
architecture and implementation dependency order (see the
[RFC index](rfcs/README.md)). The current runtime follows the All-Plugin
architecture described in [Architecture](architecture.md); future ownership and
dependency boundaries are recorded in the
[Future RFC Module Map](future-module-map.md).

Status vocabulary (whether work is refactored to the new RFC architecture and
accepted):

- **Refactored** — RFC scope is implemented according to the target module map,
  naming, and dependency rules and its acceptance tests pass.
- **Partial** — some RFC scope is refactored and accepted; remaining work is
  listed below.
- **Baseline** — only the pre-refactor implementation exists; it is input to the
  refactor and does not count as refactored/accepted.
- **Planned** — no implementation yet; prerequisites and owner boundaries exist.

The former **Complete** status is retired: pre-refactor features are recorded as
**Baseline** until they are rebuilt and accepted under the new RFCs. Checked
milestone boxes below record existing pre-refactor baseline evidence only.

## Current product scope

AILisp Harness is a personal Agent platform focused on session-level chat and
automation. **Session is the sole business persistence core**; Context is
provided by core context plugin services over session event projections rather
than a separate persistent business model. The runtime composes capabilities
from built-in core plugins and extension plugins through layered profiles,
versioned service contracts, and the capability-free bootstrap host.

Version `0.4.0` is the pre-refactor baseline (milestones M0–M35): plugin kernel and
All-Plugin composition, provider-independent model gateway and block streaming,
guarded tools and integrations, bounded agent/context runtime, durable
sessions, skills, workflows, orchestration, observability, and
CLI/control/Emacs interfaces. Under the new RFC architecture this baseline is
marked **Baseline**, not **Refactored**; the R0 target module map and status
definition are recorded in [Architecture decisions](architecture-decisions.md).

## Pre-refactor baseline (M0–M35, baseline)

| Milestone group | Refactor status | Pre-refactor delivered scope |
| --- | --- | --- |
| M0–M7 | Baseline | Engineering bootstrap; plugin kernel; model gateway abstraction; agent loop; tool permissions; session persistence/replay; skills/workflows/subagents; Emacs control interface |
| M8–M18 | Baseline | Event-sourced runtime; durable persistence/recovery; context governance/compaction; guarded tool pipeline/sandbox; streaming v2; concrete providers; plugin kernel 2.0; orchestration 2.0; control protocol/CLI; MCP/LSP; observability/hardening |
| M19–M25 | Baseline | Default runtime assembly/profile v2; built-in tools; interactive CLI/TUI; headless sessions/NDJSON; orchestration productization; plugin/profile management; ACP/SDK, multimodal attachments, advanced execution |
| M26–M35 | Baseline | Shared IR/JSON/config/application/events/platform foundation; model gateway telemetry; unified execution/security manager; persistence/checkpoints/recovery/leases; agent lifecycle; orchestration/workflow decomposition |

## RFC refactor status

| RFC | Area | Status | Refactor evidence and acceptance gap |
| --- | --- | --- | --- |
| RFC-0000 | Common Lisp engineering standard | Refactored | Engineering, naming, and documentation standards enforced by architecture/compliance suites |
| RFC-0001 | AILisp Harness architecture | Partial | R5 converged host/application layers: `ailh-runtime` deleted into `ailh-services`, narrow `ailh-management`, composition-only bootstrap host, canonical profiles, and CLI/control/ACP/SDK/Emacs adapted; future RFC-owned domains remain |
| RFC-0002 | Minimal kernel and runtime | Refactored | R1 refactored execution Fibers/Supervisors/cancellation in `ailh-kernel` + `ailh-platform`, structured Context metadata, resource-based Scope cleanup, and the controlled Effect handler pipeline; R3 completed explicit service lifecycle/definition/dependency/replacement semantics and event metadata/filter/sync-async dispatch/delivery semantics while keeping the kernel capability-free; K1–K12 conformance is tracked in [Kernel conformance](kernel-conformance.md) |
| RFC-0003 | Plugin lifecycle, context, scope, effects | Refactored | R1 refactored structured Context, resource owner/scope resources, deterministic cleanup, and Effect Handler/Pipeline contracts; R2 completed the Discovered→Unloaded lifecycle state machine, plugin manager operations, manifest service/event declarations, dependency-aware shutdown, and failure-isolation acceptance; K3/K7/K10 add lifecycle-gated Effects and the tool `:tool/execute` pilot |
| RFC-0004 | Service registry and event system | Refactored | R3 implements closed service lifecycle states (Registered/Initialized/Available/Unavailable/Failed/Unregistered, only Available resolvable), full service definition fields, required/optional dependency constraints and cycle detection, controlled replacement with compatibility/consumer-impact checks and fail-safe behavior, governance authorizers, immutable runtime-event metadata, event contract validation, subscription filters/priorities/cleanup, synchronous and asynchronous dispatch, handler failure isolation/reporting, and explicit in-memory delivery semantics |
| RFC-0005 | Plugin composition, profiles, bundles | Refactored | R4 implements Bundle/Profile/Composition/Plan/Lock Manifest models, recursive versioned bundle resolution, fixed five-tier configuration precedence (Plugin Defaults → Bundle → Profile → Environment → Explicit Runtime Overrides), deterministic dependency/conflict resolution, governed activation with approval hooks, lifecycle activation/deactivation, diff-based profile switching with active-execution protection and rollback, and safe lock-manifest round-trip generation; R5 converges canonical profile-file loading, runtime config assembly, and host composition into `ailh-services`/`ailh-boot`; accepted by `:ailh-composition`, `:ailh-management-m24`, and host composition tests |
| RFC-0006 | Model Gateway and provider protocol | Partial | K11 bridges model request contexts to Kernel Context/Scope/cancellation and runs gateway requests in managed Fibers (`t/llm/llm-retry-tests.lisp`); gateway, message IR, block streaming, providers, credentials, routing/fallback, retries, capability catalogs, token/cost, and multimodal blocks remain baseline; full RFC-0006 refactor pending |
| RFC-0007 | Agent run lifecycle | Refactored | `ailh-agent-protocol` defines canonical Run states/transitions, Run limits/counters/results, Agent Loop contract, Run Manager contract, and Run conditions; `ailh-agent-runtime` implements the RFC-0007 Run Manager, lifecycle/limits/timeout/cancellation/finalization cleanup, Run events/persistence, and `:core/run-manager` service plugin; legacy agent definitions/instances/runs remain compatible in `ailh-agent-lifecycle` |
| RFC-0008 | Plugin packaging and Plugin Manager | Refactored | R2 manifest v2 (Kernel compatibility, dependencies, lifecycle entry points, provided/consumed services, published/subscribed events, configuration, capabilities, permissions, metadata), `define-plugin` declarative DSL, Plugin Manager Discover/Register/Resolve/Initialize/Activate/Deactivate/Stop/Unload/Restart/Replace/Recover, lifecycle health/migrate entry points, health-changed/replaced lifecycle events, deterministic dependency ordering/cycle detection, shutdown timeouts, failure isolation, controlled recovery, transactional replace/upgrade, and plugin store/management |
| RFC-0009 | Agent Runtime and context management | Refactored | Immutable Agent Definition registry API (`get-agent-definition`, `validate-agent-definition`, `register-agent-definition-version`), deterministic immutable Context Snapshot/segments/sources/provenance/untrusted marking/window checks in `ailh-context`, run-level context controller contracts, handoff transfer model/state machine/orchestration over `:run-manager`, `define-agent`/`define-agent-policy` DSL, and RFC runtime event contracts; default Agent Loop implements the RFC-0007 loop contract |
| RFC-0010 | Session/Workspace/Task/Artifact domain | Refactored | `ailh-session` Session aggregate lifecycle/relationships, new `ailh-workspace` Workspace domain, new `ailh-task` Task domain with dependency DAG/completion criteria/retry, and `ailh-content` Artifact lifecycle/version/provenance/retention with replaceable stores and `:workspace-service`/`:task-service`/`:artifact-service` contracts; `ailh-orchestration` and `ailh-workflow` consume `ailh-task`; RFC-0010 domain events and authorization/ownership/retention checks |
| RFC-0011 | Multi-agent orchestration | Partial | K11 scheduler, coordination/debate callbacks, and managed subagents use managed Kernel Fibers with explicit Context/Scope ownership; task DAGs, planning/jobs, groups, budgets, handoffs, supervisors, blackboard, and security-aware selection remain baseline |
| RFC-0012 | Execution backend and security isolation | Baseline | Execution service/backends/profiles/quotas, container/remote protocol models, sandbox policy, terminal/browser/computer/worktree adapters exist; concrete container/remote transports and OS-enforced quotas remain |
| RFC-0013 | Memory and knowledge | Planned | Session-level persistence only; no `ailh-memory` subsystem |
| RFC-0014 | Lisp-native DSL and definition versioning | Baseline | `ailh-definition-registry` descriptors/versions and `ailh-config` schema validation exist; `ailh-dsl` macros, expansion introspection, activation/audit helpers remain |
| RFC-0015 | Persistence and event sourcing substrate | Baseline | Persistence substrate documented and partially implemented: repositories/state/event/checkpoint-payload/definition-snapshot stores, outbox/inbox, idempotency, lease/recovery-support records; execution recovery semantics are owned by RFC-0028 |
| RFC-0016 | Development environment and REPL integration | Baseline | REPL/CLI workflows and development sessions exist; mode policies, session bounds/audit, remote REPL governance, compile/load delegation, and workbench integration remain; Image/Live Programming lifecycle is owned by RFC-0025 |
| RFC-0017 | Observability, tracing, evaluation, quality | Baseline | Telemetry, spans/metrics/logs, provenance/cost records, OTLP exporters, session-event bridge exist; evaluation datasets/evaluators/scoring/regression/quality gates remain |
| RFC-0018 | Deployment, operations and HA | Baseline | Host-owned Runtime instance lifecycle, runtime lease/epoch fencing, recovery manager, health/readiness reports, shutdown/recovery exist; deployment/upgrade/backup/restore, operations-coordinated lease/worker registry/scheduler recovery and HA failover remain; no Kernel Runtime Manager or lease/scheduler primitives |
| RFC-0019 | Developer experience and workbench | Baseline | CLI/TUI, control protocol, ACP/SDK, Emacs, diagnostics, inspect/replay tools exist; workbench read models and consoles remain |
| RFC-0020 | Testing, simulation and reliability | Baseline | Deterministic offline suites, recorded-provider fixtures, fault-injection/security/stress/property/portability tests exist; reusable `ailh-testing` simulation DSL and scenario contracts remain |
| RFC-0021 | Workflow, planning and durable execution | Partial | K11 parallel workflow activities run in managed Kernel Fibers with ordered results; sequential/versioned DAG workflows, durable events/projections, approvals, timers/signals, retries/compensation, and parser limitation remain baseline |
| RFC-0022 | Skills, tool discovery and marketplace | Partial | K10 routes guarded tool execution through the Kernel `:tool/execute` Effect pipeline when an executor has an Effect pipeline; skills catalog/selection/lazy loading, guarded tool registry/pipeline, built-ins, and MCP/LSP integrations remain baseline; generic capability metadata/discovery delegates to RFC-0029, runtime composition to RFC-0005, and external marketplace distribution/signing/trust remain |
| RFC-0023 | Identity, authorization and trust | Baseline | Security principal/request/policy decision/capability delegation/revocation/audit pipeline exists; identity/authentication/tenant/trust evidence/federation providers remain |
| RFC-0024 | Governance, oversight and policy lifecycle | Baseline | Governance/approval hooks, risk level, decision audit, durable workflow approvals exist; policy lifecycle/simulation/rollback, dual approval, oversight sessions, emergency control remain |
| RFC-0025 | Lisp image, live programming and introspection | Baseline | Sole normative owner for image/live-programming/introspection: kernel introspection, definition registry, plugin upgrade/rollback, REPL/CLI integration exist; Image Manager, image lifecycle/compatibility, definition management and controlled redefinition APIs remain |
| RFC-0026 | Self-modification, validation and recovery | Planned | No `ailh-change`; Change/ChangeSet lifecycle, validation pipeline, deployment and recovery managers not implemented |
| RFC-0027 | RLM and recursive inference runtime | Planned | No `ailh-inference`; recursive inference runtime not implemented |
| RFC-0028 | Execution checkpoint, undo and recovery | Baseline | Sole semantic owner for checkpoint scope/selection/restore, undo/compensation, recovery plans/operations/lifecycle, and resumption; persistence checkpoints/snapshots/leases and agent run checkpoint/resume exist; undo/compensation records, recovery plans/operations, execution journal API remain |
| RFC-0029 | Capability discovery and resolution | Baseline | Kernel service registry, plugin/service contracts and RFC-0005 composition exist; `ailh-capability` plugin-layer capability catalog/query/resolution results remain; no second registry or composition lifecycle |
| RFC-0030 | Production runtime isolation and security boundaries | Baseline | Security manager, execution isolation/quota plans, sandbox policy, protected plugin trust, redaction exist; `ailh-isolation` isolation levels, tenant isolation, OS sandbox/container/VM providers and incident containment remain |


Kernel conformance evidence for K1–K12 and upper-layer Fiber/Effect adoption is tracked in [Kernel conformance](kernel-conformance.md).

## Stable baseline and implementation gate (P2 — frozen)

The frozen Kernel/Plugin/Service/Event/Composition baseline is RFC-0002,
RFC-0003, RFC-0004, RFC-0005, and RFC-0008. RFC-0003 is the sole plugin
lifecycle semantics owner; RFC-0008 owns plugin packaging, manifest v2, and
Plugin Manager implementation. After the baseline freeze, implementation
proceeds in dependency order: RFC-0007 Run execution substrate, then RFC-0009
Agent Runtime/Context, then RFC-0010 Session/Workspace/Task/Artifact domain
layer. All remaining RFCs MUST integrate through stable plugin/service/Effect
contracts. A new Kernel mechanism requires an explicit ADR, at least two
independent upper-layer consumers, and a versioned compatibility/migration plan
(ADR D51). Cross-RFC ownership, Run/Agent/Task terminology, dependency order,
and provider boundaries are normalized by ADR D52.

## Phase 2 contract design (R6 — design complete)

R6 freezes the Phase 2 interfaces and ADRs before implementation: RFC-0007 Run
Manager state/events/API replacing the baseline Run registry state; RFC-0010
Session/Workspace/Task/Artifact ownership including independent
`ailh-workspace`/`ailh-task` and Artifact staying in `ailh-content`; RFC-0006/
0009 model gateway/runtime/context under service/event/effect contracts;
RFC-0012/0030 execution backend vs isolation provider boundaries; RFC-0015/0028
persistence vs recovery boundaries; and RFC-0021/0022 workflow/tool/skill
adaptation. See [Phase 2 contracts](phase-2-contracts.md) and ADRs D40–D45.
M37 implements RFC-0007/0009/0010 (`ailh-agent-runtime`, `ailh-workspace`,
`ailh-task`, and `:artifact-service`); remaining Phase 2 implementation tasks
are tracked in M37–M48.

## Remaining milestones

### M36 — Core runtime contract convergence (refactored)

- [x] Context, service registry, typed events, scopes, resource ownership,
  plugin lifecycle, introspection, transactional startup/replace/upgrade.
- [x] Layered profiles/patches, core bundles, trusted plugins, composition
  metadata, plugin store and health management.
- [x] R1: execution Fiber/Supervisor/cancellation abstraction in `ailh-kernel`
  with platform-owned default implementation (`platform-fiber`),
  parent-child cancellation propagation, failure reporting, and execution
  metadata.
- [x] R2: Plugin Manager with Discover/Register/Resolve/Initialize/Activate/
  Deactivate/Stop/Unload/Restart/Recover operations and unified
  Discovered→Registered→Resolved→Initialized→Activated→Deactivating→Stopped→Unloaded/Failed
  lifecycle; manifest v2 with Kernel compatibility, structured dependencies,
  lifecycle entry points, provided/consumed services and published/subscribed
  events, configuration requirements, capabilities, permissions, and metadata;
  legacy state machine and manifest fields removed; dependency ordering/cycle
  detection, dependency-aware shutdown, bounded shutdown timeouts, failure
  isolation, and controlled recovery accepted.
- [x] R3: Service Registry and Event System rewrite (RFC-0004): explicit
  service lifecycle states and transitions, definition contract/interface/
  implementation/version/owner/configuration/metadata fields, required/optional
  dependency constraints and cycle detection, controlled replacement with
  consumer-impact analysis and fail-safe rejection, governance authorizers,
  immutable event metadata, contract validation, subscription filters and
  priorities, scope/owner cleanup, sync/async dispatch with deterministic
  waiting, handler failure isolation/reporting, and documented in-memory
  delivery semantics; verified by the `:ailh-service-event` suite and full
  quality gate.
- [x] R1: structured Context fields with arbitrary context-key DI removed,
  unique scope ids/status/cancellation/resources, and controlled
  Effect/EffectHandler/EffectPipeline execution with policy, authorization,
  cancellation, deadline, and audit metadata.
- [x] R4: RFC-0005 Composition Manager rewrite: Bundle/Profile/Composition/
  Composition Plan/Composition Lock Manifest models, recursive versioned bundle
  resolution with constraint/cycle/duplicate validation and deterministic
  digests, fixed five-tier configuration precedence, profile `:extends`
  inheritance, deterministic activation ordering, dependency/version/conflict/
  missing-plugin validation, governance allowlists/denylists/approved
  versions/capabilities/environment/config permissions/fail-closed activation
  approval, activate/deactivate lifecycle, profile switching diff and
  dependency-safe order with active-execution protection and failure rollback,
  schema-version 1 lock manifest read/write, and management/runtime integration;
  verified by the `:ailh-composition` suite.
- [x] R5: Host/application convergence: deleted `ailh-runtime` and folded its
  runtime configuration, profile-file loading, time context, health, and host
  facades into `ailh-services`; narrowed `ailh-management` to plugin-store
  management; made `ailh-boot` composition-only with active composition/tree
  state; adapted CLI, control, ACP/SDK, and Emacs to Composition/Plugin/Service
  contracts and composition/lock-manifest inspection; migrated examples,
  scripts, and canonical `:version`/`:configuration`/`:bundles`/`:plugins`
  profiles; verified by boot, composition, management, services, conformance,
  acceptance, and architecture suites.
- [x] P0-4 boundary freeze: Runtime instance lifecycle is host orchestration
  (`ailh-boot`/`ailh-services`, future `ailh-operations`), not a Kernel
  component; Kernel exposes only kernel start/stop and
  Context/Scope/Fiber/Effect/Service/Event/Plugin mechanisms; RFC-0018 runtime
  leases/fencing, worker registry, and scheduler recovery belong to future
  `ailh-operations`/existing `ailh-persistence` plugin capabilities.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M37 — Agent run lifecycle and domain model convergence (refactored)

- [x] Agent definitions/instances/runs, manager, scheduler, middleware,
  pause/resume/checkpoint/recovery (legacy compatibility surface retained in
  `ailh-agent-lifecycle` while consumers migrate to Run Manager).
- [x] Session log/projections/replay/fork/export, content/artifact stores, task
  records.
- [x] Align Run lifecycle states/events with RFC-0007
  (created/queued/starting/running/waiting/finalizing/terminal including
  timed-out) and independent Run Manager API: `ailh-agent-protocol` Run value
  objects/conditions/contracts, `ailh-agent-runtime` Run Manager and
  `:core/run-manager` service plugin, Run lifecycle persistence/events,
  deterministic limits/timeout/cancellation/handoff tests, and RFC-0009 Agent
  Definition registry API/DSL/context snapshots.
- [x] Add first-class `ailh-workspace` and `ailh-task` domain entities,
  ownership/access rules, lifecycles, dependency DAG/completion criteria,
  cross-entity stable references/retention policies, and Session/Artifact
  lifecycle/provenance/versioning for RFC-0010 (`:core/workspace`,
  `:core/task`, `:artifact-service` and RFC-0010 domain events).
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M38 — Identity, authorization, trust, and governance (baseline)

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

### M39 — Capability discovery and runtime composition (baseline)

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

### M41 — Lisp-native DSL and definition versioning (baseline)

- [x] Versioned definition descriptors/registry and declarative configuration
  schema/validation foundation.
- [ ] Add `ailh-dsl` macros for agents, tools, workflows, models, policies,
  memory, plugins and runtimes over public CLOS APIs.
- [ ] Add compile-time validation, expansion introspection, immutable versions,
  activation and audit hooks; keep direct CLOS/GF APIs first-class.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M42 — Lisp image, live programming, and self-modification (baseline)

- [x] Kernel introspection, Definition Registry, plugin upgrade/rollback,
  REPL/CLI development workflows.
- [ ] Add `ailh-image`: image lifecycle/metadata/compatibility, image
  bootstrap, build manifest/artifact compatibility, hot update/rollback and
  state migration (RFC-0025).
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

### M44 — Execution checkpoint, undo, and recovery (baseline)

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

### M45 — Production runtime isolation and security boundaries (baseline)

- [x] Security manager, execution profiles/backends, quota/isolation plans,
  sandbox policy, protected plugin trust, secret reference redaction.
- [x] Abstract container/remote isolation models and L3/L5 profiles.
- [ ] Add `ailh-isolation`: isolation levels 0–4, trust/security boundary
  profiles and OS process/sandbox/container/VM enforcement providers.
- [ ] Add concrete container/remote-worker transports and OS-enforced quotas;
  complete filesystem/process/network isolation, tenant separation, secret
  isolation and incident containment (RFC-0012/RFC-0030).
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M46 — Evaluation, testing, and development workbench (baseline)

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

### M47 — Deployment, operations, and high availability (baseline)

- [ ] Add `ailh-operations`: deployment/upgrade/backup/restore/rolling/
  blue-green primitives, supervision, runtime lease/fencing coordination,
  worker registry, scheduler recovery coordination and explicit HA
  ownership/failover; operate through host-owned Runtime instance lifecycle
  (`ailh-boot`/`ailh-services`) and `ailh-persistence` lease records.
- [ ] Promote runtime leases/epoch fencing and health/readiness into
  lifecycle-coordinated operations while keeping single-node local execution
  the default; optional relational persistence backends remain opt-in; Kernel
  adds no runtime manager, lease, scheduler, or worker-registry primitives.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M48 — Skills, tool discovery, and capability marketplace (baseline)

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
