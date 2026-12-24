# Architecture

Current architecture reference for AILisp Harness (Common Lisp/SBCL). This
document describes stable module responsibilities, dependency boundaries,
package ownership, contracts, and development entry points. Historical
milestone implementation notes (M0–M35) and refactoring/hardening execution
logs (R1–R6 and post-R6 ADRs) are kept in
[Architecture history](architecture-history.md). Design proposals live in the
[RFCs](rfcs/README.md) and [RFC glossary](rfcs/glossary.md); decisions live in
[Architecture decisions](architecture-decisions.md); delivery status lives in
the [Roadmap](roadmap.md), [Refactoring Roadmap](refactoring-roadmap.md),
[All-Plugin Architecture Roadmap](all-plugin-architecture-roadmap.md),
[All-Plugin System and Contract Inventory](all-plugin-system-inventory.md), and
[All-Plugin Architecture Compatibility Matrix](all-plugin-compatibility-matrix.md).
The current code audit against RFC-0001–RFC-0006 is in
[RFC-0001–RFC-0006 core status](rfc-0001-0006-core-status.md). The AP6-03
security review and threat model is in [Security review](security-review.md).

## Development entry points

| Need | Start here |
| --- | --- |
| Understand current layers, responsibilities, and dependency direction | [Current architecture at a glance](#current-architecture-at-a-glance), [Module ownership and dependency boundaries](#module-ownership-and-dependency-boundaries) |
| Review All-Plugin target boundaries and migration plan | [All-Plugin Architecture target (ADR-0155)](#all-plugin-architecture-target-adr-0155), [All-Plugin Architecture Roadmap](all-plugin-architecture-roadmap.md) |
| Review security boundaries, trust model, and redaction/parsing rules | [Security review and threat model](security-review.md) |
| Find where a subsystem lives | [Package map](#package-map), [Source layout and ASDF systems](#source-layout-and-asdf-systems), [Subsystem reference](#subsystem-reference) |
| Add a module, contract, or extension seam | [Current contracts and conformance](#current-contracts-and-conformance), [New-module structure and template](#new-module-structure-and-template) |
| Check errors, limits, and non-goals | [Error model](#error-model), [Boundaries and non-goals](#boundaries-and-non-goals) |
| Review historical milestones and refactors | [Architecture history](architecture-history.md), [Architecture decisions](architecture-decisions.md) |

## Current architecture at a glance

### Design principles

AILisp Harness is a Lisp-native AI Agent Harness written in Common Lisp for SBCL.
It aims to be a production-oriented agent runtime with:

- a small, capability-free kernel;
- plugins as the primary unit of extension;
- generic functions and CLOS as stable extension points;
- explicit dependency injection through a context object;
- no global mutable runtime state in core modules;
- clear separation between agent logic, LLM providers, tools, and sessions.

### All-Plugin Architecture target (ADR-0155)

[ADR-0155](architecture-decisions.md) adopts the All-Plugin Architecture as the
runtime composition model; the migration tracked by the
[All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md)
is complete. The layered module view below remains the implementation boundary
map; the composition boundaries are:

| Role | Plugin? | Responsibility |
| --- | --- | --- |
| Bootstrap host | No | Resolve profiles/bundles/patches, create kernel/context/catalog, boot and shut down the plugin tree, and launch CLI/TUI/control/ACP/Emacs modes without capability logic. |
| Kernel, platform, foundation, and protocol/service-definition libraries | No | Provide the plugin runtime, OS/runtime adaptation, shared contracts, CLOS generic functions, conditions, and versioned service interfaces. |
| Built-in core plugins | Yes | Package product capabilities such as security, execution, model gateway, tools, session/persistence, context, agent, workflow, observability, and control behind service contracts, scopes, effects, config, health, and replacement semantics. |
| Extension plugins | Yes | Provide optional capabilities or alternate provider implementations through the same kernel plugin lifecycle. |

A plugin is a runtime composition and lifecycle unit, not every ASDF system,
function, or macro. AP0–AP6 delivered the capability-free `ailh-boot` bootstrap
host (ADR-0157), the built-in core plugin catalog, descriptor source types, and
core bundle assembly (ADR-0158), layered profile plugin rows and the effective
plugin tree (ADR-0159), host composition/host-service resolution with
owned-host shutdown cleanup (ADR-0160), protected service contracts and
trust/permission validation (ADR-0161), and fail-fast boot diagnostics
(ADR-0162). Layered ASDF modules remain the implementation libraries behind
built-in core plugin wrappers and service contracts; production entry points
resolve plugin services through the bootstrap host, and direct construction is
restricted to reviewed canonical/plugin/compatibility-fallback sites covered by
the AP6-05 allowlist. Compatibility surfaces remain preserved unless an ADR and
migration path change them. AP6-03
completes the security review and threat model in
[Security review](security-review.md): protected-service enforcement covers
scope/direct registry paths, manifest parsing is byte/depth/cycle bounded,
profile/config dumps redact schema secrets and literal header/environment
values while runtime values stay usable, profile overrides fail closed on
unauthorized row/trust changes, and plugin tool contributions remain behind the
guarded pipeline. AP6-04 establishes performance baselines and caching
strategy in [Performance and stability](performance.md) (committed sample in
[performance-baseline.sexp](performance-baseline.sexp)): startup, plugin-tree
resolution, scoped service lookup, prompt assembly, and agent create/run
workloads are benchmarked; scoped service definition caches use mutation-
generation invalidation through replacement/disposal/detached overlays; prompt
section merging/snapshot rendering are linear-time with dynamic sections
re-resolved per request. AP6-05 consolidates architecture compliance in
`t/architecture/all-plugin-compliance-tests.lisp` (suite
`:ailh-all-plugin-compliance`): dependency and host-allowlist guards, the
AST-based direct-constructor allowlist, the built-in core plugin contract-test
matrix, and the core-bundle/shipped-profile tree boot matrix, alongside the
boundary checker's reviewed host allowlist output and duplicate-role guard.
AP6-06 removes dead transitional compatibility factories, refreshes the RFC
implementation audit and roadmap/user/developer/release documentation, and
records the final quality-gate baseline.

### Product positioning and current core scope

The current early-version product is a **personal Agent platform focused on
session-level chat**:

- **Session is the sole business persistence core.** Durable messages, turns,
  tool calls/results, trace/state, token usage, compaction events, projections,
  history management, recovery, fork/export/replay, and fixtures are
  event-sourced in `ailh-session` with memory/file backends.
- **Context is an independent runtime capability.** Prompt assembly, workspace
  instructions, token budgets, and compaction policy live in the pure
  `ailh-context` package; shared artifact identity, content stores, spill
  policy, and bounded multimodal attachments live in the independent
  `ailh-content` package. `ailh-context` keeps only the protocol-backed
  `artifact-to-event` bridge. Agent-specific governance and durable event/log integration
  live in `ailh-context-bridge`, connected through `ailh-agent-protocol`;
  context consumes session history but is not a second business persistence
  model.
- **Deferred to later RFCs:** cross-session memory, long-term project
  management, and personal knowledge bases (for example RFC-0007 / M36). The
  M33 persistence layer is optional runtime infrastructure (generic state
  repositories, checkpoints, outbox/inbox, idempotency, reconciliation, leases,
  recovery); it does not add another business persistence core.

### RFC-0001–RFC-0006 core audit summary

| RFC | Core status | Implemented core in current code | Partial or deferred areas |
| --- | --- | --- | --- |
| RFC-0001 Architecture | **Core implemented** | Small kernel/context/services/typed events/config/introspection, plugins, model gateway, agent/tools, session persistence/replay, security/execution, observability, CLI/control/Emacs | Memory/knowledge layers (M36/RFC-0007), DSL (M37), identity/governance (M39), image lifecycle/deployment/HA (M40), optional relational persistence (plan only) |
| RFC-0002 Gateway/provider | **Core implemented, partial surface** | Provider-independent message/request/streaming v2 protocol, text/reasoning/image/file/audio/video/document/JSON/refusal/untrusted-text/tool-result/tool-call blocks, tool calling, retries/timeouts/cancellation, routing/fallback, capability catalog (including audio/video/documents), middleware, accounting/telemetry, DeepSeek Messages + OpenAI-compatible adapters with fail-closed unsupported-block handling | Per-request tool-choice control, Anthropic/Gemini adapters, model aliases, dedicated circuit breaker; DeepSeek native audio/video generation unsupported; no incremental multimodal stream deltas |
| RFC-0003 Runtime/context | **Core implemented, partial selection/persistence** | Agent definitions/instances/runs, event-sourced loop/trace, tools, context governance/compaction, budgets, pause/resume, checkpoints/recovery, full RFC task lifecycle/transition table/results/errors, scheduler/recovery integration, handoff/delegation, middleware/scheduler, security/budget-feedback-aware selection using execution ledger usage | Distributed selection, PostgreSQL persistence |
| RFC-0004 Plugin lifecycle | **Core implemented, ecosystem partial** | Manifest/schema/compatibility/dependencies, explicit resolve/install/dispose/health/migrate/upgrade, transactional replacement, services/effects/scopes/events/config/secret refs, local plugin store/management | External plugin protocol/trust/signing/marketplace, plugin DSL (M37), persisted relational plugin registry |
| RFC-0005 Orchestration | **Core and collaboration strategies implemented, local security/budget selection and durable collaboration** | Versioned agent descriptors/registry, task DAG/store, scheduler, message router, handoffs, supervisor/restore, hierarchical budgets, coordinator/cancellation, sequential and versioned DAG workflows, durable projections, static/dynamic/hierarchical/peer agent groups with lifecycle/registry/audit, unified coordination strategy interface (sequential/parallel/hierarchical/supervisor-worker/debate-review/blackboard/dynamic), agent result aggregation and conflict resolution, versioned shared blackboard/shared context, Security Manager policy-evaluated agent selection with execution-budget feedback and execution-backend ledger synchronization, durable agent-group/blackboard/coordination-run extension events with projection/restore and crash interruption detection | Distributed scheduling and multi-process/runtime blackboard; backend ledger is in-process/portable snapshot rather than distributed accounting |
| RFC-0006 Execution/security | **Local core, capability lifecycle, and backend usage ledger implemented; advanced backends deferred** | Security manager/principals/policies/decisions/approvals, capability issue/validate/delegate/revoke/expire lifecycle, execution profile/request/result/service protocol, capability-token validation, execution usage ledger with per-backend budgets, function/local-process backends and terminal/browser/computer/worktree facades, filesystem/process/network/secret boundaries, sandbox backends, audit/telemetry | Cryptographically signed/remote capabilities, container/remote-worker/GPU backends, remote protocol/mTLS, image supply-chain/signature management, OS-enforced per-backend budgets, best-effort network isolation for arbitrary processes |

The full per-capability audit, implementation file references, and known
limitations are in
[RFC-0001–RFC-0006 core status](rfc-0001-0006-core-status.md). This is an
implementation audit of the current early-version scope, not a claim that every
clause of every RFC is complete.


### Layered view

```text
┌──────────────────────────────────────────────────────────────────────┐
│ UI, protocol, and control boundary                                   │
│  cli/TUI · emacs · protocols (ACP, SDK JSON-RPC, control wire)       │
│  control host/plane/client · transport · inspect · human commands    │
├──────────────────────────────────────────────────────────────────────┤
│ Application facade and composition                                   │
│  services (application-service, service-owned conditions/UI errors,  │
│            profiles, attachments, human-command/control-client)      │
│  runtime (composition root) · management (profiles, bundles, plugins)│
│  product-adapter (orchestration runtime, model tools, projections)   │
├──────────────────────────────────────────────────────────────────────┤
│ Capability domains                                                   │
│  agent-protocol · agent · agent-codec · context · context-bridge     │
│  agent-lifecycle · tools · builtins · security · execution           │
│  execution-adapters · session · persistence · content                │
│  orchestration · skills · workflow · integrations · observability    │
├──────────────────────────────────────────────────────────────────────┤
│ Shared foundation contracts (ailh-foundation)                        │
│  config · definition-registry · event-registry · ir · json           │
│  transport · telemetry                                               │
├──────────────────────────────────────────────────────────────────────┤
│ Kernel and platform                                                  │
│  kernel: plugins · effects/scopes · services · typed events          │
│          config protocol · transactions · introspection · loader     │
│  platform: clocks · deadlines · locks/threads · scheduler            │
│            cancellation · process/filesystem · runtime adapters      │
└──────────────────────────────────────────────────────────────────────┘
```

The layered view above remains the implementation boundary map after
ADR-0155/AP0–AP6: replaceable product capabilities are composed as built-in
core plugins through the bootstrap host and service contracts while these
module and protocol boundaries remain the implementation substrate; see the
[All-Plugin Architecture target (ADR-0155)](#all-plugin-architecture-target-adr-0155).

The kernel is the foundation: it must remain independent of any specific
capability. Dependency direction is strictly one-way and exact: `ailh-platform`
has no dependencies, `ailh-kernel` depends only on `ailh-platform`, and
foundation packages depend only on kernel/platform contracts. `ailh-llm`
depends on foundation/kernel/platform and never on `ailh-llm-providers`;
providers are a standalone concrete-adapter system depending on `ailh-llm`.
`ailh-agent-protocol` depends only on the kernel; `ailh-agent` implements it
and depends on protocol/foundation/kernel/LLM/platform/tools without depending
on codec/context/context-bridge; `ailh-agent-codec` depends on agent;
`ailh-context` depends on protocol/content/foundation/kernel/LLM/platform; and
`ailh-context-bridge` depends on agent/protocol/content/context/kernel/LLM.
`execution-core` is the execution domain foundation above
kernel/platform/security and below `execution-adapters`, `tools`,
`orchestration`, and `runtime`; `execution-adapters` also uses the kernel
cleanup helper; `agent-lifecycle` builds on agent, LLM, persistence, kernel,
platform, and foundation; `content`, `security`, `tools`, `builtins`, `persistence`,
`session`, `orchestration`, `skills`, `workflow`, `integrations`,
`observability`, `runtime`, `control`, `services`, `protocols`, and `cli` each
declare only their actual package-owner dependencies. The complete exact
system graph is enforced by `system-vs-package-dependency-boundaries` instead
of being duplicated in prose. Future interfaces build on top of these layers
(or ship as plugins), never inside the kernel.

## Module ownership and dependency boundaries

This section is the current layer ownership and dependency baseline: every
source directory belongs to a layer, package ownership follows ASDF components,
and imports flow one way. The original boundary decision is recorded in
ADR-0101; historical extraction stages are documented in
[Architecture history](architecture-history.md).

### Layer and directory ownership

| Layer | Module | Source ownership | Responsibility and boundary |
| --- | --- | --- | --- |
| L0 Platform and kernel | `kernel` | `src/kernel/`, `src/kernel/platform/` (`ailh-kernel`, `ailh-platform`) | Keep as the capability-free base: `ailh-platform` is a standalone dependency-free system and `ailh-kernel` depends only on it (ADR-0140) |
| L1 Shared contracts | `foundation` | `src/foundation/config/`, `definition-registry/`, `event-registry/`, `ir/`, `json/`, `telemetry/`, `transport/` | Shared event/definition/runtime protocols; R1-04 adds the definition descriptor/registry contract |
| L2 Capability domain | `llm` | `src/llm/`, `src/llm/providers/` (`ailh-llm`, `ailh-llm-providers`) | `ailh-llm` owns the provider-neutral gateway; `ailh-llm-providers` is a standalone concrete-adapter system depending on `ailh-llm` (ADR-0140) |
| L2 Capability domain | `security` | `src/security/` (`ailh-security`) | Extracted in R3-01: principal/request, policy decision with audit level, policy manager, and capability lifecycle; R3-02 adds the unified authorization/governance/approval/constraint/audit pipeline; imports only kernel/foundation protocols, no execution backend implementation |
| L2 Capability domain | `execution` | `src/execution/core/` and `src/execution/adapters/` (`ailh-execution-core`, `ailh-execution-adapters`) | R3-01/R3-03 complete: execution-core is the protocol foundation; adapters live in the separate `ailh-execution-adapters` system and consume execution/tools/security protocols |
| L2 Capability domain | `tools` | `src/tools/` (`ailh-tools`) | Definitions/guarded pipeline plus AP4-04 `:core/tool-registry`/`:core/tool-executor` core plugins; since R3-03 `ailh-tools` depends on the execution protocol, not execution adapter implementations |
| L2 Capability domain | `builtins` | `src/builtins/` (`ailh-builtins`) | Extracted in R3-04 as a standalone system; first-party tool definitions/handlers and web config register only through public tool registry/executor APIs with no control/runtime import; AP4-04 adds the `:core/builtin-tools` core plugin |
| L2 Capability domain | `persistence` | `src/persistence/` (`ailh-persistence`) | Extracted in R2-01; depends on kernel/foundation protocols only; event payload and definition snapshot codecs are registered by owning domains |
| L2 Capability domain | `session` | `src/session/` (`ailh-session`) | Keep session model/log/projection/replay, durable memory/file session backends and handles, the shared persistence adapter bridge, and AP6-01 recorded plugin-composition validation/migration; attachments live in the shared content module |
| L2 Capability domain | `content` | `src/content/` (`ailh-content`) | Extracted in R2-04: shared content identity/locator/media-type/digest contracts, artifact metadata and content stores, spill policy, and bounded local attachment storage/store adapters |
| L2 Capability domain | `agent` | `src/agent/`, `src/agent/protocol/`, `src/agent/codec/`, `src/agent/context/`, `src/agent/context-bridge/` (`ailh-agent`, `ailh-agent-protocol`, `ailh-agent-codec`, `ailh-context`, `ailh-context-bridge`) | Five standalone ASDF systems since ADR-0140: protocol depends only on kernel and stays stable; `agent` implements protocol and AP4-05 adds `:core/agent-loop`; codec depends on agent; context depends on protocol/content/foundation/kernel/LLM/platform; context-bridge depends on agent/protocol/content/context/kernel/LLM |
| L2 Capability domain | `agent-lifecycle` | `src/agent/lifecycle/` (`ailh-agent-lifecycle`) | Co-located under `src/agent/` as a separate L2 system: definition/instance/run lifecycle and scheduling; AP4-05 adds `:core/agent-registry` and `:core/agent-manager` services with pause/resume, checkpoint, and recovery coverage; AP4-07 adds per-instance child scope/context ownership and `dispose-agent-instance` cleanup |
| L2 Capability domain | `orchestration` | `src/orchestration/` (`ailh-orchestration`) | Slimmed in R4-05 to protocol, task/registry, coordination, and retained subagent responsibilities with the approved 482-export facade (386 core + 88 retained subagent + AP4-06 scheduler/subagent plugin facades) and responsibility-split source modules; AP4-06 adds `:core/orchestration-scheduler`/`:core/subagent-manager` plugins; product glue moved to `ailh-product-adapter` in R4-02; workflow extracted to `ailh-workflow` in R4-03; skills extracted to `ailh-skills` in R4-04; see [Orchestration Export Split Plan](orchestration-split-plan.md) |
| L2 Capability domain | `workflow` | `src/workflow/` (`ailh-workflow`) | Extracted in R4-03 with the approved 106-export facade: definitions, versioned DAG execution, durable state/projections, approvals, timers/signals, retry/compensation, persistence codecs, and AP4-06 `:core/workflow` registry plugin; imports capability protocols, public orchestration budget contracts, and the `ailh-skills` facade |
| L2 Capability domain | `skills` | `src/skills/` (`ailh-skills`) | Extracted in R4-04 with the approved 58-export facade: skill model/registry, deterministic selection, descriptor loading, layered catalogs, lazy loader tool binding, skill definition adapter, and AP3-02/AP4-06 `:core/skills` plugin with registry/catalog contexts; imports kernel/foundation, LLM, tools, agent, and session protocols only |
| L2 Capability domain | `integrations` | `src/integrations/` (`ailh-integrations`) | Keep MCP/LSP as protocol-backed integrations; AP4-04 adds `:core/mcp`/`:core/lsp` plugins and manager cleanup |
| L2 Capability domain | `observability` | `src/observability/` (`ailh-observability`) | Extracted in R5-01: event/span/metric bridge, OTLP exporters, provenance/cost hooks, and future evaluation/quality seams; generic telemetry context remains in foundation |
| L2 Capability domain | future `memory` (M36 / RFC-0007) | Future `src/memory/` (`ailh-memory`) | Add only through M36 after boundary gates; owner/protocol/dependency mapping in [Future RFC Module Map](future-module-map.md) |
| L2 Capability domain | future `identity` / `governance` (M39 / RFC-0017, RFC-0018) | Future `src/identity/` (`ailh-identity`) and `src/governance/` (`ailh-governance`) | Add only through M39; authorization remains in `ailh-security` and governance stays separate; see [Future RFC Module Map](future-module-map.md) |
| L3 Authoring and quality | future `dsl` / `evaluation` (M37 / RFC-0008, M38 / RFC-0011) | Future `src/dsl/` (`ailh-dsl`) and `src/evaluation/` (`ailh-evaluation`) | Authoring/quality layers consume public capability protocols; capability modules never import them; see [Future RFC Module Map](future-module-map.md) |
| L3 Application and operations | future `image` / `operations` (M40 / RFC-0010, RFC-0012) | Future `src/image/` (`ailh-image`) and `src/operations/` (`ailh-operations`) | Operations compose runtime/image/persistence public protocols; runtime and capability modules never import them; single-node default; see [Future RFC Module Map](future-module-map.md) |
| L3 Application and control | `product-adapter` | `src/product-adapter/` (`ailh-product-adapter`) | R4-02 moved product runtime, model-tool wiring, and product projections out of orchestration; R5-02 extracted it into its own ASDF system so runtime can depend on it one-way; imports public orchestration/skills/workflow and tools/agent/session/platform/kernel APIs only |
| L3 Application and control | `runtime` | `src/runtime/` (`ailh-runtime`) | Extracted in R5-02: composition root with profile/config normalization, system assembly, capability registration, and runtime reports; depends on capability systems and `ailh-product-adapter`, never imported by capability modules |
| L3 Application and control | `management` | `src/management/` (`ailh-management`) | Extracted in R5-03: layered profiles, bundles, local plugin store/management, health reports, and reload helpers; imports kernel/foundation plus public runtime APIs only, with no control or capability-internal imports |
| L3 Application and control | `application` | `src/application/` (`ailh-application`) | AP5-02 application service implementation adapter layer: owns concrete capability/provider wiring for profiles, session backends, context budgets, attachments, orchestration helpers, diagnostics/OTLP export, and recovery so `ailh-services` remains a host-facing public facade; depends on capability/provider packages only and never on services/control/runtime/CLI/product |
| L3 Application and control | `services` | `src/services/` (`ailh-services`) | Extracted in R5-04: headless profile/attachment loading and the host-facing application service facade over control host, runtime, management, and `ailh-application`; R5-06 adds the public human-command, control-client/query-command, and console facades; AP5-02 removes direct concrete capability/pkg imports from services while preserving public APIs and error translation; R5-06/ADR-0141 owns the UI-facing error classification, control condition translation, report formatters, and safe profile reader as service APIs instead of re-exporting lower layers; depends one-way on control/application and never on protocols/CLI/product |
| L3 Application and control | `protocols` | `src/protocols/` (`ailh-protocols`) | Extracted in R5-04: control wire/JSON-RPC 2.0 codecs, SDK/ACP stdio servers, and control adapter over the public `ailh-services` facade; R5-06 adds protocol event-envelope helpers and the public `protocol-control-default-call` client bridge; AP5-03 adds `:bootstrap-host` adapter/server entrypoints and `protocol-install-bootstrap-host`/`protocol-clear-bootstrap-host` for the Emacs/SLY default bridge; no direct `ailh-control` or capability internals |
| L3 Application and control | `control` | `src/control/` (`ailh-control`) | Extracted services/protocols/product-adapter/management/runtime in R5; retains host/plane/client/transport/inspect/human-command and event handlers, plus host service modules `host-session.lisp`, `host-approval.lisp`, `host-agent.lisp`, `host-human-command.lisp`, `host-orchestration.lisp`, `host-management.lisp`, `host-diagnostics.lisp`, and `host-protocol.lisp`; R5-06 classifies protocol query/command methods and isolates human-command host dispatch in `host-human-command.lisp`; AP5-03 adds optional environment-provider composition and public `:inspect/plugin-tree`/`:inspect/service-providers`/`:inspect/waiting-reasons`/`:inspect/effective-config`/`:inspect/health` methods plus diagnostics fields; AP6-01 adds `:inspect/plugin-composition`, `control-host-plugin-composition`, session creation/replay/export/fork composition validation/migration, and `:composition-incompatible` error mapping |
| L4 Experience and operations | `cli` / `emacs` / `devtools` / `testing` | `src/cli/`, `emacs/`, future `src/devtools/` (`ailh-devtools`), future `src/testing/` (`ailh-testing`) | R5-06: `ailh-cli` depends only on `ailh-services` and `ailh-protocols`; reports/queries stay separate from human commands, Emacs consumes the public protocol client; M38 workbench/testing consume public services/protocols and read APIs; see [Future RFC Module Map](future-module-map.md) |
| L4 Experience and operations | tests and operations | `t/`, `scripts/` | Mirror target modules in tests; keep tooling offline and deterministic |
| Product umbrella | `product` | `ailh.asd`, `ailh-product` | Umbrella only; no business logic |
| Reference plugin | `ailh-plugin-hello` | `examples/plugins/hello/` | Loadable reference plugin; not a core capability |

### Allowed import directions

| Importer | Allowed imports | Forbidden imports |
| --- | --- | --- |
| `kernel` / platform | kernel/platform internals and CL | Any capability, application, or UI module |
| `foundation` | `kernel`, foundation protocol/utility modules | Capability, application, or UI modules; concrete providers/backends/exporters |
| Capability domains | `kernel`, `foundation`, and the lower capability protocols listed below | `control`, `runtime`, `services`, `protocols`, `cli`, `product`, UI, or concrete provider/storage/execution/exporter implementations from core code |
| `runtime` | Any capability module (composition root only) | UI; capability modules must never import `runtime` |
| `management` / `services` / `control` / `protocols` | kernel/foundation plus `runtime` and public service/protocol APIs from lower layers | Capability internal packages, mutable runtime internals, cycles, UI |
| `cli` / Emacs / future workbench | `services` and public protocol clients only (`ailh-cli` depends only on `ailh-services` and `ailh-protocols`); service exports are service-owned APIs, never lower-layer re-exports | Capability internals, `ailh-control`/runtime/management/product-adapter internals, direct state mutation, persistence internals; `ailh-cli` may not call `control-host-*` or reference mutable runtime/control state |
| `product` | Umbrella dependency on capability systems | Business logic or hidden re-exports |

Capability-specific target edges:

- `security` imports only `kernel` and `foundation`.
- `execution` imports `kernel`, `foundation`, and `security`.
- `llm` and its provider adapters import `kernel`/`foundation` (providers may
  use config, JSON, and transport); they do not import `tools` or `agent`.
- `tools` imports `kernel`, `foundation`, `ir`, `security`, and the execution
  protocol; it does not import concrete execution adapters.
- `builtins` imports `tools`, `execution`, `security`, context/content/config
  protocols; it does not import `control`.
- `persistence` imports `kernel`, `foundation`, and event/definition/snapshot
  protocols; it does not import `agent` or `session` implementations.
- `session` imports `kernel`, `foundation`, and agent/persistence/content
  protocols; it does not own persistence or attachment implementations after R2.
- `agent` imports `llm`, `tools`, `security`, execution/persistence protocols,
  and context protocols; `agent-lifecycle` consumes agent/session/persistence
  protocols.
- `orchestration`, `workflow`, and `skills` import agent/lifecycle, tools,
  execution, security, and persistence protocols plus each other only through
  explicit protocols; product/runtime glue stays outside these domains in
  `ailh-product-adapter` (`src/product-adapter/`), which imports public
  orchestration/workflow facades and never provides imports back to
  orchestration.
- `workflow` imports kernel/foundation, definition-registry, LLM/agent/
  session/persistence/security protocols, public orchestration budget
  contracts, and the `ailh-skills` facade; it imports no orchestration
  internals and no control/runtime/services/CLI packages.
- `skills` imports kernel/foundation, definition-registry, LLM, tools, agent,
  and session protocols; it imports no orchestration, workflow, or
  control/runtime/services/CLI packages.
- `observability` imports foundation telemetry plus event/persistence protocols;
  it does not import `control` or concrete exporters from domain code.
- `runtime` is the composition root: it imports capability systems and
  `ailh-product-adapter`, and never imports `control`, `services`, `management`,
  `protocols`, `observability`, `cli`, or `product`. Capability modules never
  import `ailh-runtime`; `product-adapter` imports public capability/protocol
  APIs only and never imports runtime, control, or services.
- `management` imports kernel/foundation plus public runtime APIs from lower
  layers only; it never imports `control`, `services`, `protocols`, `cli`,
  `product`, or capability internals, and health/reload validation failures
  signal `management-health-error`.
- `services` is the application facade: it imports control, runtime, management,
  observability, product-adapter, and capability setup APIs but never imports
  `protocols`, `cli`, or `product`. `protocols` imports kernel/foundation plus
  `services` only; it never imports `control`, runtime/management/observability,
  capability internals, CLI, or product, and control wire adapters use public
  service methods/tokens/versions rather than control host internals.
  `control` never imports `services` or `protocols`.
- Future `memory` and `governance` modules import foundation, security,
  persistence, and their declared domain protocols; they do not extend
  `session` or `control` internals.

Observability was extracted from `ailh-control` in R5-01 and now depends only
on kernel, foundation, and session protocols; R5-02 extracted `ailh-runtime`
and promoted `ailh-product-adapter` to a standalone system so the composition
root no longer lives inside `ailh-control`; R5-03 extracted `ailh-management`
into `src/management/` as a standalone system depending only on
kernel/foundation and public runtime APIs; R5-04 extracted `ailh-services`
(`src/services/`), `ailh-protocols` (`src/protocols/`), and moved
`ailh-product-adapter` to `src/product-adapter/`, leaving `src/control/` with
the control host/plane/client/transport/inspect/human-command; R5-06 adapted
CLI and Emacs to public application services/protocol clients and separated
human commands from query operations; R5-07 adds offline
application/control/observability contract tests for profile precedence,
control lifecycle, query/command separation, and span/event correlation. R6-06
closes out the dependency allowlist by routing builtins through the
`ailh-execution-core` advanced execution adapter port and moving shared HTTP
secret redaction into `ailh-transport`, eliminating both legacy edges. No
temporary dependency exceptions remain; new violations must fail. The R0-02
package dependency baseline and the offline cycle check are documented in
[Package Dependency Graph](package-dependencies.md) and run with
`./scripts/check-package-dependencies.sh`. R0-03 enforces the forbidden
capability/application, core/concrete-adapter, and UI/internal-state edges with
the exception registry (now empty) in the same document. The R0-04
cross-domain contract ownership, producer/consumer map, and duplication
register are in
[Cross-Domain Contract and Duplication Inventory](contract-inventory.md). The
AP3-01 finalized service IDs, interface ownership, provider/implementation
systems, events, dependencies, and consumer rules are in the
[All-Plugin Service Contract Inventory](service-contract-inventory.md) /
[`service-contracts.sexp`](service-contracts.sexp), enforced by the
all-plugin boundary guard. AP3-02 activates the pilot
`:observability-hooks`, `:skill-registry`, and `:provider-registry` contracts
through the built-in `:core/observability`, `:core/skills`,
`:core/model-gateway`, `:provider/deepseek`, and
`:provider/openai-compatible` plugins described by the reusable
[Core Plugin Template](core-plugin-template.md). The R0-05 metrics baseline (per-package exports,
file hotspots, package graph and forbidden-edge baseline) is recorded in
[Architecture Baseline Metrics](architecture-baseline.md).

### ASDF system extraction rule

- Every production package boundary outside the intentional
  `ailh-foundation` shared-contract bundle has its own root `.asd` system
  (ADR-0140); `ailh-platform` and `ailh-kernel` are separate systems,
  `ailh-llm` and `ailh-llm-providers` are separate systems, and the agent
  protocol/codec/context/context-bridge/lifecycle packages are separate
  systems.
- A module system's direct `:depends-on` must exactly equal the owning systems
  of its packages' `defpackage` imports plus qualified `package:` references;
  do not add broad convenience dependencies or hide packages inside another
  system's `:components`, and keep `ailh-product` equal to all production module
  systems. `t/architecture/system-boundary-tests.lisp` enforces this contract and
  rejects system cycles.
- Promote new code to a new ASDF system when it has an independent dependency
  direction, optional loading requirement, distribution seam, or replaceable
  implementation boundary; otherwise keep a package/directory boundary inside
  the existing system until the extraction gate.
- Do not copy the many micro-systems proposed by individual RFCs into one
  product. The target modules and extraction tasks are those in the
  [Refactoring Roadmap (R0–R6)](refactoring-roadmap.md).
- Every new system uses the `ailh-` lowercase kebab-case naming convention,
  shares `VERSION`, declares `AGPL-3.0-only`, delegates `test-op` to
  `ailh-tests`, aligns its source directory with its package, and must pass the
  package-cycle, system-boundary, and layer guards.
- Planned modules remain logical targets until their roadmap task gate; no
  placeholder system is added ahead of the extraction task.

## Package map

The project uses explicit package definitions and avoids accidental exports.

| Package | Purpose |
| --- | --- |
| `ailh-platform` | Injectable clocks, deadlines, sleepers, locks, atomics, cancellation tokens, workers/schedulers, process/filesystem operations, host runtime adapter protocol, XDG Base Directory resolution, native SBCL adapter, and recording mock adapter |
| `ailh-kernel` | Kernel, context, plugin protocol, plugin-local config and minimal configuration protocol, events, diagnostics, effects, scopes, services, typed events, transactions, introspection, loader, conditions, error-policy restarts |
| `ailh-boot` | Capability-free bootstrap host (`ailh-boot.asd`, `src/boot/`): layered profile/bundle/patch composition over shared config contracts, built-in core plugin catalog/manifests/source types/core bundle assembly, protected service contracts and plugin trust/permission validation, fail-fast boot diagnostics with stable codes, AP5-04 compatibility deprecation diagnostics/migration policy for legacy profile fields, plugin directories, and runtime-capability-plugin, AP6-01 `bootstrap-host-plugin-composition` effective composition snapshots, kernel/context/plugin-catalog creation, plugin-tree load/start/shutdown, host-mode registration/launch, and bootstrap host conditions |
| `ailh-event-registry` | Shared event envelope, versioned descriptors, metadata/versioning, payload codecs/upcasters, and registered consumer handler dispatch |
| `ailh-definition-registry` | Shared definition descriptor, adaptation protocol (`definition-descriptor-of`), lifecycle/status and SemVer validation, canonical content hash, and versioned registry contract |
| `ailh-config` | Declarative configuration schema registry, domain/field metadata, bounds/types/enums/defaults/normalizers/validators/merge policies, layered resolution, safe config reader, validation/effective dumps, and layer/key/source error attribution |
| `ailh-json` | Shared JSON object/array model, parser/encoder, key/value conversion, and bounded JSON Schema subset validation |
| `ailh-ir` | Shared tool-call, tool-parameter, and tool-definition model/tool IR and base validation conditions |
| `ailh-transport` | Shared JSON-RPC 2.0 codec/client, line/Content-Length framing, process runner/process-tree cleanup, TCP socket adapter/facade, HTTP transport/curl fallback, secret redaction helpers, and transport conditions |
| `ailh-tools` | Tool validation, scope-aware registry, permissions, approval hooks, execution pipeline, sandbox policy/backends, filesystem/process boundaries; AP4-04 adds `:core/tool-registry` and `:core/tool-executor` plugins (`plugin.lisp`) |
| `ailh-llm` | LLM model/content blocks, v2 stream events/assembler/accumulator/adapters, scope-aware provider protocol/registry, capability catalogs and provider model listing, model gateway middleware/stream/API, retry/errors, fake/recorded/replay providers |
| `ailh-llm-providers` | Concrete DeepSeek/OpenAI-compatible HTTP/SSE adapters, provider config/factory, capabilities, diagnostics |
| `ailh-content` | Shared content identity/locator/media-type/digest contracts, artifact metadata, memory/file content stores, spill policy, base64/media helpers, immutable attachments, bounded attachment store, and content-block adapters |
| `ailh-security` | Security principal/request model, policy decisions with audit levels, policy manager and evaluation, capability lifecycle, unified decision/approval/governance pipeline and audit records, context injection, and policy definition descriptor adapter |
| `ailh-agent` | Conversation, session and context-governance events/logs, registered projections, scoped agent configuration, bounded loop, step trace, runtime protocol implementation; AP4-05 adds `:core/agent-loop` (`plugin.lisp`) publishing the replaceable `:agent-loop` service with stable `agent-runtime-run` delegation; AP4-07 adds owned child scope/context disposal (`dispose-agent`, `agent-disposed-p`) and preset support in runtime |
| `ailh-agent-protocol` | Provider/session/control-independent runtime protocol: run state/transitions, context hooks, event query, tool dispatch, lifecycle observations, and run entry |
| `ailh-agent-codec` | Owner-domain payload codecs and descriptor-backed session event codecs; registers built-in descriptors, upcasters, and compatibility forms with `ailh-event-registry` |
| `ailh-persistence` | Persistent entities/state repositories, event stores, checkpoints, definition snapshots, outbox/inbox, idempotency, reconciliation, runtime leases, recovery manager, and domain adapter protocol |
| `ailh-session` | Session snapshots, durable memory/file backends and handles, registered projections, replay/inspection/query/export, and session persistence bridge; public session error boundary over descriptor-backed event serialization/upcasting (attachments live in `ailh-content`) |
| `ailh-orchestration` | Durable task DAG, planning/jobs, isolated and managed/fork subagents, coordination, durable orchestration records, and AP4-06 `:core/orchestration-scheduler`/`:core/subagent-manager` plugins |
| `ailh-skills` | Skill definitions/registries, deterministic selection, prompt rendering, safe `skill.sexp` loading, layered catalogs, lazy loader tool binding, context helpers, skill definition descriptor adapter, and `:core/skills` registry/catalog plugin |
| `ailh-workflow` | Durable sequential and versioned DAG workflows: definitions/registries, prompt templates, approvals, cancellation, timers/signals, retries/compensation, durable events/projections, workflow persistence codecs, and AP4-06 `:core/workflow` registry plugin |
| `ailh-product-adapter` | Standalone application-layer orchestration product adapter (`ailh-product-adapter.asd`, `src/product-adapter/`): runtime/session state, model-tool definitions/registration, workflow descriptor loading, subagent actions, durable product projections, and AP4-06 `:core/orchestration` runtime/tool plugin moved out of orchestration in R4-02 and extracted from `ailh-control.asd` in R5-02; source moved out of `src/control/` in R5-04 |
| `ailh-context` | Pure prompt sections/scope-aware registry, workspace instructions, token budgets, compaction policy/operations, overflow classification, and artifact-to-event bridge; AP4-03 adds the `:core/prompt-registry`, `:core/workspace-instructions`, `:core/context-budgets`, `:core/context-compaction`, and `:core/context-artifacts` core plugins (`plugin.lisp`) with config specs, services, context bindings, health, and cleanup; depends on shared content contracts and protocol only |
| `ailh-context-bridge` | Agent-side bridge: `session-log`/event protocol specializations and `context-governor` context controller; AP4-03 adds the `:core/context` plugin (`plugin.lisp`) publishing `:context-controller` over budget/policy/content services |
| `ailh-builtins` | Built-in tool definitions/handlers, advanced execution through the `ailh-execution-core` adapter port, web config/policy over shared HTTP transport, catalog registration and permissions; AP4-04 adds `:core/builtin-tools` (`plugin.lisp`) publishing `:builtin-tools` and scoped definitions |
| `ailh-control` | Standalone control host/plane/client/transport/inspect/human-command system (`src/control/`): registries, versioned control protocol/host with disjoint query/command method sets, sessions/agents/runs, live assistant/tool event bridge, separate human-command host dispatch in `host-human-command.lisp`, host service modules in `host-*.lisp`, projections/search/error-code reference/diagnostics report, approval/question roundtrips, stdio/socket transports, inspection data/renderers; consumes orchestration through `ailh-product-adapter` rather than direct `ailh-orchestration` imports |
| `ailh-services` | Standalone host-facing application facade (`ailh-services.asd`, `src/services/`): service-owned conditions/UI error classification/control error translation, headless profiles over management composition/safe reader/directory helpers with `service-read-profile-file`, CLI attachment policy, `application-service` delegates over control/runtime/management and `ailh-application` adapters, public human-command/control-client/query-command/console facades, auth-token/protocol-version helpers, `service-format-health-report`/`service-format-plugin-report`, export/reload/report/plugin facades; no lower-layer re-exports and no concrete capability/provider package imports (AP5-02) |
| `ailh-application` | Standalone application service implementation adapters (`ailh-application.asd`, `src/application/`): profile provider/routing installation, session backend factories and session-handle analytics, OTLP session export, multimodal attachment ingestion, orchestration plan/todo/goal/job adapters, and persistence recovery setup; exposes adapter errors translated by `ailh-services` into service conditions and depends only on concrete capability/provider packages |
| `ailh-protocols` | Standalone protocol adapters (`ailh-protocols.asd`, `src/protocols/`): JSON/control wire conversion and event envelopes, JSON-RPC 2.0 codec/client, control adapter and public default control client call, SDK JSON-RPC stdio server, ACP stdio server over public services |
| `ailh-observability` | Session-event span/metric/log bridge, OTLP/HTTP JSON exporter, payload/batch construction, provenance/cost records and hooks, export/hook conditions, future evaluation/quality seams |
| `ailh-runtime` | Standalone runtime host assembly coordinator (`ailh-runtime.asd`, `src/runtime/`): registers runtime schema domains, Profile v2 runtime config/schema and normalization (delegating generic helpers to foundation), compatibility capability registry bridge/fallback, kernel service-contract resolution and runtime assembly, built-in/MCP/LSP tool and context wiring, default agent factory, per-agent child scope/context and preset overrides, effective config/diagnostics (including tracked agents), and agent disposal; dead transitional `make-core-*` capability plugin factories were removed in AP6-06 |
| `ailh-management` | Standalone management plane (`ailh-management.asd`, `src/management/`): profile schema registration, `default-profile-path` for opt-in XDG profile discovery, shared `config-layer`-based layered profile composition via `resolve-config-layers`, kernel configuration protocol implementation on `profile-composition`, bundles/health reports, local plugin store/management, reload helpers, and management health/profile/plugin-store conditions with layer/key/source attribution |
| `ailh-cli` | Headless profile loader (runtime-aware), CLI commands (incl. projection/search/errors/diagnostics/export otlp/provider model listing), streaming one-shot/interactive runs, terminal approvals/questions, separated report formatters and human-command registrations, TUI facade, stdio control server, exit codes; depends only on `ailh-services` and `ailh-protocols` |
| `ailh-plugin-hello` | Reference plugin, greeting service contract, scoped contribution, and typed event listener |
| `ailh-tests` | FiveAM test suites and runner, including protocol, orchestration, security/execution, and application/control/observability contract/conformance suites |

Each package exports only its public API. Internal helpers are prefixed with `%`
and remain unexported. Export lists are audited against actual use by source,
tests, scripts, documentation, and dynamic symbol lookups. The only exported
dynamic special variables are `*control-host*`, `*control-plane*`,
`*current-platform*`, `*runtime-adapter*`, and `*socket-adapter*`; raw event
registry and telemetry context/collector specials remain internal and are bound
through `with-event-registry`, `with-telemetry-context`, and
`with-telemetry-collector`.

## Current contracts and conformance

These sections define the stable contracts, conformance suites, module template,
and extension seams that new code must use. Architecture tests in
`t/architecture/` enforce the boundaries.

### Shared definition descriptors and registry

`ailh-definition-registry` (`src/foundation/definition-registry/`) provides a
domain-neutral contract for definition identity, versioning, lifecycle, and
content hashing. It imports only `ailh-kernel` and `ailh-platform`; concrete
domain packages specialize `definition-descriptor-of` to adapt their existing
definition objects without reverse dependencies into the foundation layer.

A `definition-descriptor` carries:

- `id` (non-nil symbol or non-empty string) and keyword `kind`;
- three-part numeric `version` (default `0.1.0`);
- `schema` (schema identifier keyword/symbol/string), `source` (NIL, string,
  symbol, or plist), and `owner` (owner identifier);
- lifecycle `status` and ordered `lifecycle` status history;
- portable `metadata` and domain `content` used for canonical hashing;
- a deterministic 64-bit FNV-1a `content-hash` (`definition-digest`).

The descriptor statuses and transition table cover the RFC-0008 lifecycle:
`:draft`, `:expanded`, `:validated`, `:compiled`, `:registered`, `:active`,
`:deprecated`, `:disabled`, `:retired`, plus explicit failure states. Status and
lifecycle changes are validated by `definition-descriptor-with-status` and do
not alter the content hash.

`definition-registry` is keyed by `(kind id version)` and stores multiple
versions per definition. Registering identical content for an existing key is
idempotent; different content for the same key signals `duplicate-definition`.
Lookup without an explicit version returns the latest version using
`compare-versions`; registering new content requires a new version. Domain
registries map to shared descriptors through the domain adapters:

| Definition source | Descriptor kind | Schema | Owner |
| --- | --- | --- | --- |
| `agent-definition` | `:agent` | `:agent-definition-v1` | `:agent-lifecycle` |
| `agent-descriptor` | `:agent` | `:agent-descriptor-v1` | `:orchestration` |
| `tool-definition` | `:tool` | `:tool-definition-v1` | `:tools` |
| `workflow` | `:workflow` | `:workflow-definition-v1` | `:workflow` |
| `workflow-version` | `:workflow` | `:workflow-version-v1` | `:workflow` |
| `security-policy` | `:policy` | `:security-policy-v1` | `:security` |
| `skill` | `:skill` | `:skill-v1` | `:skills` |

### Protocol conformance fixtures and sample module

The offline suite `:ailh-protocol-conformance` (`t/conformance/`) verifies the
three shared protocol contracts with reusable fixtures:

- event codecs: descriptor registration, encoder/decoder round-trip, legacy
  payload upcasting, envelope encode/decode, handler dispatch, and conflict
  conditions;
- definition registries: `definition-descriptor-of` adaptation, lifecycle
  transitions, canonical data/hash round-trip, versioned lookup, duplicate
  conflict handling, status updates, dump/restore, and unregister semantics;
- agent runtime protocol: run state/transitions, context-controller
  specialization (`agent-context-prepare-request`), event query/filtering,
  tool definition lookup/dispatch, lifecycle observations, and run entry.

The sample module fixture package `ailh-conformance-sample`
(`t/support/conformance-sample-module.lisp`) uses all three contracts
end-to-end without concrete providers or persistence: its definition adapts to
the shared descriptor and registry, its versioned event registers a codec,
upcaster, and projection handler, and its runtime implements the agent runtime
protocol. `ailh-conformance-sample:run-sample-module` exercises that flow and is
covered by the conformance suite.

The new-module checklist in the
[Developer Guide](developer-guide.md#43-new-module-checklist-and-contract-registration-points)
records the registration points for event descriptors/codecs/handlers,
definition adapters/registries, runtime protocol generics, context bridge
placement, conformance fixtures, and documentation/baseline updates.

### Orchestration, workflow, and skills conformance

The offline suite `:ailh-orchestration-conformance`
(`t/conformance/orchestration-conformance-tests.lisp`) verifies the extracted
orchestration/workflow/skills capability surface without external services:

- deterministic orchestration scheduler FIFO/priority planning, bounded waves,
  repeated-run equivalence, and task DAG validation (duplicates, unknown
  blockers, cycles, CAS conflicts, and transition legality);
- versioned workflow DAG validation, hash/tamper checks, deterministic
  skipped-branch execution order, and projection stability;
- durable recovery through session-log encode/decode round-trips for task
  projections and waiting timer workflow runs, including resumed execution;
- versioned workflow approval boundaries (durable wait/approve/deny decisions,
  persisted decision correlation, hook approve/deny, and completed-run resume
  rejection);
- deterministic skill selection scoring, registration-order tie breaking,
  limits, prompt rendering, missing/duplicate errors, and scoped overrides;
- system dependency, source import, and public facade guards across
  `ailh-orchestration`, `ailh-workflow`, and `ailh-skills`.

### Application, control, and observability contract tests

The offline suite `:ailh-application-control-observability-contract`
(`t/conformance/application-control-observability-contract-tests.lisp`)
verifies the application, control, and observability boundaries without
external services or credentials:

- profile precedence: layered profile composition ordering
  (`:defaults :composition :profile-parent-1 :profile :patch-overlay-*`),
  parent/composition/profile/patch override precedence, deep-merged `:context`
  and `:web` fields, patch order, dumps, and layer/key/source error attribution
  for invalid patches and unsafe profile input;
- control lifecycle: public `application-service` protocol envelopes for
  capabilities, local auth failure, session create/query/get/events,
  agent create/prompt, question ask/list/answer/duplicate handling,
  agent removal, session deletion/not-found, and approval
  requested/decided/run-finished flow with cooperative wait;
- query/command separation: disjoint query and command method sets matching
  capabilities and protocol adapter discovery, every query method executing
  without advancing the control event cursor, command methods emitting events,
  and human commands dispatching outside the protocol query/command sets;
- span/event correlation: telemetry context trace/correlation/session
  propagation through agent spans and session events, event encode/decode
  correlation round-trips, event-span id correlation, OTLP derived span
  trace/parent/event-sequence attributes, and summary token/event totals.

### Future evaluation and quality extension seams (R5-01)

R5-01 extracts observability into the standalone `ailh-observability` system
under `src/observability/` and documents where future evaluation and quality
work attaches. Generic telemetry records/context/collector stay in
`ailh-telemetry` (`src/foundation/telemetry/`); the event-to-span/metric bridge,
OTLP exporters, and provenance/cost hooks live in `ailh-observability`; durable
session logs remain the source of truth. No new protocol, registry, package, or
feature implementation is added here: the existing records, hooks, telemetry
collector, and session-event protocols are the seams.

| Area | Current contract/seam | Future owner and attachment point | Invariant |
| --- | --- | --- | --- |
| Evaluation records | `provenance-record` (`:source-type :evaluation-record`), `cost-record`, session events, and telemetry context/records | Future `future-evaluation` modules attach through explicit `provenance-hook`/`cost-hook` injection (`collect-provenance-records`/`collect-cost-records`), session-event consumers, or collector listeners; they own evaluator definitions, datasets, scoring, and evaluation reports | Evaluation consumes observability records/events; observability never evaluates model output, invokes an evaluator, or depends on a model-provider package |
| Quality signals and reports | `telemetry-metric`/`telemetry-log`, `provenance-record`, `cost-record`, deterministic `aggregate-cost-records` | Future `future-quality` modules derive quality reports from versioned session/provenance/cost data and publish results through injected exporter or persistence boundaries | Quality signals are derived and never mutate session history; score/quality schemas require versioned serialization and explicit migrations; quality modules remain outside execution adapters |
| Exporter and sink boundaries | `telemetry-exporter` protocol plus `otlp-telemetry-exporter`, `otlp-exporter`, `otlp-log-payload`/trace/metric payload helpers | Alternative OTLP/HTTP, trace/metric, or quality exporters implement the generic exporter protocol or injected hooks outside capability domains and application services | Capability domains do not import `ailh-observability`; exporter failures never alter session durability or agent behavior; observability exports are synchronous and outbound only |

#### Current non-goals and dependency direction

- Not implemented in R5-01: an evaluator engine, datasets, scoring/ranking,
  LLM-as-judge, quality judgments, evaluation persistence, human review
  workflow, or quality dashboards. `future-evaluation` and `future-quality` are
  named extension seams only.
- No new evaluator, model, or exporter dependency is added to
  `ailh-observability`; its ASDF dependencies are limited to `ailh-kernel`,
  `ailh-foundation`, and `ailh-session`, and its sources import no `control`,
  `runtime`, `services`, `protocols`, `management`, `cli`, `product`, `llm`,
  `tools`, `agent`, `orchestration`, `workflow`, or `skills` package.
- Provenance and cost hooks are injected explicitly through `:hooks` on
  `collect-provenance-records`/`collect-cost-records` with no global mutable
  hook registry. Hook inputs expose event type, sequence, turn, step, session
  id, the event, and its encoded form; outputs are validated safe plists or
  records, and invalid outputs signal `invalid-observability-hook` or the
  corresponding record condition.
- Changing provenance, cost, or telemetry record schemas requires versioned
  serialization or migrations; offline contract tests live under
  `t/observability/observability-tests.lisp` (`:ailh-observability`) and
  architecture guards in `t/architecture/architecture-tests.lisp`.

### Future identity, authorization, trust, and governance/oversight extension seams (R3-06)

R3-06 documents where future RFC-0017 (identity, tenant, authentication,
authorization, capability/delegation, trust, federation) and RFC-0018
(governance, risk, human oversight, policy lifecycle, production governance,
emergency control) work attaches. No new protocol, registry, package, or
feature implementation is added here: the existing `ailh-security` protocol,
unified decision pipeline, and execution adapter boundaries are the seams.

| Area | Current contract/seam | Future owner and attachment point | Invariant |
| --- | --- | --- | --- |
| Identity, authentication, tenant | `security-principal` (`id`, `kind`, `attributes`), `security-request` (`principal`, `context`, `metadata`) | Future identity/tenant modules resolve and verify subjects, then construct validated principals/requests with tenant/authentication attributes or a future request subtype before `authorize-security-request` or tool boundaries; `ailh-security` stays free of provider dependencies | Authentication is not authorization; unknown/unverified identity or tenant fails closed; execution adapters never resolve identity or tenant |
| Authorization policy | `security-manager`, `security-policy`, `evaluate-policy`, `combine-policy-decisions`, `policy-decision` (`:allow`, `:deny`, `:require-approval`, `:allow-with-constraints`, obligations, audit level) | Future authorization engines (RBAC/ABAC/ReBAC or trust-aware policy inputs) compose with policies or a future security-manager adapter; every request still passes `authorize-security-request` | Policies only narrow baseline permissions (`deny` > `require-approval` > `allow-with-constraints` > `allow`); execution adapters never evaluate authorization policy; unknown/indeterminate inputs map to fail-closed denial unless a future decision vocabulary is versioned |
| Capability and delegation | `capability` (`issuer`, `subject`, `resource`, `actions`, `constraints`, `expires-at`, `delegation-policy`, `parent-id`, `revocation-id`/`revocation-policy`, `metadata`), `issue-capability`, `delegate-capability`, `validate-capability`, `revoke-capability`, revocation listeners | Future delegation-chain, tenant, issuer, or signed/persistent capability adapters may supply or validate these fields, while capability validation stays at the security pipeline boundary | Delegation only narrows actions/constraints/expiry/depth; approval never expands a capability; revocation fails closed and can cancel active executions through the service listener; a capability is an authorization credential, not identity or trust |
| Trust evaluation | `security-principal` attributes, `security-request` metadata/risk level, policy callbacks, `policy-decision` constraints/audit level; there is no trust engine | Future RFC-0017 trust engine/evidence/federation module evaluates contextual trust outside execution adapters and supplies results as validated request metadata or policy inputs | Trust is contextual and separate from authorization; trusted subjects still obey authorization and capability checks; revoked/unknown trust fails closed; trust is never a permanent bypass score |
| Governance and human oversight | `security-governance-hook` (ordered post-authorization hooks returning NIL/T/decision/plist), `security-approval-hook` (`security-approval-request` with correlation id), `security-decision-pipeline` approval policies `:ask`/`:never`/`:defer`, `security-decision-result` governance/approval fields | Future RFC-0018 governance module (risk classification, behavior boundaries, policy lifecycle/versioning, production governance, emergency control, oversight) implements governance/approval hooks or audit sinks and may coordinate durable approval adapters; durable approval records remain owned by workflow/control/persistence adapters | Authorization (`security-manager`/policy decision) and governance (risk/oversight/constraints/approval) are separate decisions evaluated in order; governance may only deny, require approval, or narrow constraints, never expand authorization; no governance policy in execution adapters or model prompts |
| Audit and policy lifecycle | `security-audit-record` (`correlation-id`, request/authorization/decision/governance/approval/constraints/outcome), `audit-sink` on pipeline/service, durable approvals in workflow/control | Future governance audit and policy lifecycle records may extend through request metadata/audit sinks and versioned persistence records; policy publication/rollback/simulation belong to governance/persistence, not security core or execution adapters | Every authorization, delegation, approval, governance, and emergency denial keeps a correlation id and durable/auditable record; schema changes require versioned serialization or migrations |
| Execution consumers and adapters | `authorize-security-request` result -> `execution-request-security-decision`, `execute-with-service`, backend `execute :around`, tool guarded pipeline, `execution-backend`/`execution-adapters` | `ailh-execution-core` and `ailh-execution-adapters` consume the final `policy-decision`, obligations, profile/isolation plan, and cancellation only | Execution adapters/backends never evaluate identity, authorization, trust, or governance and never add permission; all high-impact operations still enter through the centralized decision pipeline |

#### Current non-goals and dependency direction

- Not implemented in R3-06: identity registry, authentication manager, tenant
  manager/context, federation, trust records/evidence engine, authorization
  engine beyond ordered policies, delegation-chain store, risk engine,
  policy lifecycle/simulation/shadow/rollout/rollback, approval manager/dual
  control, human-oversight sessions, production governance, emergency control,
  signed or persistent capabilities/trust, and governance dashboards.
- Planned identity/tenant/governance modules are L2 capability domains that
  depend on `ailh-security` plus foundation/persistence protocols as needed;
  `ailh-security` must not depend on them, and no future module may be placed
  inside `ailh-execution-adapters` or evaluate policy inside execution
  backends. R6-05 assigns future RFC modules (M36–M40) to owner modules and
  protocols in the [Future RFC Module Map](future-module-map.md).
- Extension data crossing existing contracts uses validated
  attributes/metadata/obligations first. Changing request, decision, audit,
  capability, approval, or policy schemas requires versioned serialization or
  explicit migrations and focused tests in `t/security/` and
  `t/execution/security-execution-conformance-tests.lisp`.

### New-module structure and template

The canonical minimal example module lives in `templates/new-module/`
(`ailh-template-example`) and documents the required responsibility structure
for every new module:

- `package.lisp` — one explicit package boundary with reviewed public exports;
- `protocol.lisp` — CLOS classes/generic functions forming the extension
  surface while keeping concrete implementations separate;
- `model.lisp` — immutable records, accessors, and serialization contracts;
- `conditions.lisp` — structured conditions with `:reason`/`:report` context;
- `validation.lisp` — fail-closed validation and constructors;
- `runtime.lisp` — explicit injected composition/registries/lifecycle cleanup;
- `adapters.lisp` — concrete adapters that implement protocol generics,
  supervise external resources, bound I/O, honor timeout/cancellation, and
  never evaluate authorization/governance policy;
- `tests/<module>-tests.lisp` — focused offline tests under `t/<module>/`
  registered in `ailh-tests.asd` and `t/suite.lisp`;
- `docs/<module>.md` — module documentation plus synchronized updates to
  `docs/architecture.md`, `docs/developer-guide.md`, and
  `docs/package-dependencies.md`.

The compliance suite (`t/architecture/compliance-tests.lisp`) verifies the
template files/fixture forms, every source directory's `package.lisp`
boundary, every production package's layer classification, and package
documentation coverage across the architecture, developer, contribution, and
package-dependency guides. Package-graph tests enforce allowed layer imports,
forbidden edges, and zero cycles; adding a module without these boundaries or
required docs fails the architecture/compliance gates. The AP6-05 consolidated
compliance suite (`t/architecture/all-plugin-compliance-tests.lisp`) adds the
reviewed host/role allowlist check, direct-constructor allowlist scan, core
plugin contract-test matrix, and tree boot matrix to the same default test
run.

### Future RFC module ownership

R6-05 maps roadmap milestones M36–M40 to stabilized owner modules, protocols,
and dependency directions without adding feature code. The full table and
per-domain rules are in the [Future RFC Module Map](future-module-map.md):

| Milestone / RFC | Future domain | Owner modules and dependencies | Key boundaries |
| --- | --- | --- | --- |
| M36 / RFC-0007 | Memory and knowledge | Future `ailh-memory` (`src/memory/`, L2); kernel/platform/foundation, content, persistence, security/LLM/agent/context public protocols | Memory is opt-in retrieval with provenance/token bounds; never authoritative over instructions or policy; no runtime/control/UI/provider imports in core |
| M37 / RFC-0008 | Lisp-native DSL and versioning | Existing `ailh-definition-registry`/`ailh-config` (L1) + future `ailh-dsl` (`src/dsl/`, L3) | DSL expands to existing public CLOS/registry APIs; capability modules never import DSL; direct CLOS APIs remain first-class |
| M38 / RFC-0011, RFC-0013, RFC-0014 | Evaluation/quality, workbench, testing/simulation | Future `ailh-evaluation` (`src/evaluation/`, L3), `ailh-devtools` (`src/devtools/`, L4), `ailh-testing` (`src/testing/`, L4); observability/session/telemetry public records | Evaluation stays outside exporter core; workbench uses public services/protocols only; testing is opt-in offline tooling not imported by production modules |
| M39 / RFC-0017, RFC-0018 | Identity/authorization/trust and governance/oversight | Existing `ailh-security` authorization pipeline + future `ailh-identity` (`src/identity/`, L2) and `ailh-governance` (`src/governance/`, L2); kernel/foundation/persistence/security/workflow protocols | Security never imports identity/governance; execution adapters never evaluate identity/trust/governance; authorization and governance are separate and governance only narrows/denies/requires approval |
| M40 / RFC-0010, RFC-0012 | Image lifecycle, deployment/operations/HA | Future `ailh-image` (`src/image/`, L3) and `ailh-operations` (`src/operations/`, L3); existing runtime/persistence/platform/execution/orchestration public protocols | Runtime/capability modules never import operations/image; persistence owns leases/fencing and optional relational adapters; single-node default with explicit multi-node/HA opt-in |

Already stabilized owners remain RFC-0009 `ailh-persistence`, RFC-0015
`ailh-workflow`/orchestration tasks, and RFC-0016 `ailh-skills`/tools/
integrations as listed in the map. Future task implementation must use the
R6-04 module template and add its package to the layer map and documentation
guards before adding code.

## Source layout and ASDF systems

Every production module is defined in its own `ailh-<module>.asd` file at the
repository root and owns one package (except `ailh-foundation`, the shared
seven-package contract bundle). The source tree under `src/` is therefore
organized one package per directory: `src/kernel/platform/` is the standalone
`ailh-platform` system, `src/llm/providers/` is the standalone
`ailh-llm-providers` system, and `src/agent/{protocol,codec,context,context-bridge,lifecycle}/`
are standalone `ailh-agent-protocol`, `ailh-agent-codec`, `ailh-context`,
`ailh-context-bridge`, and `ailh-agent-lifecycle` systems. `ailh.asd` defines
the product entry point (`ailh`) and loads the sibling system definitions;
`ailh-product` depends on
all 33 production module systems. Source files stay below 1000 lines and
package definitions below 600 lines; larger modules are split into same-package
companion files registered in the owning `.asd` system.

System and package names use lowercase kebab-case with the `ailh-` prefix,
keeping source layout, ASDF systems, and packages aligned. Direct `.asd`
`:depends-on` declarations are derived from package imports plus qualified
`package:` references and are checked exactly by
`t/architecture/system-boundary-tests.lisp`; ASDF `:components` traversal (not
filesystem scanning) decides package ownership, so removed module directories
cannot satisfy or pollute a system.

| System | Path | Responsibility |
| --- | --- | --- |
| `ailh-platform` | `src/kernel/platform/` | Standalone platform system (`ailh-platform.asd`, no ASDF dependencies): injectable platform protocol, native SBCL runtime adapter, fake runtime adapter, clocks/deadlines, locks/atomics/threads, scheduler, cancellation, XDG Base Directory resolution (`xdg.lisp`), and host helper facade |
| `ailh-kernel` | `src/kernel/` | Standalone minimal plugin kernel depending only on `ailh-platform`: lifecycle, effects/scopes, services, typed events, plugin-local config and minimal configuration protocol, transactions, introspection, loader |
| `ailh-boot` | `src/boot/` | Capability-free bootstrap host (`package`, `conditions`, `service-protection`, `core-catalog`, `plugin-tree`, `host`, `deprecation`, `diagnostics`, `profile`, `bootstrap`) depending only on `ailh-kernel`, `ailh-platform`, and `ailh-foundation`: safe profile/bundle/patch composition, built-in core plugin catalog/manifests/core bundles, protected service contracts/plugin trust validation, fail-fast boot diagnostics, compatibility deprecation diagnostics and migration policy (AP5-04), context/kernel/plugin-catalog creation, plugin-tree boot/shutdown, and host-mode launch |
| `ailh-foundation` | `src/foundation/` | Shared contract bundle depending on `ailh-kernel` and `ailh-platform`: Config (`config/`), definition registry (`definition-registry/`), event registry (`event-registry/`), JSON (`json/`), IR (`ir/`), transport and socket adapter (`transport/`), and telemetry (`telemetry/`) |
| `ailh-llm` | `src/llm/` | Provider-neutral model gateway, content blocks, streaming, routing, retries; standalone gateway system with no concrete-provider dependency |
| `ailh-llm-providers` | `src/llm/providers/` | Standalone concrete-adapter system (`ailh-llm-providers.asd`) depending on `ailh-llm`/foundation/kernel/platform: DeepSeek/OpenAI-compatible HTTP/SSE adapters, credential resolution, provider config/factory, capabilities, diagnostics |
| `ailh-security` | `src/security/` | Security principals/requests, policy decisions and audit levels, thread-safe policy manager, capability issuance/delegation/revocation/validation, unified authorization/approval/governance pipeline with correlated audit records, context injection, and policy definition descriptor adapter |
| `ailh-execution-core` | `src/execution/core/` | Execution backend protocol, profiles, usage ledger, isolation/quota plans, container/remote boundaries; consumes the `ailh-security` protocol |
| `ailh-execution-adapters` | `src/execution/adapters/` | Terminal (`terminal.lisp`), browser/computer-use (`adapters.lisp`), worktree (`worktree.lisp`), and run-code (`run-code.lisp`) adapters plus validated configuration, executable discovery, the `advanced-execution` facade, and execution-core port methods (`advanced-protocol.lisp`); separate ASDF system above `ailh-execution-core` and `ailh-tools` |
| `ailh-tools` | `src/tools/` | Tool contracts, permissions, approvals, sandbox policy/backends, guarded execution pipeline, local-process execution backend boundary; depends only on the execution protocol (`ailh-execution-core`), not adapter implementations; AP4-04 core plugins (`plugin.lisp`) publish `:tool-registry` and `:tool-executor` with root-scope `:TOOL` attachment and runtime bridges |
| `ailh-builtins` | `src/builtins/` | First-party built-in tool definitions/handlers (`filesystem`, `image`, `process`, `advanced`, `web`, `interaction`), advanced execution through the `ailh-execution-core` adapter port, web configuration/transport seam, catalog registration and permission defaults through public tool registry/executor APIs; AP4-04 core plugin (`plugin.lisp`) publishes `:builtin-tools` and contributes scoped definitions/handlers/permissions; standalone ASDF system with no control, runtime, or concrete-adapter dependency |
| `ailh-agent-protocol` | `src/agent/protocol/` | Standalone protocol system (`ailh-agent-protocol.asd`, depends only on kernel): run state/transitions, context hooks, event query, context log/event contracts, tool dispatch, lifecycle observations, and run entry |
| `ailh-agent` | `src/agent/` | Standalone agent runtime (`ailh-agent.asd`): event-sourced agent, hooks, controls, turn/step state machine, trace, protocol implementation, and AP4-05 `:core/agent-loop` plugin (`plugin.lisp`) publishing `:agent-loop`/context binding with `agent-loop`/`default-agent-loop` protocol objects and default `agent-runtime-run` delegation |
| `ailh-agent-codec` | `src/agent/codec/` | Standalone codec system (`ailh-agent-codec.asd`, depends on `ailh-agent` and shared contracts): owner-domain shared payload codecs and descriptor-backed session event/log codecs registered with `ailh-event-registry` |
| `ailh-context` | `src/agent/context/` | Standalone pure context system (`ailh-context.asd`, depends on protocol/content/foundation/kernel/LLM/platform): prompt sections/registry, instructions, token meter/budgets, compaction, overflow, artifact-to-event bridge, and AP4-03 core plugins (`plugin.lisp`) for prompt registry, workspace instructions, context budgets, compaction/spill policies, and artifacts |
| `ailh-context-bridge` | `src/agent/context-bridge/` | Standalone agent bridge system (`ailh-context-bridge.asd`, depends on agent/protocol/content/context/kernel/LLM): concrete session-log/event protocol specializations, `context-governor`, and the AP4-03 `:core/context` controller plugin (`plugin.lisp`) |
| `ailh-persistence` | `src/persistence/` | Protocol-independent persistence layer: persistent entities/state repositories, event stores, checkpoints, definition snapshots, outbox/inbox, idempotency, reconciliation, runtime leases, split recovery state/scanners/handlers, session adapter protocol, and domain-owned codec/snapshot registry |
| `ailh-session` | `src/session/` | Session snapshots, stores, durable handles/backends, migrations, projections, replay, attachments (`attachments/`), session-side persistence protocol adapter (`persistence-bridge.lisp`), session snapshot codec registration, AP6-01 recorded plugin-composition metadata validation/migration/compatibility reports, and public session error boundary over registered event codecs |
| `ailh-agent-lifecycle` | `src/agent/lifecycle/` | Agent definition/instance/run lifecycle, registry, middleware, scheduler, manager, checkpoint and recovery; AP4-05 plugins (`plugin.lisp`) publish `:core/agent-registry` (`:agent-registry`) and `:core/agent-manager` (`:agent-manager`, context `:ailh-runtime/agent-manager`, runtime bridge) with injected registry/loop/model-gateway and optional persistence; AP4-07 gives instances owned child scopes/contexts (`ensure-agent-instance-scope`, `dispose-agent-instance`) |
| `ailh-orchestration` | `src/orchestration/` | Protocol/result/blackboard contracts, durable task graphs, scheduling, handoffs, supervisors, role groups, coordination strategies, retained subagents, and AP4-06 `plugin.lisp` scheduler/subagent-manager core plugins (workflow, skills, and product wiring extracted; modules split by responsibility in R4-05) |
| `ailh-integrations` | `src/integrations/` | MCP stdio/HTTP clients (state, server-request handlers, transport, requests split) and manager, LSP client/manager, and guarded integration tools; AP4-04 plugins (`plugin.lisp`) publish `:mcp-manager` (root-scoped MCP tools/instructions) and `:lsp-manager` with failed-server isolation and manager-close cleanup |
| `ailh-observability` | `src/observability/` | Standalone observability system (`package`, `conditions`, `support`, `otlp`, `telemetry`, `telemetry-bridge`, `provenance`, `cost`): session-event telemetry bridge, OTLP/HTTP JSON logs/traces/metrics, provenance and cost records with injected hooks, and documented future evaluation/quality seams |
| `ailh-product-adapter` | `src/product-adapter/` | Standalone application-layer orchestration product adapter (`package`, `support`, `runtime`, planning/job-task/subagent/workflow tool wrappers, `tools`, `projection`, AP4-06 `plugin` orchestration runtime/tool plugin); moved out of orchestration in R4-02 and extracted into its own ASDF system in R5-02 for the runtime dependency edge |
| `ailh-runtime` | `src/runtime/` | Standalone runtime host assembly coordinator (`package`, `conditions`, `config-normalize`, `time-context`, `config`, `capabilities`, `runtime`, `agent-preset`, `agent-scope`, `runtime-report`): Profile v2 runtime config/schema, current date/time prompt context, compatibility capability bridge, kernel service-registry resolution (`:service-registry`), system assembly, built-in/MCP/LSP tool and context wiring, default agent factory, per-agent presets and owned child scope/context overlays, agent tracking/disposal, effective config, and reports |
| `ailh-management` | `src/management/` | Standalone management plane (`package`, `conditions`, `profile`, `plugins`, `health`): layered safe profile composition, `default-profile-path`/`default-profile-paths` under XDG config or legacy `$HOME/.ailisp-harness/`, bundle/health reporting, local plugin store install/remove/why/doctor/reload/upgrade (default XDG data directory `$XDG_DATA_HOME/ailisp-harness/plugins/` or legacy `$HOME/.ailisp-harness/plugins/`), runtime reload orchestration, and health error conditions |
| `ailh-control` | `src/control/` | Standalone control system (`package`, `conditions`, `protocol`, `errors`, `plane`, `inspect`, `human-command`, `host`, `host-*` domain modules, `event-handlers`, `transport`, `client`): control-plane registry, versioned control protocol/host with explicit query/command method sets, sessions/agents/runs/approvals/questions/orchestration host services, separate human-command host dispatch, event handlers, stdio/socket transports, client, inspection data/renderers, AP5-03 environment-provider hooks exposing plugin tree/service providers/waiting reasons/effective config/health through public inspect/diagnostics, and AP6-01 plugin-composition inspect/diagnostics/session metadata recording plus composition validation/migration; consumes orchestration through `ailh-product-adapter`; no services/protocols modules |
| `ailh-application` | `src/application/` | Standalone application implementation adapters (`package`, `conditions`, `providers`, `sessions`, `attachments`, `orchestration`, `recovery`): concrete capability/provider wiring for profile providers, session backend factories and metrics/OTLP export, multimodal attachment ingestion, orchestration helpers, and recovery; raises internal adapter errors translated at the `ailh-services` boundary |
| `ailh-services` | `src/services/` | Standalone host-facing application facade (`package`, `conditions`, `host-composition`, `profile`, `application-profile`, `application`, `application-control`, `application-diagnostics`, `application-management`, `application-orchestration`, `application-recovery`, `human-commands`, `control-client`, `console`): service-owned conditions and UI error classification, safe headless profile loading and `service-read-profile-file`, CLI attachment policy, `application-service` and component services over control/runtime/management and `ailh-application`, auth-token/protocol-version helpers, human-command and control-client/query-command facades, `service-format-health-report`/`service-format-plugin-report`, console helpers, export/reload/report/plugin facades; no lower-layer re-exports or concrete capability/provider imports |
| `ailh-protocols` | `src/protocols/` | Standalone protocol adapter system (`package`, `conditions`, `wire`, `events`, `json-rpc`, `adapter`, `sdk`, `acp`): JSON/control wire conversion and NDJSON event envelopes, JSON-RPC 2.0 codec/client, control adapter and public default control client call, SDK JSON-RPC stdio server, and ACP stdio server over the public `ailh-services` facade; AP5-03 entrypoints accept `:bootstrap-host` and install/clear the default bootstrap-host bridge for Emacs/SLY |
| `ailh-cli` | `src/cli/` | Headless CLI, TUI/REPL, streaming renderers, reports, human commands, handlers, and transports; launches run/chat/serve modes through the bootstrap host, exposes `inspect` targets and effective plugin-tree `--dump-config`, and depends only on `ailh-services` and `ailh-protocols` |
| `ailh-product` | all production module systems | Complete product umbrella depending exactly on all 33 production module systems above |
| `ailh-tests` | `t/` | Module-organized FiveAM tests, shared test support, protocol and orchestration/workflow/skills conformance suites, property/portability/stress suites, and deterministic fixtures; depends on `ailh-product`, `ailh-plugin-hello`, and FiveAM |
| `ailh-plugin-hello` | `examples/plugins/hello/` | Loadable reference plugin (`package`, `hello`) |
| `emacs/ailisp-harness.el` | `emacs/` | Protocol-backed Emacs inspection, snapshot/events/approval buffers (not an ASDF system) |
| `scripts/ailisp-harness` | `scripts/` | Executable shell/ASDF wrapper for `ailh-cli:cli-main` |
| `scripts/*` | `scripts/` | Benchmark, coverage gate, reproducible archive/executable builders, release smoke checks, and `check.sh` orchestration |


Load order inside `ailh-kernel` is serial:

1. `package.lisp` — exports the public kernel API.
2. `version.lisp` — runtime version/commit metadata and runtime info.
3. `protocol.lisp` — generic functions for plugins, observers, and config.
4. `conditions.lisp` — condition hierarchy (including M14 conditions).
5. `error-policy.lisp` — best-effort cleanup/value macros with explicit restarts.
6. `context.lisp` — `context` and accessor functions.
7. `diagnostics.lisp` — context-injected diagnostics sinks.
8. `effects.lisp` — `effect` reversible disposers.
9. `scopes.lisp` — `scope` contributions, lifetimes, plugin bindings.
10. `events.lisp` — `lifecycle-event` and `recording-observer`.
11. `config.lisp` — plugin configuration specs and validation.
12. `config-protocol.lisp` — minimal kernel configuration protocol
    (`kernel-configuration-p`, `kernel-configuration-dump`); kernel consumes
    opaque configuration views resolved by `ailh-config` elsewhere.
13. `services.lisp` — `service-registry` definitions and resolution.
14. `typed-events.lisp` — typed event registry, context, and dispatch modes.
15. `versions.lisp` — version parsing, comparison, and requirement validation.
16. `plugin.lisp` — `plugin` base class and initialization validation.
17. `kernel.lisp` — `kernel`, root scope, services, events, config,
    registry, dependency resolution, lifecycle, and transactions.
18. `protected-services.lisp` — protected service contract registration and
    fail-closed provision enforcement.
19. `kernel-events.lisp` — kernel typed-event registration/dispatch helpers.
20. `dynamic.lisp` — transactional single-plugin start/stop, unload, replace.
21. `introspection.lisp` — plugin info, kernel snapshots, describe functions.
22. `loader.lisp` — descriptors, catalog, discovery, and ASDF loading.

Load order inside `ailh-platform` is serial:

1. `package.lisp` — exports platform conditions, clock/deadline/lock/atomic/
   cancellation/thread/scheduler/process APIs, runtime adapter protocol, XDG
   Base Directory APIs, and host helper facade APIs.
2. `conditions.lisp` — `platform-error`, timeout, cancellation, unavailable, and
   invalid-argument conditions.
3. `runtime-adapter.lisp` — `runtime-adapter` protocol, dynamic
   `*runtime-adapter*`, `with-runtime-adapter`, and host helper facade functions
   (UTF-8 conversion, finite-number checks, environment/command-line/path
   helpers, process and file-descriptor helpers, interrupt handlers, and image
   save).
4. `xdg.lisp` — XDG Base Directory resolution over the injected runtime
   environment (`xdg-config-home`, `xdg-data-home`, `xdg-state-home`,
   `xdg-cache-home`, `xdg-runtime-directory`, and application-directory
   helpers); non-empty absolute `XDG_*` values override standard `$HOME`
   fallbacks (ADR-0144).
5. `native-runtime.lisp` — native SBCL adapter; the only platform source file
   allowed to reference `sb-ext`, `sb-sys`, `sb-posix`, `sb-thread`, and
   `sb-unix`. Implements timeouts, mutexes/threads, process launch/control,
   POSIX signaling, file sync/directory/metadata, stream descriptors, interrupt
   handlers, and image saving.
6. `fake-runtime.lisp` — recording mock runtime adapter with per-operation
   overrides for deterministic tests.
7. `protocol.lisp` — `platform`, `clock`, primitive classes, and generic
   operation protocol.
8. `clock.lisp` — `deadline`, deadline calculations, and convenience clock/
   sleep/timeout entry points.
9. `native.lisp` — native platform implementation delegating host operations to
   the current runtime adapter: clock, timeout, mutex/atomic, worker thread,
   process kill/alive, and file sync/directory/metadata operations.
10. `fake.lisp` — deterministic fake clock/platform, recorded sleepers,
    synchronous fake workers, fake locks/atomics/file delegate operations.
11. `scheduler.lisp` — `scheduler-task`, native worker scheduler, and manual
    FIFO scheduler fixture with wait/stop semantics.
12. `cancellation.lisp` — thread-safe `cancellation-token` backed by platform
    atomic/lock primitives.
13. `platform.lisp` — default native platform binding, dynamic
    `*current-platform*`, `with-platform`, lock/atomic/scheduler/thread
    convenience wrappers.

Load order inside `ailh-event-registry` is serial:

1. `package.lisp` — exports event-envelope/descriptor/handler classes,
   conditions, registry, codec, upcasting, and dispatch APIs.
2. `conditions.lisp` — registry, unknown-type, invalid-version, duplicate
   registration, version-conflict, and invalid-envelope conditions.
3. `envelope.lisp` — domain-neutral `event-envelope` value object,
   validation, metadata checks, and constructor.
4. `registry.lisp` — `event-descriptor`, `event-handler`, `event-registry`,
   descriptor/upcaster/handler registration, versioned encode/decode with
   upcasting, envelope codecs, priority/fallback dispatch, and deterministic
   introspection.

Load order inside `ailh-definition-registry` (`src/foundation/definition-registry/`) is serial:

1. `package.lisp` — exports conditions, status/version helpers, descriptor API,
   `definition-descriptor-of`, and registry APIs.
2. `conditions.lisp` — definition descriptor, unknown/duplicate definition, and
   invalid lifecycle transition conditions.
3. `descriptor.lisp` — status/version validation, lifecycle transition table,
   `definition-descriptor`, canonical data/content hashing, descriptor data
   round-trip, and the domain adaptation generic.
4. `registry.lisp` — thread-safe versioned registry keyed by `(kind id version)`,
   idempotent/duplicate handling, latest-version lookup, filtering, removal,
   lifecycle status updates, and portable dumps.

Load order inside `ailh-config` is serial:

1. `package.lisp` — exports schema registry classes/accessors, conditions,
   validation/normalization/layer APIs, safe reader helpers, and dump helpers.
2. `conditions.lisp` — `config-error`, invalid domain/field/configuration
   conditions with domain/key/layer/source attribution.
3. `schema.lisp` — `config-field`, `config-domain`, `config-schema-registry`,
   registration/inheritance, bounds/type/enum/normalizer/validator/secret/
   merge-policy metadata, type acceptance, and schema/field dumps.
4. `schema-normalizers.lisp` — built-in value normalizers (keyword, HTTP URL,
   environment variable name, domain list, path/path-list, safe relative
   directory).
5. `schema-validation.lisp` — validation error context, field type/numeric
   validation, normalizer/validator application, plist normalization/validation,
   key validation, and effective values.
6. `layers.lisp` — generic normalization helpers (`config-plist-key-p`,
   `config-proper-list-p`, `config-proper-plist-p`, `config-normalize-boolean`,
   `config-resolve-pathname`), bounded safe S-expression reader and safe value
   predicate, `config-layer`, `config-merge-values`, and
   `resolve-config-layers` with layer/key/source error attribution.
7. `domains.lisp` — default schema registry assembly (`register-default-config-domain`,
   cached `default-config-schema-registry`); domain modules declare their own
   schema metadata, defaults, normalizers, and validators at load time.

Load order inside `ailh-json` is serial:

1. `package.lisp` — exports shared JSON values, conditions, codec, conversion,
   and schema-validation APIs.
2. `conditions.lisp` — JSON parse and schema-validation conditions.
3. `codec.lisp` — JSON object/array model, parser, encoder, and accessors.
4. `conversion.lisp` — key/value conversion helpers and bounded JSON Schema
   subset validation/cl-value normalization.

Load order inside `ailh-transport` is serial:

1. `package.lisp` — exports shared transport conditions, JSON-RPC codec,
   process/framing helpers, TCP socket adapter protocol, and HTTP transport APIs.
2. `conditions.lisp` — `transport-error` hierarchy, JSON-RPC conditions, and
   HTTP transport/configuration conditions.
3. `socket-adapter.lisp` — `socket-adapter` protocol, `tcp-listener`/
   `tcp-connection` wrappers, dynamic `*socket-adapter*`,
   `with-socket-adapter`, and loopback TCP listener/connection facade.
4. `native-socket.lisp` — native SBCL adapter; the only source file allowed to
   reference `sb-bsd-sockets`. Provides loopback bind/listen/accept/connect,
   socket streams, readiness polling via the platform adapter, and socket close.
5. `fake-socket.lisp` — recording mock socket adapter and fake TCP endpoints
   with injected in-memory streams and per-operation overrides.
6. `json-rpc.lisp` — wire data conversion, JSON-RPC 2.0 message codec, line
   framing helpers, and minimal client.
7. `process.lisp` — `transport-process`, absolute-program launch,
   cancellation/timeout-aware bounded line and Content-Length framing, and
   process-tree termination.
8. `http.lisp` — `http-request`/`http-response`/`http-transport`,
   validation, curl config escaping, buffered and streaming curl transport with
   timeout/cancellation cleanup.

Load order inside `ailh-ir` is serial:

1. `package.lisp` — exports the shared IR API.
2. `conditions.lisp` — base tool-error, invalid-tool-call/parameter/definition conditions.
3. `tool-schema.lisp` — `tool-call`, `tool-parameter`, `tool-definition`,
   and validating constructors.

Load order inside `ailh-security` (`src/security/`) is serial:

1. `package.lisp` — exports security conditions, principal/request, policy
   decisions, policy manager, capability lifecycle, approval/governance hooks,
   unified decision pipeline, audit records, and context injection APIs.
2. `conditions.lisp` — `security-error`, policy/approval/pipeline validation
   conditions, and capability validation/delegation condition hierarchy.
3. `model.lisp` — principal and request validation, policy decisions and audit
   levels, ordered policy manager/evaluation/explanation, context injection, and
   `security-policy` definition descriptor adaptation.
4. `capability.lisp` — capability model, issuance, delegation, revocation,
   validation, effective-capability queries, and revocation listeners.
5. `approval.lisp` — domain-neutral `security-approval-request`,
   `security-approval-hook`/`request-security-approval`, function approval
   hooks, governance hook protocol/identifiers, and hook normalization.
6. `pipeline.lisp` — `security-audit-record`, `security-decision-result`,
   `security-decision-pipeline`, `make-security-decision-pipeline`, and the
   single `authorize-security-request` entry combining capability validation,
   authorization, governance hooks, approval resolution, constraints, and
   correlated audit records.

Load order inside `ailh-tools` is serial:

1. `package.lisp` — imports the shared IR API and exports the tools API.
2. `protocol.lisp` — `execute-tool-call` and `request-tool-approval` generics.
3. `conditions.lisp` — execution/registry/permission/sandbox conditions.
4. `definition.lisp` — `validate-tool-arguments`, output validation/projection.
5. `registry.lisp` — `tool-registry`.
6. `permissions.lisp` — `tool-permission`, validation, canonicalization.
7. `approval.lisp` — `approval-request`, `approval-hook`, approvers.
8. `execution-context.lisp` — `tool-execution-context`, sandbox/cancellation/
   timeout fields, `tool-cancellation-requested-p`.
9. `sandbox.lisp` — `sandbox-policy`, authorization, backend protocol and
   best-effort OS backends.
10. `executor.lisp` — `tool-executor`, pipeline configuration/accessors,
    permission/approval registries, metrics, enforced `execute-tool-call`.
11. `pipeline.lisp` — centralized guarded execution pipeline.
12. `boundaries.lisp` — filesystem and process boundary helpers with sandbox,
    cancellation, timeout, and process-tree cleanup.
13. `plugin.lisp` — AP4-04 `:core/tool-registry` and `:core/tool-executor`
    plugins (root-scope `:TOOL` registry attachment, guarded executor config,
    context bindings, runtime bridges, health, and cleanup).

Load order inside `ailh-execution-adapters` (`src/execution/adapters/`) is serial:

1. `package.lisp` — imports core/tool/security protocols and exports advanced
   execution conditions, configuration, adapters, managers, run-code adapter,
   and facade APIs.
2. `conditions.lisp` — execution/terminal/run-code/browser/worktree conditions.
3. `telemetry.lisp` — shared telemetry attribute/record helpers.
4. `config.lisp` — executable discovery and validated `terminal-config`,
   `run-code-config`, and `worktree-config`.
5. `adapters.lisp` — `browser-adapter` and `computer-use-adapter` protocols,
   fail-closed disabled defaults, and function-backed adapters.
6. `run-code.lisp` — `run-code-adapter`, `make-run-code-adapter`, and
   `run-code-adapter-execute` for language selection, bounded source handling,
   transient scripts, sandboxed execution, telemetry, and result formatting.
7. `terminal.lisp` — `terminal-manager` persistent PTY/pipe sessions.
8. `worktree.lisp` — `worktree-manager` and per-agent active workspace state.
9. `execution.lisp` — `advanced-execution` facade and shared execution service
   backend registration for terminal/browser/computer/worktree/local-process.
10. `advanced-protocol.lisp` — methods implementing the `ailh-execution-core`
    advanced execution adapter protocol over the facade and managers.

`ailh-execution-adapters` is a separate ASDF system depending on
`ailh-execution-core`, `ailh-tools`, security, config/telemetry, kernel/foundation,
and platform. `ailh-tools` does not depend on it (tools depends only on the
execution core protocol); control/runtime consume the adapter facade.

Load order inside `ailh-llm` is serial:

1. `package.lisp` — exports the public LLM API.
2. `protocol.lisp` — provider, stream, cancellation, v2 adapter, and
   retryability generics.
3. `conditions.lisp` — LLM/provider/cancellation condition hierarchy.
4. `blocks.lisp` — text/reasoning/image/file/tool-call content blocks.
5. `model.lisp` — messages/content blocks, token usage, requests, responses,
   base stream events, request freezing/digests.
6. `stream-events.lisp` — block start/end, reasoning/tool-call deltas, usage
   events, finish validation, event kinds.
7. `errors.lisp` — structured failure codes, status mapping, retryability.
8. `provider.lisp` — `llm-provider` base class and `provider-registry`.
9. `stream.lisp` — block assembler, assistant-stream accumulator,
   legacy-to-v2 adapter, cancellable stream, collectors, default
   `provider-stream-v2`.
10. `retry.lisp` — retry policy, timeout helper, and `call-with-retry`.
11. `gateway-cost.lisp` — model pricing and token/cost accounting helpers.
12. `gateway-context.lisp` — model gateway class, request context, and installation helpers.
13. `gateway-middleware.lisp` — model middleware chain and `process-model-request`.
14. `client-support.lisp` — low-level provider invocation, timeout, and stream guard helpers.
15. `gateway.lisp` — model gateway request lifecycle, routing/fallback, capability validation, retries, accounting, and telemetry internals.
16. `gateway-stream.lisp` — `gateway-llm-stream` wrapper, stream event observation, cancellation, and finish handling.
17. `gateway-api.lisp` — public gateway completion/stream/resolve/health/close API and routing-provider methods.
18. `fake.lisp` — deterministic `fake-provider` and fault-injecting
    `fake-stream`.
19. `client.lisp` — single-attempt helpers (`complete-once-with-context`,
    `stream-once-with-context`, `stream-v2-once-with-context`) and legacy retry
    helpers (`complete-with-context`, `stream-with-context`).
20. `recorded.lisp` — `recording-provider`, `replay-provider`, and stream
    wrappers for deterministic recorded replay including partial stream faults
    and structured provider metadata.

Load order inside `ailh-agent-protocol` (`src/agent/protocol/`) is serial:

1. `package.lisp` — exports protocol conditions, run state/transition API,
   context hook generic functions, event query, context log/event protocol,
   tool dispatch, lifecycle observation, and run entry.
2. `conditions.lisp` — `agent-runtime-error` and
   `invalid-agent-runtime-transition`.
3. `state.lisp` — `agent-run-state`, phase/transition table, validation, and
   `agent-runtime-transition-state`.
4. `context.lisp` — `context-controller` and the `agent-context-*` hook generic
   functions with default pass-through/empty behavior.
5. `events.lisp` — runtime event type/sequence accessors, query generic,
   deterministic event filtering, and latest-event helper.
6. `event-log.lisp` — `agent-runtime-log`, log generics, context event payload
   accessors, and compaction/instruction/artifact event factory generics.
7. `tools.lisp` — tool definition lookup, catalog listing, and guarded dispatch
   generic functions.
8. `lifecycle.lisp` — lifecycle observation and runtime run entry generics.

`ailh-agent` depends on the standalone `ailh-agent-protocol` system (which
loads first as a separate ASDF component). Its own serial load order is:

1. `package.lisp` — imports protocol and platform symbols and exports the
   public agent API.
2. `conditions.lisp` — agent/event/log condition hierarchy.
3. `event.lisp` — `session-event` classes, validation, constructors.
4. `event-governance.lisp` — context-governance events (`compaction-event`, `artifact-event`, `instruction-event`, `extension-event`).
5. `log.lisp` — `session-log`, append/freeze/validation, registered
   model-message projection handlers and runner, recovery, and conversation
   projection.
6. `conversation.lisp` — `conversation` (standalone or event-backed).
7. `trace.lisp` — steps, event-to-trace projection, `agent-trace-log`, log replay.
8. `controls.lisp` — platform cancellation-token imports and inbox queues
   over platform locks.
9. `hooks.lisp` — `agent-hook-set` and callback validation.
10. `agent.lisp` — `agent`, `make-agent`, control helpers, `agent-run-result`.
11. `state.lisp` — concrete `make-agent-run-state` validation and
    `%transition-run-state` adapter over protocol transitions.
12. `loop-steps.lisp` — state/event helpers, retry/permission/tool-outcome
    handling, model/stream request steps, protocol context hooks/tool dispatch,
    and parallel batches.
13. `loop.lisp` — steer/followup draining, turn orchestration, and `run-agent`.
14. `runtime-protocol.lisp` — agent implementations of runtime event query,
    tool definition/dispatch, lifecycle observations, and `agent-runtime-run`.
15. `plugin.lisp` — AP4-05 agent loop protocol objects, default loop, and
    `:core/agent-loop` core plugin publishing `:agent-loop` with context
    binding, config validation, health, diagnostics, and cleanup.

Load order inside `ailh-agent-codec` (`src/agent/codec/`) is serial:

1. `package.lisp` — imports agent event classes, LLM/tool payload types, and
   event registry APIs; exports codec errors, shared payload codecs, and
   descriptor-backed session event/log forms.
2. `conditions.lisp` — `event-codec-error`.
3. `payload.lisp` — shared message/content-block/tool/completion/stream/condition
   encoders and decoders used by session snapshots and event codecs.
4. `event-codecs.lisp` — 23 session event encoders/decoders,
   `register-session-event-codecs`, version/upcaster-aware forms, and session-log
   codecs; registers built-in descriptors in `ailh-event-registry` at load.

Load order inside `ailh-session` is serial:

1. `package.lisp` — exports the public session API.
2. `conditions.lisp` — session/store/handle/migration/query/condition conditions.
3. `model.lisp` — `session`, id/metadata validation, accessors.
4. `composition.lisp` — AP6-01 plugin-composition schema, validation, migration, compatibility reports, and metadata helpers.
5. `checksum.lisp` — canonical S-expression printing and checksum helpers.
6. `serialization.lisp` — legacy snapshot S-expression encoding/decoding over
   shared `ailh-agent-codec` payload codecs.
7. `store-util.lisp` — shared canonical store-directory validation, I/O error
   wrapping, and safe session S-expression file reading.
8. `event-serialization.lisp` — public session error boundary over
   `ailh-agent-codec` event/log forms, preserving `invalid-session-data`
   semantics and the existing wire format.
9. `replay.lisp` — agent snapshots, replay, summaries, descriptions.
10. `migration.lisp` — storage format versions, `session-generation`, migration.
11. `persistence.lisp` — backend seam, `session-handle`, fork/import helpers.
12. `memory-backend.lisp` — in-memory durable backend.
13. `file-backend.lisp` — journal/generation file backend, torn-tail recovery.
14. `persistence-codecs.lisp` — session snapshot codec registration
    (`register-session-persistence-codecs`) in `ailh-persistence`.
15. `persistence-bridge.lisp` — shared persistence adapter contract
    specializations for session event backends.
16. `projections.lisp` — registered projection handlers/runners for tool usage,
    token usage, and compaction state.
17. `query.lisp` — event search and backend metadata/id queries.
18. `export.lisp` — session export/import and markdown/structured data helpers.
19. `fixture.lisp` — deterministic session fixtures and replay provider helpers.

Load order inside `ailh-persistence` is serial:

1. `package.lisp` — exports the persistence protocol, codec registry, and adapter generics.
2. `conditions.lisp` — persistence condition hierarchy, including codec conditions.
3. `protocol.lisp` — `persistence-session-*` adapter generics for domain-owned
   session/log bridges.
4. `util.lisp` — portable file/S-expression and digest helpers.
5. `codecs.lisp` — domain-neutral `persistence-codec-registry`, event/snapshot
   codec registration, lookup, and encode/decode helpers.
6. `model.lisp` — entities, state repositories, runtime leases.
7. `event-store.lisp` — persistent events with registered payload codecs, event
   stores, and session adapter facade.
8. `snapshot.lisp` — checkpoints and definition snapshots with registered
   snapshot content codecs.
9. `delivery.lisp` — transactional outbox/inbox.
10. `idempotency.lisp` — idempotency records and wrappers.
11. `reconciliation.lisp` — external side-effect reconciliation.
12. `service.lisp` — persistence service, transactions, and state transition commits.
13. `recovery.lisp` — recovery policy, candidate/result models, manager state, lease initialization, runtime epoch/attempt accessors, and recovery status.
14. `recovery-scan.lisp` — session/event-store/state-repository candidate scanners, unfinished-status classification, candidate validation, checkpoint selection, and agent-run restoration.
15. `recovery-handlers.lisp` — candidate recovery application, per-kind `recover-agent-run`/`recover-task`/`recover-workflow`/`recover-approval` handlers, external-execution reconciliation, and startup recovery-cycle report.

Load order inside `ailh-content` is serial:

1. `package.lisp` — exports the shared content API and imports only config,
   kernel, LLM content-block, and platform symbols.
2. `conditions.lisp` — shared content/artifact/attachment/corruption condition
   hierarchy (`content-error`, `artifact-corrupt`, `attachment-corrupt`).
3. `contracts.lisp` — explicit content identity, locator, media-type, and
   digest contracts plus artifact/attachment locator constructors and parsers.
4. `base64.lisp` — bounded base64 encoding/decoding and FNV-1a octet digest.
5. `media.lisp` — filename media types and PNG/JPEG/GIF/WebP sniffing.
6. `content-store.lisp` — `artifact` validation/reference/plist forms,
   memory/file content stores with missing/corrupt detection, and spill policy.
7. `attachment-store.lisp` — immutable attachment model, bounded memory/file
   attachment store with fail-closed corrupt-load detection, and content-block
   adapters.

Load order inside pure `ailh-context` is serial:

1. `package.lisp` — exports the pure context API and imports shared IR, LLM,
   `ailh-content`, and `ailh-agent-protocol` symbols.
2. `conditions.lisp` — context governance condition hierarchy.
3. `util.lisp` — canonical digests and UTF-8 length/truncation helpers.
4. `prompt.lisp` — `prompt-section`, registry, notices, `prompt-snapshot`.
5. `instructions.lisp` — workspace instruction chain loading, refresh, and
   protocol-backed instruction event sync.
6. `token-meter.lisp` — `context-budget`, budgets registry, `token-meter`.
7. `artifacts.lisp` — protocol-backed `artifact-to-event` bridge; artifact and
   content-store implementations live in `ailh-content`.
8. `overflow.lisp` — context-overflow classification predicates.
9. `compaction.lisp` — compaction policy/result, summaries, region/prune ops
   over protocol log/event operations.
10. `plugin.lisp` — AP4-03 core plugins (`:core/prompt-registry`,
    `:core/workspace-instructions`, `:core/context-budgets`,
    `:core/context-compaction`, `:core/context-artifacts`) and
    `context-artifact-service`.

Load order inside `ailh-context-bridge` is serial:

1. `package.lisp` — exports the agent-side `context-governor` and `:core/context`
   plugin APIs.
2. `events.lisp` — `session-log` and concrete event specializations of the
   protocol log/event generics.
3. `governor.lisp` — `context-governor` implementing the context controller
   hooks for the concrete agent runtime.
4. `plugin.lisp` — AP4-03 `:core/context` plugin publishing
   `:context-controller` over the budget, compaction/spill, and content
   services.

Load order inside `ailh-orchestration` is serial:

1. `package.lisp` — exports the approved 482-symbol orchestration facade.
2. `conditions.lisp` — task/planning/subagent/runtime condition hierarchy.
3. `util.lisp` — list/metadata/file validation, safe-data/digest helpers, and
   durable extension-event append/projection helpers for logs and handles.
4. `budget.lisp` — hierarchical resource budgets, deadlines, charging/checking,
   and snapshots.
5. `agent-registry.lisp` — versioned immutable agent descriptors and
   capability/task discovery.
6. `message.lisp` — typed orchestration messages and publish/subscribe router.
7. `task.lisp`, `task-result.lisp`, `task-record.lisp`, `task-projection.lisp`,
   `task-store.lisp`, `task-store-actions.lisp` — task lifecycle statuses and
   classes, task result/record codecs, projection helpers, task DAG store, CAS
   updates, and lifecycle convenience actions.
8. `planning.lisp` — todo events, soft plan mode, same-session goals,
   background job host/schedules.
9. `scheduler.lisp` — FIFO/priority ready-task waves, bounded concurrency,
   and task-graph execution.
10. `handoff.lisp` — delegation contexts, handoff state machine, routing, and
    durable projection.
11. `supervisor.lisp` — delegated children, depth/budget limits, durable state,
    cancellation propagation, and restore.
12. `persistence-codecs.lisp` — orchestration agent-descriptor snapshot codec
    and durable event payload codecs.
13. `agent-result.lisp`, `result-conflicts.lisp`, `result-aggregation.lisp` —
    result records, validation, conflict resolution, and aggregation policies.
14. `shared-artifact.lisp`, `blackboard.lisp`, `blackboard-projection.lisp` —
    versioned shared artifacts/context, operations, and durable projections.
15. `selection.lisp`, `budget-feedback.lisp` — security-aware agent selection,
    execution budget feedback, and usage helpers.
16. `coordination-run.lisp` — durable coordination-run events/projections.
17. `coordinator.lisp`, `coordinator-selection.lisp`,
    `coordinator-dispatch.lisp` — coordinator model/constructor/task submission
    and usage sync, descriptor selection/security/budget authorization, and
    task dispatch/execution/cancellation/reporting.
18. `coordination-strategy.lisp`, `coordination-strategy-selection.lisp`,
    `coordination-strategy-dispatch.lisp` — unified strategy generic phases,
    factories, member/task/selection helpers, and dispatch/lifecycle methods.
19. `coordination-strategies.lisp`, `coordination-strategies-review.lisp`,
    `coordination-strategies-blackboard.lisp`,
    `coordination-strategies-dynamic.lisp` — built-in strategies and
    `run-coordination-strategy`.
20. `group-member.lisp`, `group.lisp`, `group-registry.lisp`,
    `group-projection.lisp` — agent-group member model, lifecycle/membership,
    coordination, registry, durable events, and projection/restore.
21. `subagent.lisp` — `subagent`, isolated contexts, budgeted executor,
    synchronous results, `run-subagent`, `run-subagent-tasks`.
22. `subagent-provider.lisp`, `subagent-runtime.lisp`,
    `subagent-local-provider.lisp`, `subagent-handles.lisp` — provider registry,
    local spawn/fork providers, async managed-subagent handles, manager limits,
    durable sessions, messaging/interrupt/wait/cancel.
23. `plugin.lisp` — AP4-06 `:core/orchestration-scheduler` and
    `:core/subagent-manager` plugins publishing scheduler and managed-subagent
    services with config specs, context bindings, health, and cleanup.

Load order inside `ailh-skills` is serial:

1. `package.lisp` — exports the approved 58-symbol skills facade.
2. `conditions.lisp` — skill model/registry/selection/catalog conditions
   (derived from `harness-error`).
3. `support.lisp` — skill-local validation, UTF-8 reading, and durable
   instruction-event append/log helpers.
4. `skill.lisp` — `skill`, registry/scoping, deterministic selection, prompt
   rendering, safe `skill.sexp` loading, context helpers, and definition
   descriptor adapter.
5. `skill-catalog.lisp` — layered discovery, provenance, revisioned catalog
   rendering, durable superseding injection, visibility invalidation, and lazy
   `:skill` tool/executor binding.
6. `plugin.lisp` — AP3-02/AP4-06 `:core/skills` plugin publishing
   `:skill-registry` and installing the `:ailh-skills/catalog` context binding
   with scope-owned cleanup, health, and diagnostics.

Load order inside `ailh-workflow` is serial:

1. `package.lisp` — exports the approved 106-symbol workflow facade.
2. `conditions.lisp` — workflow definition/version/approval/cancellation
   conditions (subclasses of `orchestration-error`) and the local event-target
   condition.
3. `support.lisp` — workflow-local list/metadata validation, safe-data/digest
   helpers, and durable extension-event append/projection helpers.
4. `workflow-definition.lisp` — `workflow-step`/`workflow` definitions,
   registry, prompt templates, result/run classes, sequential projection, and
   the workflow definition descriptor adapter.
5. `workflow-run.lisp` — centralized security approval bridge,
   cancellation, sequential step execution, structured outputs, durable
   run/step events, and `resume-workflow`.
6. `workflow-version-definition.lisp` — immutable `workflow-activity` DAGs,
   `workflow-version` hashes/registry/pinning, and descriptor adapter.
7. `persistence-codecs.lisp` — historical `"orchestration-workflow-version"`
   snapshot codec (owner `:workflow`) and `:workflow`/`:workflow-version` event
   payload codecs.
8. `workflow-version-events.lisp` — durable versioned-workflow events,
   projection, approvals, and signals.
9. `workflow-version-activity.lisp` — activity attempt execution, retries,
   timeouts, handlers/agents/waits, budget charging, and output parsing.
10. `workflow-version-run.lisp` — DAG/branch/parallel orchestration,
    compensation, waiting/resume, and version-hash enforcement.
11. `plugin.lisp` — AP4-06 `:core/workflow` plugin publishing
    `:workflow-registry` with safe workflow descriptor directory loading,
    context binding, health, and cleanup.

The M23 product runtime, durable orchestration projections, and model-tool
wiring moved out of orchestration in R4-02; product/runtime glue now lives in
`src/product-adapter/` (`ailh-product-adapter`) and consumes the
`ailh-skills` and `ailh-workflow` facades for skills, workflow definitions, and
projections. R5-02 extracted this module into its own `ailh-product-adapter`
ASDF system so `ailh-runtime` can depend on it without a control dependency
cycle.

Load order inside `ailh-product-adapter` is serial:

1. `package.lisp` — exports the approved 38-symbol product adapter facade.
2. `support.lisp` — shared target/task/projection helpers and local condition
   for product orchestration targets.
3. `runtime.lisp` — orchestration runtime/session state, workflow descriptor
   loading, skill catalog helpers, jobs/templates, runtime reports.
4. `planning-tools.lisp`, `job-task-tools.lisp`, `subagent-tools.lisp`,
   `workflow-tools.lisp` — focused M23 model tool definitions/handlers.
5. `tools.lisp` — combined tool definitions, registration, and action helpers
   (subagent cancel/interrupt/wait/message, skill text, workflow registration).
6. `projection.lisp` — durable orchestration/task/job/workflow/handoff/
   supervisor projections.
7. `plugin.lisp` — AP4-06 `:core/orchestration` plugin publishing
   `:orchestration-runtime`, contributing missing orchestration product tools
   with rollback effects, and installing the context binding.

With `ailh-product-adapter`, `ailh-runtime`, and `ailh-management` loaded as
standalone systems, load order inside `ailh-control` is serial:

1. `package.lisp` — exports the public control, protocol, host, and transport API.
2. `conditions.lisp` — control-plane and protocol/approval/host condition hierarchy.
3. `protocol.lisp` — versioned envelopes, safe wire data, codec, auth tokens.
4. `errors.lisp` — structured control-provider error-code reference and lookup.
5. `plane.lisp` — `control-plane`, registries, default plane, id lookup.
6. `inspect.lisp` — data conversion and formatted render functions.
7. `human-command.lisp` — UI-neutral human/slash command registry and parser.
8. `host.lisp` — `control-host` core model, event ring/subscriptions,
   bounded event follow, capability discovery, and shared host helpers.
9. `host-*.lisp` — domain files in the same package at `src/control/`:
   `host-session.lisp` (durable session CRUD/query/projection/search/export/
   replay), `host-approval.lisp` (approval/question snapshots, hooks,
   request/decide/ask/answer/wait), `host-agent.lisp` (agent/run lifecycle,
   prompt/wait/cancel/steer/followup, context/compaction/event log),
   `host-human-command.lisp` (host human-command registration/dispatch and
   extension-event recording, separate from query services),
   `host-orchestration.lisp` (orchestration state, skills, workflows,
   subagents), `host-management.lisp` and `host-diagnostics.lisp` (host
   diagnostics), and `host-protocol.lisp` (snapshot, dispatch/request/call/
   result, default call bridge). `protocol.lisp` classifies methods into
   disjoint query and command sets (`+control-query-methods+`,
   `+control-command-methods+`, predicates).
10. `event-handlers.lisp` — registered control hook mapping handlers for
    pre-step, turn-stopping, tool-event, and assistant-stream hooks.
11. `transport.lisp` — line-delimited stdio and loopback TCP transports over
    platform locks/workers.
12. `client.lisp` — single-user line-protocol stream/loopback socket client,
    response validation/correlation, remote/transport error conditions.

Load order inside `ailh-observability` is serial:

1. `package.lisp` — exports OTLP exporter classes/accessors, conditions,
   provenance/cost records, and hook protocols.
2. `conditions.lisp` — invalid OTLP configuration, export failure, and
   provenance/cost/hook validation conditions.
3. `support.lisp` — bounded safe-data validation, callable/hook checks, and
   event-info helpers shared by hook collection.
4. `otlp.lisp` — endpoint/header/signal validation, OTLP JSON log payload
   construction, batching, HTTP POST via injected transport or curl, typed errors.
5. `telemetry.lisp` — deterministic OTLP trace spans/metrics derived from session
   events via registered telemetry summary/span handlers, trace/metric export
   helpers.
6. `telemetry-bridge.lisp` — `otlp-telemetry-exporter` adapter implementing
   generic telemetry collector exporter methods for spans, metrics, and logs.
7. `provenance.lisp` — RFC-0011 provenance records, validation/data roundtrip,
   and explicit provenance hook collection.
8. `cost.lisp` — RFC-0011 cost records, validation/data roundtrip, explicit cost
   hook collection, and deterministic run-level aggregation.

Load order inside `ailh-builtins` (`src/builtins/`) is serial:

1. `package.lisp` — exports built-in tool, web config/transport, and catalog API.
2. `conditions.lisp` — built-in tool operational conditions.
3. `util.lisp` — path normalization, bounded read/output helpers, glob/regex
   matching, environment normalization, and symlink-safe directory walking.
4. `web-config.lisp` — validated web policy/search configuration and sanitized
   effective plist.
5. `filesystem.lisp` — definitions and handlers for `read`/`write`/`edit`/
   `apply_patch`/`glob`/`grep`.
6. `image.lisp` — guarded `read_image` handler over attachment stores.
7. `process.lisp` — guarded one-shot `bash` tool definition/handler.
8. `advanced.lisp` — terminal/run_code/browser/computer/worktree built-in
   definitions and handlers delegating through the execution-core advanced
   adapter port.
9. `web.lisp` — `web-transport`/request/response protocol, shared curl HTTP
   transport adapter, URL policy, redirects, untrusted wrapping, and
   `web_fetch`/`web_search`.
10. `interaction.lisp` — `ask_user_question` and `read_artifact` handlers.
11. `catalog.lisp` — built-in catalog registration and per-tool permissions.
12. `plugin.lisp` — AP4-04 `:core/builtin-tools` plugin publishing
    `:builtin-tools` and contributing scoped definitions with handler/permission
    registration and owned-entry cleanup; AP5-05 adds profile-row `:web-config`
    safe-plist coercion and exposes the effective web config on the service for
    runtime readiness/effective-config reporting.

`ailh-runtime` is a standalone ASDF system (`src/runtime/`, extracted in
R5-02) depending on capability systems and `ailh-product-adapter`. Load order
inside `ailh-runtime` is serial:

1. `package.lisp` — exports runtime conditions, config, assembly, context keys,
   capability, and agent-factory API.
2. `conditions.lisp` — `runtime-error`, `invalid-runtime-config`.
3. `config-normalize.lisp` — registers `:runtime-context`/`:runtime` schema
   domains, Profile v2 runtime keys, schema-default lookup, path/config
   validation, MCP/LSP configuration coercion, and thin normalization wrappers
   delegating generic helpers to `ailh-config`.
4. `time-context.lisp` — registers the `:time-context` schema domain, renders
   DST-aware UTC/US Eastern (and optional local) time plus US equity session
   context, and installs the dynamic non-cacheable `:TIME-CONTEXT` prompt
   section into the runtime prompt registry.
5. `config.lisp` — `runtime-configuration` class with schema-derived defaults,
   constructors, profile/override coercion, schema-attributed profile key
   errors with `:source`, effective plist, and schema.
6. `capabilities.lisp` — runtime capability registry and provider plugin.
7. `runtime.lisp` — `runtime` assembly, context/tool/manager wiring, tool
   filters, prompt/workspace/governor agent creation, and close.
8. `agent-preset.lisp` — per-agent preset configuration, validation, scoped
   contribution data, and layering with runtime/call overrides.
9. `agent-scope.lisp` — per-agent scoped registries and request preparation.
10. `runtime-report.lisp` — effective config, diagnostics (including tracked
    agents), model/prompt/bundle reports, skill/workflow reload, and MCP/LSP
    reload helpers.

Load order inside `ailh-management` (`src/management/`, standalone in R5-03) is
serial:

1. `package.lisp` — exports management conditions, profile composition, plugin
   store, health, and reload APIs; imports kernel/foundation plus `ailh-runtime`.
2. `conditions.lisp` — `management-error`, invalid profile/plugin-store,
   plugin-store-error, and management-health-error conditions.
3. `profile.lisp` — registers `:profile-management`/`:profile-control`/`:profile`
   schema domains, shared safe profile reading/validation, shipped
   compositions, layered `:extends`/`:patches` composition through
   `resolve-config-layers`, dumps, schema, plugin directories.
4. `plugins.lisp` — local plugin store directories, discovery, transactional
   install/remove, `plugin-why`/`plugin-doctor`, reload/restart/upgrade.
5. `health.lisp` — runtime/kernel/plugin-store/composition health reports,
   `runtime-reload-all`, and text formatters.

Load order inside `ailh-services` (`src/services/`, standalone in R5-04) is
serial:

1. `package.lisp` — exports profile, attachment, application service, service-
   owned condition/error/report/profile APIs, auth/protocol helpers,
   human-command/query-command/control-client facades, and facade APIs.
2. `conditions.lisp` — service-owned condition hierarchy (`service-error`,
   `service-unknown-session`, `service-control-*`), `service-error-kind` UI
   classification, and internal control condition translation.
3. `profile.lisp` — headless profile loader/validation over shared management
   profile composition, schema, directory-resolution helpers, and the
   service-owned `service-read-profile-file`.
4. `application-profile.lisp` — service profile/session-backend resolution,
   runtime override cloning, and owned-runtime cleanup.
5. `attachments.lisp` — bounded text/multimodal CLI attachment ingestion and
   `@file` completion policy.
6. `application.lisp` — `application-service`, component service classes,
   profile/control-host-to-service construction, coercion, and shared service
   accessors only (no domain facade implementation).
7. `application-control.lisp` — control-host delegating facades for events/
   transports, sessions, agents, approvals/questions, and orchestration;
   translates control protocol failures to service-owned conditions.
8. `application-diagnostics.lisp` — diagnostics, runtime reports, config/schema
   dumps, context report, OTLP export, and reload facade.
9. `application-management.lisp` — plugin store, health report, service-owned
   report formatters, and attachment ingestion facade.
10. `application-orchestration.lisp` — plan-mode/todo/goal/job/skill service
    helpers.
11. `application-recovery.lisp` — startup recovery facade over the service
    session backend.
12. `human-commands.lisp` — public human-command registry, registration,
    dispatch, names/descriptions, find, and parse facade kept separate from query
    operations.
13. `control-client.lisp` — public control serve/socket server, client, default
    control call, error-code reference, and query/command method classification
    facade; translates control client/transport/remote errors to service-owned
    conditions.
14. `console.lisp` — public CLI console helpers (`+cli-commit+`, new id, sleep,
    interrupt handler).

Load order inside `ailh-protocols` (`src/protocols/`, standalone in R5-04) is
serial:

1. `package.lisp` — exports protocol conditions, wire/JSON-RPC codecs, JSON
   event-envelope helpers, default control client call, control adapter, SDK,
   and ACP APIs; imports kernel/foundation plus `ailh-services` only.
2. `conditions.lisp` — protocol, adapter, control, and JSON-RPC error mappings.
3. `wire.lisp` — JSON/control wire safe data conversion and encode/object/array
   helpers.
4. `events.lisp` — default NDJSON event envelope over protocol JSON helpers and
   event-registry handler registration.
5. `json-rpc.lisp` — strict line-delimited JSON-RPC 2.0 codec and minimal client.
6. `adapter.lisp` — control adapter over the application service facade,
   authenticating with service-provided auth token and protocol version;
   `protocol-control-default-call` is the public SLY/Emacs default bridge.
7. `sdk.lisp` — SDK JSON-RPC stdio server (`initialize`, `ping`, `shutdown`,
   `control/call`, direct control methods).
8. `acp.lisp` — ACP stdio server translating session/prompt/cancel/load and
   approval requests over the public service facade.

Load order inside `ailh-cli` is serial (system dependencies only
`ailh-services` and `ailh-protocols`):

1. `package.lisp` — exports CLI/profile/context/session API and imports only
   public services/protocol symbols.
2. `context.lisp` — explicit `cli-context` and `cli-session` state,
   exit-code constants, profile resolution, and service construction.
3. `parser.lisp` — argument parsing, usage errors, and option validators.
4. `json.lisp` — JSON/NDJSON conversion delegating to protocol wire/event
   envelope helpers.
5. `interactive.lisp` — streaming event renderer, TUI facade, approval/question
   prompts, cancellation state, and async run event loop over the service facade.
6. `render.lisp` — output/protocol helpers, renderer factory, attachment event
   rendering, and shared text formatters.
7. `reports.lisp` — query/report formatters for model, context, and
   orchestration state, separate from human-command handling.
8. `human-commands.lisp` — default slash/human command registrations wired to
   CLI state; these dispatch outside model messages and query paths.
9. `session-handlers.lisp` — session lifecycle/picker/export OTLP handlers.
10. `agent-handlers.lisp` — run/chat/context/model/reload handlers.
11. `management-handlers.lisp` — orchestration/skills/workflows/plugin/health
    handlers.
12. `transport-handlers.lisp` — thin `serve` and `remote` transport handlers
    over public services/protocols.
13. `cli.lisp` — usage text, command dispatch, `run-cli`, `cli-main`, and
    owned-runtime cleanup.

Load order inside `ailh-integrations` is serial:

1. `package.lisp` — exports MCP/LSP configuration, client, manager, and tool API.
2. `conditions.lisp` — integration, MCP, and LSP condition hierarchy.
3. `util.lisp` — wrappers over shared JSON conversion/schema validation plus
   URI/path helpers, configuration validation, cancellation/timeout helpers.
4. `process.lisp` — integration-condition adapters over the shared transport
   process runner, line/Content-Length framing, bounded frames, stderr capture,
   and cleanup.
5. `mcp-auth.lisp` — MCP HTTP authorization config validation, environment
   bearer/OAuth client-credentials/refresh token providers, redacted descriptions.
6. `mcp-config.lisp` — MCP server configuration, remote-tool metadata class,
   remote-tool parsing, and normalization helpers.
7. `mcp-client.lisp` — `mcp-client` model construction/lifecycle
   (`mcp-client-connect`/`mcp-client-close`), shared JSON-RPC envelope/response
   helpers, deadline/id normalization, stdio object read/write primitives,
   roots accessor, and telemetry execution-context binding.
8. `mcp-client-handlers.lisp` — notification queueing, server-initiated
   sampling/elicitation/roots/ping request handlers, and bounded server-request
   dispatch.
9. `mcp-client-transport.lisp` — stdio JSON-RPC request loop, HTTP request
   headers/authorization, SSE parsing, response inspection, HTTP POST/notify,
   OAuth 401 retry, and transport error normalization.
10. `mcp-client-requests.lisp` — high-level client request/notification
    orchestration, telemetry span wrapping, and roots updates.
11. `mcp-features.lisp` — initialization/capabilities, paged discovery, tools,
    resources, prompts, subscriptions/notifications, and bounded content
    projection helpers.
12. `mcp-manager.lisp` — MCP server manager, allow/deny filters, lazy/eager tool
    installation, resource/prompt/subscription tools, instruction prompt
    sections, sampling/elicitation handler wiring, roots update, diagnostics.
13. `lsp-config.lisp` — LSP config, Content-Length JSON-RPC client, connection
    lifecycle, request/notify helpers, server-request handling
    (workspace/applyEdit, configuration, folders).
14. `lsp-features.lisp` — initialize capabilities, navigation/diagnostic
    methods, document/workspace symbols, definition/references/diagnostics.
15. `lsp-edit.lisp` — document sync (`didOpen`/`didChange`/`didClose`), UTF-16
    position mapping, text/workspace edit parsing/application helpers, formatting,
    rename, code-action and command methods, capability checks.
16. `lsp-manager.lisp` — LSP server manager, navigation/edit tool definitions,
    pipeline handlers, workspace-root read/write path checks, approval-gated
    apply operations, diagnostics.
17. `plugin.lisp` — AP4-04 `:core/mcp`/`:core/lsp` integration plugins
    publishing `:mcp-manager`/`:lsp-manager` with root-scoped contributions,
    failed-server isolation/degraded health, config matching, and close cleanup.

The Emacs Lisp interface lives outside ASDF in `emacs/ailisp-harness.el` with
tests in `emacs/ailisp-harness-test.el`. It uses protocol methods over an
injected transport or the public `ailh-protocols:protocol-control-default-call`
SLY/SLIME fallback and never references `ailh-control` internals.

### Examples and templates

Repository assets outside the production systems are grouped by purpose
(ADR-0143):

- `examples/` contains user-facing, runnable or copyable examples grouped by
  kind: `examples/profiles/` (secret-free `.sexp.example` profile templates,
  all migrated in AP5-05 to `:plugin-bundles`/`:plugins` rows with zero
  deprecation warnings, including the generic `profile.sexp.example` for XDG
  default profile discovery, `plugin-tree.sexp.example` for plugin rows, and
  `equity-research.sexp.example` for LLM + web + market-data MCP research),
  `examples/skills/` (copyable `skill.sexp` skill directories such as
  `equity-research`),
  `examples/plugins/hello/` (loadable `ailh-plugin-hello` reference plugin used
  by documentation and tests), and `examples/market-data-mcp/` (local
  credential wrapper example). See [`examples/README.md`](../examples/README.md).
- `templates/` contains contributor scaffolding: `templates/new-module/` is the
  minimal new-module template copied into a production module and validated by
  the compliance suite. It stays separate from `examples/` because templates are
  project scaffolding, not runtime examples.

## Subsystem reference

The reference below documents current subsystem behavior, module layout, and
limits. Milestone or task IDs mentioned for provenance refer to
[Architecture history](architecture-history.md); current dependency rules are
enforced by the architecture tests and summarized in
[Module ownership and dependency boundaries](#module-ownership-and-dependency-boundaries).

### Host platform and XDG user directories

`ailh-platform` (`src/kernel/platform/`) provides the injectable runtime adapter
and XDG Base Directory resolver (`xdg.lisp`). The resolver reads environment
variables through `environment-variable`, accepts only non-empty absolute
`XDG_*` paths, and otherwise applies the specification fallbacks:
`XDG_CONFIG_HOME` -> `$HOME/.config`, `XDG_DATA_HOME` -> `$HOME/.local/share`,
`XDG_STATE_HOME` -> `$HOME/.local/state`, `XDG_CACHE_HOME` -> `$HOME/.cache`;
`XDG_RUNTIME_DIR` has no fallback. Application helpers
(`xdg-config-directory`, `xdg-data-directory`, `xdg-state-directory`,
`xdg-cache-directory`) append a validated single path segment such as
`ailisp-harness`. Per-user defaults additionally support the legacy
`$HOME/.ailisp-harness/` directory through `user-config-directory`,
`user-data-directory`, `user-state-directory`, `user-cache-directory`, and the
candidate-list helpers `user-config-directories`/`user-data-directories`: a
valid absolute `XDG_*_HOME` value wins, otherwise an existing
`$HOME/.ailisp-harness/` directory is used, otherwise the XDG fallback applies
(ADR-0148). Runtime defaults use the config directories for user
`skills/`/`workflows/` and the data directories for the `plugins/` store,
scanning both existing XDG and legacy locations; explicit profile/CLI
directories always take precedence. State/cache-backed runtime defaults use
`user-state-directory` for `sessions/` (profile/CLI session backend),
`attachments/` (attachment store), and `subagent-sessions/` (subagent
sessions), and `user-cache-directory` for `artifacts/` (artifact/content
store); supplying explicit `nil` selects memory-only storage (ADR-0149).
`ailh-management:default-profile-path`
returns the preferred profile path and `default-profile-paths` returns all
candidates; `ailh-services` `resolve-service-profile` only loads them when no
explicit profile is supplied and discovery is opted in via `--discover-profile`
or `AILISP_HARNESS_DISCOVER_PROFILE=1`. Missing discovery files leave the
existing no-profile behavior unchanged, explicit `--profile` always wins, and
an invalid discovered file fails closed (ADR-0145). No capability module should
construct user-scoped `~/.ailisp-harness` defaults directly (ADR-0144).

### Bootstrap host

`ailh-boot` (`src/boot/`, ADR-0157) is the capability-free bootstrap host
introduced by AP2-01. It depends only on `ailh-kernel`, `ailh-platform`, and
`ailh-foundation` (`ailh-config`) and contains no agent, provider, tool,
session, or workflow logic.

- `compose-bootstrap-profile` resolves layered profile files, `:extends`
  chains, composition names, `:patches` overlays, default bundles, and plugin
  directories through the shared safe config reader, validator, and layered
  resolver. It validates profile plists when a schema domain is available and
  signals `invalid-bootstrap-profile` with layer/key/source attribution.
- `make-bootstrap-host` creates or adopts a context, kernel, and plugin catalog,
  and holds the resolved profile, composition, plugin directories, lifecycle
  state, current mode, and mode history. `bootstrap-load-plugins` discovers and
  loads descriptors idempotently into the catalog/kernel; `bootstrap-start`
  starts the kernel plugin tree; `bootstrap-shutdown` stops it in reverse
  dependency order and is idempotent. Start/load failures mark the host
  `:failed`; operations after shutdown signal `bootstrap-state-error`.
- `bootstrap-plugin-tree` and `bootstrap-host-health` expose the catalog,
  plugin statuses, start order, and kernel health. Mode launchers registered
  with `bootstrap-register-mode` are invoked by `bootstrap-launch-mode` as
  `(launcher host arguments)`, update mode/history, and restore the previous
  mode when a launcher fails.
- The built-in core plugin catalog (`src/boot/core-catalog.lisp`, ADR-0158)
  provides compiled-in manifests/descriptors with source type `:built-in`
  (distinct from external `plugin.sexp` descriptors), core bundles
  (`:core-base`, `:core-context`, `:core-storage`, `:core-tools`,
  `:core-integrations`, `:core-execution`, `:core-model`, `:core-observability`,
  `:core-skills`, `:core-orchestration`, `:core-providers`; `:core-base` has
  twenty-nine rows, `:core-context` has ten rows, `:core-tools` has eleven rows
  after AP4-04, and opt-in `:core-orchestration` has ten rows after AP4-06,
  including AP4-05 agent registry/loop/lifecycle rows),
  dependency-ordered bundle assembly
  (`core-plugin-bundle-assembly`/`assemble-core-plugin-bundles`), duplicate
  detection, and `core-plugin-catalog-report` compatibility/conflict
  diagnostics. `bootstrap-host-core-catalog` exposes it and
  `bootstrap-load-core-plugin-bundles` loads selected built-ins into the host
  catalog/kernel without auto-starting or silently shadowing external ids.
  Built-in plugins are discoverable without user plugin directories through
  management/services `plugin list/why/doctor`, which preserve existing output
  fields and add source-type, bundle, conflict, and compatibility diagnostics.
  AP3-02 pilot built-ins provide `:observability-hooks` (`ailh-observability`),
  `:skill-registry` (`ailh-skills`), `:model-gateway` + `:provider-registry`
  (`ailh-llm`), and the DeepSeek/OpenAI-compatible provider plugins
  (`ailh-llm-providers`); at AP3-02 delivery `:core-base` kept its original ten
  rows while `:core-observability`, `:core-skills`, and `:core-providers` were
  opt-in bundles (ADR-0164). AP3-04 verifies these pilot plugins across
  profile-patch replacement, disable/re-enable, dynamic replacement/rollback,
  consumer observation, diagnostics, and startup-failure cleanup in
  `t/plugins/replacement-rollback-tests.lisp`.
  AP4-01 (ADR-0166) replaces the transitional content/attachment capability
  rows with domain core plugins in `ailh-content` and activates the
  session/persistence core plugins, and expands `:core-base` to sixteen rows by
  adding memory storage provider rows; `:core-storage` is an opt-in storage
  subset. `:core/content-store` and `:core/attachment-store` resolve
  `:content-store-backend`/`:attachment-store-backend` provider plugins and
  bridge the legacy runtime capabilities; `:core/session` resolves
  `:session-backend-provider`, publishes protected `:session-persistence` and
  `:session-backend` services plus a `session-service` facade for
  projection/replay/fork/export, and installs `:ailh-session/service` and
  `:ailh-session/backend`; `:core/persistence` resolves
  `:persistence-backend-provider` and publishes protected
  `:persistence-service`/`:ailh-persistence/service`. Built-in memory/file
  provider plugins declare the backend contracts, can be swapped through
  profile rows with `:replace t`, and protected session/persistence backend
  providers require `:session-persistence` permission and explicit
  `:trusted-plugins` authorization for external implementations.
  AP4-02 (ADR-0167) moves the transitional runtime security/execution capability
  factories to domain core plugins: `:core/security-manager` (`ailh-security`)
  provides `:security-manager`, `:security-policy`, `:policy-service`,
  `:policy`, `:capability-service`, `:capability-token`, `:approval-service`,
  `:approval`, `:audit-service`, and `:security-audit` with an in-memory
  bounded audit sink and decision pipeline; `:core/execution-usage-ledger`
  provides `:execution-usage-ledger`; `:core/execution-service` requires the
  protected security manager and usage ledger and publishes `:execution-service`;
  `:core/execution` (`ailh-execution-adapters`) provides the advanced execution
  facade over the shared service; and five protected backend provider plugins
  (`:provider/execution-local-process`, `:provider/execution-terminal`,
  `:provider/execution-browser`, `:provider/execution-computer`,
  `:provider/execution-worktree`) register their backends into the execution
  service and restore/unregister them on stop/rollback.
  AP4-03 (ADR-0168) moves `:core/prompt-registry` into `ailh-context` and adds
  `:core/workspace-instructions`, `:core/context-budgets`,
  `:core/context-compaction`, `:core/context-artifacts`, and `:core/context`
  (`:context-controller`). The prompt registry attaches the kernel root scope
  and bridges `:prompt-registry`; context services publish context bindings,
  health, diagnostics, and scope cleanup; the artifact service wraps content
  and spill services and creates protocol artifact events; `:core/context`
  composes the budget/policy/content services into a `context-governor`.
  `:core-base` expands to twenty-seven rows, `:core-context` to ten rows, and
  the built-in catalog has thirty-five descriptors; service contracts total 47
  (46 active, 0 reserved, 1 planned).
  AP4-04 (ADR-0169) moves `:core/tool-registry`/`:core/tool-executor` to
  `ailh-tools` (scope-aware registry, guarded executor config/approval/sandbox
  pipeline, context keys and runtime bridges), adds `:core/builtin-tools` in
  `ailh-builtins` (`:builtin-tools`, scoped definitions, handler/permission
  registration, owned-entry cleanup), and adds `:core/mcp`/`:core/lsp` in
  `ailh-integrations` (`:mcp-manager`/`:lsp-manager`, root-scoped tools and
  instructions, failed-server isolation/degraded health, config matching, and
  manager close cleanup). AP4-05 (ADR-0170) adds `:core/agent-loop` in
  `ailh-agent` (`:agent-loop`, context `:ailh-agent/agent-loop`, replaceable
  `agent-loop`/`default-agent-loop` protocol service delegates run entry to
  stable `agent-runtime-run`) and moves `:core/agent-manager` to
  `ailh-agent-lifecycle` with `:core/agent-registry`: the manager requires
  `:agent-registry`, `:agent-loop`, and `:model-gateway`, optionally resolves
  persistence, publishes `:agent-manager`, keeps the
  `:ailh-runtime/agent-manager` compatibility key/runtime bridge, and covers
  lifecycle runs, pause/resume, checkpoints, and recovery. AP4-06 (ADR-0171)
  adds `:core/skills` catalog context binding, `:core/workflow`
  (`:workflow-registry`), `:core/orchestration-scheduler`
  (`:orchestration-scheduler`), `:core/subagent-manager`
  (`:subagent-manager`), and `:core/orchestration`
  (`:orchestration-runtime`, contributing missing product tools with owned
  cleanup). Runtime orchestration assembly prefers the plugin skill catalog,
  workflow registry, subagent manager, and orchestration runtime services with
  compatibility fallback when `:core/orchestration` is disabled. The catalog
  has 44 descriptors, `:core-base` has 29 rows, `:core-tools` has 11 rows,
  `:core-integrations` has 2 rows, and opt-in `:core-orchestration` has 10
  rows; service contracts total 55 (55 active, 0 reserved, 0 planned) with
  protected contracts unchanged at 23.
- Protected service contracts and trust metadata (ADR-0161) live in
  `src/boot/service-protection.lisp` for security, execution, approval,
  policy, and session persistence. Built-in core descriptors declare their
  service contracts and required permissions; external providers require both
  a declared permission and explicit additive profile `:trusted-plugins`
  authorization. AP4-01 adds protected storage provider contracts
  `:session-backend-provider` and `:persistence-backend-provider` under the
  same category/permission. AP4-02 adds protected capability/audit contracts
  (`:capability-service`, `:capability-token`, `:audit-service`,
  `:security-audit`) and execution contracts (`:execution-usage-ledger` and five
  `:execution-backend-*` provider contracts); the protected catalog now contains
  twenty-three contracts. Profile composition, `bootstrap-activate-plugin-tree`, and
  legacy `bootstrap-load-plugins` validate protected contracts/row bindings
  before loading, pass `:trusted-p` to the loader, expose `:trusted-plugins`
  and service-binding `:protected-p`/`:required-permission` in tree/effective
  profile dumps, and signal `bootstrap-protected-service-error` on denial.
  `make-bootstrap-host` registers the protected contracts on the host kernel so
  runtime provision is enforced fail-closed.
- Fail-fast diagnostics (`src/boot/diagnostics.lisp`, ADR-0162) classify
  missing services, disabled required plugins/providers, provider
  incompatibility, bundle errors, missing required plugins, and partial startup
  into deterministic issue plists with stable `:code` keywords
  (`:bootstrap/missing-service`, `:bootstrap/disabled-required-plugin`,
  `:bootstrap/provider-incompatible`, `:bootstrap/bundle-error`,
  `:bootstrap/partial-startup`, `:bootstrap/missing-required-plugin`) and
  `:stage`/context fields. `bootstrap-host-diagnostics` returns
  `:ok`/`:code`/`:issues`/`:summary`; `bootstrap-start`,
  `bootstrap-activate-plugin-tree`, and `bootstrap-load-core-plugin-bundles`
  fail closed with `bootstrap-fail-fast-error` (code/stage/issues/readers).
  Failure cleanup stops running kernels (stopping plugins and disposing
  scopes), disposes host service effects, marks the host `:failed`, and retains
  failure diagnostics for `bootstrap-plugin-tree`, `bootstrap-host-health`,
  management/service health reports, `plugin doctor`, and CLI `--dump-config`.
- `ailh-services` owns `headless-profile` bootstrap-host attachment,
  `application-service-bootstrap-host`, and
  `application-service-launch-mode`; CLI `run`/`chat`/`serve` routes the
  headless, TUI, control, socket, ACP, and SDK modes through the host. The
  management profile API keeps its public classes, schema domains, and
  conditions as compatibility wrappers that delegate composition to
  `ailh-boot`. Capability modules never depend on `ailh-boot`, and architecture
  guards classify it as a host/application package.

### Kernel

`kernel` owns:

- `context` — the hierarchical dependency-injection container shared with plugins;
- `observers` — lifecycle observers in invocation order;
- `observer-errors` — recorded `(observer . condition)` failures;
- `plugins` — registered plugins in registration order;
- `start-order` — resolved dependency order used for reverse-order shutdown;
- `state` — `:created`, `:running`, or `:stopped`;
- root `scope` (`kernel-root-scope`) attached to the kernel context and service registry, with per-plugin child scopes that own child contexts and local service-registry overlays;
- `service-registry` (`kernel-service-registry`);
- `protected-services` — kernel-registered protected service contracts
  (`kernel-register-protected-service`, `kernel-protected-service-contract`);
  provision through `plugin-provide-service`/`scope-provide-service` requires a
  trusted provider plugin, the contract's required permission, and a
  compatible contract version, otherwise `protected-service-violation` is
  signaled;
- `event-registry` (`kernel-event-registry`);
- optional minimal configuration protocol object (`kernel-config`,
  `kernel-effective-config`, `kernel-configuration-p`,
  `kernel-configuration-dump`) for startup diagnostics and control inspection;
  schema/layer/effective resolution belongs to `ailh-config`;
- `plugin-transaction` audit records (`kernel-transactions`).

Public operations:

| Function | Allowed kernel state | Behavior |
| --- | --- | --- |
| `make-kernel` | — | Creates kernel, context, root scope, service/event registries, optional minimal configuration protocol object, and initial observers |
| `kernel-register-plugin` | `:created`, `:running` | Registers fresh plugin as `:registered`; never auto-starts |
| `kernel-start` | `:created` | Validates dependencies, initializes and starts all plugins, state → `:running` |
| `kernel-stop` | `:created`, `:running` | Stops started plugins in reverse start order, state → `:stopped` |
| `kernel-start-plugin` | `:running` | Starts one `:registered` or `:stopped` plugin |
| `kernel-stop-plugin` | `:running` | Stops one active plugin, leaving it registered as `:stopped` |
| `kernel-unload-plugin` | `:created`, `:running` | Transactionally stops if active, disposes plugin scope/contributions, removes plugin, status → `:unregistered`; restores context snapshot on stop failure |
| `kernel-replace-plugin` | `:created`, `:running` | Transactionally replaces old plugin; validates before mutation, commits new, or rolls back/restarts old on failure |
| `kernel-add-observer`, `kernel-remove-observer`, `kernel-observers`, `kernel-observer-errors` | any | Observer management and error introspection |
| `kernel-find-plugin`, `kernel-plugins`, `kernel-running-p` | any | Lookup and basic inspection |
| `kernel-root-scope`, `kernel-plugin-scope`, `kernel-service-registry`, `kernel-event-registry`, `kernel-config`, `kernel-effective-config`, `kernel-configuration-p`, `kernel-configuration-dump`, `kernel-transactions` | any | M14 kernel facilities and introspection accessors; configuration is an opaque protocol view |

Invalid operations signal `invalid-kernel-state` or `unknown-plugin`.

Kernel state is terminal after `:stopped`. A stopped kernel cannot be started or
restarted; create a new kernel instance instead.

### Plugin protocol

Plugins are CLOS instances subclassing `plugin`. The protocol is defined by
generic functions:

| Generic function | Role |
| --- | --- |
| `plugin-id` | Unique non-nil symbol identifier |
| `plugin-name` | Human-readable name (defaults to the id's symbol name) |
| `plugin-version` | Numeric dotted version string (defaults to `"0.3.1"`) |
| `plugin-depends-on` | Required dependency ids |
| `plugin-optional-dependencies` | Optional dependency ids used for ordering when present |
| `plugin-version-requirements` | Version bound plists for declared dependencies |
| `plugin-status` | Current lifecycle status keyword |
| `plugin-config` | Validated configuration plist copy |
| `plugin-config-spec` | Declarative configuration spec entries |
| `plugin-initialize (plugin context)` | Prepare resources |
| `plugin-start (plugin context)` | Activate the plugin and publish services |
| `plugin-stop (plugin context)` | Deactivate and release resources |

`plugin-config-value` looks up a key in the validated configuration, returning a
supplied default or signaling `missing-plugin-config-key`.

Default methods for `plugin-config-spec` return NIL; default methods for
`plugin-initialize`, `plugin-start`, and `plugin-stop` are no-ops returning the
plugin.

Status transitions are owned by the kernel. `plugin-status` is exported as an
accessor for introspection, but mutating it directly is outside the contract.

### Plugin lifecycle

```text
              register               initialize              start
   :new ───────────────► :registered ───────────► :initialized ─────► :started
                              │                       │                  │
                              │          failure ─────┤      failure ────┤
                              │                       ▼                  ▼
                              │                    :failed            :failed
                              │
                              │       :initialized ── stop ──► :stopped
                              │       :started     ── stop ──► :stopped
                              │                                  │
                              │                  kernel-start-plugin (re-initialize)
                              │                                  ▼
                              │                             :initialized
                              │
                              └───────────── unload / replace ──► :unregistered
   (:initialized, :started, :stopped, :failed) ── unload / replace ──► :unregistered
```

Rules:

- `kernel-register-plugin` requires plugin status `:new`; reusing a plugin
  instance after unload is rejected with `invalid-plugin-status`.
- `plugin-initialize` is called after registration and before start.
- `plugin-start` is called after initialization.
- `plugin-stop` may be called after `:initialized` or `:started`. This allows
  rollback to release resources when a later plugin fails to start.
- A plugin whose initialize or start method signals an error transitions to
  `:failed`; its plugin scope and all M14 contributions/effects are disposed
  automatically, the context snapshot from before that lifecycle method is
  restored, and the condition is recorded for health reporting. Rollback still
  stops other plugins that reached `:initialized` or `:started`; failed bulk
  startup restores the context snapshot captured before `kernel-start`.
- A successful `plugin-stop` transitions to `:stopped` and disposes the plugin
  scope after emitting `:stopped`; a failed `plugin-stop` leaves the plugin
  status unchanged, emits a `:failed` event, is re-signaled, and leaves the
  plugin scope intact so transactional unload/replace can restore the context
  snapshot. Bulk `kernel-stop` and startup rollback dispose the failed plugin's
  scope best-effort after a stop failure so shutdown/rollback does not leak
  threads, processes, services, or scopes.
- In a running kernel, `kernel-stop-plugin` leaves the plugin registered in
  status `:stopped`; `kernel-start-plugin` re-initializes and starts it.
- `kernel-unload-plugin` and `kernel-replace-plugin` end the old plugin's
  lifecycle in `:unregistered`.
- `plugin-stop` failures do not prevent bulk `kernel-stop` from attempting to
  stop the remaining plugins.

### Configuration contract

Plugins declare accepted configuration with `plugin-config-spec`, returning a
list of entries built with `make-config-spec`:

```lisp
(defmethod plugin-config-spec ((plugin hello-plugin))
  (list (make-config-spec :greeting :type 'string :default "Hello")
        (make-config-spec :recipient :type 'string :default "AILisp Harness")
        (make-config-spec :punctuation :type 'string :default "!")))
```

At instantiation, the `:config` initarg (a property list) is validated against
the spec:

- defaults are applied;
- required keys without defaults signal `missing-plugin-config-key`;
- unknown keys signal `unknown-plugin-config-key`;
- values failing `:type` signal `invalid-plugin-config-value`;
- malformed property lists or duplicate keys signal
  `invalid-plugin-configuration`;
- malformed specs signal `invalid-plugin-config-spec`.

The normalized configuration is stored in spec order. `plugin-config` returns a
fresh copy; `plugin-config-value` reads a key with an optional default. There
are no global configuration variables.

Application and profile configuration uses the shared `ailh-config` protocol
instead: domain modules declare schema domains/defaults/validation with
`register-default-config-domain`; foundation owns schema metadata, generic
normalization/safe parsing, and layer resolution (`config-layer`,
`resolve-config-layers`, `config-merge-values`, `config-effective-values`);
runtime and management consume effective values and attribute failures to
layer, key, and source. See [configuration.md](configuration.md) for domains,
precedence, merge policy, and error conditions. Kernel plugin-local
configuration stays separate from capability configuration.

The kernel performs no schema, layer, or effective-value resolution. Its
minimal configuration protocol (`kernel-configuration-p` and
`kernel-configuration-dump` in `src/kernel/config-protocol.lisp`) only consumes
opaque configuration views for startup diagnostics and control inspection;
`ailh-management`'s `profile-composition` implements it from the single
foundation-resolved profile configuration (ADR-0139).

### Lifecycle events and observers

Every kernel transition emits a `lifecycle-event` with:

- `lifecycle-event-type` — `:registered`, `:initialized`, `:started`,
  `:stopped`, `:failed`, or `:unregistered`;
- `lifecycle-event-kernel` — the emitting kernel;
- `lifecycle-event-plugin` and `lifecycle-event-plugin-id` — the affected plugin;
- `lifecycle-event-condition` — the error condition for `:failed`, otherwise NIL.

Observers implement `observe-lifecycle-event (observer event)`. Register them
via `make-kernel :observers` or `kernel-add-observer`; invocation order matches
registration order. `recording-observer` stores events in memory
(`make-recording-observer`, `recording-observer-events`,
`recording-observer-clear`).

Observer failures are isolated: the kernel records `(observer . condition)`
pairs in `kernel-observer-errors`, emits a diagnostics warning, and continues
notifying remaining observers.

### Diagnostics

A minimal diagnostics facility is injected through the context under
`+diagnostics-context-key+`, keeping logging out of kernel state:

| Type / function | Role |
| --- | --- |
| `diagnostics-sink` | Base class for sinks |
| `diagnostics-write (sink level message &key data)` | Sink generic function |
| `null-diagnostics` | Discards messages |
| `stream-diagnostics` | Prints `[LEVEL] message data` to a stream |
| `recording-diagnostics` | Records entries for tests/introspection |
| `diagnostics-emit (context level message &key data)` | Resolves sink from context |

Levels are `:debug`, `:info`, `:warn`, and `:error`. `diagnostics-emit` is
best-effort: missing or failing sinks never interrupt kernel operation. The
kernel logs lifecycle events (errors for `:failed`, info otherwise), kernel
start/stop results, and observer warnings through this facility.

### Introspection

Introspection returns detached data structures:

- `make-plugin-info` → `plugin-info` with id, name, version, status, required and
  optional dependencies, version requirements, service injection declarations,
  config, and class name. When an optional kernel is supplied it also includes
  detached `:waiting-reasons`, `:degraded-reasons`, and `:service-providers`
  diagnostics (provider id/status, contract versions, and reason keywords such
  as `:provider-missing`, `:provider-not-active`, `:service-not-registered`, or
  `:contract-version-incompatible`).
- `make-kernel-snapshot` → `kernel-snapshot` with state, ordered plugin infos
  (populated with kernel service diagnostics), start-order ids, sorted context
  keys, `kernel-snapshot-plugin-states`, `kernel-snapshot-service-graph`, and
  `kernel-snapshot-scoped-contributions`. Plugin states carry status,
  waiting/degraded flags and reasons, provider diagnostics, dependencies, and
  declared service contracts. The service graph has `:services` (effective
  definitions/declarations with availability, reason, provider/status, contract
  versions, dependencies, scope), `:edges` (`:provides`, `:declares`,
  `:depends-on`, `:requires`, `:optionally-requires`), `:missing-required`, and
  `:missing-optional` consumer diagnostics. Scoped contribution summaries list
  scope name/path, plugin ownership, disposal state, and local
  namespace/id/owner entries without leaking contributed values.
- `describe-plugin` and `describe-kernel` write human-readable summaries to a
  stream and return their argument; `describe-kernel` also renders waiting and
  degraded reasons, services, missing required services, and contribution
  scopes.
- `kernel-health-check` reports waiting plugins as `:degraded` and failed
  plugins as `:unhealthy` with `:error` without invoking `plugin-health`,
  degrades active plugins with missing optional services, and returns per-entry
  `:waiting-reasons`, `:degraded-reasons`, and `:service-providers` plus
  top-level `:waiting-plugins`, `:degraded-plugins`, and actionable `:issues`
  (`:waiting-for-services`, `:degraded-services`, `:plugin-failed`,
  `:unhealthy`, `:degraded-health`) with reasons, provider details, and failure
  causes. Management `plugin-why`/`plugin-doctor`/health summaries report
  failed plugins (`:plugin-failed`) even when the kernel stopped after failed
  startup.

Snapshots copy metadata so later kernel mutations do not affect captured
snapshots. These functions are the intended foundation for the future Emacs
interface.

### Plugin discovery and loading

Each plugin directory contains a `plugin.sexp` manifest. Example:

```lisp
(:id :hello
 :system "ailh-plugin-hello"
 :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
 :description "Reference plugin providing a configurable greeting service, scoped contribution, and typed event response."
 :version "1.0.0"
 :runtime-min-version "0.3.1"
 :manifest-version 1
 :service-contracts ((:id :hello/greeting :version "1.0")))
```

Plugins may additionally declare service injection requirements without
changing existing `:depends-on` behavior:

```lisp
:required-service-injections (:prompt-registry
                              (:id :security-manager :contract-version "1.0"))
:optional-service-injections ((:id :diagnostics))
```

Each entry may be a service-id symbol (default contract version `"1.0"`) or a
property list `(:id SERVICE-ID :contract-version STRING)`. Duplicate service
injections, a service declared as both required and optional, malformed/unknown
keys or invalid dotted numeric contract versions, and injecting a service the
plugin itself declares in `:service-contracts` are rejected during plugin or
descriptor validation. Manifests without service injection declarations remain
backward compatible and keep their existing `:depends-on`/version-requirement
semantics.

Descriptors carry a `plugin-descriptor-source-type`: external `plugin.sexp`
manifests default to `:external` (and cannot declare a built-in source type),
while compiled-in core catalog manifests produce `:built-in` descriptors. Both
sources share compatibility checks and duplicate-id detection; built-in
descriptors report an implicit manifest in `plugin-bundle-report`.

Manifests may also declare additive `:permissions`, a list of permission
keywords or strings normalized to keywords without duplicates. Plugin
instances carry permission, source-type, and trusted metadata populated by
`catalog-load-plugin`; built-in plugins are trusted by construction, while
external plugins are trusted only when explicitly authorized (for example by
profile `:trusted-plugins`). Providing a registered protected service
(security, execution, approval, policy, or session persistence) additionally
requires the contract's permission and compatible contract version.

Loading pipeline:

1. `load-plugin-descriptor` reads one plist with `*read-eval*` NIL and
   `with-standard-io-syntax`, validates allowed keys, and returns a
   `plugin-descriptor`. No code is evaluated while reading.
2. `discover-plugin-descriptors` scans immediate subdirectories of a directory
   for `plugin.sexp` and returns descriptors sorted by plugin id.
3. `make-plugin-catalog` / `catalog-register-descriptor` build an id → descriptor
   catalog preserving registration order.
4. `load-plugin-system` skips systems already loaded in the image; otherwise it
   calls `asdf:load-system` and wraps failures in `plugin-load-error`.
5. `catalog-load-plugin` resolves the factory (function, symbol, or
   package-qualified string read after system load), calls it with `:initargs`,
   validates the result is a `plugin` with the expected id, and optionally
   registers it with `:kernel` without starting it.

`catalog-load-plugin-system` loads only the system for an id.

### Dynamic operations

- `kernel-start-plugin` starts one registered, stopped, or waiting plugin in a
  running kernel. Required plugin dependencies must be registered and started;
  missing ones signal `plugin-dependency-error` /
  `plugin-dependency-not-started`. If required services are unavailable the
  plugin enters `:waiting` without running lifecycle methods.
- `kernel-stop-plugin` stops one active or waiting plugin. Active
  `plugin-depends-on` dependents block stopping with `plugin-has-dependents`.
  Active required-service consumers are stopped first, moved to `:waiting`, and
  restored transactionally if the provider stop fails.
- `kernel-unload-plugin` checks all required dependents (registered, regardless
  of status), records a `plugin-transaction`, snapshots context, stops the
  plugin when active (including service consumers), disposes its
  scope/contributions, removes it from registry and start order, sets status
  `:unregistered`, and emits `:unregistered`. Optional dependents do not block
  unload; active required-service consumers move to `:waiting`. If stopping
  fails, the context snapshot is restored, the plugin remains registered in its
  prior active status, the transaction is recorded `:failed`, diagnostics are
  emitted, and `plugin-unload-error` is signaled with the cause.
- `kernel-replace-plugin` validates the replacement (id, `:new` status,
  dependents, required dependency registration/start, version requirements)
  before mutation. It records a `plugin-transaction`, snapshots context and
  registry/start order, then for active replacements stops/disposes the old
  plugin, unregisters it, registers/starts the new plugin, and commits the
  transaction. If the new plugin fails, its scope/contributions are disposed and
  removed, the context/registry/start order snapshot is restored, the old plugin
  is reinitialized and restarted, and the transaction ends `:rolled-back` or
  `:rollback-failed`. `plugin-replace-error` carries the cause and rollback
  errors; diagnostics report the failed/restored state. Service reconciliation is
  deferred until the replacement transaction finishes. Replacement preserves
  the old plugin's start-order position. If the old plugin had active required
  service consumers, the new plugin must leave those requirements available;
  otherwise `plugin-service-rebind-error` is signaled (wrapped by
  `plugin-replace-error`), the old provider is restored, and the replacement is
  rolled back. `kernel-upgrade-plugin` inherits the same behavior.

### Service-driven activation

Service injection declarations drive activation through the kernel service
registry:

- A required/optional injection is available when the service registry contains
  a definition whose contract version is compatible: the major version matches
  and the available version is greater than or equal to the requested version.
- Plugins missing required services enter `:waiting` without calling
  `plugin-initialize`/`plugin-start` and emit a `:waiting` lifecycle event whose
  `data` lists `:missing-required-services` (and `:waiting-dependencies` when a
  plugin dependency is not active).
- Plugins with unavailable optional services start as `:degraded` instead of
  `:started`; the `:degraded` event data lists `:missing-optional-services`.
  When optional services return, status becomes `:started` and a `:recovered`
  event is emitted.
- Registered service contracts participate in start ordering. Duplicate
  providers signal `plugin-service-conflict`; service dependency cycles signal
  `plugin-service-cycle` before any lifecycle method runs. Existing
  `plugin-depends-on` ordering, optional dependency ordering, version
  requirements, and `plugin-dependency-cycle` behavior are preserved.
- Service registry registration/removal emits typed
  `:kernel/service-available` and `:kernel/service-unavailable` events with
  `(:service-id ... :contract-version ... :owner ...)` data. The kernel
  reconciles activation in dependency order: waiting plugins whose required
  services become available are initialized/started, active plugins that lose a
  required service are stopped and moved to `:waiting`, and optional-only loss
  degrades the plugin without restarting it.
- Stopping or unloading an active provider first stops active required-service
  consumers in reverse start order (including transitive service dependents),
  then finalizes them as `:waiting`. If the provider stop fails, consumers are
  restarted, the context snapshot is restored, and the original condition is
  re-signaled. Start failures roll back earlier plugins, dispose scopes/effects,
  and restore waiting plugins to `:registered`, leaving no half-initialized
  plugin or leaked service/scope registration.
- Replacing or upgrading an active provider keeps active service consumers
  running when the replacement restores compatible required services and emits
  typed `:kernel/service-rebound` events with `:service-id`,
  `:contract-version`, `:previous-provider`, `:provider`, and `:consumer-ids`.
  Missing/incompatible replacement services signal `plugin-service-rebind-error`
  and roll back to the old provider; replacement preserves the old start-order
  slot so dependency shutdown order remains valid.

### Dependency ordering and versions

`plugin-depends-on` declares required plugin ids; `plugin-optional-dependencies`
declares optional ids.

At `kernel-start`:

1. Required dependencies must be registered. All missing required dependencies
   for a plugin are reported together in `plugin-dependency-error`
   (`plugin-dependency-error-dependencies`; `...-dependency` returns the first).
2. Declared version requirements are checked against registered dependencies
   (including optional ones that are present). Inclusive numeric dotted bounds
   use `compare-versions`; violations signal `plugin-version-mismatch`.
3. Plugins are ordered topologically, treating registered optional dependencies
   and compatible declared service providers as ordering edges. Ties are
   broken by registration order.
4. Unresolvable cycles signal `plugin-service-cycle` when a service provider
   edge participates; otherwise `plugin-dependency-cycle` is signaled with
   unresolved ids.

All validation happens before any lifecycle method runs. On validation failure
the kernel remains in `:created` with plugin statuses unchanged.

Shutdown uses the reverse of the resolved start order, so dependents stop before
their dependencies.

### Context and dependency injection

`context` is a per-kernel hierarchical container mapping non-nil symbol keys
(keywords are recommended) to arbitrary values. It is passed explicitly to every
plugin lifecycle method and is accessible through `kernel-context`.

| Function | Behavior |
| --- | --- |
| `make-context` | Create an empty context, optionally with `:parent` |
| `context-set` | Associate a local key with a value and return the value |
| `context-get` | Look up a key across the context/parent chain; return supplied default, or signal `missing-context-entry` |
| `context-remove` | Remove a local key; return true if present; parent value becomes visible again |
| `context-has-p` | Test a key across the context/parent chain without signaling |
| `context-keys` | Return local keys; `:include-inherited t` returns effective keys |
| `context-child` / `context-children` / `context-parent` / `context-ancestor-p` | Navigate the context hierarchy |
| `context-disposed-p` / `context-dispose` | Check/dispose a context deterministically (children in reverse creation order) |
| `with-context` | Create and dispose a context around a body |

Local child entries override parent values only within that child's subtree;
removing them reveals the parent value. Context operations are protected by
platform locks. Disposed contexts clear local entries and signal
`context-disposed` on subsequent access. Keys must be non-nil symbols; other
values signal a type error. Root context behavior is unchanged.

This design keeps the kernel free of global registries and extends naturally to
diagnostics sinks, scoped registries, and the M14 service/event registries.

### Plugin kernel effects, scopes, services, typed events, and configuration

#### Reversible effects and scopes

`make-effect` wraps a disposer function with `effect-dispose` (idempotent;
marks disposed before calling; records condition/failed flag on error),
`effect-disposed-p`, `effect-failed-p`, `effect-condition`, `effect-description`,
`effect-owner`, and `dispose-effects` (reverse-order, continues after errors,
returns `(:effect effect :condition condition)` plists).

`scope` objects carry a name, parent/children, namespaced contributions
(`scope-register`, `scope-find`, `scope-get`, `scope-remove`, `scope-keys`,
`scope-effective-entries`), effects (`scope-effect`, `scope-add-effect`),
optional own/auto child context (`scope-context`) and service-registry overlay
(`scope-service-registry`), and disposal state. Effective entries merge ancestor
chains root→leaf with later contributions overriding in place; sibling scopes
are isolated. `make-scope` accepts `:context` and `:service-registry`; when
omitted and the parent has them, a child context and child registry overlay are
created and owned by the scope. `scope-provide-service` registers a reversible
local service override into the scope overlay (`:dependencies`, `:inject`,
`:factory`/`:value`, `:scope`, `:owner`, `:contract-version`), rejecting scopes
without an overlay and rolling back registration if attachment fails.
`scope-dispose` disposes children in reverse creation order then effects in
reverse registration order, disposes owned child contexts, clears local service
overlay definitions/cache membership, clears contributions, removes itself from
its parent, is idempotent, and optionally signals `scope-disposal-error` after
collecting all failures. Scope state is protected by platform locks; code holding
a scope/context/registry object after disposal sees empty local state and parent
overlay lookup still falls back through the registry chain.
`with-scope` disposes a temporary scope on unwind. `make-scope :name` accepts a
non-nil symbol, non-empty string, or non-empty list of symbols.

The kernel root scope is `:kernel` and is attached to the kernel root context
and service registry; each plugin lifecycle receives a dynamic binding to its
per-plugin child scope (which owns an auto child context and local registry
overlay) via `*current-kernel*`, `*current-plugin-id*`, and
`*current-plugin-scope*` (`current-kernel`, `current-plugin-id`,
`current-plugin-scope`). Plugin helpers `plugin-register-effect`,
`plugin-contribute`, `plugin-provide-service`, and `plugin-listen-event`
register disposers/contributions owned by the active plugin scope and are
rejected outside a lifecycle scope. `plugin-contribute (namespace id value
&key replace scope)` validates values through the open generic
`plugin-contribution-validation-error` (returning NIL or a reason string);
invalid values signal `invalid-plugin-contribution` with namespace, id, and
reason before registration. The tool, prompt, provider, and skill packages add
methods for `:tool`, `:prompt`, `:provider`, and `:skill` requiring the value
type to match and the contribution id to equal the contributed object's id;
custom namespaces are accepted by default. The contribution is registered in
the current plugin scope unless an explicit target `:scope` is supplied; a
different target scope additionally receives a wrapper effect in the plugin
scope so plugin stop, unload, or failed start disposes the target contribution
(and wrapper registration failure rolls back the target contribution).
`scope-register` duplicate ids signal `duplicate-scope-contribution` unless
`:replace t` is supplied; replacement keeps the contribution's order position
and makes the previous effect a no-op, and effect disposal removes only the
current contribution.

Scoped tool, prompt, provider, and skill registries resolve effective
contributions from their attached live scope: ancestor-to-child scope entries
override same-id local registry definitions and new ids append in registration
order. Their register functions accept `:scope` and `:replace` and return the
contribution effect when `:scope` is supplied. When an attached scope is
disposed, registry lookup/merge skips that scope and falls back to local
definitions instead of signaling `scope-disposed`. `render-prompt-snapshot` and
prompt assembly consume the effective `prompt-registry-sections` view so scoped
`:prompt` contributions are included in rendered prompts.

#### Named service registry

`service-registry` definitions (`service-registry-register`, `find`, `ids`,
`unregister`, `resolve`, `service-inject`, `reset-cache`) declare a service id,
explicit dependency ids, optional `:inject` key→service mapping, exactly one of
`:factory` (called with `(dependency-plist context)`) or `:value`, and
`:singleton`/`:transient` scope. Resolution detects unknown/missing/cycle/factory
failures with typed conditions, caches singleton values per resolving registry
on the definition (invalidated for the registry and descendant overlays on
definition changes), and returns an `effect` for reversible registration.
Registries can form overlays via `make-service-registry :parent` /
`service-registry-parent`: local definitions shadow parent definitions,
`service-registry-ids :include-inherited t` returns effective ids, and
unregistering/removing a local definition restores parent lookup. Kernels own
one root registry via `kernel-service-registry`; child scope overlays are
created automatically by `make-scope`. Registration/unregistration notifies
internal listeners; kernels convert those changes into typed
`:kernel/service-available`/`:kernel/service-unavailable` events and service
activation reconciliation. Contract compatibility uses
`service-contract-version-compatible-p` (same major version and available >=
required). Registry operations use platform locks; disposed scope overlays are
detached from parent cache invalidation while retaining parent fallback lookup.

#### Typed events and dispatch

`runtime-event` carries a symbol type, copied plist payload, source, and
kernel; `event-context` carries the event, mutable value, results, errors,
stopped flag, mode, kernel, scope, and optional diagnostics context.
`event-registry-register` registers handlers with priority (higher first, ties
registration order), `:once-p`, `:scope`, and `:owner`, returning an `effect`
(also attached to the scope so disposal removes the listener). Dispatch modes:

- `:emit` — invoke all eligible listeners; errors isolated/recorded; result
  values recorded in invocation order.
- `:waterfall` — invoke in order; non-NIL returns replace context value; stops on
  explicit stop, error, or once removed after invocation.
- `:serial` — invoke all in order; non-NIL returns update value; stop only on
  explicit stop or error.
- `:bail` — stop on first non-NIL return, explicit stop, or error.
- `:parallel` — invoke eligible listeners concurrently on SBCL threads, then
  merge results/errors/stopped state deterministically in listener order.

Scoped listeners are eligible only when dispatch scope is their scope or a
descendant; `kernel-listen-event`, `kernel-dispatch-event`, and
`kernel-emit-event` wrap the kernel event registry and emit handler failures
through kernel diagnostics.

#### Minimal kernel configuration protocol

The kernel exposes only `kernel-configuration-p`/`kernel-configuration-dump`
(`src/kernel/config-protocol.lisp`). A configuration object implements the
protocol by returning an opaque `(:layers ... :effective ... :schema ...)`
view; `nil` is the valid empty configuration. `kernel-start` calls the dump
protocol before plugin lifecycle, emits error diagnostics when the provider
signals, and records layer names/effective keys after success. Control
inspection uses the same protocol for `kernel-config-data`,
`kernel-config-schema-data`, and `render-kernel-config*`.

All application/profile schema, layer, merge, and effective-value resolution is
owned by `ailh-config` (`src/foundation/config/`); `profile-composition` in
`ailh-management` implements the kernel protocol from those resolved values.
The legacy kernel `layered-config`, `config-layer`, and `effective-config`
implementation was removed by ADR-0139.

#### Transactional plugin operations and control introspection

`plugin-transaction` records operation (`:unload`/`:replace`), plugin id,
old/new plugin, status (`:pending`, `:committed`, `:committed-with-errors`,
`:failed`, `:rolled-back`, `:rollback-failed`), condition, and rollback errors
via `kernel-transactions`. `dynamic.lisp` snapshots/restores context and
registry/start order and reinitializes/restarts the old plugin on rollback
failure paths.

The M7 control plane exposes read-only helpers: `kernel-config-data`,
`kernel-config-schema-data`, `kernel-services-data`, `kernel-transactions-data`,
`render-kernel-config`, `render-kernel-config-schema`, `render-kernel-services`,
and `render-kernel-transactions`.

### LLM provider abstraction

The `ailh-llm` system is provider-independent: it defines value objects,
content blocks, streaming protocol v2, protocols, resolution, resilience, and
fault/replay test support, but does not depend on any concrete LLM HTTP API.

#### Message, content blocks, request, and response model

- `message` carries a `:role` (`:system`, `:developer`, `:user`, `:assistant`,
  or `:tool`) and string `:content`. Assistant messages may carry a list of
  `tool-call` objects (`message-tool-calls`) and ordered `content-block`
  objects (`message-content-blocks`); tool messages may carry correlation
  metadata `tool-call-id` and `tool-name`. Constructors: `make-message`,
  `make-system-message`, `make-user-message`, `make-assistant-message`,
  `make-assistant-message-from-blocks`, `make-tool-message`. Supplying
  `content-blocks` with `content` NIL derives content from text blocks and
  derives tool calls from tool-call blocks.
- Content blocks implement `content-block-kind` and `content-block-text`:
  `text-block` (`text-block-text`), `reasoning-block`
  (`reasoning-block-text`), `image-block` (`uri`, optional `media-type`,
  `alt-text`), `file-block` (`uri`, optional `media-type`, `name`, `size`,
  `digest`), `audio-block` (uri/media-type/format/mode, optional transcript,
  duration, speaker-id, data), `video-block` (ordered timestamped
  `video-frame` image frames), `document-block` (source/media-type/filename/
  size/digest/text-extraction/data), `json-block` (JSON-safe value/schema),
  `refusal-block`, `untrusted-text-block` (text/source), `tool-result-block`
  (tool-call-id/name/content/is-error/metadata), and `tool-call-block`
  (`tool-call`). Message-role validation keeps reasoning/tool-call/tool-result
  blocks out of user messages, rejects blocks on system/developer messages, and
  allows text/multimodal/tool-result blocks on tool messages. `copy-content-block`
  copies a block; malformed blocks signal `invalid-llm-message`.
- `token-usage` carries optional `prompt-tokens`, `completion-tokens`, and
  computed or explicit `total-tokens`. Constructed with `make-token-usage`.
- `completion-request` carries `model` (non-empty string), non-empty
  `messages` list, optional non-negative `temperature`, optional positive
  `max-tokens`, and optional `tools` list of `tool-definition` objects.
  Constructed with `make-completion-request`. `freeze-completion-request`
  returns a deep-copied request (messages, blocks, tool calls, tool definitions,
  and parameters) suitable for immutable provider preparation;
  `completion-request-digest` returns a deterministic FNV-1a digest over model,
  sampling settings, messages/blocks/tool calls, and tool ids.
- `completion-response` carries an `:assistant` `message`,
  `finish-reason`, `model`, and optional `token-usage`. Constructed with
  `make-completion-response`.

All constructors validate their inputs and signal `invalid-llm-message`,
`invalid-completion-request`, `invalid-completion-response`, or
`invalid-stream-event` with a reason string.

#### Streaming protocol v2

- `stream-event` is the base class for stream chunks and carries optional
  timing metadata `stream-event-index` and `stream-event-elapsed-seconds`.
  `stream-event-kind` returns a stable keyword per chunk type.
- Closed chunk protocol:
  - `block-start` (`block-index`, `block-type`, optional `metadata`) opens a
    numbered block of type `:text`, `:reasoning`, `:image`, `:file`, `:audio`,
    `:video`, `:document`, `:json`, `:refusal`, `:untrusted-text`,
    `:tool-result`, or `:tool-call`; explicit-block types are delivered whole at
    `block-end` (no incremental modality deltas yet);
  - `block-end` (`block-index`, `block-type`, optional `content-block`) closes
    it and supplies complete content for image/file blocks (or overrides built
    content);
  - `text-delta` (`text`, optional `block-index`), `reasoning-delta`
    (`text`, `block-index`), `tool-call-delta` (`block-index`, optional
    `tool-call-id`/`tool-call-name`/`arguments-delta` plist fragment), and
    `usage-event` (`usage`) carry incremental content;
  - legacy-compatible `stream-finish` carries a closed finish reason
    (`:stop`, `:tool-calls`, `:max-tokens`, legacy `:length`, `:error`,
    `:aborted`), optional `usage`, and optional terminal `error` valid only
    with `:error`.
- `stream-block-assembler` (`make-stream-block-assembler`,
  `stream-block-assembler-feed`, `stream-block-assembler-finish`) validates
  block ordering and assembles ordered content blocks, merged tool-call
  arguments, usage, finish reason/error, event count, and timing entries
  (`(:ordinal :kind :index :elapsed-seconds)`). Duplicate starts, unknown or
  mismatched ends, deltas targeting unopened/closed/wrong-type blocks,
  conflicting tool-call ids, unclosed explicit blocks at finish, missing
  tool-call id/name or image/file content, and events after finish signal
  `invalid-stream-event` fail-closed. Legacy bare text deltas use an implicit
  block 0 compatible with M2 streams; legacy implicit blocks auto-close at
  finish.
- `assistant-stream-accumulator` (`make-assistant-stream-accumulator`,
  `assistant-stream-accumulate`, `assistant-stream-accumulator-events`/`timing`/
  `blocks`/`terminal-p`/`finish-reason`/`usage`/`finish-error`/`finish`/
  `message`/`response`) records raw chunks with timing and produces either an
  assembled assistant `message` or `completion-response`. `:error` finishes
  signal their embedded error condition (or `provider-response-error` with code
  `:stream-finish-error`); `:aborted` finishes signal `llm-stream-cancelled`.
- `llm-stream` is consumed with `llm-stream-next` returning the next event or
  NIL, closed with `llm-stream-close`, and cooperatively cancelled with
  `llm-stream-cancel` (default delegates to close). `provider-stream-v2` is the
  v2 provider generic; its default method wraps `provider-stream` with
  `legacy-stream-v2-adapter`, which passes native v2 events through and
  upgrades legacy text/finish streams with block boundaries and usage events.
- `collect-llm-stream` remains compatible and returns `(values text finish-reason usage events)`; `collect-llm-stream-accumulator` drains a stream
  into an accumulator (without requiring a terminal finish).

#### Provider protocol, registry, and cancellation

- `llm-provider` has a non-nil symbol `provider-id` and subclasses implement
  `provider-complete (provider request)` and `provider-stream (provider request)`. `provider-stream-v2` defaults to the legacy adapter; providers may
  specialize it for native v2 streams. Provider primitives are single-attempt;
  they do not retry internally.
- `provider-registry` maps provider ids to provider instances in registration
  order (`make-provider-registry`, `provider-registry-register`,
  `provider-registry-find`, `provider-registry-remove`,
  `provider-registry-providers`, `provider-registry-ids`).
- A registry is installed in a kernel context under
  `+provider-registry-context-key+` via `install-provider-registry`.
  `resolve-provider` looks up a provider id from that context and signals
  `provider-registry-missing` or `unknown-provider` as appropriate.
- No global provider registry or provider state is used.
- Cooperative cancellation is exposed through `llm-cancellation-requested-p`
  (`NIL`/function tokens; agent cancellation tokens specialize it) and
  `cancellable-llm-stream` (`make-cancellable-llm-stream`). The wrapper checks
  its token before/after each `llm-stream-next`, cancels the inner stream, and
  signals `llm-stream-cancelled` with reason/provider id; `llm-stream-cancel`
  unblocks stalled streams cooperatively. `stream-once-with-context`,
  `stream-with-context`, and `stream-v2-once-with-context` accept
  `:cancellation-token`.

#### Errors, retries, timeouts, and single-attempt helpers

LLM conditions derive from `llm-error`, which derives from the kernel's
`harness-error`. Provider failures share a canonical `provider-error` base with
`provider-id`, `message`, `cause`, optional `status-code`, structured `kind`,
`code`, and `request-id` slots (readers default kind/code from the condition
class when constructed directly):

- retryable: `provider-timeout-error`, `provider-rate-limit-error` (optional
  `retry-after`), `provider-transient-error`;
- non-retryable: `provider-authentication-error`,
  `provider-invalid-request-error` (with subclass
  `provider-context-overflow-error`), `provider-response-error`,
  `provider-unexpected-error`;
- stream cancellation: `llm-stream-cancelled` (`reason`, `provider-id`), not a
  provider retry class.

`retryable-error-p` classifies conditions. `map-provider-status` maps HTTP-style
status codes (408/504 timeout, 429 rate limit, 5xx transient, 401/403
authentication, 413 context overflow, 4xx invalid request) and defaults code to
`:HTTP-<status>` unless an explicit code is supplied. `make-provider-error`
constructs canonical conditions by kind with optional code/request-id. Session
condition serialization preserves provider failure metadata in
`session-replayed-condition-metadata`.

`retry-policy` (`make-retry-policy`) defines `max-attempts`, `base-delay`,
`max-delay`, and `multiplier`. `retry-policy-delay` computes capped exponential
backoff per failed attempt. `call-with-retry` runs an operation with per-attempt
timeout (platform timeout adapter mapped to `provider-timeout-error` with code
`:timeout`), retries only for retryable errors up to `max-attempts`, honors
rate-limit `retry-after`, uses caller-supplied `sleep-function`, and maps
non-provider errors into `provider-unexpected-error`.

`complete-with-context` and `stream-with-context` are compatibility helpers
that retry completion/stream establishment; mid-stream errors are surfaced
without automatic replay. Single-attempt helpers are `complete-once-with-context`,
`stream-once-with-context`, and `stream-v2-once-with-context`; they validate
response/stream types and apply timeout/error mapping without retry scheduling.
The agent runtime uses single-attempt helpers so durable attempt/retry records
remain the source of truth.

#### Deterministic fake provider

`fake-provider` implements the protocol with scripted behaviors and no network
access:

- Completion behaviors: success strings, prebuilt `completion-response`
  objects, condition objects, or plists with `:content`, `:content-blocks`,
  `:finish-reason`, `:usage`, `:model`, `:delay`, `:tool-calls`, `:empty-response`,
  `:malformed-data`, and error keys (`:error`, `:kind`, `:status`, `:message`,
  `:cause`, `:retry-after`, `:code`, `:request-id`). When tool calls are present
  without an explicit finish reason, `:tool-calls` is used.
- Stream behaviors: strings, condition objects, or plists with `:deltas`,
  explicit `:events` (tagged plists or `stream-event` objects), `:timings`,
  `:tool-call-deltas`, `:empty-response`, `:finish-reason`, `:usage`, `:delay`,
  `:chunk-delay`, setup error keys, optional `:mid-error` after `:after` events,
  `:partial-disconnect` (T with `:after` or event count), `:malformed-data`,
  `:cancel-after` (signals `llm-stream-cancelled` after N events),
  `:stream-stall`/`:stall-after`/`:stall-delay`, and `:request-id`.
- The last scripted behavior repeats after the script is exhausted.
- `fake-provider-calls` returns chronological call records
  (`:operation`/`:request`); `fake-provider-clear-calls` resets the log.

#### Recording and replay providers

- `recording-provider` wraps a provider and records complete/stream calls as
  serializable data: operation, request (including content blocks),
  response/error, stream events (including v2 blocks, timing metadata, and
  finish errors), and structured provider error metadata. Mid-stream failures
  record their partial event list and `:error-phase :stream` so replay can
  reproduce the failure at the same position.
- `replay-provider` (`make-replay-provider` from fixture/calls, rewind/remaining)
  replays recorded calls after exact request-data comparison, reconstructs
  v2 events/blocks/usage/timings, and surfaces setup or mid-stream errors with
  preserved kind/code/request-id/status/retry-after metadata. Replay state is
  owned by the provider instance; no global state is used.

#### Credential policy

The LLM abstraction contains no credentials and no hardcoded API keys. M13
concrete providers accept only `credential-reference` objects in
configuration:

- `environment-credential-reference` names an environment variable;
- `named-credential-reference` addresses an explicit local credential
  provider entry;
- `resolve-credential` resolves the reference through an injected
  `credential-provider` (`environment-credential-provider` with injectable
  `getenv-function`, or `memory-credential-provider` for tests/applications)
  and returns a non-empty string or signals `credential-not-found` (an
  authentication provider error with only the safe reference label);
- raw secret strings in `:credential-reference` are rejected without echoing the
  value, and environment reference variable names are validated.

Secrets are resolved per operation, held only transiently in the request/stream
(cleared on close/cancel), passed to curl through stdin config rather than argv,
and never included in `provider-config-summary`, provider diagnostics, condition
messages, or logs. Response/transport error text is redacted against the
resolved secret before it becomes a provider error; custom auth-like headers
(`Authorization`, `Cookie`, API-key/token/secret names) are rejected in favor
of credential references. The fake provider needs no credentials.

### Concrete providers and credential resolution

`ailh-providers` depends on the kernel, shared IR, JSON, transport, and
LLM systems but is independent of the tool execution system and the agent
runtime. `ailh-agent` does not depend on concrete providers;
applications install providers in a context registry and the agent resolves
them by id, preserving the provider-agnostic agent loop.

#### HTTP transport

`ailh-transport` owns the shared `http-transport` boundary exposing
`http-transport-send` (buffered) and `http-transport-open-stream` (headers
parsed before body lines are consumed), plus shared credential/secret
redaction helpers (`redact-secret`/`redact-secrets`). `ailh-llm-providers`
imports these symbols directly and keeps a provider-specific
`make-http-request` wrapper that maps validation failures to
`invalid-provider-config`; built-in web tools, MCP/LSP integrations, and OTLP
export use the shared transport directly without importing provider packages.
The default `curl-http-transport` invokes a configured
curl executable (default `/usr/bin/curl`) as an isolated subprocess:

- request method/URL/headers/body are passed through curl's stdin config
  (`--config -`), avoiding credentials in process arguments; headers reject
  control characters and invalid URLs/methods fail closed;
- request bodies and stderr live in a private `0700` temporary directory
  created per request and removed on close/error; body files are created `0600`;
- a reader thread turns curl stdout lines into a mutex-protected queue; status
  line, headers, `1xx` interim responses, and body lines are parsed fail-closed;
- wall-clock idle and total timeouts terminate the curl process and map to
  `provider-timeout-error` with `:idle-timeout`/`:total-timeout` codes;
  `llm-stream-cancel` terminates curl and unblocks pending reads;
- curl exit codes map to structured HTTP transport kinds (timeout, connection,
  TLS, protocol/empty-reply, partial transfer, invalid URL, curl error), and
  provider adapters map them to canonical provider conditions:
  timeout → `provider-timeout-error`, protocol/malformed empty response →
  `provider-response-error` (`:malformed-response`), connection/partial
  transfer → `provider-transient-error`, invalid URL →
  `provider-invalid-request-error`, TLS/unavailable transport →
  `provider-unexpected-error`.

`http-transport-error` carries kind/exit-code/url/message; provider error
messages are redacted/truncated before reaching callers.

#### Declarative configuration and provider selection

`make-provider-from-config` accepts an even-length plist whose `:kind` is
`:deepseek` (also aliases `:deepseek-messages`) or `:openai-compatible` (also
`:openai`/`:openai-chat`). Unknown keys and unsupported per-kind options fail
closed. Configuration supports `:id`, `:base-url`, `:endpoint`, `:model`,
credential selection (`:credential-reference`, `:credential-env`, or
`:credential-name`), injected `:credential-provider`/`:transport`/
`:diagnostics`, `:headers`, attribution headers (`:attribution-headers` or
`:app-name`/`:app-url`), `:timeout`/`:idle-timeout`, advisory
`:model-capabilities` (also accepted in `:provider/deepseek` and
`:provider/openai-compatible` plugin-row config), `:auth-header-name`/`:auth-prefix`, and
`:default-max-tokens`; OpenAI-compatible also accepts
`:include-stream-usage`, DeepSeek accepts `:api-version`.

`install-provider-from-config` installs a provider into the context provider
registry (`ailh-llm`), using the context's credential provider and
diagnostics sink unless overridden; subsequent `resolve-provider` /
`complete-with-context` / `stream-with-context` calls select the provider by
id with no global state. Provider summaries and diagnostics expose only the
credential reference description, header names, model id, timeout, and
availability boolean.

#### DeepSeek Messages adapter

`deepseek-provider` targets DeepSeek's Anthropic-compatible Messages API
(default base URL `https://api.deepseek.com/anthropic`, endpoint
`/v1/messages`, model `deepseek-chat`, `x-api-key` auth, and
`anthropic-version: 2023-06-01`; overridable through config). It:

- encodes system/developer messages into the top-level `system` string,
  user/assistant turns plus grouped `tool_result` blocks for consecutive tool
  messages, and `tool-definition` metadata as Anthropic `tools` with
  `input_schema` JSON Schema generated from parameters (lowercase wire names,
  types, descriptions, defaults, required list);
- decodes non-stream responses into assistant content blocks (`text`,
  `thinking`/reasoning, `tool_use` with validated JSON object arguments mapped
  to parameter-symbol property lists), validates stop reasons
  (`end_turn`/`stop_sequence`/`refusal`/`pause_turn` → `:stop`, `tool_use` →
  `:tool-calls`, `max_tokens` → `:max-tokens`, unknown → malformed response),
  and maps usage;
- translates SSE events (`message_start`, `content_block_start/delta/stop`,
  `message_delta`, `message_stop`, `ping`, `error`) into native v2 block/text/
  reasoning/tool-call-delta/usage/finish events, assembling streamed
  `input_json_delta` tool arguments at block stop and failing closed on
  malformed JSON/tool arguments, open blocks at stop, unknown event/stop
  reasons, incomplete streams (transient `:incomplete-stream`), and structured
  SSE error events;
- emits ordinary HTTP errors through the shared status/error mapper with
  request-id extraction, numeric/HTTP-date `retry-after` parsing, body error
  message/code extraction, 413 and message/code-pattern context-overflow
  classification, and redacted messages.

#### OpenAI-compatible adapter

`openai-compatible-provider` targets chat-completions gateways and
self-hosted endpoints (configurable base URL/endpoint/model/auth/custom headers;
default `https://api.openai.com/v1`, `/chat/completions`, `gpt-4o-mini`,
`Authorization: Bearer`). It:

- converts system/developer/user/assistant/tool messages, assistant tool calls
  with JSON-encoded arguments, and tools as
  `{"type":"function","function":{name,description,parameters}}`;
- optionally sends `stream_options: {"include_usage": true}` for streaming
  (configurable via `:include-stream-usage`);
- decodes non-stream responses including `content` strings/parts,
  `reasoning_content`/`reasoning`, multiple `tool_calls` with JSON argument
  validation, finish reason mapping (`stop`, `tool_calls`/`function_call`,
  `length`, `content_filter`, null derivation), and usage;
- translates SSE chunks (`delta.content`, `delta.reasoning_content`,
  indexed `delta.tool_calls` fragments, finish-reason chunks, usage chunks,
  `[DONE]`, and error objects) into native v2 events, closing content blocks
  before tool blocks, finalizing all tool calls in creation order, supporting
  multiple indexed tool calls, and failing closed on malformed chunks/
  arguments, incomplete streams without `[DONE]`, or provider errors.

#### Capabilities, attribution, and diagnostics

`model-capability` records advisory model/context/output/streaming/tools/
reasoning/images/files metadata and optional metadata plist.
`deepseek-default-model-capabilities` provides an advisory catalog;
`provider-model-capabilities` returns a fresh list and
`provider-model-capability` looks up by model id. Capabilities never change
wire payloads.

`make-attribution-headers` produces safe `X-Title`/`HTTP-Referer` headers from
app name/URL; explicit attribution/custom headers are validated and auth-like
names rejected. Every provider request includes a default `User-Agent`,
provider API-version headers, auth header derived from the resolved secret, and
`Accept` (`application/json` or `text/event-stream`).

`provider-diagnostics` emits structured events to an injected diagnostics sink
(debug request/model/endpoint, info HTTP response status, warn HTTP/transport/
stream errors with status/code/request-id and redacted message) without
blocking or leaking secrets. `provider-config-summary` returns a safe plist,
and `provider-credential-available-p` checks resolvability without returning or
logging the secret.

#### Adapter tests and live E2E policy

The `:ailh-llm-providers` FiveAM suite runs deterministic local tests with
an `sb-bsd-sockets` mock HTTP/SSE server (`127.0.0.1:0`) covering JSON codec,
credential providers/redaction, config/context selection, diagnostics, wire
payloads, tool calls, rate limit/retry-after, context overflow, malformed/
incomplete streams, idle/total timeouts, cancellation, and transport failures.
Live DeepSeek and OpenAI-compatible E2E tests are skipped unless both
`AILISP_HARNESS_LIVE_E2E=1` and the corresponding provider API key
(`DEEPSEEK_API_KEY`/`OPENAI_API_KEY`) are present; keyless runs are
deterministic and make no external requests.

### Tools and guarded execution

The `ailh-tools` system separates descriptive tool definitions from
execution, and routes every call through one centralized guarded pipeline.
Permissions, hooks, guards, sandbox policy, approval, cancellation, timeout, and
output projection are layered without changing the model-facing call protocol.

#### Tool calls

`tool-call` (defined in the shared `ailh-ir` package and imported by
`ailh-tools`) represents a model-requested invocation:

- `tool-call-id`: non-empty correlation string;
- `tool-call-name`: non-nil symbol identifying the tool;
- `tool-call-arguments`: property list with non-nil symbol keys (copied).

Invalid values signal `invalid-tool-call`.

#### Tool parameters and definitions

- `tool-parameter` declares `name`, `type` (Common Lisp type specifier,
  default `T`), `description`, `required-p`, and optional `default` with
  `default-supplied-p`. Invalid declarations signal
  `invalid-tool-parameter`; a default that fails its declared type is rejected.
- `tool-definition` holds `id`, `description`, and a list of unique
  `tool-parameter` objects. M11 extends it with `output-type` (default `T`),
  `output-validator`, `content-projector`, `timeout` (NIL or positive real),
  `host-mode` (`:in-process`, `:process`, or `:remote`), `concurrency-safety`
  (`:exclusive` default or `:parallel-safe`), and `side-effect-p`. Definitions
  contain **no executable code** and signal `invalid-tool-definition` when
  malformed.
- `tool-definition-find-parameter` looks up a parameter by name.
- `validate-tool-arguments` checks that arguments form a proper property list,
  rejects non-symbol/duplicate/unknown keys, enforces required parameters and
  parameter types, applies defaults, and returns a normalized plist ordered by
  the definition's parameters. Failures signal `invalid-tool-arguments` with
  tool id, original arguments, and reason.
- `validate-tool-output` enforces `output-type` and calls the optional output
  validator; failures signal `invalid-tool-output` fail-closed.
  `project-tool-output` validates then applies `content-projector` to produce
  model-visible string content (strings pass through unchanged by default).

#### Definition registry

`tool-registry` stores definitions by id in registration order
(`make-tool-registry`, `tool-registry-register`, `tool-registry-find`,
`tool-registry-remove`, `tool-registry-definitions`, `tool-registry-ids`).
Registering a duplicate id signals `duplicate-tool`. The registry never
executes tools. `tool-definition` also adapts to the shared definition
descriptor via `ailh-definition-registry:definition-descriptor-of` (kind
`:tool`, schema `:tool-definition-v1`).

#### Execution context and executor

- `tool-execution-context` (in `execution-context.lisp`) carries an optional
  kernel `context`, the `tool-definition` used for per-call validation, the
  active `tool-permission` bound by the pipeline, an optional observer, and
  M11 fields `sandbox-policy`, `sandbox-backend`, `sandbox-enforcement`,
  `cancellation-token`, and `timeout`. `tool-cancellation-requested-p` is the
  cooperative cancellation generic (`NIL`, a function token, or the agent's
  `cancellation-token` specialized method); `tool-execution-cancelled-p`
  evaluates it fail-closed.
- `tool-executor` maps tool ids to handler functions independently of the
  definition registry (`make-tool-executor`, `tool-executor-register`,
  `tool-executor-find`, `tool-executor-unregister`, `tool-executor-ids`).
  `make-tool-executor :handlers` accepts a plist of ids to function designators.
  Duplicate handlers signal `duplicate-tool-handler`; malformed or non-callable
  handlers signal `invalid-tool-handler`.
- `tool-executor` configures the centralized pipeline with `:pre-execute-hooks`,
  `:guards`, `:approval-hook`, `:approval-policy` (`:ask` default or `:never`),
  `:sandbox-policy`, `:sandbox-backend`, `:timeout`, `:max-attempts` (default
  1), and `:retry-p`. Setter/accessor functions are exported for hooks, guards,
  approval policy, sandbox pair, timeout, max attempts, retry predicate, and
  deterministic metrics (`tool-executor-metrics`,
  `tool-executor-reset-metrics`). When a sandbox policy is configured without a
  backend, `make-platform-sandbox-backend` selects a host backend.
- The permission registry and approval hook API are unchanged
  (`tool-executor-register-permission`, `tool-executor-find-permission`,
  `tool-executor-remove-permission`, `tool-executor-permissions`,
  `tool-executor-approval-hook`, `tool-executor-set-approval-hook`). Duplicate
  permissions signal `duplicate-tool-permission`; invalid hooks signal
  `invalid-tool-approval-hook`.
- `execute-tool-call (executor tool-call execution-context)` is the stable
  execution entry point and delegates to `execute-tool-pipeline`, recording
  deterministic metrics for executions, successes, errors, denials,
  cancellations, timeouts, unknown outcomes, and retries.
- `freeze-tool-arguments` deep-copies/freezes property-list arguments (including
  nested lists, strings, and vectors), and `tool-arguments-digest` returns a
  deterministic FNV-1a digest over their readable representation.

#### Centralized execution pipeline

`execute-tool-pipeline` enforces this order for every tool call:

1. Resolves the handler for `tool-call-name` (missing signals
   `unknown-tool-handler`) and validates/normalizes arguments against the
   execution-context definition when present.
2. Saves the execution-context permission/sandbox/timeout slots and binds the
   call's permission for the duration of execution, restoring prior values with
   `unwind-protect` on success or error.
3. Runs pre-execute waterfall hooks with an info plist (`:tool-call`,
   `:definition`, `:permission`, `:arguments`, `:execution-context`,
   `:hook-index`). A hook returns NIL to continue or a plist with replacement
   `:arguments` (revalidated and re-frozen before the next hook/approval) or
   `:deny` plus optional `:reason` to emit a guard audit event and signal
   `tool-guard-denied`. Hook failures/invalid returns signal
   `invalid-tool-pipeline` fail-closed.
4. Calls the unified `ailh-security:authorize-security-request` entry with a
   `security-decision-pipeline`. Authorization produces the permission audit
   observer event through an after-authorization callback, then monotonic
   deny-only governance hooks run in order (each guard receives frozen
   arguments, attempts, and correlation id). Guard denial emits a guard event
   and stops later hooks/approval with `tool-guard-denied`.
5. Resolves the active sandbox policy/backend as the next governance hook
   constraint. With no policy, no sandbox event is emitted; `:danger-full-access`
   reports `:level :none`; an available backend emits an allowed sandbox event
   with its enforcement plist; a missing or unavailable backend emits an
   allowed-p NIL sandbox event and signals `sandbox-unavailable` before approval
   or handler execution.
6. Resolves one-shot approval through the same entry for permissions with
   `requires-approval-p` or a `:require-approval` decision. `:ask` emits
   `approval-request` through the tool approval bridge, invokes the hook at most
   once with frozen arguments, and emits `approval-decision`; a missing hook,
   denial, timeout/error, or `:never` policy signals `tool-approval-denied`
   without invoking the handler. Approval is never retried with handler attempts.
7. The decision result carries the final allowed/denied decision, merged
   obligations, correlation id, and audit record. Tool timeout obligations are
   applied to the effective handler timeout; policy/guard/approval denials map
   to their existing conditions and observer events.
8. Emits the side-effect intent observer event with frozen arguments and
   correlation id, then invokes the handler with a fresh deep copy so later
   handler mutations cannot affect audit facts or approval decisions.
9. Wraps handler execution with cooperative cancellation checks, effective
   timeout (`min` of executor, definition, and execution-context timeouts,
   enforced through the platform timeout adapter), retries (`max-attempts` plus
   `retry-p`), and unknown-outcome semantics. Security conditions
   (`tool-approval-denied`, `tool-permission-denied`, `tool-guard-denied`,
   `sandbox-denied`, `sandbox-unavailable`, `tool-outcome-unknown`) are
   re-signaled directly; other failures after a side-effecting definition,
   medium/high-risk permission, or process host mode signal
   `tool-outcome-unknown` carrying the original cause.
10. Validates/projects the output through the definition when present, or
    formats non-string results; returns model-visible string content.

Observer events are ordered `:permission` → `:guard` → `:sandbox` →
`:approval-request` → `:approval-decision` → `:side-effect-intent`; the agent
maps them to durable session events. Audit/event arguments are always deep
copies of the frozen executed arguments.

#### Tool permissions

`tool-permission` is an explicit capability declaration keyed by tool id,
constructed with `make-tool-permission`:

- `filesystem-read-roots` and `filesystem-write-roots` — lists of existing
  absolute directories, canonicalized with `truename`;
- `process-executables` — list of existing absolute non-directory paths whose
  canonical names form the executable allowlist;
- `process-working-directories` — list of existing absolute canonical
  directories allowed as process working directories;
- `risk-level` — `:low` (default), `:medium`, or `:high`;
- `requires-approval-p` — explicit approval flag; effective approval is true
  when the flag is true or `risk-level` is `:high`.

Invalid ids, risk levels, flags, relative/missing roots, missing executables,
or directory-as-executable declarations signal `invalid-tool-permission`.
Empty capability lists deny the corresponding capability.

#### Approval hooks

`approval-request` carries the `tool-call`, optional `tool-definition`,
`tool-permission`, validated frozen argument plist, and
`tool-execution-context`. `approval-hook` defines the
`request-tool-approval (hook request)` generic protocol. Built-in
implementations are `function-approval-hook` (wrapping a function or fbound
symbol via `make-function-approval-hook`), `allow-all-approver`, and
`deny-all-approver`. A hook returns true to approve, or `(values nil reason)`
to deny; the denial reason is attached to `tool-approval-denied`. External
policy stores or UIs can subclass `approval-hook` without changing executor
callers. M11 adds `:ask` (callback at most once) and `:never` (fail closed
without asking) approval policies.

#### Sandbox policy and backends

- `sandbox-policy` (constructed with `make-sandbox-policy`) carries `mode`
  (`:read-only`, `:workspace-write`, or `:danger-full-access`), canonical
  existing absolute `workspace-roots` and read-only `additional-roots`, and
  `allow-network-p`. `sandbox-policy-summary` yields a deterministic serializable
  plist.
- `sandbox-authorize-path` enforces `:read` under workspace+additional roots
  and `:write` under workspace roots in `:workspace-write` mode, denies writes
  in `:read-only`, and bypasses root checks in `:danger-full-access`; denials
  signal `sandbox-denied`. Boundary path authorization applies both the
  permission roots and the active sandbox policy.
- `sandbox-backend` defines generics `sandbox-backend-name`,
  `sandbox-backend-available-p`, `sandbox-backend-enforcement`, and
  `sandbox-backend-wrap-command`, which returns
  `(values wrapped-program wrapped-arguments enforcement)`. Enforcement plists
  report `:level` (`:full`, `:partial`, or `:none`), `:mechanism`, and
  `:available-p`.
- Built-in backends: `unavailable-sandbox-backend` (always fails closed),
  `macos-seatbelt-sandbox-backend` (wraps commands with `sandbox-exec -p`
  profiles), `linux-bwrap-sandbox-backend` (binds roots in bubblewrap),
  `linux-landlock-sandbox-backend` (requires an external helper executable),
  and `windows-restricted-token-sandbox-backend` (currently unavailable
  stub). `make-platform-sandbox-backend` selects Seatbelt on `:darwin`, bwrap or
  Landlock on `:linux`, the Windows stub on `:windows`, or an unavailable
  backend elsewhere. Unavailable mechanisms always report `:none` and fail
  closed.

#### Filesystem boundary

`boundaries.lisp` provides helpers that use the execution context's active
permission and sandbox policy and signal `tool-permission-denied`,
`sandbox-denied`, or `sandbox-unavailable` with structured readers when
authorization fails:

- `authorize-tool-path (execution-context path mode)` supports `:read` and
  `:write`. It rejects missing active permissions, non-string/non-pathname
  values, NUL characters, and relative paths. Existing targets resolve through
  `truename` so symlinks and `..` traversal are checked at their canonical
  destination. For new write targets the file name and an existing canonical
  parent directory are required, and the target is merged into the canonical
  parent. The canonical target must be under a canonical root from the
  matching read/write roots by directory-component prefix and must satisfy the
  active sandbox policy when present.
- `read-tool-file` authorizes `:read`, requires the target to name a regular
  file, and returns UTF-8 content.
- `write-tool-file` authorizes `:write`, validates string content and
  `:if-exists` (`:error` default, `:supersede`, `:append`), requires a file
  name, writes UTF-8, and returns the canonical pathname.

#### Process boundary

`run-tool-process (execution-context program arguments &key directory environment timeout)`:

- requires an active permission and an absolute `program` whose canonical
  `truename` is a regular file exactly matching a `process-executables` entry;
- requires an absolute existing `directory` whose canonical `truename` is under
  a permitted `process-working-directories` root (there is no implicit current
  directory);
- requires `arguments` to be a list of strings without NUL, and runs the
  program directly with a command list and no shell interpretation;
- never inherits the parent environment. When `environment` is omitted or NIL,
  only `((:lang . "C"))` is passed; caller-supplied environments must be
  `(keyword . string)` pairs without NUL;
- when a sandbox policy is active and not `:danger-full-access`, requires the
  working directory to be readable under the policy, requires an available
  backend (otherwise signals `sandbox-unavailable` fail-closed), and wraps the
  command through `sandbox-backend-wrap-command`;
- enforces effective timeout (`timeout` argument or execution-context timeout)
  and cooperative cancellation. The child is launched through
  `run-host-program` (native adapter: `sb-ext:run-program :wait nil`), output is
  captured through private temporary files, cancellation/timeout kills
  descendants and the child process tree (best-effort `/bin/ps` discovery via
  `platform-process-kill` TERM then KILL), and temporary files are cleaned up.
  Adapters without program support use the UIOP fallback without
  cancellation/timeout process wrappers;
- returns `tool-process-result` with exit code, stdout, and stderr; launch
  failures or malformed process requests signal `tool-process-error`.
  Nonzero exit codes are returned in the result rather than raised.

These are still application-layer policies for in-process handlers: handlers
must call the helpers for filesystem/process enforcement, OS sandbox backends
cover only wrapped child processes, and no CPU/memory/file-descriptor/output
resource limits are enforced.

### Agent runtime and event log

The `ailh-agent` system implements a bounded, tool-calling agent runtime
on top of the LLM provider abstraction and tool protocol. Since M8, an
append-only `session-log` is the source of truth for model-visible history
and trace state; `conversation` and `agent-trace-log` are compatibility views
over the log.

#### Conversation compatibility view

`conversation` is an append-only message history owned by an agent:

- `make-conversation` accepts initial `:messages` and an optional
  `:system-prompt` prepended as a `:system` message;
- `conversation-append-message` / `conversation-append-messages` append
  validated `message` objects;
- `conversation-messages` returns a fresh chronological list;
  `conversation-length` and `conversation-last-message` inspect state.

Standalone conversations retain a local message cache. When an agent attaches
a session log, the cache is cleared and `conversation-messages` derives from
`session-log-model-messages`; appending to the conversation appends a
`:message` event to the log.

#### Session event model

`session-event` is the serializable base class for all runtime facts. Common
readers are `session-event-type`, `session-event-sequence`,
`session-event-turn`, and `session-event-step`. Concrete event types:

- boundaries: `turn-start-event`, `turn-end-event`, `step-start-event`,
  `step-end-event`;
- model-visible messages: `message-event` with delivery `:normal`, `:inject`,
  `:steer`, or `:followup` (messages support `:system`, `:developer`, `:user`,
  `:assistant`, and `:tool` roles);
- per-step tool schema: `tool-schema-snapshot-event`;
- assistant attempts and streams: `assistant-attempt-start-event`,
  `assistant-attempt-end-event`, `assistant-stream-event` (raw stream
  chunks may be legacy text/finish events or v2 block/delta/usage/finish events
  with timing metadata);
- tool pipeline: `tool-call-event`, `permission-event` (with `outcome`
  `:allowed`/`:denied`), `tool-guard-event` (guard, allowed-p, reason,
  frozen arguments), `sandbox-event` (mode, backend, enforcement, allowed-p,
  reason, policy summary, arguments), `approval-event`,
  `tool-intent-event`, `tool-result-event` (with outcome `:completed`,
  `:error`, `:denied`, `:cancelled`, or `:unknown`);
- retry/interruption/closing: `retry-event`, `interruption-event`,
  `closer-event`;
- context governance: `compaction-event` (log-only summary ranges and pruned
  tool-result sequence lists), `artifact-event` (opaque locator, digest,
  size, kind, optional source sequence), and `instruction-event` (sourced
  developer/system instruction message with superseded instruction sequences).

Attempt/retry/interruption/tool-pipeline/compaction/artifact events are not
model-visible messages directly. `message-event`s, active
`instruction-event` messages, and `tool-result-event` observations project
into model history; compaction events replace a recorded event range with their
summary message at the range start, and pruned tool results project bounded
placeholder observations while original facts remain in the log. Successful
assistant attempts additionally append a `message-event` carrying the
assistant message; failed or cancelled attempts never do.

#### Session log and projections

`session-log` stores events in order, assigns contiguous 1-based sequence
numbers on append, and validates event boundaries. `session-log-freeze` runs
validation before rejecting later appends with `session-log-frozen`.
`session-log-events` returns a fresh chronological list.

- `session-log-model-messages` derives chronological `message` history from
  message/instruction events and tool results, applying compaction summaries,
  superseded instruction filtering, and pruned tool-result placeholders.
- `session-log-conversation` returns a fresh standalone conversation view.
- `session-log-project-trace` projects model/tool steps into a fresh
  `agent-trace-log`; `session-log-recover` closes unmatched tools, steps, and
  turns with `:unknown` results and closers instead of re-executing side
  effects.
- `replay-session-log` returns a `session-log-replay` containing derived
  conversation and trace views.
- `encode-session-event`/`decode-session-event` and
  `encode-session-log`/`decode-session-log` in `ailh-session` provide
  safe S-expression round trips for all runtime and context events; decoded
  conditions become `session-replayed-condition` metadata. The registered
  descriptors and codecs live in `ailh-agent-codec` (`src/agent/codec/`);
  session keeps the public error boundary and validates decoded condition
  metadata.
- `session-log-compaction-state` derives compaction count, active summary, and
  pruned tool-result count from compaction events (or preserves explicit
  `:compaction-state` metadata for compatibility).

#### Agent configuration

`agent` (created with `make-agent`) holds:

- `context`, `provider-id`, and `model` — provider resolution and per-attempt
  completion/streaming calls use `complete-once-with-context` or
  `stream-once-with-context`;
- `conversation` — `conversation` (or a new one seeded with
  `:system-prompt`), attached to `event-log`;
- `event-log` — `session-log` source of truth, optionally supplied to resume;
- `tool-registry` and `tool-executor` — tool definitions and execution handlers;
- `trace` — event-backed `agent-trace-log`;
- `inbox` (`agent-inbox-queue`) — steer/followup control queues;
- `hooks` (`agent-hook-set`) — pre-step, prepare-request, request-error,
  assistant-stream, and turn-stopping callbacks;
- `checkpoint-function` — durable flush callback before model requests and tool
  side effects;
- `context-controller` — optional context
  governance seam for request preparation, overflow recovery, response
  observation, and tool-output projection;
- `streaming-p`, `sleep-function`, and `cancellation-token` — run controls;
- `parallel-tool-execution-p` (default true) — schedule consecutive
  `:parallel-safe` tool calls concurrently on SBCL threads while keeping
  deterministic event/result order; `:exclusive` tools always run sequentially;
- `max-turns` (default 24), `max-context-recoveries` (default 2), `temperature`,
  `max-tokens`, `retry-policy`, and `timeout` — run settings;
- `last-run-state` — the most recent `agent-run-state`.

Invalid settings signal `invalid-agent-configuration`. Resuming with an
existing event log and a non-empty conversation requires message equivalence.
`agent-inject-message` logs an injected user message immediately;
`agent-steer-message` and `agent-followup-message` enqueue messages;
`agent-cancel` and `agent-reset-cancellation` manage cooperative cancellation.

#### Explicit turn/step state machine

`run-agent (agent &key max-turns hooks cancellation-token)` enforces the
reentrancy guard and drives an explicit `agent-run-state` through phases
`:idle → :turn-start → :model-step → :tool-step → :turn-end` and terminal
`:completed`, `:max-turns`, `:cancelled`, or `:error`.

AP4-05 exposes loop construction/execution through the `:core/agent-loop`
plugin (`:agent-loop` service, context key `:ailh-agent/agent-loop`).
`agent-loop-build-runtime` and `agent-loop-run` are CLOS generics; the default
loop builds through `make-agent` and delegates run entry to the stable
`ailh-agent-protocol` generic `agent-runtime-run`. `:core/agent-manager`
injects the active loop and registry services, so alternate loop plugins can
return protocol-only runtimes and mount without changing protocol consumers;
direct `run-agent` remains the fallback when no loop service is installed.

Each bounded turn:

1. Logs `turn-start-event` and drains queued `:steer` messages into message
   events.
2. Calls the `pre-step` hook, builds a request from derived conversation
   history and current tool definitions, calls the `prepare-request` hook, and
   logs a `tool-schema-snapshot-event` plus model `step-start-event`.
3. Reuses that request and schema snapshot for every retry attempt in the step.
   Each attempt logs `assistant-attempt-start-event` then either
   `assistant-attempt-end-event` with response/error/cancellation and stream
   events, or schedules `retry-event` with backoff delay, `retryable-error-p`,
   rate-limit `retry-after`, diagnostics, and the `request-error` hook.
4. On success logs the assistant `message-event` and model `step-end-event`.
   For streaming agents, actual stream events (legacy or v2 block/delta/usage/
   finish chunks) are logged and passed to the `assistant-stream` hook, then
   assembled by `assistant-stream-accumulator` into blocks, tool calls, usage,
   and the assistant response; incomplete streams signal `invalid-stream-event`,
   terminal `:error`/provider errors become durable failed attempts that can be
   retried, and `:aborted`/cancellation ends the run with cancelled attempt/
   step/turn records. For completion agents one text delta and finish are
   projected into equivalent stream events.
5. Executes each tool call as its own tool step. The tool-call event is logged
   before execution; executor observer callbacks append permission outcome,
   guard, sandbox, approval request/decision, and frozen-argument side-effect
   intent events before the handler runs. Consecutive `:parallel-safe` calls
   (when enabled) execute in a SBCL thread batch with buffered audit events
   replayed in deterministic call order; `:exclusive` calls run sequentially.
   Success/error/denied/cancelled/unknown results and `step-end-event` follow;
   tool-execution cancellation is translated into `agent-cancelled` after the
   cancelled tool result and step events are durable.
6. Drains `:followup` messages after a no-tool turn when budget remains and
   continues; otherwise logs `turn-end-event` and calls `turn-stopping`.
7. Stops with `:completed`, `:max-turns`, or `:cancelled`; cancellation checks
   occur at turn/attempt/stream boundaries and append `interruption-event`.
   Provider failures are recorded and re-signaled; tool failures become error
   observations so the model can continue.

`ailh-llm` still exposes `complete-with-context` and
`stream-with-context` as standalone retry conveniences, but the agent runtime
owns retry scheduling so attempts are durable step events.

#### Structured step trace compatibility view

Every trace step is an `agent-step` with `index` (1-based), `turn`, `kind`,
`status` (`:ok`, `:error`, `:cancelled`, or `:unknown`), and optional error
`condition`:

- `model-step` (`:model-call`) carries the request and optional response;
- `tool-step` (`:tool-call`) carries the `tool-call`, raw arguments, and
  observation result.

Event-backed traces derive steps through `session-log-project-trace` on every
read; `agent-trace-add-step` translates manual steps into events. Standalone
traces retain the local vector and `agent-trace-clear` remains supported for
them; event-backed traces are append-only.

#### Run result

`agent-run-result` exposes `final-message`, `stop-reason` (`:completed`,
`:max-turns`, or `:cancelled`), `turns` (completed model steps), and
`last-response`.

### Session persistence and replay

Session is the sole business persistence core in the current early-version
product. M5 introduced snapshot sessions/stores; M8/M9/M22 made the durable
session event log and projections the primary runtime path (generations,
journals, checksums, recovery, queries, fork/export/replay, fixtures). Context
is an independent runtime capability described in the next section, not a
second business persistence model; M33 persistence services are optional
runtime infrastructure for recovery/checkpoints/leases.

The `ailh-session` system captures agent state as immutable snapshots
and persists them behind a pluggable store abstraction. It depends on the agent
runtime and does not alter the agent loop or provider protocol.

#### Session model

- `session` holds a validated safe `id` (non-empty string of at most 128
  ASCII letters, digits, `-`, `_`, or `.`, excluding `.` and `..`), a metadata
  property list, chronological `message` objects, and chronological
  `model-step`/`tool-step` objects.
- `make-session` validates all fields and copies top-level lists; readers
  `session-metadata`, `session-messages`, and `session-steps` return fresh
  lists. `session-message-count` and `session-step-count` report sizes.
- `session-from-agent` snapshots `(agent-conversation agent)` messages and
  `(agent-trace agent)` steps without modifying the agent; later agent activity
  does not mutate the captured session.

#### Recorded plugin composition (AP6-01)

- `src/session/composition.lisp` defines schema-version-1 session metadata
  under `+session-plugin-composition-metadata-key+` (`:plugin-composition`):
  `:schema-version`, `:status` (`:recorded`/`:legacy-unrecorded`), `:plugins`
  (plugin id, version, status, declared service contracts with service ids and
  contract versions), and `:service-providers` (service id, provider plugin id,
  contract version, optional scope/protected flag). `validate-session-plugin-composition`
  rejects malformed/unknown fields, unsupported versions, and duplicate/invalid
  entries; readers normalize deterministically by id.
- `migrate-session-plugin-composition` migrates missing legacy metadata to a
  version-1 `:legacy-unrecorded` record. `session-plugin-composition-report`
  validates/migrates recorded composition and optionally compares it with the
  current host composition: missing recorded plugins/services or incompatible
  major/older contract versions are fatal `:incompatible` mismatches; plugin
  version changes, extra current plugins/services, and provider replacements
  with compatible contracts are non-fatal. `assert-session-plugin-composition-compatible`
  signals `session-plugin-composition-incompatible` with recorded/current/
  mismatches; `invalid-session-plugin-composition` reports malformed metadata.
- Session creation through the control host/agent factory records the current
  composition from the bootstrap-host environment provider
  (`bootstrap-host-plugin-composition`). `open-session-handle` validates stored
  composition and migrates legacy-file writes; `session-backend-import-session`
  / `session-service-import`, `session-fork`/`session-handle-fork`, and
  `session-service-fork` validate/migrate composition, optionally compare
  against a supplied current composition, and fail clearly on incompatible
  input before creating target state. `session-handle-export-data` (and
  Markdown export) validates/migrates composition, includes
  `:plugin-composition` + `:plugin-composition-report` (and a Markdown summary),
  while still allowing export of historical sessions with a non-compatible
  current composition. `replay-session` exposes a composition report via
  `session-replay-plugin-composition-report`; control `:session/replay` asserts
  compatibility with the current host, returns `:plugin-composition` and
  `:plugin-composition-report`, and signals control `:composition-incompatible`
  on failure. `bootstrap-host-plugin-composition` and control
  `:inspect/plugin-composition`/`control-host-plugin-composition` expose the
  same snapshot for inspection/diagnostics.

#### Backends and serialization

- `session-backend` defines the durable session storage contract: opening
  read/write session handles, event append/read, backend ids/existence/deletion,
  and snapshot import (`session-backend-import-session`). Memory and file
  backends implement the shared persistence backend adapter protocol. The
  `:core/session` plugin resolves `:session-backend-provider` (built-in memory
  or file provider plugins), publishes protected `:session-backend` and
  `:session-persistence` services, and exposes a `session-service` facade
  covering import, query, projection, replay, fork, and export while preserving
  session formats and existing direct backend classes.
- `memory-session-backend` keeps per-session event generations and metadata in
  memory and supports snapshot seeding via `make-memory-session-backend :sessions`; it is the single in-memory storage layer for tests and embedded
  runs without filesystem state.
- `file-session-backend` is rooted at an absolute directory. New saves write the
  M9 `<id>/genN.sexp` plus `journal.sexp` format; legacy `<id>.sexp` version-1
  snapshot files remain readable and are replaced by generation storage on
  save. Listing returns sorted ids, file I/O failures are wrapped in
  `session-persistence-error`, missing sessions signal `unknown-session`, and
  malformed content signals `invalid-session-data`.
- The S-expression format includes an explicit version marker and encodes
  messages, tool calls, completion requests/responses, token usage, tool
  definitions/parameters, trace steps, and error condition type/message
  metadata. Reading binds `*read-eval*` to NIL, uses a copied standard
  readtable, rejects empty/trailing data, validates ids/versions/shapes, and
  rejects files whose stored id differs from the requested id.
- Serialized conditions cannot be reconstructed as arbitrary condition classes;
  they become `session-replayed-condition` instances preserving the original
  type name and report text while remaining `error` conditions for trace steps.
- M8 adds `encode-session-event`/`decode-session-event` and
  `encode-session-log`/`decode-session-log` for the agent event model and
  complete logs (including frozen state), using the same safe S-expression
  discipline. Session snapshots remain version 1 message/step S-expression
  codecs for legacy files and codec registration; M9 adds version 2 durable
  event sessions, and the post-R6 cleanup removed the old M5 store facade so
  callers use `session-backend` directly.

#### Replay and inspection

- `restore-session-conversation` returns a fresh `conversation` from session
  messages; `restore-session-trace` clones steps into a fresh `agent-trace-log`
  with chronological indexes.
- `replay-session` returns a `session-replay` containing session id,
  metadata, the restored conversation, the restored trace, and the validated/
  migrated plugin-composition report (`session-replay-plugin-composition-report`).
  Repeated replays are isolated from each other and from the session snapshot.
- `session-summary` returns a deterministic plist of counts (messages, steps,
  model steps, tool steps, error steps, metadata); `describe-session` writes a
  human-readable summary to a stream and returns the session.
- `save-session-with-context`, `load-session-with-context`,
  `persist-agent-session`, and `persist-agent-session-with-context` provide
  convenience integration without coupling the agent loop to persistence.

#### Durable session handles and backends

- `session-backend` is the persistence capability seam. Backends provide
  session ids, existence/delete, query, snapshot import, and low-level
  load/append/sync/materialize operations. A backend tracks active writers so
  only one write handle may own a session at a time; a read handle loads the
  materialized generation (plus valid journal records) into a `session-log`.
- `session-handle` is the per-session durable interface. `open-session-handle`
  accepts `:mode` (`:read` or `:write`), `:metadata`, `:max-pending-events`,
  `:auto-flush`, and `:recover`. Write handles append events in memory and flush
  bounded batches; `session-handle-flush` writes and syncs pending events,
  `session-handle-checkpoint` flushes at a named boundary, and
  `session-handle-materialize` flushes and atomically writes a new immutable
  generation while updating metadata.
- Bounded inspection is available through `session-handle-read-events`
  (`:from`/`:to`/`:after`/`:limit`) and `session-handle-read-event-at`;
  `session-backend-query` filters by session id and metadata, while
  `session-log-search`/`session-handle-search` scan canonical event text.
- `session-fork`/`session-handle-fork` copy events through a cut sequence, run
  `session-log-recover` so incomplete turn/step/tool facts receive synthetic
  closers, record `:forked-from`/`:fork-sequence` lineage, validate/migrate
  plugin composition (optionally against a supplied current composition, with
  `:legacy-unrecorded` migration for legacy sources), and leave the source
  unchanged. `session-lineage` reads that lineage metadata. `session-backend-import-session`
  likewise validates/migrates composition and can record a supplied current
  composition.
- `make-session-checkpoint-function` adapts a handle into the agent
  `checkpoint-function` callback. The agent calls it before each model attempt
  and before a top-level tool side-effect handler, prompting a durable flush.

#### File and memory event storage

- `memory-session-backend` keeps per-session event generations and metadata
  in memory and supports snapshot import; it is useful for tests and embedded
  runs without filesystem state and is the single in-memory storage layer.
- `file-session-backend` stores each session in `<directory>/<session-id>/`:
  immutable `genN.sexp` files hold checked generation snapshots, and
  `journal.sexp` appends checksummed event records after the base generation.
  Materialization writes a temporary file and renames it atomically, syncs
  file/directory state on SBCL, and never rewrites prior generation files. It
  is the single file storage layer; memory and file backends implement the
  same backend contract and expose the shared persistence session adapter
  protocol.
- Journal loading validates checksums and ignores an invalid/torn tail when
  reading. Opening a corrupt session for write truncates the torn tail and
  rewrites valid journal records so subsequent appends continue from a clean
  log. Recovery appends synthetic closers for unmatched tool results, steps,
  and turns rather than re-executing side effects.
- Legacy M5 file snapshots (`<id>.sexp`) remain readable for data
  compatibility and migrate on first write into `<id>/gen1.sexp` plus journal;
  saving replaces the legacy snapshot with generation storage.
  `session-backend-import-session` imports snapshot sessions into a backend
  with duplicate/overwrite semantics; `migrate-session-data` provides the
  adjacent v1-to-v2 migration.

#### Versioned generations and migrations

- `+session-storage-format-version+` is 2. `encode-session-generation` and
  `decode-session-generation` serialize `session-generation` values as
  `(:ailisp-harness-session :version 2 :id ... :metadata ... :generation ... :events (...) [:checksum "..."])`; checksums use deterministic canonical
  printing and FNV-1a 64 over the payload.
- `migrate-session-data` performs adjacent migrations: version 1 snapshots are
  decoded, converted with `session-log-from-snapshot` (interleaving messages
  and model/tool steps into runtime events), and encoded as version 2
  generations. Unsupported versions and non-adjacent jumps signal
  `unsupported-session-version`.

#### Projections, queries, and fixtures

- `session-log-tool-usage` summarizes tool calls/results by tool, including
  ok/error/denied/cancelled/unknown/unresolved counts; `session-log-token-usage`
  sums successful attempt response usage; `session-log-compaction-state` reads
  the reserved compaction metadata key; `project-session-log` and
  `project-session-handle` bundle messages, trace, and usage projections.
- `session-log-search` returns matching event sequence numbers/types/events by
  scanning canonical event encoding; `session-backend-query` returns sorted
  session summaries filtered by id/metadata, including a backend-derived
  `:updated-at` activity timestamp used by CLI session continuation.
- `session-fixture` captures a session log and optional provider fixture,
  serializes deterministically, and supports `save-session-fixture`,
  `load-session-fixture`, `refresh-session-fixture`, and
  `session-fixture-replay`. `make-fixture-replay-provider` builds an LLM replay
  provider from a fixture.
- `ailh-llm` adds `recording-provider`/`replay-provider` and their
  stream counterparts. Recording captures complete/stream requests, responses,
  errors, and stream events as serializable datums; replay validates request
  datums, replays complete responses/errors or stream events, and signals
  canonical mismatch/exhaustion conditions when the script diverges.

### Context governance, prompt assembly, compaction, and artifacts

Context is an independent runtime capability: it assembles prompts/sections,
workspace instructions, token budgets, compaction decisions, and artifacts for
agent runs, consuming session history through explicit runtime seams rather than
owning business persistence. Durable context-related facts are recorded as
session events/projections (for example instruction/compaction/artifact
events).

Pure `ailh-context` depends on kernel, shared IR, LLM, shared content
contracts (`ailh-content`), and `ailh-agent-protocol`; it no longer imports the
concrete `ailh-agent` implementation. The runtime protocol exposes both the
`context-controller` seams and the log/event protocol operations used by
prompt, instruction, compaction, and artifact-event logic. Shared artifact
model, content stores, and spill policy live in `ailh-content`; agent-specific
event/log specializations and `context-governor` live in
`ailh-context-bridge`, which depends on `ailh-content`, `ailh-context`,
`ailh-agent`, `ailh-agent-protocol`, `ailh-kernel`, and `ailh-llm`. AP4-03
exposes context primitives through `:core/prompt-registry`,
`:core/workspace-instructions`, `:core/context-budgets`,
`:core/context-compaction` (`:context-compaction`/`:context-spill`), and
`:core/context-artifacts` services in `ailh-context`; `:core/context` in
`ailh-context-bridge` composes them into `:context-controller`. The prompt
registry plugin attaches the kernel root scope so scoped `:prompt`
contributions apply and unwind; runtime scoped prompt registries copy only
local sections to preserve dynamic root/agent scope resolution, while runtime
composition prefers matching context plugin services and keeps direct
construction fallback for compatibility.

#### Prompt assembly

- `prompt-section` holds a non-nil symbol `name`, static string or
  context-resolved function content, a `cacheable-p` flag, and metadata.
- `prompt-section-registry` preserves registration order and supports
  `prompt-registry-register` (duplicate -> `duplicate-prompt-section`),
  `prompt-registry-replace`, `prompt-registry-retire`, lookup, enumeration, and
  chronological `:replaced`/`:retired` notices.
- `render-prompt-snapshot` / `assemble-prompt` resolve enabled non-empty
  sections for a context into an immutable `prompt-snapshot` carrying ordered
  section records, combined text, notices, and a deterministic digest over
  ordered names, texts, cacheability, metadata, and notices. Changing dynamic
  context content changes the digest; identical inputs produce identical
  cache-safe snapshots. `prompt-snapshot-message` converts snapshot text into a
  system/developer/user message.
- Registries can be installed in a context under `+prompt-registry-context-key+`
  with `install-prompt-registry` and retrieved with `context-prompt-registry`.

#### Workspace instruction chains

- `load-workspace-instruction-chain` walks root-to-target directories within a
  workspace root, reading configured filenames (default `AGENTS.md`,
  `AGENTS.txt`, `AGENTS.lisp`) in deterministic order. Canonical paths and
  symlink targets must remain inside the root; simple filenames are validated
  against traversal.
- Reads are bounded per file and across the chain; truncated content and chains
  are marked. Each `workspace-instruction` records canonical path, name,
  content, digest, size, truncation, and metadata.
- `workspace-instruction-message` creates a sourced `:developer` (or
  configurable) message; `record-instruction-chain` appends durable
  `instruction-event` records. `workspace-instruction-loader` reloads on
  `refresh-workspace-instructions` with digest-based change detection, and
  `sync-workspace-instructions` appends only changed sources with `supersedes`
  links to prior active events plus retirement messages for removed files.
  Projection skips superseded instructions while retaining full log history.

#### Token budgets and metering

- `context-budget` defines a per-model context window, output reserve, and
  pressure/critical thresholds; `context-budget-registry` maps model strings
  to budgets with a default.
- `token-meter` combines conservative character/message/tool overhead
  heuristics (or a custom estimator) with provider usage anchors recorded by
  `token-meter-record-usage`. Calibration ratios are clamped to at least 1.0
  so anchors never make estimates less conservative, and anchors are bounded.
- `estimate-text-tokens`, `estimate-message-tokens`,
  `estimate-tool-definition-tokens`, and `estimate-request-tokens` produce
  deterministic estimates. `token-meter-pressure` /
  `context-budget-pressure` return `:normal`, `:elevated`, or `:critical`
  levels with ratio, estimated tokens, available tokens, and thresholds.

#### Artifacts, content stores, and spill policy

Artifact, content-store, spill-policy, and attachment contracts are owned by
the independent `ailh-content` system (`src/content/`) so they do not depend on
session, agent, or control internals. `ailh-context` owns only
`artifact-to-event`, which calls the `ailh-agent-protocol` artifact-event
factory.

- Shared contracts in `src/content/contracts.lisp` define safe content ids,
  media-type tokens, 16-character hexadecimal digests, `artifact://` and
  `attachment://` locator parsing/validation, and canonical locator
  constructors. `content-digest` provides the deterministic FNV-1a 64-bit hex
  digest used by artifacts.
- `artifact` is immutable metadata with an opaque `artifact://<id>` locator,
  kind, media type, capacity, digest, and metadata; constructor validation
  enforces the identity/locator/media/digest contract. `content-store-put` /
  `content-store-attach` are content-addressed and deterministic; duplicate
  content returns the same artifact in a memory store.
- `content-store` has in-memory and file-backed implementations with
  `content-store-get`, `content-store-exists-p`, and `content-store-delete`.
  File stores write content-addressed files atomically under their directory.
  Missing artifacts signal `artifact-not-found`; content whose digest no longer
  matches its artifact id or cannot be read signals `artifact-corrupt`.
- `spill-policy` controls oversized-content spilling. `spill-content` and
  `spill-tool-output` return an artifact plus retrieval guidance with a
  bounded preview when content exceeds the inline limit; small content stays
  inline. `artifact-retrieval-guidance` documents the opaque locator and
  `content-store-get` retrieval path. Invalid policy/configuration signals
  `invalid-spill-policy`/`invalid-content-store`.
- Attachments share the same identity/media/digest contract in
  `src/content/attachment-store.lisp`. `attachment-store` validates bytes
  against `octet-digest` and metadata against the contract; missing attachments
  signal `attachment-not-found`, while malformed, mismatched, or missing
  persisted metadata/bytes signal `attachment-corrupt`. The former
  `ailh-attachments` package was removed by the post-R6 compatibility cleanup.
- Artifact payloads live in the content store; durable `artifact-event`
  records carry locator/digest/size/kind and optional source sequence so
  references survive replay and file persistence.

#### Log-only compaction and overflow recovery

- `compaction-event` records either a region compaction (`start-sequence`/
  `end-sequence`, summary message) or pruning of tool-result sequences
  (`pruned-sequences`), plus strategy (`:region`, `:prune`, `:overflow`,
  `:manual`), reason, artifact references, and metadata. Prior log events are
  never altered; `session-log-append` validates sequence references, tool-result
  pruning targets, and non-overlapping ranges.
- `compaction-policy` controls retention (`keep-recent-turns`,
  `keep-recent-events`, `keep-recent-tool-results`), pruning enablement,
  summary limits/prefix, and an optional summarizer.
  `summarize-compaction-region` is a generic capability seam with a
  deterministic extractive default that includes message, instruction, tool
  call, tool result, and previous summary lines.
- `compact-region` explicitly compacts a sequence range into a summary message;
  `prune-tool-results` appends a pruning event; `compact-now` forces pruning and
  automatic old-region compaction; `compact-if-needed` acts only on non-normal
  token pressure, pruning first and compacting an old region if pressure
  remains. `request-with-log-messages` rebuilds a request from projected log
  history.
- Context overflow is classified by `context-overflow-kind` /
  `context-overflow-condition-p` for `provider-context-overflow-error`, HTTP 413
  mappings, and message patterns (`context length`, `context window`,
  `context_length_exceeded`, token-limit phrases). Provider errors map
  `:context-overflow` and status 413 to `provider-context-overflow-error`.
- `context-governor` integrates metering, compaction, and spill storage:
  before model requests it runs `compact-if-needed`; after successful responses
  it records token usage anchors; on context overflow it forces `compact-now`
  with `:overflow` strategy and returns a replacement request when history was
  reduced; before logging a tool result it spills oversized observations and
  returns artifact metadata for the agent to append an `artifact-event`.
  Agent runs bound overflow recovery retries with `max-context-recoveries` and
  record zero-delay `retry-event`s for successful context recovery.

#### Context protocol decoupling

`ailh-agent-protocol` owns the minimal event/log protocol used by pure context
logic:

- marker class `agent-runtime-log` and log generics
  `agent-runtime-log-events`, `agent-runtime-log-model-messages`,
  `agent-runtime-log-length`, `agent-runtime-log-frozen-p`, and
  `agent-runtime-log-append`;
- event payload accessors for message, instruction, tool-call, tool-result,
  and compaction events (`agent-runtime-event-*`);
- event factory/append generics `agent-runtime-append-compaction-event`,
  `agent-runtime-append-instruction-event`, and
  `agent-runtime-make-artifact-event`.

`ailh-context-bridge` specializes those generics for the concrete `session-log`
and agent event classes and owns `context-governor`. The package boundary is
enforced by architecture tests: `ailh-context` may depend only on
`ailh-kernel`, `ailh-platform`, `ailh-ir`, `ailh-llm`, `ailh-content`, and
`ailh-agent-protocol`, and never on `ailh-agent` or other concrete runtime
packages. `ailh-content` is independently guarded to depend only on shared
config/kernel/LLM/platform layers and never on session, agent, persistence, or
application packages.

### Skills, workflows, and subagents

The `ailh-orchestration` system depends on kernel, tools, LLM, agent,
and session (session dependency added in M15). It provides subagents,
task/planning/job primitives, and durable orchestration records without
modifying the agent loop; workflow definitions and execution were extracted to
`ailh-workflow` in R4-03 and skills to `ailh-skills` in R4-04. The original M6
capabilities are extended by the M15 section below.

#### Skills

Skill definitions, registries, selection, descriptor loading, and layered
catalogs live in `ailh-skills` (`src/skills/`) after R4-04; the behavior and
public facade documented here are unchanged.

- `skill` holds a non-nil symbol `id`, non-empty `name` and `instructions`,
  a `description`, keyword symbols, and metadata plist. `make-skill` validates
  fields; `skill-keywords`/`skill-metadata` return fresh copies.
- `skill-registry` stores skills by id in registration order with
  `skill-registry-register` (duplicate -> `duplicate-skill`),
  `skill-registry-find`, `skill-registry-remove`, `skill-registry-skills`,
  `skill-registry-ids`, and `resolve-skill` (unknown -> `unknown-skill`).
- Selection is deterministic: `select-skills` lowercases the prompt and scores
  keyword substring matches (weight 2), id substring matches, and name
  substring matches; ties preserve registration order. `select-skill` returns
  the top match or NIL; optional `:limit` must be a positive integer.
- `render-skill-prompt` prefixes a prompt with `Skill: <name>`, instructions,
  and a blank line.
- Loading: `load-skill-file` reads a property-list `skill.sexp` descriptor with
  `*read-eval*` disabled and trailing-data rejection. Accepted keys are `:id`
  (required), `:name`, `:description`, `:keywords`, `:metadata`, and exactly
  one of `:instructions` or `:instructions-file`; instruction files must be
  safe bare filenames resolved next to the descriptor. Malformed descriptors
  signal `invalid-skill-descriptor`; I/O failures signal `skill-load-error`.
  `discover-skill-files` finds immediate-subdirectory `skill.sexp` files sorted
  by namestring; `load-skill-registry` loads and registers skills sorted by id.
- Context helpers: `+skill-registry-context-key+`, `install-skill-registry`,
  and `context-skill-registry` (missing -> `skill-registry-missing`).

#### Workflows

Workflow definitions, sequential execution, and versioned DAG execution live in
`ailh-workflow` (`src/workflow/`) after R4-03; the behavior and public facade
documented here are unchanged.

- `workflow-step` holds `id`, `description`, `prompt` template, optional
  `skill-id`, optional `max-turns`, and metadata. `workflow` holds `id`,
  `description`, a non-empty list of unique steps, optional workflow
  `max-turns`, and metadata; duplicate step ids signal
  `duplicate-workflow-step`. `workflow-registry` supports register/find/
  remove/lists with `duplicate-workflow` on duplicate ids.
- `render-workflow-prompt` substitutes `{{input}}`, `{{previous}}`, and
  `{{step:ID}}` (matching step-id symbol names case-insensitively) from an
  outputs alist; empty/unknown/unclosed placeholders signal
  `invalid-workflow-template`, while invalid argument types signal
  `invalid-workflow-execution`.
- `run-workflow` validates arguments, then runs steps sequentially. For each
  step it renders the prompt, prefixes instructions from the resolved skill
  (explicit `:skill-registry`, else `skill-registry-missing`), calls the
  injected agent factory as `(factory step rendered-prompt)`, appends a `:user`
  message with the rendered prompt, and runs the returned agent with effective
  max-turns `(or step-max-turns workflow-max-turns)` (or agent default when
  both NIL).
- Each step produces a `workflow-step-result` (step, step-id, index, rendered
  prompt, output, agent-run-result, status `:ok`/`:error`, condition). The
  first error stops execution and returns a `workflow-run-result` with stop
  reason `:error`, accumulated step results, previous final output, and the
  error condition; all-success runs return `:completed` with final output.

#### Subagents

- `subagent` specifies `id`, `provider-id`, `model`, optional `system-prompt`,
  `tool-registry`, `tool-executor`, `max-turns` (default 4), `max-tool-calls`
  (default 8; NIL unlimited), `temperature`, `max-tokens`, `retry-policy`, and
  `timeout`; invalid settings signal `invalid-subagent`.
- `make-isolated-subagent-context` creates a fresh `context` containing a new
  provider registry populated with the parent's providers when present; other
  parent entries are not copied and child mutations do not affect the parent.
- `run-subagent` validates arguments, creates a fresh child context (default
  isolated context or explicit `:context-factory (parent subagent)`), wraps the
  subagent tool executor in an internal `budgeted-tool-executor`, creates an
  `agent` with `max-turns`, appends a `:user` task message, and runs it.
  The budgeted executor counts allowed tool calls and signals
  `subagent-budget-exceeded` (kind/limit/used/tool-id) when `max-tool-calls` is
  exceeded; the agent records that as a tool error observation and continues,
  while the result reports `budget-exceeded-p` when tool budget is hit or
  `run-agent` stops at `:max-turns`.
- `subagent-run-result` exposes subagent id, task, status (`:ok`/`:error`),
  condition, agent-run-result, output, stop-reason, turns, tool-call-count,
  budget-exceeded-p, the created agent, and child context. Execution errors are
  captured with status `:error`; invalid call arguments/context factories are
  validated or captured as `invalid-subagent-execution`.
- `run-subagent-tasks` runs a list of task strings sequentially as separate
  isolated invocations with fresh contexts and budgets, returning results in
  order.

### Orchestration: catalogs, durable records, managed subagents, and workflows

#### Generic durable extension events

`extension-event` (agent event model, encoded/decoded by session
serialization) carries a non-nil symbol `kind`, safe serializable `data`
(proper nested lists of symbols/strings/reals/NIL/T), and optional `source`.
Extension events are log-only: they do not contribute model messages, are
skipped by recovery/projections, round-trip deterministically through session
logs/fixtures, and let orchestration subsystems project durable state without
coupling the agent event model to domain classes.

#### Layered skill catalog and lazy loader

Skill catalog/lazy-loader behavior lives in `ailh-skills`
(`src/skills/skill-catalog.lisp`) after R4-04.

`skill-layer` names a directory with priority (standard `:bundled` 0,
`:user` 10, `:local` 20, `:project` 30; unknown 100, explicit override allowed).
`make-skill-catalog` owns a scoped `skill-registry` and layer list;
`skill-catalog-reload` scans layers low-to-high, rejects duplicate ids within a
layer, higher layers override lower ones, records provenance per id, and builds
a deterministic id-sorted local registry while preserving scoped overrides.
`skill-catalog-add-layer`/`remove-layer`/`invalidate` bump a monotonic
visibility revision; reload is explicit after layer edits.

`render-skill-catalog` emits metadata-only model-facing text (id/name/
description/keywords). `inject-skill-catalog` appends a superseding
`instruction-event` sourced `"skill-catalog"` carrying revision/digest/ids
metadata when missing/stale (or forced); `skill-catalog-injected-p` compares
the latest catalog instruction metadata, and
`invalidate-skill-catalog-visibility` bumps revision and injects a fresh
superseding message. The lazy `:skill` tool validates a string id, resolves it
case-insensitively from the catalog (including scoped overrides), and returns
full skill instructions; `install-skill-loader` registers its definition and
`make-skill-loader-executor` creates the handler executor.

#### Durable task DAG

`task-record` stores a non-empty string id, title/description, RFC lifecycle
status (`:created`/`:queued`/`:assigned`/`:running`/`:waiting`/`:paused`/
`:completed`/`:failed`/`:cancelled`/`:blocked`; legacy `:pending`/`:in-progress`
remain accepted), input, assigned-agent id, parent-task id, `blockedBy`
task-id strings, optional owner, `task-result` result, structured error,
budget snapshot, deadline, created-at, advisory write-scope strings, revision,
and metadata. `task-store` targets a session log or write handle and appends
`:task` extension events (`:created`/`:updated`, with optional previous-status/
reason metadata) with flush through handles.

`valid-task-transition-p` and `task-terminal-status-p` enforce the RFC-0003
transition table (terminal `:completed`/`:failed`/`:cancelled` have no outgoing
transitions; no-op same-status updates are allowed). `task-store-update`
enforces transitions, requires a `task-result` when an RFC task completes, and
requires a structured error when a task fails; lifecycle helpers
`task-store-queue`, `task-store-assign`, `task-store-start`, `task-store-wait`,
`task-store-pause`, `task-store-resume`, `task-store-block`,
`task-store-requeue`, `task-store-complete`, `task-store-fail`,
`task-store-cancel`, and `task-store-transition` drive explicit transitions.
`task-result` exposes task-id/status/content/artifacts/metadata with safe
plist round-trips. The scheduler advances RFC tasks through
created→queued→assigned→running and records completion results or structured
failures; legacy tasks retain M35 `:pending`→`:in-progress`→`:completed`/
`:blocked` behavior. Recovery scans all non-terminal task states.

`project-tasks`/`task-projection` fold the last record per id in creation
order. `task-store-create` rejects duplicates, validates blocker existence and
cycles; `task-store-update` requires `:expected-revision` (CAS; stale ->
`task-revision-conflict`) and revalidates references/cycles/revision increment;
`task-store-query` supports status/owner/`:ready-only` (all blockers completed).
Model tools `:task_create`, `:task_update`, `:task_query` validate untrusted
arguments through the tool pipeline and render/create/update/query task state
(including lifecycle fields); `make-task-tool-executor` bundles handlers.

#### Planning, goals, and background jobs

- Todos: `write-todos` appends a durable `todo-write` extension event with
  validated item plists; `project-todos` returns the latest copy. `:todo_write`
  tool/handler wraps this.
- Soft plan mode: `enter-plan-mode`/`exit-plan-mode` append `plan-mode` events;
  `plan-mode-p` / `plan-mode-state` project the latest flag/reason/summary.
  `:exit_plan` tool/handler exits with a summary. Mode is advisory.
- Goals: `set-session-goal`, `continue-session-goal`,
  `complete-session-goal`, `cancel-session-goal` append `goal` events;
  `session-goal` projects current goal status/continuations/last reason/
  summary; `goal-continuation-message` produces a continuation prompt. Goals
  live in the same session log and reject continuation after completion.
- Background jobs: `job-manager` over a log/handle registers jobs with
  callable function, kind, metadata, and bounded output limit; lifecycle
  extension events record `:registered`, `:started`, `:settled` (with error or
  result summary). `background-job` stores status, result, condition, and a
  bounded output ring fed by `job-emit-output`. `job-manager-run-job` runs a
  registered job synchronously to settled state; `job-manager-schedule` adds a
  `job-schedule` with due-at and optional interval; `job-manager-run-due-jobs`
  fires due one-shot schedules and requeues recurring schedules (leaving the
  job registered for the next occurrence). `:job_list`, `:job_status`,
  `:job_run` tools expose host state.

#### Managed subagents: providers, durability, fork, and controls

`subagent-provider`/`local-subagent-provider` expose named providers in a
`subagent-provider-registry`; manager defaults register `:local` (spawn) and
`:fork` (fork) providers. Adapter generics `subagent-provider-open-session`
(prepares durable session state) and `subagent-provider-run` (executes handle)
form the optional interface for external ACP/Codex/Claude/DSH-style adapters.
`subagent-manager` owns the provider registry, a session backend (default
memory), `max-active-subagents`, `max-depth`, default context/scope, and
name/session-id handle maps.

`subagent-manager-spawn` validates name/task/spec/provider, parent lookup,
depth (`> max-depth` -> `subagent-depth-exceeded`), active capacity
(`>= max-active-subagents` -> `subagent-capacity-exceeded`), identifier
uniqueness, live scope, and opens the child session synchronously through the
provider before starting an SBCL worker thread (synchronous fallback otherwise).
Local spawn opens a new write session handle with subagent metadata; local fork
requires a fork provider and source session id and uses `session-fork` to copy
history/lineage into a new child session. Local runs build an agent on the
session log (with system-prompt injection for forked history), checkpoint to the
handle, run with the handle cancellation token, persist `:subagent`
started/settled extension events, flush/close the handle, and return a
`subagent-run-result` extended with name/session-id/depth/forked-p; cancelled
runs settle with status `:cancelled` and `agent-cancelled` condition.

Handles expose status/result/agent/session/scope/token/interrupted metadata;
`subagent-wait` polls until settled and returns the result; `subagent-cancel`
cancels the cooperative token; `subagent-interrupt` sets interrupted and
cancels; `subagent-send-message` appends a durable `:steer`/`:inject`/
`:followup`/`:normal` user message event to the active child log and flushes.
`subagent-manager-find` resolves by name or session id; `subagent-manager-names`
and `subagent-manager-session-ids` preserve spawn order; `subagent-lineage`
exposes fork metadata.

#### Durable workflow runs, cancellation, approval, and resume

Durable workflow runs are implemented in `ailh-workflow` (`src/workflow/`).

`workflow-step` adds optional `output-parser`; `workflow-step-result` adds
`structured-output`; `workflow-run-result` adds `run-id` and
`structured-outputs` alist. `run-workflow` accepts optional `:event-log`
(`session-log` or write `session-handle`), `:run-id`, `:cancellation-token`,
and `:approval-hook`. Run/step lifecycle is recorded as `:workflow` extension
events (`run-started`, `run-resumed`, `step-started`, `step-finished`,
`run-finished`) with status/stop reason/next-step-index/condition text and
structured outputs.

`project-workflow-runs`/`project-workflow-run` deterministically fold events
into run state (status, next unfinished step, step results, structured outputs,
final output). Before each step the loop checks the cancellation token; a
cancel before or during a step records step/run cancellation and returns
`workflow-cancelled`. Approval hooks receive workflow/run/step/index/prompt/
input context and may deny with a reason, producing status `:approval-denied`
and `workflow-approval-denied`. Step errors preserve prior behavior (first
error stops run) while recording durable error events. `resume-workflow`
requires an event log and run id, rejects completed/unknown/mismatched runs,
restores prior successful step results/outputs/structured outputs, appends a
`run-resumed` event, and continues from the projected next step without
rerunning completed steps.

### Application service layer and control/CLI decomposition

M29 turns the control host and CLI into thin transport/UI layers over explicit
services:

- `ailh-services` owns the safe `headless-profile` loader, CLI
  attachment policy, and `application-service`, which wraps a `control-host`,
  optional profile, and runtime. Component objects separate session, agent,
  approval/question, orchestration, management, diagnostics, event, transport,
  and export responsibilities. `application-service-*` delegates preserve the
  existing control-host API behavior while allowing CLI, protocols, and
  embedders to depend on one facade instead of runtime/management/observability
  internals. `ensure-application-service` accepts a service, profile, or control
  host for backward compatibility.
- `ailh-control` keeps `control-host` core state in `host.lisp` and
  moves session, approval/question, agent/run, orchestration, diagnostics, and
  request dispatch code into domain files `host-*.lisp` under `src/control/` while
  retaining public symbols and behavior. R5-04 extracted `ailh-services` and
  `ailh-protocols` into standalone systems and moved `ailh-product-adapter` to
  `src/product-adapter/`; protocol adapters now consume the public application
  service facade only.
- `ailh-cli` has no process-global `*cli-*` dynamic variables. Each
  invocation builds a `cli-context` (options, streams, profile override,
  owned-runtime tracking, TTY/interactive/json flags, on-event callback,
  workspace root) and each interactive/one-shot run builds a `cli-session`
  (context, profile, service, agent/session ids, renderer, cancel state).
  Cancellation handlers capture the explicit cancel state instead of a global.
  CLI handlers and renderers call application service wrappers only; profile and
  attachment code lives in services and CLI imports the public service helpers
  without re-exporting them. R5-06 removes the remaining direct `ailh-control`/kernel/
  foundation imports: `ailh-cli` now depends only on `ailh-services` and
  `ailh-protocols`, its JSON/event envelope helpers delegate to protocols,
  transport/socket/client calls use public service facades, and reports/session
  handlers keep human commands in a separate file.
- `ailh-protocols` control adapters, ACP, and SDK servers accept either
  `:host` or `:service`; adapter requests/follow/cursor tracking go through the
  application service facade. Existing `:host` callers remain compatible.
- R5-06 records the command/query boundary explicitly: `ailh-control` exposes
  disjoint query and command method sets and predicates, host human-command
  registration/dispatch lives in `src/control/host-human-command.lisp`, services
  expose dedicated human-command and control-client/query-command facades, and
  Emacs uses protocol methods plus `protocol-control-default-call` instead of
  control render forms.
- Large modules were split along domain boundaries without changing package
  APIs: MCP config/client/features, LSP config/features, workflow
  definition/run, product runtime/tools, and agent loop steps/turn loop.
- M29 tests cover the facade, service coercion, protocol service construction,
  explicit CLI state/boundary checks, control/service module presence, and
  split-file size limits. `:ailh-services` and the M29 architecture
  checks complement existing control, CLI, Emacs, ACP, and SDK suites. R5-06
  adds architecture guards for the two-system CLI dependency set, absence of
  capability/control/runtime/state references in CLI and Emacs sources, the UI
  package-graph public-facade rule, human-command/report file separation, and
  services/protocol tests for query/command classification and the Emacs
  protocol fallback.

### Model gateway and observability instrumentation

M31 puts a provider-independent `model-gateway` and structured telemetry
context on the critical path of model calls, then propagates correlation through
the agent, tools, integrations, execution, and session events.

#### Telemetry system (`src/foundation/telemetry/`)

- `ailh-telemetry` is loaded before `llm` and depends only on the main
  system and platform. It defines `telemetry-context` (trace, span, parent
  span, correlation, session, agent, run, task, runtime, and request IDs plus
  metadata), child/override propagation, and the public
  `with-telemetry-context` binding macro; the raw `*telemetry-context*` dynamic
  variable is internal.
- Span/metric/log records are validated CLOS objects with safe data-plist
  representations. `telemetry-collector` provides bounded thread-safe
  buffers, drop counters, health, clear/flush/shutdown, and an exporter generic
  protocol; `call-with-telemetry-span`/`with-telemetry-span` bind a child
  context, record status/duration/errors, and preserve multiple values.
- Exporters are optional plugins implementing `initialize-telemetry-exporter`,
  `export-telemetry-spans/metrics/logs`, health, and dispose. The core system
  ships no OTLP dependency.

#### Model gateway and thin providers

- `model-request-context` records request lifecycle/attribution state:
  provider/model selection, attempts, retries, fallbacks, usage/source, cost,
  finish reason, error, duration, streaming metrics, and correlation fields.
- `model-gateway` owns ordered middleware (`model-middleware` and function
  adapters): default request-deadline validation, prompt/cumulative token
  budgets, and telemetry metadata, plus custom middleware. Completion and
  streaming validate provider/model capability bounds when capability metadata
  is present, route through `routing-provider` fallback when applicable, apply
  retry policy, validate response/stream types, and account provider or
  deterministic estimated usage and optional user-configured pricing cost.
- Model capability metadata, provider introspection generics, and routing/
  fallback policy now live in `ailh-llm` (`src/llm/model-capability.lisp`,
  `src/llm/routing.lisp`). `ailh-llm-providers` imports those symbols and keeps
  only concrete HTTP/SSE adapters and provider-specific configuration. Existing
  `complete-*`/`stream-*` context helpers and routing providers delegate to the
  gateway.
- `gateway-complete`, `gateway-stream`, `gateway-stream-v2`, `gateway-health`,
  `gateway-resolve-model`, `gateway-pricing`, `gateway-close`, and
  `install-model-gateway`/`context-model-gateway` form the public gateway API.
  Runtime assembly installs a gateway in its context and uses gateway-backed
  helpers for MCP sampling; gateway diagnostics appear in runtime reports.

#### Correlation and instrumentation

- Agent runs bind a root telemetry context and record run, turn, model-step,
  and tool-step spans plus agent counters; tool execution records
  `tool.execute` spans and `tool.executions` metrics; MCP/LSP requests record
  request spans; browser, computer-use, terminal, worktree, and `run_code`
  operations record execution spans/metrics. Parallel tool workers propagate
  the captured telemetry context and collector into worker threads.
- `session-event` has optional trace/span/correlation slots stamped on append
  from the current telemetry context. `encode-session-event` emits these keys
  only when present, so events outside a telemetry context and existing v1
  fixtures remain byte-compatible; decode restores optional fields.
- Existing session-log OTLP log/trace/metric export is unchanged. The optional
  `src/observability/telemetry-bridge.lisp` adds `otlp-telemetry-exporter`
  implementing the generic telemetry exporter methods over the shared HTTP
  transport for collected spans, metrics, and logs, without adding a provider
  or transport implementation dependency.

#### Boundaries and limitations

- Telemetry remains an in-process bounded recorder with synchronous flush;
  buffers are retained for inspection (callers can clear or shut down), and
  there is no background export daemon/retry queue or persistent trace store.
- Capability metadata is advisory when a provider exposes no capability entry;
  pricing estimates use user-configured rates and are never provider invoices.
  Pre-dispatch cancellation remains enforced by stream guards so existing
  stream-creation behavior is preserved.
- Agent/session correlation fields are attached from the current dynamic
  context; events created before a run (for example initial conversation
  projections) remain uncorrelated. OTLP protobuf/gRPC is still unsupported.

### Unified execution backends and security manager

M32 separates security policy decisions from execution mechanics and puts a
single fail-closed decision point in front of every tool, process, terminal,
browser/computer, and worktree operation.

#### Security Manager (`src/security/`)

- The standalone `ailh-security` system (`src/security/`, extracted in R3-01)
  depends only on kernel and foundation protocols (`ailh-kernel`,
  `ailh-foundation`) and contains no execution backend implementation. It
  defines `security-principal`, `security-request` (action, resource, tool-id,
  permission, sandbox policy, risk level, approval flag, metadata),
  `policy-decision` (`:allow`, `:deny`, `:require-approval`,
  `:allow-with-constraints` plus reason, matched rules, obligations, approval
  flag, audit level), `security-policy`, and thread-safe `security-manager`.
  Execution, tools, orchestration/workflow, agent, and control/runtime declare
  explicit dependencies on this security protocol; reverse imports from security
  to execution/tools/agent/workflow are forbidden by architecture tests.
- `evaluate-policy` combines a baseline decision (high-risk/approval-requiring
  tool calls require approval; other operations allow detailed enforcement to
  proceed) with prioritized policies. Restrictive precedence wins
  (`:deny` > `:require-approval` > `:allow-with-constraints` > `:allow`);
  matched policy ids and obligations are merged, and policies cannot expand
  authorization. `register-policy`/`remove-policy`/`find-policy`,
  `explain-policy-decision`, and `combine-policy-decisions` are public.
- `security-manager` is installed in a kernel context with
  `install-security-manager`/`context-security-manager` and injected into tool
  executors, execution services, and advanced execution bundles. Policies are
  ordinary callbacks returning decisions or decision plists; failed decisions
  signal structured security conditions.
- Unified decision and approval pipeline (`approval.lisp`, `pipeline.lisp`):
  `security-decision-pipeline`/`make-security-decision-pipeline` configures one
  `security-manager`, optional `security-approval-hook`, approval policy
  (`:ask` default, `:never`, or `:defer` for durable waiters), approval timeout,
  ordered governance hooks (`security-governance-hook`), and audit sink.
  `authorize-security-request` is the single entry: it validates optional
  capability tokens, evaluates policy (combining existing decisions when
  supplied), invokes governance hooks until denial, resolves required approval
  (using `:resolved-approval` for durable decisions), collects merged
  obligations, and emits one correlated `security-audit-record`. It returns a
  `security-decision-result` with final/initial decisions, approval state,
  constraints, correlation id, and audit record. Approval hook denial, timeout,
  signaled error, missing hook, and `:never` policy fail closed; governance hook
  errors fail closed after audit recording. Tool pipelines, execution service,
  workflow step/versioned approvals, and control-host approval bridges all route
  through this entry; `evaluate-policy` remains the pure policy-evaluation
  building block for internal capability/selection checks.
- Capability lifecycle (`capability.lisp`): `capability` records id, issuer,
  subject, resource, actions, constraints, issued/expiry timestamps, delegation
  policy, parent/revocation ids, revocation state, revocation policy
  (`:prevent-new` default, `:cancel-active`, or `:terminate-active`), and
  metadata. `issue-capability`, `register-capability`, `find-capability`,
  `list-capabilities`, `revoke-capability` (optionally cascading to descendants
  with a per-call policy override), `delegate-capability` (narrower
  actions/constraints/expiry and bounded `:max-depth`/`:actions` delegation
  policies, inheriting revocation policy), `validate-capability` (subject/
  resource/action, operation/resource-prefix/session/task/agent constraints,
  expiry, revocation, and ancestor revocation/expiry), and
  `effective-capabilities` are supported. `make-capability`, `issue-capability`,
  and `delegate-capability` accept `:session-id`/`:task-id`/`:agent-id`
  convenience keywords that merge into constraints, and `capability-constraint`
  reads bound values. `register-capability-revocation-listener`/
  `unregister-capability-revocation-listener` notify registered callbacks with
  `(capability policy reason)` after revocation state commits. Delegation
  evaluates Security Manager policies for `:capability-delegate` (parent
  principal) and `:capability-grant` (target principal), signaling
  `capability-delegation-denied` with the denying decision. Conditions include
  `capability-invalid`, `capability-denied`, `capability-expired`,
  `capability-revoked`, and `capability-delegation-denied`.

#### Execution core and service (`src/execution/core/`)

- The `ailh-execution-core` package lives in the `ailh-execution-core` system,
  which depends on kernel, foundation, and `ailh-security`. `advanced.lisp`
  defines the advanced execution adapter port: discovery/workspace generics,
  terminal/run-code/browser/computer/worktree operation generics, and the base
  condition hierarchy (`advanced-execution-error` and per-adapter subclasses)
  consumed by builtins without importing concrete adapters. It defines
  `execution-profile` (isolation level
  `:L0`–`:L5`, allowed operations, filesystem/network/process/resource/secret/
  audit policies, default/trusted/restricted-shell/browser-sandbox factories),
  `execution-request`, `execution-result`, and `execution-backend` with
  generic lifecycle and operations (`initialize-backend`, `start-backend`,
  `stop-backend`, `dispose-backend`, `ensure-backend-started`,
  `backend-health`, `backend-capability-descriptor`, `execute`,
  `cancel-execution`, `execution-status`, `terminate-execution`,
  `collect-execution-output`, `cleanup-execution`).
- `function-execution-backend` adapts callback functions to the protocol;
  base `execute` fails closed on missing/denied decisions, profile violations,
  unsupported operations, non-running/disposed/unavailable backends, and all
  backends share the same `execute :around` authorization gate, so a backend
  cannot grant itself permission.
- `execution-service` owns a backend registry, default profile, security
  manager, approval hook/policy/timeout, governance hooks, audit sink, and
  `execution-usage-ledger`. `evaluate-execution-security` and
  `execute-with-service` route authorization, capability validation, approval,
  and governance through `authorize-security-request`; decision obligations
  (`:timeout` aliases plus `:max-output-bytes` and execution resource-limit
  keys) are merged into request timeout/resource limits before isolation
  planning, and result metadata carries `:security-correlation-id` and
  `:security-audit`. `execute-with-service` validates the profile, validates
  any request `capability-token` against the service
  security manager, evaluates or combines the request's security decision with
  the service manager (restrictive decisions fail closed), selects/auto-starts
  a backend, atomically reserves backend execution capacity, registers the
  active execution (`execution-service-active-executions`), routes execution,
  commits actual normalized usage to the ledger, enforces profile/request
  resource limits (`resource-limit-exceeded`), and attaches result metadata.
  On backend failure the reservation is committed as one execution on a
  best-effort basis before rethrowing. The service installs a capability
  revocation listener on its security manager: revoking a capability with
  policy `:cancel-active`/`:terminate-active` calls
  `execution-service-cancel-capability`, invoking the owning backend's
  `cancel-execution`/`terminate-execution` hook for active requests (backend
  errors are isolated per request), while `:prevent-new` leaves active requests
  running and blocks new ones. `execution-service-health` and
  `close-execution-service` expose backend/ledger status, remove the listener,
  and dispose backends; `install-execution-service`/`context-execution-service`
  inject the service into a kernel context.
- `execution-result` carries optional `resource-usage` plus start/completion
  timestamps and duration; `execution-result-usage` extracts normalized
  `:executions :turns :tool-calls :tokens` plus backend metrics
  (`:cpu-time :wall-clock-time :memory-bytes :disk-bytes :output-bytes :network-bytes :process-count :artifacts`) from the slot or result metadata.
  `function-execution-backend` measures wall-clock duration automatically
  and fills resourceless backends with `:wall-clock-time`; the local process
  handler reports `:wall-clock-time`, `:process-count`, and `:output-bytes`.
  `execution-usage-ledger` (`ledger.lisp`) records per-backend, per-principal,
  and per-agent usage with bounded sequence-numbered records, computes
  remaining/exhausted backend budgets (`execution-budget-exceeded`), and exposes
  `execution-usage-ledger-record/check/reserve/records/snapshot/data/from-data/reset`.
  Reservations are `execution-reservation` objects created atomically by
  `execution-usage-ledger-reserve` (pending reservations count against effective
  budgets and are visible through `execution-usage-ledger-reserved-usage`/
  `execution-usage-ledger-reservations`), finalized by
  `execution-usage-ledger-commit` (returns updated usage and record sequence,
  rejects over-budget actuals without recording) or freed by
  `execution-usage-ledger-release`. Service results include
  `:execution-backend-id`, `:execution-usage`, and
  `:execution-usage-sequence` metadata for orchestration feedback. Request
  `:resource-limits` keys must be keywords with non-negative real values; the
  service maps profile limits and request limits (request overrides) onto
  ledger resource keys (`:max-output-bytes` → `:output-bytes`, `:max-tokens` →
  `:tokens`, and the other standard metrics) and signals
  `resource-limit-exceeded` with backend id, resource, used, limit, and reason
  after committing actual usage.

#### Tool pipeline and built-in execution migration

- `src/tools/` depends on security and execution-core. `tool-executor`
  and `tool-execution-context` carry explicit security-manager,
  security-decision, and execution-service fields (no globals);
  `security-policy-denied` subclasses `tool-permission-denied` with the
  decision attached. The pipeline evaluates a `:tool-call` policy decision
  after pre-execute hooks, before guards/sandbox/approval, preserving existing
  observer event ordering; approval-requiring decisions (including policy
  `:require-approval`) go through the existing one-shot approval flow.
- `authorize-tool-operation` is the common boundary decision helper used by
  filesystem path authorization, process preparation, and web network checks.
  Process decisions can carry `:timeout`/`:timeout-seconds` and
  `:max-output-bytes` obligations, which bound the prepared process invocation.
  The local process backend (`function-execution-backend` id
  `:local-process`) executes prepared processes through
  `run-tool-process`/`execute-with-service`; a fresh local process service is
  used when a caller has no runtime service, preserving existing tool error
  conditions and result shape.
- `src/execution/adapters/` (`ailh-execution-adapters`) registers `:terminal`,
  `:browser`, `:computer`, `:worktree`, and `:local-process` backends on the
  shared execution service. Terminal, browser/computer-use, worktree, and
  run-code facade functions keep their telemetry spans/metrics, evaluate the
  security manager, route through the backend protocol, and unwrap
  `execution-result` values. Built-in handlers pass the active tool execution
  context through browser/computer/terminal/run-code operations and web/browser
  network checks consult the Security Manager. `run_code` continues to use the
  prepared sandboxed subprocess path through the local process backend.
- Runtime assembly creates or accepts a security manager and execution service,
  passes both to advanced execution and the tool executor, installs them in the
  kernel context, includes `:security` and `:execution-service` health in
  diagnostics/effective configuration, and closes the service on runtime close.
- Security and execution conformance is guarded by
  `:ailh-security-execution-conformance`
  (`t/execution/security-execution-conformance-tests.lisp`, R3-05). The suite
  verifies allowed/denied/uncertain policy fail-closed behavior with no handler
  or backend bypass, deterministic platform timeout and cooperative
  cancellation, sandbox/quota/isolation enforcement before dispatch, shared
  correlation/audit metadata across security, tool, and execution pipelines,
  external adapter errors, and a source guard keeping host-specific literals
  out of `src/security/`, `src/execution/`, `src/tools/`, and `src/builtins/`.

#### Container/remote isolation and backend quota enforcement (`isolation.lisp`, `container.lisp`, `remote*.lisp`)

- `isolation.lisp` standardizes RFC-0006 isolation levels (`:L0`–`:L5`) and
  backend isolation/quota declarations. `backend-declared-isolation-level`,
  `backend-declared-resource-enforcement`, `backend-enforces-resource-p`,
  `backend-isolation-descriptor`, and `backend-supports-isolation-level-p`
  expose backend capabilities through `backend-capability-descriptor`;
  `execution-isolation-plan` merges profile/request limits into
  `:backend-enforced-limits` and `:service-enforced-limits`.
  `prepare-execution-isolation` is the generic backend hook (default partitions
  limits using backend declarations); `validate-execution-isolation` fails
  closed with `execution-isolation-unsupported` when a profile requiring
  `:L2`+ isolation (or explicit metadata requirements) targets a weaker backend,
  and with `execution-quota-unsupported` when
  `:require-backend-quota-enforcement` is set but the backend cannot enforce a
  requested resource. `execute-with-service` attaches the plan to the backend
  request metadata (`execution-request-isolation-plan`), reserves/commits the
  ledger as before, records `:execution-isolation-level`/`:execution-isolation`
  result metadata, and retains post-execution resource-limit checks as
  defense-in-depth; backends without declarations (function/local-process) keep
  all limits service-enforced and remain compatible.
- `container.lisp` defines `container-profile` with non-root user, read-only
  root filesystem, restricted read-only mounts, network mode allowlist, CPU/
  memory/PID/FD/disk/timeout limits, safe capability allowlist, seccomp/AppArmor
  fields, and digest pinning. `validate-container-profile` rejects privileged
  mode, root user, writable root, host/docker-socket/read-write mounts, host
  networking, unsafe capabilities, missing seccomp/digest, or registry/runtime
  allowlist violations (`container-security-violation`). `container-driver`
  is the abstract runtime boundary (create/start/wait/status/stop/remove);
  `make-function-container-driver` and `make-unavailable-container-driver`
  provide injectable/fail-closed adapters. `container-execution-backend`
  declares `:L3` container isolation and native CPU/wall/memory/disk/output/
  network/process quotas, maps effective limits (protocol `:max-*` or
  container fields) into the driver profile, rejects request attempts to
  override security-sensitive container fields, tracks active containers
  (`container-execution-backend-active-containers`), enforces resource limits
  on driver results, and guarantees stop/remove cleanup on success/failure.
  `make-container-sandbox-execution-profile` is the matching profile.
- R6-02 splits the remote execution boundary into four serial files in
  `ailh-execution-core.asd`: `remote.lisp` (protocol constants and remote-worker
  identity/registry), `remote-message.lisp` (message envelopes, validation,
  result integrity, and payload validation), `remote-channel.lisp` (the
  abstract channel boundary and function adapter), and `remote-backend.lisp`
  (the remote worker execution backend). Public package symbols are unchanged.
- `remote.lisp` defines authenticated `remote-worker` identities
  (certificate fingerprint, runtime id, operations, supported profiles,
  resource capacity, software version, health) and thread-safe
  `worker-registry` (`register-worker` rejects unauthenticated workers or
  missing fingerprints with `remote-worker-untrusted`;
  `discover-workers` filters capabilities/profile/health; capacity is checked
  with `worker-has-capacity-p`). `remote-message.lisp` defines versioned
  `remote-execution-message` envelopes covering RFC message types,
  protocol version, worker/execution/request/correlation ids, sequence,
  timestamp, and auth context. `validate-remote-execution-message` verifies
  protocol version, worker/auth identity, ids, replay sequence, and optional
  clock skew. `remote-execution-payload-digest` provides canonical FNV-1a
  integrity digests over payloads (excluding `:integrity`).
  `remote-channel.lisp` defines `remote-execution-channel` as the abstract
  transport boundary with function/message adapters
  (`make-function-remote-channel`). `remote-backend.lisp` defines
  `remote-worker-execution-backend`: it declares `:L5` remote isolation and
  native quotas, selects the first healthy authenticated worker with
  operation/profile/capacity fit (or `:remote-worker-id` metadata),
  dispatches `:execution-submit` payloads limited to operation/parameters/
  profile/limits/isolation plan/capability/artifacts/idempotency key, validates
  worker/execution/protocol/auth/replay/integrity/artifact hash/status/deadline/
  idempotency on results, rejects duplicate execution ids
  (`remote-protocol-error`), routes cancel/terminate/status/cleanup through the
  channel, and reports result/usage back to the ledger.
  `make-remote-worker-execution-profile` is the matching `:L5` profile.

#### Boundaries and limitations

- Policies are in-process Lisp callbacks evaluated synchronously; there is no
  persistent policy store, remote policy service, or cryptographic provenance
  for decisions (callers construct requests/decisions in trusted code).
- RFC-0017 identity/tenant/trust and RFC-0018 governance/oversight are
  documented extension seams only; no identity registry, authentication/tenant
  manager, trust engine, risk/governance manager, policy-lifecycle manager, or
  emergency-control implementation is bundled here.
- Built-in backends are in-process function adapters plus the local process
  backend. Container and remote-worker support are adapter boundaries with
  injectable drivers/channels: no concrete Docker/Podman/OCI invocation,
  network transport, mTLS handshake, or GPU worker scheduler is bundled.
- Container profile validation enforces RFC security defaults, but actual
  enforcement depends on the configured driver/runtime; the remote worker
  protocol digest is a deterministic integrity check (FNV-1a), not a
  cryptographic worker signature, and transport authentication must be supplied
  by the channel deployment.
- Obligations are enforced where implemented (process timeout/output bounds);
  other obligations are recorded on decisions for callers/backends to honor.
- The existing OS sandbox, permission roots, and approval flow remain separate
  defense layers; Security Manager policy denial is an additional fail-closed
  gate, not a replacement for sandbox enforcement or OS isolation.
- Capabilities are in-process values/ids validated by the Security Manager, not
  signed remote tokens; delegation narrows actions/constraints/expiry/depth and
  evaluates `:capability-delegate`/`:capability-grant` policies, but there is no
  external issuer/trust store or cross-process revocation channel. Revocation
  listeners are synchronous in-process callbacks; active cancellation requires
  backends to implement the cancel/terminate hook.
- Execution usage ledger is an in-process thread-safe ledger with portable
  snapshot/data round-trips; it enforces backend budgets from reported usage
  before/after backend dispatch (reservations cover concurrent in-flight
  capacity, not OS cgroup/rlimit enforcement), and has no remote/shared ledger.
  Pending reservations are ephemeral and not restored from snapshot data;
  post-execution profile/request resource-limit violations are reported after
  usage is recorded and do not roll back ledger accounting. Records are bounded
  by `:max-records` (oldest dropped).

### Persistence, checkpoints, recovery, and leases

M33 adds `ailh-persistence` as a dedicated persistence layer. R2-01 extracted
it into the standalone `ailh-persistence` ASDF system under `src/persistence/`
depending only on kernel/foundation layers; it does not depend on agent,
session, control, runtime, orchestration, or provider implementations.
Domain-specific session/log integration is supplied through the
`persistence-session-*` adapter protocol implemented in
`src/session/persistence-bridge.lisp`. R2-02 completed the dependency inversion
with a persistence-owned codec/snapshot registry: session, agent-lifecycle, and
orchestration register their own event payload and definition snapshot codecs
without persistence importing any domain implementation.

#### Persistence adapter protocol (`src/persistence/protocol.lisp`)

- `persistence-session-adapter-p`, `persistence-session-adapter-kind`,
  `persistence-session-adapter-ids`, `persistence-session-adapter-exists-p`,
  and `persistence-session-adapter-delete` define the shared session adapter
  contract, while
  `persistence-session-backend-p`, `persistence-session-backend-ids`,
  `persistence-session-backend-exists-p`, `persistence-session-read-events`,
  `persistence-session-append-extension-event`,
  `persistence-session-recover-backend`, and
  `persistence-session-event-record` add the event-backend capability (default
  backend ids/exists delegate to the adapter contract).
- `session-event-store` and recovery scanning use only these protocol generics;
  the `ailh-session` bridge specializes the shared adapter contract for
  `session-backend` event backends. Memory and file backends are exercised by
  one contract test helper; pure persistence tests and adapters import no agent
  or session classes.

#### Domain-owned codec and snapshot registration (`src/persistence/codecs.lisp`)

- `persistence-codec-registry` stores versioned `persistence-codec` entries
  keyed by kind (`:event` or `:snapshot`), key, and version. Owning domains
  register codecs with `register-persistence-event-codec` (event type and
  schema version) or `register-persistence-snapshot-codec` (snapshot source
  reference); registrations reject invalid functions/metadata and duplicate
  keys unless `:replace t` is explicit. `find-*` and `list-persistence-codecs`
  expose deterministic inspection, and tests can bind a temporary registry via
  `with-persistence-codec-registry`.
- `persistent-event-data` / `persistent-event-from-data` route payloads through
  the registered event codec and fall back to the generic plist for
  unregistered compatibility event types. `encode-definition-snapshot-content`
  / `decode-definition-snapshot-content` and
  `create-definition-snapshot-for-value` apply the snapshot codec registered
  for a source reference.
- Registration lives with each owner:
  `src/session/persistence-codecs.lisp` registers `"session-snapshot"`
  (`encode-session-snapshot`/`decode-session-snapshot`),
  `src/agent/lifecycle/persistence-codecs.lisp` registers
  `"agent-definition"` plus lifecycle persistent event codecs,
  `src/orchestration/persistence-codecs.lisp` registers
  `"orchestration-agent-descriptor"` and orchestration durable event payload
  codecs, and `src/workflow/persistence-codecs.lisp` registers the historical
  `"orchestration-workflow-version"` snapshot source reference (owned by
  `:workflow` for snapshot-format compatibility) plus `:workflow` and
  `:workflow-version` event payload codecs. Persistence imports none of these
  domain packages.

#### State repositories and transaction seams (`src/persistence/model.lisp`, `service.lisp`)

- `persistent-entity`/`persistent-record` carry id, version, timestamps,
  metadata, kind, and payload. `state-repository` defines `repository-get`,
  `repository-save`, `repository-delete`, `repository-list`,
  `repository-exists-p`, `persist-state`, and `call-with-transaction`.
- Memory and file (portable S-expression, atomic write) repositories enforce
  optimistic concurrency via `expected-version`, increment versions, support
  deterministic filtering/limit/offset, and preserve data across reopening.
- `persistence-service` bundles event/checkpoint/definition stores,
  outbox/inbox, idempotency, reconciliation, and registered state repositories.
  `commit-state-transition` persists state, appends an event, and enqueues an
  outbox record; on failure after the state write it restores the previous
  repository state (and file repository writes are atomic). The
  `:core/persistence` plugin publishes the service and resolves
  `:persistence-backend-provider`; `:provider/persistence-memory` and
  `:provider/persistence-file` build the concrete service (the file provider
  uses file-backed state/checkpoint/definition/outbox/inbox/idempotency/
  reconciliation stores while the event store remains in-memory until a file
  event store is introduced).

#### Event stores and session compatibility (`src/persistence/event-store.lisp`, `src/session/persistence-bridge.lisp`)

- `persistent-event` includes event id, aggregate type/id, sequence, event
  type, schema version, payload, idempotency key, metadata, timestamps, and
  causation/correlation. `event-store` provides `append-event` (with
  `expected-sequence`), `get-event`, `query-events`, `get-event-position`,
  `replay-events`, and `verify-event-chain`; memory storage enforces contiguous
  per-aggregate sequences, event-id/idempotency dedup, and chain verification.
- `session-event-store` adapts an existing `session-backend` without
  changing session formats: persistent events are serialized as standard
  `:persistence-event` extension events with source `"persistence"`, written via
  read/write session handles with recovery disabled, and exposed through the
  same query/replay/verify interface. Unsafe aggregate ids map to deterministic
  session ids; file and memory session backends both remain compatible with
  existing readers and replay.
- Persistent event payload serialization uses the registered event codec for the
  event type/schema version (or the generic payload fallback), so owning
  domains control payload normalization without persistence knowing their
  concrete classes.

#### Checkpoints and definition snapshots (`src/persistence/snapshot.lisp`)

- `agent-checkpoint` records run id, sequence, event position, aggregate
  version, optional definition snapshot id, runtime/schema versions, payload
  reference/hash, payload, active/invalidated/expired status, reason, and
  timestamps. Checkpoint stores validate schema and payload hash, compute
  payload digests, select latest active checkpoints, restore payload context,
  and invalidate checkpoints; memory and file stores preserve checkpoints across
  reopening.
- `definition-snapshot` stores normalized definition content, content hash,
  schema/source metadata, and dependencies. Stores enforce immutability by
  definition id/version and content hash, detect conflicts, verify hashes, and
  resolve referenced dependency snapshots. Recovery checkpoint selection skips
  invalid checkpoints and checkpoints whose definition snapshot is missing or
  invalid, falling back to previous valid checkpoints.
- Snapshot content is encoded/decoded by the source-reference codec registered
  in the owning domain (`agent:agent-definition-data`,
  `orchestration:agent-descriptor-data`, `workflow:workflow-version-data`, and
  the session snapshot codec); persistence stores only normalized portable data
  and never imports those domain serializers.

#### Delivery, idempotency, and uncertain side effects (`delivery.lisp`, `idempotency.lisp`, `reconciliation.lisp`)

- The transactional outbox supports enqueue with `(event-id, destination)`
  dedup, pending claims with leases, publish, failure retry/backoff, and
  dead-letter marking; the inbox supports duplicate receipt suppression and
  `inbox-process-once` semantics with failure retry. Both have memory and
  file-backed implementations using portable S-expression records and atomic
  writes.
- Idempotency records keyed by `(scope, key)` store request hash, status
  (`:running`, `:completed`, `:failed`, `:unknown`), result/ref, and
  expiration. `call-with-idempotency` replays completed results, rejects hash
  conflicts, suppresses concurrent/unknown re-execution, retries failed records,
  and marks errors failed; memory and file stores both return the completed
  record and persist result/ref/expiration state.
- Reconciliation side-effect records are keyed by idempotency key and track
  tool-call/session identity, status (`:intent`, `:completed`, `:failed`,
  `:retry-safe`, `:indeterminate`, `:manual`, `:reconciled`), evidence, and
  result. Evidence maps completed/succeeded to `:resume`, not-executed/failed to
  `:retry`, running/pending/unknown to `:reconcile`, and manual to `:manual`.
  Memory and file-backed reconciliation services share the decision rules.

#### Runtime leases, recovery manager, and startup seam (`recovery*.lisp`)

- `runtime-lease` stores runtime id, owner, epoch, acquisition/heartbeat/
  expiration timestamps, and status. Lease acquisition rejects unexpired active
  leases, expires stale leases while incrementing the epoch, renew/release
  verify the epoch, and valid-lease checks fence stale epochs; memory and file
  stores implement the same contract and persist leases across reopening.
- R6-01 splits persistence recovery into three responsibility files loaded in
  order: `recovery.lisp` (policy/candidate/result models, manager state/lease,
  status), `recovery-scan.lisp` (session/event/state scanners, validation,
  checkpoint selection/restoration), and `recovery-handlers.lisp` (recovery
  application, per-kind recover APIs, external reconciliation, startup cycle).
  Public package symbols and behavior are unchanged.
- `recovery-manager` owns policy, runtime id/epoch/lease, session/event/state
  scanners, checkpoint/definition stores, and reconciliation. Scanners identify
  unfinished agent runs (open turns/steps/tool intents), pending approvals,
  unfinished tasks (all non-terminal RFC and legacy statuses:
  `:pending`/`:in-progress`/`:blocked`/`:created`/`:queued`/`:assigned`/
  `:running`/`:waiting`/`:paused`), and incomplete
  workflows (latest action not `run-finished`, with open-step policy handling)
  from session logs, event stores, and state repositories.
- Recovery decisions come from a conservative policy (`:resume`, `:replay`,
  `:reconcile`, `:retry`, `:manual`, etc.). Recovery records attempts, appends
  `:recovery.action` events, restores checkpoints when available, and for
  interrupted agent runs opens the session write handle with recovery enabled to
  append synthetic unknown tool results/closers without re-executing tools;
  unresolved side effects are tracked for reconciliation. `run-recovery-cycle`
  returns counts/results/external-effect status, and `recovery-status` reports
  manager/lease state. `application-service-recovery` in `ailh-services`
  exposes startup recovery over the application service's session backend.
- The optional relational storage plan (SQLite/PostgreSQL schema, locking,
  transactions, integration steps) is documented in
  [persistence-backends.md](./persistence-backends.md); no database backend is
  mandatory for local runs.

#### Boundaries and limitations

- In-memory stores (outbox, inbox, idempotency, reconciliation, runtime leases)
  are process-local; file-backed implementations now exist for state
  repositories, checkpoints, definition snapshots, outbox/inbox, idempotency,
  reconciliation, and runtime leases. File stores use portable S-expression
  records, atomic writes, and string-representation-independent path digests
  with legacy-path resolution.
- Runtime lease fencing is cooperative within the runtime and does not replace
  cross-process file locking for session writers; node clocks are assumed
  reasonably synchronized for lease expiration. File-backed outbox/inbox/
  idempotency/reconciliation/lease stores use process-local locks and scan
  their record directory for listing/filtering; they are not a multi-process
  database backend.
- Checkpoints restore caller-supplied payload plists and references, not a full
  runtime/OS image; definition snapshots verify stored content/hash rather than
  executing definitions.
- Recovery does not automatically re-execute uncertain external side effects:
  it marks runs for reconciliation/retry and records evidence. Tasks/workflows/
  approvals are reported/classified rather than mutated into a new state by the
  recovery manager.
- Relational/SQLite/PostgreSQL backends are documented as an optional plan;
  current tests cover memory/file stores and the session adapter. The reusable
  persistence conformance suite `:ailh-persistence-conformance`
  (`t/session/persistence-conformance-tests.lisp`) applies shared contract
  checkers to both memory and file backends, exercises startup recovery with
  file reopening, and covers session replay/export/fork on both session
  backends. Future PostgreSQL adapters must pass the same contract checkers.

### Agent runtime and plugin lifecycle

M34 separates immutable agent definitions from runtime instances and runs, adds
a managed run lifecycle with middleware/scheduler seams, completes plugin
manifest compatibility and lifecycle operations, and moves runtime subsystem
construction behind a versioned capability registry.

#### Agent definitions, instances, runs, and manager

- New `ailh-agent-lifecycle` depends on the main system, platform, IR, LLM,
  agent, session, and persistence. `agent-definition` stores id/name/version/
  description/instructions/model-policy/tools/skills/capabilities/supported-
  tasks/context-policy/execution-policy/handoff-policy/middleware/metadata plus
  a content hash; `make-agent-definition` validates and copies normalized data,
  and `agent-definition-from-data`/`agent-definition-snapshot-id`/
  `agent-definition-valid-p` provide portable round-trips and hash checks.
- `agent-registry` registers definitions (ordered, locked), finds latest
  definitions by id, and discovers definitions filtered by capabilities or
  supported task. `agent-instance` tracks state (`:created :initializing :ready :running :waiting :pausing :paused :stopping :stopped :failed :disposed`) with an explicit transition table, transition history, and data
  round-trip. `agent-run` tracks status (`:queued :running :paused :recovering :completed :failed :cancelled`), next/remaining turns, checkpoint
  id, pause flag, result, history, and data round-trip.
- Middleware (`agent-middleware` and `run-agent-middleware-chain`) runs
  `(lambda (context next) ...)` functions in deterministic order by order/name/
  original index. `agent-scheduler` defines schedule/await/cancel seams with a
  synchronous reference scheduler and `run-with-agent-scheduler`.
- `agent-manager` combines an agent registry, optional persistence service
  (defaults to memory stores), scheduler, middleware, agent builder, optional
  `:agent-loop` service, and runtime id. AP4-05 wraps the registry and manager
  as `:core/agent-registry`/`:core/agent-manager` plugins: the manager plugin
  injects the registry/loop services and optional persistence, publishes
  `:agent-manager`, and retains the `:ailh-runtime/agent-manager` runtime
  bridge; direct `make-agent-manager` fallback keeps memory stores when run
  without plugins. It persists definition snapshots, instance/run state records,
  and run events; exposes managed definition registration/restoration,
  instance/run creation, run execution, pause/resume, checkpointing, and
  recovery. Run checkpoints carry the definition snapshot id and portable
  message plists, next-turn, and remaining turns; `recover-managed-agent-run`
  restores a persisted definition snapshot when absent from the registry and
  resumes the run through the agent loop.
- The agent loop adds `agent-paused` plus pause-check invocation at turn
  boundaries (checkpoint function receives `:pause`), run-state turn limits,
  `:paused` phase, and `:initial-turn` continuation. `pause-agent-run` records
  a checkpoint and paused run; `resume-agent-run` rebuilds conversation/tool
  log data from the checkpoint and continues from the next turn.

#### Plugin manifest compatibility and lifecycle

- Kernel plugin descriptors validate manifest schema and allowed keys, version
  strings, runtime min/max compatibility ranges, dependency version
  requirements, service contracts (explicit id and string version), and
  required/optional service injection declarations (normalized `:id` plus
  dotted numeric `:contract-version`, duplicate/conflict/self-provided service
  validation, with existing `:depends-on` behavior preserved).
  `make-plugin-descriptor`/`plugin` classes, `plugin-info`, and
  `kernel-resolve-plugin` expose required/optional service injections;
  `plugin-descriptor-compatibility-report`/`validate-plugin-descriptor-compatibility` produce structured compatibility issues, and
  `plugin-bundle-report`/`validate-plugin-bundle` check manifest/ASDF bundle
  consistency before `catalog-load-plugin` instantiates a plugin. Manifest
  `:permissions` are normalized/validated and kernel protected service
  provision fails closed with `protected-service-violation` unless the plugin
  is trusted, holds the required permission, and matches the protected contract
  version.
- Generic lifecycle operations `plugin-resolve`, `plugin-install-resources`,
  `plugin-dispose`, `plugin-health`, `plugin-migrate`, and
  `plugin-upgrade-instance` have default implementations so existing plugins
  remain compatible. Kernel operations `kernel-resolve-plugin`,
  `kernel-install-plugin`, `kernel-dispose-plugin`, `kernel-health-check`, and
  `kernel-upgrade-plugin` make lifecycle explicit. Upgrade requires a strictly
  higher version, calls the new plugin's migration hook before transactional
  replacement, emits an upgraded event, and leaves the old plugin installed if
  migration fails. Service definitions/registration accept dotted numeric
  contract versions. Lifecycle statuses add `:waiting` and `:degraded` for
  service-injection activation, and lifecycle events add `:waiting`,
  `:degraded`, and `:recovered` with optional structured `data`.
- Management plugin stores serialize the new manifest fields, include
  compatibility/bundle details in `plugin-why`/doctor output, and expose
  `plugin-store-upgrade` with version-increase and optional install/kernel
  upgrade validation. `plugin-why`, `plugin-doctor`, and management/control
  health summaries include waiting/degraded reasons, provider diagnostics, and
  causal failed-plugin errors, reporting `:waiting-for-services`/
  `:degraded-services` issues for service-blocked plugins and `:plugin-failed`
  issues (with lifecycle error text) for failed plugins, including after failed
  startup rollback.

#### Runtime capability registration

- `ailh-runtime` adds a thread-safe capability registry with versioned
  contract validation, context-injected factories or values, find/register/
  unregister/resolve/ids operations, and context installation helpers.
  `runtime-capability-plugin` registers its capability when started,
  unregisters when stopped, and reports health based on registration.
- `register-default-runtime-capabilities` registers defaults for prompt
  registry, content store, attachment store, security manager, execution
  service, execution runtime, tool registry, tool executor, model gateway, and
  agent manager without overriding existing providers; `:core/agent-manager`
  bridges `:agent-manager` and runtime agent creation prefers the active
  `:agent-loop` service/context binding, falling back to concrete `make-agent`
  only when no loop service is installed.
- `make-runtime` accepts a capability registry, agent manager, and persistence
  service; resolves runtime subsystems through the registry (so plugins or
  custom providers can replace defaults), passes effective security/execution
  objects in the build context, installs providers/agent manager into context,
  and reports capability ids and agent-manager state in effective configuration
  and diagnostics. The standalone `ailh-runtime` system now depends on
  `ailh-agent-lifecycle` (and, since R5-02, `ailh-product-adapter`).

#### Boundaries and limitations

- Agent instances/runs, registries, middleware chains, schedulers, and
  capability registries are process-local unless explicitly persisted via the
  manager's persistence service; the reference scheduler executes
  synchronously and middleware runs in-process.
- Pause is cooperative at agent-loop turn boundaries; checkpoints preserve
  message/turn data and definition snapshots rather than a full Lisp/OS image.
  Recovery restores a run's conversation checkpoint and definition snapshot;
  it does not replay uncertain external side effects (see M33).
- Definition snapshots and hashes verify normalized data content; they are not
  cryptographic signatures and do not sandbox arbitrary Lisp definitions.
  Plugin bundle/compatibility validation checks manifest/ASDF metadata, not
  remote repositories or package signatures; migration callbacks are trusted
  in-process code.
- Runtime capability providers are registered in-process with dotted version
  compatibility; no remote discovery, cross-process registry, or distributed
  scheduler exists.

### Orchestration runtime and versioned workflow core

M35 decomposes the orchestration layer into explicit, testable modules and adds
hierarchical budgets, durable supervision, message routing, handoffs, task
scheduling/cancellation, and immutable versioned DAG workflows while preserving
the sequential `workflow` API and M23 product tools.

#### Orchestration export split plan

R4-01 audited all 673 unique external symbols of `ailh-orchestration` and
recorded their seven-group ownership map (protocol, task/registry,
coordination, workflow, skills, subagent, product-adapter) plus the approved
target facades and package budgets in the
[Orchestration Export Split Plan](orchestration-split-plan.md). R4-02 moved
the product-adapter group (35 exports), six internal model-tool builders, and
their projections/runtime files to `src/product-adapter/`
(`ailh-product-adapter`) and promoted 11 reviewed read accessors. R4-03
extracted the workflow group (105 current symbols, 102-symbol approved facade)
to `src/workflow/` (`ailh-workflow`), and R4-04 extracted the skills group (62
current symbols, 56-symbol approved facade) to `src/skills/` (`ailh-skills`),
reducing `ailh-orchestration` to 476 current exports; R4-05 then split the
large orchestration files by responsibility and made the final two excluded
helpers internal, reducing `ailh-orchestration` to the approved 474-export
facade (386 core + 88 retained subagent). The audit also
removed two duplicate `:export` entries without changing the external symbol
set. `t/architecture/orchestration-export-budget-tests.lisp` enforces the
mapping exhaustiveness, duplicate-free exports, facade subsets, and budget
totals. R4-06 adds the offline `:ailh-orchestration-conformance` suite in
`t/conformance/orchestration-conformance-tests.lisp` covering deterministic
scheduling, task/workflow DAG validation, durable recovery, approval
boundaries, skill selection, and orchestration/workflow/skills cross-module
dependency guards.

#### Extracted workflow package (`ailh-workflow`)

- `src/workflow/workflow-definition.lisp` and `workflow-run.lisp` own the
  sequential `workflow`/`workflow-step` definitions, registry, templates,
  approval/cancellation handling, structured outputs, durable `:workflow`
  events, projections, and `resume-workflow`.
- `src/workflow/workflow-version-definition.lisp`, `workflow-version-events.lisp`,
  `workflow-version-activity.lisp`, and `workflow-version-run.lisp` own the
  versioned `workflow-activity` DAG/registry/pinning, durable
  `:workflow-version` events/projections, approval/signal decisions, activity
  attempts/retries/timeouts/budget charging, compensation, bounded parallel
  execution, and `resume-workflow-version` hash validation.
- `src/workflow/persistence-codecs.lisp` registers the workflow snapshot and
  event codecs; `src/workflow/conditions.lisp` owns workflow conditions as
  subclasses of `orchestration-error`; `src/workflow/support.lisp` owns local
  safe-data/event helpers so the package imports no orchestration internals.
- `ailh-product-adapter` and `ailh-runtime` consume the `ailh-workflow` facade;
  `ailh-orchestration` contains no workflow files and does not depend on
  `ailh-workflow`.

#### Extracted skills package (`ailh-skills`)

- `src/skills/skill.lisp` owns `skill`, registries/scoped contributions,
  deterministic selection, `skill.sexp` descriptor loading, prompt rendering,
  context helpers, and the `:skill` definition descriptor adapter (owner
  `:skills`).
- `src/skills/skill-catalog.lisp` owns layered discovery/priority, revisioned
  catalog visibility/injection, provenance, and lazy `:skill` tool/executor
  binding.
- `src/skills/conditions.lisp` owns skill conditions derived from
  `harness-error`; `src/skills/support.lisp` owns local validation/UTF-8 and
  durable instruction-event helpers so skills imports no orchestration
  internals or orchestration package.
- `ailh-workflow`, `ailh-product-adapter`, and `ailh-runtime` consume the
  `ailh-skills` facade; `ailh-orchestration` contains no skill files or
  exports and does not depend on `ailh-skills`. The six context-key/catalog
  internal helpers remain internal to `ailh-skills`.

#### Decomposed orchestration modules

- `budget.lisp` provides thread-safe `orchestration-budget` instances with
  non-negative limits for `:turns`, `:tool-calls`, and `:tokens`, inherited
  deadline/timeout constraints, ancestor-propagated usage and remaining
  capacity, `charge-budget`/`check-budget`, and portable snapshots. Failed
  charges do not mutate usage; deadlines and limits signal
  `orchestration-budget-exceeded`.
- `agent-registry.lisp` defines immutable versioned `agent-descriptor` records
  (capabilities, supported tasks, provider/model/system prompt/tool hints,
  metadata, content hash) and a thread-safe registry with latest-version
  lookup, idempotent duplicate handling, conflict detection, capability/task
  discovery, and portable data round-trips.
- `message.lisp` defines `orchestration-message` and a bounded-history
  `message-router` supporting recipient/sender/kind patterns, sequence and
  timestamp stamping, wildcard routing, and per-handler error isolation.
- `handoff.lisp` defines immutable `delegation-context` chains with
  `delegation-depth-exceeded`, `handoff-request` transitions
  (`:requested`/`:accepted`/`:rejected`/`:completed`/`:failed`/`:cancelled`),
  descriptor-routed `request-handoff` with capability checks, message emission,
  and durable handoff projection.
- `scheduler.lisp` plans ready tasks in FIFO/priority order, executes bounded
  concurrency waves (using platform threads for parallel callbacks when
  available), updates task status through CAS revisions, records wave history,
  and drives task graphs to completed/blocked/cancelled/budget-exceeded states.
- `supervisor.lisp` tracks delegated children with parent/depth/cancellation/
  budget state, enforces max delegation depth
  (`delegation-depth-exceeded`), runs child callables with cancellation-aware
  context, propagates cancellation recursively, and appends durable supervisor
  events used by `project-supervisors`/`project-supervisor-state` and
  `restore-supervisor`.
- R6-02 splits the coordinator into `coordinator.lisp` (model, constructor,
  handoffs, task submission, usage/sync bindings), `coordinator-selection.lisp`
  (descriptor load/exhaustion/authorization/selection), and
  `coordinator-dispatch.lisp` (dispatch, run waves/graphs, cancellation, and
  reporting); the `task` family is split into `task.lisp` (statuses,
  transitions, classes, validation), `task-result.lisp` (result model/codec),
  `task-record.lisp` (record constructor/accessors/codec),
  `task-store.lisp` (store, CAS updates, transitions), and
  `task-store-actions.lisp` (lifecycle convenience actions).
- The coordinator combines a task store, descriptor registry, scheduler,
  message router, supervisor, root budget, and handoffs. It submits/dispatches
  tasks (automatic descriptor selection or explicit agent id), creates
  handoffs, runs task waves/graphs, propagates task cancellation transitively
  through dependents and handoffs, and cancels root tokens, tasks, handoffs,
  and supervisor children. Optional Security Manager/principal and budget
  feedback slots enforce policy on descriptor selection, skip feedback-exhausted
  agents, and expose `coordinator-record-agent-usage` plus feedback snapshots in
  `coordinator-report`.
- `src/product-adapter/projection.lisp` owns durable projections
  (`project-jobs`, `project-subagents`, `project-orchestration-state`),
  including workflow version runs, handoffs, supervisors, agent groups,
  blackboards, and coordination runs; M23 tools are split into focused
  `planning-tools.lisp`, `subagent-tools.lisp`, `workflow-tools.lisp`,
  `job-task-tools.lisp`, and a small combined `tools.lisp`.
- `agent-result.lisp` defines immutable `agent-result` objects with
  output-schema, task/source/artifact, duplicate, staleness, and completeness
  validation; `result-conflicts.lisp` detects and resolves conflicts (explicit
  conflict reports or priority/evidence/vote/reviewer/approval/custom policies,
  with voting marked non-authoritative for factual claims);
  `result-aggregation.lisp` implements `aggregate-results` (concatenate,
  structured merge, priority, vote, consensus, reviewer, human-approval, and
  custom aggregators).
- `shared-artifact.lisp` provides immutable versioned `shared-artifact`
  snapshots and access checks; `blackboard.lisp` provides a thread-safe
  `blackboard` with optimistic concurrency
  (`blackboard-update`/`blackboard-version-conflict`), read/write access
  policies, provenance/trust levels (default `:untrusted`), bounded snapshots,
  artifact history, durable `:blackboard` extension events, projection/restore
  (`project-blackboards`, `restore-blackboard`), and the RFC shared-context
  operations `create-shared-context`, `publish-task-artifact`,
  `retrieve-task-artifact`, `share-agent-context`, and
  `update-shared-context`.
- `selection.lisp` connects agent selection to Security Manager policy
  evaluation; `budget-feedback.lisp` provides execution budget feedback:
  `evaluate-agent-selection-security`
  builds an `:agent-dispatch` security request (default resource = agent id,
  task/principal metadata included), `authorize-agent-selection` enforces
  allow/deny decisions, and `coordination-budget-feedback` records per-agent
  usage/load/limits with exhaustion, snapshot, and cursor-based
  `coordination-budget-feedback-sync-execution-ledger` / coordinator sync
  helpers. Budget helpers charge result usage metadata (`:turns`,
  `:tool-calls`, `:tokens`, including execution-backend `:execution-usage`) to
  the root orchestration budget and mark budget-exceeded results. When a
  strategy context supplies an execution ledger, results carrying
  backend/sequence metadata sync new ledger records automatically.
- `coordination-run.lisp` persists `:coordination-run` extension events at
  planned/dispatched/finalized phases, projects runs (`project-coordination-runs`),
  and restores them (`restore-coordination-run`), marking non-finalized runs
  `:interrupted` / `:recoverable-p` for crash recovery.
- `coordination-strategy.lisp` defines the unified
  `coordination-strategy` generic phases (`initialize-coordination`,
  `plan-coordination`, `dispatch-coordination`,
  `collect-coordination-results`, `aggregate-coordination-results`,
  `finalize-coordination`) and factories;
  `coordination-strategy-selection.lisp` holds member/task normalization and
  Security Manager/budget-aware selection helpers;
  `coordination-strategy-dispatch.lisp` holds planning, dispatch, and default
  lifecycle methods. `coordination-strategies.lisp`,
  `coordination-strategies-review.lisp`,
  `coordination-strategies-blackboard.lisp`, and
  `coordination-strategies-dynamic.lisp` implement the built-in sequential,
  parallel (bounded platform-thread batches), hierarchical, supervisor-worker
  (single reassignment on worker failure), debate/review, blackboard, and
  dynamic (auditable adjustments and human approval pauses) strategies plus
  `run-coordination-strategy` (plan/results/aggregated/finalization data and
  budget-exceeded status propagation).
- `group-member.lisp` defines immutable `agent-group-member` records and group
  lifecycle state helpers; `group.lisp` defines mutable `agent-group`
  lifecycle/membership with explicit transition validation,
  static/dynamic/hierarchical/peer types, group strategy/policy, durable
  `:agent-group` extension audit/snapshot events, and `coordinate-agent-group`
  (active-group coordination over group members and strategy; forwards the
  group log as the coordination event target); `group-registry.lisp` provides
  the group registry and `create-agent-group`; `group-projection.lisp`
  provides `project-agent-groups`/`restore-agent-group`.

#### Versioned workflow activity graphs

- `workflow-activity` supports kinds `:agent`, `:handler`, `:timer`,
  `:signal`, and `:approval` with DAG `depends-on`, branch condition, output
  parser, max attempts/retry delay/retry predicate, timeout, compensation
  callback, skill id, max turns, and wait metadata. `workflow-version` rejects
  duplicate/unknown/cyclic activities, stores an immutable content hash, and
  registers in a multi-version `workflow-version-registry` with
  `workflow-version-find` (latest by version) and `workflow-version-pin`.
- `run-workflow-version` executes ready activities in waves, propagates skipped
  branches (unless `run-after-skip-p`), optionally runs parallel ready waves up
  to `max-parallel`, records activity attempts/retries/timeouts/structured
  outputs, and compensates completed activities in reverse completion order on
  failure, cancellation, approval denial, or budget exhaustion.
- Durable `:workflow-version` extension events cover run started/resumed/
  waiting/finished, activity started/retry/waiting/finished, approval
  decisions, signal deliveries, and compensation lifecycle.
  `project-workflow-version-runs` reconstructs run/activity state.
- Timer activities wait until supplied `:now` reaches `:due-at`; signal
  activities wait for `workflow-version-signal` payloads; approval activities
  wait for `workflow-version-decide` decisions or an approval hook (which records
  a durable decision with a correlation id). Workflow step/approval security
  and hooks route through `authorize-security-request` with action
  `:workflow-approval`, `:force-approval-p`, and `:defer` when waiting; durable
  decisions are supplied as `:resolved-approval` and policy/hook denial maps to
  `:approval-denied`/`workflow-approval-denied`. `resume-workflow-version`
  continues from durable state and rejects different workflow id/version/content
  hash with `workflow-version-mismatch`.

#### Boundaries and limitations

- Orchestration runtime registries, histories, router state, active scheduler
  workers, and in-memory event/task state are process-local; durability comes
  from session extension events and caller-supplied logs/handles. There is no
  distributed scheduler, cross-process lease enforcement for orchestration, or
  external message broker.
- Parallel scheduling and workflow waves use in-process platform threads when
  available and otherwise run sequentially; results are collected in
  deterministic definition/ready order, but completion/event order for parallel
  callbacks is not globally synchronized.
- Budget usage tracks orchestration resources (`:turns`, `:tool-calls`,
  `:tokens`) explicitly charged by callers/activities, not actual provider
  billing; workflow version/activity hashes cover normalized structural
  definitions and callable presence, not function bodies. Compensation,
  retry predicates, conditions, handlers, and approval hooks are trusted
  in-process Lisp callbacks.
- Handoff/supervisor coordinator state changes are durable only when a
  log/handle target is supplied; message router history is bounded in memory;
  restored supervisors treat previously running children as cancelled because
  no live worker owns them. Durable approvals/signals use append-only events
  with latest-decision/current-payload semantics.
- Agent groups, strategy runs, and blackboards are process-local runtime
  objects whose snapshots/projections are durable through optional
  `:agent-group`, `:blackboard`, and `:coordination-run` session extension
  events (including version history and crash-interruption detection), but
  there is no distributed/multi-process shared workspace or cross-process
  lease. Strategy agent executors, dynamic planners, reviewers, and
  human-approval callbacks are trusted in-process Lisp callbacks; selection
  evaluates Security Manager policies and consumes execution ledger/backend
  usage feedback via result metadata or explicit ledger sync, while distributed
  scheduling and remote/shared execution ledgers remain deferred. External
  agent messages/artifacts retain explicit provenance and `:untrusted` trust
  level by default for the prompt-injection boundary.

### Control protocol, headless CLI, and protocol-backed Emacs

#### Versioned control protocol

`ailh-control` keeps the legacy M7 `control-plane` registries and
inspection functions, and adds a versioned, UI-neutral protocol on top of
`protocol.lisp` and `host.lisp`.

- Envelopes are property lists tagged `:ailisp-harness-control t` with a version
  (`+control-protocol-version+` = 1), request id, optional local bearer token,
  method keyword, and safe wire params; responses carry `:ok t` + `:result` or
  `:ok nil` + `:error` (`:code`, `:message`, `:details`). Allowed wire data is
  bounded NIL/T/keywords/strings/finite reals/proper lists; decoding uses
  `*read-eval* nil`, a keyword read package, and rejects trailing forms or
  non-wire symbols.
- `control-host` owns a control plane, durable `session-backend`, context,
  ordered bounded event ring (`:event-limit`), monotonic sequence cursor,
  async run/approval/question tables, and a mutex. `control-host-follow` returns
  events after a cursor in bounded batches with `:more-p` and `:latest-cursor`;
  cursors older than retained events signal `control-resync-required` and ahead
  cursors signal `invalid-control-cursor`. `control-host-subscribe` provides a
  polling cursor subscription. Events are emitted for session/agent/run/approval/
  question lifecycle plus agent pre-step/turn-stopping hooks.
- Methods are classified into disjoint read-only query methods
  (`:ping`, `:capabilities`, `:snapshot`, `:follow`, diagnostics/errors,
  session/agent/approval/question/orchestration list/get/context/projection/
  search/export/replay, and `:inspect/*` compatibility queries) and mutating or
  lifecycle command methods (session/agent/approval/question/orchestration
  create/update/delete/fork/prompt/steer/followup/cancel/decide/workflow
  operations); capabilities include `:methods`, `:query-methods`, and
  `:command-methods`. `control-host-dispatch` validates envelope/version/auth
  and converts conditions into structured error codes;
  `control-host-request/call/result` are trusted in-process helpers. The public
  default client path is `application-service-default-control-call` or
  `ailh-protocols:protocol-control-default-call`; `*control-host*` remains an
  internal optional default used only behind that bridge, and CLI/Emacs source
  must not reference it directly.
- `:agent/prompt` injects the prompt and runs the agent on an SBCL thread with
  the agent's refreshed cooperative cancellation token; `:wait t` blocks for
  settlement. `:agent/steer`/`:agent/followup` enqueue inbox messages (agent
  inbox operations are mutex-protected when threads are available);
  `:agent/cancel` cooperatively cancels and blocks approval waits, with tool
  pipeline cancellation/process cleanup inherited from M11. Runs record
  `:run.started`/`:run.finished` with status, stop reason, turns, final message,
  and condition summary; durable session handles are flushed at completion.
- Approval interception uses `control-approval-hook` on the agent executor,
  invoked through the centralized security approval pipeline:
  `:approval.requested` is emitted with safe tool/permission/arguments data and
  the propagated security correlation id, and the worker blocks polling until
  `:approval/decide` (or timeout/run cancellation), then emits
  `:approval.decided` and returns the decision to the tool pipeline. Questions
  follow the same ask/list/answer/event pattern with answer waits and timeout
  errors.
- Local transports in `transport.lisp` are line-delimited S-expression requests
  over stdio (`control-stdio-loop`/`control-serve-stream`) and loopback TCP
  (`start-control-socket-server` binding `127.0.0.1` only, 0.0.0.0 rejected),
  enforcing the host's local bearer token and returning structured
  `:invalid-request` responses for malformed lines.

#### Headless CLI and profiles

`ailh-cli` provides a separate headless entry point:

- `headless-profile`/`load-headless-profile` (implemented in
  `ailh-services` and imported by CLI) read one safe S-expression
  plist from a file (`*read-eval* nil`, allowed keys only, duplicate key
  rejection)
  supporting `:id`, `:workspace-root`/`:workspace-directory`,
  `:session-directory`, `:plugin-bundles`/`:disabled-plugin-bundles`,
  `:plugins`, `:trusted-plugins`, `:start-plugins`, `:provider-id`, `:model`,
  `:system-prompt`, `:max-turns`, and `:auth-token` (legacy `:providers`,
  `:mcp-servers`, `:lsp-servers`, `:skill-directories`,
  `:workflow-directories`, `:context`, `:web`, `:bundles`, and
  `:plugin-directory` remain accepted through compatibility adapters with
  warning-only deprecation diagnostics). Profiles assemble context, kernel,
  control plane, file session backend in an explicit or profile
  `:session-directory` (explicit nil selects memory) or the resolved state
  `sessions/` directory by default, compose/activate the bootstrap-host plugin
  tree (discovering external descriptors for explicit trees from profile plugin
  directories plus the default per-user plugin store without legacy
  auto-loading), register provider rows through safe config (no raw secrets),
  and optionally start plugins. They never modify user Emacs/SBCL configuration.
- `run-cli` parses options/commands and returns documented exit codes (`0` ok,
  `1` runtime error, `2` usage, `3` not found, `4` profile/config error) without
  quitting the process; `cli-main` runs process args and exits.
- Commands: `help`, `version`, `snapshot`, `capabilities`, `follow`, `approvals`,
  `questions`, `sessions list/create/resume/query/delete`, `config dump`,
  `schema dump`, `diagnostics`, `serve` (stdio control protocol, token
  required), `run` one-shot streaming headless agent, and `chat` interactive
  streaming/TUI loop. Runs create/attach a durable session-bound agent through
  the control host, start an async run, follow bounded cursor events to render
  assistant/tool/status/usage output, handle approval/question roundtrips
  (interactive on TTY or fail-safe non-interactively), and flush/close the
  session handle on unregister.
- M21 options: `--stream`/`--no-stream`, `--tui`/`--plain`,
  `--permission-mode` (`read-only`, `workspace-write`, `danger-full-access`),
  `--approval-policy` (`ask`, `never`), and repeatable `--add-dir`. Runtime
  permission overrides rebuild a validated runtime config while preserving
  profile/session/provider bindings.
- Human commands are registered through the public services facade and dispatched
  by `src/control/host-human-command.lisp`, separate from query/report paths;
  default `/help`, `/session`, `/resume`, `/model`, `/permissions`, `/skills`,
  `/compact`, and `/quit` dispatch outside model messages and persist
  `:human-command` extension events. `/compact` calls the provider-neutral
  `agent-compact-context` seam. `src/cli/reports.lisp` owns query/report
  formatting while `src/cli/human-commands.lisp` owns command registration and
  state wiring.
- `scripts/ailisp-harness` is the executable wrapper loading `ailh-cli`
  through ASDF and invoking `cli-main`; compilation output is sent to stderr so
  protocol/stdout output remains clean. `scripts/check.sh` compiles the CLI
  system and runs version/help smoke checks.

#### Protocol-backed Emacs adapter

`emacs/ailisp-harness.el` consumes only the public protocol client surface:

- When `ailisp-harness-protocol-transport-function` is set (tests/custom clients),
  requests are sent as protocol plists and responses checked for `:ok`/`:error`;
  when nil, the default bridge evaluates the public
  `ailh-protocols:protocol-control-default-call` through SLY/SLIME or an
  injected `ailisp-harness-eval-function`. All inspection commands
  (`ailisp-harness-kernel/plugins/sessions/session/agents/agent-trace`) use
  protocol `:inspect/*`/`:session/*` methods in both modes; no
  `ailh-control` render-form or mutable control-state path remains.
- `ailisp-harness-snapshot` displays protocol snapshots and stores its cursor;
  `ailisp-harness-events`/`ailisp-harness-follow-events` append cursor-followed
  events without duplicates; `ailisp-harness-approvals` renders pending approvals
  in `ailisp-harness-approval-mode` (`a` approve, `d` deny, `g` refresh, `q`
  quit); `ailisp-harness-prompt-pending-approvals` prompts via
  `ailisp-harness-read-approval-function` (default `y-or-n-p`) and sends
  `:approval/decide` decisions; `ailisp-harness-prompt` sends `:agent/prompt`.
- ERT tests cover injected protocol snapshot/events/cursor reconnect, protocol
  inspection commands using the public default-call bridge, protocol errors,
  approval buffer/prompt decisions, and buffer coercion without a live
  SLY/SLIME server.

### External integrations: MCP and LSP tools

`ailh-integrations` is a separate ASDF system depending on kernel/foundation,
`ailh-tools`, `ailh-agent`, and `ailh-llm`; it consumes the shared HTTP
transport and redaction helpers directly from `ailh-transport` (not
`ailh-llm-providers`). It never executes external tool results directly and
exposes every external capability through normal `tool-definition` /
`tool-executor` registrations so the M11 pipeline (permission, guards,
approval, sandbox, audit observers, timeout/cancellation) and M10 spill
services remain authoritative.

#### MCP client and manager

`mcp-server-config` supports `:stdio` (absolute existing command, explicit
arguments, canonical working directory, explicit environment) or `:http`
(absolute `http(s)` URL, validated headers). Stdio uses newline-delimited JSON
over an interactive SBCL subprocess through the shared transport process/framing
layer; HTTP uses the shared curl HTTP transport with
`Content-Type: application/json`, `Accept: application/json, text/event-stream`,
and `MCP-Protocol-Version`. Initialization sends client info/capabilities and
negotiates `+mcp-protocol-version+` (`2025-03-26`; also accepts `2024-11-05`),
then sends `notifications/initialized`. Requests have cooperative cancellation
and per-call timeout; cancelled/timed-out stdio requests send
`notifications/cancelled`. Results are validated as untrusted JSON with a
bounded 4 MiB result ceiling and mapped to typed `mcp-*` conditions (transport,
protocol, negotiation, JSON-RPC error, tool error, payload too large, timeout,
cancelled). Tool discovery paginates up to 32 pages/1000 tools and validates
input schemas against the supported JSON Schema subset. Tool calls project
text/resource/resource-link/image/audio content into bounded strings; resources
support paginated list/read.

`mcp-manager` owns settings-driven server configurations and active clients.
Configurations control allow/deny tool filters (exact names or trailing `*`),
eager or lazy loading, read-only auto-approval, and write approval requirements.
Eager servers install discovered tools at start; lazy servers install a
`mcp__<server>__load_tools` tool that loads tools on demand. Servers advertising
resources also install `list_resources`/`read_resource` tools. Tool ids are
`MCP__<SERVER>__<TOOL>` keywords with normal parameter definitions, remote host
mode, timeout, and permissions derived from read-only/destructive annotations
(high-risk/destructive writes require approval by default). Server instructions
become cacheable prompt sections (`:MCP-INSTRUCTIONS-<SERVER>`) when a prompt
registry is supplied. Manager startup isolates per-server failures into
diagnostics (`:registered`, `:loading`, `:ready`, `:lazy`, `:error`) without
hiding conditions from direct `mcp-manager-load-server` callers. Resource and
tool outputs that exceed M10 spill thresholds flow through the existing agent
loop/governor as artifact references and durable events.

#### LSP client and manager

`lsp-server-config` validates an absolute existing language-server command,
explicit arguments/environment/working directory, language id, timeout, and
canonical workspace roots (defaulting to the working directory).
`lsp-client` frames JSON-RPC with `Content-Length` headers over a local
subprocess, sends initialize with workspace folders and navigation capabilities,
handles server requests/notifications while waiting for matching responses, and
sends `$/cancelRequest` on timeout/cancellation. Results for definition,
references, document symbols, workspace symbols, and pull diagnostics are
validated and normalized (Location/LocationLink, DocumentSymbol/SymbolInformation,
Diagnostic) into JSON strings with bounded size.

`lsp-manager` starts configured servers (recording per-server diagnostics and
errors) and `install-lsp-tools` registers five read-only remote tools:
`:lsp_definition`, `:lsp_references`, `:lsp_document_symbols`,
`:lsp_workspace_symbols`, and `:lsp_diagnostics`. Path-based tools call
`authorize-tool-path` using the active permission's canonical filesystem-read
roots and additionally require the target to be inside the selected server's
workspace roots; violations signal `tool-permission-denied` before any server
request. Unknown server ids signal `lsp-unknown-server`. Each handler forwards
the execution context's cancellation token and timeout, and starts/initializes
a configured client lazily if needed.

#### Security and limits

External MCP/LSP servers and their output are treated as untrusted data:
schemas and protocol envelopes are validated, payloads are bounded, process
launching avoids shells and inherits only explicit environments, and fail-closed
permission/approval/sandbox behavior applies to registered tools. M25.4 adds
guarded MCP prompts/subscriptions/elicitation/sampling/roots/OAuth authorization
and LSP document sync/format/rename/code-action tools; remaining limits include
HTTP server-initiated callbacks, interactive OAuth authorization-code/PKCE and
discovery, background notification push, LSP workspace file operations/push
diagnostics/completion, and non-stdio LSP transports.

### Advanced LSP/MCP capabilities

`ailh-integrations` extends M17 without changing the kernel or default
TUI path. New typed conditions are `mcp-authorization-error`,
`mcp-capability-error`/`mcp-sampling-error`/`mcp-elicitation-error`,
`lsp-capability-error`, and `lsp-edit-error`.

#### MCP advanced capabilities

- **Configuration:** `mcp-server-config` gains `:authorization`, `:roots`,
  `:sampling-policy` (`:disabled`/`:allow`), `:sampling-max-tokens` (1–32768,
  default 1024), and `:elicitation-policy` (`:disabled`/`:ask`). Authorization
  is HTTP-only and rejected on stdio or when raw `Authorization` headers are
  present; roots are deduplicated canonical directories converted to `file://`
  entries; invalid policy/URL/env/root values signal `invalid-integration-config`.
- **Authorization (`mcp-auth.lisp`):** `mcp-authorization-provider` variants
  resolve secrets only from environment variables (injectable getenv for tests)
  or OAuth token endpoints: environment bearer, OAuth client-credentials, and
  OAuth refresh-token grants. Tokens are cached with expiry under a mutex,
  invalidated and retried once on HTTP 401, sent as `Authorization: Bearer ...`,
  and never logged; token-endpoint HTTP/JSON errors map to
  `mcp-authorization-error` with secrets redacted. Config/effective
  descriptions expose only type/URL/client-id/env names/scope.
- **Client capabilities:** initialize advertises resources subscription/list
  changed, prompts list changed, roots list changed, `sampling` only when policy
  is `:allow` and a handler exists, and `elicitation` only when policy `:ask`.
  Stdio request reading handles server-initiated `ping`, `roots/list`,
  `elicitation/create`, and `sampling/createMessage`; HTTP bodies record
  notifications but reject server-initiated requests with `mcp-protocol-error`
  (fail closed).
- **Prompts:** `mcp-client-list-prompts` paginates/validates prompt descriptors
  and argument metadata; `mcp-client-get-prompt` validates string arguments and
  projects text/resource/resource_link/image/audio content to bounded text.
  Manager installs `LIST_PROMPTS`/`GET_PROMPT` tools when capabilities include
  `prompts`, with low-risk read-tool approval policy.
- **Resource subscriptions:** `mcp-client-subscribe-resource`/
  `unsubscribe-resource` issue JSON-RPC calls; `notifications/resources/updated`
  (and other server notifications) are validated and stored in a bounded
  100-entry client queue (`mcp-client-notifications`,
  `mcp-client-clear-notifications`). `mcp-client-poll-notifications` drains the
  queue and, for stdio with positive timeout, sends a bounded `ping` to flush
  pending input. Manager installs `SUBSCRIBE_RESOURCE`/`UNSUBSCRIBE_RESOURCE`/
  `POLL_NOTIFICATIONS` when resources advertise subscribe support; notification
  updates are observable through tools/API (no background reader thread).
- **Elicitation:** `elicitation/create` supports bounded messages (8 KiB),
  flat primitive JSON schema properties (string/number/integer/boolean, max 32,
  required validation), and `accept`/`decline`/`cancel` responses. With
  `:elicitation-policy :ask`, a client/manager handler or the active tool
  execution question hook is asked for a JSON object; valid schema-conforming
  replies become `accept` with content, non-JSON/cancel replies decline, and no
  hook declines. Disabled clients return `-32601`; malformed schemas return
  `-32602`; handler errors return `-32603`.
- **Sampling:** `sampling/createMessage` validates 1–64 text messages (max
  integration payload), optional system prompt (64 KiB), temperature [0,2],
  stop sequences (≤16), model preferences, and clamps `maxTokens` to the
  configured per-server limit. A handler (client/manager injection or runtime
  provider-backed closure) returns assistant text/model/stop reason; disabled
  capability returns `-32601`, malformed inputs `-32602`, handler failures
  `-32603`. Runtime `make-runtime` accepts `:mcp-sampling-handler`,
  `:mcp-sampling-provider`, and `:mcp-sampling-model`, builds a
  `complete-once-with-context` handler from the context provider registry when
  available, exposes `runtime-mcp-sampling-handler`, and preserves it across MCP
  reload; CLI profiles pass profile provider/model. Sampling never exposes
  harness tools to the server.
- **Roots:** configured roots are returned for `roots/list`; client/manager
  set-roots operations validate paths and send `notifications/roots/list_changed`
  after initialization; diagnostics include root URIs.
- **Manager tools:** prompt/subscription tools are registered through the same
  `_mcp-register-tool` path (definition, handler, permission), with dynamic
  `*mcp-active-execution-context*` binding so elicitation can use the active
  question hook and calls inherit cancellation/timeout/audit/spill behavior.

#### LSP document sync and guarded editing

- **Client state:** `lsp-client` tracks open documents (URI/path/language/
  version/text). `lsp-client-did-open`, `lsp-client-did-change`,
  `lsp-client-did-close`, `lsp-client-sync-document`, and
  `lsp-client-open-documents` maintain monotonic versions and select identical
  content no-ops; documents are validated/bounded and reads are UTF-8.
- **Capabilities/requests:** initialize advertises UTF-16 positions,
  synchronization, formatting, rename literal support, code actions,
  workspaceEdit/documentChanges/applyEdit/workspaceFolders/configuration, and
  publishDiagnostics metadata. Capability checks (`lsp-capability-error`) guard
  formatting/rename/codeAction/executeCommand. Server requests now handle
  `workspace/applyEdit` (explicit handler only), `workspace/workspaceFolders`,
  capability register/unregister, and progress creation.
- **Formatting/rename/code actions:** `lsp-client-format-edits`/
  `lsp-client-format-document` normalize `TextEdit[]`; `lsp-client-rename-edit`/
  `lsp-client-rename` parse `WorkspaceEdit` (`changes`/`documentChanges`, both
  text-document versions and resource operation metadata); `lsp-client-code-actions-data`/
  `lsp-client-code-actions` parse commands/edits with limits (200 actions, 10000
  edits, bounded text); `lsp-client-execute-command` requires
  `executeCommandProvider` and supports a per-call apply-edit handler.
- **Safe edit application:** `lsp-edit.lisp` converts UTF-16 positions to
  character offsets (including surrogate pairs), rejects out-of-range/inverted/
  overlapping edits, applies edits deterministically, and checks result size.
  Manager apply helpers authorize every target with `authorize-tool-path :write` plus selected-server workspace-root containment, reject file
  create/rename/delete operations, validate open-document versions against the
  edit, read/apply/write through guarded boundaries, and resynchronize open
  server documents. Default server `workspace/applyEdit` responses return
  `applied:false`; the code-action command path supplies a handler that applies
  through the same authorized pipeline without re-locking the client.
- **Tools:** 9 new tools are installed alongside the 5 navigation tools:
  `lsp_open_document`, `lsp_change_document`, `lsp_close_document`, `lsp_format`,
  `lsp_apply_format`, `lsp_rename`, `lsp_apply_rename`, `lsp_code_actions`, and
  `lsp_apply_code_action`. Preview/sync tools are low risk/no approval; apply
  tools are medium risk with approval and filesystem read+write roots; all
  handlers sync current disk or explicit buffer text before requests, use
  cancellation/timeout, return bounded JSON, and flow through M11 audit/approval
  and M10 spill projection. LSP diagnostics include open-document summaries;
  runtime sanitization exposes them safely.

### Provider capability catalog, model routing, remote client, and telemetry

M25.5 extends existing provider, control, and observability systems without
changing the kernel, default TUI path, or M19–M25.4 behavior.

#### Provider capability catalog

- `model-capability` adds advisory boolean flags
  `supports-streaming-v2-p`, `supports-system-prompt-p`,
  `supports-temperature-p`, `supports-max-tokens-p`,
  `supports-tool-choice-p`, `supports-parallel-tool-calls-p`,
  `supports-audio-p`, `supports-video-p`, and `supports-documents-p` (validated,
  defaulting conservative for existing catalog entries). `model-capability-feature-p`
  maps feature keywords to flags, `model-capability-features` returns supported
  features, and `model-capability-plist` emits the safe descriptor.
  `+model-capability-feature-keywords+` defines the supported feature vocabulary.
- `provider-adapter-features` reports adapter-level features (`:streaming`,
  `:streaming-v2`, tools/system/temperature/max-tokens/images/files/documents
  for HTTP adapters; OpenAI-compatible adds `:reasoning-effort` when configured).
  `provider-capability-catalog` composes provider-id/kind/default-model/safe
  summary, credential availability, adapter features, model descriptors, model
  count, and merged features. Routing providers include their safe target/
  fallback summary.
- Config `:model-capabilities` plists accept all new flags; runtime
  `runtime-model-report` includes `:provider-catalog` and the richer
  `:model-capability`/`:capabilities`, and CLI `model` prints the new flags,
  provider features, and route targets/fallback policy.
- `provider-list-models` lists supported models for a provider: the base
  `llm-provider` method returns the configured capability catalog, while HTTP
  providers optionally query a single GET `/models` endpoint (`refresh t`),
  using OpenAI-compatible `<base-url>/models` or DeepSeek's
  `https://api.deepseek.com/models` (derived from `/anthropic` bases) with
  provider authentication. Responses accept an array, `data`, or `models`,
  deduplicate in order, validate model identifiers, bound results to 512 models
  and 256 characters, merge local capability metadata, map HTTP/transport
  failures through provider error handling, and never include secrets.
  `runtime-model-report` accepts `:refresh-models` and adds
  `:models`, `:model-list-source`, `:model-list-remote-p`, and
  `:model-list-count`; CLI `models [PROVIDER-ID] [--refresh|--offline] [--json]` auto-refreshes when a credential is available, falls back to the
  catalog with a `remote-error` diagnostic on automatic failure, propagates
  errors with explicit `--refresh`, and reports only catalog data with
  `--offline`.

#### Model routing and fallback (`src/llm/routing.lisp`, moved from providers in M31)

- `model-route-target` holds a target provider id, optional model override,
  and optional `:requires` feature list (validated against the model feature
  vocabulary). `routing-provider` is an ordinary `llm-provider` registered
  under a route id in the provider registry; it holds ordered targets (1–16),
  a `:fallback-on` list, registry reference, optional diagnostics callback, and
  the last invocation attempt records.
- Route configuration plists (`:id :targets :fallback-on`) are validated with
  typed `invalid-model-route`; self-targeting and targeting another routing
  provider are rejected (installation validates targets exist). Default
  fallback kinds are timeout/rate-limit/transient/response/unexpected/
  authentication/unknown-provider; `NIL` disables fallback. Profiles accept
  `:model-routes`, invoked after provider installation; route provider default
  model derives from the first target's explicit or provider-configured model.
- Invocation (`provider-complete`, `provider-stream`, `provider-stream-v2`)
  resolves each target provider, derives the effective model (target override,
  provider configured model, or request model), rebuilds the request only when
  the model changes, checks `:requires` against `provider-model-capability`
  (missing catalog entry or missing feature marks the target ineligible), and
  invokes the target error-safe boxed as provider errors. Fallback happens only
  on configured failure kinds and only when another target exists; streaming
  fallback applies to stream setup (once a stream is returned, mid-stream
  failures propagate unchanged). All-ineligible routes signal
  `provider-invalid-request-error` with code `:no-eligible-target`.
  Attempt records expose target/provider/model/status/reason/safe condition
  metadata; diagnostics callbacks receive safe route/from/to/attempt/reason
  plists and are wired to the context diagnostics sink at profile installation.

#### Single-user remote control client (`src/control/client.lisp`)

- `control-client` wraps either user-supplied input/output streams
  (`make-control-stream-client`) or an SBCL loopback TCP socket
  (`connect-control-socket-client`, host restricted to `127.0.0.1`/`localhost`,
  port 1–65535, optional setup timeout). It is thread-unsafe and single-user by
  design; socket clients own/close their stream/socket.
- `control-client-request` assigns sequential request ids, writes a versioned
  token-authenticated envelope, reads/validates the response envelope, verifies
  id correlation, and returns the envelope. `control-client-call` returns
  `:result` or signals `control-remote-error` carrying server code/details and
  the response; transport failures signal `control-client-transport-error`.
  Helpers provide ping/capabilities/snapshot/follow with last-cursor tracking.
- CLI adds `serve socket [--port N]` (requires auth token like `serve control`,
  binds `127.0.0.1`, prints the listening line with actual port, runs until
  stopped) and `remote` (`ping|capabilities|snapshot|follow|approvals|questions|request METHOD [--params-file FILE]`) over loopback with token requirement and
  remote-code-to-exit-code mapping. Control host capabilities advertise
  `:remote-control`, `:socket-client`, `:model-routing`, and
  `:provider-capability-catalog`. This is not multi-user/TLS deployment; remote
  hosts are expected to be reached via SSH/local port forwarding.

#### OTLP traces, metrics, and telemetry summary (`src/observability/telemetry.lisp`)

- `otlp-trace-payload` derives deterministic `resourceSpans` from session events:
  turn spans and child model/tool step spans (only step-start/end and assistant
  attempts create step spans), 32-hex trace ids, 16-hex span ids/parent ids via
  deterministic FNV-1a hashing, status codes, start/end times from the exporter
  `:timestamp-function` or sequence-derived fallback, and token attributes from
  assistant-attempt responses.
- `otlp-metrics-payload` builds cumulative `resourceMetrics` sums (aggregation
  temporality 2, monotonic) for session events, completed turns, model steps,
  tool calls, tool errors, and prompt/completion/total token totals.
  `session-telemetry-summary` exposes the same counts/tokens locally.
- `otlp-exporter` adds validated `traces-endpoint`/`metrics-endpoint` slots;
  when omitted they derive from a `/v1/logs` endpoint to `/v1/traces` and
  `/v1/metrics` or append `/v1/<signal>` otherwise. `otlp-export-traces`/
  `otlp-export-metrics` and session-handle convenience exporters perform one
  synchronous JSON POST per signal; `export otlp --signal logs|traces|metrics`
  keeps logs as the default. Export remains outbound and never mutates the
  durable session log; there is no protobuf/gRPC, async retry queue, generic
  per-tool-call span, or distributed context propagation.

### Observability, quality gates, and distribution

#### Runtime metadata and error-code reference

`ailh-kernel` exposes `+ailisp-harness-version+`/`+ailisp-harness-commit+`,
`ailisp-harness-version-string`, and `ailisp-harness-runtime-info` (implementation,
implementation version, version, commit). The commit ID is injected at build
time through `AILISP_HARNESS_GIT_COMMIT` from
`git describe --tags --always --dirty`; the CLI version output includes the
commit ID, and `VERSION` at the repository root records `0.3.1`.

`ailh-control` adds `control-error-code-reference` and
`control-error-code-find` in `errors.lisp`, describing the stable control
protocol codes (request/version/auth/cursor/approval/question/timeout/busy/
transport/not-found/failed/internal), provider failure kinds, CLI exit codes,
and retryability/notes. The reference is plain immutable-on-read data so clients
and diagnostics can render consistent codes; see [error-codes.md](error-codes.md).

#### Control-host and CLI session inspection

The control host adds five methods: `:session/projection` (durable session
metadata, generation, event/message/trace counts, tool/token usage, compaction
state, and opt-in projected messages/trace), `:session/search` (linear
case-insensitive-by-default event search with sequence/type/event matches and
case-sensitivity option), `:errors`/`:inspect/error-codes` (the error-code
reference), and `:diagnostics/report` (runtime info, protocol version, health
`:ok`, capabilities, diagnostics summary, and error codes). Capabilities
advertise `:session-projections`, `:session-search`, `:error-codes`, and
`:diagnostics-report`. The CLI exposes these as `sessions projection SESSION-ID [--with-messages] [--with-trace]`, `sessions search SESSION-ID TEXT [--case-sensitive]`, `errors`, and `diagnostics report`. Kernel diagnostics additionally expose `:plugin-states`, `:service-graph`, `:scoped-contributions`, and `:health` through `kernel-data`, `control-host-diagnostics`, `:diagnostics/report`, and the additive query methods `:inspect/kernel-plugin-states`, `:inspect/kernel-service-graph`, and `:inspect/kernel-contributions`.

#### OTLP/HTTP JSON log exporter

`ailh-observability` is a separate ASDF system (`src/observability/`, extracted
from `ailh-control` in R5-01) depending only on `ailh-kernel`,
`ailh-foundation`, and `ailh-session`. `otlp-exporter` validates an absolute
`http(s)` endpoint, explicit header alist, service/scope/version metadata,
positive timeout, record batch limit, and transport. `otlp-log-payload` builds
an OTLP JSON `resourceLogs` payload (canonical event S-expression bodies plus
event-type/sequence/session/turn/step attributes and optional timestamps),
`otlp-export-events` batches records within the limit, and `otlp-export-session-log`/
`otlp-export-session-handle` read durable session logs and POST batches via an
injected `http-transport` or the default shared curl transport, accepting 2xx and
mapping transport/protocol failures to `otlp-export-error`. The session log
remains the runtime source of truth; OTLP export is outbound and synchronous.
See [observability.md](observability.md).

#### Quality gates, benchmarks, coverage, and packaging

- `scripts/bench.sh` runs `scripts/benchmark.lisp` on a deterministic synthetic
  event workload (default 40 turns × 13 events, 2 iterations) and verifies the
  second log's encoded digest matches the first, then runs
  max(10, ITERATIONS) cycles of profile/plugin-tree resolution, bootstrap-host
  startup, scoped service lookup, prompt assembly, agent loop with real built-in
  tool execution, runtime assembly/idempotent close, file-backed session
  persistence/reopen, and OTLP trace/metric derivation with structural
  invariant and digest gates. Service registries cache child-overlay effective
  lookups with mutation-generation invalidation (AP6-04); timings are
  informational; see `docs/performance.md` and
  `docs/performance-baseline.sexp`.
- `scripts/check-acceptance.sh` and the `:ailh-acceptance` suite (also
  run by the full FiveAM suite) exercise real CLI subprocess, local HTTP
  OpenAI-compatible SSE provider, built-in tools, durable session lifecycle and
  resume, interactive approval, profile MCP stdio integration, and OTLP HTTP
  traces/metrics export; see `docs/acceptance.md`.
- Optional live acceptance (`scripts/check-live-acceptance.sh` +
  `scripts/live-acceptance-verify.lisp` + `examples/profiles/live-acceptance-*.sexp.example`)
  is outside `check.sh`: it requires explicit `AILISP_HARNESS_LIVE_E2E=1`,
  provider key/env, and a user-edited profile with a market-data MCP; missing
  gates skip (exit 0), preflight validates config/credential/kind mismatch
  without network, a prominent token/cost warning precedes any live request,
  and post-run verification requires a non-empty final answer plus successful
  `MCP__*` tool result when MCP checking is enabled. Optional user-supplied
  token prices produce a local estimated cost summary from session token totals
  (explicitly not a provider invoice). The `:ailh-live-acceptance`
  suite (95 checks) tests skip gates, templates/dry-run, price validation and
  estimation, and local-mock orchestration deterministically.
- Optional market-data MCP health (`scripts/check-market-mcp.sh` +
  `scripts/market-mcp-health.lisp` + `examples/profiles/market-mcp.sexp.example` +
  `examples/market-data-mcp/market-data-mcp-wrapper.sh.example`) assembles the
  profile runtime with no LLM provider call, reports per-server status and
  filtered tools, and optionally executes one tool through the guarded pipeline;
  the `:ailh-market-mcp` suite (88 checks) covers it deterministically.
- `scripts/run-tests.sh` runs the full FiveAM suite; `run-tests` writes
  `build/reports/fiveam-junit.xml` and `build/reports/fiveam-summary.txt`
  (overridable via `AILH_TEST_REPORT_DIR`). The test system is organized by
  module directory and includes deterministic `:ailh-property`,
  `:ailh-portability`, and `:ailh-stress` suites (`AILH_STRESS_SCALE` scales
  stress workloads; default 1).
- `scripts/check-coverage.sh` runs the full FiveAM suite under SBCL `sb-cover`
  instrumentation, emits `coverage/lcov.info` and `coverage/summary.txt`, counts
  only `src/` system files, and fails below `AILISP_HARNESS_COVERAGE_MIN`
  (default 40%).
- GitHub Actions runs `./scripts/check.sh` and uploads the `test-reports`
  (`build/reports/fiveam-junit.xml`, `build/reports/fiveam-summary.txt`) and
  `coverage-report` (`coverage/lcov.info`, `coverage/summary.txt`) artifacts
  even when the gate fails.
- `scripts/build-executable.sh` saves a standalone SBCL executable with
  `cli-main` as toplevel and injects the Git commit ID from
  `git describe --tags --always --dirty` (or `AILISP_HARNESS_GIT_COMMIT`).
  `scripts/build-release.sh` builds a reproducible source tarball from
  Git-visible files plus `BUILD-MANIFEST.sexp`, normalizes mtimes/ownership and
  gzip headers, and writes `.sha256`. The manifest records the product
  version/license, Git commit, `git describe` commit ID, and dirty state, Lisp
  implementation/version, ASDF version, dependency versions, build
  configuration, and target platform; `check-release.sh` verifies those fields
  and the executable's version/commit output, asserts two builds share a
  digest, and smoke-tests the extracted CLI and standalone executable.
- `scripts/check.sh` runs clean compilation of every system (including
  observability), FiveAM tests (including acceptance), Emacs checks, CLI smoke
  tests, README consistency checks, benchmark/stability, coverage
  gate, and release checks from one command.
- `scripts/check-docs.sh` (helper `scripts/docs-consistency-check.lisp`) checks
  `README.md` for valid fenced code blocks and relative links; optional
  `PROJECT_ROOT` argument supports isolated testing.

### Default runtime assembly and Profile v2

`ailh-runtime` sits above the capability systems and below the CLI as a
standalone system (`src/runtime/`, extracted in R5-02). It does not add kernel
knowledge: it composes existing prompt/context, tool pipeline, session,
orchestration, product-adapter, and integrations systems into the default agent
runtime, and capability modules never import it.

- `runtime-configuration` is built by `make-runtime-config` or
  `runtime-config-from-profile-plist`. It resolves workspace roots/directories
  and instruction files, additional read-only roots, sandbox/approval/network
  settings, validated MCP/LSP server configs (with relative paths resolved
  against the profile directory), skill directories, enabled/disabled tool
  names, and context-window/compaction/spill/artifact options. Invalid values
  signal `invalid-runtime-config`; CLI profile loading wraps these as exit-code
  `4` profile errors.
- Context budgets follow the selected model capability's `:context-window` when
  the profile leaves `:context-window` unset; an explicit profile
  `:context-window` is capped at the model capability and the model report
  records whether the window is `:profile`, `:model-capability`, `:default`, or
  `:model-capability-capped`. The schema fallback default is 32768, and the
  primary agent `max-turns` default is 24 (TUI composition 32).
- `make-runtime` accepts an optional `:service-registry` (the bootstrap host
  kernel service registry in production profile boot). It resolves prompt
  registry, workspace instructions, context budgets/compaction/spill, content
  and attachment stores, security/execution services, tool
  registry/executor, model gateway, agent manager, skills/workflow/subagent,
  orchestration runtime, and MCP/LSP managers through plugin service contracts
  first, validating contract version and component type. The
  `runtime-capability-registry` and context bindings remain a compatibility
  bridge and fallback for legacy/standalone callers; direct construction
  fallback is used only when a service is absent (explicit partial/empty trees
  or callers without a service registry). AP5-04 marks
  `runtime-capability-plugin`/`make-runtime-capability-plugin` deprecated:
  construction signals the warning condition
  `runtime-capability-plugin-deprecated`, and
  `plugin-deprecation-diagnostics` exposes structured warning guidance that
  bootstrap host diagnostics include for loaded legacy capability plugins. It derives MCP/LSP manager behavior
  and skill/workflow/orchestration wiring from resolved services and starts
  compatibility MCP/LSP managers only when no plugin manager is present.
  Per-server manager errors are isolated and reported by `runtime-diagnostics`;
  `runtime-close` closes managers idempotently.
- **Production profile host composition (AP5-01):** `load-headless-profile`
  builds the runtime configuration before assembly, installs the compatibility
  capability bridge, translates runtime config into effective core plugin row
  config (`compose-runtime-profile-plugin-tree`) — preserving explicit row
  config overrides, selecting file storage providers when artifact/attachment
  directories are configured, and adding runtime-enabled builtin/orchestration/
  MCP/LSP rows for default non-explicit trees — then activates/starts the
  bootstrap host plugin tree before creating the runtime with the kernel service
  registry. Explicit profile trees remain authoritative (including explicit
  empty trees and `:start-plugins` semantics); legacy plugin-directory loading
  and direct `make-runtime` callers stay compatible. `bootstrap-adopt-plugin-tree`
  records the translated tree on the host so diagnostics and health inspect the
  same tree that activates.
  AP5-05 also resolves the effective web policy from the active
  `:builtin-tools` service (`runtime-web-config`), so profile-row `:web-config`
  values drive readiness, diagnostics, effective-config output, and fallback
  tool registration; explicit-tree profiles discover external plugin descriptors
  from the per-user plugin store and profile `:plugin-directories` while
  loading only active rows.
  `runtime-diagnostics` includes a `:readiness` summary (per-MCP status,
  usable/ready flags, reason/message; web fetch/search status, credential env
  availability boolean, network policy and degradation reason) and adds
  non-ready MCP servers or configured-but-unready search backends to `:issues`
  without exposing credential values. CLI `run`/`chat` print `[diagnostic]`
  warnings from those issues before starting, and `diagnostics summary` /
  `health` provide readable readiness views.
  MCP server instructions are registered into the shared prompt registry.
- Runtime context keys expose the runtime, tool registry, and tool executor
  (`context-runtime`, `context-runtime-tool-registry`,
  `context-runtime-tool-executor`) so plugins loaded after runtime creation can
  contribute tools/services. `:enabled-tools`/`:disabled-tools` filter installed
  tools; MCP lazy loading should use per-server allow/deny filters.
- `runtime-create-agent` creates an agent using the runtime registry/executor,
  a per-model token meter and `context-governor` (`ailh-context-bridge`) using
  the resolved compaction/spill policies and content store, system prompt
  combined with assembled prompt sections (including scoped `:prompt`
  contributions without snapshotting root contributions into agent-local
  registries), durable workspace instruction sync, and an
  optional host-provided session handle/checkpoint function. The control host
  prepares session handles/event logs/hooks and passes them to `:agent-factory`;
  CLI `run`/`chat`/`serve` use `runtime-make-agent-factory`, eliminating the
  old default empty tool executor path for assembled profiles. `make-runtime`
  accepts an optional `:scope` (host profiles pass the kernel root scope) and
  `runtime-create-agent` accepts an optional per-agent `:scope`, `:preset`, and
  `:preset-overrides`. Every agent receives an owned child context and child
  scope (under the explicit scope, runtime scope, or registry-attached root
  scope, or standalone when none exists) with scoped tool, prompt, skill,
  provider, and model-gateway overlays so plugin/preset contributions resolve
  without manual context injection. Scope changes from plugin start/stop refresh
  agent-visible tool schemas, provider lookups, prompt sections, and skill
  catalogs; sibling agents remain isolated (ADR-0165, ADR-0172).
  `dispose-agent` releases owned scope/context resources idempotently without
  deleting event/session history, `runtime-close` disposes tracked agents
  (`runtime-agents`, diagnostics `:agents`), and lifecycle instances own child
  scopes/contexts released by `dispose-agent-instance`.
- `runtime-effective-config` returns sanitized configuration (environment entry
  names and HTTP header names only, never header/env values) plus live prompt
  sections, registered tools, skills, and manager diagnostics. CLI `config dump`, `schema dump`, and `diagnostics` append runtime effective config,
  schema, and live diagnostics respectively.
- Profile v2 supports runtime/safety keys `:workspace-root`,
  `:workspace-directory`, `:additional-roots`, `:sandbox-mode`,
  `:approval-policy`, `:allow-network-p`, `:enabled-tools`,
  `:disabled-tools`, `:instruction-files`, `:instruction-max-file-bytes`, and
  `:instruction-max-total-bytes`, plus plugin-tree composition keys
  `:plugin-bundles`, `:disabled-plugin-bundles`, `:plugins`, `:start-plugins`,
  and `:trusted-plugins`. MCP/LSP servers, skills/workflows, web policy, and
  context budgets/compaction/artifacts are configured in core plugin row
  `:config` (for example `:core/mcp` `:servers`, `:core/builtin-tools`
  `:web-config`, `:core/context-budgets` `:context-window`/`:output-reserve`/
  `:pressure-threshold`/`:critical-threshold`); legacy `:mcp-servers`,
  `:lsp-servers`, `:skill-directories`, and `:context` remain accepted through
  compatibility adapters with deprecation warnings.

Known M19 limits: a runtime shares one tool registry/executor and approval
hook across its agents; MCP/LSP managers start per CLI process and are closed
on teardown. Streaming/approval interaction is supplied by M20/M21 above.

### Built-in tools and guarded execution

`ailh-builtins` supplies the default baseline tool catalog while
preserving the tool-definition/executor separation and the M11 guarded pipeline.
`register-builtin-tools` is called by `make-runtime` after the runtime registry,
executor, content store, and policies exist; plain tool registries remain
unpopulated unless a caller explicitly registers tools.

- **Definitions and permissions** — `builtin-tool-definitions` describes
  `read`, `write`, `edit`, `apply_patch`, `glob`, `grep`, `bash`, `web_fetch`,
  `web_search`, `ask_user_question`, and `read_artifact`. Runtime registration
  installs handlers and `tool-permission` declarations bound to canonical
  workspace/additional roots: read/glob/grep low risk read-only, write/edit/
  apply_patch medium risk workspace-write, bash high risk requiring approval
  and a shell executable/working-directory allowlist, web/interaction/artifact
  low risk. `:enabled-tools`/`:disabled-tools` filter the installed catalog.
- **Filesystem boundary** — relative paths resolve against the workspace
  directory; lexical normalization rejects NUL/empty paths and canonical
  authorization resolves symlinks before containment and sandbox checks.
  `glob`/`grep` walk directories with lstat and skip symlinks and non-regular
  files; reads/output are byte/line/result bounded; `write` optionally creates
  missing parent directories only after authorizing the nearest existing
  ancestor; edit/patch operate atomically after validating all replacements.
- **Process boundary** — `bash` runs `/bin/sh -c` through `run-tool-process`
  with an explicit clean environment (`LANG=C` unless supplied), workspace
  working-directory containment, executor/tool/user timeout minimum,
  cooperative cancellation, process-tree termination, sandbox backend wrapping,
  and bounded stdout/stderr. Bytes beyond the cap are marked truncated.
- **Web policy and transport** — `web-config` validates allowed/denied
  domains, `:allow-private-network-p`, redirect/byte/timeout bounds, and search
  backend settings (`:none` default, `:tavily`, or `:brave` with explicit
  endpoint and environment credential name). Profile validation rejects explicit
  web enablement when `:allow-network-p` is NIL and rejects explicitly enabled
  web without a backend unless `:search-backend :none` is declared for
  web_fetch-only use; external search/news MCP servers are the supported
  alternative. `web-transport` is injectable (`function` transport for tests)
  with a binary-safe curl fallback; requests validate HTTP(S) URLs, reject
  credentials/unsupported schemes, enforce sandbox network access and domain
  policy per hop, follow bounded redirects, cap response bytes, and wrap output
  in untrusted-external-content markers. `web_fetch` stores every raw response
  as a `:web-content` artifact (textual bodies as identity text; PDF/binary
  bodies as base64 with encoding metadata), extracts HTML/XHTML into bounded
  Markdown (title/date/body, dropping scripts/styles/navigation/footer noise)
  and extracts PDF text from uncompressed streams natively or via the optional
  bounded `pdftotext` fallback for compressed PDFs. PDF extraction supports
  1-based `:pdf-pages` selectors, bounded page limits (`:max-pdf-pages` /
  `:web :max-pdf-pages`, default 20, max 100), and `[page N]` labels with
  `pages:`/`pages-truncated:`/`missing-pages:` wrapper fields, plus
  `total-pages:`/`unread-pages:` derived from the PDF page tree/page objects
  with an optional bounded `pdfinfo` fallback when native parsing cannot
  determine the count; output reports `content-format`, `extractor`
  (`builtin`/`pdftotext`/`builtin-html`/`raw`/`none`), artifact locator,
  metadata, and non-fatal extraction notices alongside the extracted body. `web_search` supports
  topic/time-range/days/start-end dates and include/exclude domain filters,
  retains `published_date` and `score` metadata, and marks results untrusted.
  No credentials are hardcoded.
- **Interaction and artifacts** — `ask_user_question` uses a
  `question-hook` bound by the control host, which creates a pending question,
  emits events, blocks until an answer arrives, and handles timeout or run
  cancellation with `tool-question-error`. Direct runtimes without a hook fail
  closed. `read_artifact` retrieves bounded slices from the runtime content
  store, making M10 spill artifacts available to agents.
- **Observability** — built-ins reuse permission/sandbox/approval/side-effect
  audit events, side-effect intent checkpoints, executor metrics, and context
  governor spill. `runtime-diagnostics` includes sanitized `:web` policy,
  registered tools, and `:readiness`/`:issues` diagnostics for MCP servers and
  web fetch/search degradation (credential env availability is reported as a
  boolean, never a value); Profile v2 dumps include `:web` without
  environment/header values.

Known M20 limits: `grep` regex is a small subset, `glob`/`grep` skip symlinks,
shell execution is one-shot without PTY/job control or per-child executable
allowlisting inside the shell, curl/web responses are downloaded then bounded
(HTML extraction drops scripts/styles/navigation/footer and does not execute
JavaScript; PDF page selection is bounded by `:max-pdf-pages`, compressed PDF
fallback requires an installed `pdftotext`, native uncompressed page numbering
follows content-stream order, total-page fallback requires an installed
`pdfinfo` (unknown counts are omitted), and encrypted/scanned PDFs without a text layer
remain unreadable and should be handled as artifact-only), Tavily and Brave are
built in as search backends
(injected search functions receive query/limit only), and approval/question
hooks are shared by agents in one runtime. Interactive approval presentation is
supplied by M21.

### Interactive CLI/TUI, live events, and human commands

M21 connects the control event stream to terminal workflows without changing
the M20 tool pipeline or session formats:

- **Agent hook seam:** `agent-hook-set` gains `:tool-event` callbacks
  (`:started`/`:finished` with tool/call/status/outcome/condition/projected
  observation); `context-controller` gains `agent-compact-context` for
  on-demand compaction. The agent loop emits these hooks without knowing about
  clients or renderers.
- **Control host bridge:** assistant-stream events become `assistant.delta`,
  `assistant.tool-call-delta`, `assistant.usage`, `assistant.stream-finished`,
  and `assistant.block`; pre-step/tool/turn hooks add `turn.started/finished`,
  `step.started/finished`, `tool.requested/started/finished/denied/failed`;
  run summaries carry token usage. Events use the existing bounded sequence
  ring, cursor follow, resync, and protocol-v1 safe wire data; capabilities add
  `:live-events`, `:streaming`, `:human-commands`, `:interactive-control`.
- **Human commands:** `human-command-registry` stores normalized commands and
  handlers; `control-host-dispatch-human-command` emits started/finished/failed
  events, appends `:human-command` extension events to the attached session
  log, and never injects model messages. CLI installs `/help`, `/session`,
  `/resume`, `/model`, `/permissions`, `/skills`, `/compact`, and `/quit`.
- **Streaming CLI and TUI:** `ailh-cli` runs agents asynchronously and
  polls cursor batches, rendering streamed assistant text, tool cards/progress/
  result previews, usage/step/turn/status lines, and errors. Approval prompts
  show tool/arguments/risk and decide through `control-host-decide-approval`;
  question prompts answer through `control-host-answer-question`;
  non-interactive runs auto-deny approvals and auto-answer questions to avoid
  blocking. Ctrl-C sets a cooperative cancel flag handled by the event loop.
  `cli-event-renderer` and `cli-tui` share the same event rendering;
  `cli-tui` adds ANSI alternate-screen redraw, scrollback, status bar, tool
  cards, and history/slash-completion helpers. `--stream`/`--no-stream`,
  `--tui`/`--plain`, `--permission-mode`, `--approval-policy`, and `--add-dir`
  select behavior; permission flags rebuild a validated runtime config.

Known M21 limits: TUI input is line-oriented (no raw-mode editing or key
history navigation); Ctrl-C handling is SBCL-specific and cooperative; live
events are bounded in-memory cursor polling (slow clients resync from a
snapshot); non-interactive questions receive a placeholder answer rather than
being interactively resolved; rendering is plain text without markdown/images.

### Headless NDJSON, session visibility, and attachments

M22 exposes the existing control/session/context/provider machinery to scripts
and terminal users without adding a second runtime:

- **NDJSON renderer:** `cli-json-renderer` subclasses the event renderer and
  emits one versioned envelope per control event
  (`{"schema":"ailisp-harness.run.event","version":1,"type":..., "sequence":...,"run_id":...,"data":...}`). `cli-json-value` normalizes Lisp
  plists/keywords/t as snake_case objects/strings/booleans; errors become
  `cli.error` envelopes and preserve exit codes. `run -` reads bounded stdin;
  `--session-id` aliases `--session`. Schema documented in
  `docs/json-events.md`.
- **Session lifecycle:** `session-handle-update-metadata` merges metadata/title
  and rematerializes while preserving events; `session-handle-export-data`
  (`ailisp-harness.session.transcript` v1) and
  `session-handle-export-markdown` preserve event-log provenance and support
  cut sequences. Control host adds `:session/update`, `:session/fork`,
  `:session/export`, `:session/replay`, `:agent/context`, and `:agent/compact`
  methods with additive capabilities; session summaries include title/lineage
  and backend-derived activity time. CLI adds `sessions update/fork/export/replay/pick`, `--title/--format/--cut-sequence/--output`, `chat --pick-session`, `run`/`chat --continue`, and `--compact`.
- **Context/model visibility:** `agent-context-report` reports estimated
  tokens, pressure, budget, usage anchors, compaction policy/count/last event;
  `runtime-model-report` reports redacted provider summary, credential
  availability, capability catalog/context limits, reasoning effort, and
  provider model-list metadata; `runtime-prompt-report` reports prompt
  digest/sections and workspace instruction-chain sources/content. CLI
  `context`/`model` and slash `/context`/`/model` render these; `context SESSION-ID` also estimates session message tokens/pressure using the runtime
  budget registry. CLI `models` renders catalog/remote provider models with
  text or JSON output.
- **Provider/model config:** profile/provider `:model-capabilities` accepts
  capability instances, plists, or model strings and normalizes them;
  `llm-provider` gains safe default capability/summary/credential methods.
  Only `openai-compatible-provider` accepts `:reasoning-effort`
  (`:low`/`:medium`/`:high`), sends `reasoning_effort` in the request body, and
  exposes it in its summary; DeepSeek rejects it with a config error.
- **Attachments:** `service-ingest-attachments` resolves explicit `--attach` paths
  and whitespace `@path` tokens relative to the workspace directory, enforces
  canonical workspace/additional-root containment, rejects directories, NUL/
  binary data, invalid UTF-8, and files over 64 KiB, caps at 4 files / 128 KiB
  total, deduplicates by canonical path, appends bounded text blocks to the
  prompt, and emits `attachment.ingested` control events.
  `service-attachment-complete` provides bounded, hidden-filtered `@` completion
  under the workspace root (wired into `cli-tui-complete-input`).

Known M22 limits: NDJSON is stdout line output rather than a bidirectional
protocol; binary/image/PDF attachments and markdown-link syntax are deferred to
M25; attachment paths resolve relative to workspace directory; `--json` force
disables interactive approvals/questions; live session write handles prevent
concurrent metadata updates; reasoning effort is adapter-specific.

### Orchestration product integration

M23 keeps the Orchestration 2.0 engines separate from the user/product layer:

- **Runtime/session binding:** `orchestration-runtime` holds tool execution
  context, skill catalog, workflow registry, subagent manager, and the running
  runtime's tool registry/executor. `orchestration-session-state-for` lazily creates
  a task store and job manager over either a `session-log` or a durable
  `session-handle`, and synchronizes runtime job templates into each session.
  Orchestration tool handlers resolve the active session from
  `tool-execution-context-agent` → `agent-event-log`, so parent and subagent
  tools write to their own durable logs.
- **Layered skills:** `make-runtime` builds ordered layers from user config
  directories (`user-config-directories`: `$XDG_CONFIG_HOME/ailisp-harness/skills`,
  legacy `$HOME/.ailisp-harness/skills`, and/or fallback
  `~/.config/ailisp-harness/skills`; priority 10 and 9), `<workspace-directory>/skills`
  (workspace, 25), `<workspace-root>/skills` (project, 30), and configured
  `:skill-directories` from the active `:core/skills` row config (or legacy
  profile `:skill-directories`; profile, 40+). Existing directories are canonicalized
  and passed to `skill-catalog`; lazy `skill`, `skills list/reload`,
  `runtime-reload-skill-catalog`, and `/skill` operate on the same catalog.
  `orchestration-inject-skill-catalog` logs a durable catalog instruction only
  when skills exist, avoiding empty prompt pollution.
- **Model tools:** `orchestration-tool-definitions` registers the M15/M23
  capabilities with low-risk read tools and medium-risk mutating tools (no
  orchestration-level approval prompt; underlying filesystem/shell/web tools
  retain their own permissions/sandbox/approvals). `:enabled-tools`/
  `:disabled-tools` filtering still applies at runtime/agent creation.
- **Workflow files:** default user workflows are discovered under the user
  config directories (`user-config-directories`: `$XDG_CONFIG_HOME/ailisp-harness/workflows`,
  legacy `$HOME/.ailisp-harness/workflows`, and/or fallback
  `~/.config/ailisp-harness/workflows`), alongside workspace and
  `:workflow-directories`. `load-workflow-file` safely reads a single
  `workflows/<id>/workflow.sexp` `(:id :description :steps :metadata :max-turns)` plist with `:steps` entries using `:id :description :prompt :skill-id :max-turns :metadata` under `*read-eval* nil` and keyword package.
  Later directories override earlier definitions. Execution stays sequential
  through `run-orchestration-workflow`/`resume-orchestration-workflow`, which
  require an explicit provider id and model and reuse the runtime agent factory;
  programmatic workflows registered with `runtime-register-workflow` may carry
  Lisp output parsers.
- **Subagents/jobs:** managed subagents use the runtime's tool registry/executor
  plus the parent agent's provider/model, enforce `:subagent-max-active`/
  `:subagent-max-depth`, and use the resolved state `subagent-sessions/`
  directory for a file session backend by default (`:subagent-session-directory nil` selects memory). Jobs are registered as runtime templates
  (`runtime-register-job`) and ticked via `job_run_due`; schedules remain
  in-memory and caller-driven.
- **Control/CLI/TUI:** control host adds `:orchestration` to session
  projection/detail, `:orchestration` runtime report to snapshot, additive
  methods `:orchestration/get`, `:orchestration/skills/reload`,
  `:orchestration/workflow/run|resume`, `:orchestration/subagents`,
  `:orchestration/subagent/cancel`, and emits `:orchestration.updated` after
  orchestration tool completion. CLI adds `orchestration [SESSION-ID]`,
  `skills list/reload`, `workflows list/run/resume/status` (`--input`,
  `--run-id`), slash commands `/skill`, `/orchestration`, `/plan`, `/todos`,
  `/goal`, `/tasks`, `/jobs`, `/subagents`, `/workflow`, and TUI status fields
  for plan/goal/todos/tasks/jobs/subagents/workflows.

Known M23 limits (with M35 extensions): the M23 single-factory workflow runner
is sequential and its descriptor files cannot encode Lisp output parsers (M35
adds versioned DAG workflows with branching, bounded parallel waves,
retries/timeouts, timers/signals/approvals, compensation, and durable resume);
orchestration tools are medium risk without per-call approval prompts and rely
on underlying tool policies for risky actions; job schedules are
memory-resident and ticked by the caller; plan mode/goals are advisory; subagent
child sessions use the state `subagent-sessions/` directory by default (explicit
`:subagent-session-directory nil` selects memory); team/role
collaboration is represented by parent-child managed subagents, task DAG,
in-process M35 message router/coordinator, parent-visible events, agent groups,
and an in-process versioned blackboard rather than a distributed multi-agent
broker.

### Profile, bundle, and plugin management

Configuration schema domains, validation precedence (schema defaults, shipped
composition, `:extends`, profile, profile/CLI patches, bundles, environment
references, and secret references) are documented in
[configuration.md](configuration.md).

M24 keeps operational/configuration knowledge out of the kernel and puts it in
the standalone `ailh-management` system (`ailh-management.asd`, `src/management/`,
extracted from `ailh-control` in R5-03) plus runtime config/CLI seams:

- **Layered profiles:** `read-safe-profile-file` delegates to the shared
  `read-safe-config-sexp-file` (`*read-eval* nil`, bounded input, trailing-data
  rejection, `config-safe-value-p`). `default-profile-path` exposes the
  optional XDG default profile path; opt-in discovery in `resolve-service-profile`
  loads it only with `--discover-profile` / `AILISP_HARNESS_DISCOVER_PROFILE=1`
  and never overrides explicit `--profile` paths (ADR-0145). `compose-profile` builds shared
  `config-layer` instances (management `profile-layer` subclasses it) and
  resolves them through foundation `resolve-config-layers`: shipped defaults
  (priority 0), a selected shipped composition (`:headless`/`:tui`/`:serve`,
  priority 5), `:extends` profile parent chains (priority increments, relative
  paths resolved from the referencing profile directory), the leaf profile,
  profile `:patches`, and CLI `--patch` overlays (each patch path resolved from
  cwd). Schema `:merge-policy :deep-merge` marks `:context`, `:web`, and
  `:time-context` for key-by-key merge; other keys replace. Composition control keys (`:extends`,
  `:patches`, `:composition`) are stripped from effective values before runtime
  config. Cycles, excess depth, duplicates/unknown keys, unsafe values, and
  invalid types raise `invalid-management-profile` with layer/key/source
  readers and message attribution; profile readers still reject raw provider
  secrets. Dumps expose layer provenance, effective plist, runtime config, and
  schema without environment/header values.
- **Profile plugin rows and effective tree:** additive profile keys
  `:plugins`, `:plugin-bundles`, and `:disabled-plugin-bundles` compose a
  layered effective plugin tree (`ailh-boot:compose-bootstrap-plugin-tree`,
  `src/boot/plugin-tree.lisp`). Rows support `:id`, `:plugin`, `:config`,
  `:disabled`, `:replace`, and `:service-binding`; core bundles (default
  `:core-base`) seed default rows and service bindings; layers merge by row id,
  recursively merge `:config` (explicit NIL clears), require `:replace t` to
  change a row's plugin id, and fail closed on duplicate active plugin ids or
  service bindings. Effective rows keep bundle/layer provenance, status,
  active flag, and replaced-plugin metadata; profiles and
  `--dump-config` expose `:plugin-tree`, and
  `bootstrap-activate-plugin-tree` loads active rows by plugin id (not row
  order) with row `:config` as factory initargs and delegates start ordering to
  kernel service/dependency activation. Profiles with explicit plugin-tree keys
  treat that tree as authoritative; older profiles without them keep legacy
  plugin-directory discovery/loading and emit warning-only deprecation
  diagnostics. AP5-05 adds profile-row support for `:core/builtin-tools`
  `:web-config` and provider `:model-capabilities`, discovers external
  descriptors for explicit trees from the default user plugin store plus
  profile `:plugin-directories` without enabling legacy auto-loading, and
  migrates all shipped profile examples to the new tree with zero deprecation
  warnings. AP5-04 adds `src/boot/deprecation.lisp` with stable warning
  codes (`:deprecation/profile-field`, `:deprecation/plugin-directory`,
  `:deprecation/runtime-capability-plugin`), per-field replacement/migration
  guidance, `bootstrap-deprecation-policy` (migration window AP5-04 through
  AP6-06 and removal conditions; AP6-06 keeps the adapters because removal
  still requires a versioned breaking change, ADR, compatibility-matrix update,
  migration guide, and elapsed migration window), profile/host deprecation
  accessors, and
  `bootstrap-host-diagnostics` `:warnings`/`:deprecations`/`:warning-summary`/
  `:deprecation-policy` fields. Warnings do not affect `:ok`, fail-fast, or
  existing JSON/text diagnostics keys; `--dump-config`, `diagnostics summary`,
  `health`, and `plugin doctor` surface the guidance without changing legacy
  input semantics.
- **Host mode composition and service resolution:** every host mode
  (`:headless`, `:tui`, `:serve`, `:control`, `:socket`, `:acp`, `:sdk`, and
  Emacs/control clients using the control transports) launches through
  `bootstrap-launch-mode`, which resolves the mode's required host services
  (`application-mode-required-services`) from the bootstrap host kernel service
  registry before invoking the mode launcher and exposes them via
  `bootstrap-host-mode-services`. `services/host-composition.lisp` is the only
  service module assembling control plane, session backend, runtime, and
  control host (`compose-host-profile-services`, `compose-host-control-host`,
  `compose-runtime-profile-plugin-tree`); entrypoints delegate to it and
  runtime assembly receives the host kernel service registry so core plugin
  services are resolved through contracts. CLI profiles created by the CLI own their
  bootstrap hosts and shut them down before closing owned runtimes on exit;
  supplied profile objects retain caller-owned lifecycle.
- **Bundles:** runtime config adds `:bundles`/`:disabled-bundles` with default
  definitions `(:builtin-tools :workspace-instructions :orchestration :mcp :lsp)`. `make-runtime` consults `runtime-config-bundle-enabled-p` before
  registering built-in tools, loading workspace instructions, building
  skills/workflows/subagents/orchestration tools, and creating MCP/LSP managers;
  `runtime-bundle-report` and diagnostics render enabled/disabled definitions.
  Unknown bundle names fail validation; disabling orchestration skips skill
  registry installation and context injection safely.
- **Plugin store:** `plugin-store` uses a primary directory (default
  `$XDG_DATA_HOME/ailisp-harness/plugins/`, legacy
  `$HOME/.ailisp-harness/plugins/`, or fallback
  `~/.local/share/ailisp-harness/plugins/`, profile `:plugin-directory`, or CLI
  `--plugin-dir`) plus extra discovery directories (`:plugin-directories` and
  other existing default locations such as the XDG/legacy counterpart).
  `plugin-install` copies a source directory containing `plugin.sexp`
  transactionally (temp directory + replacement, optional `:force`),
  `plugin-install-system` writes a safe manifest for an existing ASDF system,
  and `plugin-remove`/`plugin-why`/`plugin-doctor` validate IDs and report
  descriptor/system/factory/dependency/loaded/registered status. CLI `plugin list/add/remove/why/doctor/reload/restart` resolves the store, loads the
  profile kernel when needed, and uses `kernel-replace-plugin`/
  `kernel-register-plugin`/`kernel-start-plugin` for transactional lifecycle
  operations.
- **Health and reload:** `runtime-reload-mcp`/`runtime-reload-lsp` remove old
  tool IDs, close old managers, build/start replacements, reapply tool filters,
  and restart the old config on failure; disabled bundles return
  `:bundle-disabled` without starting servers. `runtime-reload-skills` aliases
  catalog reload, and `runtime-reload-all` aggregates skill/MCP/LSP results.
  `management-health-report` combines runtime diagnostics, kernel/plugin
  snapshot or control diagnostics, plugin doctor, composition summary, bundle
  report, and tagged issues (`:healthy`/`:degraded`); CLI `health [--json]`
  renders text or JSON, and `reload [all|skills|mcp|lsp]` reports per-layer
  status. Manual reload is authoritative; no watcher/daemon is started.

Known M24 limits: plugin store is local copy/manifest based with no package
manager, marketplace, signature verification, or automatic watched reload;
ASDF/factory checks depend on systems loaded in the current image; transactional
kernel replacement cannot undo arbitrary plugin side effects; `:context`/`:web`/
`:time-context` are the deep-merged profile keys; MCP/LSP reload restarts managers wholesale
without retiring stale prompt instruction sections; CI workflow requires network
Quicklisp installation and is not exercised by hosted-runner smoke tests in
this repository.

### External protocol adapters

External protocol support is an adapter layer over the UI-neutral M16 control
host; the kernel, agent loop, providers, and default CLI/TUI paths are
unchanged:

- **Transport/codec:** `ailh-protocols` (`src/protocols/`) implements
  line-delimited JSON-RPC 2.0 over stdio, strict request/notification/response
  parsing, standard error codes (`-32700`/`-32600`/`-32601`/`-32602`/`-32603`),
  control-code mapping (`:invalid-request` → `-32602`, `:unknown-method` →
  `-32601`, `:not-found` → `-32004`, `:unauthorized` → `-32001`, other control
  failures → `-32000` with `control_code`/`details` data), a minimal
  `json-rpc-client`, and convertible JSON/control wire helpers. Invalid JSON
  produces a parse-error response and the stdio loop continues.
- **Control adapter:** `control-adapter` wraps a `control-host`, normalizes
  method strings/keywords, and calls `control-host-request` with the host's
  local auth token. No protocol adapter bypasses the control host's methods or
  its session/agent/approval/question state; an optional `:streaming-p` parameter
  on `:agent/create` enables live event streaming for adapter-created agents.
- **ACP stdio server:** `make-acp-server`/`acp-serve-stream` implement
  `initialize` (protocol version 1, `agentInfo`, `loadSession`,
  prompt/mcp capabilities), `session/new` (creates a durable control session and
  streaming agent from adapter/provider/model/max-turns defaults), `session/load`
  (resumes a durable control session and replays user/assistant text as
  `session/update`), `session/prompt` (text content blocks only; starts an async
  control run and translates control events into ACP `agent_message_chunk`,
  `agent_thought_chunk`, `tool_call`, and `tool_call_update` notifications, then
  returns `stopReason`), and `session/cancel` notification/request (maps to
  control `:agent/cancel`). Pending control approvals are bridged as
  `session/request_permission` requests with allow/reject options and answered
  via `:approval/decide`; interactive questions receive an unsupported notice.
  Non-empty ACP `mcpServers` are rejected with profile guidance; `cwd` is
  recorded but does not override the profile workspace. ACP prompt workers run
  in SBCL threads (with a synchronous fallback) and synchronize stdout writes;
  EOF waits for active prompt workers.
- **SDK JSON-RPC stdio endpoint:** `make-sdk-server`/`sdk-serve-stream` expose
  `initialize`, `ping`, `shutdown`, explicit `control/call` (method + params),
  and direct dispatch of advertised control methods (for example
  `session/create`, `session/list`, `snapshot`) over JSON-RPC 2.0. JSON params
  convert to control plists and control results convert to snake_case JSON.
- **CLI:** `serve [control|acp|sdk]` selects the S-expression control transport
  (unchanged, still requires an explicit auth token) or the ACP/SDK stdio
  adapters. ACP/SDK stdio modes use the profile's provider/model/system-prompt/
  max-turns defaults and are local-trust adapters (the launched process boundary
  is trusted; internal control host authentication uses the host token).

Known M25.1 limits: adapters are stdio-only and local-trust; the optional Web
Remote API (HTTP/websocket/SSE) is not implemented. ACP supports text prompts and
permission approval bridging only (no image/resource-link prompt content, no
ACP-managed MCP servers, no interactive question mapping); `cwd` is recorded but
runtime workspace remains profile-defined; SDK exposes the control protocol over
local stdio without HTTP/TLS or per-call external authorization.

### Multimodal attachments

Multimodal support is an additive layer over the existing LLM model, runtime,
provider, CLI, and built-in tool pipeline:

- **Attachment subsystem:** `ailh-content` (`src/content/`) provides base64
  encode/decode, an FNV-1a 64-bit hex digest, media sniffing for PNG/JPEG/GIF/
  WebP only, and `attachment` metadata (`id`, `kind`, `media-type`, `name`,
  `size`, `digest`, `bytes`, safe `metadata`) with `attachment://id` locators
  validated by the shared content contract. The low-level `attachment-store` is
  memory-backed when given no directory and file-backed with a directory
  (`.bytes`/`.meta` safe S-expression files); runtime defaults to the resolved
  state `attachments/` directory (explicit `:attachment-directory nil` selects
  memory). Loading is fail-closed, signaling `attachment-corrupt` on malformed
  or missing metadata/bytes or digest mismatches. Default bounds are 8 attachments,
  2 MiB per image, 1 MiB per file, and 4 MiB total; bytes are deduplicated by
  digest-derived id and validated for kind/media/limits/count/total.
  `attachment-to-image-block`/`file-block` embed base64 `:data` unless
  `:include-data nil`.
- **Content model:** `image-block`/`file-block` gained an optional non-empty
  base64 `data` slot; the extended RFC-0002 block set now also includes audio,
  video frames, document, JSON, refusal, untrusted-text, and tool-result blocks.
  User messages accept text/multimodal/JSON/untrusted blocks (not
  reasoning/tool-call/tool-result), assistant messages accept the full block
  set, tool messages accept text/multimodal/tool-result blocks, and
  system/developer messages reject blocks. Session snapshot encoding,
  recorded/fake providers, stream assembly, message role validation, and request
  digests preserve the new blocks. The embedded base64 payload is bounded by the
  attachment store limits but is duplicated in session logs/blocks and inflates
  wire/session size by roughly 4/3.
- **Provider payloads:** the DeepSeek adapter encodes user content blocks as
  `text`/`image`/`document` JSON entries using base64 `source` when inline data
  exists, otherwise URL `source`; existing assistant block encoding is shared
  unchanged. The OpenAI-compatible adapter encodes user content as `text`,
  `image_url` (data URI or URI), and `file` parts (data URI when inline data
  exists, otherwise a textual `[file attachment: ...]` placeholder). Text
  without blocks remains a plain string for backward compatibility. ACP prompt
  content remains text-only.
- **Runtime/config/built-in:** profile/runtime keys `:attachment-directory`,
  `:attachment-max-files`, `:attachment-max-image-bytes`,
  `:attachment-max-file-bytes`, and `:attachment-max-total-bytes` configure the
  runtime store; `make-runtime` accepts an injected `:attachment-store`, passes
  the shared store to `register-builtin-tools`, exposes
  `runtime-attachment-store`, and surfaces `:attachments` in effective config and
  diagnostics. `read_image` is a low-risk, read-root, no-approval built-in that
  resolves a workspace-contained file through the standard executor permission/
  audit pipeline, validates an image via the store, and returns JSON descriptor
  metadata/locator (not a model-visible image block or OCR).
- **CLI/control:** `--image FILE`/`--file FILE` (repeatable) on `run`/`chat`
  resolve workspace-contained paths, ingest into the runtime store, emit
  `attachment.ingested` events with kind/media-type/attachment-id/locator, and
  pass image/file blocks with the prompt text; `--attach` retains bounded UTF-8
  text semantics. Chat media options apply to the next prompt and clear after
  submission. Control `:agent/prompt` accepts optional `:content-blocks` safe
  wire plists (`:type :text|:image|:file` plus type-specific fields and optional
  base64 `:data`); `control-host-start-agent-prompt`/`control-host-prompt`
  accept block objects and allow an empty prompt when blocks are present.
  Inline data over the control wire remains subject to its bounded string limit.

Known M25.2 limits: attachments are bounded local payloads (no arbitrary media
transcoding, OCR/vision analysis, SVG, or eviction beyond clear); `read_image`
returns metadata/locator only; `--image`/`--file` chat options are one-shot for
the next prompt with no mid-chat attachment command; ACP prompts stay text-only;
OpenAI-compatible files without data degrade to text placeholders; control wire
inline data is size-limited.

### Advanced execution

Advanced execution is a guarded capability layer over the existing tool,
permission, approval, sandbox, audit, and output-projection pipeline without
kernel changes:

- **Terminal manager (`src/execution/adapters/terminal.lisp`):** `terminal-config`
  bounds active sessions (default 4), pending output buffer (256 KiB), returned
  output bytes (64 KiB), default wait timeout, mode (`:auto`/`:pty`/`:pipe`),
  and optional shell. `terminal-manager` owns runtime-scoped sessions keyed by
  `term-N`; `terminal_open` spawns a shell through `prepare-tool-process`
  (permission allowlist/sandbox wrapper/authorized directory) using SBCL
  `run-program :pty` with the PTY stream or pipes with stdin/stdout/stderr merge.
  A background reader thread appends output into a bounded pending buffer
  (dropping oldest characters with a truncation flag); `terminal_send` writes
  input (optional newline), waits in bounded cancellation-aware slices, and
  drains output; `terminal_read` drains; `terminal_list`/`terminal_close` expose
  summaries/close process trees; `runtime-close` closes all sessions. PTY is
  SBCL/POSIX-only; pipe mode requires a POSIX shell.
- **run_code (`src/execution/adapters/config.lisp`, `src/execution/adapters/run-code.lisp`, thin built-in handler in `src/builtins/advanced.lisp`):**
  `run-code-config` validates enabled flag, source/timeout/output bounds,
  default language, and a language allowlist (`:name`, absolute existing
  `:executable`, `:arguments` containing `{script}`, safe `:extension`). Default
  discovery adds `:shell`, external SBCL `:lisp` (explicit `--core` + script so
  clean environments work), `:python3`, and `:node` only when present; profile
  `:languages` entries merge/override by name. `run_code` writes a unique
  temporary script under the active workspace via `write-tool-file` (permission +
  sandbox write authorization), executes `[executable args... script ...extra]`
  through `run-tool-process` (permission allowlist, fail-closed sandbox wrap,
  clean `LANG=C` environment, timeout, cancellation, per-stream output bound),
  formats `language`/`exit_code`/stdout/stderr, and deletes the script in
  `unwind-protect`. `run-code-adapter`/`run-code-adapter-execute` own language
  selection, validation, transient script handling, execution, telemetry, and
  formatting; the built-in handler resolves workspace paths and maps
  `code-execution-error` to tool errors. Code is never evaluated in the harness
  Lisp image; no live tool callback bridge is implemented.
- **Browser/computer-use adapters (`src/execution/adapters/adapters.lisp`):**
  `browser-adapter` exposes `open/navigate/snapshot/click/type/screenshot/close`
  with explicit session ids; `computer-use-adapter` exposes
  `screenshot/click/type/key`. Default disabled adapters fail closed with
  unavailable conditions. Function adapters accept a validated plist of
  functions for trusted injection (tests/users). `advanced-execution` tracks
  the active browser session and validates HTTP(S) URLs, argument shapes, and
  adapter availability; built-in `browser`/`computer` tools are high-risk/
  approval-required, check sandbox `:allow-network-p` before browser network
  actions, emit JSON results, and return no raw graphics payloads.
- **Worktree manager (`src/execution/adapters/worktree.lisp`):**
  `worktree-config` validates enabled flag, safe workspace-relative directory
  (default `.ailisp-harness/worktrees`), max worktrees (default 8), and git
  executable discovery. `worktree-manager` canonicalizes workspace root,
  rejects `.`/`..`/absolute traversal and symlink escapes, runs real
  `git worktree add [--detach|-b branch]` and `git worktree remove --force`
  through `run-tool-process` with approval-gated permissions, tracks entries and
  per-agent active worktree state. `worktree_create/enter/exit/list/remove`
  tools return JSON; active workspace resolution is injected into built-in
  filesystem/image/bash/terminal/run_code handlers, so entering a worktree
  redirects relative paths and child process working directories without
  process-global chdir. Permissions remain rooted at the base workspace root
  (worktrees live beneath it); macOS Seatbelt profile explicitly permits
  `/dev/null` writes required by git.
- **Runtime/profile wiring:** `:terminal`, `:run-code`, and `:worktrees` profile
  plists normalize into config objects (`%runtime-validate-plist-keys` safe key
  checks), appear in effective config and schema, and are validated fail-closed.
  `make-runtime` accepts `:execution`, `:browser-adapter`, and
  `:computer-use-adapter`, exposes `runtime-execution`, reports `:execution` in
  diagnostics/effective config, and closes execution resources on runtime close.
  Built-in registration shares the runtime execution facade and workspace
  provider; all new tools remain filterable by `:enabled-tools`/
  `:disabled-tools` and route through the centralized pipeline, including spill
  projection for oversized terminal/run_code results.

Known M25.3 limits: terminal capture is text-only with no full terminal
emulation/screen model, sessions are runtime-local/shared by id, PTY is
SBCL/POSIX-only, and waits use bounded polling; run_code depends on configured
external interpreters and has no live tool-callback bridge; browser/computer-use
adapters are disabled defaults requiring trusted programmatic injection (no
bundled browser/desktop driver; adapter internals are outside the sandbox);
worktrees require a git repository, are tracked only for the current runtime,
do not migrate hooks/config/instructions, and create/remove require high-risk
approval.

### Emacs-native interface

The `ailh-control` system provides a read-only control plane and
inspection data/formatters designed to be called from SLY/SLIME or any external
evaluator. The Emacs Lisp package `emacs/ailisp-harness.el` now consumes the
public control protocol client (`ailh-protocols:protocol-control-default-call`
or an injected transport) and renders protocol results in read-only buffers;
it does not call the legacy `ailh-control` render functions directly. The
inspection data/formatting APIs below remain public Lisp/REPL contracts.

#### Control plane and registries

- `control-plane` explicitly registers kernels, agents, and session stores
  keyed by non-nil symbol or non-empty string ids, preserving registration
  order. Operations: `control-kernel-register/find/remove/ids`,
  `control-agent-register/find/remove/ids`, and
  `control-store-register/find/remove/ids`. Duplicate ids signal
  `duplicate-control-entry`; invalid ids signal `invalid-control-id`; lookup
  failures signal `unknown-control-entry`.
- `*control-plane*` is an optional default plane used only when command callers
  omit an explicit `plane`; `install-control-plane`/`default-control-plane`
  manage it and missing defaults signal `control-plane-missing`.
- Lookup by omitting an id selects the first registered entry. Lookup by a
  symbol/string differing only in case or symbol-name falls back to a
  case-insensitive name match, which makes Emacs string prompts convenient while
  preserving exact ids for registration.

#### Inspection data and Slime/Slynk-friendly commands

All inspection functions accept an optional explicit `plane`; when omitted they
use `*control-plane*`. They return deterministic plists or formatted strings
that SLY/SLIME can marshal as simple values:

- Kernel/plugins: `kernel-data` (id, state, start order, context keys, plugin
  plists), `plugins-data`, `render-kernel`, `render-plugins`.
- Kernel M14 facilities: `kernel-config-data` (layers, effective values,
  schema from the minimal configuration protocol), `kernel-config-schema-data`,
  `kernel-services-data` (definition
  ids/dependencies/inject/scope/owner/value flag), `kernel-transactions-data`
  (operation/plugin/status/condition/rollback errors), and their
  `render-kernel-*` renderers.
- Sessions: `sessions-data` (summary plists with `:store-id`),
  `session-data` (summary plus message and step plists),
  `render-sessions`, `render-session`. Session id NIL selects the first stored
  session; store id NIL selects the first store.
- Agent traces: `agents-data` (id/provider/model/running/message and step
  counts), `agent-trace-data` (conversation message plists and structured step
  plists), `render-agents`, `render-agent-trace`. Agent id NIL selects the first
  registered agent.
- Message plists carry role/content/tool-call metadata. Model step plists carry
  request model/message count/tool ids and response message/finish/model/usage
  data; tool step plists carry call id/name/arguments/result; error conditions
  are represented as report text plus original condition type name.

#### Emacs buffers and transport

- `emacs/ailisp-harness.el` sends protocol requests through an injected
  `ailisp-harness-protocol-transport-function` or evaluates only the public
  `ailh-protocols:protocol-control-default-call` form through `sly-eval`,
  `slime-eval`, or an injected `ailisp-harness-eval-function`; with none
  available it signals a user error.
- Commands `ailisp-harness-kernel`, `ailisp-harness-plugins`,
  `ailisp-harness-sessions`, `ailisp-harness-session`,
  `ailisp-harness-agents`, and `ailisp-harness-agent-trace` call the matching
  protocol `:inspect/*`/`:session/*` method and display the result in a read-only
  `ailisp-harness-mode` buffer (derived from `special-mode`). Session/agent
  prompts accept an empty string to select the first entry.
- `g` refreshes the buffer by repeating its protocol request, `q` quits the
  window, and buffer refresh functions are buffer-local. Loading the package
  does not alter global Emacs configuration or keybindings.

### Reference plugin (`hello`)

`ailh-plugin-hello` (`examples/plugins/hello/`) is the reference plugin example:

- `hello-plugin` subclasses `plugin` and declares string configuration specs for
  `:greeting`, `:recipient`, and `:punctuation` (defaulting to `"Hello"`,
  `"AILisp Harness"`, and `"!"`, producing `"Hello, AILisp Harness!"`).
- `plugin-initialize` builds a `greeting-service`; `plugin-start` publishes it
  into the kernel context under `+greeting-service-key+`, registers the
  `:hello/greeting` singleton service with contract version `"1.0"`, adds the
  scoped contribution `:hello`/`:greeting`, registers a reversible context
  cleanup effect, and listens for `:hello/greet` typed events (optional
  `:recipient` data; returns the formatted greeting).
- `plugin-stop` removes the context entry and clears the service slot; plugin
  scope disposal removes the service registry entry, contribution, listener, and
  context effect. `plugin-health` reports `:healthy` while started with the
  published service present and `:degraded` otherwise.
- `examples/plugins/hello/plugin.sexp` declares version `1.0.0`, runtime minimum
  version `0.3.1`, manifest version `1`, and the `:hello/greeting` service
  contract.
- The plugin lives in its own ASDF system (`ailh-plugin-hello`) depending only
  on `ailh-kernel`, proving the kernel does not depend on plugins; loader,
  introspection, management, and architecture tests exercise it.

## Error model

All harness conditions derive from `harness-error`:

```text
harness-error
├── context-error
│   ├── missing-context-entry
│   └── context-disposed
├── invalid-version-string
├── kernel-error
│   ├── invalid-kernel-state
│   ├── duplicate-plugin
│   ├── unknown-plugin
│   └── kernel-stop-error
├── plugin-error
│   ├── invalid-plugin-status
│   ├── plugin-dependency-error
│   ├── plugin-dependency-not-started
│   ├── plugin-dependency-cycle
│   ├── plugin-has-dependents
│   ├── plugin-service-conflict
│   ├── plugin-service-cycle
│   ├── plugin-service-rebind-error
│   ├── plugin-id-mismatch
│   ├── plugin-version-mismatch
│   ├── invalid-plugin-version-requirement
│   ├── invalid-plugin-configuration
│   ├── unknown-plugin-config-key
│   ├── missing-plugin-config-key
│   ├── invalid-plugin-config-value
│   └── invalid-plugin-config-spec
├── plugin-descriptor-error
│   ├── invalid-plugin-descriptor
│   ├── duplicate-plugin-descriptor
│   ├── unknown-plugin-descriptor
│   ├── plugin-load-error
│   └── invalid-plugin-instance
├── llm-error
│   ├── invalid-llm-message
│   ├── invalid-completion-request
│   ├── invalid-completion-response
│   ├── invalid-stream-event
│   ├── invalid-retry-policy
│   ├── provider-registry-missing
│   ├── unknown-provider
│   ├── duplicate-provider
│   ├── llm-stream-cancelled
│   └── provider-error
│       ├── provider-timeout-error
│       ├── provider-rate-limit-error
│       ├── provider-transient-error
│       ├── provider-authentication-error
│       ├── provider-invalid-request-error
│       │   └── provider-context-overflow-error
│       ├── provider-response-error
│       └── provider-unexpected-error
├── tool-error
│   ├── invalid-tool-call
│   ├── invalid-tool-parameter
│   ├── invalid-tool-definition
│   ├── invalid-tool-arguments
│   ├── invalid-tool-output
│   ├── invalid-tool-handler
│   ├── invalid-tool-pipeline
│   ├── duplicate-tool
│   ├── unknown-tool
│   ├── duplicate-tool-handler
│   ├── unknown-tool-handler
│   ├── invalid-tool-permission
│   ├── duplicate-tool-permission
│   ├── invalid-tool-approval-hook
│   ├── tool-approval-denied
│   ├── tool-permission-denied
│   ├── tool-guard-denied
│   ├── tool-timeout-error
│   ├── tool-execution-cancelled
│   ├── tool-outcome-unknown
│   ├── invalid-sandbox-policy
│   ├── invalid-sandbox-backend
│   ├── sandbox-unavailable
│   ├── sandbox-denied
│   └── tool-process-error
├── agent-error
│   ├── invalid-agent-configuration
│   ├── agent-already-running
│   ├── agent-cancelled
│   ├── invalid-agent-hook
│   └── session-log-error
│       ├── invalid-session-event
│       ├── invalid-session-log
│       └── session-log-frozen
├── session-error
│   ├── invalid-session-id
│   ├── invalid-session
│   ├── invalid-session-data
│   ├── invalid-session-store
│   ├── unknown-session
│   ├── session-persistence-error
│   ├── invalid-session-mode
│   ├── session-not-writable
│   ├── session-handle-closed
│   ├── session-write-locked
│   ├── session-already-exists
│   ├── unsupported-session-version
│   ├── invalid-session-migration
│   ├── invalid-session-query
│   └── invalid-session-fixture
├── context-governance-error
│   ├── invalid-prompt-section
│   ├── duplicate-prompt-section
│   ├── unknown-prompt-section
│   ├── invalid-prompt-registry
│   ├── invalid-context-budget
│   ├── invalid-token-meter
│   ├── invalid-workspace-instructions
│   ├── invalid-compaction
│   ├── invalid-content-store
│   ├── invalid-artifact
│   └── artifact-not-found
├── skill-error
│   ├── invalid-skill
│   ├── duplicate-skill
│   ├── unknown-skill
│   ├── skill-registry-missing
│   ├── invalid-skill-descriptor
│   ├── skill-load-error
│   └── invalid-skill-selection
├── orchestration-error
│   ├── workflow-error
│   │   ├── invalid-workflow
│   │   ├── invalid-workflow-step
│   │   ├── duplicate-workflow
│   │   ├── duplicate-workflow-step
│   │   ├── invalid-workflow-template
│   │   └── invalid-workflow-execution
│   └── subagent-error
│       ├── invalid-subagent
│       ├── invalid-subagent-execution
│       └── subagent-budget-exceeded
├── control-plane-error
│   ├── invalid-control-id
│   ├── duplicate-control-entry
│   ├── unknown-control-entry
│   ├── control-plane-missing
│   └── control-host-missing
└── control-protocol-error
    ├── invalid-control-request
    ├── invalid-control-message
    ├── unsupported-control-version
    ├── unauthorized-control-request
    ├── unknown-control-method
    ├── invalid-control-cursor
    ├── control-resync-required
    ├── unknown-approval-request
    ├── approval-already-decided
    ├── unknown-question-request
    ├── question-already-answered
    ├── control-wait-timeout
    ├── control-agent-busy
    └── control-transport-unavailable
```

M19 adds `runtime-error` with `invalid-runtime-config` (and reason accessor) for
runtime/profile configuration failures.

M20 adds `builtin-tool-error` (reason accessor) in `ailh-builtins` for
built-in tool operational/validation failures, and `tool-question-error` /
`invalid-tool-question-hook` in `ailh-tools` for question hook wiring
and user-question roundtrip failures. Tool permission/sandbox/approval denials
continue to use the existing M4/M11 condition hierarchy.

M18 adds `observability-error` with `invalid-otlp-config` and
`otlp-export-error` (carrying HTTP status and exported-record count) in
`ailh-observability`; R5-01 adds `invalid-provenance-record`,
`invalid-cost-record`, and `invalid-observability-hook` beneath the same
condition hierarchy (all carry `observability-error-reason`). The control
error-code reference is documentation data, not a new condition hierarchy.

Conditions carry reader accessors for programmatic inspection. Replayed trace
conditions use `session-replayed-condition`, a direct `error` subclass carrying
the original condition type name, report message, and optional metadata plist
(including structured provider failure kind/code/request-id/status/retry-after
for provider errors).

Production code does not use `ignore-errors`. Cleanup uses
`ailh-kernel:with-cleanup-errors-ignored` with the `:ignore-cleanup-error`
restart; best-effort probes use `ailh-kernel:with-best-effort-value` with the
`:use-best-effort-value` restart; other failures use explicit
`handler-case`/`handler-bind`. `call-with-runtime-timeout` exposes the
`:continue-without-timeout` restart so callers can rerun an operation without a
timeout. Compliance tests enforce zero production `ignore-errors`, the dynamic
special export allowlist, explicit test/benchmark package imports, and source
size bounds.

## Boundaries and non-goals

- Dependency direction is one-way: `kernel ← config`, `kernel ← json`,
  `kernel ← ir ← tools`, `kernel ← json ← transport`, and
  `kernel ← ir ← llm ← agent`; concrete providers depend on `config`, `ir`,
  `json`, `transport`, and `llm` but not `tools`.
  Protocols, integrations, builtins, and observability depend on the shared
  transport layer without importing provider internals. `context`, `session`,
  `orchestration`, `control`, `cli`, and `integrations` are separate consumers
  above the agent runtime (control depends on session; CLI depends on
  control/session/providers; integrations depend on tools/context/transport-
  backed provider compatibility). The kernel must not depend on JSON, transport,
  tools, LLM, agent, session, context, orchestration, control, CLI, or
  integration modules.
- Tool definitions contain no executable code; execution lives in
  `tool-executor` and always traverses the centralized pipeline with explicit
  permission declarations, deny-only guards, approval, sandbox policy, and
  boundary helpers. Security remains application-layer for in-process handlers:
  handlers that bypass the boundary helpers run with host Lisp privileges;
  best-effort OS sandbox backends only wrap child processes, unavailable
  backends fail closed, and no privilege separation or resource limits are
  enforced.
- The agent loop supports non-streaming completion steps and an optional
  streaming step (`streaming-p`) consuming legacy or v2 streams through the
  assistant-stream accumulator; streaming protocol v2 covers text, reasoning,
  image, file, and tool-call blocks with block/delta/usage/terminal chunks.
  Image and file chunks are delivered as complete blocks at block end rather
  than incremental byte fragments.
- Provider failures expose structured kind/code/request-id/status/retry-after
  metadata, and durable session replays retain that metadata on replayed
  conditions; concrete M13 adapters map HTTP/SSE/transport failures into those
  canonical conditions and redact resolved secrets from messages and
  diagnostics. Concrete providers require an external curl executable and use
  HTTP/1.1; there is no native Lisp HTTP/TLS stack or proxy configuration
  beyond curl's environment.
- Event logs are durable through M9 session handles/backends with immutable
  generations, journaled appends, checksums, torn-tail recovery, and
  projections, but writer locking is in-process only and there is no
  cross-process coordination, compression, or SQLite/FTS backend.
- Token metering is a conservative heuristic calibrated by usage anchors, not a
  model tokenizer. Compaction summaries default to deterministic extractive
  summaries; custom summarizers can be supplied, but LLM-based summarization is
  not built in. Prompt registries and workspace instruction loaders are
  explicit components that callers wire into agent conversations.
- Context artifact content stores are content-addressed and immutable but have
  no garbage collection, compression, or encryption; artifact payload bytes are
  stored separately from durable `artifact-event` references.
- Each agent loop is single-threaded except for optional `:parallel-safe` tool
  batches on SBCL threads; M35 orchestration scheduling and workflow waves may
  also use in-process platform threads for parallel callbacks. Parallel
  handlers must be explicitly classified and self-synchronize; their audit
  events are buffered per worker and logged in call order after join, and the
  session log is not a general-purpose multi-writer store. Cooperative
  cancellation tokens are not thread-safe locks and provide no preemption
  guarantees beyond handler/process polling.
- Kernel lifecycle operations are single-threaded; no concurrency guarantees.
- Kernels are not restartable after `:stopped`.
- Plugin manifests are local trusted files; loading a plugin system executes
  Lisp code through ASDF. Protected service enforcement applies at protected
  contract registration/provision and profile authorization boundaries, not as
  an OS sandbox or in-process Lisp isolation boundary.
- Version strings are numeric dotted components; semver pre-release/build
  metadata is not supported.
- Configuration is validated through the M28 declarative schema registry
  (domains, defaults, types, normalizers, secret-reference markers, effective
  dumps) with layered precedence: schema defaults, shipped composition, parent
  `:extends` chain, current profile, profile-local patches, and CLI `--patch`
  overlays. Runtime capability `:bundles`/`:disabled-bundles`, safe profile
  S-expression loading, and secret references are supported while raw secret
  values are rejected/redacted. There is no marketplace/module HMR, automatic
  profile discovery, or persistent settings service; plugin-level config is
  validated through plugin initargs/factories and schema domains.
- M14 scopes/disposers are in-process, single-threaded lifetimes; transactional
  plugin rollback restores registry/context/scope state and restarts the old
  plugin, but cannot undo arbitrary external side effects or guarantee recovery
  when old-plugin restart itself fails (`:rollback-failed`).
- Concrete adapters exist for DeepSeek Messages and OpenAI-compatible chat
  completions only (no Anthropic or Gemini adapter); model capability catalogs
  are advisory and retry/fallback/routing policy lives in the model gateway.
  Credentials are resolved through environment, profile secret references, or
  in-memory credential providers, and resolved secrets are transient in memory
  and redacted from errors/diagnostics. Core content blocks cover text,
  reasoning, image, file, audio, video, document, structured JSON, refusal,
  untrusted text, tool result, and tool call. Provider adapters map supported
  blocks and fail closed for unsupported ones: DeepSeek rejects audio/video,
  while OpenAI-compatible maps input audio with inline data, files/documents,
  refusal/untrusted/JSON text fallbacks, and rejects video/audio without data.
  DeepSeek reasoning blocks are not replayed back to the API without provider
  signatures, and no provider streams incremental multimodal deltas.
- Tool handler timeout enforcement delegates to the platform timeout adapter
  (`sb-ext:with-timeout` in the native SBCL adapter); process timeout/cancellation
  and process-tree cleanup use the host process adapter facade. Streaming is
  cooperative: cancellation is checked at
  chunk boundaries or via explicit `llm-stream-cancel`; blocking providers that
  ignore cancellation cannot be preempted. Stream retries restart the whole
  model step rather than resuming mid-stream; backoff has no jitter.
- LLM output and model-suggested tool arguments are untrusted; schema
  validation, permission declarations, approval hooks, and boundary helpers are
  enforced before tool execution, but path-based checks retain a residual
  TOCTOU window and resource limits are not implemented.
- Legacy `session` snapshots remain whole-snapshot captures for compatibility;
  the modern runtime uses M9/M22 event-backed session handles with incremental
  appends, generations/journals/checksums, projections, queries/search,
  fork/export/replay, fixture record/replay, and versioned migration. Session
  files still rely on readable Lisp values for metadata/arguments and have
  in-process writer ownership only: there is no cross-process file lock,
  compression, or SQLite/FTS index.
- Session file storage uses the M9 generation/journal format and serializes
  supported model/tool/extension events while preserving replayed condition
  type name/report text/provider metadata rather than original condition
  objects. Legacy M5 `<id>.sexp` snapshots remain readable and migrate through
  `migrate-session-data` or on save/write open. Replay reconstructs
  session/projection state without re-executing model calls or tool handlers;
  uncertain external side effects are recorded/reconciled rather than blindly
  replayed (M33).
- Skills remain local property-list `skill.sexp` descriptors with inline or
  bare-filename instruction text; M15 adds layered discovery/catalog/lazy
  loading but no markdown front-matter parser, typed skill parameter schema, or
  automatic filesystem watcher (reload/invalidation is explicit).
- The legacy single-factory `workflow` path remains sequential; M15 adds
  durable extension events, structured outputs, cancellation/approval
  boundaries, and resume from the next unfinished step. M35 adds immutable
  versioned DAG workflows with branch/skip propagation, bounded parallel waves,
  retries/timeouts, timers/signals/approvals, compensation, and version/hash
  checks. Agent groups, unified coordination strategies (including
  debate/review, blackboard, and dynamic collaboration), result aggregation,
  and conflict resolution are implemented in-process; a scripted PTC engine,
  durable/distributed blackboard and strategy runs, Security
  Manager/execution-backend-aware agent selection, and automatic distributed
  scheduling remain deferred. Approval hooks are synchronous and structured
  output parsers must return safe serializable data to persist.
- Managed subagent runtimes use SBCL threads with cooperative cancellation and
  polling wait; message delivery appends durable log events but the session log
  is not a general-purpose multi-writer store. Manager handle/job-schedule maps
  are in-memory and not automatically rehydrated after restart; external
  provider adapters are an interface only (no ACP/Codex/Claude/DSH clients).
  Synchronous `run-subagent` child contexts still copy only parent provider
  registries; tools/diagnostics/permissions/services must be configured
  explicitly. Background jobs execute synchronously in the caller/host tick, and
  job output rings are bounded in-memory rather than fully durable per line.
- Control protocol event history is a bounded in-memory ring and delivery is
  cursor-polled; clients behind retained events must resync from a snapshot.
  Host runs/approvals/questions and subscription cursors are process-local and
  not rehydrated after restart; durable sessions remain on the session backend.
  Local auth is a per-request bearer token with no TLS or multi-user
  authorization, the socket transport is loopback-only, and ACP/Web Remote/SDK
  compatibility adapters are deferred to protocol-client work.
- Emacs snapshot/events/approval buffers are plain read-only text refreshed by
  commands, with no live push watcher, structured widgets, or completion UI.
  Legacy commands use the optional default control plane; protocol commands use
  an injected transport or the default host bridge. Elisp ERT checks use
  injected transports and byte compilation; they do not start a live SLY/SLIME
  server integration test.
- Headless CLI profiles load trusted plugin ASDF systems and provider config
  references (no raw secrets); the CLI has no daemonization, config migration,
  or interactive approval UI, and the executable wrapper starts SBCL per
  invocation from the repository ASDF systems.
- MCP integrations cover stdio and Streamable HTTP (JSON/SSE), initialize
  protocol negotiation, tools/resources/prompts, resource subscriptions,
  elicitation, sampling, roots, and OAuth bearer/client-credentials/refresh
  authorization. Remaining limits: HTTP server-initiated callbacks are
  unsupported/fail closed; OAuth lacks interactive authorization-code/PKCE,
  metadata discovery, and persistent token storage; notifications are captured
  while reading or via ping-poll rather than background push; sampling requires
  an opt-in handler/provider and text content only; elicitation requires a
  question hook/handler for acceptance and flat primitive schemas; stdio
  subprocesses require absolute existing commands/directories and explicit
  environments. Manager filtering/lazy loading is explicit, eager failures are
  surfaced only in diagnostics, and MCP tools depend on being installed by a
  manager.
- LSP integrations are stdio-only and cover navigation, pull diagnostics, and
  document sync/formatting/rename/code-action tools. They do not implement
  workspace file create/rename/delete operations, push diagnostics/completion,
  non-UTF-16 encodings, or non-stdio transports; tool paths must be existing
  files inside the selected server's canonical workspace roots, apply tools
  require approval, and language-server executables are trusted configured
  commands.

- M18 control session projections/search and CLI `sessions projection/search`
  require a configured durable session backend (CLI profiles include one);
  `diagnostics report` requires a profile installing a kernel/control plane.
  Projection message/trace payloads are opt-in and bounded only by session
  contents; search is a linear event scan without an index or cross-session
  endpoint.
- OTLP export supports JSON logs, traces, and metrics over HTTP but not
  protobuf/gRPC, an asynchronous queue/retry daemon, or cross-session batching.
  Session-log log requests are synchronous/batched within `--max-records`;
  session-derived trace/metric requests are one synchronous POST per signal
  derived from the event list (turn/step spans only, sequence/timestamp-function
  timing). M31 adds optional generic telemetry collector spans/metrics/logs
  export through `otlp-telemetry-exporter` with the same synchronous shared
  HTTP transport. Endpoints must be absolute `http(s)` (trace/metric paths
  derive from logs unless explicit), headers are explicit, default transport
  shells out to `curl`, and export failures surface as typed errors without
  retry.
- M25.5 model routing/fallback is sequential and non-nested; feature gating uses
  advisory model capability catalogs (missing capability entry is ineligible);
  fallback applies to complete and stream setup only (mid-stream errors
  propagate); attempt records/diagnostics are in-memory. M31 centralizes this
  policy and capability metadata in the model gateway (`ailh-llm`), adds
  request context, accounting, and generic agent/tool/MCP/LSP/execution spans
  with correlation propagated into session events. Remote control clients are
  single-user loopback line-protocol clients without TLS/multi-user auth;
  session-derived OTLP trace/metric IDs remain deterministic synthetic IDs,
  while generic spans are captured in bounded in-process telemetry buffers.
- The coverage gate is SBCL/sb-cover-specific, runs the full suite with forced
  loading (~20s), reports aggregate `src/` line coverage rather than per-file/
  branch thresholds, and can vary with opt-in skipped tests and SBCL versions.
- Reproducibility of source archives depends on Git file selection and GNU
  `tar` (bsdtar fallback is best-effort); untracked build/coverage outputs are
  excluded. The standalone executable is platform-specific, bundles no test
  dependencies, and has no signing/notarization/installer.
- Benchmarks use deterministic synthetic fixtures/providers and assert digests
  and structural invariants; timings are informational with no memory/profiling
  harness, history, or SLO gate. Ordinary acceptance is offline (local
  HTTP/MCP mocks, no external LLM or market-data network calls); live-provider
  E2E remains opt-in. The optional live template requires explicit
  `AILISP_HARNESS_LIVE_E2E=1`, prints a token/cost warning and caps tokens/turns,
  skips without gates, and relies on user-supplied profiles/MCP credentials
  (never raw secrets in profiles). Quality gates run via `scripts/check.sh`;
  `.github/workflows/check.yml` mirrors it but installs Quicklisp/FiveAM over
  the network.
- M25.1 external protocol adapters are stdio-only, local-trust layers over the
  control host; ACP supports text prompts plus approval bridging only (no ACP
  MCP servers/config, no image/resource-link blocks, no question mapping, `cwd`
  does not override profile workspace), SDK has no HTTP/TLS or external auth,
  and the optional Web Remote API is not implemented.
- M25.3 advanced execution is a guarded local capability layer: persistent
  terminals are text/capture sessions (SBCL/POSIX PTY or pipe, shared within one
  runtime, no terminal emulator/screen model, bounded polling waits); run_code
  executes only configured external language executables in child processes with
  no live tool-callback bridge and transient workspace scripts; browser and
  computer-use adapters default to disabled/fail-closed and require trusted
  programmatic adapter injection (no bundled browser engine or real OS input
  driver; adapter internals are outside the sandbox); worktrees require git,
  live under a safe workspace-relative directory, track only current-runtime
  entries, do not update hooks/config/workspace instructions on enter/exit, and
  create/remove require high-risk approval. Sandboxed macOS Seatbelt commands
  explicitly allow `/dev/null` writes for git compatibility.
- M25.2 attachments are bounded local base64/file payloads: default store limits
  (8 files, 2 MiB/image, 1 MiB/file, 4 MiB total) are configurable, images are
  sniffed as PNG/JPEG/GIF/WebP only, payload bytes are embedded as base64
  `:data` in content blocks/session snapshots (4/3 inflation plus store
  duplication), and there is no eviction except `attachment-store-clear`.
  `read_image` validates/stores and returns metadata/locator rather than a
  model-visible image block or OCR; CLI `--image`/`--file` applies to `run` or
  the next `chat` prompt (`--attach` stays UTF-8 text); ACP prompts remain
  text-only; OpenAI-compatible file blocks without data become text placeholders;
  control `:agent/prompt :content-blocks` inline data is limited by the control
  wire string bound.
- M24 profile/plugin surfaces are additive: plugin management is local
  copy/manifest based (no package manager/marketplace/signature checks or
  watched reload), ASDF/factory checks depend on the current image, reload
  cannot undo arbitrary plugin side effects, only `:context`/`:web`/`:time-context`
  deep-merge, MCP/LSP reload restarts managers without prompt-section retirement, and the CI
  workflow depends on network Quicklisp setup. Manifest parsing is bounded
  (1 MiB file, 32 nesting depth, cycle/shared-structure rejection) and external
  manifests cannot declare built-in/trusted source types; protected-service
  checks apply to scope/direct registry registration. Profile and config dumps
  redact schema-marked secrets and literal MCP/LSP header/environment values at
  dump/inspect boundaries, but profiles remain trusted operator input and
  in-process plugin code remains trusted ASDF code (see
  [Security review](security-review.md)).
- M23 orchestration product surfaces are additive: orchestration tools are
  registered by default and filterable with `:enabled-tools`/`:disabled-tools`;
  the M23 single-factory workflow runner is sequential and its `workflow.sexp`
  descriptors cannot encode custom Lisp output parsers (M35 adds versioned DAG
  workflows with branching/parallel waves/approvals/timers/signals and durable
  resume); job schedules are in-memory/caller-ticked; goals and plan mode are
  advisory; child subagent sessions use the state `subagent-sessions/` directory
  by default (explicit nil selects memory); descriptor
  workflow runs require explicit provider/model (tools/CLI inherit them from
  the active agent/profile); orchestration tool completions emit bounded
  `:orchestration.updated` snapshots rather than incremental deltas.
- M22 headless NDJSON covers run events and errors only (no interactive
  reverse channel); `--attach`/`@path` attachments are UTF-8 text bounded to 4
  files/64 KiB each/128 KiB total with workspace-root containment (multimodal
  `--image`/`--file` blocks arrive in M25.2; no markdown embeddings); `--compact`
  applies to `run`/`chat` before the first prompt, not to `context`. Session metadata update cannot run while a live agent holds the
  session write handle. Reasoning effort is supported only by the
  OpenAI-compatible adapter.
- M19/M20/M21 default runtime assembly shares one tool registry/executor,
  approval hook, and question hook across agents in a runtime. CLI `run`/`chat`
  stream events and prompt interactively on a TTY; non-interactive runs fail
  safely (auto-deny approvals, auto-answer questions) instead of hanging. The
  TUI facade reads input line-by-line inside an ANSI alternate-screen shell
  (history and slash-completion helpers exist; raw-mode key editing is not
  implemented), and Ctrl-C handling is SBCL-specific cooperative cancellation.
  MCP/LSP servers start per CLI invocation and are isolated into diagnostics on
  failure; `:enabled-tools`/`:disabled-tools` filter tools installed at runtime
  creation/agent creation, while lazy MCP loading should use per-server allow/
  deny filters. Effective config and profile/composition/inspect dumps redact
  schema-marked secret fields and literal environment/HTTP header values;
  runtime execution still receives the real configured values, profiles remain
  trusted operator input, and plugin loading remains trusted ASDF code (see
  [Security review](security-review.md)).
- M20 built-in tools are workspace-oriented: symlinks are skipped by `glob`/
  `grep`; the regex matcher supports a small subset; shell is one-shot
  `/bin/sh -c` with no PTY/job control and does not constrain commands spawned
  inside the shell beyond sandbox policy; web curl fallback bounds after
  download and supports Tavily/Brave search (env credentials), injected
  functions (query/limit only), or search MCP servers; direct runtimes without a
  question hook fail closed for
  `ask_user_question`. M21 live events are additive protocol-v1 events over
  the bounded in-memory ring; clients that fall behind must still resync from a
  snapshot, and terminal rendering is line/SSE-agnostic text with no rich
  markdown or image rendering.
- Current early-version scope intentionally excludes cross-session memory,
  long-term project management, and personal knowledge bases; Memory & Knowledge
  is planned for RFC-0007 / M36. RFC-0001–RFC-0006 core gaps and deferred
  advanced features (provider/content-block coverage, distributed coordination
  and shared ledgers, signed/remote capabilities, container/remote execution
  backends, and relational persistence) are catalogued in
  [RFC-0001–RFC-0006 core status](rfc-0001-0006-core-status.md).

## Historical record

The incremental M0–M35 implementation narrative and the R1–R6 / post-R6
refactoring and cleanup logs were moved to
[Architecture history](architecture-history.md) to keep this document focused
on the current architecture. Current trade-offs remain in
[Architecture decisions](architecture-decisions.md), and milestone completion
status is tracked in the [Roadmap](roadmap.md) and
[Refactoring Roadmap](refactoring-roadmap.md).
