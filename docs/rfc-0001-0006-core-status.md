# RFC-0001–RFC-0006 Core Implementation Status

This document audits the current implementation status, code locations,
verification surfaces, and deferred items for RFC-0001 through RFC-0006. It is
an implementation audit, not a claim that every clause of every RFC is complete.

Last refreshed: AP6-06 architecture closeout (Harness `0.3.1`). The All-Plugin
migration AP0–AP6 is complete: product capabilities are composed as built-in
core plugins through the bootstrap host and service-driven plugin tree, while
the layered ASDF modules and protocol libraries remain the implementation
substrate. See the
[All-Plugin Architecture Roadmap](all-plugin-architecture-roadmap.md),
[Architecture](architecture.md), and
[Architecture decisions](architecture-decisions.md).

## Status vocabulary

- **Core implemented** — primary runtime path exists, is wired into composition,
  and has focused automated tests.
- **Partially implemented** — core path exists with documented surface or
  deployment gaps.
- **Explicitly deferred** — planned in a later RFC/milestone (M36–M40) and not
  part of the current runtime.
- **Removed internal-prototype adapter** — legacy inputs are intentionally not
  supported; the post-AP6 internal prototype removed all compatibility adapters
  (ADR-0184) and rejects legacy profile fields.

## Summary

| RFC | Specification status | Implementation status | Primary verification |
| --- | --- | --- | --- |
| [RFC-0001 Architecture](rfcs/RFC-0001-ailisp-harness-architecture.md) | Accepted — core implemented | Core implemented; All-Plugin composition AP0–AP6 delivered | `:ailh-kernel`, `:ailh-boot`, `:ailh-architecture`, `:ailh-all-plugin-compliance`, `:ailh-acceptance` |
| [RFC-0002 Gateway/provider](rfcs/RFC-0002-gateway-provider.md) | Draft — core implemented | Core implemented, partial surface | `:ailh-llm`, `:ailh-llm-provider`, `:ailh-llm-stream`, `:ailh-m31`, `:ailh-core-plugins` |
| [RFC-0003 Runtime/context](rfcs/RFC-0003-runtime-context.md) | Draft — core implemented | Core implemented, partial selection/persistence | `:ailh-agent`, `:ailh-agent-events`, `:ailh-context`, `:ailh-context-governance`, `:ailh-agent-plugins`, `:ailh-agent-scope-isolation` |
| [RFC-0004 Plugin lifecycle](rfcs/RFC-0004-plugin-lifecycle.md) | Draft — core implemented | Core runtime and All-Plugin composition complete; ecosystem partial | `:ailh-kernel`, `:ailh-loader`, `:ailh-introspection`, `:ailh-core-plugins`, `:ailh-storage-plugins`, `:ailh-plugin-replacement`, `:ailh-security-review`, `:ailh-all-plugin-compliance` |
| [RFC-0005 Orchestration](rfcs/RFC-0005-orchestration-coordination.md) | Draft — core implemented | Core and local collaboration implemented; distributed collaboration deferred | `:ailh-orchestration`, `:ailh-orchestration-m15`, `:ailh-orchestration-m23`, `:ailh-m35`, `:ailh-orchestration-plugins`, `:ailh-orchestration-conformance` |
| [RFC-0006 Execution/security](rfcs/RFC-0006-execution-isolation.md) | Draft — core implemented | Local core, capability lifecycle, and backend usage ledger implemented; advanced backends deferred | `:ailh-security`, `:ailh-tools`, `:ailh-tools-security`, `:ailh-tools-pipeline`, `:ailh-m32`, `:ailh-security-execution-plugins`, `:ailh-security-review` |

## RFC-0001 — Architecture and runtime

**Implementation status:** Core implemented; All-Plugin composition complete.

- Small capability-free kernel and plugin runtime: `src/kernel/` (`ailh-kernel`)
  plus platform primitives in `src/kernel/platform/` (`ailh-platform`), shared
  contracts in `src/foundation/` (`ailh-foundation`), and stable protocol
  libraries (`ailh-agent-protocol`, protocol/CLOS surfaces in capability
  modules).
- All-Plugin composition (AP0–AP6): capability-free bootstrap host
  (`src/boot/`, `ailh-boot`) creates kernel/context/catalog, composes layered
  profiles and plugin trees, validates protected services/trust/permissions,
  reports fail-fast diagnostics, and launches modes. The built-in core catalog
  contains 44 descriptors, 11 core bundles, 55 active service contracts (23
  protected), and 4 alternate file-storage provider plugins. Production profile
  boot activates the plugin tree before runtime assembly; runtime/control/CLI/
  protocol/Emacs paths resolve host services through the bootstrap host.
- Session/context/agent/tools/security/execution/orchestration/observability
  remain separated into their documented modules and are exposed as replaceable
  core plugins behind versioned service contracts, scopes/effects, health, and
  cleanup. Per-agent child contexts/scopes, presets, and disposal are
  implemented (`:ailh-agent-scope-isolation`).
- Interfaces: CLI/TUI/REPL, Emacs interface, stdio/socket control services, ACP
  and SDK JSON-RPC adapters; wire/session/profile compatibility surfaces remain
  documented in the
  [All-Plugin Compatibility Matrix](all-plugin-compatibility-matrix.md).

**Verification:** `:ailh-kernel`, `:ailh-boot`, `:ailh-architecture`,
`:ailh-compliance`, `:ailh-all-plugin-compliance`, `:ailh-acceptance`,
`:ailh-docs`, Emacs ERT, and full `./scripts/check.sh`.

**Deferred/limitations:** cross-session memory/knowledge (RFC-0007/M36), Lisp
DSL (RFC-0008/M37), evaluation/simulation/workbench (RFC-0011/0013/0014 and
M38), identity/authorization/governance (RFC-0017/0018 and M39), image
lifecycle/deployment/HA (RFC-0010/0012 and M40), and optional relational
persistence (RFC-0009; SQLite/PostgreSQL plan in
[Persistence backends](persistence-backends.md)). Legacy profile composition
inputs, profile plugin-directory discovery, `runtime-capability-registry`,
`runtime-capability-plugin`, deprecation diagnostics, and dead transitional
`make-core-*`/alias factories were removed for the internal prototype
(ADR-0184).

## RFC-0002 — Model gateway and provider protocol

**Implementation status:** Core implemented; partial surface.

- Provider-neutral model IR, streaming v2 events, content blocks,
  request/response validation, tool calls, cancellation, retry/timeout policy,
  ordered routing/fallback, model capability catalogs, middleware, token/cost
  accounting, and correlation-aware telemetry live in `src/llm/` (`ailh-llm`).
- Core plugin `:core/model-gateway` publishes `:model-gateway` and
  `:provider-registry`; provider plugins `:provider/deepseek` and
  `:provider/openai-compatible` live in `src/llm/providers/`
  (`ailh-llm-providers`) and resolve credentials from environment references
  only. Mission-critical failures fail closed with structured provider errors
  and redacted diagnostics.
- Concrete HTTP/SSE transport uses the shared transport/curl boundary; streaming
  is incremental, bounded, cancelable, and normalized across timeout/retry
  failures. Session fixtures record deterministic provider replays.

**Verification:** `:ailh-llm`, `:ailh-llm-provider`, `:ailh-llm-retry`,
`:ailh-llm-stream`, `:ailh-m31`, `:ailh-m25-ecosystem`, and
`:ailh-core-plugins` (catalog/config/provider-plugin contracts).

**Deferred/limitations:** per-request tool-choice control, Anthropic/Gemini
adapters, model aliases, a dedicated circuit breaker; DeepSeek native
audio/video generation is unsupported, and there are no incremental multimodal
stream deltas. DeepSeek Messages and OpenAI-compatible chat completions are the
implemented live adapters.

## RFC-0003 — Agent runtime and context management

**Implementation status:** Core implemented; selection/persistence partial.

- `ailh-agent` (`src/agent/`) implements the event-sourced agent,
  conversations/traces, hooks/controls, bounded model/tool loops, turn/step
  state machine, protocol delegation, and the `:core/agent-loop` plugin.
- `ailh-agent-lifecycle` (`src/agent/lifecycle/`) provides definitions,
  instances, runs, registry, middleware, scheduler, manager, pause/resume,
  checkpoints, recovery, `:core/agent-registry`, `:core/agent-manager`, and
  per-instance owned scopes/contexts with disposal.
- `ailh-context` and `ailh-context-bridge` provide prompt section registry,
  workspace instructions, token budgets, compaction/spill policies, artifact
  bridge, and context controller as core plugins; agent-specific governance
  stays in `ailh-context-bridge` over `ailh-agent-protocol`.
- Selection integrates Security Manager policy decisions and execution-budget
  feedback; durable tasks/checkpoints/recovery integrate with `ailh-session`
  and `ailh-persistence`. Core plugin composition covers model gateway, agent
  loop, registry, manager, and persistence services.

**Verification:** `:ailh-agent`, `:ailh-agent-events`, `:ailh-agent-protocol`,
`:ailh-context`, `:ailh-context-governance`, `:ailh-m34`,
`:ailh-agent-plugins`, `:ailh-agent-scope-isolation`, and
`:ailh-runtime-host-composition`.

**Deferred/limitations:** distributed agent selection/execution and PostgreSQL
persistence; early-version product scope remains session-centric.

## RFC-0004 — Plugin packaging and lifecycle

**Implementation status:** Core plugin runtime and built-in core plugin
composition implemented; ecosystem partial.

- Kernel plugin model: manifests, descriptor validation, compatibility/version
  checks, dependencies, config specs, lifecycle transitions, direct and
  transactional dynamic operations, observers/events, diagnostics,
  services/effects/scopes, and protected-service registration enforcement.
- Manifest parsing is bounded (1 MiB default file limit, nesting/depth/node/
  string/cycle bounds, no reader evaluation, strict allowlisted keys) and
  external plugin trust is explicit via profile `:trusted-plugins` and manifest
  permissions.
- All-Plugin composition: bootstrap host catalog/bundle/profile-tree
  composition, dependency/service-driven activation, replacement/disable
  rollback, built-in core/provider plugins with service contracts, local plugin
  store/doctor/reload, and session composition recording with replay/fork/
  export validation. All internal-prototype compatibility adapters (legacy
  profile fields, profile `plugin-directory` discovery, runtime capability
  registry/plugin, deprecation diagnostics) and dead transitional factories
  (`make-core-*`, `make-builtins-core-plugin`,
  `make-mcp-integration-core-plugin`, `make-lsp-integration-core-plugin`) were
  removed under ADR-0184; built-in catalog descriptors reference domain plugin
  factories.

**Verification:** `:ailh-kernel`, `:ailh-loader`, `:ailh-introspection`,
`:ailh-core-plugins`, `:ailh-storage-plugins`, `:ailh-security-execution-plugins`,
`:ailh-context-plugins`, `:ailh-tools-integration-plugins`,
`:ailh-agent-plugins`, `:ailh-orchestration-plugins`, `:ailh-plugin-replacement`,
`:ailh-plugin-contributions`, `:ailh-security-review`,
`:ailh-lifecycle-faults`, `:ailh-performance-caching`, and
`:ailh-all-plugin-compliance`.

**Deferred/limitations:** external plugin protocol/signing/marketplace, plugin
DSL (M37), persisted relational plugin registry, and hot module replacement in
the Lisp image. Compatibility adapters were removed for the internal prototype
(ADR-0184); a future public release must define its own profile migration policy
if needed.

## RFC-0005 — Multi-agent orchestration and coordination

**Implementation status:** Core and local collaboration strategies implemented;
distributed collaboration deferred.

- Durable task DAGs/planning/jobs, managed and forked subagents, handoffs,
  supervisors, durable records/projections, scheduling, hierarchical budgets,
  coordinator/cancellation, sequential and versioned DAG workflows with
  branching/parallel waves/retries/approvals/timers/signals/compensation, and
  durable crash recovery live in `ailh-orchestration`, `ailh-workflow`,
  `ailh-skills`, and `ailh-product-adapter`.
- Collaboration layer includes static/dynamic/hierarchical/peer agent groups,
  unified coordination strategies (sequential/parallel/hierarchical/
  supervisor-worker/debate-review/blackboard/dynamic), result aggregation and
  conflict resolution, versioned shared blackboards, and durable projection/
  restore with interruption detection. Security Manager policy evaluation and
  execution usage-ledger budgets inform local selection.
- Core plugins publish `:core/skills`, `:core/workflow`,
  `:core/orchestration-scheduler`, `:core/subagent-manager`, and
  `:core/orchestration`; runtime falls back cleanly when optional bundles are
  disabled.

**Verification:** `:ailh-orchestration`, `:ailh-orchestration-m15`,
`:ailh-orchestration-m23`, `:ailh-m35`, `:ailh-orchestration-plugins`,
`:ailh-orchestration-conformance`, and `:ailh-runtime-host-composition`.

**Deferred/limitations:** distributed/multi-process scheduling and shared
blackboards; shared/remote execution ledgers; in-process/portable snapshot
accounting rather than distributed accounting; background job/plan/goal state
has advisory or backend-backed limits.

## RFC-0006 — Execution backend and security isolation

**Implementation status:** Local core, capability lifecycle, and backend usage
ledger implemented; advanced backends deferred.

- Security manager, principals, policies, decisions, approvals, capability
  issue/validate/delegate/revoke/expire lifecycle, unified authorization
  pipeline, and audit records live in `ailh-security`; protected contracts
  cover security, execution, approval, policy, and session persistence and are
  enforced across direct/scope service registration and plugin-tree trust.
- Execution profiles/requests/results/service protocol, capability-token
  validation, usage ledger with per-backend budgets, function/local-process
  backends, terminal/browser/computer/worktree facades, sandbox backends
  (Seatbelt/Linux bwrap/Landlock/Windows unavailable stub), filesystem/process/
  network/secret boundaries, and guarded tool pipeline live across
  `ailh-execution-core`, `ailh-execution-adapters`, `ailh-tools`,
  `ailh-builtins`, and `ailh-integrations`. Core/provider plugins publish
  `:core/security-manager`, `:core/execution-usage-ledger`,
  `:core/execution-service`, `:core/execution`, `:core/tool-registry`,
  `:core/tool-executor`, `:core/builtin-tools`, `:core/mcp`, and `:core/lsp`;
  execution backend provider plugins are protected and fail closed when
  disabled.
- Web/MCP/LSP untrusted input is bounded and validated; MCP/LSP subprocesses
  are supervised with cleanup; secrets are redacted in dumps/inspects while
  runtime execution receives real values.

**Verification:** `:ailh-security`, `:ailh-m32`, `:ailh-m32-isolation`,
`:ailh-m25-advanced`, `:ailh-tools`, `:ailh-tools-security`,
`:ailh-tools-pipeline`, `:ailh-execution-adapters-m25`,
`:ailh-security-execution-plugins`, `:ailh-security-review`, and
`:ailh-all-plugin-compliance`.

**Deferred/limitations:** cryptographically signed/remote capabilities,
container/remote-worker/GPU backends, remote execution protocol/mTLS, image
supply-chain/signature management, OS-enforced per-backend budgets, and
best-effort network isolation for arbitrary child processes. Windows
restricted-token sandbox remains an unavailable stub.

## Rendering, MCP/LSP, CLI, and Emacs boundaries (supporting RFC-0001/0004)

- `ailh-session` provides durable memory/file session backends, projections,
  search, replay, fork/export/import, legacy snapshot migration, and
  schema-versioned plugin composition metadata; `:core/session`,
  `:core/persistence`, and file/memory provider plugins expose replaceable
  services.
- `ailh-content` provides content/attachment stores, spill policy, bounded
  multimodal attachment ingestion, and content/attachment core/provider
  plugins; `ailh-observability` provides span/metric/log bridge, OTLP/HTTP JSON
  exporter, provenance/cost hooks, and evaluation/quality seams.
- `ailh-control` provides host/plane/client/transports/inspect/human commands;
  `ailh-protocols` provides ACP/SDK/control protocol adapters; `ailh-services`
  is the host-facing application facade over `ailh-application` adapters,
  `ailh-control`, `ailh-runtime`, and `ailh-boot`; `ailh-cli` depends only on
  `ailh-services` and `ailh-protocols`; Emacs uses the public protocol client.
- MCP stdio/HTTP and LSP stdio clients/managers/guarded tools are implemented
  with timeouts, stream bounds, cancellation, failure isolation, and cleanup;
  OAuth is configured-token/environment only and LSP push diagnostics/workspace
  file operations are not implemented.

## Verification baseline and cleanup policy

- `./scripts/check.sh` runs clean forced compilation with zero warnings, full
  FiveAM suites (including architecture, compliance, security review,
  fault-injection, performance caching, and AP6-05 consolidated compliance),
  Emacs ERT, CLI smoke, documentation consistency, All-Plugin boundary guards,
  deterministic benchmark/stability, coverage, and reproducible release checks.
- No unresolved TODO/FIXME markers remain in production source, scripts, or
  test code; `:TODO_WRITE` is a model-facing planning tool identifier, not a
  tracking marker.
- Compatibility adapters (legacy profile fields, profile plugin-directory
  discovery, `runtime-capability-registry`/`runtime-capability-plugin`, and
  deprecation diagnostics) were removed for the internal prototype under
  ADR-0184. Profiles reject legacy composition keys; architecture tests assert
  removed adapter files, exports, docs, and example fields stay absent.
- `docs/all-plugin-system-inventory.md`, `docs/architecture-baseline.md`,
  `docs/package-dependencies.md`, and `docs/release-notes.md` record the
  current package/export/source/contract metrics and known limitations.
