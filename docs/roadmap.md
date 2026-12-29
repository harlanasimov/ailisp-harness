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
milestone boxes record completed implementation/refactor evidence accepted by
the tests and quality gate.

## Pre-1.0 development policy

Before the 1.0 release, every development task may make breaking changes
directly: no compatibility code, legacy aliases, or migration plan is required.
Implement the target RFC contract, remove superseded modules/services/APIs/
events in the same change, update the service catalog, contract matrix, tests,
and documentation, and keep `./scripts/check.sh` green. The Kernel change gate
below still requires an explicit ADR and at least two independent upper-layer
consumers before adding a new Kernel mechanism; compatibility/migration
requirements apply to post-1.0 releases.

## Current product scope

AILisp Harness is a personal Agent platform focused on session-level chat and
automation. **Session is the sole business persistence core**; Context is
provided by core context plugin services over session event projections rather
than a separate persistent business model. The runtime composes capabilities
from built-in core plugins and extension plugins through layered profiles,
versioned service contracts, and the capability-free bootstrap host.

Version `0.6.0` delivers milestones M38A and M38 (identity/trust scope):
RFC-0015 persistence substrate convergence (memory/file/PostgreSQL/SQLite
providers, owning-domain codecs, durable outbox, and storage-only recovery
primitives) and the RFC-0023 identity/authorization/trust substrate
(`ailh-identity`, fail-closed security integration, tenant isolation,
delegation/trust/federation, and append-only security audit) are Refactored.
The 0.5.0/M37A release delivered RFC-0006 Model Gateway/provider protocol and
RFC-0007/0009 Agent Runtime convergence. The pre-refactor `0.4.0` baseline
(milestones M0–M35) contained the plugin
kernel, provider-independent model gateway, guarded tools/integrations,
bounded agent/context runtime, durable sessions, skills, workflows,
orchestration, observability, and CLI/control/Emacs interfaces; it is recorded
as **Baseline**, not **Refactored** under the new RFC architecture. The R0
target module map and status definition are recorded in
[Architecture decisions](architecture-decisions.md).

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
| RFC-0006 | Model Gateway and provider protocol | Refactored | Message IR, model request/response/usage, canonical stream events/envelope, typed error categories, capability negotiation, retry policy, routing/fallback preservation, request-context propagation, deterministic middleware, model router strategies/aliases, circuit breaker/health states, access policy, idempotency/uncertain execution, redaction, and token/cost accounting are aligned and covered by `t/llm/rfc0006-contract-tests.lisp` and `t/llm/gateway-policy-resilience-tests.lisp`; `:model/complete`/`:model/stream-open` Effect handlers are registered by `:core/model-gateway` and Agent Runtime/MCP sampling route model calls through the Kernel Effect pipeline with policy/authorization/cancellation/deadline/budget/audit enforcement; `:model/request-*`/`:model/stream-*` events, observability usage/cost aggregation, and persistence/outbox codecs are covered by `t/llm/model-event-tests.lisp` and `t/agent/model-event-persistence-tests.lisp`; DeepSeek/OpenAI-compatible/Anthropic/Gemini adapter plugins and offline recorded fixtures are covered by `t/llm/provider-contract-tests.lisp`; non-blocking post-0.5.0 hardening is tracked in [RFC-0006 gap matrix](rfc-0006-gap-matrix.md) |
| RFC-0007 | Agent run lifecycle | Refactored | `ailh-agent-protocol` defines canonical Run states/transitions, Run limits/counters/results, Agent Loop contract, Run Manager contract, and Run conditions; `ailh-agent-runtime` implements the RFC-0007 Run Manager, lifecycle/limits/timeout/cancellation/finalization cleanup, Run events/persistence, and `:core/run-manager` service plugin; the merged `ailh-agent-runtime` owns the default Agent Loop and `:core/agent-registry`/`:core/agent-loop`/`:core/run-manager` plugins; legacy `ailh-agent`/`ailh-agent-lifecycle` systems and `:agent-manager` were removed in M37A; model invocations route through Kernel Effects and the 0.5.0 acceptance suite passes |
| RFC-0008 | Plugin packaging and Plugin Manager | Refactored | R2 manifest v2 (Kernel compatibility, dependencies, lifecycle entry points, provided/consumed services, published/subscribed events, configuration, capabilities, permissions, metadata), `define-plugin` declarative DSL, Plugin Manager Discover/Register/Resolve/Initialize/Activate/Deactivate/Stop/Unload/Restart/Replace/Recover, lifecycle health/migrate entry points, health-changed/replaced lifecycle events, deterministic dependency ordering/cycle detection, shutdown timeouts, failure isolation, controlled recovery, transactional replace/upgrade, and plugin store/management |
| RFC-0009 | Agent Runtime and context management | Refactored | Immutable Agent Definition registry API (`get-agent-definition`, `validate-agent-definition`, `register-agent-definition-version`), deterministic immutable Context Snapshot/segments/sources/provenance/untrusted marking/window checks in `ailh-context`, run-level context controller contracts, handoff transfer model/state machine/orchestration over `:run-manager`, `define-agent`/`define-agent-policy` DSL, and RFC runtime event contracts; default Agent Loop implements the RFC-0007 loop contract |
| RFC-0010 | Session/Workspace/Task/Artifact domain | Refactored | `ailh-session` Session aggregate lifecycle/relationships, new `ailh-workspace` Workspace domain, new `ailh-task` Task domain with dependency DAG/completion criteria/retry, and `ailh-content` Artifact lifecycle/version/provenance/retention with replaceable stores and `:workspace-service`/`:task-service`/`:artifact-service` contracts; `ailh-orchestration` and `ailh-workflow` consume `ailh-task`; RFC-0010 domain events and authorization/ownership/retention checks |
| RFC-0011 | Multi-agent orchestration | Refactored | M44A extends `ailh-orchestration` over `:run-manager`, `:task-service`/RFC-0010 tasks, security/tenant decisions, and persistence: task plans/resource requirements/assignment API, message routing/delivery/ack/retry/dead-letter/order/dedup with durable events, coordination plan/run API and restarts, Run Manager executor, scheduler deadline/capability/resource policies and per-agent limits, supervisor restart/backoff/stuck/health policies, hierarchical budget dimensions, capability delegation and tenant-isolated fail-closed selection, descriptor/registry APIs, declarative group DSL, and orchestration export/facade budgets; verified by `:ailh-rfc0011`, `:ailh-orchestration*`, and architecture suites; distributed remote worker transport remains future evolution |
| RFC-0012 | Execution backend and security isolation | Refactored | M45A converges the Execution Service and separate execution-backend-registry, target request/result/session/state-machine models, profiles/quotas/idempotency, `:execution/submit` Effect handler, fail-closed backend selection, execution/isolation event descriptors, and adapter migration to isolation sessions and execution-context boundaries without `ailh-tools` dependency or adapter authorization; concrete container/remote transports and production OS isolation providers remain M45B/RFC-0030 |
| RFC-0013 | Memory and knowledge | Refactored | M40 implements `ailh-memory` at L2: memory record taxonomy (working/episodic/semantic/procedural/relational/artifact), scopes/ACLs/provenance/lifecycle/versioning/dedupe/retention/expiry, guarded writes and policy-gated reads through `ailh-security`, keyword/exact/episodic/semantic/hybrid-RRF/graph retrieval with explainable features and temporal filters, token-bounded untrusted context projection, knowledge graph entities/relations/bounded traversal, summaries/fact extraction/conflict handling/consolidation strategies, DSL macros, configuration schema, event/definition descriptors, persistence codecs, durable repository snapshot store, replaceable vector/embedding protocols, and opt-in `:core/memory`/`:memory-service` plugin bundle `:core-memory`; verified by `:ailh-memory`, architecture, service-contract, and all-plugin suites; PostgreSQL/pgvector and external embedding/graph providers remain future adapters |
| RFC-0014 | Lisp-native DSL and definition versioning | Baseline | `ailh-definition-registry` descriptors/versions and `ailh-config` schema validation exist; `ailh-dsl` macros, expansion introspection, activation/audit helpers remain |
| RFC-0015 | Persistence and event sourcing substrate | Refactored | Persistence substrate implemented with memory/file/SQLite/PostgreSQL providers: repositories/state/event/checkpoint-payload/definition-snapshot stores, transactional outbox/inbox, durable outbox dispatcher, idempotency, lease/reconciliation records, schema/migration support, domain codec/snapshot wiring, and reusable provider conformance/migration/concurrency/recovery contract tests; no capability module imports database drivers; service/event/contract inventories and docs synchronized; execution recovery semantics are owned by RFC-0028 |
| RFC-0016 | Development environment and REPL integration | Baseline | REPL/CLI workflows and development sessions exist; mode policies, session bounds/audit, remote REPL governance, compile/load delegation, and workbench integration remain; Image/Live Programming lifecycle is owned by RFC-0025 |
| RFC-0017 | Observability, tracing, evaluation, quality | Baseline | Telemetry, spans/metrics/logs, provenance/cost records, OTLP exporters, session-event bridge exist; evaluation datasets/evaluators/scoring/regression/quality gates remain |
| RFC-0018 | Deployment, operations and HA | Baseline | Host-owned Runtime instance lifecycle, runtime lease/epoch fencing, recovery manager, health/readiness reports, shutdown/recovery exist; deployment/upgrade/backup/restore, operations-coordinated lease/worker registry/scheduler recovery and HA failover remain; no Kernel Runtime Manager or lease/scheduler primitives |
| RFC-0019 | Developer experience and workbench | Baseline | CLI/TUI, control protocol, ACP/SDK, Emacs, diagnostics, inspect/replay tools exist; workbench read models and consoles remain |
| RFC-0020 | Testing, simulation and reliability | Baseline | Deterministic offline suites, recorded-provider fixtures, fault-injection/security/stress/property/portability tests exist; reusable `ailh-testing` simulation DSL and scenario contracts remain |
| RFC-0021 | Workflow, planning and durable execution | Refactored | K11 parallel workflow activities run in managed Kernel Fibers with ordered results; `ailh-workflow` implements unified definitions/versions/state machines, deterministic planning/validation/risk/compile/revisions, `:workflow-service` plus `:workflow-registry` v1.0 services, guarded `:workflow/activity-dispatch` Effect handler, idempotent durable activities/checkpoints/recovery, approvals/timers/signals, retries/budgets/compensation, Task adaptation, declarative DSL, safe output parsers, and workflow event contracts/projections (M48A); multi-worker/workbench/simulation integration remains with RFC-0018/0019/0020 |
| RFC-0022 | Skills, tool discovery and marketplace | Refactored | Implemented Agent-facing skill/tool/provider domain models, versioned registries and lifecycle, metadata/contextual/hybrid skill discovery and bounded marked skill contexts, tool provider/binding/discovery APIs, capability bundles/graphs/locks, declarative skill/tool/provider/bundle/package DSL, local/private marketplace with publisher trust/HMAC-SHA256 signing/integrity/revocation/quality metadata, guarded package install/update/uninstall with fail-closed authorization and approval, artifact/persistence/event codec hooks, and `:tool-provider-registry` service contract (M48); generic capability discovery remains RFC-0029 and runtime composition remains RFC-0005/0008 |
| RFC-0023 | Identity, authorization and trust | Refactored | RFC-0023 is **Refactored** for the 0.6.0 identity/trust scope (M38 exit gate): security principal/request/policy decision/capability delegation/revocation/audit pipeline including Allow/Deny/Approval/Indeterminate and capability audience, append-only hash-chained security audit log and redacted trace data, `ailh-identity` identity/principal/agent/run/workload/credential-reference/tenant/delegation/trust/federation substrate with validated security inputs, policy callback composition without a second authorization path, tenant ownership/repository filtering, revocation epoch/cache key/kill-switch cascades, agent handoff authorization, durable identity record store/codecs, `:core/identity` protected services/config schema/event descriptors, and acceptance/B3 security tests; RFC-0024 governance/policy-lifecycle and Phase 6 workbench policy-simulation/delegation-graph items remain with RFC-0024/M44/M46C |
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
contracts. A new Kernel mechanism requires an explicit ADR and at least two
independent upper-layer consumers; a versioned compatibility/migration plan is
required for post-1.0 changes, while pre-1.0 work follows the direct breaking
change policy above (ADR D51). Cross-RFC ownership, Run/Agent/Task terminology,
dependency order, and provider boundaries are normalized by ADR D52.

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
are tracked in M37A–M48.

## Next development plan (pre-1.0 release train)

The recommended order follows the RFC `Depends On` graph and the
[Phase 2 contract implementation order](phase-2-contracts.md#8-implementation-order-and-acceptance).
Each target release is an independently reviewable milestone bundle with
offline contract tests, updated service/event catalogs, contract matrices, and
documentation; breaking changes are implemented directly under the pre-1.0
policy above.

| Target | Work package | RFCs | Main outcomes | Prerequisites |
| --- | --- | --- | --- | --- |
| 0.5.0 | M37A (delivered) | RFC-0006, RFC-0007/0009 follow-up | Remove legacy agent compatibility surface; align model gateway, middleware, routing, circuit breaker, retry/idempotency, access policy, redaction, and accounting; register `:model/complete`/`:model/stream-open` Effect handlers; model events/usage/cost persistence; Anthropic/Gemini adapters and offline provider contract tests; 0.5.0 exit gate | M37 |
| 0.6.0 | M38A (delivered), M38 (identity part delivered), C release gate (delivered) | RFC-0015, RFC-0023 | Persistence service protocol convergence with PostgreSQL/SQLite providers (RFC-0015 Refactored); `ailh-identity` identity/principal/agent/workload/credential-reference/tenant/delegation/trust/federation substrate with protected services, validated security inputs/policy callbacks, tenant-scoped durable record store/codecs, config schema/event descriptors, fail-closed tenant/revocation/kill-switch/handoff security checks, append-only security audit logs/traces, acceptance tests, RFC-0023 Refactored (0.6.0 identity/trust scope), and 0.6.0 release convergence (VERSION/release notes/docs/contracts synchronized; superseded APIs removed) | M37A |
| 0.7.0 | M45A, M41 | RFC-0012, RFC-0014 | Execution service/backend registry split + `:execution/submit` Effect; isolation session contract; `ailh-dsl` authoring/expansion/validation | RFC-0006, RFC-0015, RFC-0023 |
| 0.8.0 | M38 (governance part), M39, M42A | RFC-0024, RFC-0029, RFC-0025 | `ailh-governance` policy lifecycle/oversight/emergency control; `ailh-capability` discovery/resolution; `ailh-image` image lifecycle/live redefinition | RFC-0014, RFC-0012, RFC-0023 |
| 0.9.0 | M44, M43, M42B, M42C, M45B, M44A | RFC-0028, RFC-0027, RFC-0026, RFC-0016, RFC-0030, RFC-0011 | Recovery/undo/journal; recursive inference; change management; development/REPL governance; isolation levels 0–4 providers; orchestration convergence | RFC-0012, RFC-0015, RFC-0023, RFC-0024, RFC-0025 |
| 0.10.0 | M46A, M40, M48A, M47, M48, M46B | RFC-0017, RFC-0013, RFC-0021, RFC-0018, RFC-0022, RFC-0020 | Evaluation/quality; memory subsystem; durable workflow/activity Effects; deployment/operations/HA; marketplace trust; testing/simulation DSL | RFC-0011, RFC-0012, RFC-0014, RFC-0015, RFC-0017, RFC-0023, RFC-0028, RFC-0029 |
| 1.0.0 | M46C, final convergence | RFC-0019, RFC-0001 | `ailh-devtools` workbench read models/consoles; all RFCs Refactored; security/performance/release verification | All previous |

The 0.5.0/M37A work package, the 0.6.0/M38A persistence substrate exit gate,
the 0.6.0/M38 RFC-0023 identity/trust substrate including B3 security checks
and the B4 exit gate, and the 0.6.0 version/release exit gate (C) are delivered
(RFC-0015 Refactored; RFC-0023 Refactored for the 0.6.0 identity/trust scope;
M38 governance work targets 0.8.0).
Each task must add or update the owning package boundary, service contract
catalog, event descriptors, configuration schema, tests, and documentation.
Breaking changes do not keep legacy compatibility shims before 1.0; replace
and delete superseded APIs/services/
events in the same change.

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
  pause/resume/checkpoint/recovery legacy surface removed in M37A; the
  merged `ailh-agent-runtime` owns RFC-0007/0009 definitions, loop, run
  manager, and handoff APIs.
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

### M37A — Runtime convergence and Model Gateway (RFC-0006/0009) (refactored)

Dependencies: M37. Target release: 0.5.0. Breaking changes are direct (no
compatibility layer/migration plan before 1.0).

- [x] **Agent surface consolidation:** merged `ailh-agent` and
  `ailh-agent-lifecycle` into `ailh-agent-runtime`; removed
  `:core/agent-manager`/`:agent-manager` and legacy agent instance/run APIs;
  moved `ailh-services`, `ailh-control`, `ailh-cli`, `ailh-orchestration`,
  `ailh-workflow`, examples, and tests to `:run-manager`, `:agent-registry`,
  `:agent-loop`, and `ailh-agent-runtime` public APIs; updated dependency
  graphs, service catalog, compatibility/boundary guards, and docs.
- [x] **RFC-0006 message/stream/response/error/capability contract alignment:**
  aligned `ailh-llm` message IR metadata/extensions, model request/response/
  usage contracts and accessors, canonical stream events (envelope, monotonic
  sequence stamping, content-start/content-end, usage-update, terminal
  stream-end/error/cancelled, stream-next/cancel-stream/close-stream), typed
  RFC error categories/conditions and HTTP mapping, capability modality/
  structured-output/tool-choice/sampling validation and `validate-model-request`,
  extended retry policy, and fallback request-preservation; kept vendor payloads
  and credentials inside `ailh-llm-providers`; added
  `t/llm/rfc0006-contract-tests.lisp` and
  [RFC-0006 gap matrix](rfc-0006-gap-matrix.md).
- [x] **RFC-0006 request context, middleware, routing, resilience, and access
  policy:** request-context propagation (request/correlation/trace/span ids,
  cancellation, deadline, agent/run/task/runtime/session ids, idempotency key,
  execution/uncertain state), deterministic middleware chain (request
  validation, access policy, token estimation, budget, telemetry), formal
  `model-router` strategies/aliases/routing results, provider health states and
  circuit breaker with half-open recovery, bounded retry/fallback with
  idempotency gating and no silent capability downgrade, provider access-policy
  and data-classification/network/cost/budget enforcement, sensitive-data
  redaction, and provider-vs-estimated token/cost accounting; added
  `t/llm/gateway-policy-resilience-tests.lisp` and updated the
  [RFC-0006 gap matrix](rfc-0006-gap-matrix.md).
- [x] **Model events, usage, and cost persistence:** emit ordered
  `:model/request-started`/`:model/request-completed`/`:model/request-failed`
  and `:model/stream-started`/`:model/stream-completed`/`:model/stream-cancelled`
  events with correlation/audit metadata, usage/cost accounting, and redacted
  metadata/errors; added detailed event descriptors, protected `:model-gateway`
  contract metadata, observability cost-record conversion/aggregation, model
  event persistence codecs, event-store replay/outbox helpers, and `:core/run-manager`
  model-event persistence wiring; added `t/llm/model-event-tests.lisp`,
  `t/agent/model-event-persistence-tests.lisp`, and
  `t/observability/model-cost-tests.lisp`.
- [x] **Model Effect boundary:** registered `:model/complete` and
  `:model/stream-open` Effect handlers owned by `:core/model-gateway`; routed
  default Agent Loop and MCP sampling model calls through the Kernel Effect
  pipeline with policy/authorization/cancellation/deadline/budget/audit
  enforcement; added tests for handler registration/cleanup, fail-closed
  policy/authorization, timeout/cancellation aborts, and no direct
  provider/gateway bypass (`t/llm/model-effect-tests.lisp`,
  `t/agent/model-effect-boundary-tests.lisp`).
- [x] **Provider plugin validation and adapters:** strengthened
  OpenAI-compatible/DeepSeek offline contract tests and added recorded HTTP/SSE
  fixtures under `t/fixtures/providers/`; added Anthropic Messages and Gemini
  generateContent adapters plus `:provider/anthropic`/`:provider/gemini`
  plugins registered only through `:provider-registry` and plugin lifecycle;
  verified install/replace/uninstall and credential-reference-only
  configuration (`t/llm/provider-contract-tests.lisp`).
- [x] **Exit gate:** RFC-0006/0007 are Refactored, legacy agent modules/services
  are absent, model calls flow through Effects, VERSION/release notes are
  synchronized to 0.5.0, and `./scripts/check.sh` passes with updated contract
  inventories and docs.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

#### Post-0.5.0 hardening follow-ups (non-blocking)

- [ ] Record explicit `:transformed` multimodal conversions and enforce
  centralized per-modality media fetch/size limits; optionally formalize
  `model-spec` and tri-state capability flags.
- [ ] Extend provider adapter context/policy options and configurable
  provider-specific stream buffering limits.

### M38A — Persistence substrate convergence (RFC-0015) (refactored)

Dependencies: M37A. Target release: 0.6.0. Prerequisite for RFC-0023 and
RFC-0028.

- [x] **Persistence protocol convergence:** align `ailh-persistence` repository,
  event log, transactional outbox/inbox, idempotency, optimistic concurrency,
  schema versioning/upcasting, checkpoint payload/metadata storage, definition
  snapshots, runtime epoch/lease fencing, recovery-candidate queries, and
  reconciliation storage with RFC-0015; keep RFC-0028 semantic recovery out of
  this module (moved to the baseline `ailh-recovery` module).
- [x] **Replaceable provider plugins:** implement PostgreSQL as the initial
  replaceable default relational persistence provider (`:provider/persistence-postgres`) and an optional
  SQLite adapter (`:provider/persistence-sqlite`) as provider plugins over the
  persistence protocols; shared SQL substrate in `ailh-persistence-sql` with no
  database driver imports in capability modules; memory/file providers and
  domain-neutral conformance checkers (`pconf-check-*`) remain passing.
- [x] **Domain wiring:** register persistence codecs/snapshots from owning
  domains (session, agent runtime, workspace, task, artifact, orchestration,
  workflow, security/governance as they land) through `ailh-persistence`; wire
  durable outbox event delivery and idempotent publish/reconcile tests.
  Implemented domain event/snapshot codecs for session, workspace, task,
  artifact/content, security, agent runtime, orchestration, and workflow
  (governance follows RFC-0024), plus `outbox-dispatcher` with destination
  filtering, idempotent publish recovery, inbox deduplication, retry/backoff,
  dead-letter handling, and reconciliation-required markers.
- [x] **Exit gate:** provider protocol and migration/concurrency/recovery
  contract tests pass (`:ailh-persistence-conformance`,
  `:ailh-persistence-relational`, `:ailh-persistence-domain-wiring`,
  `:ailh-recovery` tests, including transactional rollback, optimistic
  concurrency, schema migration verification, outbox/inbox/idempotency,
  lease fencing, and recovery scenarios); no capability imports DB drivers
  (driver confinement guard); RFC-0015 is Refactored with synchronized
  service/event/contract inventories and docs; `./scripts/check.sh` passes.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M38 — Identity, authorization, trust, and governance (identity/trust refactored; governance baseline)

Dependencies: M38A, RFC-0009/0010, and (for governance) M41. Target release:
0.6.0 for the identity/trust part (RFC-0023 Refactored), 0.8.0 for the
governance part.

- [x] Security principal/request/policy decision, capability
  issue/delegate/revoke, approval/governance hooks, correlated audit pipeline.
- [x] Protected service contracts, external provider trust, and fail-closed
  authorization boundaries.
- [x] **RFC-0023 identity/trust (0.6.0):** add `ailh-identity` at L2 with
  identity/principal registry, agent/workload identity, authentication and
  credential providers holding references only, trusted tenant context/scope
  boundaries with isolation levels, delegation chains/max-depth/capability
  narrowing/ancestor revocation, trust evidence/policy/evaluation, and
  federation identity-mapping adapters; expose validated
  principals/requests/capabilities to `ailh-security` without a second
  authorization path; add fail-closed tenant isolation, revocation,
  credential-reference, and contract tests (`t/identity/identity-tests.lisp`,
  `:core/identity` protected services, identity event/snapshot codecs). B2
  integration adds validated security inputs and `security-policy` callback
  composition (no second authorization path; `ailh-security` never depends on
  `ailh-identity`) plus durable identity/credential/tenant/trust/delegation
  record persistence and codecs over AILH-PERSISTENCE protocols. B3 security
  checks add fail-closed tenant isolation, revocation epoch/cache-key and
  credential-reference audit coverage, cross-agent delegation/handoff
  authorization, capability/delegation/trust/tenant/identity kill-switch cases,
  authorization decision trace data, and append-only hash-chained security
  audit logs (`t/identity/identity-b3-security-tests.lisp`,
  `t/security/audit-log-tests.lisp`). B4 adds RFC-0023 identity/trust
  acceptance coverage (`t/identity/identity-acceptance-tests.lisp`),
  `:core/identity` plugin config schema, tenant-scoped identity repository
  filtering, capability audience/indeterminate decision support, and
  synchronized service/event/contract inventories and docs.
- [x] **RFC-0023 identity/trust exit gate (0.6.0):**
  `:ailh-identity`, `:ailh-security`, `:ailh-agent-protocol`,
  `:ailh-architecture`, `:ailh-compliance`, and
  `:ailh-all-plugin-compliance` pass; RFC-0023 identity/trust acceptance tests
  pass; RFC-0023 is Refactored for the 0.6.0 identity/trust scope with
  synchronized service contract catalog, event descriptors, config schema, and
  documentation; `./scripts/check.sh` passes.
- [x] **0.6.0 version and release exit gate (C):** `VERSION` is `0.6.0`;
  `docs/release-notes.md`, `CHANGELOG.md`, README, architecture,
  service/event/contract inventories, configuration, performance, and
  acceptance documentation are synchronized; superseded RFC-0015 recovery APIs
  and the legacy runtime-lease `:lease-seconds` option are removed;
  `./scripts/check.sh` passes with zero compiler warnings.
- [ ] **RFC-0024 governance (0.8.0):** add `ailh-governance` at L2 with risk
  classification, behavior boundaries/autonomy profiles, policy
  lifecycle/versioning/simulation/rollback, dual approval and separation of
  duties, oversight sessions, production governance, and emergency control;
  attach through `security-governance-hook`/`security-approval-hook`/audit
  sinks and workflow durable approvals; governance may only narrow or deny.
- [ ] **RFC-0024 governance exit gate:** RFC-0024 becomes Refactored with
  contract, policy lifecycle, approval, tenant, and fail-closed tests passing;
  RFC-0023 governance/oversight/policy-simulation items remain tracked here
  and by later workbench milestones.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M39 — Capability discovery and runtime composition (baseline)

Dependencies: M38 (identity/governance) and M38A. Target release: 0.8.0.

- [x] Kernel service registry, plugin/service dependency contracts, runtime
  service composition, contract inventory and protected contracts.
- [ ] Add `ailh-capability` at L2: capability contracts/catalog/query/resolution
  results derived from RFC-0004 Service Registry and RFC-0008 plugin metadata,
  with explainable candidate selection and provider-change/failure reporting;
  do not create a second registry or composition lifecycle.
- [ ] Keep discovery side-effect-free and distinct from authorization; require
  `ailh-security` authorization checks for invocation and feed candidates to
  RFC-0005 Composition Manager without granting permissions.
- [ ] **Exit gate:** RFC-0029 becomes Refactored with catalog/query/resolution,
  stale-provider, missing-service, and authorization-boundary tests passing.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M40 — Memory and knowledge (refactored)

Dependencies: M44A (RFC-0011), M38A, M38 (identity). Target release: 0.10.0.

- [x] Add `ailh-memory` at L2: working/episodic/semantic/procedural memory
  models, scopes, provenance, permissions, retention/consolidation, hybrid
  retrieval, knowledge graph, memory definition descriptors, and backend
  protocols; adapters stay inside `src/memory/adapters/`.
- [x] Integrate opt-in, token-bounded retrieval with session/context/artifact
  seams and policy-gated memory operations through `ailh-security`; memory must
  never override system/developer instructions or policy, and content identity
  stays in `ailh-content`.
- [x] **Exit gate:** RFC-0013 becomes Refactored with scope/provenance/
  retention/retrieval/backend and policy-denial tests passing; no concrete
  observability exporter or provider/storage implementation imports. Evidence:
  `t/memory/rfc0013-tests.lisp` (`:ailh-memory`),
  `t/memory/memory-core-plugin-tests.lisp` (`:core/memory`), architecture,
  service-contract, and all-plugin compliance suites.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M41 — Lisp-native DSL and definition versioning (baseline)

Dependencies: M37A, M38A, M38 (identity), M45A (execution/isolation). Target
release: 0.7.0.

- [x] Versioned definition descriptors/registry and declarative configuration
  schema/validation foundation.
- [ ] Add `ailh-dsl` at L3: declarative macros for agents, tools, workflows,
  models, policies, memory, plugins, and runtimes that expand to public
  CLOS/registry APIs; compile-time validation and expansion introspection.
- [ ] Add immutable definition versions, activation/audit helpers, and change
  history integration (delegating live activation/rollback to RFC-0025);
  direct CLOS/generic-function APIs remain first-class; no parallel definition
  store or reverse dependency from capability modules.
- [ ] **Exit gate:** RFC-0014 becomes Refactored with macro expansion/error/
  versioning/audit tests passing and boundary guards forbidding capability
  imports of `ailh-dsl`.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M42 — Lisp image, live programming, and self-modification (baseline)

- [x] Kernel introspection, Definition Registry, plugin upgrade/rollback,
  REPL/CLI development workflows.
- [ ] **RFC-0025 image/live programming (0.8.0, M42A):** add `ailh-image` at L3
  with Image Manager, image lifecycle/metadata/compatibility, bootstrap/build
  manifest/artifact compatibility, hot update/rollback and state migration,
  definition change tracking, controlled redefinition, and structured
  introspection; keep Kernel code/definitions immutable in a running Image,
  disable production mutation by default, and require authorization/audit for
  privileged live changes.
- [ ] **RFC-0026 self-modification (0.9.0, M42B):** add `ailh-change` at L3
  with Change/ChangeSet lifecycle, validation pipeline, risk
  classification/approval, Deployment Manager, Change Recovery Manager, audit
  records, and separation of code-generation/deployment authority; offline
  Image/process switch only, never in-place Kernel mutation.
- [ ] **Exit gate:** RFC-0025/0026 become Refactored with live-change
  authorization, image compatibility/rollback, change validation/recovery, and
  immutable-Kernel tests passing.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M42C — Development environment and REPL integration (RFC-0016) (baseline)

Dependencies: M42A (image/RFC-0025), M41 (DSL), M38 (governance), M45A.
Target release: 0.9.0.

- [ ] Add development-session/REPL workflow records and commands in
  `ailh-devtools`/CLI/control: development/staging/production mode policies,
  bounded/cancelable/audited sessions, remote REPL policy (disabled by default
  in production), and compile/load delegation to RFC-0025/RFC-0008/RFC-0014
  public APIs.
- [ ] Delegate image/live-programming operations to `ailh-image`, plugin
  changes to RFC-0008, definition changes to `ailh-dsl`, and session resources
  to Kernel Scope/Fiber cleanup; do not redefine image lifecycle or CLOS
  hot-update semantics.
- [ ] **Exit gate:** RFC-0016 becomes Refactored with development-mode,
  session-bound/audit, remote-REPL, and delegation boundary tests passing.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M43 — Recursive inference runtime (planned)

Dependencies: M37A (model gateway), M38 (identity/governance), M45A
(execution/isolation). Target release: 0.9.0.

- [ ] Add `ailh-inference` at L2: Inference/Inference Node/Child Inference,
  programmable Context Environment, recursive executor, Result Manager,
  inference budgets, and inference traces; register definition descriptors and
  persistence codecs through existing registries.
- [ ] Inherit identity/policy/budget constraints for child inferences; route
  model calls through `:model/complete`/`:model/stream-open` Effects and tool
  calls through `:tool/execute`/guarded pipeline; enforce bounded recursion and
  total resources; keep Context Environment distinct from Memory and Artifacts.
- [ ] **Exit gate:** RFC-0027 becomes Refactored with recursive budget/trace,
  child-inheritance, cancellation, and policy-denial tests passing.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M44 — Execution checkpoint, undo, and recovery (baseline)

Dependencies: M38A, M38 (identity/governance), M45A, M42A (image). Target
release: 0.9.0.

- [x] Persistence checkpoint stores, definition snapshots, idempotency,
  outbox/inbox, reconciliation, runtime leases and recovery manager.
- [x] Agent run pause/resume/checkpoint/recovery and session replay/fork.
- [ ] Add `ailh-recovery` at L2: Undo records with
  reversible/compensatable/irreversible operation categories, recovery
  plans/operations/lifecycle, recovery/undo entry points and restarts per
  RFC-0028, execution journal API, and cross-domain checkpoint compatibility;
  persistence stays storage-only.
- [ ] Declare captured/referenced/reconstructible/non-recoverable state,
  validate integrity/compatibility, reconcile unknown external outcomes before
  resumption, and revalidate current authorization/policy/credentials on
  restore (never restore revoked capabilities or replay side effects).
- [ ] **Exit gate:** RFC-0028 becomes Refactored with checkpoint selection/
  restore, undo categories, uncertainty reconciliation, permission revalidation,
  and recovery-plan tests passing.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M44A — Multi-agent orchestration convergence (RFC-0011) (refactored)

Dependencies: M38A, M38 (identity), M44 (recovery), M37A (Run Manager). Target
release: 0.9.0/0.10.0.

- [x] Refactor `ailh-orchestration` baseline modules to the target contracts:
  execution adapters over `:run-manager`, `:task-service` mirroring, explicit
  Context/Scope/cancellation; complete task DAG/planning/assignment and
  resource requirements, descriptor/registry APIs, groups and declarative
  group DSL, message router/delivery/ack/retry/ordering/deduplication/dead
  letters, delegation/handoff capability grants, coordination plan/run API and
  strategies, extended hierarchical budgets, supervisor restart/stuck/health
  policies, recovery restarts, result aggregation/conflict handling, and
  security/tenant-aware fail-closed selection.
- [x] Persist messages, task plans, agent groups, coordination run lifecycle
  (including suspend/resume/cancel/restore), task/supervisor/coordination
  records through RFC-0015 protocols and durable projections; preserve
  authorization and tenant constraints.
- [x] Document that `ailh-orchestration` schedules RFC-0010 Tasks through
  `:task-service` and dispatches Agent Runs through `:run-manager`, while
  `ailh-workflow` owns durable workflow execution and `ailh-task` owns Task
  state (see [Architecture](architecture.md) and ADR D61 in
  [Architecture decisions](architecture-decisions.md)).
- [x] **Exit gate:** RFC-0011 is Refactored with orchestration export/facade
  budgets (688 `ailh-orchestration` exports) and offline coordination, message,
  budget, recovery, delegation/tenant, Run Manager, and authorization tests
  passing in `t/orchestration/rfc0011-tests.lisp` (`:ailh-rfc0011`) plus the
  existing orchestration/architecture suites.
- Limitation: distributed remote agent workers and remote message transport
  remain future evolution; the converged baseline is in-process.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M45 — Production runtime isolation and security boundaries (baseline)

Dependencies: M37A, M38A, M38 (identity/governance), M44 (for M45B). Target
release: 0.7.0 for M45A, 0.9.0 for M45B.

- [x] Security manager, execution profiles/backends, quota/isolation plans,
  sandbox policy, protected plugin trust, secret reference redaction.
- [x] Abstract container/remote isolation models and L3/L5 profiles.
- [x] **RFC-0012 execution backend/service split (0.7.0, M45A):** converged
  `ailh-execution-core`/`ailh-execution-adapters` to the target Execution
  Service, separate backend registry, execution request/result/session/state
  machine, profiles, quotas, isolation-session contract, events, and
  `:execution/submit` Effect with authorization and fail-closed backend
  selection; terminal/browser/computer/worktree/local-process adapters use
  isolation sessions and execution-context boundaries without `ailh-tools`
  dependency or adapter authorization (RFC-0012 Refactored; `t/execution/m45a-tests.lisp`).
- [ ] **RFC-0030 isolation providers (0.9.0, M45B):** add `ailh-isolation` at
  L2 with isolation levels 0–4, trust/security boundary profiles, OS
  process/sandbox/container/VM enforcement provider protocols/adapters,
  concrete container and remote-worker transports, OS-enforced quotas,
  filesystem/process/network isolation, tenant separation, secret isolation,
  and incident containment coordination.
- [x] **RFC-0012 exit gate (M45A):** RFC-0012 is Refactored; execution adapters
  never authorize and no longer depend on `ailh-tools`; execution submissions
  route through `:execution/submit` with fail-closed selection and isolation
  sessions.
- [ ] **RFC-0030 exit gate (M45B):** RFC-0030 becomes Refactored; untrusted
  code runs only through production OS-level isolation providers; packages/
  symbols/dynamic bindings are never treated as security boundaries.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M46 — Evaluation, testing, and development workbench (baseline)

Dependencies: RFC-0011/0012/0014/0015/0017/0018/0023/0028 per sub-milestone.
Target releases: 0.10.0 for M46A/M46B, 1.0.0 for M46C.

- [x] Telemetry/spans/metrics/logs, provenance/cost records, OTLP exporters;
  deterministic offline fixtures and comprehensive test suites; CLI/TUI,
  control protocol, ACP/SDK, Emacs and diagnostics.
- [ ] **RFC-0017 evaluation/quality (0.10.0, M46A):** add `ailh-evaluation` at
  L3 with datasets, evaluators, deterministic scoring, regression comparison,
  quality gates, and human feedback over versioned trace/event/provenance/cost
  records; no exporter/live-provider dependency in default gates; consume
  public read APIs and keep evaluation outside capability domains.
- [ ] **RFC-0020 testing/simulation (0.10.0, M46B):** add `ailh-testing` at L4
  with reusable simulation DSL, deterministic clock/provider/tool/environment
  fixtures, fault-injection scenarios, contract suites, and reliability
  scenarios; production/capability/runtime modules must not depend on it.
- [ ] **RFC-0019 workbench/devtools (1.0.0, M46C):** add `ailh-devtools` at L4
  with workbench read models/commands, trace explorer, agent inspector,
  definition studio, model playground, tool/memory/evaluation consoles, and
  runtime console over public `ailh-services`/`ailh-protocols` only; CLI/Emacs
  remain thin clients.
- [ ] **Exit gate:** RFC-0017/0019/0020 become Refactored with offline
  evaluation, deterministic simulation/fault, and workbench contract tests
  passing.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M47 — Deployment, operations, and high availability (baseline)

Dependencies: M38A, M42A (image), M42C (dev env), M44 (recovery), M46A
(evaluation), M45B (isolation). Target release: 0.10.0.

- [ ] Add `ailh-operations` at L3: deployment/upgrade/backup/restore/rolling/
  blue-green primitives, supervision, runtime lease/fencing coordination,
  worker registry, scheduler-recovery coordination, health/readiness
  coordination, and explicit HA ownership/failover; operate through host-owned
  Runtime instance lifecycle (`ailh-boot`/`ailh-services`) and
  `ailh-persistence` lease/backup protocols.
- [ ] Promote runtime leases/epoch fencing and health/readiness into
  lifecycle-coordinated operations while keeping single-node local execution
  the default; optional relational persistence backends remain opt-in; Kernel
  adds no runtime manager, lease, scheduler, or worker-registry primitives;
  operations high-risk actions require `ailh-security` authorization.
- [ ] **Exit gate:** RFC-0018 becomes Refactored with deployment/backup/
  restore/failover, lease-fencing, stale-owner, and single-node-default tests
  passing; host composition modules never import `ailh-operations` (no cycle).
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M48A — Workflow, planning, and durable execution convergence (RFC-0021) (refactored)

Dependencies: M44A (RFC-0011), M41 (RFC-0014), M38A, M44 (recovery), M46A
(RFC-0017). Target release: 0.10.0. Must precede M48 marketplace convergence.

- [x] Converge `ailh-workflow`/`ailh-orchestration` to the Phase 2 contracts:
  `:workflow-service`/`:workflow-registry` service ownership, durable
  workflow instance/step/activity state, versioned DAG definitions,
  `:workflow/activity-dispatch` Effect handler, Task creation/updates through
  `:task-service`, and event/projection persistence through RFC-0015.
- [x] Implement approvals, timers/signals, bounded retries/compensation,
  cancellation, recovery/resume with idempotency and reconciliation, workflow
  definition/plan/activity/approval/compensation DSL macros in `ailh-workflow`,
  and safe declarative output parsers replacing the custom-Lisp-only limitation.
- [x] **Exit gate:** RFC-0021 is Refactored with durable execution,
  activity-effect, approval, compensation, long-running, and recovery tests
  passing; workflow activity dispatch never bypasses Effect/governance.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M48 — Skills, tool discovery, and capability marketplace (refactored)

Dependencies: M38 (identity/governance), M39 (capability discovery), M41,
M45B (isolation), M48A (workflow), RFC-0015 persistence. Target release:
0.10.0.

- [x] Skills definitions/catalogs/selection/lazy loading, guarded tool
  registry/pipeline, built-in tools, MCP/LSP integrations.
- [x] Converge `ailh-skills`/`ailh-tools`/`ailh-builtins`/`ailh-integrations`
  to Phase 2 service/effect contracts: `:skill-registry`/`:skill-catalog`,
  `:tool-registry`/`:tool-provider-registry`/`:tool-executor`, workflow-created
  Tasks, artifact-backed outputs, and guarded pipeline preserved.
- [x] Add marketplace distribution/install/update metadata, package
  signing/trust verification, and `ailh-identity`/`ailh-governance`/artifact/
  persistence integration for external skill/tool packages; generic capability
  discovery remains RFC-0029 and runtime composition remains RFC-0005/0008.
- [x] **Exit gate:** RFC-0022 becomes Refactored with marketplace metadata/
  signing/trust, guarded-execution, unauthorized-install denial, and OS
  isolation tests passing; no external package executes outside the execution
  boundary.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

The [Future RFC Module Map](future-module-map.md) is the authoritative ownership
and dependency guide for all M36–M48 work (including pre-1.0 work packages
M37A, M38A, M42C, M44A, and M48A); each implementation milestone must satisfy
its RFC acceptance criteria, documentation requirements, and the quality gate
in `./scripts/check.sh`.
