# All-Plugin Architecture Roadmap (AP0–AP6)

This document is the implementation milestone and task plan for moving AILisp
Harness from a layered modular monolith with optional plugins to an
All-Plugin Architecture. It adds no runtime code, packages, schemas, or
dependencies; it defines the execution boundaries and gates for the
architecture migration.

Related documents:

- [Roadmap](roadmap.md)
- [Refactoring Roadmap (R0–R6)](refactoring-roadmap.md)
- [Architecture](architecture.md) and [Architecture decisions](architecture-decisions.md)
- [RFC-0001: AILisp Harness Architecture](rfcs/RFC-0001-ailisp-harness-architecture.md)
- [RFC-0004: Plugin Packaging and Lifecycle](rfcs/RFC-0004-plugin-lifecycle.md)
- [Future RFC Module Map](future-module-map.md)
- [Developer Guide](developer-guide.md)
- [Architecture Baseline Metrics](architecture-baseline.md)
- [All-Plugin Architecture Compatibility Matrix (AP0-04)](all-plugin-compatibility-matrix.md)

## 1. Purpose and scope

AILisp Harness already has a substantial plugin foundation: explicit plugin
lifecycle, manifests, dependency/version validation, services, effects, scopes,
typed events, layered profiles, a local plugin store, and runtime capability
registration. Before AP0, the composition gaps were:

- `services` and `runtime` still act as the fixed composition root;
- `agent`, `tools`, `session`, `persistence`, `security`, `execution`, and
  `workflow` are ordinary ASDF modules rather than core plugins;
- plugin activation is based on plugin IDs rather than service availability;
- plugin contributions are not yet visible to all scoped runtime registries;
- profiles select runtime settings and plugin directories, but do not express
  the complete effective plugin tree.

The target architecture is:

> Except for the minimal bootstrap host, protocol/service-definition libraries,
> kernel/platform/foundation code, every product capability is provided by a
> plugin in a service-driven plugin tree.

**Delivery status (AP6-06):** all AP0–AP6 tasks are `Done`; the target
composition model is the production path. The historical gap description below
records the pre-AP0 baseline, and the delivered blocks in this document remain
the task-by-task record.

This document uses the provisional workstream identifiers **AP0–AP6** so it
does not consume or renumber the existing product milestones M36–M40. If the
workstream is later promoted to the main roadmap, its identifiers may be
mapped to M41+ without changing task intent.

### Reused foundations

The plan builds on existing completed work and must not duplicate it:

- **M14**: plugin kernel 2.0 — services, effects, scopes, typed events, and
  layered configuration.
- **M24**: layered profiles, bundles, patches, plugin store, CLI plugin
  management, health/reload diagnostics, and configuration dumps.
- **M34**: explicit plugin resolve/install/dispose/health/upgrade lifecycle,
  versioned service contracts, and the `runtime-capability-plugin` bridge.
- Existing CLOS/generic-function protocols, context injection, event
  dispatch modes (`emit`, `waterfall`, `parallel`, `serial`, `bail`), and
  per-plugin cleanup scopes.

### Compatibility surfaces

Unless an explicit ADR and migration path are added, every AP task preserves:

- CLI flags, commands, exit codes, and human/JSON output;
- profile formats, layered configuration precedence, and `--dump-config`
  compatibility;
- control, ACP, and SDK JSON-RPC schemas;
- session files, event schemas, projections, replay, fork, export, and
  recovery semantics;
- MCP/LSP integration and plugin manifest/contract compatibility;
- existing profile examples and plugin examples through a migration window.

### Non-goals for the initial migration

- Code-level hot module replacement (HMR) in the Common Lisp image. The first
  target is composition-time plugin trees with explicit reload/restart;
  HMR requires separate class-redefinition, instance-migration, thread, and
  package-lock design.
- Turning kernel, platform, foundation, protocol libraries, or the bootstrap
  host into plugins.
- Replacing S-expression configuration and ASDF with YAML, Node.js, or pnpm;
  the design borrows Cordis-style composition semantics, not its ecosystem.
- Rewriting existing domain algorithms. Internal implementations remain in
  their modules and are wrapped by core plugins through stable contracts.
- Making every function, macro, or protocol library a plugin. A plugin is a
  runtime composition and lifecycle unit.

## 2. Target boundaries

| Role | Examples | Plugin? | Responsibility |
| --- | --- | --- | --- |
| Bootstrap host | future `ailh-boot` or host entry system | No | Create kernel/context/catalog, resolve profile/bundle/patch, boot plugin tree, launch CLI/TUI/control/ACP/Emacs modes, handle shutdown. |
| Kernel and platform | `ailh-kernel`, `ailh-platform`, foundation contracts | No | Plugin runtime, service/event/scope/effect primitives, OS/runtime adaptation, shared IR/JSON/transport/config primitives. |
| Protocol/service-definition libraries | agent, LLM, security, execution, session, tool protocols | No | Stable CLOS generic functions, service contracts, event names, value objects, conditions, and versioned interfaces. |
| Built-in core plugins | security, execution, model gateway, tools, session, context, agent, workflow, observability, control | Yes | Register services and scoped contributions, validate config, expose health, own lifecycle resources, and allow profile disable/replace. |
| Extension plugins | providers, MCP/LSP integrations, skills, `hello` and third-party plugins | Yes | Extend or replace capability contracts through the same kernel plugin lifecycle. |

Consumers depend on service contracts and scoped context lookups, not on
concrete core plugin classes. The bootstrap host is the only place allowed to
know how to start a tree; it must not contain capability-specific business
logic.

## 3. Execution rules

### Task metadata

- **Priority P0**: required architecture foundation; blocks dependent tasks.
- **Priority P1**: core migration work after P0 foundations.
- **Priority P2**: follow-up optimization or hardening.
- **Size S**: local documentation, tests, or small contract changes.
- **Size M**: one boundary/protocol or a focused module migration.
- **Size L**: cross-module or cross-system migration; split it if it cannot be
  reviewed as one change.
- **Status**: `Planned`, `In progress`, `Blocked`, or `Done`.

### Definition of done for every task

1. The change is focused on the named boundary; unrelated modules are not
   rewritten.
2. Focused FiveAM tests fail without the change and cover edge, error, policy,
   and compatibility behavior.
3. Compilation produces zero new warnings.
4. Architecture dependency and compliance tests pass without new forbidden
   edges or cycles.
5. Affected documentation is updated in the same change.
6. Compatibility surfaces are preserved or an ADR and migration path are
   included.
7. `git diff` is reviewed; temporary files and generated artifacts are removed.
8. The smallest relevant validation command passes; full `./scripts/check.sh`
   runs at milestone gates.

### Milestone gates and freeze rule

Each milestone ends with an explicit exit gate. Do not start a task whose
dependency is not `Done`. Throughout the AP migration (AP0–AP6), new product behavior must not be
added by directly constructing capability implementations in `runtime`,
`services`, or other consumers; new wiring goes through the kernel service,
plugin tree, or an explicit compatibility adapter.

All AP tasks are subject to the frozen
[All-Plugin Architecture Compatibility Matrix](all-plugin-compatibility-matrix.md):
preserved and adapted surfaces must keep their documented behavior, and any
intentional breaking change requires a versioned migration procedure and ADR.

## 4. Milestone overview

| Milestone | Goal | Priority | Depends on | Exit gate |
| --- | --- | --- | --- | --- |
| **AP0** | Architecture decision, system inventory, baseline and compliance guards | P0 | — | ADR and target inventory approved; dependency guards active; compatibility matrix recorded. |
| **AP1** | Kernel service-driven activation and scoped runtime primitives | P0 | AP0 | `inject` activates plugins on service availability; scoped contributions reach consumers and unwind cleanly. |
| **AP2** | Bootstrap host, built-in core catalog, and plugin-tree profile composition | P0 | AP1 | Minimal host boots a core bundle tree; profiles can disable/replace rows; protected services fail closed. |
| **AP3** | Service-contract cleanup and pilot core plugins | P1 | AP1, AP2 | Three capability plugins are provided, discoverable, replaceable, and roll back cleanly. |
| **AP4** | Core subsystem pluginization | P1 | AP3 | Core domains are built-in plugins in the base bundle; per-agent scopes work; existing behavior passes. |
| **AP5** | Runtime/services/control/CLI cutover and legacy path removal | P1 | AP4 | All shipped profiles boot through host + plugin tree; no direct capability construction outside bootstrap. |
| **AP6** | Security, replay, fault injection, performance, and cleanup | P0/P1 | AP5 | Full quality gate, architecture compliance, security, replay, fault, and performance gates pass. |

## 5. AP0 — Architecture decision, inventory, and guardrails

Goal: establish terminology, module ownership, compatibility rules, and
enforceable guardrails before moving code.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| AP0-01 | Publish an ADR for All-Plugin Architecture: define bootstrap host, protocol library, built-in core plugin, and extension plugin; state why kernel/platform/foundation are not plugins; record security, replay, and compatibility constraints. | P0 | S | — | ADR is accepted; architecture and RFC-0004 wording are reconciled; no runtime code changes. | Done |
| AP0-02 | Inventory every ASDF system, package, service contract, and direct construction site; classify each system as host, protocol, core plugin, protocol/provider, or optional plugin. | P0 | M | AP0-01 | A system-to-target matrix exists; every direct constructor of a replaceable core component has a migration task ID; no core system is omitted. | Done |
| AP0-03 | Add architecture dependency guards for host/protocol/capability/plugin boundaries; fail on forbidden imports and cycles; record baseline metrics. | P0 | M | AP0-02 | Seeded violations fail; architecture tests run in the quality gate; baseline is recorded; existing tests stay green. | Done |
| AP0-04 | Freeze the compatibility matrix for CLI, profiles, control/ACP, session/event schemas, MCP/LSP, plugin manifests, and examples; classify each surface as preserved, adapted, or versioned breaking change. | P0 | S | AP0-01 | Matrix is linked from developer documentation and referenced by every migration task. | Done |

Delivered AP0-01:

- [ADR-0155: Adopt All-Plugin Architecture target boundaries](architecture-decisions.md#adr-0155-adopt-all-plugin-architecture-target-boundaries)
  records the four target roles, non-plugin kernel/platform/foundation/protocol
  boundaries, bootstrap-host separation, protected service contracts, replay
  composition constraints, and compatibility rules.
- [Architecture](architecture.md) and [RFC-0004](rfcs/RFC-0004-plugin-lifecycle.md)
  now distinguish the current transitional layered implementation from the
  target All-Plugin plugin tree and link the AP0–AP6 plan.

Delivered AP0-02:

- [All-Plugin System and Contract Inventory](all-plugin-system-inventory.md)
  maps all 36 ASDF files and 41 packages, all current runtime capability IDs
  and service/context contracts, and direct construction sites to target roles
  and AP migration task IDs.

Delivered AP0-03:

- Added `./scripts/check-all-plugin-boundaries.sh` with
  `scripts/all-plugin-boundary-check.lisp`: classifies production packages as
  protocol/host/core/protocol-provider and example plugin packages, fails on
  forbidden imports, unclassified packages, package cycles, and plugin-manifest
  dependency cycles.
- Added `t/architecture/all-plugin-boundary-tests.lisp` with seeded
  forbidden-import and cycle fixtures; the guard runs in
  `./scripts/run-tests.sh` and `./scripts/check.sh`.
- Recorded the AP0-03 baseline in
  [Architecture Baseline Metrics](architecture-baseline.md): 37 production
  packages, 10 protocol, 7 host/application, 18 core, 2 protocol/provider,
  1 plugin package, 1 plugin manifest, 209 package edges, and 0 cycles or
  boundary violations.

Delivered AP0-04:

- [All-Plugin Architecture Compatibility Matrix](all-plugin-compatibility-matrix.md)
  freezes preserved/adapted/versioned-breaking-change classifications for CLI,
  profiles/configuration, control/ACP/SDK, session/event schemas, MCP/LSP,
  plugin manifests/store/lifecycle, examples, developer APIs, and
  documentation, with security, migration, versioning, verification, and
  per-task reference rules.

Exit gate AP0:

- ADR, system-to-target matrix, and compatibility matrix are reviewed.
- Dependency guards and baseline metrics are integrated into the repo's
  architecture checks.
- No user-visible behavior changes are required by this milestone.

## 6. AP1 — Kernel service-driven activation and scoped runtime

Goal: extend the existing plugin kernel so service availability drives plugin
activation and scoped contributions resolve through consumers.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| AP1-01 | Extend plugin manifest, descriptor, and plugin class with service injection declarations: required/optional service IDs, contract versions, conflict/duplicate validation, and backward-compatible handling of `depends-on`. | P0 | M | AP0 | New manifests can declare service injection; old manifests behave unchanged; invalid declarations fail with structured conditions before startup side effects. | Done |
| AP1-02 | Implement service-driven activation in the kernel: waiting/degraded states, service availability notifications, dependency-cycle/conflict detection, transactional start/stop, and rollback on failure. | P0 | L | AP1-01 | A plugin activates only when required services exist; service removal triggers defined stop behavior; no half-initialized state or leaked scope effects. | Done |
| AP1-03 | Integrate dynamic lifecycle operations (`start`, `stop`, `unload`, `replace`, `upgrade`) with service dependencies and consumer notification; expose waiting/provider reasons in snapshot and health output. | P0 | M | AP1-02 | Dynamic replacement either rebinds consumers or fails explicitly; health/doctor explains waiting or degradation; existing lifecycle tests pass. | Done |
| AP1-04 | Add child context/scope support with parent lookup, local service override, and deterministic scope disposal; preserve current root context behavior. | P0 | L | AP1-02 | Child-scope overrides affect only that scope and unwind to parent state; concurrent access and failure cleanup are tested. | Done |
| AP1-05 | Wire `plugin-contribute` namespaces (`:tool`, `:prompt`, `:provider`, `:skill`) into scoped registry resolution with explicit precedence, conflict, replace, and disposal semantics. | P0 | M | AP1-04 | Contributions are visible in the owning scope, invisible elsewhere, and removed on stop/unload; M19/M24/M34 behavior remains compatible. | Done |
| AP1-06 | Extend kernel introspection/control diagnostics with effective service graph, plugin states, waiting reasons, scoped contributions, and degraded health details. | P1 | S | AP1-03, AP1-05 | CLI/control can read structured data and explain actionable failures. | Done |

Delivered AP1-01:

- Extended `plugin`, `plugin-descriptor`, `plugin-info`, and
  `kernel-resolve-plugin` with required/optional service injection
  declarations (`:required-service-injections`, `:optional-service-injections`)
  normalized to `(:id SERVICE-ID :contract-version STRING)` entries.
- Manifest loader and management `plugin-install-system` accept and preserve the
  new keys; duplicate IDs, required/optional conflicts, malformed keys/versions,
  and self-provided service conflicts fail with structured validation errors.
- Existing manifests/plugins and `:depends-on`/version-requirement behavior
  remain backward compatible; AP1-02 adds service-driven activation.

Delivered AP1-02:

- Service availability is derived from the kernel service registry using
  contract-version compatibility (same major version, available version >=
  required version). Provider declarations participate in start ordering.
- Plugins missing required services enter `:waiting` without running lifecycle
  methods; plugins missing optional services start as `:degraded`.
- Service registry registration/removal emits typed
  `:kernel/service-available` and `:kernel/service-unavailable` events and
  triggers reconciliation: newly available services activate waiting plugins,
  optional recovery restores `:started`, and required-service removal stops
  active consumers and returns them to `:waiting`.
- Duplicate service providers signal `plugin-service-conflict`; service
  dependency cycles signal `plugin-service-cycle` before lifecycle side effects.
- Start/stop rollbacks restore context, scope effects, service registrations,
  and pre-stopped service consumers; active provider stop/unload/dispose stops
  required-service consumers transactionally first, with rollback on stop
  failure.
- Lifecycle events expose `:waiting`, `:degraded`, and `:recovered` plus
  optional structured `data` with missing service/dependency details.

Delivered AP1-03:

- `kernel-replace-plugin`/`kernel-upgrade-plugin` preserve dependency order by
  placing the replacement at the old plugin's start-order position. Active
  service consumers are verified after the replacement starts; missing or
  incompatible replacement services signal `plugin-service-rebind-error`
  (wrapped by `plugin-replace-error`) and roll back to the old provider.
- Successful provider replacement emits typed `:kernel/service-rebound` events
  with `:service-id`, `:contract-version`, `:previous-provider`, `:provider`,
  and `:consumer-ids` without restarting consumers whose services remain
  compatible.
- `plugin-info` adds `:waiting-reasons`, `:degraded-reasons`, and detached
  `:service-providers` diagnostics. `make-plugin-info` accepts an optional
  kernel to populate them; `make-kernel-snapshot` supplies the kernel.
- `kernel-health-check` reports waiting plugins as `:degraded` without invoking
  `plugin-health`, degrades active plugins with missing optional services, and
  includes waiting/degraded reasons, provider diagnostics, `:waiting-plugins`,
  and `:degraded-plugins`.
- Management `plugin-why`/`plugin-doctor`/health summaries and control
  diagnostics include waiting/degraded reasons, provider details, and specific
  `:waiting-for-services`/`:degraded-services` issues instead of generic
  `:not-started` issues for service-blocked plugins.

Delivered AP1-04:

- Contexts support parent lookup (`make-context :parent`, `context-child`,
  `context-parent`, `context-children`, `context-ancestor-p`), local overrides,
  local removal revealing parent values, effective `context-keys
  :include-inherited t`, thread-safe access, deterministic `context-dispose`
  (children in reverse creation order), and `with-context`.
- Scopes can own child contexts and child service-registry overlays:
  `make-scope` auto-creates both when the parent scope has them;
  `scope-context`/`scope-service-registry` expose them and owned child state is
  disposed with the scope.
- Service registries form parent/child overlays (`service-registry-parent`,
  `make-service-registry :parent`): local definitions shadow parent definitions,
  `service-registry-ids :include-inherited t` returns effective order, and
  unregistering/removing a local override restores parent lookup.
- `scope-provide-service` registers a local service override attached to the
  scope effect chain; singleton caches are keyed per resolving registry and
  invalidated for the registry and descendant overlays on definition changes.
- Scope/context/registry operations are protected by platform locks; scope
  disposal clears local contributions/effects, owned child contexts, local
  service overrides, and owner registry cache membership even when a disposer
  fails, then signals `scope-disposal-error` after cleanup. Root context and
  kernel root scope behavior remain unchanged.

Delivered AP1-05:

- `plugin-contribute` supports an optional target `:scope`, validates values
  through the open generic `plugin-contribution-validation-error` (capability
  modules implement `:tool`, `:prompt`, `:provider`, and `:skill` methods and
  reject mismatched ids/types with `invalid-plugin-contribution`), and keeps
  default current-plugin-scope ownership. Contributions targeting another scope
  attach a wrapper effect to the plugin scope so stop/unload/failed start still
  disposes them; wrapper registration failure rolls back the target effect.
- `scope-register` conflict/`:replace` semantics are exposed through the tool,
  prompt, provider, and skill registry register APIs: duplicate ids signal
  `duplicate-scope-contribution` unless `:replace t` is supplied, replacement
  keeps order positions and makes the previous effect a no-op, and effect
  disposal removes only the current contribution.
- The four registries resolve live attached-scope effective contributions
  (child overrides parent, contributions override local definitions) and skip
  disposed attached scopes so post-stop/unload reads fall back to local
  definitions without `scope-disposed`; prompt snapshot/assembly now uses the
  effective prompt sections so scoped `:prompt` contributions appear in
  rendered prompts.
- Tests cover visibility/isolation, target-scope cleanup on stop/unload,
  duplicate/`:replace`, validation failures, and no leaked contributions after
  failed starts. Existing M19/M24/M34 behavior remains compatible.

Delivered AP1-06:

- `kernel-snapshot` now carries `kernel-snapshot-plugin-states`,
  `kernel-snapshot-service-graph`, and `kernel-snapshot-scoped-contributions`.
  Plugin states include status, waiting/degraded flags and reasons, provider
  diagnostics, dependencies, and service contracts. The service graph lists
  effective services (availability, availability reason, provider/status,
  contract versions, dependencies, scope), provider/dependency/consumer edges,
  and missing required/optional consumer diagnostics. Scoped contributions
  summarize scope paths, plugin ownership, and namespace/id/owner entries.
- `kernel-health-check` adds actionable `:issues` entries for waiting,
  degraded, unhealthy, and degraded-health plugins with reasons and provider
  details. `describe-kernel` renders services, missing required services, and
  contribution scope counts.
- Control inspection exposes `:plugin-states`, `:service-graph`, and
  `:scoped-contributions` in `kernel-data`, adds
  `kernel-plugin-states-data`/`kernel-service-graph-data`/
  `kernel-scoped-contributions-data`, and adds query methods
  `:inspect/kernel-plugin-states`, `:inspect/kernel-service-graph`, and
  `:inspect/kernel-contributions`. `control-host-diagnostics` and
  `:diagnostics/report` include structured health, service graph, plugin
  states, scoped contributions, and merged actionable issues; `render-kernel`
  and `render-plugins` show services and waiting/degraded/provider details.
- Management health summaries and CLI `health`/`diagnostics summary` expose the
  new fields and render service/contribution/health details.
- Fixes a stale shared-list sort bug in `%active-plugins-in-stop-order` that
  could replace a plugin reference when waiting plugins coexisted with
  contributions during reconciliation.

Exit gate AP1:

- A plugin declaring service injection starts only after all required services
  are published.
- Missing services, conflicts, and cycles fail closed and roll back cleanly.
- Tool/prompt/provider/skill registry consumers can resolve scoped plugin
  contributions automatically.
- Existing plugin/kernel/M19/M24/M34 tests pass with zero new warnings.

## 7. AP2 — Bootstrap host, built-in catalog, and plugin-tree composition

Goal: introduce a capability-free bootstrap host and a built-in core plugin
catalog, then express profile/bundle composition as an inspectable plugin tree.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| AP2-01 | Introduce a bootstrap host system (working name `ailh-boot`): resolve profiles/bundles/patches, create kernel/context/catalog, boot/shut down the plugin tree, and launch host modes without capability-specific logic. Move bootstrap duties out of `services/profile`. | P0 | L | AP1 | Host depends only on kernel/platform/foundation/protocols; CLI/headless/TUI/control/ACP start through it; capability modules never depend on the host. | Done |
| AP2-02 | Add a built-in core plugin catalog: built-in descriptors/manifests, source type distinct from external plugin store, duplicate detection, compatibility checks, and core bundle assembly. | P0 | M | AP2-01 | Built-in plugins are discoverable without user plugin directories; conflicts and incompatibilities produce diagnostics; `plugin list/why/doctor` remain compatible. | Done |
| AP2-03 | Extend the M24 layered profile/bundle/patch model with plugin rows: id, plugin, config, disabled, replace, and service binding; activation is service-driven rather than row-order-driven; `--dump-config` shows the effective plugin tree. | P0 | L | AP2-02, AP1-01 | Profile patches can disable/replace/override core rows; dump output is traceable; existing profiles parse or produce a migration diagnostic. | Done |
| AP2-04 | Route all host modes (`headless`, `tui`, `serve`, `acp`, Emacs/control) through bootstrap host composition and service resolution; remove direct assembly from entrypoints. | P0 | M | AP2-03 | All shipped modes start; CLI flags and exit codes remain compatible; shutdown disposes the tree in reverse dependency order. | Done |
| AP2-05 | Define protected/trusted service contracts and plugin permissions for security, execution, approval, policy, and session persistence; require explicit profile authorization for external replacement. | P0 | M | AP2-02 | An untrusted external plugin cannot silently provide or override a protected service; denied attempts fail closed with diagnostics; security tests pass. | Done |
| AP2-06 | Add boot fail-fast diagnostics for missing services, disabled required plugins, provider incompatibility, bundle errors, and partial startup; connect them to health/doctor/config dumps with stable error output. | P1 | S | AP2-04 | Failure cases produce deterministic codes and messages; no processes, threads, or scopes leak after failure. | Done |

Delivered AP2-01:

- Added the capability-free `ailh-boot` ASDF system (`ailh-boot.asd`,
  `src/boot/{package,conditions,profile,bootstrap}.lisp`) depending only on
  `ailh-kernel`, `ailh-platform`, and `ailh-foundation` (`ailh-config`).
- `bootstrap-profile`/`compose-bootstrap-profile` own layered profile,
  composition, `:extends`, `:patches`, default bundle, and plugin-directory
  resolution through the shared safe config reader, validator, and layered
  resolver; invalid/unsafe/unknown/cycle/missing inputs signal
  `invalid-bootstrap-profile` with layer/key/source attribution.
- `bootstrap-host` creates or adopts context/kernel/plugin catalog, provides
  idempotent plugin discovery/loading (`bootstrap-load-plugins`), kernel/plugin
  tree start (`bootstrap-start`), reverse-order shutdown (`bootstrap-shutdown`),
  and inspectable tree/health (`bootstrap-plugin-tree`,
  `bootstrap-host-health`). `bootstrap-register-mode`/`bootstrap-launch-mode`
  manage host modes, arguments, mode history, and rollback on launcher failure.
- `ailh-services` headless profiles attach a `bootstrap-host`;
  `application-service-bootstrap-host` and `application-service-launch-mode`
  route CLI `run`/`chat`/`serve` modes (`:headless`, `:tui`, `:control`,
  `:socket`, `:acp`, `:sdk`) through the host. `services/profile` no longer
  directly creates contexts, kernels, plugin catalogs, or starts kernels.
- `ailh-management` retains its public profile classes, schema domains,
  accessors, conditions, and dump/plugin-directory APIs as compatibility
  wrappers that delegate composition/reading to `ailh-boot` and translate
  bootstrap errors to `invalid-management-profile`.
- Architecture guards classify `ailh-boot` as a host/application package,
  forbid capability/application edges to it, enforce its exact
  kernel/platform/foundation dependency set, and require CLI mode startup and
  services/profile delegation to use the host; `:ailh-boot` tests cover profile
  composition, host/plugin-tree lifecycle, mode launch, and services
  integration.

Delivered AP2-02:

- Added `plugin-descriptor-source-type` with `:built-in`/`:external` source
  types and exported `+plugin-source-type-built-in+`/
  `+plugin-source-type-external+`; external `plugin.sexp` manifests remain
  `:external` and cannot claim built-in provenance. Built-in descriptors
  report an implicit manifest in `plugin-bundle-report` and pass the same
  manifest/runtime compatibility checks.
- Added the built-in core plugin catalog in `ailh-boot`
  (`src/boot/core-catalog.lisp`): `builtin-core-plugin-manifests`,
  `builtin-core-plugin-descriptors`, `core-plugin-catalog`,
  `default-core-plugin-catalog`, built-in bundles (`:core-base`,
  `:core-context`, `:core-tools`, `:core-execution`, `:core-model`),
  dependency-aware bundle assembly (`core-plugin-bundle-assembly`,
  `assemble-core-plugin-bundles`), duplicate/conflict detection, and
  `core-plugin-catalog-report` compatibility/bundle diagnostics.
- Seeded the catalog with ten built-in core capability descriptors backed by
  exported `ailh-runtime` core capability plugin factories; external
  descriptors with a duplicate id are reported as `:duplicate-plugin-id`
  conflicts, and incompatible built-ins report structured compatibility
  issues.
- `bootstrap-host` owns a `core-plugin-catalog` (`bootstrap-host-core-catalog`)
  and `bootstrap-load-core-plugin-bundles` loads selected built-in bundles into
  the host catalog/kernel without auto-starting them or silently shadowing an
  external descriptor. `bootstrap-plugin-tree` exposes core plugin/bundle ids.
- Management `plugin-why`/`plugin-doctor` accept a built-in catalog, resolve
  built-in plugins without user plugin directories, include source type,
  bundle membership, duplicate-conflict and compatibility diagnostics, and
  preserve existing external store behavior when no catalog is supplied.
- Services `plugin list/why/doctor` and health reports merge the host/default
  built-in catalog with the external plugin store; CLI output remains
  backward compatible with additive `source=`/`source:` fields.
- Tests cover descriptor source types, catalog validation/duplicates,
  conflict/incompatibility diagnostics, bundle ordering/cycle/missing
  dependency diagnostics, host core bundle loading/start/stop, management and
  CLI plugin list/why/doctor over an empty external store.

Delivered AP2-03:

- Extended the layered profile config with additive `:plugins`,
  `:plugin-bundles`, and `:disabled-plugin-bundles` keys and added
  `src/boot/plugin-tree.lisp` to validate and compose the effective plugin
  tree. Plugin rows support `:id`, `:plugin`, `:config`, `:disabled`,
  `:replace`, and `:service-binding`; new rows require `:plugin`, existing rows
  merge by row id, `:config` recursively merges (explicit NIL clears), and
  changing a row's plugin id requires `:replace t` or fails closed with
  layer/key/source attribution and migration guidance.
- Core bundles (default `:core-base`) seed default rows and service bindings;
  duplicate active plugin ids and duplicate active service bindings are
  rejected, disabled/replaced options are validated, and every row keeps
  traceable `:bundles`/`:sources` (bundle and layer provenance), `:status`,
  `:active-p`, and `:replaced-plugin` metadata. Effective trees expose rows,
  active row ids, active plugin ids, service bindings, and issues.
- `bootstrap-profile`/`compose-bootstrap-profile` and management
  `profile-composition` expose the effective plugin tree and explicit-tree
  flag; effective `:plugins` contains sanitized canonical rows, and
  `bootstrap-profile-dump`, `profile-composition-dump`, and CLI `--dump-config`
  include `:plugin-tree` with traceable layer/bundle sources.
- Added `bootstrap-activate-plugin-tree`: active rows are loaded by plugin id
  (not row order) after external descriptor discovery, row `:config` is passed
  as factory initargs, disabled rows are excluded, and startup delegates to the
  kernel's dependency/service activation. The report returns active rows,
  loaded plugins, start order, waiting/degraded plugins, and the effective tree.
  Errors mark the host failed and include row/plugin attribution.
- Services profile loading uses the explicit plugin tree as authoritative when
  configured (plugin directories supply descriptors for active rows only) and
  retains the legacy `:plugin-directory` discovery/load path for older profiles
  without plugin-tree keys. Tests cover defaults, patches, disable/replace/
  config merge, service-binding conflicts, bundle selection, dump output,
  dependency-driven start order independent of row order, disabled/excluded
  rows, and explicit-tree precedence; architecture guards enforce the new
  boundaries.

Delivered AP2-04:

- Added generic host service registration/resolution to the capability-free
  bootstrap host: `bootstrap-register-service`, `bootstrap-unregister-service`,
  `bootstrap-resolve-service`, `bootstrap-resolve-services`,
  `bootstrap-service-bound-p`, and `bootstrap-host-service-ids`. Host services
  live in the kernel service registry with contract-version validation
  (`bootstrap-service-error` carries service id, required/available contract
  versions, and mode); duplicate registration and plugin-owned replacement
  fail closed; host-tracked effects are disposed in reverse order during
  `bootstrap-shutdown` after the kernel stops the plugin tree.
- Extended mode launch with service resolution: modes can declare required
  host services (`bootstrap-register-mode :services`), requirements are
  inspectable via `bootstrap-mode-required-services`, and
  `bootstrap-launch-mode` resolves them before invoking the launcher and
  exposes the resolved plist via `bootstrap-host-mode-services`. Service
  resolution or launcher failure restores the previous mode, mode history, and
  mode services.
- Added `src/services/host-composition.lisp` before `services/profile` to own
  host capability composition: `compose-host-control-plane`,
  `compose-host-session-backend`, `compose-host-runtime`,
  `compose-host-control-host`, and `compose-host-profile-services`.
  `make-headless-profile`/`load-headless-profile` register standard host
  services (`:host/control-plane`, `:host/session-backend`, `:host/runtime`,
  `:host/control-host-factory`) before explicit plugin-tree activation;
  control host construction is resolved through the factory service.
- `make-profile-control-host`/`make-profile-application-service` resolve the
  control-host factory service from the profile host instead of assembling
  control hosts in `services/application`; `application-service-launch-mode`
  resolves mode requirements and exposes
  `application-mode-required-services`, `application-service-mode-services`,
  and `application-service-resolve-host-service`. The CLI fallback profile now
  composes through `load-headless-profile nil :composition :headless` instead
  of directly constructing a headless profile.
- CLI tracks bootstrap hosts owned by CLI-created profiles separately from
  supplied profile objects; cleanup shuts down owned hosts (stopping the plugin
  tree in reverse dependency order and disposing host services) before closing
  owned runtimes. Supplied profile ownership and repeated CLI invocations
  remain unchanged.
- Tests cover host service registration/injection/replacement/contract
  failures/disposal, mode service resolution overrides and rollback, profile
  host service resolution across all host modes (`:headless`, `:tui`,
  `:serve`, `:control`, `:socket`, `:acp`, `:sdk`), reverse dependency-order
  plugin shutdown, and owned-host cleanup; architecture guards enforce the
  composition and entrypoint boundaries.

Delivered AP2-05:

- Added protected/trusted service contracts in `src/boot/service-protection.lisp`
  for security (``:security-manager``, ``:security-policy``), execution
  (``:execution-service``, ``:execution``), approval
  (``:approval-service``, ``:approval``), policy (``:policy-service``,
  ``:policy``), and session persistence (``:session-persistence``,
  ``:session-backend``, ``:persistence-service``), with contract versions,
  categories, required plugin permissions, and descriptor/contract helpers.
- Extended kernel plugin descriptors/manifests with validated additive
  `:permissions` metadata (non-empty symbol/string list, normalized keywords,
  duplicate rejection), and plugin instances with permission, source-type, and
  trusted metadata populated by `catalog-load-plugin`. Built-in core catalog
  descriptors now declare their service contracts and protected permissions;
  external plugins are trusted only when explicitly authorized.
- Added kernel protected service registration (`kernel-register-protected-service`,
  `kernel-protected-service-contract`) and fail-closed enforcement in both
  `plugin-provide-service` and scoped `scope-provide-service`: providing a
  registered protected service requires a trusted plugin, the contract's
  required permission, and a compatible contract version, otherwise
  `protected-service-violation` is signaled. `make-bootstrap-host` registers
  the protected contracts on the host kernel.
- Extended layered profile/plugin-tree composition with additive
  `:trusted-plugins` authorization. Active rows whose binding or declared
  descriptor service contracts touch a protected service fail closed unless a
  built-in descriptor has the required permission, or an external plugin is
  explicitly listed in `:trusted-plugins` and declares the permission; profile
  tree dumps and effective profiles expose `:trusted-plugins`, and
  service-bindings report `:protected-p`/`:required-permission`.
  `bootstrap-activate-plugin-tree` and legacy `bootstrap-load-plugins` enforce
  the same rules before loading, pass `:trusted-p`, and signal
  `bootstrap-protected-service-error` with row/plugin/service/category/
  required-permission/trusted diagnostics.
- Added management profile schema support for `:trusted-plugins`, manifest
  `:permissions` serialization, and `plugin-why`/`plugin-doctor` diagnostics
  (`:permissions`, `:protected-services`,
  `:missing-protected-service-permission`,
  `:protected-service-authorization-required`), with readable report lines.
- Tests cover permission normalization and protected provision enforcement at
  the kernel, profile validation/trust authorization, tree/effective-profile
  dump fields, activation and legacy-load trust behavior, and management
  diagnostics; architecture guards enforce the protected-service boundaries.

Delivered AP2-06:

- Added `src/boot/diagnostics.lisp` and extracted the bootstrap host class into
  `src/boot/host.lisp`. `bootstrap-host-diagnostics` returns deterministic
  reports (`:ok`, `:stage`, `:state`, `:code`, `:issues`, `:summary`) with
  stable `:code` keywords for missing services, disabled required plugins,
  provider incompatibility, bundle errors, partial startup, and missing
  required plugins. Issues include structured context (plugin/service/bundle/
  row/dependency/provider ids, contract versions, reasons, stages, messages)
  and normalized ordering.
- Added fail-fast checks to `bootstrap-activate-plugin-tree`,
  `bootstrap-start`, and `bootstrap-load-core-plugin-bundles`, plus
  `bootstrap-fail-fast-error` (code/stage/issues/context readers) and
  `bootstrap-error-code`/`bootstrap-error-issues` on the bootstrap error
  hierarchy. `bootstrap-service-error` missing/incompatible resolutions and
  core bundle errors carry the same stable codes.
- Static diagnostics inspect active/disabled plugin tree rows, descriptor and
  dependency version compatibility, required service provider contracts,
  disabled providers/dependencies, and core bundle assembly; runtime diagnostics
  add kernel waiting reasons and partial-startup detection after kernel start.
  Failures roll back running kernels (stopping started plugins and disposing
  scopes), dispose host service effects, mark the host failed, and retain
  failure diagnostics for later inspection.
- Connected diagnostics to health/doctor/config dumps: `bootstrap-plugin-tree`
  and `bootstrap-host-health` expose `:diagnostics`/`:issues`; management and
  services health reports merge bootstrap issues and format stable codes;
  `plugin doctor` appends bootstrap issues and reports; CLI `--dump-config`
  includes the `:diagnostics` report. Text formatters print lowercase stable
  codes, and condition reports include codes and issue details.
- Tests cover missing services, disabled required plugin dependencies and
  service providers, provider/contract/runtime incompatibility, runtime waiting
  detection, bundle/profile/bundle-load errors, partial startup cleanup,
  health/doctor/config-dump integration, CLI dump diagnostics, and architecture
  boundary guards.

Exit gate AP2:

- Minimal host plus a base bundle boots a working minimal runtime.
- Existing example profiles boot through a compatibility path and dump a
  plugin tree.
- An optional core plugin can be disabled or replaced without breaking the
  kernel; protected-service bypass attempts fail closed.
- Existing M24 profile/bundle/patch/plugin-store tests remain green.

## 8. AP3 — Service contracts and pilot core plugins

Goal: prove the protocol-library plus provider-plugin model with a small set of
core plugins and reuse one template across capabilities.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| AP3-01 | Audit and finalize service contracts: interface/system ownership, service IDs, contract versions, event names, required/optional dependencies, and consumer dependencies that avoid concrete implementation packages. | P1 | M | AP1, AP2 | A contract inventory exists; consumers depend only on protocol/interface systems; architecture guards verify no implementation edge. | Done |
| AP3-02 | Implement pilot core plugins for observability, skills, and the LLM gateway, plus at least one provider plugin; use shared config specs, plugin scope/effects, health, and diagnostics. | P1 | L | AP3-01 | At least three capabilities are provided by built-in core plugins, can be disabled/replaced via profile, and preserve existing behavior. | Done |
| AP3-03 | Verify plugin contribution end to end: plugins contribute tools, prompt sections, skills, and providers into scoped registries; agents resolve them without manual context injection. | P1 | M | AP1-05, AP2-03 | Agent-visible contributions change when plugins start/stop; different agent scopes remain isolated; existing M19/M24 tests pass. | Done |
| AP3-04 | Add replacement and rollback tests for pilot plugins: profile patch swaps model provider, skills, observability sink; failure rolls back; consumers observe the new provider or explicit error. | P1 | M | AP3-02, AP3-03 | Replace, rollback, disable, and re-enable paths are covered; no leaked resources; diagnostics identify active provider. | Done |

Delivered AP6-06:

- Removed dead transitional All-Plugin compatibility factories with no runtime
  callers: the ten `make-core-*` capability factory exports from `ailh-runtime`,
  `make-builtins-core-plugin` from `ailh-builtins`, and
  `make-mcp-integration-core-plugin` / `make-lsp-integration-core-plugin` from
  `ailh-integrations`. Built-in catalog descriptors already reference domain
  plugin factories; architecture guards assert the removed symbols stay absent.
  Legacy profile composition inputs, plugin-directory discovery, and
  `runtime-capability-plugin` remain active compatibility adapters under the
  AP5-04 policy because the documented removal conditions (versioned breaking
  change, ADR, migration guide, elapsed migration window) still apply.
- Refreshed the RFC implementation audit in `docs/rfc-0001-0006-core-status.md`
  and `docs/rfcs/README.md` with per-RFC status, implementation locations,
  verification suites, deferred areas, and All-Plugin completion status; updated
  RFC-0001–RFC-0006 implementation status headers (RFC-0004 now records AP0–AP6
  delivered), README current status/limitations, user/developer guides,
  architecture/configuration/compatibility docs, roadmap, inventory, package
  dependencies, architecture baseline, release notes, and changelog. No
  unresolved TODO/FIXME markers remain in production source, scripts, or tests
  (`:TODO_WRITE` is a model-facing tool identifier).
- Ran the full final quality gate: `./scripts/check.sh` passes with zero
  compiler warnings, 32734 FiveAM checks (32732 pass, 2 opt-in live-provider skips, 0 fail), 7 Emacs ERT tests, documentation consistency, benchmark/stability, coverage
  (67.7%), and reproducible release checks. Production metrics become 39
  packages, 217 edges, 0 cycles, 5918 exports (`ailh-runtime` 171,
  `ailh-builtins` 59, `ailh-integrations` 185; `ailh-boot` 149), 453 source
  files, and 126319 lines; service contracts remain 55 active with 23 protected.
- Added ADR-0183.

Delivered AP6-05:

- Added `t/architecture/all-plugin-compliance-tests.lisp` (suite
  `:ailh-all-plugin-compliance`) consolidating the five AP6-05 compliance
  surfaces: package dependency guards restricted by reviewed role allowlists;
  host allowlist equality against the package-graph application/UI layers with
  default-deny fixture checks for unclassified packages and capability-to-host
  imports; an AST-based no-direct-constructor allowlist covering 33 replaceable
  core constructors and 111 reviewed sites with seeded scanner checks; a
  built-in core plugin contract matrix covering all 44 catalog descriptors/20
  systems (contract test file registration/references, service contract
  inventory, factory instantiation and declared-contract parity, 23 protected
  contracts); and a tree boot matrix covering every catalog core bundle with
  `:core-base`, all shipped profile compositions, all six shipped profile
  examples (offline-sanitized placeholders/MCP startup), and all alternate
  file storage provider rows with load/start/health/shutdown/cleanup
  assertions.
- Extended `scripts/all-plugin-boundary-check.lisp` to print the reviewed host
  allowlist, reject duplicate role-allowlist entries, and keep default-deny
  package classification; added boundary fixture tests for unclassified
  package and capability-to-host rejection. `./scripts/check.sh` fails
  automatically through the full FiveAM `:ailh` suite and the all-plugin
  boundary guard.
- No production source, package, edge, export, or service contract changes:
  metrics remain 39 packages, 217 edges, 0 cycles, 5931 exports
  (`ailh-boot` 149), 453 production source files, and 126420 production lines;
  service contracts remain 55 active with 23 protected.
- Added ADR-0182 and updated architecture/developer/baseline/inventory/package/
  release documentation.

Delivered AP6-04:

- Extended `scripts/benchmark.lisp` / `./scripts/bench.sh` with deterministic
  plugin-tree resolution, bootstrap-host startup (warmed ASDF), scoped service
  lookup (override, singleton cache reuse, disposal/replacement invalidation),
  prompt assembly, and agent create/run split workloads; committed reference
  output in `docs/performance-baseline.sexp` and documented all fields,
  invariants, baseline values, and caching/regression strategy in
  `docs/performance.md`.
- Added child-overlay effective service-definition caching with per-registry
  mutation generations and descendant invalidation; register/unregister/dispose
  clear singleton and lookup caches, detached overlays bypass the cache and
  revalidate parent definitions, and `service-registry-find` keeps root tables
  direct.
- Made scoped prompt section merging and prompt snapshot rendering linear-time
  while preserving ordering/digests and re-resolving dynamic sections.
- Added `t/kernel/performance-caching-tests.lisp` (suite
  `:ailh-performance-caching`) covering singleton/effective-definition cache
  hits, missing-entry invalidation, child overlay shadow/restore, parent
  replacement, explicit reset-cache, scope disposal, detached overlay parent
  replacement, and linear prompt registry/snapshot ordering.
- Added ADR-0181 and updated architecture/developer/performance/baseline/
  package/inventory/compatibility/release documentation. Production metrics
  are 39 packages, 217 edges, 0 cycles, 5931 exports (`ailh-boot` 149), 453
  source files, and 126420 lines; service contracts remain 55 active with 23
  protected.

Delivered AP6-03:

- Added [Security review and threat model](security-review.md) covering assets,
  trust boundaries, untrusted inputs, the six AP6-03 surfaces (protected
  services, external plugin trust, manifest parsing safety, secret redaction,
  profile overrides, tool/execution boundaries), evidence/test matrix, residual
  risks, and change checklist.
- Added `t/plugins/security-review-tests.lisp` (suite `:ailh-security-review`,
  58 checks) with adversarial/misconfigured plugin cases: manifest `#.`
  reader-eval rejection, cyclic/deep/oversize manifests, external source-type
  spoof rejection, direct/out-of-lifecycle protected service registration and
  scope override fail-closed checks, wrong/cleared profile trust and
  unauthorized row identity replacement, secret redaction across bootstrap/
  composition/application-service/CLI dump and inspect surfaces while real
  effective values stay intact, and plugin tool contribution through
  handler/permission/approval guarded pipeline.
- Hardened manifest parsing in `load-plugin-descriptor`: 1 MiB default file
  limit (optional `:max-bytes`), 32 depth, 16384 nodes, 1 MiB string/symbol
  length bounds, cycle/shared-structure rejection, UTF-8 with standard
  readtable and `*read-eval* nil`.
- Hardened protected service provisioning by propagating the owning kernel
  through service registries (including scope overlays) and enforcing
  protected contracts in `service-registry-register` using the kernel
  lifecycle plugin identity, closing out-of-lifecycle scope and direct registry
  bypasses including spoofed `:owner` metadata.
- Added schema/heuristic secret redaction (`bootstrap-redact-profile-values`)
  at bootstrap/composition/application dump and host/control environment
  inspect boundaries; schema-marked secret fields and literal
  `:headers`/`:environment` values become `"[REDACTED]"` while runtime/
  effective accessors retain real values.
- Added ADR-0180 and updated architecture/developer/user/configuration/
  compatibility/inventory/baseline/package/release documentation. Production
  metrics are 39 packages, 217 edges, 0 cycles, 5931 exports (`ailh-boot` 149),
  453 source files, and 126371 lines; service contracts remain 55 active with
  23 protected.

Delivered AP6-02:

- Added `t/kernel/lifecycle-fault-injection-tests.lisp` (suite
  `:ailh-lifecycle-faults`) with startup/initialize failure, startup rollback
  with failing stop, bulk shutdown stop failure, transactional unload/replace
  failure and rollback-failed, service disappearance/waiting/degraded
  recovery, provider stop-failure consumer restore/restart failure, and
  bootstrap-host startup/shutdown failure coverage. Tests create real worker
  threads and child processes plus child scopes/effects and assert exact-once
  cleanup, terminated threads/processes, disposed scopes, and cleaned context
  keys.
- Hardened kernel failure paths: failed initialize/start restores the context
  snapshot before re-signaling; failed kernel-start restores the original
  context snapshot; transactional unload/replace retains the old plugin scope
  for rollback; bulk stop and startup rollback still dispose the plugin scope
  best-effort after a stop failure so shutdown does not leak threads, processes,
  services, or scopes. Plugins record their last lifecycle failure internally.
- `kernel-health-check` now reports `:failed` plugins as `:unhealthy` with
  `:error` and a `:plugin-failed` issue (without invoking `plugin-health`);
  management `plugin-why`/`plugin-doctor`/health summaries report the failed
  plugin and actual cause even when the kernel stopped after failed startup.
  Control diagnostics inherit the same health issues through existing merge
  logic.
- Added ADR-0179 and updated architecture/developer/user/roadmap/inventory/
  compatibility/release/baseline/package documentation. Production metrics
  remain 39 packages, 217 edges, 0 cycles, 5930 exports, 453 source files, and
  126147 lines; service contracts remain 55 active with 23 protected.

Delivered AP6-01:

- Added versioned session metadata `:plugin-composition` (schema version 1)
  recording plugin IDs, versions, statuses, declared service contracts, and
  effective service providers with contract versions and protected flags.
  `bootstrap-host-plugin-composition` captures the active bootstrap-host
  composition; services expose it through inspect/diagnostics/dump-config, and
  control adds `:inspect/plugin-composition` plus
  `control-host-plugin-composition`.
- Session create/agent-bound session creation records current composition;
  `validate-session-plugin-composition`, `migrate-session-plugin-composition`,
  `session-plugin-composition-report`, and
  `assert-session-plugin-composition-compatible` define schema validation,
  legacy-unrecorded migration, and compatibility comparison (fatal for missing
  plugins/services or incompatible contract versions; non-fatal for compatible
  version/provider changes). Replay/fork/export/import validate or migrate,
  control `:session/replay` fails with `:composition-incompatible` on
  incompatible hosts, and export/replay return composition plus report.
- Added focused session/control/services/CLI/architecture tests, ADR-0178,
  error-code docs, and refreshed baseline/package/inventory/compatibility/
  release documentation.
- Production metrics are 39 packages, 217 edges, 0 cycles, 5930 exports, 453
  source files, and 126056 lines; service contracts remain 55 active with 23
  protected.

Delivered AP5-05:
- Migrated all shipped profile templates (`profile.sexp.example`,
  `plugin-tree.sexp.example`, `equity-research.sexp.example`,
  `market-mcp.sexp.example`, `live-acceptance-deepseek.sexp.example`,
  `live-acceptance-openai.sexp.example`) to `:plugin-bundles` plus
  `:plugins` rows with zero deprecation warnings; added profile-row support for
  `:core/builtin-tools` `:web-config` (safe plist coercion, service exposure,
  and runtime readiness/effective-config/fallback resolution), provider
  `:model-capabilities`, and explicit-tree external descriptor discovery from
  the default per-user plugin store/profile `:plugin-directories`
  (`bootstrap-discover-plugins`) without legacy auto-loading. Updated
  market-MCP/live-acceptance helpers to read plugin-row provider/MCP settings
  while preserving legacy compatibility.
- Updated `docs/user-guide.md`, `docs/configuration.md`,
  `docs/developer-guide.md` (new core/extension plugin authoring section),
  `docs/architecture.md`, `docs/core-plugin-template.md`, `examples/README.md`,
  `examples/plugins/hello/README.md`, and `README.md`; added ADR-0177 and
  refreshed baseline/package/inventory/matrix/release notes.
- Focused tests cover migrated example composition and boot, row-based
  provider/web/MCP configuration, explicit-tree default-store plugin discovery,
  hello bootstrap-host/profile-row loading, and market-MCP helper row parsing.
  Production metrics are 39 packages, 217 edges, 0 cycles, 5911 exports, 451
  source files, and 125327 lines; service contracts remain 55 active with 23
  protected.

Delivered AP5-04:

- Added capability-free deprecation diagnostics/policy in
  `src/boot/deprecation.lisp`: stable warning codes
  (`:deprecation/profile-field`, `:deprecation/plugin-directory`,
  `:deprecation/runtime-capability-plugin`), per-field replacement/migration
  guidance, `bootstrap-deprecation-policy` (migration window AP5-04 through
  AP6-06 plus one minor release, removal conditions), profile/host
  deprecation accessors, and warning-only diagnostics that preserve
  boot/fail-fast behavior.
- Extended `bootstrap-host-diagnostics` with `:warnings`/`:deprecations`,
  `:warning-summary`, and `:deprecation-policy`; included `:deprecations` in
  profile/composition dumps and warnings in health, plugin doctor, CLI
  `diagnostics summary`, and `--dump-config`.
- Marked `runtime-capability-plugin`/`make-runtime-capability-plugin`
  deprecated with the `runtime-capability-plugin-deprecated` warning condition
  and the new kernel `plugin-deprecation-diagnostics` hook (export budget
  420 to 421); bootstrap diagnostics include legacy capability plugin
  warnings.
- Added `examples/profiles/plugin-tree.sexp.example` using `:plugins` rows and
  `:plugin-bundles` with zero deprecation warnings; legacy examples still boot
  and report migration guidance (AP5-05 migrates them). Documented the
  deprecation path in configuration/user/architecture/developer docs and
  ADR-0176.
- Focused tests cover policy/removal conditions, legacy field and
  plugin-directory warnings, shipped-example guidance, clean plugin-row
  profiles, CLI/dump diagnostics, and runtime-capability-plugin host
  diagnostics. Metrics: 39 packages, 217 edges, 5908 exports (`ailh-boot`
  138 to 146, `ailh-kernel` 420 to 421, `ailh-runtime` 177 to 180,
  `ailh-management` 61 to 62), 451 source files, 125210 lines; service
  contracts remain 55 (55 active, 23 protected).

Delivered AP5-03:

- `application-service` construction and `ensure-application-service` accept a
  bootstrap host directly, resolving control-host factory and runtime through
  host services; control/ACP/SDK protocol adapters accept `:bootstrap-host` and
  the Emacs/SLY default bridge installs/clears a host-backed service via
  `protocol-install-bootstrap-host`/`protocol-clear-bootstrap-host`.
- Services host composition injects a detachable environment inspector into
  control hosts; control diagnostics and new additive query methods
  (`:inspect/plugin-tree`, `:inspect/service-providers`,
  `:inspect/waiting-reasons`, `:inspect/effective-config`, `:inspect/health`)
  expose bootstrap-host plugin tree, service providers, waiting/degraded
  reasons, effective config, and combined health. CLI adds `inspect` targets,
  and `--dump-config` prints the adopted effective plugin tree with sanitized
  runtime-translated config plus `:effective-config`.
- Added focused services/control/protocol/CLI tests and the
  `ap5-bootstrap-host-entrypoints-and-inspect-boundaries` architecture guard.
  Production metrics become 39 packages, 217 edges, 0 cycles, 5895 exports
  (`ailh-control` 224 to 229, `ailh-protocols` 45 to 47), 450 source files, and
  124782 lines; service contracts remain 55 (55 active, 23 protected).

Delivered AP5-02:

- Split concrete capability/provider adapter responsibilities out of
  `ailh-services` into the host/application `ailh-application` system/package
  (`src/application/`: `providers`, `sessions`, `attachments`, `orchestration`,
  `recovery`). `ailh-services` keeps its 190-symbol host-facing public facade,
  service-owned conditions/error classification, and control-error translation,
  and now depends on `ailh-application` instead of `ailh-llm`,
  `ailh-llm-providers`, `ailh-session`, `ailh-context`, `ailh-content`,
  `ailh-observability`, `ailh-orchestration`, `ailh-product-adapter`, and
  `ailh-persistence`.
- Application adapters preserve public behavior and errors through wrapper
  translation (`application-error` to `invalid-cli-arguments`, unchanged
  session metrics/OTLP/recovery/provider/routing outputs); direct
  `:host/control-host-factory` resolution and host-service routing remain
  unchanged for CLI/control callers.
- Updated host/application role and layer guards, service-contract consumer
  attribution, package/system boundary checks, and docs. Added
  `t/services/services-extraction-tests.lisp` host/adapter/error compatibility
  tests and
  `t/architecture/architecture-tests.lisp` `ap5-application-services-capability-adapter-split`.
  Production metrics become 39 packages, 217 edges, 0 cycles, 5888 exports,
  450 source files, and 124452 lines (`ailh-application` 23 exports); service
  contracts remain 55 (55 active, 23 protected).

Delivered AP5-01:

- Kept `ailh-runtime` as a host assembly coordinator rather than adding a core
  runtime plugin/service; production profile boot now owns plugin-tree
  composition and passes kernel service resolution into runtime assembly.
- `load-headless-profile` installs the compatibility runtime capability
  bridge, translates runtime/profile configuration into core plugin row config
  (including workspace/instructions, context budgets/compaction/spill,
  security/execution approval policy and execution configs, tool executor
  policy/sandbox, model gateway, agent manager, builtin web config, skill
  layers, workflow directories, subagent limits/backend, MCP/LSP servers and
  sampling), adopts the translated tree on the bootstrap host, and activates
  or starts core plugins before runtime creation. Explicit plugin trees remain
  authoritative; default trees gain runtime-enabled builtin/orchestration/MCP/
  LSP rows while explicit rows keep config precedence.
- Added `bootstrap-adopt-plugin-tree` and runtime helper exports for skill
  layers, workflow directories, subagent session backend, and MCP sampling.
  `make-runtime` accepts `:service-registry` and resolves prompt/context,
  storage, security/execution, tools/executor, model-gateway, agent-manager,
  workflow/subagent, orchestration, and integration services through kernel
  service contracts; `runtime-capability-registry` remains a compatibility
  mirror/fallback only. Legacy direct `make-runtime`, default/empty explicit
  trees, and capability plugins remain compatible.
- Extended plugin injection surfaces for builtin web config/transport/search,
  execution terminal/run-code/worktree configs, skill layers, and attachment
  provider limits without changing service IDs or contract versions.
- Added `t/plugins/runtime-host-composition-tests.lisp` (suite
  `:ailh-runtime-host-composition`) covering production profile plugin start
  and service identity, translated config values, explicit row precedence,
  explicit-empty-tree fallback, capability bridge parity, and service
  type/fallback validation. Production metrics become 38 packages, 216 edges,
  0 cycles, 5865 exports, 443 source files, and 124253 lines (`ailh-boot` 137
  to 138, `ailh-runtime` 173 to 177); service contracts remain 55 (55 active,
  23 protected).

Delivered AP4-07:

- `runtime-create-agent` now always creates an owned child context and child
  scope per agent under the explicit runtime scope, inferred registry scope, or
  as a standalone scope. Parent/kernel contributions remain dynamically
  inherited while preset and local contributions stay isolated per agent.
- Added `agent-preset`/`make-agent-preset`/`agent-preset-from-data`
  (`src/runtime/agent-preset.lisp`), runtime `:agent-preset` defaults, and
  per-agent `:preset`/`:preset-overrides` layering for model/system-prompt
  defaults and scoped tool/prompt/skill/provider contributions. Explicit
  keyword arguments take precedence over preset fields.
- Added `dispose-agent`, `agent-disposed-p`, ownership flags, `agent-disposed`
  condition, and runtime agent tracking (`runtime-agents`, runtime diagnostics
  `:agents`). Disposal is idempotent, cancels runs, disposes only owned child
  scope/contexts, preserves event/session history, and is wired into
  `runtime-close` and control-host agent unregister.
- Added lifecycle instance child scope/context ownership
  (`ensure-agent-instance-scope`, `agent-instance-scope`) and
  `dispose-agent-instance` with direct disposal transitions, persisted state,
  and `:agent-instance-disposed` events. The default lifecycle builder passes
  instance scope/context into agent construction.
- Added `t/plugins/agent-scope-isolation-tests.lisp` (suite
  `:ailh-agent-scope-isolation`) covering concurrent agents, scope/context
  isolation, root inheritance, preset overrides, scoped registries, disposal,
  history retention, runtime-close cleanup, and lifecycle instance cleanup.
  Production metrics become 38 packages, 216 edges, 0 cycles, 5860 exports, 443
  source files, and 123720 production lines (`ailh-agent` 277 to 282,
  `ailh-agent-lifecycle` 169 to 172, `ailh-runtime` 154 to 173); service
  contracts remain 55 (55 active, 0 reserved, 0 planned) with 23 protected
  contracts.

Delivered AP4-06:

- Extended `:core/skills` in `ailh-skills` (`src/skills/plugin.lisp`) to install
  the layered skill catalog context binding (`:ailh-skills/catalog`) alongside
  the preserved `:ailh-orchestration/skill-registry` registry binding, with
  scope-owned cleanup and `context-skill-catalog`.
- Added `:core/workflow` in `ailh-workflow` (`src/workflow/plugin.lisp`):
  publishes `:workflow-registry` (context `:ailh-workflow/registry`), validates
  `:workflow-directories`, safely loads `workflow.sexp` descriptors with
  `*read-eval* nil`, bounded size, and trailing-data rejection, and reuses
  supplied/context registries so existing durable workflow events and
  projections remain unchanged.
- Added `:core/orchestration-scheduler` and `:core/subagent-manager` in
  `ailh-orchestration` (`src/orchestration/plugin.lisp`): the scheduler
  publishes `:orchestration-scheduler` with `:max-concurrent`/`:policy`
  config; the subagent manager publishes `:subagent-manager` with
  `:max-active-subagents`/`:max-depth`, optional `:session-persistence` backend
  reuse, provider registry reporting, and active-child quiescing on stop.
- Added `:core/orchestration` in `ailh-product-adapter`
  (`src/product-adapter/plugin.lisp`): requires `:tool-registry`,
  `:tool-executor`, `:skill-registry`, `:workflow-registry`, and
  `:subagent-manager` (optional `:session-persistence`), publishes
  `:orchestration-runtime` (context `:ailh-orchestration/runtime`), contributes
  missing 28 orchestration product tools/definitions/handlers/permissions with
  owned-entry cleanup, and honors `:register-tools-p`.
- Runtime assembly (`src/runtime/runtime.lisp`) prefers the plugin skill
  catalog, workflow registry, subagent manager, and orchestration runtime when
  present; disabling `:core/orchestration` while component plugins remain
  active still lets runtime compatibility fallback construct the orchestration
  runtime from those plugin services. Direct fallback/reload remains until
  AP5-01.
- The catalog grows to 44 descriptors and adds the opt-in
  `:core-orchestration` bundle (10 rows). Service contracts grow to 55
  (55 active, 0 reserved, 0 planned) with 23 protected contracts unchanged by
  adding `:workflow-registry`, `:orchestration-scheduler`, and
  `:subagent-manager` and activating `:orchestration-runtime` with required
  tool/skill/workflow/subagent services. Added
  `t/plugins/orchestration-core-plugin-tests.lisp` (suite
  `:ailh-orchestration-plugins`) covering catalog/config validation, plugin
  services/context/health/diagnostics, workflow/skill directory loading,
  scheduler/task and workflow durable projections, runtime reuse/fallback,
  optional plugin/bundle disable, tool cleanup on stop, restart, and shutdown.
  Existing M15/M23/M35 suites pass unchanged. Production metrics become 38
  packages, 216 edges, 0 cycles, 5833 exports, 442 source files, and 123082
  production lines (`ailh-orchestration` 474 to 482, `ailh-workflow` 102 to
  106, `ailh-skills` 56 to 58, `ailh-product-adapter` 35 to 38).

Delivered AP4-05:

- Added the core agent loop service in `ailh-agent` (`src/agent/plugin.lisp`):
  `:core/agent-loop` publishes `:agent-loop` (context key
  `:ailh-agent/agent-loop`) with `agent-loop`, `default-agent-loop`,
  `agent-loop-build-runtime`, and `agent-loop-run` protocol objects. The
  default build delegates to `make-agent`, while default run entry calls the
  stable `ailh-agent-protocol` `agent-runtime-run` generic; alternate loop
  plugins can return any protocol-only runtime and override run behavior.
- Added core agent registry and lifecycle manager plugins in
  `ailh-agent-lifecycle` (`src/agent/lifecycle/plugin.lisp`):
  `:core/agent-registry` publishes `:agent-registry` (context key
  `:ailh-agent-lifecycle/agent-registry`); `:core/agent-manager` requires
  `:agent-registry`, `:agent-loop`, and `:model-gateway`, optionally resolves
  `:persistence-service`, reuses/creates `agent-manager` with injected registry
  and loop, publishes `:agent-manager`, installs the compatibility context key
  `:ailh-runtime/agent-manager`, and bridges the runtime capability. Lifecycle
  runs, pause/resume, checkpoints, and recovery now flow through plugin
  services; `make-agent-manager` accepts `:registry` and `:agent-loop` with
  existing defaults preserved for compatibility.
- Kept `ailh-agent-protocol` unchanged and stable: lifecycle execution uses the
  configured `:agent-loop` service and its default run path delegates to
  `agent-runtime-run`. `run.lisp` accepts protocol-only runtimes returned by an
  alternate loop, handles their checkpoint/event-position fallbacks, and still
  falls back to concrete `make-agent`/`run-agent` only when no loop service is
  injected. Runtime capability resolution prefers the plugin manager and context
  keys; `runtime-create-agent` builds through the active `:agent-loop` service
  when present. The catalog grows to 40 descriptors, `:core-base` to 29 rows
  (adding `:core/agent-registry` and `:core/agent-loop`), and the inventory to
  52 contracts (51 active, 0 reserved, 1 planned) with 23 protected contracts.
  Added `t/plugins/agent-core-plugin-tests.lisp` (suite
  `:ailh-agent-plugins`) covering catalog/config validation, service and
  runtime bridge publication, managed lifecycle/pause/resume/checkpoint/recovery,
  disabled-manager fallback, stable protocol delegation, alternate loop mount,
  and clean shutdown.

Delivered AP4-04:

- Added tool core plugins in `ailh-tools` (`src/tools/plugin.lisp`):
  `:core/tool-registry` reuses or creates a `tool-registry`, attaches the
  kernel root scope so scoped `:TOOL` contributions apply and unwind, installs
  the compatibility context binding `:ailh-runtime/tool-registry`, publishes
  `:tool-registry`, and bridges the runtime capability;
  `:core/tool-executor` requires `:tool-registry`, `:security-manager`, and
  `:execution-service`, validates approval/sandbox/workspace/timeout config
  specs, reuses a host-installed executor or builds a guarded pipeline, installs
  `:ailh-runtime/tool-executor`, publishes `:tool-executor`, and bridges the
  runtime capability. Agent-scoped tool registries copy only local definitions
  so root and agent-scoped `:TOOL` contributions stay dynamic.
- Added `:core/builtin-tools` in `ailh-builtins` (`src/builtins/plugin.lisp`,
  service `:builtin-tools`, context key `:ailh-builtins/builtin-tools`): it
  requires `:tool-registry`/`:tool-executor`, contributes built-in definitions
  as scoped `:TOOL` entries, registers handlers and permissions in the guarded
  executor, preserves pre-existing runtime registrations to avoid duplicate
  boot-order failures, exposes workspace/store/execution dependencies for
  diagnostics, and cleans up only entries it owns on stop/rollback. Disabling
  the plugin keeps runtime bundle gating for `:builtin-tools` intact and lets
  a runtime-enabled bundle register into plugin tool services.
- Added MCP/LSP integration core plugins in `ailh-integrations`
  (`src/integrations/plugin.lisp`): `:core/mcp` (`:mcp-manager`, context key
  `:ailh-integrations/mcp-manager`) and `:core/lsp` (`:lsp-manager`, context
  key `:ailh-integrations/lsp-manager`) require tool registry/executor
  services, start configured servers with root-scoped tool contributions,
  publish manager services, report per-server diagnostics/health, preserve
  allow/deny filters, approval permissions, instructions, and LSP edit guards,
  and close managers on stop/rollback. MCP/LSP managers now clean up installed
  tools, handlers, permissions, and prompt instruction sections on close while
  keeping failed servers isolated in degraded diagnostics.
- Updated runtime composition: tool registry/executor resolve through plugin
  capability bridges with existing direct factories as compatibility fallback;
  built-in registration skips duplicate work when plugin tools are already
  present and preserves `:builtin-tools` bundle gating; matching plugin MCP/LSP
  managers are reused when their runtime bundles are enabled, while direct
  manager creation and reload remained compatibility paths at AP4-04 delivery; AP5-01 later routed production boot through plugin services and left reviewed fallbacks under the AP6-05 allowlist.
- Expanded the built-in catalog to 38 descriptors, added the opt-in
  `:core-integrations` bundle (`:core/mcp`, `:core/lsp`), expanded `:core-tools`
  to 11 rows with `:core/builtin-tools`, and kept `:core-base` at 27 rows.
  Added active service contracts `:builtin-tools`, `:mcp-manager`, and
  `:lsp-manager`, bringing the inventory to 50 contracts (49 active, 0 reserved,
  1 planned) with 23 protected contracts unchanged. Added
  `t/plugins/tools-integration-plugin-tests.lisp` (suite
  `:ailh-tools-integration-plugins`) covering catalog/config validation,
  tool/builtin service publication, scoped tool contribution execution/unwind,
  built-in stop/restart/disable behavior, runtime bundle gating and service
  resolution, MCP filtering/execution/failure isolation, LSP guarded tools,
  manager runtime reuse, and clean shutdown cleanup.

Delivered AP4-03:

- Moved `:core/prompt-registry` into the `ailh-context` domain plugin
  (`src/agent/context/plugin.lisp`): it reuses or creates a scope-aware
  `prompt-section-registry`, attaches the kernel root scope so `:prompt`
  contributions apply and unwind dynamically, installs/restores the
  `:prompt-registry` context binding, publishes `:prompt-registry`, and bridges
  the runtime capability. Runtime scoped prompt registries copy only local
  sections so root and agent-scoped prompt contributions remain dynamic.
- Added context core plugins and services in `ailh-context`:
  `:core/workspace-instructions` (`:workspace-instructions`, configurable
  root/directories/filenames/byte bounds/role), `:core/context-budgets`
  (`:context-budgets`, configurable window/reserve/thresholds),
  `:core/context-compaction` (`:context-compaction` and `:context-spill`,
  configurable compaction/pruning/summary and spill policies), and
  `:core/context-artifacts` (`:context-artifacts`, a `context-artifact-service`
  wrapping `content-store` and `spill-policy` services with spill and
  artifact-event operations). All publish context bindings, health, structured
  diagnostics, and scope-owned cleanup.
- Activated `:context-controller` through the `:core/context` plugin in
  `ailh-context-bridge` (`src/agent/context-bridge/plugin.lisp`): it requires
  `:context-budgets`, `:context-compaction`, `:context-spill`, and
  `:content-store`, composes a `context-governor`, publishes the controller
  service, and installs the context binding. `ailh-context-bridge` now declares
  an explicit `ailh-kernel` dependency.
- Wired runtime composition to prefer matching context plugin services
  (`:prompt-registry` bridge, workspace loader, budget registry, compaction and
  spill policies) while keeping direct constructors as compatibility fallbacks
  and preserving runtime configuration precedence, prompt reports,
  instruction-chain diagnostics, and agent scope behavior (including `:prompt`
  contribution unwind and sibling scope isolation).
- Expanded the built-in catalog to 35 descriptors, `:core-base` to 27 rows, and
  `:core-context` to 10 rows. The service-contract inventory grows to 47
  contracts (46 active, 0 reserved, 1 planned) with `:context-controller`
  activated; protected contracts remain 23. Added
  `t/plugins/context-core-plugin-tests.lisp` (suite `:ailh-context-plugins`)
  covering catalog/config validation, service publication/context/bridge
  wiring, workspace instruction sync, artifact spill/event conversion,
  root/agent prompt contribution isolation and unwind, runtime diagnostics,
  plugin stop/restart, disabled-plugin runtime fallback, and clean shutdown.
  Updated bootstrap, pilot, storage, security/execution, M24, and architecture
  count/contract expectations.

Delivered AP4-02:

- Replaced the transitional runtime capability wrapper descriptors with domain
  protected core plugins: `:core/security-manager` (`ailh-security`) publishes
  `:security-manager`, `:security-policy`, `:policy-service`, `:policy`,
  `:capability-service`, `:capability-token`, `:approval-service`, `:approval`,
  `:audit-service`, and `:security-audit`, with bounded in-memory
  `security-audit-service`, configurable approval policy/timeout, runtime
  `:security-manager` bridge, context binding, health, and diagnostics. Policy,
  approval, capability, and audit decisions remain fail-closed through the
  existing decision pipeline.
- Added protected execution core plugins: `:core/execution-usage-ledger`
  (`ailh-execution-core`) publishes `:execution-usage-ledger` and context key
  `:ailh-execution-core/usage-ledger`; `:core/execution-service` requires
  `:security-manager` and `:execution-usage-ledger`, wires optional
  `:security-audit` and approval settings, publishes `:execution-service`, and
  bridges the runtime capability; `:core/execution` (`ailh-execution-adapters`)
  provides `:execution` over the shared service with backend auto-registration
  disabled.
- Added five protected execution backend provider plugins in
  `ailh-execution-adapters`: `:provider/execution-local-process`,
  `:provider/execution-terminal`, `:provider/execution-browser`,
  `:provider/execution-computer`, and `:provider/execution-worktree`. Each
  publishes its own protected `:execution-backend-*` contract, requires
  `:execution-service`, registers/replaces its backend, and restores or
  unregisters it on stop/rollback; disabling a provider fails operations closed
  with `execution-backend-unavailable`.
- Expanded protected contracts by ten (capability/audit 4, execution ledger 1,
  execution backend providers 5) to 23 total and service contracts to 42
  (`active=40`, `reserved=0`, `planned=2`). Expanded the built-in catalog to 30
  descriptors and `:core-base` to 22 rows; `:core-tools` and `:core-execution`
  include the ledger, execution service, backend providers, and execution
  facade so bundles start without missing services.
- Added `t/plugins/security-execution-plugin-tests.lisp` (suite
  `:ailh-security-execution-plugins`) covering catalog/config/protection
  validation, untrusted external backend rejection, service lifecycle,
  policy/approval/capability/audit enforcement, execution service + ledger +
  runtime capability integration, provider stop/restart restoration, disabled
  provider fail-closed behavior, and clean shutdown. Existing security,
  execution, tool, bootstrap, replacement, storage, M24, and architecture
  suites remain compatible.

Delivered AP4-01:

- Added domain core plugins and service contracts for content/artifact stores
  (`:core/content-store`, `:core/attachment-store`), sessions and projections
  (`:core/session` exposing `session-service` plus protected
  `:session-persistence`/`:session-backend`), and persistence
  (`:core/persistence` exposing protected `:persistence-service`). Core plugins
  resolve backend provider plugins, install/restore compatibility context keys,
  bridge legacy runtime `:content-store`/`:attachment-store` capabilities,
  report health, and emit structured diagnostics; plugin scope effects clean up
  context bindings, services, and bridges on stop/rollback.
- Added replaceable built-in storage provider plugins for memory and file
  backends: `:provider/content-memory`/`:provider/content-file`,
  `:provider/attachment-memory`/`:provider/attachment-file`,
  `:provider/session-memory`/`:provider/session-file`, and
  `:provider/persistence-memory`/`:provider/persistence-file`. Provider plugins
  declare backend contracts (`:content-store-backend`,
  `:attachment-store-backend`, protected `:session-backend-provider`, and
  protected `:persistence-backend-provider`), validate file config specs, and
  are selected/disabled via profile plugin rows. The file persistence provider
  uses file-backed state/checkpoint/definition/outbox/inbox/idempotency/
  reconciliation stores; the event store remains memory-backed.
- Expanded the built-in catalog to 24 descriptors and 9 bundles: `:core-base`
  now contains sixteen rows (storage core plugins plus memory providers),
  `:core-context` includes content/attachment memory providers, and the new
  opt-in `:core-storage` bundle assembles the storage subset. Updated service
  contract inventory/guard with additive `:provider-plugins` support (32
  contracts: 25 active, 5 reserved, 2 planned; 13 protected contracts).
- Added `t/plugins/storage-core-plugin-tests.lisp` (suite
  `:ailh-storage-plugins`) covering catalog/config validation, memory services
  and session lifecycle/projection/replay/fork/export operations, file provider
  profile swaps with persistence across host restarts, clean shutdown resource
  disposal, and disabled-provider fail-fast cleanup. Existing session,
  persistence, replay/fork/export, runtime, and M0–M35 suites remain
  compatible; runtime/host direct composition remains transitional until
  AP5-01.

Delivered AP3-04:

- Added `t/plugins/replacement-rollback-tests.lisp` (suite
  `:ailh-plugin-replacement`) covering profile-patch replacement of the pilot
  model provider (`:provider/deepseek` to `:provider/openai-compatible`),
  skills (external descriptor plus alternate skill layer), and observability
  hook service (alternate sink name, provenance setting, and OTLP endpoint),
  plus profile-patch disable and re-enable paths.
- Added dynamic `kernel-replace-plugin` coverage for the pilot provider, skills,
  and observability services: successful replacements are observed by consumers
  through service/context resolution and `runtime-model-report`, the replaced
  provider id signals explicit `unknown-provider`, and failing replacements
  roll back with `:rolled-back` transactions, restarted old plugins, restored
  services/context keys/provider registrations, no leaked plugin context
  effects, and provider diagnostics identifying the active provider.
- Added profile activation failure coverage where conflicting provider plugins
  fail during `bootstrap-start` after other pilot plugins start, verifying
  `:bootstrap/partial-startup` fail-fast diagnostics, host failure cleanup,
  stopped kernel state, and no leaked services/context keys. No production
  source, package, export, or package-edge changes are required.

Delivered AP3-03:

- Added optional `:scope` support to `make-runtime` and
  `runtime-create-agent` (and `runtime-make-agent-factory` info forwarding).
  Host profile composition passes the kernel root scope into the runtime, so
  agents resolve root-scoped plugin contributions without callers manually
  injecting registries into context; explicit agent scopes inherit root
  contributions and isolate sibling overrides.
- `runtime-create-agent` builds agent-local scoped overlays for tools, prompt
  sections, skills, and providers (plus a scoped model gateway) in an isolated
  child context. A prepare-request hook refreshes scoped prompt sections and
  skill catalogs as plugin lifecycle changes, and the lazy skill loader resolves
  the execution context's scoped skill registry before its base catalog.
- Added `src/runtime/agent-scope.lisp` and
  `t/plugins/contribution-e2e-tests.lisp` covering plugin start/stop/restart
  visibility for all four contribution namespaces, direct skill loading,
  provider resolution, prompt/tool-schema changes, and sibling agent-scope
  isolation. Existing M19/M24 and full M0–M35 suites remain compatible.

Delivered AP3-02:

- Added built-in pilot core plugins/descriptors for `:core/observability`
  (`ailh-observability`), `:core/skills` (`ailh-skills`), and
  `:core/model-gateway` (`ailh-llm`) plus `:provider/deepseek` and
  `:provider/openai-compatible` (`ailh-llm-providers`). Each uses a plugin
  class, declarative `make-config-spec` validation, a core catalog manifest
  and service contract, kernel service provisioning, plugin-scope effects for
  context/service cleanup, health reporting, and structured diagnostics.
- Added opt-in core bundles `:core-observability`, `:core-skills`, and
  `:core-providers`; the default `:core-base` bundle keeps its existing ten
  rows. The model gateway plugin bridges the legacy runtime `:model-gateway`
  capability through an optional `ailh-runtime` context hook while publishing
  `:model-gateway` and `:provider-registry` kernel services. Provider plugins
  resolve `:provider-registry` by required service injection, construct
  providers from credential environment references only, and restore prior
  providers on rollback/stop.
- Added the reusable [Core Plugin Template](core-plugin-template.md),
  [ADR-0164](architecture-decisions.md#adr-0164-pilot-core-plugins-and-reusable-core-plugin-template),
  `t/plugins/pilot-core-plugin-tests.lisp`, profile disable/replace coverage,
  and updated service contracts, configuration, compatibility, architecture,
  system inventory, developer guide, and baseline documentation. Existing
  M0–M35, bootstrap, profile, provider, and CLI behavior remains compatible.

Delivered AP3-01:

- Added the canonical service contract inventory in
  [Service Contract Inventory](service-contract-inventory.md) and the
  machine-readable [`docs/service-contracts.sexp`](service-contracts.sexp)
  covering 28 contracts: 10 runtime capabilities, 8 reserved protected-only
  contracts, 4 host services, 5 planned pilot/domain contracts, and the
  `:hello/greeting` reference plugin. Each entry records ID, dotted contract
  version, status, kind, category/protection/permissions, owner and interface
  systems, provider plugin, implementation systems, context key, required/
  optional service dependencies, consumer and host-composition systems, and
  typed/lifecycle event names.
- Extended `scripts/all-plugin-boundary-check.lisp` to read and validate the
  inventory against the production package graph. The guard fails on invalid/
  duplicate/missing contract fields, unknown systems/dependencies, service
  dependency cycles/conflicts, protected metadata mismatches, consumer systems
  missing an interface dependency, consumer edges to concrete implementation
  systems, protocol/core edges to implementation systems, and non-host
  composition exceptions. Existing package/manifest guards remain unchanged on
  fixtures without an inventory.
- Added `t/architecture/service-contract-tests.lisp` to cross-check the
  inventory against default runtime capabilities, built-in core descriptors,
  the 11 protected service contracts, host mode required services, and the
  reference hello plugin, and added seeded boundary-guard fixtures for
  implementation-edge, interface-edge, and dependency-cycle rejection.
- Added [ADR-0163](architecture-decisions.md#adr-0163-finalize-canonical-service-contracts-and-implementation-boundaries)
  and updated the system inventory, compatibility matrix, contract inventory,
  architecture, developer guide, and baseline metrics. Production packages,
  exports, source files, and package edges are unchanged (38 packages, 214
  edges, 0 cycles, 5606 exports, 421 source files, 114338 lines); boundary and
  service-contract violations remain 0.

Exit gate AP3:

- A reusable core-plugin template exists: package, plugin class, manifest,
  config spec, service contract, tests, and docs.
- At least three pilot capabilities are controlled through the plugin tree and
  can be disabled or replaced without modifying consumers.
- Existing M0–M35 tests and CLI/profile behavior remain compatible.

## 9. AP4 — Core subsystem pluginization

Goal: package core product domains as built-in plugins in dependency order,
keeping their internal algorithms and external contracts where practical.

Recommended migration waves:

1. Foundation services: session/persistence/content, security/execution,
   context/system prompt.
2. Execution and tools: tools/MCP/builtins, agent/agent-loop/agent-lifecycle.
3. Coordination: skills, workflow, orchestration, subagents.
4. Application composition is handled in AP5.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| AP4-01 | Wrap session, persistence, projections, and content/artifact stores as core plugins and services; make storage backends replaceable provider plugins; preserve session format, replay, fork, and export. | P1 | L | AP3 | Session lifecycle and replay tests pass; at least memory/file/provider backends can be selected in a tree; resources dispose cleanly. | Done |
| AP4-02 | Wrap security and execution as protected core plugins: policy, approval, capability tokens, audit, usage ledger, and execution backend providers; preserve fail-closed behavior. | P0 | L | AP3 | Untrusted plugins cannot bypass approval, sandbox, capability, or execution boundaries; security and execution suites pass. | Done |
| AP4-03 | Wrap context and system-prompt assembly as core plugins: prompt section registry, workspace instructions, token budgets, compaction, and artifacts with scoped contributions. | P1 | M | AP4-01, AP2 | Existing context tests pass; agent-scoped prompt contributions apply and unwind; effective prompt diagnostics remain compatible. | Done |
| AP4-04 | Wrap tools, guarded execution pipeline, builtin tools, and MCP/LSP integration as core/integration plugins; preserve bundle gating, permissions, and cleanup. | P1 | L | AP4-02, AP4-03 | Tool execution, approval, MCP/LSP, and bundle tests pass; tool contributions are scoped; failed servers remain isolated. | Done |
| AP4-05 | Wrap agent registry, agent loop, agent lifecycle, pause/resume, checkpoints, and recovery as core plugins while keeping `agent-protocol` stable for consumers. | P1 | L | AP4-01, AP4-02, AP4-03, AP4-04 | Agent lifecycle tests pass; a mock/alternate agent loop can be mounted; consumers do not construct concrete agent classes directly. | Done |
| AP4-06 | Wrap workflow, orchestration, skills, scheduler, and subagent/coordination services as core plugins while preserving durable events and projections. | P1 | L | AP4-05 | Existing M15/M23/M35 tests pass; optional orchestration capabilities can be disabled; durable event schemas remain compatible. | Done |
| AP4-07 | Implement per-agent context/scope and isolation: child scope/context per agent, preset overrides, scoped tools/prompts/skills/providers, and cleanup on agent disposal. | P0 | M | AP4-05, AP1-04 | One agent's contributions cannot leak into another; preset overrides and disposal are tested with concurrent agents. | Done |

Exit gate AP4:

- The base bundle assembles a complete agent runtime from core plugins.
- Each core domain has a service contract, manifest, config spec, health, and
  stop/rollback behavior.
- Security/execution/session protection tests pass; non-protected domains are
  demonstrably replaceable or disableable.
- Existing M0–M35 behavior tests and the new architecture compliance suite pass.

## 10. AP5 — Runtime, services, control, and CLI cutover

Goal: remove the fixed composition root from product paths and make the
bootstrap host plus plugin tree the default runtime path.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| AP5-01 | Decide whether runtime is a host assembly coordinator or a core runtime plugin; remove hardwired `make-runtime` construction of replaceable core components from production paths; keep `runtime-capability-registry` only as a compatibility bridge. | P0 | L | AP4 | Production boot no longer directly constructs all core services; consumers resolve services through contracts; legacy profile behavior stays compatible. | Done |
| AP5-02 | Split `ailh-services` responsibilities into host-facing application services and/or application plugins; preserve public service APIs while removing dependencies on concrete capability classes. | P1 | L | AP5-01 | CLI/control calls use host/service resolution; architecture guards show no forbidden edges; public behavior and errors remain compatible. | Done |
| AP5-03 | Route control, ACP, Emacs, and CLI entrypoints through the bootstrap host; expose plugin tree, service providers, waiting reasons, effective config, and health through public inspect/diagnostics. | P1 | L | AP5-02 | `run`, `chat`, `serve`, control, and Emacs workflows pass; existing wire schemas remain compatible; `--dump-config` shows the effective tree. | Done |
| AP5-04 | Add compatibility adapters and deprecation diagnostics for old profile fields, `plugin-directory`, and `runtime-capability-plugin`; define removal conditions and a migration window. | P1 | M | AP5-03 | Existing examples boot and report migration guidance; new examples use plugin rows/tree; docs define the deprecation path. | Done |
| AP5-05 | Migrate examples and user/developer docs to the new composition model, including equity-research, market-mcp, live-acceptance-deepseek, and hello plugin examples. | P1 | M | AP5-04 | Profile examples and plugin docs use the new tree; docs check passes; developers can add core and extension plugins from the guide. | Done |

Exit gate AP5:

- Every shipped profile boots through the bootstrap host and plugin tree.
- Outside bootstrap/compatibility adapters, production code no longer constructs
  replaceable core components directly.
- CLI, control, ACP, Emacs, plugin management, session/replay, and existing
  profiles remain compatible or have clear migration diagnostics.

## 11. AP6 — Security, replay, resilience, performance, and cleanup

Goal: make the all-plugin architecture production-ready and enforceable.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| AP6-01 | Record effective plugin composition in session metadata and control/replay surfaces: plugin IDs, versions, service providers, and contract versions; validate or migrate on replay/fork/export/import. | P0 | M | AP5 | A session can explain its plugin composition; incompatible replay fails clearly or uses a defined migration; schema compatibility is documented. | Done |
| AP6-02 | Add lifecycle fault-injection tests for startup failure, stop/replace failure, service disappearance, leaked threads/processes/scopes, rollback, and degraded health. | P0 | M | AP5 | Every failure path cleans resources or reaches a safe stopped state; health/doctor reports the actual cause; no leaks. | Done |
| AP6-03 | Complete the security review and threat model: protected services, external plugin trust, manifest parsing safety, secret redaction, profile overrides, and tool/execution boundaries. | P0 | M | AP4, AP5 | Security review exists; malicious or misconfigured plugin tests fail closed; no untrusted bypass of protected contracts. | Done |
| AP6-04 | Establish performance baselines and caching strategy for startup, plugin-tree resolution, scoped service lookup, and agent hot paths; ensure no significant regression. | P1 | S | AP5 | `./scripts/bench.sh` baseline exists; service-resolution caching is tested for replacement/disposal; benchmark gate passes. | Done |
| AP6-05 | Consolidate architecture compliance tests: dependency guards, host allowlist, no-direct-constructor checks, plugin/service contract compliance, and tree boot matrix. | P0 | S | AP5 | Violations fail automatically in `./scripts/check.sh`; all core plugins have contract tests. | Done |
| AP6-06 | Remove dead legacy paths and TODOs; update roadmap, release notes, changelog, architecture, RFC status, and developer/user documentation; run the full quality gate. | P1 | M | AP6-01, AP6-02, AP6-03, AP6-04, AP6-05 | Zero compiler warnings; FiveAM, Emacs, CLI, docs, coverage, benchmark, and release checks pass; no stale architecture claims remain. | Done |

Exit gate AP6:

- Full `./scripts/check.sh` passes.
- Architecture compliance, security, fault-injection, replay, and performance
  gates pass.
- Every shipped profile and documented workflow uses the plugin tree without
  hidden composition roots.
- Documentation and roadmap accurately describe the delivered architecture.

## 12. Execution order and parallel tracks

```text
AP0 (decision and guardrails)
  -> AP1 (kernel activation and scoped runtime)
      -> AP2 (host, catalog, plugin tree)
          -> AP3 (service contracts and pilots)
              -> AP4 (core subsystem plugins)
                  -> AP5 (runtime/services/control/CLI cutover)
                      -> AP6 (security, replay, resilience, cleanup)
```

Parallel opportunities:

- After AP0, AP0-02 protocol inventory and AP3-01 contract audit can be
  prepared in parallel, but AP2-03 must wait for AP1-01/AP1-02.
- After AP2, low-coupling pilots in AP3 can proceed while AP4-01 session and
  AP4-02 security service contracts are drafted; contract-owning changes land
  first.
- AP4-07 per-agent scope was delivered after AP1-04/AP1-05 and AP4-05.
- AP5-01 host runtime composition and service resolution was delivered after AP4.
- AP5-05 example/doc migration was delivered after AP5-04; AP6 can start after AP5 exit-gate verification.
- AP6 tasks can start after their AP5 dependency is green; do not defer
  security/trust work to only the end, since AP2-05 defines protected services.

Suggested release trains:

1. **Foundation preview**: AP0 + AP1.
2. **Plugin-tree preview**: AP2 + AP3.
3. **Core-plugin cutover**: AP4 + AP5.
4. **Production hardening**: AP6.

## 13. Recommended first implementation slice

The smallest useful first slice is:

1. AP0-01, AP0-02, AP0-03: ADR, system inventory, and dependency guardrails.
2. AP1-01, AP1-02: plugin service injection and service-driven activation.
3. AP1-04, AP1-05: scoped context and registry contribution wiring.
4. AP2-01, AP2-02: bootstrap host and built-in core plugin catalog.
5. One AP3-02 pilot (`observability-plugin` or `llm-gateway/provider`) tested
   end to end through disable, replace, and rollback.

This slice establishes the minimum runtime needed to migrate core domains
without breaking the existing CLI, profiles, or test baseline.
