# Architecture

Current architecture reference for AILisp Harness (Common Lisp/SBCL). This
document describes the All-Plugin runtime model, package ownership, dependency
boundaries, service contracts, and subsystem responsibilities. Design
proposals and protocol specifications live in the [RFC index](rfcs/README.md)
and [RFC glossary](rfcs/glossary.md); usage and profile syntax live in the
[User guide](user-guide.md) and [Configuration](configuration.md). This
architecture reference is synchronized with release `0.7.0` (post-0.6.0
RFC-0011/RFC-0012/RFC-0013/RFC-0014/RFC-0021/RFC-0022 refactor convergence).

Related references:

- [Developer guide](developer-guide.md)
- [Core plugin template](core-plugin-template.md)
- [Service contract inventory](service-contract-inventory.md) and
  [service-contracts.sexp](service-contracts.sexp)
- [Future RFC module map](future-module-map.md)
- [Package dependencies](package-dependencies.md)
- [All-Plugin compatibility matrix](all-plugin-compatibility-matrix.md)
- [Orchestration export map](orchestration-export-map.md)
- [Generated contract and event matrix](contract-matrix.md)

## 1. Design principles

AILisp Harness is a Lisp-native AI Agent Harness written in Common Lisp for
SBCL. Its architecture follows these principles:

- a small, capability-free kernel and bootstrap host;
- plugins as the primary unit of runtime composition and extension;
- generic functions and CLOS as stable extension points;
- explicit dependency injection through runtime contexts;
- no global mutable runtime state in core modules;
- explicit separation between agent logic, model providers, tool definitions,
  tool execution, session state, plugins, and user interfaces;
- declarative layered profiles and bounded, fail-closed configuration;
- observable, cancellable, and recoverable execution boundaries;
- Common Lisp as the implementation and configuration language, not a thin
  wrapper over an external runtime.

## 2. All-Plugin runtime architecture

Except for the minimal bootstrap host, kernel/platform/foundation code, and
protocol/service-definition libraries, every replaceable product capability is
provided by a plugin in a service-driven plugin tree:

| Role | Components | Runtime role |
| --- | --- | --- |
| Bootstrap host | `ailh-boot` | Non-plugin host that orchestrates the host-owned Runtime instance lifecycle (start/drain/stop/shutdown), creates the kernel/context/plugin catalog, resolves layered profiles/bundles/patches into an effective plugin tree, boots and shuts down the tree, and launches UI/protocol modes |
| Kernel and platform | `ailh-kernel`, `ailh-platform`, `ailh-foundation`/`ailh-config` | Non-plugin primitives for kernel start/stop, context, services, events, effects, scopes, plugin lifecycle mechanisms, introspection, safe configuration, transport, and platform adaptation; no Runtime instance, lease, scheduler, or worker-registry orchestration |
| Protocol/service-definition libraries | `ailh-agent-protocol`, protocol modules, `ailh-definition-registry`, `ailh-event-catalog`, `ailh-ir` | Non-plugin versioned interfaces, generic functions, event names, value objects, conditions, and shared contracts |
| Built-in core plugins | `:core/*` plugin rows in capability modules | Replaceable product capabilities published and consumed through kernel service contracts |
| Extension plugins | `:provider/*`, MCP/LSP integrations, external `plugin.sexp` descriptors | Alternate providers and optional capabilities using the same kernel plugin lifecycle |
| Host-launched modes | Headless CLI, TUI, control, ACP, SDK, Emacs, Web/HTTP modes | Consumers resolving host/application services and protocol adapters |

Key runtime rules:

1. Production runtime composition uses canonical RFC-0005 profiles with
   `:version`, `:configuration`, `:bundles`, and `:plugins` sections. Plugin
   rows merge by `:id` and carry `:plugin`, `:config`, `:disabled`, `:replace`,
   and optional `:service-binding` fields.
2. Built-in core plugin catalogs provide descriptors and core bundles; active
   rows are authoritative and only referenced external descriptors are loaded
   from the per-user plugin store.
3. Plugin activation follows kernel service dependencies. Missing required
   services fail closed, and protected services (security, execution, approval,
   policy, session persistence, and execution/storage backends) require
   declared permissions plus explicit profile `:governance (:trusted-plugins ...)`
   authorization for external providers.
4. Consumers depend on versioned service contracts and scoped kernel lookups,
   never on concrete core plugin classes. `runtime` and application services
   resolve the composed services rather than constructing replaceable
   capabilities directly.
5. Each plugin instance owns scoped resources and effects; stopping or
   replacing a plugin releases its contributions in reverse order and is
   idempotent.
6. Durable session metadata records effective plugin composition (plugin IDs,
   versions, service providers, and contract versions); replay, fork, export,
   and import validate that composition.
7. Kernel code and definitions are immutable in a running Image. Extension uses
   plugins, services, events, Effect handlers, Profiles, and Definitions;
   Kernel evolution requires an offline versioned build and Image/process switch
   with compatibility validation (RFC-0025/RFC-0026, ADR D46).
8. Single ownership boundaries are enforced: RFC-0004 owns the sole Service
   Registry/Event System; RFC-0005 owns Profiles/Bundles/Composition/Plan/Lock
   and activation; RFC-0029 only provides plugin-layer capability catalog,
   query, and resolution over RFC-0004/RFC-0008 metadata; RFC-0015 owns the
   persistence substrate; RFC-0028 owns execution checkpoint/undo/recovery
   semantics; RFC-0025 owns Lisp Image/Live Programming/Introspection; RFC-0016
   only defines development-environment/REPL workflows; RFC-0003 owns plugin lifecycle
   semantics; RFC-0008 owns plugin packaging, manifest v2, and Plugin Manager
   implementation; RFC-0023 owns identity, authorization, auth-capability,
   trust, tenant, and the Security Manager coordination entry point, while
   RFC-0012 consumes those decisions for execution isolation and RFC-0024 owns
   governance; RFC-0007 owns Run/Step lifecycle and Run Manager, RFC-0009 owns
   immutable Agent Definitions/Registry and Context, and RFC-0010 owns
   Session/Workspace/Task/Artifact with no mutable Agent Instance/Agent State
   or persistent Turn entity (ADR D47, ADR D51, ADR D52).
9. Runtime instance lifecycle is host orchestration, not a Kernel component:
   the bootstrap/application host (`ailh-boot`/`ailh-services`, future
   `ailh-operations`) orchestrates one Runtime instance around one Kernel
   instance and one active plugin tree inside a Lisp Image. Kernel owns only
   single-Kernel start/stop and Context/Scope/Fiber/Effect/Service/Event/Plugin
   mechanisms. Runtime lease/fencing records belong to `ailh-persistence`;
   lease coordination, worker registry, and scheduler recovery belong to future
   `ailh-operations` plugin services, never Kernel primitives (ADR D48).
10. Stable baseline and Kernel change gate: RFC-0002, RFC-0003, RFC-0004,
   RFC-0005, and RFC-0008 form the frozen Kernel/Plugin/Service/Event/Composition
   baseline. Implementation after the freeze proceeds in dependency order:
   RFC-0007 Run execution substrate, then RFC-0009 Agent Runtime/Context, then
   RFC-0010 Session/Workspace/Task/Artifact domain layer. All remaining RFCs
   integrate through plugin/service/Effect contracts; a new Kernel mechanism
   requires an explicit ADR, at least two independent upper-layer consumers, and
   a versioned compatibility/migration plan (ADR D51).

### Configuration and profile composition

Layered configuration is resolved by the shared `ailh-config` schema/layer
engine and the bootstrap host:

1. schema defaults and shipped composition;
2. `:extends` parent profile chain;
3. current profile;
4. profile-local `:patches`;
5. explicit CLI `--patch` overlays.

The R4 Composition Manager resolves Profile/Bundle composition with the fixed
RFC-0005 precedence `Plugin Defaults -> Bundle Configuration -> Profile
Configuration -> Environment Configuration -> Explicit Runtime Overrides`;
each tier is an ordered `composition-configuration-layer` with a fingerprint in
the lock manifest. `ailh-services` resolves canonical profile files and
composes runtime plugin trees through the Composition Manager; effective
configuration and plugin-tree assembly share the same composition result.

Profile composition fields are `:version`, `:configuration`, `:bundles`, and
`:plugins`, with optional `:extends` and `:governance` sections. Runtime
selection and safety keys such as
`:provider-id`, `:model`, workspace paths, sandbox/approval policy,
`:max-turns`, and timeout limits remain profile settings; capability settings
live in plugin-row `:config`. Flat runtime/profile keys and legacy aliases are
rejected; resolution records composition state history from `(:declared
:resolved)` through `(:validated :prepared :activated :deactivated)` with the
plan history tracking `(:resolved :validated :prepared :activated
:deactivated)` in lockstep. Secrets are references (environment variables or
secret providers), never literal profile values. Diagnostic/dump surfaces
redact schema-marked secrets and literal header/environment values while
runtime accessors retain real values.

## 3. Module ownership and dependency boundaries

Packages are the code-loading and implementation substrate. Active runtime capabilities are selected through plugin rows and service
contracts, not direct package wiring.

| Layer | Package | Source and system | Responsibility |
| --- | --- | --- | --- |
| L0 Platform and kernel | `ailh-kernel` | `src/kernel/`, `ailh-kernel.asd` | Capability-free kernel: context, service/event registries, plugin lifecycle, scopes, effects, protections, introspection |
| L0 Platform and kernel | `ailh-platform` | `src/kernel/platform/`, `ailh-platform.asd` | Injectable OS/runtime adapter and default/XDG user-directory resolution |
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
| L2 Capability domain | `ailh-identity` | `src/identity/`, `ailh-identity.asd` | RFC-0023 identity/principal registry, agent/workload identity, credential-reference-only authentication providers, trusted tenant contexts/scopes, delegation chains with capability narrowing/ancestor revocation, trust records/policies, federation/mapping adapters, validated security inputs, identity-security policy callback composition, revocation epoch/cache-key/trace helpers, kill-switch capability/delegation cascade, durable identity/credential/tenant/delegation/trust record store and persistence codecs; `:core/identity` providing `:identity-service`, `:tenant-service`, `:delegation-service`, `:trust-service`, `:federation-service` |
| L2 Capability domain | `ailh-execution-core` | `src/execution/core/`, `ailh-execution-core.asd` | Execution Service and separate backend registry, request/result/session/state-machine models, execution profiles/quotas, isolation-session provider contract, `:execution/submit` Effect, and execution/isolation event descriptors |
| L2 Capability domain | `ailh-execution-adapters` | `src/execution/adapters/`, `ailh-execution-adapters.asd` | Advanced execution facade, local/terminal/browser/computer/worktree backend provider plugins over execution-context/isolation-session boundaries, optional browser/computer-use adapter provider plugins; `:core/execution`; no `ailh-tools` dependency and no authorization evaluation |
| L2 Capability domain | `ailh-tools` | `src/tools/`, `ailh-tools.asd` | Tool validation, scope-aware registry, permissions/approval hooks, guarded execution pipeline, sandbox policy, optional interaction provider plugins; `:core/tool-registry`, `:core/tool-executor` |
| L2 Capability domain | `ailh-builtins` | `src/builtins/`, `ailh-builtins.asd` | Built-in filesystem/search/shell/web tools and web configuration; `:core/builtin-tools` |
| L2 Capability domain | `ailh-persistence` | `src/persistence/`, `ailh-persistence.asd` | Persistence protocols, codecs, migrations, snapshots, durable outbox dispatcher, and backend contracts; `:core/persistence` |
| L2 Capability domain | `ailh-persistence-sql` | `src/persistence-sql/`, `ailh-persistence-sql.asd` | Shared SQL persistence substrate: backend driver protocol, schema bootstrap/migration, and SQL-backed stores over `ailh-persistence` protocols; no database driver imports |
| L2 Capability domain | `ailh-persistence-postgres` | `src/persistence-postgres/`, `ailh-persistence-postgres.asd` | PostgreSQL persistence provider plugin over native libpq (initial relational provider); `:provider/persistence-postgres` |
| L2 Capability domain | `ailh-persistence-sqlite` | `src/persistence-sqlite/`, `ailh-persistence-sqlite.asd` | Optional SQLite persistence provider plugin over native libsqlite3; `:provider/persistence-sqlite` |
| L2 Capability domain | `ailh-session` | `src/session/`, `ailh-session.asd` | RFC-0010 Session aggregate lifecycle/relationships, model/log/projection/replay/fork/export, composition metadata, durable/memory backends; `:core/session` |
| L2 Capability domain | `ailh-workspace` | `src/workspace/`, `ailh-workspace.asd` | RFC-0010 Workspace identity, lifecycle, ownership/tenant metadata, resource references, retention, access policy; `:core/workspace` |
| L2 Capability domain | `ailh-task` | `src/task/`, `ailh-task.asd` | RFC-0010 Task identity, dependency DAG, lifecycle, completion criteria, Run/Artifact references; `:core/task` |
| L2 Capability domain | `ailh-content` | `src/content/`, `ailh-content.asd` | Content/artifact identity, lifecycle/version/provenance/retention, stores, spill policy, and attachment contracts; `:artifact-service`, `:core/content-store`, `:core/attachment-store` |
| L2 Capability domain | `ailh-agent-protocol` | `src/agent/protocol/`, `ailh-agent-protocol.asd` | Stable Run/Agent Loop/Context Controller/Agent Definition protocol contracts, conditions, and delegation interfaces |
| L2 Capability domain | `ailh-agent-runtime` | `src/agent/`, `ailh-agent-runtime.asd` | Conversation/trace events, hooks/controls, bounded model/tool loop, RFC-0009 immutable Agent Definition registry/DSL, RFC-0007 canonical Run Manager, Run lifecycle/limits events, handoff orchestration with optional AILH-SECURITY handoff authorization/re-authorization and trace capture; `:core/agent-registry`, `:core/agent-loop`, `:core/run-manager` |
| L2 Capability domain | `ailh-agent-codec` | `src/agent/codec/`, `ailh-agent-codec.asd` | Agent event/session codec contracts |
| L2 Capability domain | `ailh-context` | `src/agent/context/`, `ailh-context.asd` | Prompt sections, scope-aware registry, workspace instructions, token budgets, compaction/spill policy, artifact event bridging |
| L2 Capability domain | `ailh-context-bridge` | `src/agent/context-bridge/`, `ailh-context-bridge.asd` | Session-log/event specializations and context governor controller; `:core/context` |
| L2 Capability domain | `ailh-orchestration` | `src/orchestration/`, `ailh-orchestration.asd` | Task DAG/planning/jobs, coordination strategies, managed/fork subagents, orchestration records; `:core/orchestration-scheduler`, `:core/subagent-manager` |
| L2 Capability domain | `ailh-orchestration-runtime-protocol` | `src/orchestration-runtime-protocol/`, `ailh-orchestration-runtime-protocol.asd` | Stable `:orchestration-runtime` service protocol and generic-function interface consumed by host/application layers |
| L2 Capability domain | `ailh-orchestration-runtime` | `src/orchestration-runtime/`, `ailh-orchestration-runtime.asd` | Core orchestration runtime implementation, product tools, workflow/subagent actions, and `:core/orchestration` plugin |
| L2 Capability domain | `ailh-workflow` | `src/workflow/`, `ailh-workflow.asd` | RFC-0021 workflow definitions/versions/state machines, deterministic planning/validation/risk/compile/revisions, durable service/activity Effect dispatch, approvals/timers/signals, leases/checkpoints/recovery, retries/budgets/compensation, Task adaptation, declarative DSL and safe output parsers; `:core/workflow` provides `:workflow-registry` and `:workflow-service` |
| L2 Capability domain | `ailh-skills` | `src/skills/`, `ailh-skills.asd` | Skill definitions/registries, deterministic selection, `skill.sexp` loading, layered catalogs, lazy loader binding; `:core/skills` |
| L2 Capability domain | `ailh-integrations` | `src/integrations/`, `ailh-integrations.asd` | MCP/LSP protocol-backed integrations, server isolation/health, scoped tools/instructions; `:core/mcp`, `:core/lsp` |
| L2 Capability domain | `ailh-observability` | `src/observability/`, `ailh-observability.asd` | Event/span/metric bridge, OTLP exporters, provenance/cost hooks, future evaluation/quality seams; `:core/observability` |
| L2 Capability domain | `ailh-example` | `src/example/`, `ailh-example.asd` | Minimal core plugin module template example: item model/validation, adapter protocol/runtime, `:core/example` plugin providing `:example/service` (opt-in `:core-example` bundle) |
| L3 Host and application | `ailh-dsl` | `src/dsl/`, `ailh-dsl.asd` | RFC-0014 Lisp-native declarative definition DSL: macro expansion and compile-time validation, unified versioned definition registry facade, dependency resolution, atomic activation/rollback and audit trail, immutable definition snapshots, owning-domain adapters (agent/tool/workflow/policy/memory/execution/profile/model/team/runtime), and REPL introspection; authoring layer only, never grants authorization or bypasses RFC-0012/RFC-0023 |
| L3 Host and application | `ailh-boot` | `src/boot/`, `ailh-boot.asd` | Capability-free bootstrap host, built-in core catalog, Composition Manager (Profile/Bundle/Composition/Plan/Lock), plugin-tree activation, protected services, diagnostics, mode launch |
| L3 Host and application | `ailh-management` | `src/management/`, `ailh-management.asd` | Narrow plugin management: plugin store descriptors, install/update records, and management conditions |
| L3 Host and application | `ailh-application` | `src/application/`, `ailh-application.asd` | Host-facing application services over profiles, sessions, diagnostics, management, orchestration, and recovery |
| L3 Host and application | `ailh-services` | `src/services/`, `ailh-services.asd` | Headless profile and canonical profile-file loading, runtime configuration/assembly, host-owned Runtime instance assembly/close facades, host composition and health/diagnostics facades, attachments, and application service facades |
| L3 Host and application | `ailh-protocols` | `src/protocols/`, `ailh-protocols.asd` | Control wire/JSON-RPC 2.0 codecs, SDK/ACP stdio servers, and control adapters over public application services |
| L3 Host and application | `ailh-control` | `src/control/`, `ailh-control.asd` | Control host/plane/client/transport/inspect/human-command operations and event handling |
| L4 Experience | `ailh-cli` | `src/cli/`, `ailh-cli.asd` | Headless CLI with Clingon command tree and option parsing, TUI/REPL, command routing, reports, and mode entrypoints through the bootstrap host |
| Reference/extension | `ailh-plugin-hello` | `examples/plugins/hello/`, `ailh-plugin-hello.asd` | Reference external plugin (`:hello`) demonstrating `plugin.sexp`, lifecycle, service/context contribution, events, health, and cleanup |

### Dependency direction

1. `ailh-kernel`, `ailh-platform`, and `ailh-foundation` depend only on
   external libraries and foundation primitives; they never import capability,
   runtime, services, control, management, CLI, or product packages.
2. `ailh-boot` depends only on `ailh-kernel`, `ailh-platform`, and
   `ailh-foundation`; it contains no capability-specific business logic.
   Capability modules never depend on `ailh-boot`.
3. Protocol/service-definition libraries depend on kernel/platform/foundation
   contracts and never depend on concrete providers or capability
   implementations.
4. Capability modules depend on kernel/platform/foundation and public protocol
   contracts. Built-in core plugins wrap their implementations and publish
   services through the kernel registry; consumers resolve those services
   rather than constructing concrete capability classes.
5. Provider and integration plugins implement service contracts and are
   selected via profile rows. Protected providers require contract permissions
   and explicit profile trust authorization.
6. `ailh-services` resolves composed runtime configuration and services from
   the plugin service registry; the core `ailh-orchestration-runtime` package
   owns the `:core/orchestration` plugin and its product tools, while consumers
   including `ailh-control`, `ailh-services`, and `ailh-application` depend only
   on the stable `ailh-orchestration-runtime-protocol` service interface. All
   host/application packages remain plugin-free, and `ailh-runtime` no longer
   exists. The All-Plugin boundary checker rejects any host/application
   core-plugin factory.
7. `ailh-management`, `ailh-services`, `ailh-protocols`, and `ailh-control`
   depend only on public application/service APIs. CLI and host modes resolve
   services through the bootstrap host rather than reaching into internals; the
   CLI additionally depends only on the external Clingon library for
   command-line parsing.
8. `ailh-agent-protocol` remains a stable protocol surface for consumers and
   does not depend on concrete agent implementation packages.

The package dependency graph, allowed edges, and cycle checks are described in
[Package dependencies](package-dependencies.md) and enforced by
`./scripts/check-all-plugin-boundaries.sh` and the architecture/compliance
test suites.

### Source layout and ASDF systems

Each production package has one `package.lisp` boundary under `src/`; ASDF
systems live in top-level `ailh-*.asd` files. Major source areas are:

- `src/kernel/` and `src/kernel/platform/` — kernel and platform packages.
- `src/foundation/` — shared configuration, JSON, IR, registries, telemetry,
  and transport.
- `src/llm/` — provider-neutral gateway and provider plugin implementations.
- `src/security/`, `src/execution/`, `src/tools/`, `src/builtins/` —
  authorization, execution protocol/service, guarded tools, and built-ins.
- `src/content/`, `src/persistence/`, `src/session/`, `src/workspace/`,
  `src/task/` — content/artifacts, persistence contracts, durable session
  model/replay, and RFC-0010 Workspace/Task domain modules.
- `src/agent/`, `src/agent/protocol/`, `src/agent/codec/`,
  `src/agent/context/`, `src/agent/context-bridge/` — agent protocol, bounded
  loop, context governance, and RFC-0007/0009 Run Manager/Agent Runtime
  services (all `ailh-agent-runtime` sources live under `src/agent/`).
- `src/dsl/` — RFC-0014 Lisp-native DSL macros, validation, unified versioned
  definition registry facade, dependency resolution, activation/rollback/audit,
  immutable definition snapshots, domain adapters, and introspection.
- `src/example/` — minimal worked core plugin module (`ailh-example`).
- `src/orchestration/`, `src/orchestration-runtime-protocol/`,
  `src/orchestration-runtime/`, `src/workflow/`, `src/skills/` — orchestration
  primitives, stable runtime protocol, core orchestration runtime plugin,
  durable workflows, and skills.
- `src/integrations/`, `src/observability/` — MCP/LSP integrations and
  observability.
- `src/boot/`, `src/application/`, `src/services/`, `src/management/`,
  `src/protocols/`, `src/control/`, `src/cli/` — host composition and
  application/protocol layers. `src/runtime/` is deleted; runtime assembly and
  profile/config normalization live in `src/services/`.
- `examples/`, `t/`, `docs/`, `scripts/`, `emacs/` —
  examples, tests, documentation, tooling, and Emacs interface.

### Target refactor module map (R0)

The RFC-0002–RFC-0030 refactor is compatibility-free: legacy APIs, formats,
protocols, aliases, and migration paths are replaced rather than preserved.
The table below freezes the target ASDF module map. The "R0 disposition"
column defines how each pre-refactor module changes in the refactor. New
modules are created only when their RFC phase starts.

| System | Target layer | R0 disposition | Target owner / RFC | Notes |
| --- | --- | --- | --- | --- |
| `ailh-platform` | L0 | Retain | Kernel platform (RFC-0002) | OS/runtime adapters, threads, cancellation, clocks, locks, process/fs primitives |
| `ailh-kernel` | L0 | Retain | Kernel (RFC-0002/0003/0004) | Context, Service Registry, Event Dispatcher, Fiber/Supervisor, Effect/Handler/Pipeline, Scope, Plugin Manager |
| `ailh-foundation` | L1 | Retain | Shared contracts (RFC-0000/0001) | Multi-package bundle: `ailh-config`, `ailh-definition-registry`, `ailh-event-catalog`, `ailh-ir`, `ailh-json`, `ailh-telemetry`, `ailh-transport` |
| `ailh-llm` | L2 | Retain | Model Gateway (RFC-0006) | Provider-neutral message IR, streaming, routing, middleware, token/cost |
| `ailh-llm-providers` | L2 provider | Retain | Model providers (RFC-0006) | Concrete provider adapters; never imported by core capability packages |
| `ailh-agent-protocol` | L2 protocol | Retain | Agent Run protocol (RFC-0007/0009) | Stable Run Manager / Agent Loop / delegation contracts |
| `ailh-agent` | L2 | Rename, merge | Agent Runtime (RFC-0007/0009) | Rename to `ailh-agent-runtime`; merge `ailh-agent-lifecycle` into it |
| `ailh-agent-lifecycle` | L2 | Merge, delete | Agent Runtime (RFC-0007) | Merge definitions/instances/runs/manager/scheduler into `ailh-agent-runtime` |
| `ailh-agent-codec` | L2 | Retain | Session/agent codecs (RFC-0007/0015) | Event and session codec contracts remain independent from runtime implementation |
| `ailh-context` | L2 | Retain | Context management (RFC-0009) | Prompt sections, budgets, compaction/spill, workspace instructions |
| `ailh-context-bridge` | L2 | Retain | Context governor (RFC-0009) | Session/event specializations and context controller plugin |
| `ailh-session` | L2 | Retain (decouple) | Session domain (RFC-0010) | Remove `ailh-agent`/`ailh-llm` dependencies; Session is independent of Run state; registers domain event/snapshot codecs |
| `ailh-content` | L2 | Retain | Artifact/Content domain (RFC-0010) | Owns content/artifact identity, stores, spill, attachment contracts, and artifact event/snapshot codecs |
| `ailh-workspace` | L2 | New | Workspace domain (RFC-0010) | Separate module for Workspace identity, ownership, resources, lifecycle, and persistence codecs |
| `ailh-task` | L2 | New | Task domain (RFC-0010) | Task entity/dependencies/completion criteria/persistence codecs; orchestration and workflow consume it |
| `ailh-persistence` | L2 | Retain | Persistence (RFC-0015) | State/event/checkpoint/definition stores, outbox/inbox dispatcher, leases, idempotency, reconciliation markers |
| `ailh-persistence-sql` | L2 | New | Shared SQL persistence substrate (RFC-0015) | Backend driver protocol, schema migrations, and SQL state/event/checkpoint/definition/outbox/inbox/idempotency/lease/reconciliation stores consuming persistence protocols without database driver imports |
| `ailh-persistence-postgres` | L2 | New | PostgreSQL provider (RFC-0015) | Initial relational persistence provider plugin over native libpq; config validation, safe conninfo, schema bootstrap, `:provider/persistence-postgres` |
| `ailh-persistence-sqlite` | L2 | New | SQLite provider (RFC-0015) | Optional relational persistence provider adapter over native libsqlite3; file or `:memory:` database paths, `:provider/persistence-sqlite` |
| `ailh-recovery` | L2 | New | Execution recovery (RFC-0028) | Baseline recovery manager/scanners moved from `ailh-persistence`; undo/compensation, recovery plans/operations, execution journal coordination |
| `ailh-security` | L2 | Retain (narrow) | Authorization core (RFC-0012/0023/0024) | Authorization, policy decision, capability lifecycle, approval/audit hooks, and redacted persistence codecs; never imports `ailh-identity` or `ailh-governance` |
| `ailh-identity` | L2 | New | Identity/trust (RFC-0023) | Identity/principal registry, agent/workload identity, credential-reference authentication providers, trusted tenant context/isolation, delegation chain/narrowing/ancestor revocation, trust evidence/policy, federation/mapping adapters, validated security inputs/policy callback, and durable identity record store/codecs |
| `ailh-governance` | L2 | New | Governance (RFC-0024) | Risk classification, behavior boundaries, policy lifecycle, oversight, emergency control |
| `ailh-capability` | L2 | New | Runtime capability (RFC-0029) | Capability contracts, catalog/query/resolution; distinct from `auth-capability`; delegates composition plans/activation to RFC-0005 |
| `ailh-isolation` | L2 | New | Runtime isolation (RFC-0030) | Isolation levels 0–4, trust profiles, OS sandbox/process/container/VM providers |
| `ailh-execution-core` | L2 | Retain | Execution protocol (RFC-0012) | Execution service/backends/profiles/quotas; depends on `ailh-isolation` contracts |
| `ailh-execution-adapters` | L2 provider | Retain | Execution backends (RFC-0012) | Terminal/browser/computer/worktree/local backends; consumes execution-context/isolation-session protocol and never depends on `ailh-tools` or evaluates authorization |
| `ailh-tools` | L2 | Retain | Tool pipeline (RFC-0012/0022) | Versioned tool registry, provider/binding registry (`:tool-provider-registry`), discovery, DSL, and guarded executor pipeline; all invocations route through Effect pipeline |
| `ailh-builtins` | L2 | Retain | Built-in tools (RFC-0022) | Filesystem/search/shell/web/interaction tools |
| `ailh-integrations` | L2 | Retain | MCP/LSP (RFC-0022) | Protocol-backed integrations and scoped contributions |
| `ailh-orchestration` | L2 | Retain | Orchestration (RFC-0011) | Task scheduling/coordination; consumes `ailh-task`; no dependency on `ailh-workflow` |
| `ailh-orchestration-runtime-protocol` | L2 protocol | Retain | Orchestration protocol | Stable service interface for host/application consumers |
| `ailh-orchestration-runtime` | L2 | Retain | Orchestration product runtime | Implements the orchestration runtime plugin and product tools |
| `ailh-workflow` | L2 | Retain (decouple) | Workflow (RFC-0021) | Durable workflows/activities; consumes `ailh-task`; must not depend on `ailh-orchestration` |
| `ailh-skills` | L2 | Retain | Skills (RFC-0022) | Versioned skill definitions/lifecycle/catalog/discovery/selection/bounded contexts, capability bundles/graphs/locks, declarative DSL, local/private marketplace publisher trust/signing/revocation/quality metadata, guarded package install/update/uninstall, persistence/event/artifact hooks |
| `ailh-observability` | L2 | Retain | Observability (RFC-0017) | Telemetry bridges, provenance/cost hooks, OTLP export |
| `ailh-example` | L2 | New | Core plugin template example | Minimal built-in core plugin module demonstrating protocol/model/conditions/validation/runtime/adapter boundaries and `:core/example` |
| `ailh-memory` | L2 | New | Memory (RFC-0013) | Implemented memory models/scopes/provenance/lifecycle, policy-gated writes/reads, hybrid retrieval, token-bounded untrusted context projection, knowledge graph, consolidation, DSL, durable repository/vector protocols; opt-in `:core/memory`/`:core-memory` plugin exposing `:memory-service` |
| `ailh-inference` | L2 | New | Recursive inference (RFC-0027) | RLM/RIR nodes, Context Environment, budgets, result composition, traces |
| `ailh-image` | L3 | New | Lisp image/live programming (RFC-0025) | Sole image/live-programming/introspection owner; RFC-0016 development workflows consume public RFC-0025 APIs |
| `ailh-change` | L3 | New | Self-modification (RFC-0026) | Change/ChangeSet lifecycle, validation, deployment, recovery, audit |
| `ailh-dsl` | L3 | New | Lisp-native DSL (RFC-0014) | Declarative macros, compile-time validation, definition versioning/activation |
| `ailh-operations` | L3 | New | Deployment/operations/HA (RFC-0018) | Deployment/upgrade/backup/restore, supervision, worker registration, failover |
| `ailh-evaluation` | L3 | New | Evaluation/quality (RFC-0017) | Datasets, evaluators, scoring, regression comparison, quality gates |
| `ailh-boot` | L3 | Retain (expand) | Bootstrap host + composition (RFC-0002/0005) | Capability-free host; owns Profile/Bundle/Composition Manager and plugin-tree boot |
| `ailh-management` | L3 | Retain (narrow) | Plugin management (RFC-0008) | Plugin store and management conditions; profile composition lives in `ailh-boot`, health and profile utilities in `ailh-services` |
| `ailh-application` | L3 | Retain | Application services | Host-facing application services over public capability protocols |
| `ailh-services` | L3 | Retain | Host composition/facade | Canonical profile loading, runtime configuration/assembly, host composition/health facades, service facades, mode entry points |
| `ailh-protocols` | L3 | Retain | Wire/protocol adapters | Control wire/JSON-RPC 2.0/ACP/SDK protocol adapters |
| `ailh-control` | L3 | Retain | Control plane | Control host/plane/client/transport/inspect/human commands |
| `ailh-runtime` | L3 | Delete | Composition host (RFC-0005) | Deleted in R5; folded into `ailh-boot`/`ailh-services`, no separate runtime module remains |
| `ailh-cli` | L4 | Retain | CLI/TUI | Headless CLI/TUI through public services/protocols only |
| `ailh-devtools` | L4 | New | Developer workbench (RFC-0019) | Workbench read models/commands, trace explorer, inspectors, consoles |
| `ailh-testing` | L4 | New | Testing/simulation (RFC-0020) | Simulation DSL, deterministic fixtures, fault scenarios, contract suites |
| `ailh-plugin-hello` | Reference | Retain | Reference plugin | External plugin example under the target plugin contract |
| `ailh-product` | Product | Retain | Product entry system | Aggregates production systems; updated as modules are renamed/added |
| `ailh-tests` | Test | Retain | Test system | Collects RFC conformance, architecture, and module tests |

### Target concept naming (R0)

These canonical names are frozen for the refactor. Qualified names are
required whenever two domains use the same English word.

| Domain | Canonical terms | Owner module | Disallowed / replaced meaning |
| --- | --- | --- | --- |
| Execution | `fiber`, `fiber-supervisor`, `cancellation-token` | `ailh-kernel`, `ailh-platform` | `effect-fiber` was a cleanup-ownership artifact, not an execution fiber; R1 renamed it to `resource-owner`/`scope-resource` |
| Effects | `effect`, `effect-handler`, `effect-pipeline` | `ailh-kernel` | Do not use `effect` for reversible cleanup thunks; those are `cleanup`/`scope-resource` |
| Capabilities | `auth-capability` (authorization grant), `runtime-capability` (declared runtime function), `skill-bundle` (packaged skill set) | `ailh-security`, `ailh-capability`, `ailh-skills` | Bare `capability` is forbidden across module boundaries; never conflate authorization grants with runtime or skill capabilities |
| Workspace | `workspace` (domain entity), `workspace-root`/`workspace-directory`, `workspace-instructions` | `ailh-workspace`, filesystem/config, `ailh-context` | Do not call a filesystem path or prompt instruction document a "Workspace" |
| Tasks | `task` (domain entity), `task-assignment` (scheduling), `workflow-activity` (workflow step) | `ailh-task`, `ailh-orchestration`, `ailh-workflow` | No duplicate Task models in orchestration/workflow; scheduling and durable execution are separate from the Task entity |
| Images | `image`, `image-metadata`, `image-manifest`, `image-compatibility` | `ailh-image` | `ailh-image` is the RFC-0025 image/live-programming module; RFC-0016 covers development environment/REPL integration; deployment outputs are `image-artifact` in `ailh-operations`, not `image` |
| Isolation | `isolation-level` (0–4), `isolation-profile`, `isolation-provider` | `ailh-isolation` | `execution-backend` remains in `ailh-execution-core`; Lisp packages, symbols, lexical scope, and dynamic bindings are never isolation boundaries |
| Recovery | `checkpoint` (durable captured state), `undo-record`/`compensation`, `recovery-plan`/`recovery-operation`, `execution-journal` | `ailh-persistence` (storage), `ailh-recovery` (policy/operations) | Do not treat checkpoint, undo, and recovery as synonyms; runtime-change recovery belongs to `ailh-change` |
| Execution runs | `run`, `run-manager`, `execution-step`, `model-invocation`, `tool-invocation` | `ailh-agent-runtime` | Run is one bounded Agent execution; Session and Task are distinct domain entities |
| Context/services | `context` (execution environment), `service-registry`, `service-lifecycle` | `ailh-kernel` | Service lookup goes through the service registry; context is not an unrestricted key/value service locator and never grants authorization |

## 4. Contracts, extension seams, and module template

### Service contracts and protected services

Versioned service contracts are defined by protocol/service-definition
libraries and published by plugins through the kernel service registry. The
canonical source data lives in `src/boot/service-contract-catalog*.lisp`; the
inventory is documented in [service-contract-inventory.md](service-contract-inventory.md)
and generated as [service-contracts.sexp](service-contracts.sexp) by
`./scripts/contract-matrix.sh --write`. Core service IDs include
context, content/attachment stores, security/approval/policy/audit, execution
service/backends, tool registry/executor, model gateway/provider registry,
agent registry/loop/manager, skills, workflow, orchestration scheduler/subagent
manager/orchestration runtime, session/persistence, observability hooks, and
host services.

The **service registry is the single authoritative source** for service
resolution; arbitrary context-key dependency injection has been removed.
Service contracts do not have a `:context-key` field, and contexts no longer
provide `context-set`/`context-get`/`context-has-p`/`context-remove`/`context-keys`
operations. A Context carries only structured execution metadata (identity,
parent, plugin identity, active Scope, cancellation token, trace/correlation
metadata, diagnostics sink, and registry bindings). `context-resolve-service`
resolves only through the context's bound service registry and returns
`(values value found-p)`.
`ensure-context-service-registry` creates and binds a standalone registry for
standalone embedding/test contexts when needed, and `context-install-service`
installs a service value into the context's authoritative registry. Kernel
creation binds a fresh context or adopts an already-bound registry rather than
replacing it; runtime and scope creation bind contexts to their authoritative
registries, while temporary agent/service scopes publish scoped overrides into
an owned registry overlay bound to the scoped context. Missing services fail
closed. Declared plugin service injections are tracked by kernel
`service-handle` objects that resolve live through the current registry,
report provider identity/availability/generation, and are protected from stale
cached values by restarting affected active consumers on provider replacement.
Active provider replacement follows stop consumers → swap provider → restart
consumers; rollback restores and restarts the old provider and consumers. The
diagnostics sink is a structured Context field accessed through
`context-diagnostics-sink` (`(setf (context-diagnostics-sink context) sink)`).
Approval/question hooks, security governance hooks, and browser/computer-use
adapters are injected through core plugin construction/config
(`make-security-core-plugin`, `make-execution-service-core-plugin`,
`make-tool-executor-core-plugin`, `make-execution-core-plugin`) or resolved
through the optional `:browser-adapter`/`:computer-use-adapter` services served
by their provider plugins. The All-Plugin boundary guard rejects unknown
contract fields such as a reintroduced `:context-key` and rejects every use of
the removed context-key operations in production source.

Scope, context, and service-registry isolation is a kernel primitive rather
than a per-capability convention. `make-scope`, `make-context`, and
`make-service-registry` accept `:isolated t`; isolated boundaries retain parent
links for ownership and cancellation inheritance but perform no parent fallback
for contribution, structured metadata, or service lookup. `isolate` snapshots a context,
scope, or service registry into a strict boundary when `:copy-p t` (the
default), and `with-isolated-service` runs a body with an isolated derived
context and a service installed without parent fallback. Capability
`*-for-scope` views share one copy rule through `scope-copy-view-entries`:
copy local capability state, leave inherited scoped contributions live when the
target scope can see them, and materialize only entries outside the target
lookup chain (including strict isolated target scopes).

Protected contracts are registered by the bootstrap host in the kernel and
enforced on every registration path (including scoped overlays and direct
registry calls). Built-in core providers are trusted by construction;
external providers must declare the required manifest permission, compatible
contract version, and be listed in profile `:governance (:trusted-plugins ...)`. Disabling a
required backend/provider fails closed.

### Service lifecycle and event delivery semantics

Service definitions carry a unique identifier, contract/interface,
implementation, contract version, owner, lifecycle state, required and optional
dependency declarations with optional contract/min/max version constraints,
configuration, and metadata. The service lifecycle is closed:
`Registered -> Initialized -> Available -> Unavailable -> Unregistered`, with
`Failed` reachable when validation, activation, or execution cannot proceed
safely. Only `Available` services may be resolved; resolution validates
required/optional dependency constraints and rejects cycles. Registration
advances newly registered definitions to `Available` by default for direct
embedding use; `:auto-activate nil` exposes explicit
`service-registry-initialize`, `service-registry-activate`,
`service-registry-deactivate`, and `service-registry-fail` transitions.
Controlled `service-registry-replace` validates old/new contract compatibility
and active consumer impact (`service-registry-consumer-impact`), preserves
ownership by default, clears singleton caches, leaves the existing definition
untouched on failure, and requires `:allow-incompatible t` to override
compatibility or consumer breaks. Optional registry and event-bus authorizers
enforce governance at registration/resolution/replacement and
subscription/publication boundaries; denial signals structured conditions and
fails closed.

Runtime events carry an immutable identifier, type, version, source,
creation timestamp, optional correlation/causation identifiers, and
property-list payload. Event contracts registered through `ailh-event-catalog`
in the kernel `event-contract-registry` validate dispatch mode and payload
schema before listeners run. Plugin lifecycle observer events are also
published through the Event Dispatcher as `:plugin/<state>` typed events
(`:plugin/registered`, `:plugin/activated`, `:plugin/deactivating`,
`:plugin/stopped`, `:plugin/failed`, `:plugin/activation-blocked`,
`:plugin/degraded`, `:plugin/recovered`, `:plugin/upgraded`, and related
types) with validated payloads carrying plugin id/version, state, transition
fields, operation, and condition. Lifecycle publication failures are isolated
and reported through diagnostics so observability cannot interrupt lifecycle
progress; lifecycle observers remain supported. Subscriptions support priority
ordering, `once`, scope/owner lifecycle cleanup, and optional function or
property-list filters. Listeners owned by a plugin in `:deactivating`,
`:stopped`, `:unloaded`, or `:failed` state are ineligible for dispatch; service
resolution is likewise refused while the owning plugin is deactivating or
inactive, and plugin deactivation cancels active owned event-handler fibers
before releasing resources. Dispatch modes are `:emit`, `:cascade`,
`:parallel`, `:serial`, `:bail`, and `:async`. `:parallel` and `:async` run each
listener in a managed Kernel Fiber with a child Context/Scope and inherited
cancellation; the execution Context is available via
`event-context-execution-context`, and listener authorization is rechecked at
the worker boundary. Listener failures are isolated, recorded in the dispatch
context, and reported through injected diagnostics without being silently
discarded. `:async` returns immediately and `event-context-wait` joins the
fibers (optionally under a shared `:timeout`) and merges results and errors
deterministically in listener order; `event-context-cancel` cancels pending
listener fibers. Timed-out or cancelled listener fibers are cancelled and
recorded as listener errors. In-memory delivery semantics are explicitly
process-local, best-effort, non-durable across process termination, potentially
duplicating delivery under async execution or retry, and without global
ordering guarantees; durable delivery, replay, and cross-process messaging
belong to dedicated plugins.

### Shared registries and conformance

- `ailh-event-catalog`, `ailh-definition-registry`, `ailh-config`,
  `ailh-telemetry`, `ailh-persistence`, and `ailh-transport` own the shared
  extension contracts.
- Event contracts declare payload schemas, dispatch modes, and key-event
  invariants; `scripts/contract-matrix.sh --check` verifies generated
  contract/event matrices and synchronized inventories.
- Kernel event dispatch supports `:emit`, `:cascade`, `:parallel`, `:serial`,
  `:bail`, and `:async`; subscriptions support filters, priorities, scopes, and
  cleanup; security policy, approval, and tool-question interception use
  cascade chains with fail-closed results.
- Protocol, application/control, observability, orchestration, workflow, and
  skills conformance suites cover service boundaries, event schemas, durable
  state, projections, cancellation, approval, and plugin contracts.

### Future evaluation and quality extension seams

`ailh-telemetry` owns generic observability records and collector contracts;
`ailh-observability` owns event-to-span/metric bridges, `provenance-record` and
`cost-record` hooks, and exporters; session logs remain the source of truth.
Future evaluation (`future-evaluation`) and quality (`future-quality`) modules
attach through injected provenance/cost hooks, session-event consumers, or
collector listeners.
No new evaluator, model, or exporter protocol or registry is added to
capability modules, and session history is never mutated.

### Future identity, authorization, trust, and governance/oversight extension seams

`ailh-security` provides the authorization pipeline and protected services and
`ailh-identity` implements the RFC-0023 identity/principal registry,
credential-reference authentication providers, tenant contexts/isolation,
delegation chains/narrowing/ancestor revocation, trust evidence/policy, and
federation/mapping adapters. Identity modules attach through validated
principals, requests, capabilities, and policy inputs
(`validated-security-principal`, `validated-security-request`,
`validated-security-capability`, `validated-security-policy-input`) and the
`principal-to-security-principal` / `make-security-request-for-principal` /
`authorize-identity-request` bridge. Identity authorization engines compose as
AILH-SECURITY policy callbacks/policies (`make-identity-security-policy`,
`register-identity-security-policy`) evaluated by the existing security policy
manager; authorization remains `authorize-security-request` in `ailh-security`
and `ailh-security` never depends on `ailh-identity`. Durable identity,
credential, principal, tenant, delegation, trust, and federation records use
the `identity-store` / persistence-service wiring and registered codecs over
AILH-PERSISTENCE protocols; authorization cache keys include the identity
service revocation epoch so revocation/suspension/rotation cannot be bypassed
by cached decisions, and the identity authorization trace helpers expose
principal/tenant/delegation/trust/decision data. `ailh-security` provides
append-only hash-chained `security-audit-log` records over
AILH-PERSISTENCE state repositories with verification and redacted
`security-audit-record-trace-data`/`security-decision-result-trace-data`.
Agent handoff validation/acceptance/start can authorize `:agent-handoff`
requests through the injected or context-resolved security pipeline, requires
explicit cross-tenant boundary authorization, re-authorizes before child start,
and retains the authorization trace on the handoff event payload. RFC-0024
governance/oversight remains a future module attaching through
`security-governance-hook`, `security-approval-hook`, and audit sinks.
Execution adapters never evaluate identity or policy; authorization and
governance remain separate and only narrow or deny; credentials are references
only and never enter prompts/logs.

#### RFC-0023 identity/trust exit gate

RFC-0023 is **Refactored** for the 0.6.0 identity/trust scope (M38 exit gate).
The gate is covered by:

- `t/identity/identity-acceptance-tests.lisp` — RFC-0023 identity/trust
  acceptance criteria: stable identity/principal separation, agent definition/
  run identity with principal context, workload identity, trusted tenant
  context/ownership/repository filtering, structured Allow/Deny/Approval/
  Indeterminate decisions with RBAC/ABAC/ReBAC policy composition, capability
  subject/audience/scope/expiry/revocation and delegation narrowing/depth/
  ancestor revocation, trust evidence/policy versioning and
  trust-not-permission behavior, federation and external-principal mapping,
  identity/tenant/capability/delegation kill switches, credential references/
  rotation, append-only audit traces, recovery after restart, and plugin
  config/service/event contracts;
- `t/identity/identity-tests.lisp`,
  `t/identity/identity-security-persistence-tests.lisp`,
  `t/identity/identity-b3-security-tests.lisp`, and
  `t/security/audit-log-tests.lisp` — identity/security integration,
  fail-closed tenant/revocation/cache safety, handoff authorization, durable
  codecs/store restore, and hash-chained append-only audit verification;
- `:core/identity` plugin config schema (`:service-name`, `:restore-p`),
  tenant-scoped identity store metadata/filtering, identity event descriptors
  registered in the bootstrap event catalog, and service contract inventory
  entries for `:identity-service`, `:tenant-service`, `:delegation-service`,
  `:trust-service`, and `:federation-service`;
- synchronized service/event/contract inventories
  (`./scripts/contract-matrix.sh --check`) and documentation checks. RFC-0024
  governance/policy-lifecycle behavior and Phase 6 workbench policy
  simulation/delegation graph visualization remain with RFC-0024 and later
  milestones.

### Runtime architecture contracts and seams (RFC-0002–RFC-0005, RFC-0007–RFC-0010, RFC-0025–RFC-0030)

RFC-0002–RFC-0005 and RFC-0007–RFC-0010, together with RFC-0025–RFC-0030,
define the kernel, plugin-runtime, composition, agent-run, domain-model,
live-programming, self-modification, recursive-inference, recovery,
capability-discovery, and isolation contracts that refine the current
All-Plugin runtime. They preserve the current boundaries: the kernel stays
capability-free, profiles continue to compose the plugin tree through
`ailh-boot`, capability modules communicate through versioned service
contracts, and Lisp packages, symbols, and lexical scope are never treated as
security boundaries.

| RFC | Design surface | Current anchor / future owner |
| --- | --- | --- |
| RFC-0002 | Minimal kernel and kernel mechanisms only (kernel start/stop, context, service registry, event dispatcher, fibers, effects, scopes, plugin lifecycle); no Runtime Manager, leases, scheduler, or worker-registry orchestration | `ailh-kernel`, `ailh-platform`, foundation contracts |
| RFC-0003 | Sole plugin lifecycle semantics authority (states, transitions, operations, dependency ordering, failure/recovery), plus context, scope, resource ownership, and effect-handler pipeline | `ailh-kernel` plugin manager lifecycle/scopes/controls, `ailh-boot` activation transaction; R1 uses `resource-owner`/`scope-resource` for cleanup and Effect/Effect Handler/Effect Pipeline for controlled operations; R2 implements the canonical discover-to-unload lifecycle state machine and semantics; RFC-0008 owns manifest/packaging declarations |
| RFC-0008 | Plugin packaging, manifest v2, Plugin Manager APIs/implementation, and lifecycle entry points consuming RFC-0003 semantics | `ailh-kernel` manifest/plugin-manager/loader, `ailh-boot` core catalog and plugin tree, `ailh-management` plugin store; R2 manifest v2 plus Plugin Manager discover/register/resolve/initialize/activate/deactivate/stop/unload/restart/recover implementation over RFC-0003 lifecycle |
| RFC-0004 | Service registry lifecycle/replacement and typed event dispatch/delivery semantics | `ailh-kernel` registry/event bus, `ailh-event-catalog`; R3 implements explicit service states/dependency constraints/consumer-impact replacement, event metadata/filters/async dispatch/failure isolation/authorization, lifecycle-event dispatch with registered contracts, owner-lifecycle service/event gating, handler-fiber cancellation during deactivation, and explicit in-memory delivery semantics |
| RFC-0005 | Plugin composition, profiles, bundles, configuration precedence, lock manifests, profile switching | `ailh-boot` (composition/lock/profile switching), `ailh-config`, narrow `ailh-management`; R4 implements Bundle/Profile/Composition/Plan/Lock models, deterministic recursive bundle resolution, fixed five-tier precedence, governed resolution, life-cycle activation/deactivation, diff-based profile switching with active-execution protection and rollback, and schema-version 1 lock manifests; `ailh-services` is the runtime-config consumer and canonical profile-file facade |
| RFC-0006 | Model gateway and provider protocol: provider-neutral message/request/response/usage/stream IR, typed errors, capability negotiation, routing/middleware/retry/fallback, provider isolation | `ailh-llm` contracts (`message`, `model-request`, `model-response`, canonical `stream-event` classes, RFC error categories, `model-capabilities`, `validate-model-request`, gateway/request context/middleware, router/aliases, circuit breaker, access policy, idempotency/uncertain execution, redaction, and token/cost accounting); `ailh-llm-providers` DeepSeek/OpenAI-compatible/Anthropic/Gemini adapters, credential references, HTTP/SSE transport, and offline recorded fixture contract tests (`t/llm/provider-contract-tests.lisp`, `t/fixtures/providers/*.sexp`); contract gap matrix in [RFC-0006 gap matrix](rfc-0006-gap-matrix.md); model Effect boundary (`:model/complete`/`:model/stream-open` handlers registered by `:core/model-gateway`) aligned with Agent Runtime/MCP sampling effect routing; model request/stream lifecycle events, observability usage/cost aggregation, and event-store/outbox persistence codecs are wired (`t/llm/model-event-tests.lisp`, `t/agent/model-event-persistence-tests.lisp`, `t/observability/model-cost-tests.lisp`); RFC-0006 is Refactored in 0.5.0 with non-blocking multimodal conversion/media-fetch hardening tracked in the [RFC-0006 gap matrix](rfc-0006-gap-matrix.md) |
| RFC-0007 | Agent Run/Step lifecycle, Run Manager, replaceable Agent Loop boundary, limits, run events | `ailh-agent-protocol` Run/Agent Loop/Run Manager contracts; `ailh-agent-runtime` Run Manager, default Agent Loop, and `:core/run-manager`/`:core/agent-registry`/`:core/agent-loop` plugins; legacy agent systems and `:agent-manager` service removed in M37A; model/tool invocations flow through Kernel Effect boundaries and RFC-0007/0009 acceptance tests pass in the 0.5.0 release |
| RFC-0009 | Immutable Agent Definition/Registry, Context management/default Agent Loop, Handoff transfer; consumes RFC-0007 Run lifecycle; no mutable Agent Instance/Agent State | `ailh-agent-protocol` registry API, `ailh-agent-runtime` `define-agent`/`define-agent-policy` and handoff orchestration, `ailh-context` immutable Context Snapshot, `ailh-context-bridge` run-level context controller |
| RFC-0010 | Session, workspace, task, and artifact domain model; Task lifecycle/state authority | `ailh-session` Session aggregate, `ailh-workspace` Workspace, `ailh-task` Task, `ailh-content` Artifact/`:artifact-service`, `ailh-persistence` stores; `ailh-orchestration` and `ailh-workflow` consume `ailh-task` |
| RFC-0011 | Multi-agent orchestration and coordination over RFC-0010 Tasks, RFC-0007 Runs, RFC-0023 security/tenant checks, and RFC-0015 persistence; in-process baseline with distributed remote workers remaining future evolution | `ailh-orchestration` (task plans/assignments, message router/delivery, coordination plan/run API, Run Manager executor, scheduler policies, supervisor restart/health, hierarchical budgets, capability delegation/tenant-isolated selection, descriptor/registry APIs, declarative group DSL, durable codecs/projections); orchestration export/facade budgets in [orchestration-export-map.md](orchestration-export-map.md); acceptance in `t/orchestration/rfc0011-tests.lisp` (`:ailh-rfc0011`) |
| RFC-0012 | Execution backends, execution requests/sessions/state machine/profiles, separate backend registry, isolation-session provider seam, sandbox/resource/network/secret constraints, `:execution/submit` Effect and execution/isolation events; consumes RFC-0023 authorization and RFC-0024 governance; no duplicate capability/authorization/policy engine | `ailh-execution-core`, `ailh-execution-adapters`, future `ailh-isolation` |
| RFC-0013 | Memory and knowledge subsystem over RFC-0010 artifacts, RFC-0023 security/tenant/capability checks, RFC-0015 persistence repositories/codecs, and RFC-0008 plugin/DSL contracts; memory is reference data with no instruction authority and concrete vector/embedding/storage backends remain replaceable | `ailh-memory` (`src/memory/`: model/scope/provenance/ACL/lifecycle/versioning/dedupe, guarded write pipeline, keyword/exact/episodic/semantic/hybrid-RRF/graph retrieval, temporal filters/ranking features, token-bounded `retrieve-context` projection with untrusted markers, knowledge graph bounded traversal, summaries/fact extraction/conflict detection/consolidation, durable snapshot store/vector store/embedding protocol, persistence/event/definition registration, declarative DSL macros, `:core/memory` plugin/config `:memory`/`:memory-service` contract v1.0); acceptance in `t/memory/rfc0013-tests.lisp` (`:ailh-memory`) and `t/memory/memory-core-plugin-tests.lisp` (`:core/memory`); RFC-0013 Refactored |
| RFC-0014 | Lisp-native declarative DSL, compile-time validation, unified definition model and versioned registry, dependency resolution, activation/rollback, immutable definition snapshots, and REPL introspection; authoring layer only over owning-domain protocols | `ailh-dsl` (`src/dsl/`: `package.lisp`, conditions, support, validation, model, dependencies, snapshot, registry, adapters, introspection, macros); definition identity/versioning delegates to `ailh-definition-registry`, snapshots to `ailh-persistence`, policy decisions to `ailh-security`, execution profiles to `ailh-execution-core`, memory scopes to `ailh-memory`; acceptance in `t/dsl/rfc0014-tests.lisp` (`:ailh-dsl`); RFC-0014 Refactored |
| RFC-0015 | Persistence substrate only (repositories, event log, transactional outbox/inbox and dispatcher, idempotency, leases, checkpoint storage, snapshots, schema migrations); execution recovery semantics belong to RFC-0028 | `ailh-persistence`, `ailh-persistence-sql`, `ailh-persistence-postgres`, `ailh-persistence-sqlite`, owning-domain codecs/snapshots; Refactored in M38A with provider protocol, migration, concurrency, recovery-boundary, and DB-driver-isolation conformance tests |
| RFC-0023 | Sole identity, Principal, authentication, authorization, `auth-capability` issuance/validation/delegation/revocation, Trust, Tenant, security policy decisions, Security Manager coordination | `ailh-security` authorization/policy/capability/audit pipeline plus `ailh-identity` implementation of identity/principal registry, agent/workload identity, credential-reference authentication providers, trusted tenant context/isolation, delegation chains/narrowing/ancestor revocation, trust evidence/policy, federation/mapping adapters, validated security inputs and policy callbacks, and durable identity record storage/codecs; Runtime/domain consumers use `:security-manager`; identity supplies validated `security-principal`/`security-request`/capability/policy inputs without a second authorization path |
| RFC-0018 | Runtime instance operations, leases/fencing, worker registry, scheduler recovery, HA | `ailh-boot`/`ailh-services` (Runtime instance lifecycle orchestration); future `ailh-operations` (lease/worker/scheduler-recovery coordination); `ailh-persistence` (durable lease/fencing records); Kernel exposes no lease/scheduler primitives |
| RFC-0025 | Lisp image lifecycle, live programming, definition management, runtime introspection | `ailh-kernel` introspection; future `ailh-image` and `ailh-devtools` |
| RFC-0026 | Governed self-modification of plugins/Definitions/data, validation pipeline, deployment, change rollback/recovery; Kernel code/Definitions remain immutable (offline Image rebuild/switch); execution recovery belongs to RFC-0028 | future `ailh-change` over `ailh-image`, `ailh-security`, `ailh-governance`, and `ailh-persistence` |
| RFC-0027 | RLM / recursive inference runtime, programmable context environment, inference budgets/traces | future `ailh-inference` |
| RFC-0028 | Execution checkpoint, undo/compensation, recovery plans, execution journal | `ailh-persistence`, `ailh-session`, `ailh-agent-runtime` Run Manager; `ailh-recovery` (baseline recovery semantics; RFC-0028 additions remain for M44) |
| RFC-0029 | Generic capability contracts, plugin-layer capability catalog/query/resolution; results feed RFC-0005 composition plans/locks; no composition lifecycle | RFC-0004 Service Registry/RFC-0008 metadata plus future `ailh-capability` |
| RFC-0030 | Production isolation levels 0–4, provider trust boundaries, isolation-provider contracts, incident containment; consumes RFC-0023 `auth-capability` and RFC-0012 execution isolation; no authorization/capability issuance APIs | `ailh-execution-core`/`ailh-execution-adapters`; future `ailh-isolation` |

Future owner modules, layer assignments, allowed dependencies, and forbidden
boundaries for these RFCs are recorded in the
[Future RFC Module Map](future-module-map.md). Phase 2 service/event/effect and
domain contracts are frozen in [Phase 2 contracts](phase-2-contracts.md) and
ADR D40–D45. No new protocol, registry, package, or feature implementation is
part of this seam definition.

### New-module structure

New modules follow the required responsibility structure documented in the
[Core Plugin Template](core-plugin-template.md) and demonstrated by
`src/example/` (`ailh-example`):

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

The compliance suite (`t/architecture/compliance-tests.lisp`) verifies every
source directory's `package.lisp` boundary, every production package's layer
classification, and package documentation coverage across these guides.
Package-graph tests enforce
allowed layer imports, forbidden edges, zero cycles, and boundary violations.
The All-Plugin compliance suite
(`t/architecture/all-plugin-compliance-tests.lisp`) verifies host/role
allowlists, the direct-constructor allowlist, core plugin contract-test
coverage, and plugin-tree boot matrices.

### Future RFC module ownership

Owner modules, dependency directions, and boundaries for future RFC domains
(M36–M48) are maintained in the [Future RFC Module Map](future-module-map.md).
Future implementations must use the new-module structure and update the
package layer map and documentation guards before adding code.

## 5. Subsystem reference

### Bootstrap host and plugin runtime

`ailh-boot` is the capability-free bootstrap host:

- `ailh-services:load-profile` and `ailh-services:resolve-profile` load and
  resolve canonical RFC-0005 profile files through the Composition Manager.
  `ailh-boot` owns Profile/Bundle/Composition resolution; no separate boot
  profile model exists.
- `make-bootstrap-host` creates or adopts a context, kernel, and plugin catalog
  and holds the active composition, active plugin tree, lifecycle state, mode,
  mode history, composition manager, plan, lock manifest, and profile-switch
  history. Legacy host profile/tree slots and profile entry points are removed.
- `bootstrap-discover-plugins` registers descriptors; core catalog assembly
  provides built-in descriptors (`:built-in` source type) and core bundles;
  external `plugin.sexp` descriptors default to `:external`.
- `activate-composition` resolves, validates, activates, and deactivates
  compositions through the kernel plugin manager, accepts a runtime-derived
  `:plugin-tree`, and records the active composition and plugin-tree
  health/issues on the host.
- Built-in and external descriptors may carry declarative `:runtime-config`
  metadata (runtime-value bindings and provider-row variants); external
  `plugin.sexp` manifests load `:metadata` through the same bounded safe-value
  checks and known runtime-config schema validation. `ailh-boot` composes
  those declarations into effective plugin row config defaults while explicit
  row config takes precedence; host composition resolves both the host catalog
  (external descriptors) and core catalog (built-ins), projects runtime values,
  and invokes the generic tree composition.
- `bootstrap-start` starts the kernel tree; `bootstrap-shutdown` stops it in
  reverse dependency order and is idempotent. Failures mark the host failed and
  retain diagnostics.
- `bootstrap-host-health` and `bootstrap-host-diagnostics` expose
  composition/plan/lock/governance summaries, plugin statuses, start order,
  waiting reasons, effective configuration, and stable diagnostic codes.
- Mode launchers registered with `bootstrap-register-mode` are invoked by
  `bootstrap-launch-mode` and restore the previous mode on failure.
- `ailh-services` attaches headless profiles and launches headless, TUI,
  control, socket, ACP, and SDK modes through the host. Headless profile
  construction uses one shared host-service composition path so profile
  loading and direct `make-headless-profile` both assemble control plane,
  session backend, runtime, and host services identically.

A Runtime instance is one host-orchestrated execution of a composition inside a
Lisp Image/process (normally one primary instance per process; multiple
isolated instances are limited to embedding/tests). `ailh-boot`/`ailh-services`
(and future `ailh-operations` orchestration) own Runtime instance
start/drain/stop/shutdown orchestration, composition resolution, Kernel and
plugin-tree creation, and health facades. `ailh-services:runtime` is the
host-assembled runtime facade over that composition, not a separate lifecycle
authority. Runtime IDs/epochs in Context/sessions/telemetry are metadata; the
bootstrap host assigns the Context runtime identifier when a Context has none
(or accepts an explicit `:RUNTIME-ID`), keeping runtime-instance metadata
host-owned. Durable lease/fencing records belong to `ailh-persistence`
(RFC-0015), while
lease coordination, worker registry, and scheduler recovery are future
`ailh-operations` plugin services (RFC-0018). Kernel exposes only single-Kernel
start/stop and Context/Scope/Fiber/Effect/Service/Event/Plugin mechanisms; it
MUST NOT define a Runtime Manager, Runtime instance orchestration, lease/fencing,
scheduler, or worker-registry APIs (ADR D48).

`ailh-kernel` owns context, service/event registries, the manifest model and
plugin manager, scopes, effects, observers, protected-service contracts,
configuration protocols, and plugin-transaction audit records. Plugin
instances have scoped child contexts and local service-registry overlays;
scope disposal releases contributions and restores parent mappings. Plugin
lifecycle events use the unified states (`:discovered`, `:registered`,
`:resolved`, `:initialized`, `:activated`, `:deactivating`, `:stopped`,
`:unloaded`, `:failed`) plus activation-blocked/degraded/recovered and service
registration changes; upgrade/rollback and replacement events remain part of
the same lifecycle observation path.

Resource ownership is unified through kernel Scopes and resource owners.
`scope-resource` records a cleanup handler with owner/description metadata;
`resource-owner` binds an ownership identity to a Scope, and
`with-resource-owner` / `own-resource-in-current-owner` route reversible
registrations to that Scope. Execution `fiber` is reserved for concurrency and
cancellation, while `effect` is the declarative controlled-operation model.
Plugin lifecycles bind a `:plugin` resource owner over the plugin scope, so
service definitions, event listeners, tool definitions/handlers/permissions,
provider definitions, prompt sections, skills, and scoped contributions all
register cleanup resources through the same ownership path. A scoped
registration whose target scope differs from the active owner scope is owned by
both scopes via the same idempotent resource. `plugin-stop` performs only
plugin-specific diagnostics and slot clearing; resources, gateways, managers,
services, listeners, tools, permissions, and registry entries registered by a
plugin are disposed by its scope. `plugin-info-owned-resources`,
`kernel-plugin-owned-resources`, and `plugin-transaction-owned-resources` expose
detached resource summaries in runtime, control, and management plugin and
transaction reports.

Plugin descriptors (`plugin.sexp` or built-in catalog manifests) use manifest
schema version `2`: plugin ID, version and Kernel compatibility bounds,
required/optional dependencies (with version bounds), lifecycle entry points,
provided/consumed services and published/subscribed events, configuration
requirements, capabilities, permissions, and metadata. The reader is safe and
bounded, rejects legacy manifest fields and unknown keys, validates
compatibility, permissions, and duplicate IDs, and never evaluates code.
Plugin discovery scans immediate subdirectories for `plugin.sexp`; runtime
loading delegates to ASDF and then invokes the declared factory only after
validation. `ailh-kernel:define-plugin` provides a side-effect-free declarative
DSL that expands descriptor clauses into the same manifest-v2 descriptor and
factory/class binding; validation and lifecycle operations still run through
the Plugin Manager.

### Plugin manager and lifecycle (R2)

`ailh-kernel`'s `plugin-manager` is the single authority for plugin lifecycle
transitions. It implements the explicit operations Discover, Register,
Resolve, Initialize, Activate, Deactivate, Stop, Unload, Restart, Replace, and
Recover over the unified state machine Discovered → Registered → Resolved →
Initialized → Activated → Deactivating → Stopped → Unloaded, with Failed
reachable from any lifecycle stage. Invalid transitions signal structured
conditions; state history and lifecycle events are observable.

Manifest lifecycle entry points dispatch through the unified hook resolver,
including `:health` checks and declared `:migrate` hooks during controlled
upgrades. Health changes emit `:plugin/health-changed`, and successful
transactional replacements emit `:plugin/replaced` alongside the transaction
audit record.

Dependency resolution validates required dependencies, version bounds, Kernel
compatibility, and required services before initialization/activation, detects
cycles, and produces deterministic ordering. Kernel startup activates
dependencies first; stopping and deactivation are dependency-aware and reject
a plugin with active dependents unless dependents are stopped first. Shutdown
supports bounded timeouts through `ailh-platform`; shutdown-stop failures roll
back the plugin to its active state and emit a failure observation while
callers apply policy-driven resource cleanup. Failed
initialization/activation/unload isolates the failure, cleans plugin-owned
scopes, and leaves other plugins usable; `plugin-manager-recover` and
transactional replacement provide controlled recovery. A blocked plugin with
unavailable required services remains Resolved with structured waiting
reasons; optional-service degradation stays Activated and is reported through
health plus degraded/recovered events.

`plugin-manager-deactivate` runs deactivate hooks, marks plugin-owned services
unavailable, cancels active owned event-handler fibers, drains/cancels
in-flight Effects, and disposes the plugin Scope so owning resources,
subscriptions, and listeners are released while the observed state moves to
`:deactivating`. Service resolution and event dispatch for the owning plugin are
already refused while the state is `:deactivating`, so deactivation hooks
cannot observe new plugin-owned work; a deactivate hook failure rolls the
plugin back to `:activated` with service and subscription access restored
without resource cleanup. `plugin-manager-stop` reuses the deactivation
transition before its final stop hook and scope disposal, keeping timeout
rollback behavior intact.

### Composition, profiles, and bundles (R4)

`ailh-boot` owns the RFC-0005 composition contracts while remaining
capability-free:

- **Models:** `bundle`/`bundle-registry`, `profile`/`profile-registry`,
  `composition-manager`, `composition`, `composition-plan`, and
  `composition-lock-manifest`. `define-bundle`/`define-profile` are thin
  declarative macros over `make-bundle`/`make-profile` and the manager
  registries.
- **Bundles:** versioned plugin/bundle references with constraints (`:version`,
  `:exact-version`, `:min-version`, `:max-version`, exclusive bounds,
  compatible-major, or operator expressions such as `>= 1.0.0`/`^2.0.0`),
  recursive resolution with duplicate/unknown/version/cycle validation,
  deterministic resolution order and digests, configuration layers, and
  reproducibility from resolved versions.
- **Composition resolution:** profile `:extends` inheritance, recursive bundle
  plugin selection, dependency auto-resolution and cycle/missing/version
  conflict detection, core/external catalog conflict checks, deterministic
  topological activation order with lexical tie-breaking, and plugin-tree
  composition through the shared `compose-bootstrap-plugin-tree`.
- **Configuration:** five fixed precedence tiers are represented as ordered
  `composition-configuration-layer` instances (priorities 0/1000/2000/3000/4000):
  Plugin Defaults, Bundle Configuration (including bundle plugin rows), Profile
  Configuration, Environment Configuration, and Explicit Runtime Overrides.
  Deep merging preserves higher-priority keys; secrets remain references and
  lock manifests store configuration fingerprints rather than values.
- **Lock manifests:** schema version 1 contains profile metadata, resolved
  bundles and exact plugin versions, dependencies, configuration layer
  descriptors/fingerprints, compatibility/environment metadata, governance
  report/fingerprint, and a deterministic top-level digest; safe S-expression
  write/read helpers preserve the digest on round-trip.
- **Governance:** plugin/bundle allowlists and denylists, approved plugin
  version constraints, required capabilities/permissions, environment
  restrictions, plugin configuration key permissions, and fail-closed runtime
  activation approval hooks are evaluated before a composition can be
  activated; lock manifests record the policy fingerprint and report.
- **Lifecycle and switching:** `activate-composition`, `deactivate-composition`,
  `composition-diff`, `plan-profile-switch`, and `switch-profile` perform
  lifecycle transitions through the kernel plugin manager. Profile switching
  diffs shared/added/removed plugins, computes dependency-safe add/remove
  order, refuses to terminate active executions for removed plugins unless
  explicitly allowed, preserves shared plugins, and rolls back unloads/loads
  on failure while recording history on the bootstrap host. Deactivation
  unloads active plugins in reverse dependency order.
- **Integration:** `ailh-services` exposes canonical profile-file loading and
  `runtime-config-from-composition` to consume resolved effective
  configuration without reverse dependency on `ailh-boot` internals;
  `ailh-boot` remains the composition owner and `ailh-management` is narrowed
  to plugin management. Host composition passes the composed runtime plugin
  tree into `activate-composition`.

### Host/application convergence (R5)

`ailh-runtime` is deleted and its runtime configuration, runtime reports,
profile-file facade, time context, and health helpers are folded into
`ailh-services`. `ailh-management` is narrowed to plugin-store management
conditions and descriptors. `ailh-boot` owns the Composition Manager and
bootstrap host state with no legacy profile model or separate host tree slots.
CLI, control, ACP/SDK, and Emacs adapters consume the new Composition, Plugin,
and Service contracts; inspect/control snapshots expose composition, plan, lock
manifest, and effective services. Example profiles use the canonical
`:version`/`:configuration`/`:bundles`/`:plugins` format.

### Phase 2 contract design (R6)

The Phase 2 service, event, effect, domain, and module contracts are frozen in
[Phase 2 contracts](phase-2-contracts.md) and ADR D40–D45:

- RFC-0007 defines `:run-manager` as the sole Run lifecycle authority over the
  `created → queued → starting → running ↔ waiting → finalizing` state machine,
  terminal outcomes (`completed`, `failed`, `cancelled`, `timed-out`),
  replaceable `:agent-loop`, Run events, Scope/cancellation cleanup, and bounded
  limits; it replaces the baseline Agent registry Run state.
- RFC-0010 freezes Session (`ailh-session`), Workspace (`ailh-workspace`), Task
  (`ailh-task`), and Artifact (`ailh-content`) as independent L2 domains with
  stable-ID links; Artifact stays in `ailh-content` and no `ailh-artifact`
  package is added.
- RFC-0006/0009 route model requests, tool calls, context snapshots, and Agent
  Runtime operations through `:model-gateway`, `:context-controller`,
  `:tool-executor`, and Effect contracts; providers remain replaceable plugins.
- RFC-0023 owns identity/authorization/auth-capability/Trust/Tenant and the
  Security Manager coordination entry point; RFC-0012/0030 consume those
  decisions for Execution Service backend selection/state and `ailh-isolation`
  provider enforcement with canonical isolation levels 0–4 (no parallel
  authorization/capability engine).
- RFC-0007 owns Run/Step lifecycle and `:run-manager`; RFC-0009 owns immutable
  Agent Definitions (`:agent-registry`), Context, default Agent Loop, and
  Handoff; no mutable Agent Instance/Agent State or persistent Turn entity.
- RFC-0015/0028 separate durable persistence/event-store/outbox/checkpoint
  storage from semantic recovery/undo orchestration and revalidate security on
  restore.
- RFC-0021/0022 route workflow activities, tool execution, and skill guidance
  through service/effect contracts with Scope ownership and explicit
  idempotency/reconciliation semantics.

Implementation status: M37 implements RFC-0007/0009/0010 (`ailh-agent-runtime`,
`:core/run-manager`, RFC-0009 Agent Definition registry API/DSL and Context
Snapshot, `ailh-workspace`, `ailh-task`, and `:artifact-service` plus RFC
runtime/domain event contracts). RFC-0006 message/request/response/stream/error/
capability alignment plus request context, deterministic middleware, model
router/aliases, health/circuit breaker, bounded idempotent retry/fallback,
provider access policy, redaction, and token/cost accounting are complete with
focused contract tests and the [RFC-0006 gap matrix](rfc-0006-gap-matrix.md);
the `:model/complete`/`:model/stream-open` Effect boundary is aligned with
`:core/model-gateway` handler registration/cleanup and Agent Runtime/MCP
sampling routed through the Kernel Effect pipeline; model lifecycle events now
flow through the Event System with redacted audit/usage/cost payloads,
observability aggregation, and persistence/outbox codecs. Multimodal
conversion metadata/media-fetch limits remain pending; the remaining Phase 2
contracts (execution/isolation, persistence/recovery, workflow/tool/skill
adaptation) are tracked in [Roadmap](roadmap.md) M37–M48. M48A completes the
RFC-0021 workflow/planning/durable-execution convergence: `:workflow-service`
v1.0 and the guarded `:workflow/activity-dispatch` Effect boundary are served
by `:core/workflow`, with planning/state/recovery/approval/wait/DSL/parser
contracts and focused `:ailh-workflow` tests. M48 completes the RFC-0022
skills/tool discovery/marketplace convergence: `:tool-provider-registry` is
provided by `:core/tool-registry`, `ailh-skills` implements versioned skill
lifecycle/discovery/selection/contexts, capability composition/locks, DSL,
marketplace publisher trust/HMAC-SHA256 signing/integrity/revocation/quality
metadata, and guarded package install/update/uninstall with fail-closed
authorization/approval and no package code execution; focused
`:ailh-tools`/`:ailh-orchestration` RFC-0022 tests cover the contracts.

### Kernel execution model (R1)

`ailh-kernel` exposes the stable execution model and `ailh-platform` provides
the default scheduling/cancellation implementation:

- **Fiber and Supervisor:** `make-fiber` creates a managed `fiber` with
  `fiber-context`, `fiber-scope`, `fiber-cancellation-token`, parent/child
  links, execution metadata, and terminal status (`:created`, `:running`,
  `:completed`, `:failed`, `:cancelled`). `fiber-start`, `fiber-join`,
  `fiber-cancel`, `fiber-status`, and `fiber-execution-metadata` form the
  control surface. `fiber-supervisor` observes managed fibers, records failure
  reports through `fiber-supervisor-report-failure`, exposes
  `fiber-supervisor-failures`, and can cancel children with
  `fiber-supervisor-cancel` or wait under a deadline with
  `fiber-supervisor-wait`. Completed fibers leave the supervisor's active
  registry; `kernel-stop` cancels and drains remaining fibers under the same
  bounded shutdown timeout used for plugin stop and scope cleanup. Kernels
  create a default supervisor accessible via `kernel-fiber-supervisor`, and
  fibers created under a kernel attach to it unless an explicit supervisor is
  supplied. Supervisor failure history is bounded by
  `fiber-supervisor-failure-limit` (default 100) and can be cleared with
  `fiber-supervisor-clear-failures`. Cancelling a fiber's execution Scope
  cancels the fiber, and `current-context` is bound inside each fiber
  execution.
- **Platform default:** `ailh-platform` provides `platform-fiber`,
  `make-platform-fiber`, `platform-fiber-start`/`join`/`cancel`, and
  cancellation tokens with `cancellation-token-parent`,
  `cancellation-token-children`, and `cancellation-token-register-callback`.
  Cancelling a token propagates to descendants; the scheduler accepts a
  cancellation token and records cancelled scheduler tasks. `ailh-platform`
  owns threads, timers, and cancellation mechanics; the kernel owns Context,
  Scope, supervision, and lifecycle policy.
- **Structured Context:** `context` carries `context-id`, `context-runtime-id`,
  `context-execution-id`, parent, `context-plugin-id`, `context-active-scope`,
  `context-cancellation-token`, trace/correlation metadata, and
  `context-diagnostics-sink`. Child contexts inherit execution metadata and
  link cancellation tokens unless isolated; contexts never store arbitrary
  key/value dependency injection entries. `with-context` and managed Fiber
  execution bind `current-context` for nested Event/Effect submission.
- **Scopes and resources:** `scope` has a unique `scope-id`, lifecycle status
  (`scope-status`: `:active`, `:closing`, `:closed`), parent/child links,
  `scope-cancellation-token` propagated from parent scopes, contribution
  records, and reverse-order `scope-resource` cleanup handlers. Cleanup failures
  are isolated and reported deterministically. `scope-dispose` accepts a
  shared `:timeout`; unresponsive or skipped cleanup operations are reported as
  `scope-cleanup-timeout` errors while the Scope is still marked closed.
- **Controlled Effect pipeline:** `make-effect` constructs a declarative
  `effect` (type, payload, context, scope, cancellation token, deadline, audit
  metadata) without executing it. `effect-pipeline` resolves context (explicit,
  Effect, `current-context`/Fiber, or Kernel fallback), inherits the active
  Scope when none is declared, rejects disposed Context/Scope and Effects whose
  owning plugin is not activated, checks cancellation and deadline, evaluates
  policy/authorization hooks, resolves a registered `effect-handler`, executes
  it with `current-context` and `current-effect-cancellation-token` bound, and
  records an `effect-result` plus audit/trace record with the effective owning
  plugin and terminal status. `effect-pipeline-active-effects` /
  `effect-pipeline-active-effect-count` expose in-flight ownership by plugin or
  Scope; `effect-pipeline-cancel` and `effect-pipeline-drain` cancel and wait
  under a timeout, and plugin stop/kernel stop drain active plugin Effects
  before resource closure. Handlers declare identity, owner, required
  capabilities, execution requirements, result/error semantics, and resource
  ownership; duplicate types signal `effect-handler-conflict` unless
  `:replace t` is explicit, and registrations can be owned by a Scope or
  `effect-pipeline-unregister-handler`. Reserve `:service/call`,
  `:event/publish`, and `:tool/execute` handler contracts are created with
  `make-service-call-effect`, `make-event-publish-effect`, and
  `make-tool-execution-effect`, each accepting `:side-effect` (`:pure` or
  default `:external`); `submit-effect` is the only execution path. Effect
  handlers declare a validated `:retry-policy` (`:retryable-p`,
  `:idempotent-p`, `:max-attempts`, `:backoff-seconds`);
  `effect-retry-eligible-p` only permits retry for explicitly retryable
  handlers and either `:pure` Effects or explicitly idempotent handlers.
  `submit-effects-in-sequence` and `submit-effects-in-parallel` compose
  submissions through the same guarded pipeline, with ordered results and
  timeout cancellation for parallel batches. Pipeline audit history is bounded
  by `:audit-limit` (default 1000), tracks `effect-pipeline-audit-dropped-count`,
  records audit sink failures in `effect-pipeline-audit-sink-errors` and
  diagnostics instead of swallowing them, and can be cleared with
  `effect-pipeline-clear-audit`. Every kernel owns a pipeline accessible via
  `kernel-effect-pipeline`.
- **Event and service edge semantics:** Event listeners accept an optional
  per-listener `:timeout`; a slow handler fails with `event-handler-timeout`
  (recorded in the event context and reported through diagnostics) without
  crossing the timeout boundary. Event Bus registration, listener snapshots,
  active async contexts, and cancellation/wait bookkeeping are synchronized
  without invoking user handlers while holding the bus lock; subscribing and
  unregistering are safe concurrently with dispatch, and async contexts remain
  tracked as pending events until joined or cancelled. `service-registry-unregister`
  returns `(values removed-p impact-report)` using
  `service-registry-consumer-impact`; optional `:check-dependents t` signals
  `service-has-dependents` when dependent consumers exist unless `:force t` is
  explicit. The default `:check-dependents nil` preserves existing lifecycle
  and rollback paths while still returning the impact report.
- **Kernel observability and bounded history:** `make-kernel :history-limit`
  (default 100, NIL disables truncation) bounds kernel failure, observer error,
  transaction, cleanup failure, and supervisor failure histories. Cleanup
  failures from plugin Scope disposal are recorded through
  `kernel-cleanup-failures` and emitted as error diagnostics;
  `kernel-clear-observer-errors`, `kernel-clear-transactions`,
  `kernel-clear-cleanup-failures`, and `kernel-clear-history` clear retained
  history. `make-kernel-snapshot` captures detached active fiber summaries,
  in-flight Effects, pending async Events, cleanup failures, supervisor
  failures, observer errors, and a supervisor summary; `describe-kernel`
  prints these counts alongside plugin state.
- **Governance and fatal failure escalation:** `make-kernel :authorize` installs
  an optional single governance hook (default allow-all) evaluated through
  `kernel-authorize` at plugin load/instantiate/register/activate/restart/
  recover/replace, Scope resource/contribution acquisition, Service Registry
  lifecycle mutations, Event Bus publish/subscribe, Effect submission
  (`:effect/execute`), and pre-load catalog paths.
  Denials signal `kernel-governance-denied`; existing component-level
  authorizers remain additive. Fatal consistency failures are recorded as
  `kernel-failure` through `kernel-report-failure`, surfaced by
  `kernel-failures`, and delivered to the optional host `:on-failure` callback;
  the host owns Runtime shutdown (no Kernel Runtime Manager). The bootstrap
  host wires that callback to controlled shutdown: it stops the plugin tree,
  disposes host services, records a `:bootstrap/kernel-failure` diagnostic, and
  marks the host `:failed`, preserving any pre-existing Kernel failure callback.
  `kernel-start` / `kernel-stop` and per-plugin lifecycle operations are
  serialized with reentrant locks; `kernel-stop` failure and unrecoverable
  service reconciliation failures escalate to the host callback.
- **Upper-layer adoption (K10–K12):** `context-kernel` resolves the Kernel
  associated with a Context through the service registry and is the public
  bridge used by tools, agents, LLM requests, orchestration, workflow, and
  control to reach `kernel-fiber-supervisor` without adding dependencies to
  `ailh-kernel`. Tool execution runs the existing guarded pipeline first and
  then submits a `:tool/execute` Effect through a plugin/Scope-owned handler;
  Effect outcomes map back to existing tool conditions, side-effect-free tools
  map to `:pure`, and no `:effect-pipeline` means the legacy direct-call path.
  Agent model/parallel-tool steps, LLM gateway requests, orchestration
  scheduler/coordination/subagent callbacks, workflow parallel activities, and
  control host runs execute in managed Kernel Fibers with Context/Scope/
  cancellation/telemetry propagation. Telemetry precedence, function-token
  streaming cancellation, non-threading fallbacks, and subagent/registry
  resource ownership escaping transient Fiber scopes are preserved. See
  [Kernel conformance](kernel-conformance.md) and ADR D55.

### Model gateway and providers

`ailh-llm` owns provider-neutral message IR, content blocks, request/response
validation, stream events, tool-call normalization, provider capability
catalogs, routing/aliases, provider health and circuit breaking, access policy,
sensitive-data redaction, routing/fallback, retry/timeout/cancellation,
idempotency/uncertain execution, deterministic middleware, token/cost
accounting, and provider registry contracts. The built-in `:core/model-gateway`
plugin publishes `:model-gateway` and `:provider-registry`.

The default model middleware chain is deterministic by priority: request
validation, provider access policy, token estimation, budget enforcement, and
telemetry annotation. Request metadata/extensions can propagate request,
correlation, trace/span, agent/run/task/runtime/session ids, deadline, and
idempotency keys into `model-request-context`; explicit contexts retain
precedence. `model-router` resolves model aliases and applies routing policies
and constraints; `provider-health-registry`/`circuit-breaker` gates dispatch
and supports half-open recovery. Retrying timeout/transport failures requires
an idempotency key or provider idempotency support; otherwise the request is
marked with uncertain-execution metadata. Diagnostics and access-policy errors
redact sensitive values.

Context convenience APIs (`context-model-gateway`, `complete-with-context`,
`stream-with-context`, and the agent-loop model call path) require the gateway
installed by the runtime or `:core/model-gateway` plugin; a missing gateway
signals `model-gateway-missing` instead of constructing a default. Standalone
callers create and install a gateway explicitly with
`install-default-model-gateway` or `install-model-gateway`.

Concrete providers live in `ailh-llm-providers` as provider plugins
(`:provider/deepseek`, `:provider/openai-compatible`, `:provider/anthropic`,
`:provider/gemini`). Credential resolution is
an optional `:credential-provider` service served by the built-in
`:core/credential-provider` plugin; provider plugins resolve it through the
service registry and fall back to an environment credential provider when the
service is absent. Credentials are resolved only from environment or secret
references, providers normalize HTTP/SSE failures, and never leak secrets into
diagnostics, events, or session artifacts. Provider
routing aliases, capability requirements, fallback targets, and middleware are
resolved from effective plugin-row/runtime configuration.

### Guarded tools, built-ins, and integrations

`ailh-tools` separates tool definition from execution. Every tool call passes
through validation, permission/approval checks, sandbox policy, argument
coercion, execution, output bounds, audit, and cancellation through the
centralized guarded pipeline. `:core/tool-registry` and `:core/tool-executor`
publish scope-aware registry and executor services. Optional
`:tool-approval-provider` and `:question-provider` services publish
fail-closed interaction providers through `:provider/tool-approval-provider`
and `:provider/question-provider`; the pipeline resolves scoped/agent-context
overrides before executor hooks or fail-closed defaults, and control hosts
publish per-agent scoped provider overrides instead of mutating shared tool
executors. Control-host registration gives scope-less agents a dedicated
scope/context service-registry overlay and fails closed when an agent already
has a scope without a service-registry overlay. `tool-executor-set-approval-hook`
and `tool-executor-set-question-hook` are standalone/embedding helpers only;
runtime and plugin paths must not call them, and the All-Plugin compliance
guard rejects such mutation calls.

`ailh-builtins` provides first-party filesystem, search, shell, web, image,
artifact, and user-question tools through `:core/builtin-tools`; web behavior
is configured through plugin-row configuration and the injectable transport
boundary. `ailh-integrations` provides MCP and LSP support via `:core/mcp` and
`:core/lsp`, owning manager lifecycle, server isolation, scoped tool/
instruction contributions, health, bounded I/O, and cleanup.

### Agent runtime and context

`ailh-agent-runtime` implements event-sourced conversations/traces, hooks,
controls, bounded model/tool loops, the default `:core/agent-loop` plugin,
RFC-0009 immutable Agent Definition registry/DSL and `:core/agent-registry`
plugin, RFC-0007 canonical Run model/Run Manager and `:core/run-manager`
plugin, and handoff transfer orchestration with optional `:agent-handoff`
security authorization through `ailh-security` (`handoff-validate`,
`handoff-accept`, and `handoff-start` re-authorize when a security pipeline is
available, and deny cross-tenant handoffs without explicit authorization). There is no mutable Agent
Instance/Agent State: every Run owns a Context, Scope, cancellation token, and
effective limits, and lifecycle events are published through registered event
contracts. Conversations are always backed by a session log (standalone
conversations create an internal log) and derive model-visible messages from
message events. `ailh-agent-protocol` defines the stable consumer-facing
protocol surface. Legacy `ailh-agent`/`ailh-agent-lifecycle` systems and the
`:agent-manager` service contract were removed in M37A; runtime consumers use
`:agent-registry`, `:agent-loop`, `:run-manager`, and `ailh-agent-runtime`
public APIs. Runtime agent creation resolves `:agent-loop` through the service
contract and fails closed when it is absent.

`ailh-context` and `ailh-context-bridge` provide prompt sections, workspace
instructions, token budgets, context compaction/spill, artifact event bridging,
immutable Context Snapshot/segment/source/provenance models, and the
`:core/context` governor with run-level `prepare-run-context`/`compact-run-context`
contract methods. Agent execution resolves model, tool, context,
security, and persistence services through the kernel rather than concrete
classes; budget, step, token, time, and output limits are enforced explicitly
(profile compatibility may retain the legacy `:max-turns` key mapped to step
limits until migration).

### Sessions, persistence, and recovery

`ailh-session` owns the RFC-0010 Session aggregate lifecycle/relationships,
session model/log, projections, search, replay, fork, export, composition
recording, snapshot/checkpoint integration, and durable memory/file backends.
`ailh-workspace` owns Workspace identity/lifecycle/ownership/resource
references/retention/access policy through `:core/workspace`; `ailh-task` owns
Task identity/dependency DAG/lifecycle/completion criteria/retry and Run/Artifact
references through `:core/task`; `ailh-content` owns Artifact
identity/version/provenance/retention and `:artifact-service` over the content
store. `ailh-persistence` owns persistence protocols, codecs, schema/migration
support, the durable outbox dispatcher, and backend contracts. `:core/session`
and `:core/persistence` publish protected session-persistence/persistence
services and resolve backend provider plugins through profile rows. RFC-0010
domain events (`:session/*`, `:workspace/*`, `:task/*`, `:artifact/*`) are
registered in the bootstrap event catalog. Owning domains register their own
event payload and aggregate snapshot codecs (`session-state`, `workspace-state`,
`task-state`, `artifact-state`, `security-audit-record`, plus agent runtime,
orchestration, and workflow codecs) through the persistence codec registry; the
outbox dispatcher claims destination-filtered records, invokes an injected
delivery handler, records idempotent publication, and marks uncertain outcomes
for reconciliation.

PostgreSQL is the initial default backend provider for the persistence
service (`:provider/persistence-postgres`) and is replaceable through
profile-selected provider plugins; it is not a Kernel dependency. SQLite is an
optional relational adapter (`:provider/persistence-sqlite`); neither provider
is a Kernel dependency:
`ailh-persistence-sql` owns the shared SQL store substrate and backend driver
protocol without importing database drivers, while the provider packages own
native libpq/libsqlite3 FFI connectors behind the RFC-0015 persistence
protocols. Domain and capability modules depend only on persistence protocols
and never connect to PostgreSQL/SQLite directly or import database drivers.
Default profiles still use the in-memory provider; select a relational provider
by replacing `:provider/persistence-memory` in a profile/patch with explicit
connection configuration. The in-memory Event Bus is not a durable event source:
durable events are persisted and delivered by event-store/outbox core
plugin services, then optionally dispatched through the Event System.

Durable session metadata records effective plugin composition and is
validated on replay/fork/export/import. Runtime leases/epochs and
recovery scans coordinate crash recovery; external side effects with unknown
outcomes enter reconciliation rather than speculative re-execution.

### Skills, workflows, orchestration, and subagents

`ailh-skills` owns skill definitions/registries, deterministic selection,
`skill.sexp` loading, layered catalogs, prompt rendering, and lazy tool
binding through `:core/skills`. `ailh-workflow` owns sequential and versioned
DAG workflows, unified RFC-0021 definitions/state machines, deterministic
planning and plan revisions, durable service/activity `:workflow/activity-dispatch`
Effect dispatch, approvals, timers/signals, retries/budgets/compensation,
leases/checkpoints/recovery, Task adaptation, declarative DSL, safe output
parsers, and durable state/events/projections through `:core/workflow`, which
provides `:workflow-registry` and `:workflow-service`.
`ailh-orchestration` owns task DAGs, task plans/assignments/resource
requirements, message protocol/routing/delivery/ordering/dead-letter/retry/
deduplication, coordination plan/run API and strategies, supervisor
restart/backoff/stuck/health policies, hierarchical budgets, capability
delegation and tenant-isolated fail-closed selection, recovery restarts,
descriptor/registry APIs and declarative group DSL, durable records/codecs/
projections, and `:core/orchestration-scheduler`/`:core/subagent-manager`
plugins. `ailh-orchestration` schedules RFC-0010 Tasks through `:task-service`
and executes Agent Runs through RFC-0007 `:run-manager`; `ailh-task` remains the
sole Task state authority and `ailh-workflow` owns durable workflow execution
without depending on `ailh-orchestration`. The core `ailh-orchestration-runtime` package
implements the `:core/orchestration` product runtime, tools, and projections
behind the stable `ailh-orchestration-runtime-protocol` generic-function
interface. All orchestration services resolve skills, workflow,
agent, model, security, and tool services through the kernel. The subagent
manager resolves the required `:agent-loop` service to build and run subagent
runtimes, derives strict isolated run scopes/contexts through the kernel
isolation primitives, and creates scoped tool/provider registries through
`tool-registry-for-scope`/`provider-registry-for-scope` so custom registry
implementations remain effective. Control hosts resolve
`:orchestration-runtime` through the host service resolver or a registered
kernel service registry; the context service registry is the final
service-only fallback for standalone hosts, with no context-key binding.

### Security, execution, observability, and persistence boundaries

`:core/security-manager` publishes the protected canonical services
`:security-manager`, `:security-policy`, `:capability-service`,
`:approval-service`, `:audit-service`, and `:security-pipeline`; the former
compatibility aliases (`:policy-service`, `:policy`, `:capability-token`,
`:approval`, `:security-audit`) are removed and not registered. `:core/execution-usage-ledger`
records backend usage; `:core/execution-service` provides the guarded execution
entry point; `:core/execution` and `:provider/execution-*` plugins provide
execution backends. Security decisions precede execution; execution adapters
never authorize themselves or expand capabilities.

`SECURITY-PIPELINE-SERVICE` is the centralized pipeline provider owned by
`:core/security-manager` (and attached to the security manager for standalone
manager-owned fallback) implementing the RFC-0023 authorization/Security Manager
coordination entry point; execution isolation consumes its decisions (RFC-0012)
and governance controls remain RFC-0024. It injects the security manager, event
bus, audit sink, and configured governance/approval defaults. Workflow approval, execution
authorization, tool boundary, and tool executor entry points resolve the
pipeline through `security-pipeline-service-for-context`,
`security-decision-pipeline-for-context`, or the `:security-pipeline` service
instead of assembling pipelines directly; `:core/execution-service` and
`:core/tool-executor` declare `:security-pipeline` as a required service
injection. `make-security-decision-pipeline` remains the explicit standalone
embedding constructor inside `ailh-security` and is guarded by the All-Plugin
direct-constructor compliance allowlist.

`SECURITY-MANAGER` is an explicit capability: `context-security-manager`,
`security-decision-pipeline-for-context`, tool pipelines, and execution services
fail closed with `security-manager-missing` when no manager or pipeline service
is installed or injected. Default manager construction is limited to the
explicit `default-security-manager` / `install-default-security-manager`
standalone helpers and test fixtures. Security audit data is redacted at
record construction and persisted audit facts can be appended to the
hash-chained `security-audit-log` (`make-security-audit-log`,
`security-audit-log-append`, `security-audit-log-sink`,
`security-audit-log-verify`), which exposes no update/delete/clear API;
`security-audit-record-trace-data` and
`security-decision-result-trace-data` project normalized trace fields without
secrets.

`:core/observability` publishes observability hooks and event/span/metric
integration through `ailh-observability` and `ailh-telemetry`. OTLP exporters,
provenance/cost hooks, and session-event integration remain decoupled from
capability modules. Observability failures do not alter execution or session
durability; secrets and raw prompts are redacted according to policy.

`ailh-application`, `ailh-services`, `ailh-management`, `ailh-protocols`, and
`ailh-control` provide layered application services, profile/plugin
management, control protocol, wire/JSON-RPC codecs, ACP/SDK servers, and
headless CLI/TUI/Emacs integration. Entrypoints resolve the bootstrap host and
host services; missing required services fail closed. Control hosts treat
agents as host-owned runtime objects: agent creation requires an explicit
`:agent-factory` supplied by host composition/runtime services, and the
control layer does not construct agent/tool capability components itself.
`make-control-host` likewise requires explicit `:plane`, `:session-backend`,
and `:context` collaborators; standalone tests supply fresh collaborators
explicitly instead of relying on constructor defaults. Control host interaction
providers are scoped registry services: scope-less agents receive a dedicated
per-agent scope/context registry overlay via
`control-host-ensure-agent-scope`, scoped agents are constructed with
`make-control-host-agent-scope`, agents with an existing scoped registry receive
local service overrides, and agents with a scope lacking a service registry
fail closed without mutating shared executor hooks.

### Reference plugin

`ailh-plugin-hello` (`examples/plugins/hello/`) is the reference extension
plugin. It demonstrates `plugin.sexp` descriptor metadata, declarative
configuration, lifecycle hooks, context/service contributions, scoped effects,
typed event handling, health reporting, and reversible cleanup.

## 6. Boundaries and non-goals

- The kernel stays capability-free; agents, LLM providers, tools, sessions,
  workflows, and application concerns are plugin services.
- The bootstrap/application host composes profiles, resolves compositions,
  orchestrates Runtime instance lifecycle (start/drain/stop/shutdown), and
  boots the plugin tree; it does not implement domain capabilities. Runtime
  instance lifecycle is not a Kernel component; runtime leases/fencing,
  worker registry, and scheduler recovery are `ailh-operations`/`ailh-persistence`
  plugin capabilities, not Kernel primitives.
- Components communicate through versioned service contracts, scoped context,
  event protocols, and explicit interfaces. There is no global mutable runtime
  registry or fixed composition root for replaceable capabilities.
- Native Lisp plugins are trusted code; untrusted or external code runs in
  isolated execution backends with explicit permissions, approval, timeouts,
  output bounds, and cleanup.
- The initial deployment is a single-process Modular Monolith implementation
  hosting the bootstrap host and plugin tree; external workers and relational
  persistence backends are optional deployments, not requirements for core
  operation.
- Cross-session memory/knowledge (RFC-0013, `ailh-memory`) and Lisp-native
  DSL authoring (RFC-0014, `ailh-dsl`) are implemented and Refactored.
  Governance/oversight extensions (RFC-0024) and later workbench
  policy-simulation/delegation-graph items (`ailh-identity` implements the
  RFC-0023 identity/tenant/credential-reference/delegation/trust/federation
  substrate; RFC-0023 is Refactored for the 0.6.0 identity/trust scope),
  capability discovery (RFC-0029), recursive inference (RFC-0027),
  checkpoint/undo/recovery (RFC-0028), image lifecycle, development
  environment, evaluation/workbench/simulation, operations/HA, and
  self-modification/runtime isolation
  (RFC-0016/RFC-0017/RFC-0018/RFC-0019/RFC-0020/RFC-0025/RFC-0026/RFC-0030)
  remain future modules mapped in the [Future RFC Module Map](future-module-map.md).
  The RFC-0002–0005/0008 baseline and M37 RFC-0007/0009/0010 agent/domain
  modules are implemented; RFC-0006 message/stream/response/error/capability
  contracts are aligned per [RFC-0006 gap matrix](rfc-0006-gap-matrix.md), while
  the model Effect boundary, multimodal conversion/media-fetch limits, and
  remaining Phase 2 contracts remain partial per [Roadmap](roadmap.md).

## 7. Development entry points

- Build/test: `./scripts/run-tests.sh`, `./scripts/check-acceptance.sh`,
  `./scripts/check-emacs.sh`, `./scripts/bench.sh`,
  `./scripts/check-all-plugin-boundaries.sh`, `./scripts/check-docs.sh`, and
  `./scripts/check.sh`.
- Package/architecture guards: `./scripts/check-package-dependencies.sh`,
  `./scripts/check-all-plugin-boundaries.sh`, and
  `t/architecture/` compliance suites.
- Usage: [User guide](user-guide.md), [Configuration](configuration.md), and
  [Examples](../examples/README.md).
- Contributing: [Developer guide](developer-guide.md),
  [Core plugin template](core-plugin-template.md), and
  [CONTRIBUTING.md](../CONTRIBUTING.md).
