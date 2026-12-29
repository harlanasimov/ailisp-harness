# All-Plugin System and Contract Inventory

This document is the current system, package, and contract inventory for the
All-Plugin architecture. It complements [Architecture](architecture.md) and
[Service Contract Inventory](service-contract-inventory.md) /
generated [`service-contracts.sexp`](service-contracts.sexp).

Related documents:

- [Architecture](architecture.md)
- [Service Contract Inventory](service-contract-inventory.md)
- [All-Plugin Compatibility Matrix](all-plugin-compatibility-matrix.md)
- [Package Dependency Graph](package-dependencies.md)
- [Developer Guide](developer-guide.md)
- [Security Review](security-review.md)

## 1. System and package inventory

Production packages are grouped by runtime role. Every package declares one
`package.lisp` boundary and belongs to an ASDF system in a top-level
`ailh-*.asd` file.

| Role | System/package | Source and system | Responsibility |
| --- | --- | --- | --- |
| L0 Platform and kernel | `ailh-kernel` | `src/kernel/`, `ailh-kernel.asd` | Capability-free kernel: context, service/event registries, plugin lifecycle, scopes, isolation boundaries, effects, protections, introspection |
| L0 Platform and kernel | `ailh-platform` | `src/kernel/platform/`, `ailh-platform.asd` | Injectable OS/runtime adapter and XDG/legacy user-directory resolution |
| L1 Shared contracts | `ailh-config` | `src/foundation/config/`, `ailh-foundation.asd` | Schema, safe S-expression reader, layered configuration, validation, and error attribution |
| L1 Shared contracts | `ailh-definition-registry` | `src/foundation/definition-registry/`, `ailh-foundation.asd` | Versioned definition descriptors and registry contracts |
| L1 Shared contracts | `ailh-event-catalog` | `src/foundation/event-catalog/`, `ailh-foundation.asd` | Typed event definitions, envelope encoding/decoding, and handler registration |
| L1 Shared contracts | `ailh-ir` | `src/foundation/ir/`, `ailh-foundation.asd` | Shared intermediate representation contracts |
| L1 Shared contracts | `ailh-json` | `src/foundation/json/`, `ailh-foundation.asd` | Shared JSON encoding/decoding primitives |
| L1 Shared contracts | `ailh-telemetry` | `src/foundation/telemetry/`, `ailh-foundation.asd` | Telemetry context, records, metrics, logs, and collector protocols |
| L1 Shared contracts | `ailh-transport` | `src/foundation/transport/`, `ailh-foundation.asd` | Bounded HTTP/SSE/transport, redaction, and external-I/O primitives |
| L2 Capability domain | `ailh-llm` | `src/llm/`, `ailh-llm.asd` | Provider-neutral Model Gateway, message IR, streaming, routing, middleware, token/cost accounting; `:core/model-gateway` |
| L2 Capability domain | `ailh-llm-providers` | `src/llm/providers/`, `ailh-llm-providers.asd` | Credential provider core plugin and concrete DeepSeek/OpenAI-compatible/Anthropic/Gemini provider plugins (`:core/credential-provider`, `:provider/deepseek`, `:provider/openai-compatible`, `:provider/anthropic`, `:provider/gemini`) |
| L2 Capability domain | `ailh-security` | `src/security/`, `ailh-security.asd` | Security principal/request, policies, capability lifecycle, approval/governance hooks, decision trace data, append-only hash-chained security audit log over persistence protocols, and redacted persistence codecs; `:core/security-manager` |
| L2 Capability domain | `ailh-identity` | `src/identity/`, `ailh-identity.asd` | RFC-0023 identity/trust substrate (**Refactored** for the 0.6.0 scope): identity/principal registry, agent/run/workload identity, credential-reference-only authentication providers, trusted tenant contexts/scopes, delegation chains with capability narrowing and ancestor revocation, trust evidence/policy, federation/mapping adapters, validated security inputs/policy callback composition, revocation epoch/cache-key/trace helpers, kill-switch cascades, tenant-scoped durable identity/credential/tenant/delegation/trust record store and persistence codecs, and `:core/identity` config schema (`:service-name`, `:restore-p`); `:core/identity` providing `:identity-service`, `:tenant-service`, `:delegation-service`, `:trust-service`, `:federation-service` |
| L2 Capability domain | `ailh-execution-core` | `src/execution/core/`, `ailh-execution-core.asd` | Execution service/backend protocols, request/result models, quotas, and security boundary contracts |
| L2 Capability domain | `ailh-execution-adapters` | `src/execution/adapters/`, `ailh-execution-adapters.asd` | Advanced execution facade, local/terminal/browser/computer/worktree backend provider plugins, optional browser/computer-use adapter provider plugins; `:core/execution` |
| L2 Capability domain | `ailh-tools` | `src/tools/`, `ailh-tools.asd` | Tool validation, scope-aware registry, permissions/approval hooks, guarded execution pipeline, sandbox policy, optional interaction provider plugins; `:core/tool-registry`, `:core/tool-executor` |
| L2 Capability domain | `ailh-builtins` | `src/builtins/`, `ailh-builtins.asd` | Built-in filesystem/search/shell/web tools and web configuration; `:core/builtin-tools` |
| L2 Capability domain | `ailh-persistence` | `src/persistence/`, `ailh-persistence.asd` | Persistence protocols, codecs, snapshots, transactional outbox/inbox dispatcher, leases, idempotency, reconciliation markers, and backend contracts; `:core/persistence` |
| L2 Capability domain | `ailh-persistence-sql` | `src/persistence-sql/`, `ailh-persistence-sql.asd` | Shared SQL persistence substrate: backend driver protocol, schema migrations, and SQL stores over persistence protocols; no database driver imports |
| L2 Capability domain | `ailh-persistence-postgres` | `src/persistence-postgres/`, `ailh-persistence-postgres.asd` | PostgreSQL relational provider plugin over native libpq (`:provider/persistence-postgres`) |
| L2 Capability domain | `ailh-persistence-sqlite` | `src/persistence-sqlite/`, `ailh-persistence-sqlite.asd` | Optional SQLite relational provider adapter over native libsqlite3 (`:provider/persistence-sqlite`) |
| L2 Capability domain | `ailh-recovery` | `src/recovery/`, `ailh-recovery.asd` | Execution recovery semantics over RFC-0015 storage: checkpoint selection/restore, recovery scans/decisions, reconciliation decisions (RFC-0028 baseline) |
| L2 Capability domain | `ailh-session` | `src/session/`, `ailh-session.asd` | RFC-0010 Session aggregate lifecycle/relationships, model/log/projection/replay/fork/export, composition metadata, durable/memory backends; `:core/session` |
| L2 Capability domain | `ailh-workspace` | `src/workspace/`, `ailh-workspace.asd` | RFC-0010 Workspace identity, lifecycle, ownership/tenant metadata, resource references, retention, access policy, and persistence codecs; `:core/workspace` |
| L2 Capability domain | `ailh-task` | `src/task/`, `ailh-task.asd` | RFC-0010 Task identity, dependency DAG, lifecycle, completion criteria, Run/Artifact references, and persistence codecs; `:core/task` |
| L2 Capability domain | `ailh-memory` | `src/memory/`, `ailh-memory.asd` | RFC-0013 memory model/scope/provenance/ACL/lifecycle, guarded writes, hybrid retrieval, token-bounded untrusted context projection, knowledge graph, consolidation, DSL, durable snapshot/vector protocols, event/definition/persistence registration; opt-in `:core/memory` in `:core-memory` bundle providing `:memory-service`; tests `t/memory/rfc0013-tests.lisp`, `t/memory/memory-core-plugin-tests.lisp` |
| L2 Capability domain | `ailh-content` | `src/content/`, `ailh-content.asd` | Content/artifact identity/lifecycle/version/provenance/retention, stores, spill policy, attachment contracts, and artifact persistence codecs; `:artifact-service`, `:core/content-store`, `:core/attachment-store` |
| L2 Capability domain | `ailh-agent-protocol` | `src/agent/protocol/`, `ailh-agent-protocol.asd` | Stable Run/Agent Loop/Context Controller/Agent Definition protocol contracts, conditions, and delegation interfaces |
| L2 Capability domain | `ailh-agent-runtime` | `src/agent/`, `ailh-agent-runtime.asd` | Conversation/trace events, hooks/controls, bounded model/tool loop, RFC-0009 immutable Agent Definition registry/DSL, RFC-0007 canonical Run Manager, Run lifecycle/limits events, and handoff orchestration; `:core/agent-registry`, `:core/agent-loop`, `:core/run-manager` |
| L2 Capability domain | `ailh-agent-codec` | `src/agent/codec/`, `ailh-agent-codec.asd` | Agent event/session codec contracts |
| L2 Capability domain | `ailh-context` | `src/agent/context/`, `ailh-context.asd` | Prompt sections, scope-aware registry, workspace instructions, token budgets, compaction/spill policy, artifact event bridging |
| L2 Capability domain | `ailh-context-bridge` | `src/agent/context-bridge/`, `ailh-context-bridge.asd` | Session-log/event specializations and context governor controller; `:core/context` |
| L2 Capability domain | `ailh-orchestration` | `src/orchestration/`, `ailh-orchestration.asd` | Task DAG/planning/jobs, coordination strategies, managed/fork subagents, orchestration records; `:core/orchestration-scheduler`, `:core/subagent-manager` |
| L2 Capability domain | `ailh-orchestration-runtime-protocol` | `src/orchestration-runtime-protocol/`, `ailh-orchestration-runtime-protocol.asd` | Stable `:orchestration-runtime` service protocol and generic-function interface |
| L2 Capability domain | `ailh-orchestration-runtime` | `src/orchestration-runtime/`, `ailh-orchestration-runtime.asd` | Core orchestration runtime implementation, product tools, and `:core/orchestration` plugin |
| L2 Capability domain | `ailh-workflow` | `src/workflow/`, `ailh-workflow.asd` | RFC-0021 workflow definitions/state machines, planning/validation/revisions, durable service/activity Effect dispatch, approvals/timers/signals, leases/checkpoints/recovery, retries/budgets/compensation, Task adaptation, DSL and safe output parsers; `:core/workflow` provides `:workflow-registry` and `:workflow-service` |
| L2 Capability domain | `ailh-skills` | `src/skills/`, `ailh-skills.asd` | Skill definitions/registries, deterministic selection, `skill.sexp` loading, layered catalogs, lazy loader binding; `:core/skills` |
| L2 Capability domain | `ailh-integrations` | `src/integrations/`, `ailh-integrations.asd` | MCP/LSP protocol-backed integrations, server isolation/health, scoped tools/instructions; `:core/mcp`, `:core/lsp` |
| L2 Capability domain | `ailh-observability` | `src/observability/`, `ailh-observability.asd` | Event/span/metric bridge, OTLP exporters, provenance/cost hooks, future evaluation/quality seams; `:core/observability` |
| L2 Capability domain | `ailh-example` | `src/example/`, `ailh-example.asd` | Minimal built-in core plugin module template example (item model/validation, adapter protocol/runtime, `:core/example` providing `:example/service`, opt-in `:core-example` bundle) |
| L3 Host and application | `ailh-dsl` | `src/dsl/`, `ailh-dsl.asd` | RFC-0014 Lisp-native declarative DSL: macro expansion/validation, unified versioned definition registry facade, dependency resolution, atomic activation/rollback/audit, immutable definition snapshots, owning-domain adapters (agent/tool/workflow/policy/memory/execution/profile/model/team/runtime), and REPL introspection; authoring layer only; tests `t/dsl/rfc0014-tests.lisp` (`:ailh-dsl`) |
| L3 Host and application | `ailh-boot` | `src/boot/`, `ailh-boot.asd` | Capability-free bootstrap host, built-in core catalog, RFC-0005 Composition Manager, plugin-tree activation, protected services, diagnostics, mode launch |
| L3 Host and application | `ailh-management` | `src/management/`, `ailh-management.asd` | Narrow plugin-store management descriptors and conditions |
| L3 Host and application | `ailh-application` | `src/application/`, `ailh-application.asd` | Host-facing application services over profiles, sessions, diagnostics, management, orchestration, and recovery |
| L3 Host and application | `ailh-services` | `src/services/`, `ailh-services.asd` | Canonical profile loading, runtime assembly/config, host composition and health facades, attachments, and application service facades |
| L3 Host and application | `ailh-protocols` | `src/protocols/`, `ailh-protocols.asd` | Control wire/JSON-RPC 2.0 codecs, SDK/ACP stdio servers, and control adapters over public application services |
| L3 Host and application | `ailh-control` | `src/control/`, `ailh-control.asd` | Control host/plane/client/transport/inspect/human-command operations and event handling |
| L4 Experience | `ailh-cli` | `src/cli/`, `ailh-cli.asd` | Headless CLI with Clingon command tree and option parsing, TUI/REPL, command routing, reports, and mode entrypoints through the bootstrap host |
| Reference/extension | `ailh-plugin-hello` | `examples/plugins/hello/`, `ailh-plugin-hello.asd` | Reference external plugin (`:hello`) demonstrating `plugin.sexp`, lifecycle, service/context contribution, events, health, and cleanup |

## 2. Plugin composition inventory

The bootstrap host (`ailh-boot`) owns the built-in core plugin catalog and
composes the active plugin tree from layered profiles. Profiles select
canonical `:configuration`, `:bundles`, `:plugins`, and optional `:governance`
sections; built-in core plugin IDs use the `:core/*` namespace and provider
plugins use `:provider/*`. `ailh-runtime` is deleted; runtime and profile
facades live in `ailh-services`.

Plugin descriptors in `plugin.sexp` (manifest version 2) declare identity,
ASDF system, factory, version, Kernel compatibility, structured
required/optional dependencies, lifecycle entry points, provided/consumed
services and published/subscribed events, configuration requirements,
capabilities, permissions, and metadata. Activation resolves plugin
dependencies and service contracts through the kernel Plugin Manager, starts
plugins in deterministic dependency order, and fails closed when a required
service or protected provider is unavailable.

Host modes (`:headless`, `:tui`, `:serve`, `:control`, `:acp`, `:sdk`) resolve
their required services from the composed plugin tree through the bootstrap
host. Control, ACP, Emacs, and CLI entrypoints use bootstrapped services rather
than constructing capability internals.

## 3. Service contract inventory

The canonical service contract data lives in the source catalog
`src/boot/service-contract-catalog*.lisp`; the generated artifact is
[`service-contracts.sexp`](service-contracts.sexp), documented by
[Service Contract Inventory](service-contract-inventory.md). It records service IDs,
contract versions, owner/interface systems, provider plugins, permissions,
protected metadata, dependencies, events, and consumers.

Protected service contracts cover security authorization/policy/approval/
capability/audit, execution service and backends, persistence/session
backends, and related host-controlled boundaries. Built-in providers are
trusted by construction; external providers must declare the required manifest
permission and compatible contract version and be listed in explicit profile
`:governance (:trusted-plugins ...)`.

Service contract consumers depend only on interface systems and must not depend
on concrete implementation systems. `./scripts/check-all-plugin-boundaries.sh`
validates the inventory, dependency acyclicity, consumer/interface edges, and
protected metadata.

## 4. Verification

- `./scripts/check-all-plugin-boundaries.sh` — package/manifest boundaries,
  host allowlist, and service contract inventory checks.
- `./scripts/check-package-dependencies.sh` — package graph and cycle check.
- `t/architecture/all-plugin-compliance-tests.lisp` — dependency guards,
  constructor allowlists, core plugin contract coverage, boot matrix.
- `t/architecture/service-contract-tests.lisp` — contract inventory parity
  with built-in descriptors, protected contracts, and host modes.
- `t/architecture/contract-matrix-tests.lisp` — generated service/event
  diagnostics, key-event payload schema and dispatch mode invariants.
- `t/session/persistence-conformance-tests.lisp`,
  `t/session/persistence-relational-provider-tests.lisp`,
  `t/session/persistence-domain-wiring-tests.lisp` — RFC-0015 provider
  protocol, migration/concurrency/recovery-boundary, domain codec/snapshot,
  and durable outbox delivery contracts.
- `t/dsl/rfc0014-tests.lisp` — RFC-0014 declarative definition macros,
  expansion/validation/introspection, unified registry versioning and
  namespace isolation, dependency constraints/cycles/graph, atomic
  activation/switch/rollback/audit, immutable snapshots, policy/Security
  Manager integration, and DSL security boundaries.
- `t/identity/identity-tests.lisp`,
  `t/identity/identity-security-persistence-tests.lisp`,
  `t/identity/identity-b3-security-tests.lisp`, and
  `t/identity/identity-acceptance-tests.lisp` — RFC-0023 identity/principal
  registry, agent/run/workload identity, credential-reference authentication
  providers, trusted tenant context/isolation/ownership/filtering, delegation
  chain/narrowing/ancestor revocation, trust evidence/policy/evaluation,
  federation/mapping adapters, security-principal/validated-input/policy
  callback integration without a second authorization path, structured
  Allow/Deny/Approval/Indeterminate and RBAC/ABAC/ReBAC policy composition,
  durable identity record store/codecs, file persistence round-trips, service
  restore, fail-closed tenant isolation, revocation cache-key/kill-switch
  cascades, cross-agent delegation/handoff authorization, trace data, plugin
  config schema, service/event contract descriptors, and append-only security
  audit integration; `t/security/audit-log-tests.lisp` covers hash-chain
  append-only verification, redaction, file reopen, and tamper/sequence
  detection.
- `t/architecture/package-graph-tests.lisp` — database-driver confinement guard.
- `./scripts/contract-matrix.sh --check` — generated contract/event matrix,
  service inventory, export-map counters, and package dependency baseline.
- `./scripts/check.sh` — full quality gate.
