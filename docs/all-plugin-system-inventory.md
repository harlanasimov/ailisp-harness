# All-Plugin System and Contract Inventory (AP0-02)

This document is the AP0-02 deliverable for the
[All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md).
It inventories every ASDF system, package, service contract, and direct
construction site that must be accounted for when moving AILisp Harness to an
All-Plugin Architecture. It adds no runtime code, packages, schemas, or
dependencies.

Related documents:

- [All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md)
- [All-Plugin Service Contract Inventory](service-contract-inventory.md) / [`service-contracts.sexp`](service-contracts.sexp)
- [ADR-0155: Adopt All-Plugin Architecture target boundaries](architecture-decisions.md#adr-0155-adopt-all-plugin-architecture-target-boundaries)
- [Architecture](architecture.md) and [Architecture decisions](architecture-decisions.md)
- [Package Dependency Graph](package-dependencies.md)
- [Cross-Domain Contract and Duplication Inventory](contract-inventory.md)
- [RFC-0004: Plugin Packaging and Lifecycle](rfcs/RFC-0004-plugin-lifecycle.md)

## 1. Scope and classification

The inventory covers the current production tree and its build/example
surfaces:

- **38 ASDF files**: 33 production module systems, the `ailh` and
  `ailh-product` umbrellas, `ailh-plugin-hello`, `ailh-tests`, and the
  `templates/new-module/ailh-template-example.asd` compliance fixture.
- **43 packages**: 39 production packages, `ailh-plugin-hello`, `ailh-tests`,
  and the template fixture packages `ailh-template-example` and
  `ailh-template-example-tests`. `ailh` and `ailh-product` have no packages.
- Current package graph: 39 packages, 217 edges, 0 cycles (see
  [Package Dependency Graph](package-dependencies.md)).
- All current runtime capability IDs, context-installed service keys, plugin
  lifecycle/service/protocol contracts, and direct constructors of replaceable
  core components.

### Target-role labels

| Label | Meaning |
| --- | --- |
| `host` | Non-plugin bootstrap/entry/application/protocol mode host, or a transitional composition root to be split into host and plugins. |
| `protocol` | Non-plugin kernel/platform/foundation infrastructure, shared contract library, service definition, or codec/schema library. |
| `core plugin` | Product capability to be wrapped as a built-in core plugin through a kernel service contract. |
| `protocol/provider` | Concrete adapter/provider package (or mixed protocol/provider package) whose implementation becomes provider plugin(s), while any stable protocol remains a non-plugin library. |
| `optional plugin` | Optional/example extension plugin or optional integration bundle that is enabled/disabled through the plugin tree. |
| `test` | Test-only system outside runtime composition; excluded from runtime plugin taxonomy but updated/validated by migration tasks. |

A plugin is a runtime composition and lifecycle unit. A system marked `protocol`
may still gain plugin wrappers around its implementation while its interface
remains non-plugin; a system marked `core plugin` may keep internal modules as
ordinary ASDF libraries.

### Task-ID conventions

Migration tasks refer to the AP workstream in
[All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md).
`AP0-03` adds automated guards after this inventory; `AP0-04` freezes the
compatibility matrix. Implementation tasks start with AP1.

## 2. ASDF system and package inventory

The `Packages` column lists every package owned by each system. For systems
whose package name matches the system, the package is omitted from prose but
listed in the table.

| ASDF system | Packages | Target role | Target owner/plugin | Migration tasks | Notes |
| --- | --- | --- | --- | --- | --- |
| `ailh-platform` | `ailh-platform` | `protocol` | Non-plugin platform runtime primitives and host adapters | AP0-03, AP6-05 | Clocks, locks, scheduler, cancellation, process/filesystem, XDG, native/fake adapters; no capability knowledge. |
| `ailh-kernel` | `ailh-kernel` | `protocol` | Non-plugin kernel/plugin runtime | AP1-01–AP1-06, AP2-05, AP6-05 | Owns plugin lifecycle, services, effects/scopes, typed events, loader, transactions, introspection; service injection/activation, plugin permissions/trust metadata, and protected-service provision enforcement (`protected-service-violation`) are added here. |
| `ailh-boot` | `ailh-boot` | `host` | Non-plugin capability-free bootstrap host | AP2-01, AP2-02, AP2-03, AP2-04, AP2-05, AP2-06 | Introduced by AP2-01 and extended by AP2-02–AP2-05: layered profile/bundle/patch composition including plugin rows (`:plugins`, `:plugin-bundles`, `:disabled-plugin-bundles`, `:trusted-plugins`) and traceable effective plugin tree, built-in core plugin catalog/manifests/source types/core bundles, protected service contracts and external-provider trust/permission validation (`bootstrap-protected-service-error`), context/kernel/plugin-catalog creation, dependency-driven plugin-tree activation/load/start/shutdown, generic host service registration/resolution with contract checks and reverse-order disposal, mode service requirements, host-mode launch, and AP2-06 fail-fast diagnostics (`host.lisp`/`diagnostics.lisp`, stable codes, rollback cleanup, health/doctor/config-dump integration); depends only on kernel/platform/foundation. |
| `ailh-foundation` | `ailh-config`, `ailh-definition-registry`, `ailh-event-registry`, `ailh-ir`, `ailh-json`, `ailh-telemetry`, `ailh-transport` | `protocol` | Non-plugin shared contract bundle | AP0-03, AP6-05 | Shared config/definition/event/IR/JSON/transport/telemetry contracts. Domain codec/event registration moves under owning core plugins; libraries remain non-plugin. |
| `ailh-agent-protocol` | `ailh-agent-protocol` | `protocol` | Non-plugin agent runtime service contract | AP3-01, AP4-05 | Run state/transitions, context hooks, event query, tool dispatch, lifecycle observations; stable contract for the agent plugin. |
| `ailh-agent` | `ailh-agent` | `core plugin` | Agent runtime/agent-loop core plugin | AP4-05, AP4-04, AP4-07 | Event-sourced agent, hooks, loop, trace, protocol implementation; AP4-05 adds `src/agent/plugin.lisp` (`:core/agent-loop`) publishing `:agent-loop` with `agent-loop`/`default-agent-loop` protocol objects, build/run generics, config/health/context cleanup, and stable `agent-protocol` delegation. AP4-07 adds agent ownership/disposal (`dispose-agent`, `agent-disposed-p`, `agent-owns-scope-p`, `agent-owns-context-p`, `agent-disposed`) while direct default tool components and concrete `make-agent`/`run-agent` fallbacks remain reviewed compatibility paths (AP6-05 allowlist). |
| `ailh-agent-codec` | `ailh-agent-codec` | `protocol` | Non-plugin owner-domain payload/session codec library | AP3-01, AP4-01, AP4-05 | Registers event descriptors/upcasters with event registry; registration/activation owned by session/agent core plugins; no replaceable service instance constructors. |
| `ailh-agent-lifecycle` | `ailh-agent-lifecycle` | `core plugin` | Agent-manager/lifecycle core plugin | AP4-05 | Agent definitions/instances/runs, registry, middleware, scheduler, manager, pause/resume, checkpoint/recovery. AP4-05 adds `src/agent/lifecycle/plugin.lisp`: `:core/agent-registry` publishes `:agent-registry`; `:core/agent-manager` consumes `:agent-registry`/`:agent-loop`/`:model-gateway` and optional `:persistence-service`, publishes `:agent-manager`, context `:ailh-runtime/agent-manager`, and runtime capability bridge. AP4-07 adds per-instance child scope/context ownership (`ensure-agent-instance-scope`, `agent-instance-scope`) and `dispose-agent-instance` with direct created/ready/paused disposal transitions; direct `make-agent-manager`/`make-agent-registry` fallbacks remain for non-plugin callers. |
| `ailh-context` | `ailh-context` | `core plugin` | Context/system-prompt core plugin | AP4-03, AP3-01 | Pure prompt sections/registry, workspace instructions, token budgets, compaction, overflow, artifact bridge. AP4-03 adds `src/agent/context/plugin.lisp` with `:core/prompt-registry` (scope-aware root-scope attachment, runtime bridge), `:core/workspace-instructions`, `:core/context-budgets`, `:core/context-compaction` (`:context-compaction`/`:context-spill`), and `:core/context-artifacts` (`context-artifact-service` spill/event facade) plus config specs, context bindings, health, diagnostics, and cleanup. |
| `ailh-context-bridge` | `ailh-context-bridge` | `core plugin` | Context-governor/agent bridge plugin | AP4-03, AP4-05 | Session-log specializations and governor; AP4-03 adds `src/agent/context-bridge/plugin.lisp` (`:core/context`) publishing `:context-controller` over `:context-budgets`, `:context-compaction`, `:context-spill`, and `:content-store` services; default compaction/spill/content-store constructors at `src/agent/context-bridge/governor.lisp:7,10,13,20-22` remain compatibility fallbacks. |
| `ailh-llm` | `ailh-llm` | `core plugin` | Model-gateway core plugin plus provider protocol library | AP3-01, AP3-02 | AP3-02 adds the `:core/model-gateway` built-in plugin providing `:model-gateway`/`:provider-registry` services and a legacy runtime capability bridge; provider-neutral content/stream/gateway/routing remains. Direct default gateway constructions at `src/llm/gateway-api.lisp:218,223,230,239,248` and routing fallback at `src/llm/routing.lisp:418` remain for later AP4 cutover. |
| `ailh-llm-providers` | `ailh-llm-providers` | `protocol/provider` | Provider plugins (DeepSeek/OpenAI/credential provider) | AP3-02, AP3-04 | AP3-02 adds built-in `:provider/deepseek` and `:provider/openai-compatible` plugins with credential-env-only config specs, required `:provider-registry` injection, scope effects, health, and diagnostics; concrete HTTP/SSE adapters and direct provider/registry construction at `src/llm/providers/config.lisp:272,274` remain. |
| `ailh-tools` | `ailh-tools` | `core plugin` | Tool runtime/guarded pipeline core plugin | AP3-01, AP4-04, AP4-02 | Tool protocol/registry/executor, permissions, approval hooks, sandbox policy/backends, filesystem/process boundaries. AP4-04 adds `src/tools/plugin.lisp`: `:core/tool-registry` publishes a scope-aware `:tool-registry` with root-scope `:TOOL` attachment, context `:ailh-runtime/tool-registry`, and runtime bridge; `:core/tool-executor` requires `:tool-registry`/`:security-manager`/`:execution-service`, publishes the guarded `:tool-executor` with approval/sandbox/workspace/timeout config specs, context `:ailh-runtime/tool-executor`, and runtime bridge. |
| `ailh-builtins` | `ailh-builtins` | `core plugin` | Built-in tool bundle plugin | AP4-04 | First-party tool definitions/handlers and catalog registration; AP4-04 adds `src/builtins/plugin.lisp` (`:core/builtin-tools`) publishing `:builtin-tools` with configurable workspace/additional roots, automatic shell discovery, scoped `:TOOL` contributions, guarded executor handler/permission registration, compatibility idempotence with runtime boot order, health/diagnostics, and owned-entry cleanup. Fallback content/attachment/transport constructors at `src/builtins/catalog.lisp:162,164,166` remain. |
| `ailh-security` | `ailh-security` | `core plugin` (protected) | Protected security/policy/approval/capability plugin | AP2-05, AP3-01, AP4-02, AP6-03 | Security manager, policy decisions, capability lifecycle, approval pipeline/audit. AP4-02 adds `:core/security-manager` core plugin and `security-audit-service`, providing `:security-manager`, policy, approval, capability-token, and audit contracts with runtime/context bridges; direct constructors at `src/security/model.lisp:594,598,618` remain compatibility fallbacks. |
| `ailh-execution-core` | `ailh-execution-core` | `core plugin` (protected) | Protected execution service/core plugin plus execution protocol library | AP4-02 | Execution backend protocol, profiles, usage ledger, isolation/quota boundaries. AP4-02 adds `:core/execution-service` and `:core/execution-usage-ledger` protected plugins providing `:execution-service` and `:execution-usage-ledger` with context/runtime bridges; fallback service construction at `src/execution/core/service.lisp:604` remains compatibility path. |
| `ailh-execution-adapters` | `ailh-execution-adapters` | `protocol/provider` | Execution backend provider plugins and advanced-execution provider | AP4-02 | Terminal, browser/computer-use, worktree, run-code adapters and advanced execution facade. AP4-02 adds `:core/execution` and five protected `:provider/execution-*` backend plugins that register/restore backends in the protected execution service; direct service/backend construction at `src/execution/adapters/execution.lisp:395,659` remains compatibility fallback. |
| `ailh-content` | `ailh-content` | `core plugin` | Content/artifact/attachment store plugin | AP4-01, AP3-01 | Content identity/locator/media contracts, memory/file stores, spill policy, attachments. AP4-01 adds `:core/content-store`/`:core/attachment-store` core plugins and memory/file backend provider plugins; provides `:content-store`/`:attachment-store` with runtime capability bridges and context keys. |
| `ailh-persistence` | `ailh-persistence` | `core plugin` | Persistence service/backend plugin | AP4-01 | Repositories, event/checkpoint/definition stores, outbox/inbox, idempotency, reconciliation, leases, recovery; context key `:ailh-persistence/service`. AP4-01 adds `:core/persistence` and memory/file `:persistence-backend-provider` plugins (file provider uses file stores except memory event store). |
| `ailh-session` | `ailh-session` | `core plugin` | Session service/backend plugin | AP4-01, AP6-01 | Session snapshots, durable backends/handles, projections, replay/query/export, persistence bridge, and AP6-01 plugin-composition metadata validation/migration/compatibility reports. Session-backend protocol remains a stable contract; AP4-01 adds `:core/session` and memory/file `:session-backend-provider` plugins, protected session services, and a `session-service` facade preserving format/replay/fork/export. |
| `ailh-orchestration` | `ailh-orchestration` | `core plugin` | Orchestration/task/subagent plugin | AP4-06 | Durable task DAG, planning/jobs, subagents, coordination and durable records; AP4-06 adds `src/orchestration/plugin.lisp` with `:core/orchestration-scheduler` (`:orchestration-scheduler`, context `:ailh-orchestration/scheduler`, `:max-concurrent`/`:policy`) and `:core/subagent-manager` (`:subagent-manager`, context `:ailh-orchestration/subagent-manager`, `:max-active-subagents`/`:max-depth`, optional `:session-persistence` backend, provider reporting, active-child quiescing); direct default tool/provider/backend constructions in `src/orchestration/subagent*.lisp` remain fallbacks. |
| `ailh-skills` | `ailh-skills` | `core plugin` | Skills plugin (AP3 pilot) | AP3-02, AP4-06 | AP3-02 adds the built-in `:core/skills` plugin and `:skill-registry` service with configurable skill directories/priority and scope cleanup; AP4-06 adds the `:ailh-skills/catalog` context binding plus `+skill-catalog-context-key+`/`context-skill-catalog`, growing the facade to 58 exports while preserving `:ailh-orchestration/skill-registry`; skill definitions/registries, selection, rendering, safe `skill.sexp` loading, layered catalogs, lazy loader binding remain. |
| `ailh-workflow` | `ailh-workflow` | `core plugin` | Workflow plugin | AP4-06 | Durable sequential/versioned DAG workflows, templates, approvals, cancellation, timers/signals, retries/compensation, projections/codecs; AP4-06 adds `src/workflow/plugin.lisp` (`:core/workflow`) publishing `:workflow-registry` (context `:ailh-workflow/registry`) with `:workflow-directories` safe descriptor loading and 106-symbol facade. |
| `ailh-integrations` | `ailh-integrations` | `optional plugin` | MCP/LSP integration plugin or optional bundle | AP4-04, AP5-05 | MCP stdio/HTTP clients and manager, LSP manager, guarded integration tools. AP4-04 adds `src/integrations/plugin.lisp` (`:core/mcp`/`:core/lsp`) publishing `:mcp-manager`/`:lsp-manager` with context keys, config specs, root-scoped tool/prompt contributions, failed-server isolation/degraded health, config-match helpers, and close-time removal of tools/handlers/permissions/instructions; runtime reuses matching managers when bundles are enabled. Direct runtime/reload construction remains a reviewed compatibility path (AP6-05 allowlist); production boot resolves plugin services. |
| `ailh-observability` | `ailh-observability` | `core plugin` | Observability plugin (AP3 pilot) | AP3-02, AP3-04 | AP3-02 adds the built-in `:core/observability` plugin providing `:observability-hooks`, configurable provenance/cost flags and OTLP endpoint, scope cleanup, health, and diagnostics; session-event telemetry bridge, OTLP exporter, provenance/cost hooks, and future evaluation seams remain. |
| `ailh-product-adapter` | `ailh-product-adapter` | `core plugin` | Orchestration product/runtime plugin (or application-plugin split) | AP4-06, AP5-02 | Product orchestration runtime, tools, durable projections; AP4-06 adds `src/product-adapter/plugin.lisp` (`:core/orchestration`) publishing `:orchestration-runtime` (context `:ailh-orchestration/runtime`, required tool-registry/tool-executor/skill-registry/workflow-registry/subagent-manager, optional session-persistence, `:register-tools-p`) and contributing missing orchestration tools with owned-entry cleanup; direct constructors at `src/product-adapter/runtime.lisp:37,50,54` and `src/product-adapter/job-task-tools.lisp:161-163` remain fallbacks. |
| `ailh-runtime` | `ailh-runtime` | `host` (host assembly coordinator) | Host assembly coordinator resolving core plugin services through kernel contracts; `runtime-capability-plugin`/registry remains compatibility bridge/fallback | AP2-01, AP2-02, AP2-03, AP5-01, AP6-06 | `capabilities.lisp`, `runtime.lisp`, `config.lisp`, `runtime-report.lisp`. AP4-07 adds `agent-preset.lisp` plus per-agent child scope/context ownership, tracked-agent disposal, and diagnostics; AP5-01 adds `:service-registry` resolution for prompt/context/storage/security/execution/tools/model/agent/orchestration/integration services, keeping capability registry as compatibility mirror/fallback while production profile boot activates core plugins first. AP6-06 removes the dead transitional `make-core-*` capability plugin factories; catalog descriptors use domain plugin factories. |
| `ailh-management` | `ailh-management` | `host` (bootstrap/composition support) | Host profile/bundle/plugin-store library; application plugin parts split in AP5-02 | AP2-01, AP2-02, AP2-03, AP5-02 | Layered profile/bundle/patch composition, local plugin store, health, reload; no capability component constructors. |
| `ailh-application` | `ailh-application` | `host` (application service implementation adapters) | Concrete capability/provider adapter layer under the host-facing service facade | AP5-02 | Added by AP5-02: owns profile provider/routing installation, session backend factories + metrics/OTLP export, multimodal attachment ingestion, orchestration plan/todo/goal/job adapters, and persistence recovery setup; imports only concrete capability/provider systems and raises `application-error` translated at the `ailh-services` boundary. |
| `ailh-services` | `ailh-services` | `host` (host-facing application facade) | Non-plugin public application facade over control/runtime/management plus `ailh-application` adapters | AP2-04, AP5-02, AP5-04 | AP5-02 split removed direct concrete capability/provider imports while preserving the 190-symbol public API and error contracts; host capability composition remains centralized in `src/services/host-composition.lisp` (control plane/session backend/runtime/control-host factory and `:host/*` service registration); entrypoints resolve host services through bootstrap host. |
| `ailh-control` | `ailh-control` | `core plugin` | Control service/host plugin with host protocol adapter split | AP5-02, AP5-03, AP6-01 | Control plane/host/client/inspect/human commands/transports; AP6-01 adds plugin-composition inspect/diagnostics plus session creation/replay/export/fork composition validation and `:composition-incompatible` mapping. |
| `ailh-protocols` | `ailh-protocols` | `host` (protocol mode adapters) | Non-plugin host protocol adapters (SDK JSON-RPC, ACP, control wire) | AP5-03, AP5-04 | Concrete protocol servers/adapters over public `ailh-services`; not core capability implementations. |
| `ailh-cli` | `ailh-cli` | `host` (UI/mode front-end) | Non-plugin CLI/TUI/REPL mode launcher | AP5-03, AP5-04, AP5-05 | Depends only on `ailh-services` and `ailh-protocols`; starts through bootstrap host and resolves mode services. |
| `ailh-plugin-hello` | `ailh-plugin-hello` | `optional plugin` | Reference extension plugin | AP3-02, AP5-05 | Existing `plugin.sexp` + lifecycle/service/scope/event example; template for extension plugins and docs. |
| `ailh-product` | — (no package) | `host` (umbrella aggregator) | Non-plugin product ASDF umbrella | AP5-01, AP5-02, AP6-06 | Depends on all 33 production module systems; updated as systems split/rename; remains product dependency aggregator. |
| `ailh` | — (no package) | `host` (root entry umbrella) | Non-plugin root entry/test delegate | AP5-01, AP6-06 | Depends on `ailh-product`; delegates `test-op` to `ailh-tests`; no runtime capability logic. |
| `ailh-tests` | `ailh-tests` | `test` | N/A (test-only; not a plugin) | AP0-03, AP6-05, AP6-06 | FiveAM suites and fixtures; updated per migration task; architecture/conformance guards live here. |
| `templates/new-module/ailh-template-example.asd` | `ailh-template-example`, `ailh-template-example-tests` | `test` (template fixture) | N/A (compliance fixture; not a runtime plugin) | AP6-05 | New-module template fixture checked by compliance tests; not loaded into the product runtime. |

Coverage check: 38/38 ASDF files and 43/43 packages are mapped; 33/33
production module systems have a target role and at least one migration task.

## 3. Service contract inventory

The AP3-01 finalized canonical service contract inventory (IDs, contract
versions, interface/system ownership, implementation systems, provider plugins,
context keys, required/optional dependencies, consumer systems, protected
metadata, and event names) is in
[Service Contract Inventory](service-contract-inventory.md), with the
machine-readable source of truth in
[`docs/service-contracts.sexp`](service-contracts.sexp). The guard
`./scripts/check-all-plugin-boundaries.sh` validates the inventory against the
package graph. Sections 3.1 and 3.2 below remain the AP0-02 discovery baseline.

### 3.1 Current runtime capability contracts

These IDs are registered in the compatibility `runtime-capability-registry`
and bridged by core plugins. Production profile boot resolves the kernel
service contracts through `make-runtime :service-registry` first; legacy and
standalone callers still resolve through `runtime-capability-resolve` as a
compatibility fallback (see `src/runtime/capabilities.lisp`,
`src/runtime/runtime.lisp`, and `src/services/host-composition.lisp`).

| Capability ID | Current provider/system | Current construction/resolution | Target owner/plugin | Migration tasks |
| --- | --- | --- | --- | --- |
| `:prompt-registry` (`1.0`) | `ailh-context` | `:core/prompt-registry` domain plugin publishes a scope-aware registry attached to the kernel root scope and bridges the runtime capability; context key `:prompt-registry`; legacy factory fallback remains | Context/system-prompt core plugin | AP4-03, AP5-01 |
| `:content-store` (`1.0`) | `ailh-content` | `:core/content-store` domain plugin resolving memory/file `:content-store-backend` providers; transitional runtime bridge/factory fallback remains | Content/artifact core plugin + backend providers | AP4-01, AP5-01 |
| `:attachment-store` (`1.0`) | `ailh-content` | `:core/attachment-store` domain plugin resolving memory/file `:attachment-store-backend` providers; transitional runtime bridge/factory fallback remains | Content/attachment core plugin + backend providers | AP4-01, AP5-01 |
| `:security-manager` (`1.0`) | `ailh-security` | `:core/security-manager` protected domain plugin providing manager, policy, approval, capability-token, and audit services; transitional runtime factory/bridge remains | Protected security core plugin | AP4-02 |
| `:execution-service` (`1.0`) | `ailh-execution-core` | `:core/execution-service` protected domain plugin consuming `:security-manager` and `:execution-usage-ledger`; transitional runtime factory/bridge remains | Protected execution core plugin | AP4-02 |
| `:execution` (`1.0`) | `ailh-execution-adapters` | `:core/execution` protected domain plugin with `:provider/execution-*` backend providers; transitional runtime factory/bridge remains | Protected execution core plugin plus execution backend provider plugins | AP4-02 |
| `:tool-registry` (`1.0`) | `ailh-tools` | `:core/tool-registry` plugin publishes a scope-aware registry attached to the kernel root scope, context key `:ailh-runtime/tool-registry`, and runtime capability bridge; legacy factory fallback remains | Tool runtime core plugin | AP4-04, AP5-01 |
| `:tool-executor` (`1.0`) | `ailh-tools` | `:core/tool-executor` plugin composes the guarded pipeline over `:tool-registry`/`:security-manager`/`:execution-service`, context `:ailh-runtime/tool-executor`, and runtime bridge; legacy factory fallback remains | Tool runtime core plugin | AP4-04, AP5-01 |
| `:builtin-tools` (`1.0`) | `ailh-builtins` | `:core/builtin-tools` plugin publishes the built-in tool bundle service, scoped definitions, handlers, and permissions with runtime bundle gating | Built-in tools core plugin | AP4-04, AP5-01 |
| `:mcp-manager` (`1.0`) | `ailh-integrations` | `:core/mcp` plugin publishes the MCP manager service, context key `:ailh-integrations/mcp-manager`, and scoped integration tools/instructions | MCP integration core plugin | AP4-04, AP5-05 |
| `:lsp-manager` (`1.0`) | `ailh-integrations` | `:core/lsp` plugin publishes the LSP manager service, context key `:ailh-integrations/lsp-manager`, and scoped LSP tools/permissions | LSP integration core plugin | AP4-04, AP5-05 |
| `:model-gateway` (`1.0`) | `ailh-llm` | `:core/model-gateway` plugin publishes gateway/provider registry services, context keys, and runtime bridge; legacy factory fallback remains | Model-gateway core plugin | AP3-02 |
| `:agent-registry` (`1.0`) | `ailh-agent-lifecycle` | `:core/agent-registry` plugin publishes the definition/instance/run registry service and context key `:ailh-agent-lifecycle/agent-registry` | Agent/lifecycle core plugin | AP4-05 |
| `:agent-loop` (`1.0`) | `ailh-agent` | `:core/agent-loop` plugin publishes the replaceable loop service and context key `:ailh-agent/agent-loop`; default implements stable `agent-protocol` delegation | Agent runtime/loop core plugin | AP4-05 |
| `:agent-manager` (`1.0`) | `ailh-agent-lifecycle` | `:core/agent-manager` plugin injects registry/loop/model gateway, optionally persistence, publishes lifecycle/pause/resume/checkpoint/recovery manager service, context `:ailh-runtime/agent-manager`, and runtime bridge; default factory fallback remains | Agent/lifecycle core plugin | AP4-05, AP5-01 |

### 3.2 Other service, registry, and context-key contracts

| Contract / key | Current owner/provider | Current bindings/consumers | Target owner/plugin | Migration tasks |
| --- | --- | --- | --- | --- |
| Kernel plugin lifecycle/service protocol (`plugin`, `plugin-provide-service`, `plugin-contribute`, `plugin-register-effect`, `plugin-listen-event`, `scope-provide-service`) | `ailh-kernel` | `ailh-runtime` capability plugin, `ailh-plugin-hello`, tests | Kernel non-plugin host; extended with `:inject`/service-driven activation and fail-closed protected-service provision enforcement | AP1-01–AP1-06, AP2-05 |
| `context` and `service-registry` DI protocol | `ailh-kernel` | All production modules | Kernel host; scoped child context/service overlay | AP1-04, AP1-05 |
| Diagnostics sink (`:ailh-kernel/diagnostics`, `diagnostics-sink`) | `ailh-kernel` | Kernel lifecycle/plugin diagnostics, runtime/tooling hooks | Kernel/host diagnostics boundary; plugin diagnostics via injected context | AP1-06, AP6-05 |
| Runtime context keys `:ailh-runtime/runtime`, `:ailh-runtime/tool-registry`, `:ailh-runtime/tool-executor`, `:ailh-runtime/agent-manager`, `:ailh-runtime/capability-registry` | `ailh-runtime` | `ailh-services`, `ailh-control`, `ailh-cli`, `ailh-builtins`, tests | Host/service resolution and compatibility adapter; remove runtime composition keys over time | AP5-01, AP5-04 |
| Provider registry (`:ailh-llm/provider-registry`, `provider-registry` protocol) | `ailh-llm` | `ailh-llm-providers`, runtime/profile provider wiring, subagents | Model-gateway core plugin; provider registry service + provider plugins | AP3-01, AP3-02 |
| Model gateway (`:ailh-llm/model-gateway`) | `ailh-llm` | Gateway API/routing/middleware | Model-gateway core plugin service | AP3-02 |
| Credential provider (`:ailh-llm-providers/credential-provider`) | `ailh-llm-providers` | Provider credential resolution | Provider/credential plugin; protected secret reference policy | AP3-02, AP6-03 |
| Prompt registry (`:prompt-registry`) | `ailh-context` | runtime assembly, context bridge, MCP prompt sections, scoped `:prompt` contributions | `:core/prompt-registry` context plugin | AP4-03, AP5-01 |
| Workspace instructions (`:workspace-instructions`) | `ailh-context` | runtime assembly, instruction sync/diagnostics | `:core/workspace-instructions` context plugin | AP4-03, AP5-01 |
| Context budgets (`:context-budgets`) | `ailh-context` | runtime token meters/context reports, context controller plugin | `:core/context-budgets` context plugin | AP4-03, AP5-01 |
| Compaction/spill policies (`:context-compaction`, `:context-spill`) | `ailh-context` | runtime agent governors, context artifact plugin, context controller plugin | `:core/context-compaction` context plugin | AP4-03, AP5-01 |
| Context artifacts (`:context-artifacts`) | `ailh-context` | artifact spill/event service over content and spill services | `:core/context-artifacts` context plugin | AP4-03 |
| Context governor/controller (`context-controller` protocol, `:context-controller`) | `ailh-context-bridge` | Agent loop, runtime agent factory, context core plugin | `:core/context` context bridge plugin | AP4-03, AP4-05 |
| Security manager/policy/approval/capability/audit contracts (`:security-manager`, `:security-policy`, `:policy-service`, `:policy`, `:capability-service`, `:capability-token`, `:approval-service`, `:approval`, `:audit-service`, `:security-audit`) | `ailh-security` | `ailh-tools`, `ailh-execution-core`, runtime, control approval hooks | Protected security core plugin + bounded audit service | AP2-05, AP4-02, AP6-03 |
| Execution service/backend/ledger contracts (`:execution-service`, `:execution-usage-ledger`, `:execution-backend-*`) | `ailh-execution-core`, `ailh-execution-adapters` | `ailh-tools`, runtime, security, control | Protected execution core plugins + protected execution backend provider plugins | AP4-02 |
| Persistence service (`:ailh-persistence/service`, service `:persistence-service`, backend `:persistence-backend-provider`) | `ailh-persistence` | runtime, agent-lifecycle, orchestration, session bridge | Persistence core plugin + protected memory/file backend providers | AP4-01 |
| Session backend/handle protocol and service (`session-backend`, `open-session-handle`, projections/replay/export; `:session-persistence`/`:session-backend`, context keys `:ailh-session/service`/`:ailh-session/backend`) | `ailh-session` | profiles, control host, runtime, orchestration subagents | Session core plugin + protected memory/file backend providers | AP4-01 |
| Agent protocol (run state/transitions, context hooks, event query, tool dispatch, lifecycle observations) | `ailh-agent-protocol` | `ailh-agent`, context bridge, lifecycle, orchestration | Stable non-plugin agent contract; agent plugin implements it | AP3-01, AP4-05 |
| Agent registry, loop, manager contracts | `ailh-agent-lifecycle`, `ailh-agent` | runtime, agent plugins, control, orchestration | `:core/agent-registry`, `:core/agent-loop`, and `:core/agent-manager` core plugins; `ailh-agent-protocol` remains stable | AP4-05, AP4-06 |
| Tool permission/approval/sandbox/execution pipeline contracts | `ailh-tools` | builtins, agent, orchestration, control | Tool runtime core plugin | AP4-04 |
| Orchestration runtime context (`:ailh-orchestration/runtime`) | `ailh-product-adapter` | runtime, control, orchestration tools/projections | `:core/orchestration` core plugin consuming tool/skill/workflow/subagent services and contributing product tools | AP4-06, AP5-02 |
| Skill registry (`:ailh-orchestration/skill-registry`) and catalog (`:ailh-skills/catalog`) | `ailh-skills` | runtime, orchestration, product tool registration | Skills core plugin | AP3-02, AP4-06 |
| Workflow registry/engine/durable projections | `ailh-workflow` | product-adapter, orchestration, runtime | `:core/workflow` core plugin (`:workflow-registry`) | AP4-06 |
| Scheduler and managed subagent/coordination runtime | `ailh-orchestration` | workflow plugins, product runtime, orchestration tools | `:core/orchestration-scheduler` (`:orchestration-scheduler`) and `:core/subagent-manager` (`:subagent-manager`) core plugins | AP4-06 |
| Observability hooks (`apply-provenance-hook`, `apply-cost-hook`, OTLP exporter) | `ailh-observability` | runtime/session telemetry | Observability core plugin | AP3-02 |
| MCP/LSP manager and tool-install protocol | `ailh-integrations` | runtime, diagnostics/reload, control | Optional MCP/LSP integration plugin/bundle | AP4-04, AP5-05 |
| Control host/plane/client protocol and SDK/ACP JSON-RPC adapters | `ailh-control`, `ailh-protocols` | `ailh-cli`, `ailh-services`, Emacs/protocol clients | Control core plugin service + host protocol adapters | AP5-02, AP5-03 |
| Plugin manifest/service-contract descriptors (`plugin.sexp`, `:service-contracts`, additive `:permissions`) and protected service contracts (`:security-manager`, `:security-policy`, `:execution-service`, `:execution`, `:approval-service`, `:approval`, `:policy-service`, `:policy`, `:session-persistence`, `:session-backend`, `:session-backend-provider`, `:persistence-service`, `:persistence-backend-provider`, `:capability-service`, `:capability-token`, `:audit-service`, `:security-audit`, `:execution-usage-ledger`, `:execution-backend-local-process`, `:execution-backend-terminal`, `:execution-backend-browser`, `:execution-backend-computer`, `:execution-backend-worktree`) | `ailh-kernel`, `ailh-boot` (`service-protection.lisp`), `ailh-management` | catalog/loader, bootstrap host, plugin tree/profile composition, plugin store/doctor | Kernel/host manifest and catalog protocol with boot-owned protected contract catalog and explicit profile `:trusted-plugins` authorization | AP1-01, AP2-02, AP2-03, AP2-05 |
| Runtime configuration/profile/bundle composition (`:bundles`, `:disabled-bundles`, `:plugins` rows, `:plugin-bundles`, `:trusted-plugins`, patches) and host mode service resolution | `ailh-management`, `ailh-runtime`, `ailh-boot`, `ailh-services` | profiles, runtime config validation, mode launchers | Host layered profile/plugin-tree composition, `:host/*` service resolution, mode requirements, and protected-service trust authorization | AP2-03, AP2-04, AP2-05, AP5-04 |
| Boot fail-fast diagnostic codes/reports (`bootstrap-host-diagnostics`, `bootstrap-fail-fast-error`, health/doctor/`--dump-config` `:diagnostics`/`:bootstrap`) | `ailh-boot` diagnostics, `ailh-management` health/plugin reports, `ailh-services` health/doctor/config dump facades | bootstrap host operations, CLI health/plugin/doctor/config dump | Boot host diagnostic protocol with deterministic codes, rollback cleanup, and additive health/doctor/config-dump fields | AP2-06, AP5-04 |

## 4. Direct construction site inventory

### 4.1 Scope of the scan

The scan covers production constructors of replaceable core components and
service/registry/manager objects in assembly, bootstrap, and default-fallback
paths. It excludes value objects, messages, tool parameters/definitions,
configuration validation-only temporary objects (for example
`src/runtime/config.lisp:298-309`), data structures, test fixtures, and pure
helper objects.

Each entry has a target migration task; `AP5-01` removed the hardwired
production composition path in favor of host/plugin service resolution. AP6-05
enforces the remaining canonical/plugin/compatibility-fallback sites through
the AST-based allowlist in `t/architecture/all-plugin-compliance-tests.lisp`
(33 replaceable core constructors, 111 reviewed file/site pairs); AP6-06
removes dead transitional `make-core-*` and plugin-factory alias exports with no
callers. Adding, removing, or moving a direct constructor requires an
intentional allowlist update and passing the consolidated compliance suite.

### 4.2 Runtime capability and runtime assembly sites

| Site | Direct constructors / components | Target owner/plugin | Migration tasks |
| --- | --- | --- | --- |
| `src/runtime/capabilities.lisp:243` | `make-prompt-section-registry` (`:prompt-registry`) legacy factory fallback; `:core/prompt-registry` plugin provides the registry and runtime bridge | Context plugin | AP4-03, AP5-01 |
| `src/runtime/capabilities.lisp:249-251` | `make-file-content-store` / `make-memory-content-store` (`:content-store`) | Content plugin | AP4-01 |
| `src/runtime/capabilities.lisp:256-261` | `make-attachment-store` (`:attachment-store`) | Content plugin | AP4-01 |
| `src/runtime/capabilities.lisp:267` | `default-security-manager` (`:security-manager`) | Security plugin (protected) | AP4-02 |
| `src/runtime/capabilities.lisp:270` | context execution-service value (`:execution-service`) | Execution plugin (protected) | AP4-02 |
| `src/runtime/capabilities.lisp:276-285` | `make-advanced-execution` (`:execution`) | Execution plugin (protected) | AP4-02 |
| `src/runtime/capabilities.lisp:290` | `make-tool-registry` (`:tool-registry`) legacy factory fallback; `:core/tool-registry` plugin provides the scope-aware registry and runtime bridge | Tools plugin | AP4-04, AP5-01 |
| `src/runtime/capabilities.lisp:295-306` | `make-tool-executor`, `make-sandbox-policy` (`:tool-executor`) legacy factory fallback; `:core/tool-executor` plugin provides the guarded pipeline and runtime bridge | Tools plugin | AP4-04, AP5-01 |
| `src/runtime/capabilities.lisp:310-311` | `make-model-gateway` (`:model-gateway`) | Model-gateway plugin | AP3-02 |
| `src/runtime/capabilities.lisp:316-337` | `make-agent-manager` (`:agent-manager`) fallback prefers plugin manager context value and plugin registry/loop context keys; `:core/agent-manager` supplies the bridged service | Agent/lifecycle plugin | AP4-05, AP5-01 |
| `src/runtime/capabilities.lisp:175-201` | `make-runtime-capability-plugin` bridge (production plugin subclass); AP2-02 `make-core-*` built-in capability plugin factories were removed in AP6-06 | Compatibility bridge remains deprecated fallback; built-in catalog descriptors reference domain core plugins | AP1-01, AP2-02, AP5-01, AP6-06 |
| `src/runtime/runtime.lisp:341,357` | `make-runtime-capability-registry`, `register-default-runtime-capabilities` | Host service-tree assembly | AP5-01 |
| `src/runtime/runtime.lisp:373-380` | `runtime-capability-resolve :prompt-registry` (plugin bridge value), `make-time-context-prompt-section` | Context plugin | AP4-03 |
| `src/runtime/runtime.lisp:384-390` | prefers a matching `:workspace-instructions` plugin loader; direct `make-workspace-instruction-loader` fallback | Context plugin | AP4-03, AP5-01 |
| `src/runtime/runtime.lisp:392-401` | `runtime-capability-resolve :content-store/:attachment-store` | Content plugin | AP4-01 |
| `src/runtime/runtime.lisp:407-437` | resolve/fallback security-manager, execution-service, execution | Security/execution plugins | AP4-02 |
| `src/runtime/runtime.lisp:439-453` | prefers matching `:context-budgets` registry and `:context-compaction`/`:context-spill` policies; direct constructors remain fallback | Context plugin | AP4-03, AP5-01 |
| `src/runtime/runtime.lisp:456-466` | `make-skill-catalog`, `load-workflow-registry`, `make-subagent-manager` | Skills/workflow/orchestration plugins | AP3-02, AP4-06 |
| `src/runtime/runtime.lisp:468-494` | resolve plugin tool-registry/tool-executor via bridges; skip duplicate built-in registration when plugin scoped tools already exist; direct `register-builtin-tools` fallback respects `:builtin-tools` bundle gating | Tools/builtins plugin | AP4-04, AP5-01 |
| `src/runtime/runtime.lisp:497-505` | `make-orchestration-runtime`, `orchestration-register-tools` | Orchestration product plugin | AP4-06 |
| `src/runtime/runtime.lisp:509-522` | reuse matching `:mcp-manager`/`:lsp-manager` plugin services when runtime bundles are enabled; direct `make-mcp-manager`/`make-lsp-manager` fallback remains | MCP/LSP integration plugin | AP4-04, AP5-01 |
| `src/runtime/runtime.lisp:524-533` | resolve model-gateway/agent-manager | Model-gateway/agent plugins | AP3-02, AP4-05 |
| `src/runtime/runtime.lisp:535-559` | `make-instance 'runtime` object storing assembled components | Host/runtime assembly coordinator | AP5-01 |
| `src/runtime/runtime.lisp:224-225` | `%runtime-subagent-session-backend` constructs file/memory session backend | Session plugin | AP4-01, AP4-06 |
| `src/runtime/runtime.lisp:136-159` | `%runtime-install-context` installs service/runtime/context keys | Host service resolution + compatibility | AP5-01, AP1-04 |
| `src/runtime/runtime-report.lisp:692-707` | reload constructs `make-mcp-manager`, `make-lsp-manager`; manager close cleans tools/instructions and runtime reload re-applies filters | MCP/LSP integration plugin | AP4-04, AP5-01 |

### 4.3 Bootstrap, profile, services, and control sites

| Site | Direct constructors / components | Target owner/plugin | Migration tasks |
| --- | --- | --- | --- |
| `src/services/profile.lisp:33-34` | `make-control-plane`, `make-memory-session-backend` defaults | Host bootstrap + session/control plugins | AP2-01, AP5-02 |
| `src/services/profile.lisp:83-85` | `make-runtime`, `make-runtime-config` | Runtime assembly host | AP5-01 |
| `src/boot/bootstrap.lisp` | `make-context`, `make-kernel`, `make-plugin-catalog`, `catalog-load-plugin`, `kernel-start`/`kernel-stop` (moved out of `services/profile` by AP2-01) plus `bootstrap-activate-plugin-tree` dependency-driven row activation | Bootstrap host | AP2-01, AP2-02, AP2-03, AP5-02 |
| `src/boot/core-catalog.lisp` | `make-plugin-descriptor` built-in core manifests/descriptors, core bundle assembly, and catalog diagnostics | Built-in core plugin catalog | AP2-02, AP2-03 |
| `src/boot/plugin-tree.lisp` | Pure layered plugin-row validation/merge, core bundle row seeding, service-binding normalization/conflicts, provenance/effective tree composition | Bootstrap profile plugin-tree model | AP2-03 |
| `src/services/profile.lisp` | `make-bootstrap-host` with profile plugin tree, explicit `bootstrap-activate-plugin-tree` or legacy `bootstrap-load-plugins`, `bootstrap-start`, `bootstrap-shutdown`; host composition delegated to `host-composition.lisp` | Bootstrap host + session/control plugin | AP2-01, AP2-03, AP2-04, AP5-02 |
| `src/services/host-composition.lisp` | `make-control-plane`, `make-file-session-backend`/`make-memory-session-backend`, `make-runtime`/`make-runtime-config`, `make-control-host`; registers `:host/*` services and composes control host on demand | Host capability composition + service resolution | AP2-04, AP5-02 |
| `src/services/application-profile.lisp` | `load-headless-profile nil :composition :headless` fallback and host-composition runtime/session helpers; no direct control/runtime/backend construction | Bootstrap host composition | AP2-04, AP5-02 |
| `src/services/profile.lisp:189-190` | `install-provider-from-config`, `install-model-routes-from-config` | Provider/model-gateway plugins | AP3-02 |
| `src/services/profile.lisp:205-214` | `make-runtime` | Runtime assembly host | AP5-01 |
| `src/services/profile.lisp` boot plugin loading | delegates discovery/load to `bootstrap-load-plugins` over M24 descriptors | Host built-in/external catalog (reuse M24) | AP2-02, AP2-03 |
| `src/services/application-profile.lisp:15,19` | file/memory session backend resolution | Session plugin | AP4-01, AP5-02 |
| `src/services/application-profile.lisp:127-130` | `make-runtime` for runtime overrides | Runtime assembly host | AP5-01 |
| `src/services/application.lisp:42,45,68,78,83,88,93,96,104-105` | `make-application-service`, `make-profile-control-host`, `make-control-host`, `make-profile-application-service`, component coercion | Host/application plugin architecture | AP5-02 |
| `src/cli/context.lisp:61` | `make-profile-application-service` in CLI context | Host/application plugin architecture | AP5-02, AP5-03 |
| `src/control/host.lisp:102-110` | `make-control-host` defaults: plane, session backend, context, human-command registry | Control plugin/host adapter | AP5-02, AP5-03 |
| `src/control/host-agent.lisp:230-231` | `make-tool-registry`, `make-tool-executor` in default agent factory | Tools plugin | AP4-04, AP5-03 |
| `src/control/plane.lisp:23` | `make-control-plane` | Control plugin/host adapter | AP5-02, AP5-03 |
| `src/management/plugins.lisp:427,500` | `make-plugin-catalog` for plugin store diagnostics/reload | Host plugin store/catalog (reuse M24) | AP2-02 |

### 4.4 Domain-local default/fallback construction sites

| Site | Direct constructors / components | Target owner/plugin | Migration tasks |
| --- | --- | --- | --- |
| `src/agent/agent.lisp:205,249` | default `make-tool-executor`, `make-tool-registry` in `make-agent` | Tools/agent plugins | AP4-04, AP4-05, AP4-07 |
| `src/agent/lifecycle/manager.lisp:87` | `make-agent-registry`/`make-agent-manager` fallback when no plugin registry/loop is injected; `:core/agent-manager` injects services | Agent/lifecycle plugin | AP4-05, AP5-01 |
| `src/agent/context/compaction.lisp:250,300,402,456` | default `make-compaction-policy` fallbacks in compaction helpers; plugin service supplies configured policy | Context plugin | AP4-03 |
| `src/agent/context-bridge/governor.lisp:7,10,13,20-22` | default `make-compaction-policy`, `make-spill-policy`, `make-memory-content-store`; `:core/context` resolves plugin services | Context plugin | AP4-03 |
| `src/content/content-store.lisp:330,356` | default `make-spill-policy` fallbacks in content-store helpers | Content/context plugins | AP4-01, AP4-03 |
| `src/orchestration/subagent.lisp:22,101,118,143,149,301,306` | default executor/registry, isolated context/provider registry, budgeted executor, scoped registry | Orchestration/session/tools/agent plugins | AP4-06, AP4-01, AP4-04 |
| `src/orchestration/subagent-local-provider.lisp:68,73,79` | `budgeted-tool-executor`, scoped `make-tool-registry`, `make-agent` | Orchestration/agent plugins | AP4-06, AP4-05 |
| `src/orchestration/subagent-runtime.lisp:70,74,79` | `make-subagent-provider-registry`, local subagent providers, memory session backend | Orchestration/session plugins | AP4-06, AP4-01 |
| `src/builtins/catalog.lisp:162,164,166` | fallback `make-memory-content-store`, `make-attachment-store`, `make-curl-web-transport` | Builtins/content plugin | AP4-04 |
| `src/skills/skill-catalog.lisp:306` | `make-skill-loader-executor` constructs tool executor | Skills plugin | AP3-02, AP4-06 |
| `src/llm/gateway-api.lisp:218,223,230,239,248` | default `make-model-gateway` in context/helper/routing paths | Model-gateway plugin | AP3-02 |
| `src/llm/providers/config.lisp:272,274` | `make-provider-from-config`, fallback `make-provider-registry` | Provider plugin | AP3-02 |
| `src/llm/routing.lisp:418,421` | fallback `make-provider-registry`, `make-routing-provider-from-config` | Provider/model-gateway plugin | AP3-02 |
| `src/security/model.lisp:594,598,618` | `default-security-manager` / `make-security-manager` / install fallback | Security plugin (protected) | AP4-02 |
| `src/execution/core/service.lisp:604` | fallback `make-execution-service` in context helper | Execution plugin (protected) | AP4-02 |
| `src/execution/adapters/execution.lisp:395,659` | fallback `make-execution-service` and backend setup | Execution plugin (protected) | AP4-02 |
| `src/tools/boundaries.lisp:679,705` | `make-local-process-execution-service` / `make-execution-service` fallback | Security/execution/tools plugins | AP4-02, AP4-04 |
| `src/product-adapter/runtime.lisp:37,50,54,201` | `make-orchestration-runtime`, context installation, default `load-workflow-registry` | Orchestration product plugin | AP4-06 |
| `src/product-adapter/job-task-tools.lisp:161-163` | `make-task-tool-executor` | Orchestration product plugin | AP4-06 |
| `src/runtime/runtime-report.lisp:66` | `make-context-governor` for runtime agent factory/report path; uses resolved plugin policies when matching | Context/agent plugins | AP4-03, AP4-05 |
| `src/runtime/runtime-report.lisp` `runtime-create-agent` | Always creates owned child context/scope, applies preset contributions, builds through active `:agent-loop` service or `make-agent`, and tracks agents for disposal | Agent/loop/context plugins | AP4-05, AP4-07, AP5-01 |

### 4.5 Service install/context binding sites

These sites bind service objects into kernel contexts and must migrate from
ad-hoc context keys to scoped service resolution (or a documented compatibility
adapter):

| Site | Binding/helper | Owner/target | Migration tasks |
| --- | --- | --- | --- |
| `src/agent/context/prompt.lisp:337-341` | `install-prompt-registry` / `:prompt-registry`; `:core/prompt-registry` plugin also installs/restores it with scope effects | Context plugin | AP4-03 |
| `src/llm/provider.lisp:149-153` | `install-provider-registry` / `:ailh-llm/provider-registry` | Model-gateway/provider plugin | AP3-02 |
| `src/llm/gateway-api.lisp:207-211` | `install-model-gateway` / `:ailh-llm/model-gateway` | Model-gateway plugin | AP3-02 |
| `src/llm/providers/credentials.lisp:180-184` | `install-credential-provider` | Provider/credential plugin | AP3-02, AP6-03 |
| `src/security/model.lisp:605-609` | `install-security-manager` / `:ailh-security/manager` | Security plugin (protected) | AP4-02 |
| `src/execution/core/service.lisp:589-593` | `install-execution-service` / `:ailh-execution-core/service` | Execution plugin (protected) | AP4-02 |
| `src/persistence/service.lisp:174-178` | `install-persistence-service` / `:ailh-persistence/service` | Persistence plugin | AP4-01 |
| `src/product-adapter/runtime.lisp:50-54` | `install-orchestration-runtime` / `:ailh-orchestration/runtime` | Orchestration product plugin | AP4-06 |
| `src/skills/skill.lisp:420-424` | `install-skill-registry` / `:ailh-orchestration/skill-registry` | Skills plugin | AP3-02, AP4-06 |
| `src/runtime/capabilities.lisp:149-153` | `install-runtime-capability-registry` | Host compatibility adapter/service tree | AP5-01, AP5-04 |
| `src/runtime/runtime.lisp:136-159` | `%runtime-install-context` runtime/tool/agent-manager keys | Host service resolution/compatibility | AP5-01, AP5-04 |

## 5. Verification checklist

- [x] All 38 ASDF files classified; 33 production systems have a target
  owner/plugin and migration tasks.
- [x] All 43 packages mapped to their owning system (39 production, example
  plugin, test package, and template fixture packages).
- [x] All 10 current runtime capability IDs mapped to target plugins and AP
  tasks; AP2-02 registers them as built-in core catalog descriptors backed by
  transitional `ailh-runtime` capability plugin factories.
- [x] Context-installed services and the documented service/registry/protocol
  contracts mapped to target owners.
- [x] Direct constructors of replaceable core components in runtime,
  bootstrap/profile/services, control, agent, orchestration, builtins, skills,
  LLM, security, execution, and product adapters mapped to AP tasks.
- [x] Non-plugin boundaries recorded for kernel/platform/foundation/protocol
  libraries and bootstrap/entry/UI mode hosts.
- [x] Known test-only/umbrella exceptions recorded (`ailh-tests`,
  `ailh-product`, `ailh`).
- [x] AP0-03 package/plugin boundary and cycle guard added
  (`scripts/check-all-plugin-boundaries.sh`); direct construction sites remain
  mapped here for AP3–AP5 removal.
- [x] AP0-03 baseline recorded in
  [Architecture Baseline Metrics](architecture-baseline.md#7-all-plugin-architecture-baseline-ap0-03).
- [x] AP0-04 compatibility matrix frozen in
  [All-Plugin Architecture Compatibility Matrix](all-plugin-compatibility-matrix.md);
  every migration task references the applicable surfaces and classification
  rules.
- [x] AP3-01 finalized canonical service contract inventory recorded in
  [Service Contract Inventory](service-contract-inventory.md) /
  [`service-contracts.sexp`](service-contracts.sexp), validated by the
  all-plugin boundary guard (currently 55 contracts, 0 implementation-boundary
  violations).
- [x] AP3-02 pilot core plugins delivered (`:core/observability`, `:core/skills`,
  `:core/model-gateway`, `:provider/deepseek`, `:provider/openai-compatible`)
  with shared config specs, service contracts activated (`:observability-hooks`,
  `:skill-registry`, `:provider-registry`), scope effects, health,
  diagnostics, opt-in bundles, and profile disable/replace tests; see
  [Core Plugin Template](core-plugin-template.md).
- [x] AP3-03 scoped plugin contribution resolution verified end to end: runtime
  and agent scopes resolve `:tool`, `:prompt`, `:skill`, and `:provider`
  contributions through agent-local overlays without manual context injection;
  plugin start/stop/restart changes agent-visible inputs and sibling agent
  scopes remain isolated (`src/runtime/agent-scope.lisp`,
  `t/plugins/contribution-e2e-tests.lisp`).
- [x] AP3-04 pilot plugin replacement and rollback paths verified through
  profile-patch swaps (provider, skills, observability), disable/re-enable,
  dynamic `kernel-replace-plugin` success/explicit-error/rollback, provider
  diagnostics, and startup-failure cleanup (`t/plugins/replacement-rollback-tests.lisp`,
  suite `:ailh-plugin-replacement`).
- [x] AP4-01 storage core plugins and replaceable backend providers delivered:
  `:core/content-store`, `:core/attachment-store`, `:core/session`, and
  `:core/persistence` resolve memory/file provider plugins, publish services and
  compatibility context keys, and preserve session format/replay/fork/export
  and persistence formats; `:core-base` expanded to sixteen rows with opt-in
  `:core-storage`; protected contracts expanded to thirteen; `t/plugins/storage-core-plugin-tests.lisp`
  (suite `:ailh-storage-plugins`) covers validation, services, restart
  persistence, and fail-fast cleanup. AP4-02 subsequently expanded `:core-base`
  to twenty-two rows and protected contracts to twenty-three.

- [x] AP4-02 protected security and execution core plugins delivered: `:core/security-manager` publishes policy, approval, capability-token, and audit services; `:core/execution-usage-ledger`, `:core/execution-service`, `:core/execution`, and five protected `:provider/execution-*` backend providers register/restore backends with fail-closed behavior; protected contracts total 23, service contracts 42, and `:core-base` 22 rows. `t/plugins/security-execution-plugin-tests.lisp` (suite `:ailh-security-execution-plugins`) covers catalog/config/protection validation, audit/capability/policy fail-closed enforcement, runtime capability integration, provider lifecycle restoration, disabled-provider fail-closed behavior, and clean shutdown. Runtime/host direct security/execution construction remains a reviewed compatibility fallback (AP6-05 allowlist); AP5-01 resolves production boot through plugin services.
- [x] AP4-03 context/system-prompt core plugins delivered: `:core/prompt-registry` (`ailh-context`) publishes a scope-aware prompt registry attached to the kernel root scope with runtime `:prompt-registry` bridge; `:core/workspace-instructions`, `:core/context-budgets`, `:core/context-compaction` (`:context-compaction`/`:context-spill`), and `:core/context-artifacts` (`context-artifact-service` spill/event facade) publish context services with config specs, context bindings, health, diagnostics, and scope cleanup; `:core/context` (`ailh-context-bridge`) activates `:context-controller` over the budget/policy/content services. At AP4-03 delivery, service contracts totaled 47 (46 active, 0 reserved, 1 planned), the catalog had 35 built-in descriptors, and `:core-base` had 27 rows with `:core-context` 10 rows. Runtime prefers matching plugin services with direct compatibility fallback, keeps effective prompt diagnostics compatible, and agent-scoped `:prompt` contributions apply and unwind. `t/plugins/context-core-plugin-tests.lisp` (suite `:ailh-context-plugins`) covers catalog/config/validation, services, prompt scope unwind, workspace/artifact behavior, runtime integration, disable/fallback, and clean shutdown.
- [x] AP4-04 tools, guarded executor, built-in tools, and MCP/LSP integration core plugins delivered: `:core/tool-registry`/`:core/tool-executor` (`ailh-tools`) publish scope-aware tool services with root-scope `:TOOL` attachment, config specs, context keys, and runtime bridges; `:core/builtin-tools` (`ailh-builtins`) publishes `:builtin-tools` and contributes scoped definitions/handlers/permissions with owned-entry cleanup and runtime bundle-gating compatibility; `:core/mcp`/`:core/lsp` (`ailh-integrations`) publish `:mcp-manager`/`:lsp-manager` with root-scoped integration tools/instructions, config matching, per-server isolation/degraded health, and close-time cleanup. At AP4-04 delivery, catalog had 38 descriptors, `:core-tools` 11 rows, `:core-integrations` 2 rows, `:core-base` 27 rows; service contracts totaled 50 (49 active, 0 reserved, 1 planned) with 23 protected contracts. `t/plugins/tools-integration-plugin-tests.lisp` (suite `:ailh-tools-integration-plugins`) covers catalog/config validation, tool execution/approval paths, scoped contribution unwind, builtin lifecycle/disable/bundle gating, MCP filtering/failure isolation, LSP tools, runtime manager reuse, and clean shutdown.
- [x] AP4-05 agent registry, loop, and lifecycle core plugins delivered: `:core/agent-loop` (`ailh-agent`) publishes `:agent-loop` with `agent-loop`/`default-agent-loop` protocol objects and stable `agent-runtime-run` delegation; `:core/agent-registry` (`ailh-agent-lifecycle`) publishes `:agent-registry`; `:core/agent-manager` (`ailh-agent-lifecycle`) consumes registry/loop/model-gateway plus optional persistence, publishes `:agent-manager`, context `:ailh-runtime/agent-manager`, and runtime capability bridge, covering lifecycle runs, pause/resume, checkpoints, and recovery. `ailh-agent-protocol` remains unchanged and stable. At AP4-05 delivery the catalog had 40 descriptors and `:core-base` had 29 rows; service contracts totaled 52 (51 active, 0 reserved, 1 planned) with 23 protected contracts (AP4-06 later expands to 44 descriptors and 55 active contracts). `t/plugins/agent-core-plugin-tests.lisp` (suite `:ailh-agent-plugins`) covers catalog/config validation, service/context/runtime publication, lifecycle/pause/resume/checkpoint/recovery, disabled-manager fallback, stable protocol delegation, alternate loop mount, and clean shutdown.
- [x] AP4-07 per-agent scope/context isolation, preset overrides, and disposal delivered: runtime agents always own child contexts/scopes under explicit/runtime/registry root scope; `agent-preset`/`:preset`/`:preset-overrides` provide layered model/prompt defaults and scoped tool/prompt/skill/provider overrides; `dispose-agent`/`agent-disposed-p` and runtime tracking release owned resources without deleting history; `runtime-close` and control-host unregister dispose agents; lifecycle instances own child scopes/contexts and `dispose-agent-instance` releases them while retaining runs/checkpoints. `t/plugins/agent-scope-isolation-tests.lisp` (suite `:ailh-agent-scope-isolation`) covers concurrent isolation, root inheritance, presets, scoped registries, disposal, runtime-close, and lifecycle cleanup. Production metrics are 38 packages, 216 edges, 5860 exports, 443 source files, 123720 lines (`ailh-agent` 282, `ailh-agent-lifecycle` 172, `ailh-runtime` 173); service contracts remain 55 active with 23 protected.
- [x] AP6-06 architecture closeout delivered: removed dead transitional compatibility factories (ten `make-core-*` runtime factories, `make-builtins-core-plugin`, `make-mcp-integration-core-plugin`, `make-lsp-integration-core-plugin`) with architecture deletion guards; refreshed complete RFC-0001–RFC-0006 implementation audit and RFC status index/headers; updated README, user/developer/configuration/architecture/compatibility/roadmap/release/changelog docs; no TODO/FIXME markers remain (`:TODO_WRITE` is a model tool); full `./scripts/check.sh` passes with 32734 FiveAM checks (32732 pass, 2 opt-in live-provider skips, 0 fail), 7 Emacs ERT tests, coverage gate (67.7%), benchmark/stability, and reproducible release checks. Production metrics are 39 packages, 217 edges, 5918 exports (`ailh-runtime` 171, `ailh-builtins` 59, `ailh-integrations` 185), 453 source files, 126319 lines; service contracts remain 55 active with 23 protected.
- [x] AP6-05 consolidated architecture compliance gates delivered: `t/architecture/all-plugin-compliance-tests.lisp` (suite `:ailh-all-plugin-compliance`) covers dependency/host-allowlist guards (reviewed exact allowlist, role disjointness, boundary output, unclassified-package and capability-to-host fixtures), AST-based direct-constructor allowlist (33 constructors, 111 sites, seeded scanner checks), built-in core plugin contract-test matrix (44 descriptors/20 systems, contract inventory/protection/factory parity, 23 protected contracts), and tree boot matrix (all 11 catalog bundles with `:core-base`, 3 shipped compositions, 6 shipped profiles offline-sanitized, alternate file storage providers) including start/health/shutdown cleanup. The boundary guard now prints the reviewed host allowlist and rejects duplicate role lists. No production source/package/export/service-contract changes; metrics remain 39 packages, 217 edges, 5931 exports (`ailh-boot` 149), 453 source files, 126420 lines with 55 active/23 protected contracts.
- [x] AP6-04 performance baselines and caching strategy delivered: `scripts/benchmark.lisp` / `./scripts/bench.sh` now measure plugin-tree resolution, warmed bootstrap-host startup, scoped service lookup, prompt assembly, and split agent create/run timings with structural/digest invariants; `docs/performance.md` documents workloads, cached strategy, and committed sample `docs/performance-baseline.sexp`. Service registries cache child-overlay effective definitions with mutation-generation invalidation (register/unregister/dispose clear singleton+lookup caches, detached overlays bypass cache), prompt section merging/rendering are linear-time, and `t/kernel/performance-caching-tests.lisp` (suite `:ailh-performance-caching`) verifies replacement/disposal/scope-override cache invalidation. Production metrics are 39 packages, 217 edges, 5931 exports (`ailh-boot` 149), 453 source files, 126420 lines; service contracts remain 55 active with 23 protected.
- [x] AP6-03 security review and threat model delivered: [Security review](security-review.md) documents assets/trust boundaries and the six security surfaces; `t/plugins/security-review-tests.lisp` (suite `:ailh-security-review`) covers adversarial manifests, protected-service direct/scope bypass rejection, profile trust/override fail-closed cases, secret redaction across dump/inspect/CLI surfaces, and plugin tool contribution through the guarded pipeline. Manifest parsing is bounded (1 MiB/32 depth/cycle and node/string limits); protected service registration enforcement covers scope/direct registry paths with kernel lifecycle identity; profile/composition/config/control/CLI dumps redact schema secrets and literal header/environment values while runtime values remain real. Production metrics are 39 packages, 217 edges, 5931 exports (`ailh-boot` 149), 453 source files, 126371 lines; service contracts remain 55 active with 23 protected.
- [x] AP6-02 lifecycle fault-injection hardening delivered: `t/kernel/lifecycle-fault-injection-tests.lisp` (suite `:ailh-lifecycle-faults`) covers initialize/start failure, startup rollback with failing stop, bulk shutdown stop failure, transactional unload/replace failure and rollback-failed, service disappearance/waiting/degraded recovery, provider stop-failure consumer restore/restart failure, and bootstrap-host startup/shutdown failure with real worker threads, child processes, child scopes, and effects. Kernel failed initialize/start restores context snapshots; bulk stop and startup rollback dispose failed-stop plugin scopes best-effort; failed plugins record causes and surface `:unhealthy`/`:plugin-failed` health and doctor issues even after failed startup. Production metrics remain 39 packages, 217 edges, 5930 exports, 453 source files, 126147 lines; service contracts remain 55 active with 23 protected.
- [x] AP6-01 effective plugin composition recording and replay validation delivered: schema-version-1 `:plugin-composition` session metadata records plugin IDs, versions, statuses, declared service contracts, and service providers with contract versions/protected flags; `bootstrap-host-plugin-composition` and control `:inspect/plugin-composition` expose active composition; session create/agent session creation record it; replay/fork/export/import validate or migrate legacy-unrecorded composition (or compare with current host composition), incompatible replay/fork/import fails with `session-plugin-composition-incompatible` / control `:composition-incompatible`, and export/replay return `:plugin-composition` + `:plugin-composition-report`. Production metrics are 39 packages, 217 edges, 5930 exports, 453 source files, 126056 lines; service contracts remain 55 active with 23 protected.
- [x] AP5-05 examples and user/developer documentation migration delivered: all shipped profile templates use `:plugin-bundles`/`:plugins` rows with zero deprecation warnings; `:core/builtin-tools` rows accept safe-plist `:web-config` exposed as `runtime-web-config` for readiness/effective-config/fallback; provider rows accept `:model-capabilities`; explicit-tree profiles discover external descriptors from the default per-user plugin store plus profile `:plugin-directories` via `bootstrap-discover-plugins` without legacy auto-loading; market-MCP and live-acceptance helpers support plugin-row providers/MCP while preserving legacy inputs; user/configuration/developer/architecture/core-plugin-template READMEs, hello plugin guide, and ADR-0177 document the new composition and core/extension plugin authoring. Production metrics are 39 packages, 217 edges, 5911 exports, 451 source files, 125327 lines; service contracts remain 55 active with 23 protected.
- [x] AP5-04 compatibility deprecation diagnostics and migration policy delivered: `ailh-boot` adds `src/boot/deprecation.lisp`, stable `:deprecation/*` warning codes, per-field migration guidance, and `bootstrap-deprecation-policy` (AP5-04 through AP6-06 migration window and removal conditions); profile/composition dumps include `:deprecations`, bootstrap diagnostics/health/plugin doctor/CLI `diagnostics summary`/`--dump-config` report warning-only guidance without changing fatal issues or fail-fast behavior; `runtime-capability-plugin` signals `runtime-capability-plugin-deprecated` and provides kernel `plugin-deprecation-diagnostics` (kernel budget 420 to 421); `examples/profiles/plugin-tree.sexp.example` demonstrates zero-warning plugin rows/bundles while existing examples boot with guidance until AP5-05. Production metrics are 39 packages, 217 edges, 5908 exports, 451 source files, 125210 lines; service contracts remain 55 active with 23 protected.
- [x] AP5-03 bootstrap-host entrypoints and public inspect/diagnostics delivered: `application-service`/`ensure-application-service` accept bootstrap hosts; control/ACP/SDK protocol adapters accept `:bootstrap-host`; Emacs default bridge uses `protocol-install-bootstrap-host`/`protocol-clear-bootstrap-host`; services host composition injects an environment provider into control hosts; control `:inspect/*` query methods and diagnostics plus CLI `inspect`/`--dump-config` expose plugin tree, service providers, waiting reasons, effective config, and health with additive wire compatibility. Focused tests and the `ap5-bootstrap-host-entrypoints-and-inspect-boundaries` architecture guard were added. Production metrics are 39 packages, 217 edges, 5895 exports, 450 source files, 124782 lines; service contracts remain 55 active with 23 protected.
- [x] AP5-02 application service facade/adapter split delivered: concrete capability/provider wiring moved to `ailh-application` (`src/application/` providers/sessions/attachments/orchestration/recovery) with `application-error` translation; `ailh-services` keeps its 190-export host-facing API, service conditions, control-error translation, and host-service resolution while its package/system graph drops all nine direct concrete capability/provider edges. Architecture role/layer guards, service-contract consumer inventory, package metrics, docs, and focused services/architecture tests were updated. Production metrics are 39 packages, 217 edges, 5888 exports, 450 source files, 124452 lines; service contracts remain 55 active with 23 protected.
- [x] AP5-01 runtime host composition and service resolution delivered: `ailh-runtime` remains a host assembly coordinator; `load-headless-profile` translates runtime config into core plugin rows, adopts/activates/starts the plugin tree before runtime creation, and passes the kernel service registry to `make-runtime`, which resolves replaceable core components through plugin service contracts while `runtime-capability-registry` stays a compatibility mirror/fallback. Explicit trees, legacy direct callers, and compatibility plugin bridges remain supported. `t/plugins/runtime-host-composition-tests.lisp` (suite `:ailh-runtime-host-composition`) covers plugin start, service identity, config translation, explicit row precedence, explicit-empty fallback, bridge parity, and service validation. Production metrics are 38 packages, 216 edges, 5865 exports, 443 source files, 124253 lines (`ailh-boot` 138, `ailh-runtime` 177); service contracts remain 55 active with 23 protected.
- [x] AP4-06 workflow, orchestration, skills catalog, scheduler, and subagent manager core plugins delivered: `:core/skills` now also installs `:ailh-skills/catalog`; `:core/workflow` publishes `:workflow-registry` from safe `workflow.sexp` directories; `:core/orchestration-scheduler` and `:core/subagent-manager` publish scheduler and managed-subagent services; `:core/orchestration` publishes `:orchestration-runtime` and contributes missing orchestration product tools with owned-entry cleanup. Catalog has 44 descriptors and adds the opt-in `:core-orchestration` bundle (10 rows); service contracts total 55 (55 active, 0 reserved, 0 planned) with 23 protected contracts. Runtime prefers plugin catalog/workflow/subagent/orchestration services with fallback when the orchestration plugin is disabled; durable event schemas and M15/M23/M35 suites are unchanged. `t/plugins/orchestration-core-plugin-tests.lisp` (suite `:ailh-orchestration-plugins`) covers catalog/config validation, services, durable projections, runtime reuse/fallback, optional disable, tool lifecycle cleanup, and shutdown.
## 6. Decisions carried into later tasks

The following decisions are intentionally left to their owning migration tasks:

- **Runtime split** (`AP5-01`, resolved): `ailh-runtime` remains a host
  assembly coordinator; production profile boot activates core plugin services
  and runtime resolves them through contracts, with `runtime-capability-registry`
  retained only as a compatibility bridge/fallback.
- **Services split** (`AP5-02`): decide which `ailh-services` facades remain
  host libraries and which become application plugins.
- **Control placement** (`AP5-02`, `AP5-03`): split control service core,
  control-plane host, and external protocol adapters; protect control host
  access and auth boundaries.
- **Provider boundaries** (`AP3-02`, `AP4-02`): AP3-02 delivers DeepSeek and
  OpenAI-compatible built-in provider plugins; AP4-02 packages the five
  execution backend implementations as protected provider plugins. Keep
  protocol/interface libraries non-plugin; remaining runtime compatibility
  constructors are reviewed by the AP6-05 allowlist while production boot uses
  plugin services (AP5-01).
- **Agent codec registration** (`AP4-01`, `AP4-05`): keep codec libraries
  non-plugin while owning event descriptor registration by session/agent core
  plugins.
- **MCP/LSP integration** (`AP4-04`, `AP5-05`): AP4-04 delivers `:core/mcp`/`:core/lsp` with services, root-scoped contributions, failed-server isolation, close cleanup, and runtime manager reuse; AP5-05 migrates examples/docs and AP5-01 owns reload/runtime-ownership cutover.
- **Protected service policy** (`AP2-05`, `AP6-03`): security, execution,
  approval, policy, and session-persistence contracts require explicit trust
  and cannot be silently replaced by external plugins. AP2-05 adds the boot
  protected contract catalog, kernel provision enforcement, and profile
  `:trusted-plugins` authorization; AP6-03 completes the security review and
  threat model, bounds manifest parsing, and enforces protection on scope/direct
  service-registry paths.
- **Session/replay composition recording** (`AP6-01`, resolved): effective
  plugin composition is recorded in versioned session metadata and validated/
  migrated on replay, fork, export, and import; incompatible hosts fail clearly
  with `session-plugin-composition-incompatible` / `:composition-incompatible`.
