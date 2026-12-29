# Development Guide

This guide is for developers who read, debug, test, or extend the AILisp Harness
source code. For CLI, profile, and Lisp API usage, see the
[User guide](user-guide.md) and [Configuration](configuration.md). For runtime
composition, package ownership, and dependency boundaries, see the
[Architecture](architecture.md), [Core plugin template](core-plugin-template.md),
and [Service contract inventory](service-contract-inventory.md).

## 1. Development environment and minimal startup

Main dependencies:

- SBCL (the verified environment uses SBCL 2.6.11);
- ASDF (usually provided with SBCL);
- Qlot (tested with 1.8.7) for project-local Quicklisp dependencies: Clingon
  for CLI parsing and FiveAM for tests;
- Git, `curl`; documentation, Emacs, release, and coverage checks may use
  additional tools.

Install project dependencies once, then load the main system from the
repository root:

```sh
qlot install
qlot exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(asdf:load-system "ailh")'
```

`ailh.asd` is the product entry point (`ailh`) and loads sibling system
definitions. Capability systems are defined in `ailh-*.asd` and use the same
lowercase kebab-case namespace as their packages. Load the corresponding ASDF
system rather than individual source files.

Common commands:

```sh
./scripts/run-tests.sh
./scripts/ailisp-harness help
./scripts/ailisp-harness version
./scripts/check-acceptance.sh
./scripts/check-emacs.sh
./scripts/check-docs.sh
./scripts/check-all-plugin-boundaries.sh
./scripts/check.sh
```

Version output reports the product version from `VERSION` plus the build-time
Git commit ID from `git describe --tags --always --dirty`.
`scripts/ailisp-harness` and `scripts/build-executable.sh` inject it through
`AILISP_HARNESS_GIT_COMMIT` (release archives fall back to
`BUILD-MANIFEST.sexp` when Git metadata is absent).

## 2. Repository map

- `src/<component>/`: Common Lisp implementation organized by kernel, LLM,
  agent, session, tools, persistence, orchestration, and other capability
  domains. `src/cli/` defines the Clingon command tree in
  `command-tree.lisp`, shared option specifications/validation in
  `options.lisp`, parsing in `parser.lisp`, and table-driven dispatch,
  handlers, and renderers.
- `t/`: module-organized FiveAM tests (`support/`, module directories,
  `conformance/`, `property/`, `portability/`, `stress/`) plus deterministic
  fixtures.
- `examples/`: runnable examples and templates grouped by purpose
  (`profiles/` with `:configuration`/`:bundles`/`:plugins` sections; `skills/` with
  `skill.sexp`; `plugins/hello/` reference plugin `ailh-plugin-hello`;
  `mini-app/` standalone application built directly on `ailh-kernel`;
  `mini-agent/` custom-agent example built on `ailh-kernel`, `ailh-foundation`,
  and `ailh-llm`;
  `mini-harness/` programmatic custom harness built on `ailh-boot` and core
  plugin bundles;
  `mini-harness-profile/` profile-driven harness variant with `:disabled`/
  `:replace`/`:service-binding` rows and protected-service governance;
  `market-data-mcp/` local wrapper example).
- `scripts/`: CLI wrapper, quality gates, acceptance, benchmark, coverage,
  documentation, and release checks.
- `emacs/`: Emacs interface and ERT tests.
- `docs/`: architecture, configuration, user/developer guides, acceptance,
  inventories, performance, observability, and RFCs.
- `ailh*.asd`: ASDF system definitions.
- `AGENTS.md`: engineering constraints for contributors and coding agents.

Phase 2 service/event/effect and domain contracts are frozen in
[Phase 2 contracts](phase-2-contracts.md) and ADR D40–D45 in
[Architecture decisions](architecture-decisions.md); use them for Run Manager,
domain, gateway/runtime/context, execution/isolation, persistence/recovery, and
workflow/tool/skill work. M37 implements RFC-0007/0009/0010
(`ailh-agent-runtime`, `ailh-workspace`, `ailh-task`, `:artifact-service`);
M38A implements the RFC-0015 persistence substrate (`ailh-persistence`,
shared SQL substrate, replaceable PostgreSQL/SQLite providers, owning-domain
codecs/snapshots, and durable outbox delivery), with RFC-0015 Refactored; M38
implements the RFC-0023 identity/trust substrate (`ailh-identity` and
fail-closed `ailh-security` integration), Refactored for the 0.6.0 identity/
trust scope. Post-0.6.0 work packages deliver RFC-0011 multi-agent
orchestration, RFC-0012 execution/isolation boundaries, RFC-0013 memory and
knowledge, RFC-0014 Lisp-native DSL and definition versioning, RFC-0021
workflow planning/durable execution, and RFC-0022 skills/tool discovery/
marketplace at Refactored status. The 0.7.0 release gate synchronizes
`VERSION`, release notes, changelog, README, architecture, roadmap, and
service/event/contract inventories. RFC-0006's
message/stream/response/error/capability contracts are aligned per
the [RFC-0006 gap matrix](rfc-0006-gap-matrix.md); the gateway Effect boundary,
advanced routing, and remaining Phase 2 contracts stay tracked in
[Roadmap](roadmap.md).

Before modifying code, identify the public entry or package, ASDF dependency
and component order, existing implementation and adjacent modules, covering
test files/suites, and affected user documentation or protocol contracts. Trace
from CLI/control/service/runtime entrypoints to concrete implementations rather
than editing an isolated file.

## 3. All-Plugin layering and dependency direction

AILisp Harness is a single-process Modular Monolith implementation with
All-Plugin runtime composition:

- `ailh-boot` is the capability-free bootstrap host: it creates the
  kernel/context/plugin catalog, resolves layered profiles/bundles/patches into
  an effective plugin tree, boots/shuts down the tree, and launches host modes.
  R4 adds the Bundle/Profile/Composition Manager with deterministic resolution,
  fixed five-tier configuration precedence, governed activation/deactivation,
  diff-based profile switching with rollback, and schema-version 1 composition
  lock manifests. `ailh-services` loads canonical profile files and
  `runtime-config-from-composition` parses resolved effective configuration
  into runtime config; `ailh-management` is narrowed to plugin-store
  management and its conditions.
- `ailh-kernel`, `ailh-platform`, and `ailh-foundation` (`ailh-config`) are
  non-plugin primitives shared by the host and plugins.
- Protocol/service-definition libraries define stable generic functions,
  service contracts, events, conditions, and value objects.
- Built-in core plugins (`:core/*`) package replaceable product capabilities
  and publish/consume kernel service contracts.
- Extension/provider plugins (`:provider/*`, MCP/LSP, external `plugin.sexp`
  descriptors) implement service contracts through the same kernel lifecycle.
- Application, control, CLI, and protocol entrypoints resolve services through
  the bootstrap host and kernel; they do not construct replaceable capability
  implementations directly.

Common dependency direction:

```text
ailh-platform
  -> ailh-kernel
      -> ailh-foundation (ailh-config, registries, IR, JSON, telemetry, transport)
          -> protocol libraries (ailh-agent-protocol, protocol modules)
          -> capability modules (ailh-llm, ailh-content, ailh-security,
             ailh-identity, ailh-execution-core, ailh-tools, ailh-agent-runtime, ailh-context,
             ailh-persistence, ailh-persistence-sql,
             ailh-persistence-postgres, ailh-persistence-sqlite,
             ailh-recovery, ailh-session, ailh-workspace, ailh-task,
             ailh-orchestration,
             ailh-orchestration-runtime-protocol, ailh-orchestration-runtime,
             ailh-skills, ailh-workflow, ailh-integrations,
             ailh-observability, ailh-example, ...)
              -> provider/integration plugins (ailh-llm-providers, :provider/*,
                 :core/mcp, :core/lsp, ailh-plugin-hello)
                  -> host/application layers (ailh-boot, ailh-dsl,
                     ailh-application, ailh-management, ailh-services,
                     ailh-protocols, ailh-control)
                      -> ailh-cli and host-launched modes
```

Specific module dependencies are declared in each `.asd` file and enforced by
package-graph tests; the `.asd` definition prevails when the summary is broader.

Important constraints:

- Kernel, platform, and foundation must not depend on capability, runtime,
  services, management, control, CLI, or product packages.
- `ailh-boot` depends only on `ailh-kernel`, `ailh-platform`, and
  `ailh-foundation`; capability modules never depend on `ailh-boot`.
- Keep interfaces separate from implementations; use CLOS classes, generic
  functions, conditions, and versioned services for public protocols.
- Agent logic, model providers, tool definitions/execution, and session state
  remain separated; consumers use service contracts and scoped lookups.
- Resolve services only through the bound service registry
  (`context-resolve-service` or a domain helper); arbitrary context-key
  dependency injection is removed and contracts have no `:context-key` field.
  Context is a structured execution environment (`context-id`,
  `context-runtime-id`, `context-execution-id`, `context-plugin-id`,
  `context-active-scope`, `context-cancellation-token`, trace/correlation
  metadata, and `context-diagnostics-sink`); use
  `(setf (context-diagnostics-sink context) sink)` for diagnostics.
  Approval/question/security-governance hooks inject through core plugin
  construction/config, and browser/computer-use adapters inject through
  `make-execution-core-plugin` or the optional adapter provider plugins. Tool
  approval/question interaction providers are also published as optional
  `:tool-approval-provider`/`:question-provider` services; tool execution
  resolves scoped agent-context providers before executor hooks, while control
  hosts install per-agent scoped providers instead of mutating shared
  executors. Scope-less control-host agents receive a dedicated scope/context
  registry overlay via `control-host-ensure-agent-scope`; scoped agents use
  `make-control-host-agent-scope` before creation. Agents whose existing scope
  has no service-registry overlay fail closed.
  `tool-executor-set-approval-hook` and
  `tool-executor-set-question-hook` are standalone/embedding helpers only and
  are rejected by the All-Plugin compliance guard on runtime paths.
  `make-scope` overlays publish scoped services and bind scoped
  contexts to the overlay; missing required services fail closed.
- Isolation is a kernel boundary: use `:isolated t` on `make-scope`,
  `make-context`, or `make-service-registry`, or use `isolate` /
  `with-isolated-service` when a strict no-parent-fallback view is required.
  Isolated boundaries keep parent links for ownership only and stop lookup
  chains at the boundary. Capability `*-for-scope` views must share
  `scope-copy-view-entries` instead of inventing per-domain copy logic; copy
  local state and materialize scoped entries only when the target scope cannot
  already see them.
- Do not add reverse dependencies or ASDF cycles. Dependencies and resources
  are injected through contexts and kernel scopes, not hidden mutable globals.
- Capability modules must remain loadable and testable through their own ASDF
  systems.
- `ailh-tools` depends on the execution core protocol
  (`ailh-execution-core`) but not on concrete adapters; terminal, browser/
  computer-use, worktree, and run-code adapters live in
  `ailh-execution-adapters`, which consumes execution/security/platform
  protocols without importing `ailh-tools`, evaluating authorization, or
  creating reverse imports. Adapters use the execution-context protocol and
  isolation sessions; the Execution Service owns authorization and
  `:execution/submit` Effect dispatch.
- `ailh-services` owns the application/control runtime and host composition
  facade; `ailh-runtime` no longer exists and capability modules must not import
  `ailh-services`. Consumers of the `:orchestration-runtime` service depend on
  `ailh-orchestration-runtime-protocol`, not on the core plugin implementation
  package `ailh-orchestration-runtime`.
- `ailh-management`, `ailh-services`, `ailh-protocols`, and `ailh-control`
  depend on public kernel/foundation/application/service contracts; their
  internal boundaries are verified by the architecture and compliance suites.

### Package ownership

Every production package is owned by an ASDF system and assigned to a layer:

- L0 Platform/kernel: `ailh-kernel`, `ailh-platform`.
- L1 Shared contracts: `ailh-config`, `ailh-definition-registry`,
  `ailh-event-catalog`, `ailh-ir`, `ailh-json`, `ailh-telemetry`,
  `ailh-transport`.
- L2 Capability domains: `ailh-llm`, `ailh-llm-providers`,
  `ailh-security`, `ailh-identity`, `ailh-execution-core`,
  `ailh-execution-adapters`,
  `ailh-tools`, `ailh-builtins`, `ailh-persistence`, `ailh-persistence-sql`,
  `ailh-persistence-postgres`, `ailh-persistence-sqlite`, `ailh-recovery`, `ailh-session`,
  `ailh-workspace`, `ailh-task`, `ailh-content`, `ailh-agent-protocol`,
  `ailh-agent-runtime`, `ailh-agent-codec`,
  `ailh-context`, `ailh-context-bridge`,
  `ailh-orchestration`, `ailh-orchestration-runtime-protocol`,
  `ailh-orchestration-runtime`, `ailh-workflow`, `ailh-skills`,
  `ailh-integrations`, `ailh-observability`, `ailh-example`.
- L3 Host/application/control: `ailh-dsl` (`src/dsl/`), `ailh-boot`
  (`src/boot/`), `ailh-management` (`src/management/`), `ailh-application`
  (`src/application/`), `ailh-services` (`src/services/`), `ailh-protocols`
  (`src/protocols/`), `ailh-control` (`src/control/`). `ailh-runtime` was
  deleted in R5; runtime assembly, profile files, and health live in
  `ailh-services`.
- L4 Experience: `ailh-cli`; reference plugin: `ailh-plugin-hello`.

The package map in [Architecture](architecture.md) lists source directories and
responsibilities for each package. The full dependency graph and layer rules
are maintained in [Package dependencies](package-dependencies.md).

## 4. Code organization and naming

### 4.1 Host, transport, and platform boundaries

- Host/platform primitives live under `src/kernel/` (`ailh-kernel`) and
  `src/kernel/platform/` (`ailh-platform`). Platform-specific functionality is
  isolated behind explicit adapters and dependency-injected interfaces.
- External I/O (HTTP, SSE, filesystem, processes) goes through
  `ailh-transport`, platform primitives, or bounded execution backends; never
  concatenate untrusted strings into shell commands.
- Configuration uses shared schemas in `ailh-config` and shell config in domain
  modules; kernel configuration remains an opaque protocol view.
- Resource-owning code uses `unwind-protect`, explicit scopes/resources, and
  reverse-order idempotent cleanup; plugin-scoped registrations use the active
  `resource-owner`/`scope-resource` over the plugin scope and expose summaries
  through plugin/transaction reports. Execution `fiber` and `effect-pipeline`
  are separate mechanisms for concurrency and controlled operations.

### 4.2 API exports, error policy, and module splits

- One explicit package per module with `defpackage` using `#:` uninterned
  symbols; export only the reviewed public API.
- Public packages should expose protocols/constructors/conditions; internal
  implementation symbols remain private.
- Signal structured conditions derived from the relevant module or
  `harness-error` hierarchy with useful `:report` context; handle errors at
  explicit boundaries and provide restarts where recovery is reasonable.
- Keep functions small and testable; use generic functions for extensible
  behavior and macros only for meaningful syntax abstractions.
- Safe parsers must bind `*read-eval*` NIL, reject trailing/unsafe data, bound
  input, and never evaluate arbitrary code from untrusted files or model output.

### 4.3 Extension seams and registries

Existing shared contracts are the attachment points for future modules:

- Typed events use `ailh-event-catalog`: `register-event-type`,
  `register-event-handler`, and `encode-event-envelope`. Descriptors are stored
  in the kernel `event-contract-registry` (the catalog's
  `event-catalog-contract-registry`) and shared by kernel `event-bus` dispatch
  and session/domain codecs. Register descriptors into a host/kernel/context/
  scope `event-contract-registry` for isolation; `dispatch-event` validates
  dispatch mode and payload schema automatically with Cordis-compatible
  `(handler context next)` cascade middleware.
  `event-descriptor-dispatch-mode` and `event-descriptor-payload-schema`
  expose descriptor contracts, `validate-event-payload` validates explicitly,
  and `event-catalog-contract-report` generates descriptor diagnostics.
  Runtime events carry immutable id/type/version/source/timestamp/correlation/
  causation/payload metadata. Subscriptions accept priority, once, scope,
  owner, and function or property-list filters; dispatch supports `:emit`,
  `:cascade`, `:parallel`, `:serial`, `:bail`, and `:async` (wait with
  `event-context-wait`, optionally bounded by `:timeout`, and cancel with
  `event-context-cancel`). Listeners accept an optional per-listener `:timeout`
  exposed by `event-listener-timeout`; expired handlers record
  `event-handler-timeout` in `event-context-errors` and diagnostics without
  invoking the handler after the boundary. Event Bus registration,
  listener snapshots, active async context tracking, and wait/cancel
  bookkeeping are lock-protected and safe under concurrent register/unregister/
  dispatch. Parallel/async listeners run in managed Fibers with
  `event-context-execution-context`; handler failures are isolated, recorded,
  and reported through diagnostics, and optional `:authorize` hooks enforce
  governance at subscription, publication, and worker execution boundaries.
  In-memory delivery is process-local, best-effort, non-durable, may duplicate
  under async/retry, and has no global ordering; use a dedicated plugin for
  durable delivery. Plugin lifecycle observer events are also dispatched as
  `:plugin/<state>` typed events (for example `:plugin/registered`,
  `:plugin/activated`, `:plugin/deactivating`, `:plugin/stopped`,
  `:plugin/failed`) through the Event Dispatcher, with bootstrap event-catalog
  contracts validating payload schemas and `:emit` mode; publication failures
  are isolated and diagnosed without interrupting lifecycle operations. Event
  dispatch skips listeners whose owning plugin is deactivating or inactive, and
  service resolution refuses definitions owned by deactivating/inactive
  plugins. Security policy, approval, and tool question interception chains use
  injected event buses and `:security/policy`, `:security/approval`, and
  `:tool/question` cascade events.
- Service definitions carry contract/interface, implementation, version,
  owner, lifecycle state, required/optional dependency declarations with
  version constraints, configuration, and metadata. Only `Available` services
  resolve; use explicit `service-registry-initialize`/`activate`/`deactivate`/
  `fail` with `:auto-activate nil` for staged lifecycles, and
  `service-registry-consumer-impact`/`service-registry-replace` for controlled
  replacement. `service-registry-unregister` returns the removal flag and
  consumer impact report, and accepts `:check-dependents t` (signals
  `service-has-dependents` unless `:force t`) for guarded teardown while
  keeping default behavior compatible. Optional `:authorize` hooks govern
  registration, resolution, replacement, subscription, and publication.
- Versioned definitions use `ailh-definition-registry`:
  `definition-descriptor-of` and `definition-registry-register`.
- Agent protocol consumers use `ailh-agent-protocol`; agent context integration
  enters through `ailh-context-bridge` and
  `agent-context-prepare-request`.
- Protocol conformance fixtures live under `t/conformance/` and use
  `ailh-protocol-conformance` with `ailh-conformance-sample`.
- Kernel governance uses the single optional `make-kernel :authorize` hook
  (checked via `kernel-authorize`) for plugin load/instantiate/lifecycle,
  Scope resources/contributions, Service Registry mutations, Event Bus
  operations, Effect submission (`:effect/execute`), and catalog loading;
  denial signals `kernel-governance-denied`.
  Fatal consistency failures use `kernel-report-failure`/`kernel-failure` and
  notify the host `:on-failure` callback, which owns Runtime shutdown; the
  bootstrap host wires that callback to controlled shutdown, records
  `:bootstrap/kernel-failure` diagnostics, and marks the host `:failed`.
  The bootstrap host assigns the Context runtime instance identifier when the
  host creates the Context (or accepts an explicit `:RUNTIME-ID`), satisfying
  the host-assigned runtime metadata boundary.
- Controlled Effects track in-flight ownership with
  `effect-pipeline-active-effects`, support `effect-pipeline-cancel` /
  `effect-pipeline-drain`, expose
  `current-effect-cancellation-token` to handlers, reject Effects for
  deactivated/unactivated owning plugins, and are drained on plugin
  deactivation/stop and Kernel stop. Plugin deactivation/stop also cancels and
  joins managed event-handler fibers owned by the stopping plugin under the
  bounded shutdown timeout. When no Context is supplied or dynamically present,
  `submit-effect` runs the Effect in a pipeline-owned fallback Context and
  disposes it before returning.
  Effects classify side effects with `effect-side-effect` (default `:external`,
  optional `:pure`); handlers declare `:retry-policy` exposed by
  `effect-handler-retry-policy`; `effect-retry-eligible-p` gates retries to
  retryable handlers on pure or explicitly idempotent work. Use
  `submit-effects-in-sequence` / `submit-effects-in-parallel` for ordered
  composition. Audit history is bounded by `effect-pipeline-audit-limit`
  with `effect-pipeline-audit-dropped-count`, audit sink failures retained in
  `effect-pipeline-audit-sink-errors`, and `effect-pipeline-clear-audit` for
  explicit reset.
- Kernel observability keeps bounded history controlled by
  `make-kernel :history-limit` / `kernel-history-limit`; inspect
  `kernel-cleanup-failures` and `make-kernel-snapshot` fields
  `kernel-snapshot-active-fibers`, `kernel-snapshot-active-effects`,
  `kernel-snapshot-pending-events`, `kernel-snapshot-cleanup-failures`,
  `kernel-snapshot-supervisor-failures`, `kernel-snapshot-observer-errors`, and
  `kernel-snapshot-supervisor`. Clear retained state with
  `kernel-clear-observer-errors`, `kernel-clear-transactions`,
  `kernel-clear-cleanup-failures`, and `kernel-clear-history`.
- Upper-layer Kernel adoption uses `context-kernel` to resolve a Context's
  owning Kernel and `kernel-fiber-supervisor` to create managed Fibers. Tool
  executors participate in the `:tool/execute` Effect pipeline when constructed
  with `:effect-pipeline` (or activated through the core tools plugin) and
  otherwise keep direct execution. Agent model/tool steps, LLM requests,
  orchestration callbacks, workflow parallel activities, and control runs use
  managed Fibers; bind `*current-resource-owner*` to `nil` when creating
  child contexts/registries that must outlive the spawning Fiber. See
  [Kernel conformance](kernel-conformance.md) and ADR D55 for the full matrix.
- Security/governance extension seams (RFC-0023/RFC-0024) use
  `security-governance-hook`, `security-approval-hook`,
  `authorize-security-request`, and `execution-adapters` boundaries without
  allowing execution backends to authorize themselves.
- Observability/evaluation seams use `ailh-observability`,
  `provenance-record`, `cost-record`, `future-evaluation`, and
  `future-quality` through injected hooks and session-event consumers.
- Runtime architecture seams (RFC-0002–RFC-0005, RFC-0007–RFC-0010,
  RFC-0025–RFC-0030) build on kernel
  context/service/event/scope/effect/plugin-lifecycle contracts,
  `ailh-event-catalog` descriptors, `ailh-boot` composition,
  `ailh-agent-protocol` run contracts, `ailh-persistence` snapshots, and
  `ailh-security` hooks; RFC-0007/0009 `ailh-agent-runtime` Run Manager and
  registry API/DSL are implemented, and RFC-0010 domain owners `ailh-session`,
  `ailh-workspace`, `ailh-task`, and `ailh-content` are implemented with
  replaceable stores and owning-domain persistence codecs/snapshots. Durable
  outbox delivery uses the injected-handler `outbox-dispatcher`
  (`make-outbox-dispatcher`, `dispatch-outbox`) with destination filtering,
  idempotent publish recovery, inbox deduplication, retry/dead-letter, and
  reconciliation-required markers; `ailh-identity` implements RFC-0023
  identity/principal, credential-reference authentication providers, trusted
  tenant contexts/scopes, delegation chains/narrowing/ancestor revocation,
  trust evidence/policy, and federation/mapping adapters with `:core/identity`
  services, validated security inputs/policy callbacks composed into the
  AILH-SECURITY policy manager, revocation-epoch/cache-key and kill-switch
  cascades, handoff security authorization, trace data, append-only security
  audit logs, and durable identity/credential/tenant/trust/delegation record
  stores and persistence codecs; RFC-0013 memory (`ailh-memory`) and
  RFC-0014 Lisp-native DSL (`ailh-dsl`) are implemented; future owners are
  `ailh-governance`,
  `ailh-capability`, `ailh-inference`,
  `ailh-isolation`, `ailh-image`, `ailh-change`, `ailh-operations`,
  `ailh-evaluation`, `ailh-devtools`, and `ailh-testing` as mapped in the
  [Future RFC Module Map](future-module-map.md).
- Future RFC modules and owner modules are mapped in the
  [Future RFC Module Map](future-module-map.md).

When adding a module, update the architecture, developer guide,
package-dependencies table, service contract inventory (if applicable),
tests, and documentation checks in the same change.

### 4.4 New-module checklist and contract registration points

A new module must have:

1. an owning ASDF system with explicit dependencies and component order;
2. one `package.lisp` boundary and documented exports;
3. protocol/service contracts separated from concrete adapters;
4. immutable model/value records and explicit serialization/versioning;
5. structured conditions and fail-closed validation/constructors;
6. explicit injected composition and lifecycle/cleanup;
7. bounded I/O, timeout/cancellation handling, and resource supervision;
8. focused offline tests and any required conformance fixtures;
9. registration points for events/definitions/services/plugins where applicable;
10. synchronized documentation and architecture compliance updates.

### 4.5 New-module structure

New modules follow the required responsibility structure documented in the
[Core Plugin Template](core-plugin-template.md) and demonstrated by
`src/example/` (`ailh-example`). A module contains:

- `package.lisp` — package boundary and public exports;
- `protocol.lisp` — CLOS classes/generic functions for the extension contract;
- `model.lisp` — immutable records, accessors, and serialization contracts;
- `conditions.lisp` — structured conditions with context readers and reports;
- `validation.lisp` — fail-closed validation and constructors;
- `runtime.lisp` — explicit injected composition, registries, and cleanup;
- `adapters.lisp` — concrete adapters honoring timeout, cancellation, bounds,
  and security boundaries;
- `tests/<module>-tests.lisp` — focused offline tests under `t/<module>/`
  registered in `ailh-tests.asd` and `t/suite.lisp`;
- `docs/<module>.md` — module documentation plus updates to
  `docs/architecture.md`, `docs/developer-guide.md`, and
  `docs/package-dependencies.md`.

The compliance suite (`t/architecture/compliance-tests.lisp`) verifies all
source directories have a `package.lisp` boundary and every production package
is assigned to a layer and documented in the architecture/developer/package
guides.

### 4.6 Adding core and extension plugins

The composition model has three authoring paths. Choose the lightest path that
preserves module boundaries. The [examples README](../examples/README.md) maps
the complete secondary-development matrix: kernel-only application
(`mini-app`), custom agent (`mini-agent`), programmatic host (`mini-harness`),
profile-driven host with governance (`mini-harness-profile`), external plugin
distribution (`plugins/hello` + `profiles/`), and an in-repository core plugin
module (`ailh-example` in `src/example/`).

1. **Built-in core plugin** (capability owned by an in-repository ASDF system)
   - Follow the [Core Plugin Template](core-plugin-template.md); `src/example/`
     (`ailh-example`, `:core/example`, opt-in `:core-example` bundle) is the
     minimal worked in-repository example of this path, including the
     descriptor, service-contract catalog entry, contract test, and boundary
     guard registration. Then implement the plugin class/factory with a shared
     kernel config spec, declare service contracts (including version,
     description, and protected permission when applicable), register scoped
     contributions/events, implement
     `plugin-initialize`/`plugin-activate`/`plugin-deactivate`/`plugin-stop`/
     `plugin-unload` with reversible cleanup through the plugin scope resource owner
     (`plugin-register-resource`), and provide `plugin-health`/diagnostics. Do
     not repeat resource-managed cleanup in `plugin-stop`.
   - Register its descriptor in the owning module's core catalog manifest and
     add it to the appropriate built-in bundle(s) in `src/boot/` (or keep it
     opt-in). Update the canonical catalog in
     `src/boot/service-contract-catalog*.lisp`,
     [Service contract inventory](service-contract-inventory.md), and the
     [All-Plugin system inventory](all-plugin-system-inventory.md), then run
     `./scripts/contract-matrix.sh --write` to regenerate
     `docs/service-contracts.sexp` and related generated documents.
   - Publish and consume versioned kernel service contracts; use scoped
     context/lookups for agent/user scopes. Resolve declared service injections
     during lifecycle/use through `plugin-resolve-service` (tracked service
     handles) or resolve from the current context/service registry; when
     caching resolved components during `plugin-activate`, clear them in
     `plugin-stop` because active provider replacement stops and restarts
     affected consumers before reinjecting new providers.
   - Add focused offline tests for config validation, service publication,
     scoped contributions/cleanup, disabled/replaced rows, health/diagnostics,
     and profile boot. Protected services also need fail-closed authorization
     tests. Update `t/architecture/` compliance guards.
   - Profiles select the plugin through canonical `:configuration`, `:bundles`,
     and `:plugins` sections; row `:config` is validated by the plugin's shared
     config spec. Flat profile composition fields are not part of the profile
     schema.
2. **External/extension plugin**
   - Start from `examples/plugins/hello/`: depend only on `ailh-kernel` and
     declared provider interfaces; write `plugin.sexp` manifest v2 with
     `:id`, `:system`, `:factory`, `:description`, `:version`,
     `:kernel-compatibility`, `:manifest-version 2`, `:dependencies`
     (`:required`/`:optional`), `:lifecycle` entry points, `:provides`/
     `:consumes` services and events, `:configuration`, `:capabilities`,
     `:permissions`, and `:metadata`; legacy manifest keys are rejected; export
     only the plugin package API. In Lisp code, `ailh-kernel:define-plugin`
     builds equivalent manifest-v2 descriptors declaratively (with optional
     `:implementation` class/factory binding) without running lifecycle code
     during expansion.
   - Install into the per-user plugin store
     (`$HOME/.ailisp-harness/plugins/` by default, or
     `$XDG_DATA_HOME/ailisp-harness/plugins/` when `XDG_DATA_HOME` is set) with
     `ailisp-harness --plugin-dir DIR plugin add ./path/to/plugin` and verify
     with `plugin why`/`plugin doctor`. Explicit plugin-tree profiles resolve
     external descriptors from that store while loading only active rows.
   - Activate with a profile or patch row:
     `(:id :my-row :plugin :my-plugin :config (...) :service-binding
     :my-service)`, or a service binding plist
     `(:service ID :contract-version "1.0" :required T)`. Protected services
     require manifest permissions and explicit profile
     `:governance (:trusted-plugins (...))` authorization; otherwise
     composition/activation fails closed. See
     [the hello README](../examples/plugins/hello/README.md) for a complete
     bootstrap-host programmatic example and profile row, and
     [`examples/mini-harness-profile/`](../examples/mini-harness-profile/README.md)
     for a profile-driven composition that binds `:hello/greeting`, disables
     and replaces rows, and demonstrates protected-service fail-closed vs.
     trusted-plugin authorization.
3. **Profile-only composition or patch**
   - Reuse existing plugins: add/override `:plugins` rows and `:bundles` (or
     layer `:patches`) instead of adding Lisp code. Use `:disabled t` to remove
     a default row and `:replace t` to swap a plugin implementation by row id.
     Keep runtime selection/safety keys (`:provider-id`, `:model`,
     `:max-turns`, `:sandbox-mode`, `:approval-policy`, `:allow-network-p`,
     workspace paths) inside `:configuration`.

CLI `inspect plugin-tree|plugin-composition|composition|lock-manifest|
service-providers|waiting-reasons|effective-config|health` and `diagnostics`
show effective rows, composition/plan/lock state, service providers, waiting
reasons, and health. Profiles
start from `examples/profiles/profile.sexp.example`, the RFC-0005 §5.2
scenario profiles (`development`, `agent-runtime`, `coding-agent`,
`research-agent`, `production`, `minimal`), or `equity-research.sexp.example`
for research.

### 4.7 Session composition, fault injection, security, performance, and compliance

- **Session composition:** durable sessions record schema-versioned
  `:plugin-composition` metadata (plugin IDs, versions, service providers, and
  contract versions). Replay/fork/import compare recorded composition with the
  current host and fail with `session-plugin-composition-incompatible` when
  required plugins/services or contract versions are unavailable.
  `bootstrap-host-plugin-composition` and
  `ailh-session:session-plugin-composition-report` inspect/validate
  composition.
- **Plugin manager lifecycle:** `t/kernel/plugin-manager-tests.lisp` covers
  discovery/registration, the full Discovered→Unloaded transition table, state
  history, manifest v2 declarations, dependency ordering/cycle detection,
  dependency-aware shutdown, bounded shutdown timeout, failure isolation, and
  controlled recovery.
- **Fault injection:** `t/kernel/lifecycle-fault-injection-tests.lisp` covers
  initialize/start failures, startup rollback, stop/shutdown failures,
  transactional unload/replace rollback, service disappearance, degraded
  health, and worker/process/scope/effect cleanup. Preserve context-snapshot
  rollback and best-effort scope disposal on failure paths.
- **Security review:** the threat model and control matrix are in
  [Security review](security-review.md). Adversarial tests live in
  `t/plugins/security-review-tests.lisp`: manifest reader-eval/cycle/depth/
  oversize/source-type spoof rejection, protected-service enforcement on scope
  and direct registry registration, profile trust/row-override failures, secret
  redaction across dump/inspect surfaces, and plugin-contributed tools passing
  through the guarded pipeline. Keep runtime values separate from redacted
  dumps.
- **Performance:** `scripts/bench.sh`, [Performance](performance.md), and
  `docs/performance-baseline.sexp` cover plugin-tree resolution,
  bootstrap-host startup, scoped service lookup, prompt assembly, and agent
  create/run timings with structural/digest invariants. Service registries
  cache child-overlay effective definitions with mutation-generation
  invalidation and must not add global caches.
- **Compliance:** `t/architecture/all-plugin-compliance-tests.lisp`
  consolidates dependency/host allowlists, AST-based direct-constructor
  allowlists, core plugin contract-test matrix, and core-bundle/profile
  tree-boot matrix. `./scripts/check-all-plugin-boundaries.sh` prints the host
  allowlist and rejects unclassified packages, illegal role imports, and
  duplicate role entries. Update allowlists, matrices, and docs when adding
  plugins, bundles, examples, or host entrypoints.

## 5. Common modification entrances

Determine the owning layer before editing:

- Runtime composition/profile behavior: `ailh-boot` (`src/boot/`) and
  `ailh-config`/`ailh-management` (`src/foundation/config/`,
  `src/management/`).
- Kernel lifecycle/service/scope behavior: `ailh-kernel` (`src/kernel/`) with
  `ailh-platform` for OS adaptation.
- Model/provider behavior: `ailh-llm` contracts with provider plugins in
  `ailh-llm-providers` or external provider plugins; contract status is tracked
  in the [RFC-0006 gap matrix](rfc-0006-gap-matrix.md).
- Tool/execution/security behavior: `ailh-tools`, `ailh-builtins`,
  `ailh-execution-core`, `ailh-execution-adapters`, `ailh-security`.
- Identity/tenant/delegation/trust/federation behavior: `ailh-identity`
  (`src/identity/`) supplies validated security principals/requests/capabilities/
  policy inputs and registers its authorization engine as an `ailh-security`
  `security-policy` callback; its durable record store and codecs depend only
  on `ailh-persistence` protocols. `ailh-security` never imports
  `ailh-identity`. Agent handoff authorization re-authorizes through the
  injected/context-resolved security pipeline and fails closed on cross-tenant
  handoff without explicit authorization. `:core/identity` validates
  `:service-name` and `:restore-p` through `plugin-config-spec`; identity
  records carry tenant ownership metadata and `identity-store` supports
  tenant-scoped filtering. Security audit trace and append-only log regression
  coverage includes `t/security/audit-log-tests.lisp`; identity regression
  coverage lives in `t/identity/identity-tests.lisp`,
  `t/identity/identity-security-persistence-tests.lisp`,
  `t/identity/identity-b3-security-tests.lisp`, and
  `t/identity/identity-acceptance-tests.lisp`. RFC-0023 identity/trust is
  Refactored for the 0.6.0 scope with synchronized service/event/config/contract
  documentation.
- Agent/context/session behavior: `ailh-agent-protocol`,
  `ailh-agent-runtime`, `ailh-context`,
  `ailh-context-bridge`, `ailh-session`, `ailh-workspace`, `ailh-task`,
  `ailh-persistence`, `ailh-content`.
- Orchestration/workflow/skills: `ailh-orchestration`,
  `ailh-orchestration-runtime-protocol`, `ailh-orchestration-runtime`,
  `ailh-workflow`, `ailh-skills`.
- Integrations/observability: `ailh-integrations`, `ailh-observability`,
  `ailh-telemetry`.
- DSL authoring/introspection: `ailh-dsl`; RFC-0014 regression coverage lives
  in `t/dsl/rfc0014-tests.lisp` (`:ailh-dsl`) for macro expansion/validation,
  registry versioning and namespace isolation, dependency resolution,
  atomic activation/rollback/audit, immutable snapshots, policy/security
  integration, and security boundaries.
- Core plugin module example: `ailh-example` (`src/example/`,
  `:core/example` in the opt-in `:core-example` bundle) is a minimal
  in-repository core plugin module following
  [the core plugin template](core-plugin-template.md).
- Application/control/protocol/CLI: `ailh-application`, `ailh-services`,
  `ailh-protocols`, `ailh-control`, `ailh-cli`.

Public dependencies and initialization entries should be exposed through
packages, contexts, registries, services, or protocols; avoid relying on
arbitrary exported symbols or package nicknames.

## 6. Testing and new tests

- Add focused tests to existing module files/suites where possible; register
  new test files in the module directory under `t/`, the matching `:module` in
  `ailh-tests.asd`, and new suites in `t/suite.lisp`.
- Use shared helpers from `t/support/`; keep tests deterministic and offline
  by default with local mocks, loopback servers, and fixtures.
- Restore dynamic/global state, remove temporary directories/files, terminate
  spawned processes, and bound waits with timeouts.
- Optional live-provider/market-data/credential checks must remain opt-in,
  print cost/scope warnings, and skip cleanly when gates are absent.
- Run the smallest covering test while iterating; run `./scripts/check.sh`
  before considering code/runtime changes complete.

Targeted test invocation example:

```sh
qlot exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(asdf:load-system "ailh-tests")' \
  --eval '(in-package :ailh-tests)' \
  --eval '(fiveam:run (quote :ailh-all-plugin-compliance))'
```

## 7. Debugging and iteration

Use the REPL for interactive inspection:

```lisp
(asdf:load-system "ailh")
(ailh-boot:make-bootstrap-host ...)
(ailh-boot:bootstrap-profile ...)
(ailh-boot:bootstrap-host-health ...)
(ailh-kernel:kernel-service-registry ...)
```

When diagnosing runtime behavior:

1. Inspect effective profile/config, plugin tree, service providers, waiting
   reasons, and host/plugin health through public inspect/diagnostics APIs.
2. Check whether the relevant service is registered and whether its provider
   plugin is active/trusted/compatible.
3. Trace from the public entrypoint through service contract calls to the
   provider implementation.
4. Reproduce with focused deterministic tests before changing behavior.
5. Avoid adding global registries or direct constructor shortcuts to bypass
   service/scope boundaries.

## 8. Documentation and compatibility

When changing public interfaces, CLI, profiles, control/ACP/SDK, sessions,
events, or user workflows, update directly related documents:

- [Architecture](architecture.md): All-Plugin runtime composition, package
  ownership, boundaries, contracts, and subsystem responsibilities.
- [User guide](user-guide.md): CLI, profile, Lisp API, and limitations.
- [Configuration](configuration.md): schema, layering, profile rows, and error
  attribution.
- [Acceptance guide](acceptance.md): automated/manual acceptance and live/MCP
  checks.
- [Observability](observability.md), [Error codes](error-codes.md), and
  [JSON events](json-events.md): protocols, diagnostics, and error codes.
- [Service contract inventory](service-contract-inventory.md) /
  generated [`service-contracts.sexp`](service-contracts.sexp) and
  [Generated contract and event matrix](contract-matrix.md): canonical service ID
  catalog in `src/boot/service-contract-catalog*.lisp`, contract versions,
  providers, dependencies, and consumer rules enforced by
  `./scripts/check-all-plugin-boundaries.sh`.
- [All-Plugin system inventory](all-plugin-system-inventory.md): package roles
  and service/plugin ownership.
- [All-Plugin compatibility matrix](all-plugin-compatibility-matrix.md):
  preserved surfaces and current composition rules.
- Generated contract/event documentation, service inventory tables, export-map
  counters, and package dependency baseline are synced by
  `./scripts/contract-matrix.sh --write` and verified by `--check`.
- [Orchestration export map](orchestration-export-map.md): orchestration,
  workflow, skills, and runtime facade ownership and export budgets.
- [Core plugin template](core-plugin-template.md): built-in core plugin
  structure, scoped contributions, health/diagnostics, and test checklist.
- [Future RFC module map](future-module-map.md): future owner modules,
  protocols, and dependency boundaries.
- Cross-module protocol or semantic proposals: maintain English RFCs under
  `docs/rfcs/`; do not replace RFCs in general development guides.

Run `./scripts/check-docs.sh` after modifying `README.md`. Do not leave
unverified test numbers, baselines, versions, or platform support claims in
docs. Update known limitations when behavior changes.

Compatibility surfaces include CLI flags, profile format, control/ACP/SDK
schemas, session files, event schemas, MCP/LSP integration, plugin manifests/
store, examples, and public Lisp APIs. Intentional breaking changes require a
documented migration or negotiation path plus synchronized user documentation.

## 9. Pre-completion checklist

Before submitting, confirm:

- Target module, adjacent implementations, tests, and directly related docs
  have been inspected;
- ASDF systems, packages, and dependencies follow the layering rules with no
  new cycles (`:ailh-architecture` and
  `./scripts/check-all-plugin-boundaries.sh`);
- New or modified behavior has focused offline tests;
- Compilation has no new warnings;
- `./scripts/check.sh` has been run for runtime changes (or any unrun section
  is reported honestly);
- `README.md` changes have passed `./scripts/check-docs.sh`;
- `git diff --check` and `git --no-pager diff` have been reviewed;
- Temporary files, coverage/release/session artifacts, secrets, and unrelated
  changes have been cleaned;
- Tests, skips, failures, known limitations, and follow-up work are reported.

Full engineering constraints and the final report format are in
[AGENTS.md](../AGENTS.md).
