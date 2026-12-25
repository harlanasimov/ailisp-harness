# Architecture

Current architecture reference for AILisp Harness (Common Lisp/SBCL). This
document describes the All-Plugin runtime model, package ownership, dependency
boundaries, service contracts, and subsystem responsibilities. Design
proposals and protocol specifications live in the [RFC index](rfcs/README.md)
and [RFC glossary](rfcs/glossary.md); usage and profile syntax live in the
[User guide](user-guide.md) and [Configuration](configuration.md).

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
| Bootstrap host | `ailh-boot` | Non-plugin host that creates the kernel/context/plugin catalog, resolves layered profiles/bundles/patches into an effective plugin tree, boots and shuts down the tree, and launches UI/protocol modes |
| Kernel and platform | `ailh-kernel`, `ailh-platform`, `ailh-foundation`/`ailh-config` | Non-plugin primitives for context, services, events, effects, scopes, lifecycle, introspection, safe configuration, transport, and platform adaptation |
| Protocol/service-definition libraries | `ailh-agent-protocol`, protocol modules, `ailh-definition-registry`, `ailh-event-catalog`, `ailh-ir` | Non-plugin versioned interfaces, generic functions, event names, value objects, conditions, and shared contracts |
| Built-in core plugins | `:core/*` plugin rows in capability modules | Replaceable product capabilities published and consumed through kernel service contracts |
| Extension plugins | `:provider/*`, MCP/LSP integrations, external `plugin.sexp` descriptors | Alternate providers and optional capabilities using the same kernel plugin lifecycle |
| Host-launched modes | Headless CLI, TUI, control, ACP, SDK, Emacs, Web/HTTP modes | Consumers resolving host/application services and protocol adapters |

Key runtime rules:

1. Production runtime composition uses a profile `:plugin-bundles` and
   `:plugins` rows. Rows merge by `:id` and carry `:plugin`, `:config`,
   `:disabled`, `:replace`, and optional `:service-binding` fields.
2. Built-in core plugin catalogs provide descriptors and core bundles; active
   rows are authoritative and only referenced external descriptors are loaded
   from the per-user plugin store.
3. Plugin activation follows kernel service dependencies. Missing required
   services fail closed, and protected services (security, execution, approval,
   policy, session persistence, and execution/storage backends) require
   declared permissions plus explicit profile `:trusted-plugins` authorization
   for external providers.
4. Consumers depend on versioned service contracts and scoped kernel lookups,
   never on concrete core plugin classes. `runtime` and application services
   resolve the composed services rather than constructing replaceable
   capabilities directly.
5. Each plugin instance owns scoped resources and effects; stopping or
   replacing a plugin releases its contributions in reverse order and is
   idempotent.
6. Durable session metadata records effective plugin composition (plugin IDs,
   versions, service providers, and contract versions); replay, fork, export,
   and import validate or migrate that composition.

### Configuration and profile composition

Layered configuration is resolved by the shared `ailh-config` schema/layer
engine and the bootstrap host:

1. schema defaults and shipped composition;
2. `:extends` parent profile chain;
3. current profile;
4. profile-local `:patches`;
5. explicit CLI `--patch` overlays.

Profile composition fields are `:plugin-bundles`, `:disabled-plugin-bundles`,
`:trusted-plugins`, and `:plugins`. Runtime selection and safety keys such as
`:provider-id`, `:model`, workspace paths, sandbox/approval policy,
`:max-turns`, and timeout limits remain profile settings; capability settings
live in plugin-row `:config`. Secrets are references (environment variables or
secret providers), never literal profile values. Diagnostic/dump surfaces
redact schema-marked secrets and literal header/environment values while
runtime accessors retain real values.

## 3. Module ownership and dependency boundaries

Packages are the code-loading and implementation substrate. Active runtime capabilities are selected through plugin rows and service
contracts, not direct package wiring.

| Layer | Package | Source and system | Responsibility |
| --- | --- | --- | --- |
| L0 Platform and kernel | `ailh-kernel` | `src/kernel/`, `ailh-kernel.asd` | Capability-free kernel: context, service/event registries, plugin lifecycle, scopes, effects, protections, introspection |
| L0 Platform and kernel | `ailh-platform` | `src/kernel/platform/`, `ailh-platform.asd` | Injectable OS/runtime adapter and XDG/legacy user-directory resolution |
| L1 Shared contracts | `ailh-config` | `src/foundation/config/`, `ailh-foundation.asd` | Schema, safe S-expression reader, layered configuration, validation, and error attribution |
| L1 Shared contracts | `ailh-definition-registry` | `src/foundation/definition-registry/`, `ailh-foundation.asd` | Versioned definition descriptors and registry contracts |
| L1 Shared contracts | `ailh-event-catalog` | `src/foundation/event-catalog/`, `ailh-foundation.asd` | Typed event definitions, envelope encoding/decoding, and handler registration |
| L1 Shared contracts | `ailh-ir` | `src/foundation/ir/`, `ailh-foundation.asd` | Shared intermediate representation contracts |
| L1 Shared contracts | `ailh-json` | `src/foundation/json/`, `ailh-foundation.asd` | Shared JSON encoding/decoding primitives |
| L1 Shared contracts | `ailh-telemetry` | `src/foundation/telemetry/`, `ailh-foundation.asd` | Telemetry context, records, metrics, logs, and collector protocols |
| L1 Shared contracts | `ailh-transport` | `src/foundation/transport/`, `ailh-foundation.asd` | Bounded HTTP/SSE/transport, redaction, and external-I/O primitives |
| L2 Capability domain | `ailh-llm` | `src/llm/`, `ailh-llm.asd` | Provider-neutral Model Gateway, message IR, streaming, routing, middleware, token/cost accounting; `:core/model-gateway` |
| L2 Capability domain | `ailh-llm-providers` | `src/llm/providers/`, `ailh-llm-providers.asd` | Credential provider core plugin and concrete DeepSeek/OpenAI-compatible provider plugins (`:core/credential-provider`, `:provider/deepseek`, `:provider/openai-compatible`) |
| L2 Capability domain | `ailh-security` | `src/security/`, `ailh-security.asd` | Security principal/request, policies, capability lifecycle, approval/governance hooks, audit; `:core/security-manager` |
| L2 Capability domain | `ailh-execution-core` | `src/execution/core/`, `ailh-execution-core.asd` | Execution service/backend protocols, request/result models, quotas, and security boundary contracts |
| L2 Capability domain | `ailh-execution-adapters` | `src/execution/adapters/`, `ailh-execution-adapters.asd` | Advanced execution facade, local/terminal/browser/computer/worktree backend provider plugins, optional browser/computer-use adapter provider plugins; `:core/execution` |
| L2 Capability domain | `ailh-tools` | `src/tools/`, `ailh-tools.asd` | Tool validation, scope-aware registry, permissions/approval hooks, guarded execution pipeline, sandbox policy, optional interaction provider plugins; `:core/tool-registry`, `:core/tool-executor` |
| L2 Capability domain | `ailh-builtins` | `src/builtins/`, `ailh-builtins.asd` | Built-in filesystem/search/shell/web tools and web configuration; `:core/builtin-tools` |
| L2 Capability domain | `ailh-persistence` | `src/persistence/`, `ailh-persistence.asd` | Persistence protocols, codecs, migrations, snapshots, and backend contracts; `:core/persistence` |
| L2 Capability domain | `ailh-session` | `src/session/`, `ailh-session.asd` | Session model/log/projection/replay/fork/export, composition metadata, durable/memory backends; `:core/session` |
| L2 Capability domain | `ailh-content` | `src/content/`, `ailh-content.asd` | Content/artifact identity, stores, spill policy, and attachment contracts; `:core/content-store`, `:core/attachment-store` |
| L2 Capability domain | `ailh-agent-protocol` | `src/agent/protocol/`, `ailh-agent-protocol.asd` | Stable agent service/protocol contracts and delegation interfaces |
| L2 Capability domain | `ailh-agent` | `src/agent/`, `ailh-agent.asd` | Conversation/trace events, hooks/controls, bounded model/tool loop, turn/step state, protocol implementation; `:core/agent-loop` |
| L2 Capability domain | `ailh-agent-codec` | `src/agent/codec/`, `ailh-agent-codec.asd` | Agent event/session codec contracts |
| L2 Capability domain | `ailh-context` | `src/agent/context/`, `ailh-context.asd` | Prompt sections, scope-aware registry, workspace instructions, token budgets, compaction/spill policy, artifact event bridging |
| L2 Capability domain | `ailh-context-bridge` | `src/agent/context-bridge/`, `ailh-context-bridge.asd` | Session-log/event specializations and context governor controller; `:core/context` |
| L2 Capability domain | `ailh-agent-lifecycle` | `src/agent/lifecycle/`, `ailh-agent-lifecycle.asd` | Agent definitions/instances/runs, registry, manager, scheduling, pause/resume, checkpoints, recovery, per-instance scopes; `:core/agent-registry`, `:core/agent-manager` |
| L2 Capability domain | `ailh-orchestration` | `src/orchestration/`, `ailh-orchestration.asd` | Task DAG/planning/jobs, coordination strategies, managed/fork subagents, orchestration records; `:core/orchestration-scheduler`, `:core/subagent-manager` |
| L2 Capability domain | `ailh-orchestration-runtime-protocol` | `src/orchestration-runtime-protocol/`, `ailh-orchestration-runtime-protocol.asd` | Stable `:orchestration-runtime` service protocol and generic-function interface consumed by host/application layers |
| L2 Capability domain | `ailh-orchestration-runtime` | `src/orchestration-runtime/`, `ailh-orchestration-runtime.asd` | Core orchestration runtime implementation, product tools, workflow/subagent actions, and `:core/orchestration` plugin |
| L2 Capability domain | `ailh-workflow` | `src/workflow/`, `ailh-workflow.asd` | Sequential and versioned DAG workflows, durable events/projections, approvals, timers/signals, retries/compensation; `:core/workflow` |
| L2 Capability domain | `ailh-skills` | `src/skills/`, `ailh-skills.asd` | Skill definitions/registries, deterministic selection, `skill.sexp` loading, layered catalogs, lazy loader binding; `:core/skills` |
| L2 Capability domain | `ailh-integrations` | `src/integrations/`, `ailh-integrations.asd` | MCP/LSP protocol-backed integrations, server isolation/health, scoped tools/instructions; `:core/mcp`, `:core/lsp` |
| L2 Capability domain | `ailh-observability` | `src/observability/`, `ailh-observability.asd` | Event/span/metric bridge, OTLP exporters, provenance/cost hooks, future evaluation/quality seams; `:core/observability` |
| L3 Host and application | `ailh-boot` | `src/boot/`, `ailh-boot.asd` | Capability-free bootstrap host, built-in core catalog, plugin-tree composition/activation, protected services, diagnostics, mode launch |
| L3 Host and application | `ailh-runtime` | `src/runtime/`, `ailh-runtime.asd` | Service-driven runtime assembly, profile/config normalization, context service bindings, runtime reports |
| L3 Host and application | `ailh-management` | `src/management/`, `ailh-management.asd` | Layered profile schema/control, local plugin store/management, health reports, reload helpers |
| L3 Host and application | `ailh-application` | `src/application/`, `ailh-application.asd` | Host-facing application services over profiles, sessions, diagnostics, management, orchestration, and recovery |
| L3 Host and application | `ailh-services` | `src/services/`, `ailh-services.asd` | Headless profile/attachment loading and host-facing application service facades over control/runtime/management |
| L3 Host and application | `ailh-protocols` | `src/protocols/`, `ailh-protocols.asd` | Control wire/JSON-RPC 2.0 codecs, SDK/ACP stdio servers, and control adapters over public application services |
| L3 Host and application | `ailh-control` | `src/control/`, `ailh-control.asd` | Control host/plane/client/transport/inspect/human-command operations and event handling |
| L4 Experience | `ailh-cli` | `src/cli/`, `ailh-cli.asd` | Headless CLI, TUI/REPL, command routing, reports, and mode entrypoints through the bootstrap host |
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
6. `ailh-runtime` resolves composed services from the plugin service registry;
   the core `ailh-orchestration-runtime` package owns the `:core/orchestration`
   plugin and its product tools, while consumers including `ailh-control`,
   `ailh-runtime`, and `ailh-application` depend only on the stable
   `ailh-orchestration-runtime-protocol` service interface. All
   host/application packages remain plugin-free; no capability source may
   import `ailh-runtime`. The All-Plugin boundary checker rejects any
   host/application core-plugin factory.
7. `ailh-management`, `ailh-services`, `ailh-protocols`, and `ailh-control`
   depend only on public application/service APIs. CLI and host modes resolve
   services through the bootstrap host rather than reaching into internals.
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
- `src/content/`, `src/persistence/`, `src/session/` — content/artifacts,
  persistence contracts, and durable session model/replay.
- `src/agent/`, `src/agent/protocol/`, `src/agent/codec/`,
  `src/agent/context/`, `src/agent/context-bridge/`, `src/agent/lifecycle/` —
  agent protocol, loop, context governance, and lifecycle services.
- `src/orchestration/`, `src/orchestration-runtime-protocol/`,
  `src/orchestration-runtime/`, `src/workflow/`, `src/skills/` — orchestration
  primitives, stable runtime protocol, core orchestration runtime plugin,
  durable workflows, and skills.
- `src/integrations/`, `src/observability/` — MCP/LSP integrations and
  observability.
- `src/boot/`, `src/runtime/`, `src/application/`,
  `src/services/`, `src/management/`, `src/protocols/`, `src/control/`,
  `src/cli/` — host composition and application/protocol layers.
- `examples/`, `templates/new-module/`, `t/`, `docs/`, `scripts/`, `emacs/` —
  examples, scaffolding, tests, documentation, tooling, and Emacs interface.

## 4. Contracts, extension seams, and module template

### Service contracts and protected services

Versioned service contracts are defined by protocol/service-definition
libraries and published by plugins through the kernel service registry. The
authoritative inventory lives in [service-contract-inventory.md](service-contract-inventory.md)
and [service-contracts.sexp](service-contracts.sexp). Core service IDs include
context, content/attachment stores, security/approval/policy/audit, execution
service/backends, tool registry/executor, model gateway/provider registry,
agent registry/loop/manager, skills, workflow, orchestration scheduler/subagent
manager/orchestration runtime, session/persistence, observability hooks, and
host services.

The **service registry is the single authoritative source** for service
resolution; service context-key compatibility has been removed. Service
contracts no longer have a `:context-key` field, and `context-get`/`context-has-p`
must not be used for service lookup. `context-resolve-service` resolves only
through the context's bound service registry and returns `(values value found-p)`.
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
consumers; rollback restores and restarts the old provider and consumers. Context keys remain only for the reviewed infrastructure diagnostics
injection key, encapsulated by `context-diagnostics-sink`; direct operations on
that key are restricted to `src/kernel/diagnostics.lisp`. Approval/question
hooks, security governance hooks, and browser/computer-use adapters are
injected through core plugin construction/config
(`make-security-core-plugin`, `make-execution-service-core-plugin`,
`make-tool-executor-core-plugin`, `make-execution-core-plugin`) or resolved
through the optional `:browser-adapter`/`:computer-use-adapter` services served
by their provider plugins. The All-Plugin boundary guard rejects unknown
contract fields such as a reintroduced `:context-key`, context operations
outside the diagnostics infrastructure allowlist, direct diagnostics key
operations outside `src/kernel/diagnostics.lisp`, and dynamic context keys
outside `src/kernel/context.lisp`.

Scope, context, and service-registry isolation is a kernel primitive rather
than a per-capability convention. `make-scope`, `make-context`, and
`make-service-registry` accept `:isolated t`; isolated boundaries retain parent
links for ownership and kernel inheritance but perform no parent fallback for
contribution, context-key, or service lookup. `isolate` snapshots a context,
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
contract version, and be listed in profile `:trusted-plugins`. Disabling a
required backend/provider fails closed.

### Shared registries and conformance

- `ailh-event-catalog` owns typed event descriptor definitions, handler
  registration, and envelope encode/decode; `ailh-definition-registry` owns
  versioned definition descriptors; `ailh-telemetry` owns generic telemetry
  records/context/collector.
- Event descriptors carry optional payload schemas and dispatch-mode contracts
  with key-event invariants; `scripts/contract-matrix.sh --check` verifies the
  generated event/service matrices and synced inventory/export-map/package
  dependency counts. The kernel separates three concepts and APIs: `event-bus`
  (`make-event-bus`) owns listeners and dispatch, `event-contract-registry`
  (`make-event-contract-registry`) is the unified descriptor/contract store,
  and `ailh-event-catalog:event-catalog` (`make-event-catalog`) is the
  descriptor/codec/handler facade. Foundation `event-descriptor` instances
  subclass the kernel `event-contract` protocol and register through
  `register-event-contract` using reversible effects owned by an explicit
  scope and/or active effect fiber.
- Kernel creation owns or adopts a context-bound event contract registry
  (`kernel-event-contract-registry`, `context-event-contract-registry`);
  default kernels inherit the process-wide host catalog
  (`default-event-contract-registry`), while isolated hosts/kernels and scopes
  use isolated contract registries (`make-event-contract-registry :isolated t`
  or scope overlays via `scope-event-contract-registry`) that stop parent
  fallback. `dispatch-event` resolves contracts from the scope overlay when
  supplied or the bus contract registry and validates dispatch mode/payload
  schema before listeners run. `check-event-dispatch-mode` remains only as a
  transitional explicit validation helper; runtime dispatch never depends on
  callers invoking it. Session and domain codec registration/functions accept
  either an `event-catalog` or a kernel `event-contract-registry`, so codecs
  reuse the same descriptor catalog for host, kernel, context, and scope
  isolation. Kernel event dispatch supports `:emit`, `:cascade`, `:parallel`,
  `:serial`, and `:bail`; `:waterfall` is a Cordis-compatible alias for
  `:cascade`.
  Cascade listeners run outermost-first as `(handler context next)`, where
  `next` invokes the remaining chain and optional terminal continuation,
  omitting `next` short-circuits, double `next` or post-return `next` signals
  `invalid-event-handler`, and errors propagate. Approval resolution
  (`:security/approval`), policy evaluation (`:security/policy`), and tool
  question requests (`:tool/question`) dispatch through injected event buses
  as cascade chains; standalone constructors without an event bus retain their
  direct hook evaluation path.
- Protocol conformance fixtures live under `t/conformance/` and use the
  sample module `ailh-conformance-sample`; contract tests verify service
  boundaries, event schemas, and plugin descriptor contracts.
- Application, control, and observability conformance cover service resolution,
  query/command separation, session visibility, event/span correlation, OTLP
  payloads, and redaction boundaries.
- Orchestration, workflow, and skills conformance cover durable state,
  projections, cancellation/approval, skill selection, and plugin
  contributions.

### Future evaluation and quality extension seams

The generic observability records/context/collector stay in `ailh-telemetry`;
the event-to-span/metric bridge, OTLP exporters, and provenance/cost hooks live
in `ailh-observability`; durable session logs remain the source of truth.
Future evaluation and quality work attaches through explicit injected hooks,
session-event consumers, or collector listeners rather than new hardwired
modules. No new protocol, registry, package, or feature implementation is part
of this seam definition.

| Area | Current contract/seam | Future owner and attachment point | Invariant |
| --- | --- | --- | --- |
| Evaluation records | `provenance-record` (`:source-type :evaluation-record`), `cost-record`, session events, and telemetry context/records | Future `future-evaluation` modules attach through explicit `provenance-hook`/`cost-hook` injection (`collect-provenance-records`/`collect-cost-records`), session-event consumers, or collector listeners; they own evaluator definitions, datasets, scoring, and reports | Evaluation consumes observability records/events; observability never evaluates model output, invokes an evaluator, or depends on a model-provider package |
| Quality signals and reports | `telemetry-metric`/`telemetry-log`, `provenance-record`, `cost-record`, deterministic `aggregate-cost-records` | Future `future-quality` modules derive quality reports from versioned session/provenance/cost data and publish through injected exporter or persistence boundaries | Quality signals are derived and never mutate session history; score/quality schemas require versioned serialization and migrations; quality modules remain outside execution adapters |
| Exporter and sink boundaries | `telemetry-exporter` protocol, `otlp-telemetry-exporter`, `otlp-exporter`, `otlp-log-payload`/trace/metric payload helpers | Alternative OTLP/HTTP, trace/metric, or quality exporters implement the generic exporter protocol or injected hooks outside capability domains and application services | Capability domains do not import `ailh-observability`; exporter failures never alter session durability or agent behavior; observability exports are synchronous and outbound only |

No new evaluator, model, or exporter dependency is added to
`ailh-observability`; its ASDF dependencies are limited to `ailh-kernel`,
`ailh-foundation`, and `ailh-session`, and its sources import no control,
runtime, services, protocols, management, CLI, product, LLM, tools, agent,
orchestration, workflow, or skills package. Provenance and cost hooks are
injected explicitly through `:hooks` on
`collect-provenance-records`/`collect-cost-records` with no global mutable hook
registry. Invalid hook inputs or outputs signal
`invalid-observability-hook` or the corresponding record condition. Schema
changes require versioned serialization or migrations; offline contract tests
live under `t/observability/observability-tests.lisp`
(`:ailh-observability`), and architecture guards live in
`t/architecture/architecture-tests.lisp`.

### Future identity, authorization, trust, and governance/oversight extension seams

The existing `ailh-security` protocol, unified decision pipeline, protected
services, and execution-adapter boundaries provide the extension seams for
future RFC-0017 (identity, tenant, authentication, authorization,
capability/delegation, trust, federation) and RFC-0018 (governance, risk,
human oversight, policy lifecycle, production governance, emergency control)
work. No new protocol, registry, package, or feature implementation is part of
this seam definition.

| Area | Current contract/seam | Future owner and attachment point | Invariant |
| --- | --- | --- | --- |
| Identity, authentication, tenant | `security-principal` (`id`, `kind`, `attributes`), `security-request` (`principal`, `context`, `metadata`) | Future identity/tenant modules resolve and verify subjects, then construct validated principals/requests with tenant/authentication attributes or a request subtype before `authorize-security-request` or tool boundaries; `ailh-security` stays free of provider dependencies | Authentication is not authorization; unknown/unverified identity or tenant fails closed; execution adapters never resolve identity or tenant |
| Authorization policy | `security-manager`, `security-policy`, `evaluate-policy`, `combine-policy-decisions`, `policy-decision` (`:allow`, `:deny`, `:require-approval`, `:allow-with-constraints`, obligations, audit level) | Future authorization engines compose with policies or a security-manager adapter; every request still passes `authorize-security-request` | Policies only narrow baseline permissions (`deny` > `require-approval` > `allow-with-constraints` > `allow`); execution adapters never evaluate authorization policy; unknown/indeterminate inputs deny closed unless a versioned vocabulary is introduced |
| Capability and delegation | `capability` (`issuer`, `subject`, `resource`, `actions`, `constraints`, `expires-at`, `delegation-policy`, `parent-id`, `revocation-id`/`revocation-policy`, `metadata`), `issue-capability`, `delegate-capability`, `validate-capability`, `revoke-capability`, revocation listeners | Future delegation-chain, tenant, issuer, or signed/persistent capability adapters supply or validate these fields while capability validation stays at the security pipeline boundary | Delegation only narrows actions/constraints/expiry/depth; approval never expands a capability; revocation fails closed and can cancel active executions; a capability is an authorization credential, not identity or trust |
| Trust evaluation | `security-principal` attributes, `security-request` metadata/risk level, policy callbacks, `policy-decision` constraints/audit level; no trust engine is included | Future RFC-0017 trust engine/evidence/federation modules evaluate contextual trust outside execution adapters and pass results as validated request metadata or policy inputs | Trust is contextual and separate from authorization; trusted subjects still obey authorization and capability checks; revoked/unknown trust fails closed |
| Governance and human oversight | `security-governance-hook`, `security-approval-hook` (`security-approval-request` with correlation id), `security-decision-pipeline` approval policies (`:ask`/`:never`/`:defer`), `security-decision-result` governance/approval fields | Future RFC-0018 governance modules implement governance/approval hooks or audit sinks and may coordinate durable approval adapters; durable approval records remain owned by workflow/control/persistence adapters | Authorization and governance are separate decisions evaluated in order; governance may only deny, require approval, or narrow constraints, never expand authorization; governance policy stays out of execution adapters and model prompts |
| Audit and policy lifecycle | `security-audit-record` (`correlation-id`, request/authorization/decision/governance/approval/constraints/outcome), `audit-sink` on pipeline/service, durable approvals in workflow/control | Future governance audit and policy lifecycle records extend through request metadata/audit sinks and versioned persistence records; policy publication/rollback/simulation belong to governance/persistence | Every authorization, delegation, approval, governance, and emergency denial keeps a correlation id and durable/auditable record; schema changes require versioned serialization or migrations |
| Execution consumers and adapters | `authorize-security-request` result -> `execution-request-security-decision`, `execute-with-service`, backend `execute :around`, tool guarded pipeline, `execution-backend`/`execution-adapters` | `ailh-execution-core` and `ailh-execution-adapters` consume the final `policy-decision`, obligations, profile/isolation plan, and cancellation only | Execution adapters/backends never evaluate identity, authorization, trust, or governance and never add permission; all high-impact operations enter through the centralized decision pipeline |

Future identity/tenant/governance modules are L2 capability domains that depend
on `ailh-security` plus foundation/persistence protocols as needed;
`ailh-security` must not depend on them, and no future module may be placed
inside `ailh-execution-adapters` or evaluate policy inside execution backends.
Extension data crossing existing contracts uses validated
attributes/metadata/obligations first; changing request, decision, audit,
capability, approval, or policy schemas requires versioned serialization and
focused tests in `t/security/` and
`t/execution/security-execution-conformance-tests.lisp`. The mapping of future
RFC modules to owner modules and protocols is in the
[Future RFC Module Map](future-module-map.md).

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
documentation coverage across these guides. Package-graph tests enforce
allowed layer imports, forbidden edges, zero cycles, and boundary violations.
The All-Plugin compliance suite
(`t/architecture/all-plugin-compliance-tests.lisp`) verifies host/role
allowlists, the direct-constructor allowlist, core plugin contract-test
coverage, and plugin-tree boot matrices.

### Future RFC module ownership

Future roadmap modules map to stabilized owner modules, protocols, and
dependency directions in the [Future RFC Module Map](future-module-map.md):

| RFC | Future domain | Owner modules and dependencies | Key boundaries |
| --- | --- | --- | --- |
| RFC-0007 | Memory and knowledge | Future `ailh-memory` (`src/memory/`, L2); kernel/platform/foundation, content, persistence, security/LLM/agent/context public protocols | Memory is opt-in retrieval with provenance/token bounds; never authoritative over instructions or policy; no runtime/control/UI/provider imports in core |
| RFC-0008 | Lisp-native DSL and versioning | Existing `ailh-definition-registry`/`ailh-config` (L1) + future `ailh-dsl` (`src/dsl/`, L3) | DSL expands to existing public CLOS/registry APIs; capability modules never import DSL; direct CLOS APIs remain first-class |
| RFC-0011, RFC-0013, RFC-0014 | Evaluation/quality, workbench, testing/simulation | Future `ailh-evaluation` (`src/evaluation/`, L3), `ailh-devtools` (`src/devtools/`, L4), `ailh-testing` (`src/testing/`, L4); observability/session/telemetry public records | Evaluation stays outside exporter core; workbench uses public services/protocols only; testing is opt-in offline tooling not imported by production modules |
| RFC-0017, RFC-0018 | Identity/authorization/trust and governance/oversight | Existing `ailh-security` authorization pipeline + future `ailh-identity` (`src/identity/`, L2) and `ailh-governance` (`src/governance/`, L2); kernel/foundation/persistence/security/workflow protocols | Security never imports identity/governance; execution adapters never evaluate identity/trust/governance; authorization and governance are separate and governance only narrows/denies/requires approval |
| RFC-0010, RFC-0012 | Image lifecycle, deployment/operations/HA | Future `ailh-image` (`src/image/`, L3) and `ailh-operations` (`src/operations/`, L3); existing runtime/persistence/platform/execution/orchestration public protocols | Runtime/capability modules never import operations/image; persistence owns leases/fencing and optional relational adapters; single-node default with explicit multi-node/HA opt-in |

Already stabilized owners remain RFC-0009 `ailh-persistence`, RFC-0015
`ailh-workflow`/orchestration tasks, and RFC-0016 `ailh-skills`/tools/
integrations as listed in the map. Future task implementation must use the
`templates/new-module/` module template and add its package to the layer map
and documentation guards before adding code.

## 5. Subsystem reference

### Bootstrap host and plugin runtime

`ailh-boot` is the capability-free bootstrap host:

- `compose-bootstrap-profile` resolves layered profile files, `:extends`
  chains, composition names, `:patches` overlays, built-in bundles, and active
  plugin rows through the shared safe config reader/validator/resolver.
- `make-bootstrap-host` creates or adopts a context, kernel, and plugin catalog
  and holds the resolved profile, effective tree, lifecycle state, mode, and
  mode history.
- `bootstrap-discover-plugins` registers descriptors; core catalog assembly
  provides built-in descriptors (`:built-in` source type) and core bundles;
  external `plugin.sexp` descriptors default to `:external`.
- `bootstrap-activate-plugin-tree` loads and starts active rows, enforces
  dependencies and protected services, and records plugin-tree health/issues.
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
- `bootstrap-plugin-tree`, `bootstrap-host-health`, and
  `bootstrap-host-diagnostics` expose catalog, plugin statuses, start order,
  waiting reasons, effective configuration, and stable diagnostic codes.
- Mode launchers registered with `bootstrap-register-mode` are invoked by
  `bootstrap-launch-mode` and restore the previous mode on failure.
- `ailh-services` attaches headless profiles and launches headless, TUI,
  control, socket, ACP, and SDK modes through the host. Headless profile
  construction uses one shared host-service composition path so profile
  loading and direct `make-headless-profile` both assemble control plane,
  session backend, runtime, and host services identically.

`ailh-kernel` owns context, service/event registries, plugin lifecycle,
scopes, effects, observers, protected-service contracts, configuration
protocols, and plugin-transaction audit records. Plugin instances have scoped
child contexts and local service-registry overlays; scope disposal releases
contributions and restores parent mappings. Lifecycle events include
discovery, registration, resolution, installation, initialization, start,
stop, disposal, failure, health changes, upgrade/rollback, and service
registration changes.

Effect ownership is unified through kernel effect fibers. `effect-fiber` binds
an owner identity to a scope, and `with-effect-fiber` / `own-effect-in-current-fiber`
route reversible registrations to that scope. Plugin lifecycles bind a
`:plugin` fiber over the plugin scope, so context keys, service definitions,
event listeners, tool definitions/handlers/permissions, provider definitions,
prompt sections, skills, and scoped contributions all register effects through
the same ownership path. A scoped registration whose target scope differs from
the active fiber scope is owned by both scopes via the same idempotent effect. `plugin-stop` performs only
plugin-specific diagnostics and slot clearing; resources, gateways, managers,
services, listeners, tools, permissions, and context overrides registered by a
plugin are disposed by its effect scope. `plugin-info-owned-effects`,
`kernel-plugin-owned-effects`, and `plugin-transaction-owned-effects` expose
detached effect summaries in runtime, control, and management plugin and
transaction reports.

Plugin descriptors (`plugin.sexp` or built-in catalog manifests) are validated
for allowed keys, safe values, version/contract compatibility, service
injections, permissions, and duplicate IDs. Plugin discovery scans immediate
subdirectories for `plugin.sexp`; runtime loading delegates to ASDF and then
invokes the declared factory only after validation.

### Model gateway and providers

`ailh-llm` owns provider-neutral message IR, content blocks, request/response
validation, stream events, tool-call normalization, provider capability
catalogs, routing/fallback, retry/timeout/cancellation, middleware, token/cost
accounting, and provider registry contracts. The built-in `:core/model-gateway`
plugin publishes `:model-gateway` and `:provider-registry`.

Context convenience APIs (`context-model-gateway`, `complete-with-context`,
`stream-with-context`, and the agent-loop model call path) require the gateway
installed by the runtime or `:core/model-gateway` plugin; a missing gateway
signals `model-gateway-missing` instead of constructing a default. Standalone
callers create and install a gateway explicitly with
`install-default-model-gateway` or `install-model-gateway`.

Concrete providers live in `ailh-llm-providers` as provider plugins
(`:provider/deepseek`, `:provider/openai-compatible`). Credential resolution is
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

`ailh-agent` implements event-sourced conversations/traces, hooks, controls,
turn/step state, bounded model/tool loops, and `:core/agent-loop`.
`ailh-agent-lifecycle` provides definitions, instances, runs, registry,
middleware, scheduling, manager, pause/resume, checkpoints, recovery,
`:core/agent-registry`, and `:core/agent-manager`, including per-instance
owned scopes/contexts and disposal. Lifecycle build and run paths require the
manager's injected `AGENT-LOOP` and fail closed without it; there is no direct
`make-agent`/`run-agent` fallback. `ailh-agent-protocol` defines the stable
consumer-facing protocol surface.

`ailh-context` and `ailh-context-bridge` provide prompt sections, workspace
instructions, token budgets, context compaction/spill, artifact event bridging, and
the `:core/context` governor. Agent execution resolves model, tool, context,
security, and persistence services through the kernel rather than concrete
classes; budget, turn, token, time, and output limits are enforced explicitly.

### Sessions, persistence, and recovery

`ailh-session` owns session model/log, projections, search, replay, fork,
export, composition recording, snapshot/checkpoint integration, and durable
memory/file backends. `ailh-persistence` owns persistence protocols, codecs,
schema/migration support, and backend contracts. `:core/session` and
`:core/persistence` publish protected session-persistence/persistence
services and resolve backend provider plugins through profile rows.

Durable session metadata records effective plugin composition and is
validated/migrated on replay/fork/export/import. Runtime leases/epochs and
recovery scans coordinate crash recovery; external side effects with unknown
outcomes enter reconciliation rather than speculative re-execution.

### Skills, workflows, orchestration, and subagents

`ailh-skills` owns skill definitions/registries, deterministic selection,
`skill.sexp` loading, layered catalogs, prompt rendering, and lazy tool
binding through `:core/skills`. `ailh-workflow` owns sequential and versioned
DAG workflows, durable state/events/projections, approvals, timers/signals,
retries, compensation, and recovery through `:core/workflow`.
`ailh-orchestration` owns task DAGs, planning/jobs, coordination strategies,
managed/fork subagents, durable records, and `:core/orchestration-scheduler`/
`:core/subagent-manager` plugins; the core `ailh-orchestration-runtime` package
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
manager-owned fallback). It injects the security manager, event bus, audit sink,
and configured governance/approval defaults. Workflow approval, execution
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
standalone helpers and test fixtures.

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

### Protocol and data compatibility naming

Some names containing `legacy` or `v1` describe persisted-data or wire-protocol
compatibility rather than All-Plugin architecture remnants:

- Session v1 snapshot import (`encode-session-snapshot`,
  `decode-session-snapshot`, `session-log-from-snapshot`, and the
  `%file-legacy-path` file fallback) reads session files persisted by the
  version-1 storage format; new sessions write the current event-generation
  format.
- `:LEGACY-UNRECORDED` is a persisted session plugin-composition status for
  sessions created before composition metadata existed, used by replay, fork,
  export, and import migration reporting.
- The `$HOME/.APPLICATION` fallback in user-directory resolution preserves the
  previous XDG-adjacent user-data location for existing installations.
- Task `:PENDING` and `:IN-PROGRESS` status aliases are retained for persisted
  task-data compatibility; new RFC lifecycle states remain the primary states.
- `stream-v2-adapter` (previously `legacy-stream-v2-adapter`) is the default
  production `provider-stream-v2` protocol adaptation layer. It upgrades v1
  `provider-stream` text/finish events into v2 block events and passes native
  v2 events through unchanged; it is not dead code or an architectural
  fallback.

## 6. Boundaries and non-goals

- The kernel stays capability-free; agents, LLM providers, tools, sessions,
  workflows, and application concerns are plugin services.
- The bootstrap host only composes profiles and boots the plugin tree; it does
  not implement domain capabilities.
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
- Cross-session memory/knowledge (RFC-0007), DSL authoring (RFC-0008),
  identity/governance extensions (RFC-0017/RFC-0018), image lifecycle and
  operations/HA (RFC-0010/RFC-0012), and evaluation/workbench/simulation
  extensions (RFC-0011/RFC-0013/RFC-0014) remain future modules mapped in the
  [Future RFC Module Map](future-module-map.md).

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
