# Changelog

All notable changes to AILisp Harness are documented in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project uses Semantic Versioning. The project is licensed under
AGPL-3.0-only. Detailed release notes live in
[docs/release-notes.md](docs/release-notes.md).

## [Unreleased]

### Added

- Capability-free bootstrap host, built-in core plugin catalog and bundles,
  service-driven plugin-tree composition, protected service contracts,
  session plugin composition recording, lifecycle fault-injection coverage,
  performance baselines/caching, consolidated architecture compliance tests,
  and documentation aligned with the All-Plugin architecture.
- `web_fetch` bounded HTML/Markdown and PDF content extraction, raw-response
  content artifacts, PDF page selection/limits and page markers, and
  `web_search` backends/extended filters for research workflows.
- Readiness diagnostics for runtime/MCP/web search, CLI `diagnostics summary`,
  startup degradation warnings, automatic model-capability context budgets, and
  `:time-context` runtime/profile configuration.
- Combined equity-research profile and `equity-research` skill with source/date
  citation rules, fact/inference/risk separation, and investment-advice
  boundaries.
- Local plugin store/management, layered profiles/patches, health/reload
  commands, MCP/LSP integration plugins, observability OTLP export, control/
  ACP/SDK/Emacs interfaces, and optional live-acceptance/market-MCP checks.
- `context-controller-for-run` protocol generic so the `:context-controller`
  service creates per-agent context controllers from the agent model and
  effective context budget.
- Generated contract and event documentation: `scripts/contract-matrix.sh`
  regenerates/verifies `docs/contract-matrix.md`, service inventory tables and
  counts, orchestration export-map counters, and the package dependency
  baseline from event descriptors, service contracts, and live package
  exports. Event descriptors now support payload schemas, dispatch modes, and
  key-event invariants; `event-registry-contract-report`,
  `bootstrap-service-contract-diagnostics`, and
  `bootstrap-contract-diagnostics` generate deterministic diagnostics/test
  matrices for `:security/policy`, `:security/approval`, `:tool/question`,
  kernel service events, and critical session events.
- Capability scoped-construction generics: `prompt-registry-for-scope`,
  `provider-registry-for-scope`, `skill-catalog-for-scope`,
  `tool-registry-for-scope`, and `model-gateway-for-context`.

### Changed

- Reversible registration is now owned uniformly through kernel effect fibers:
  plugin lifecycles bind a `:plugin` fiber over the plugin scope, context,
  service, event, tool, permission, provider, prompt, and skill registrations
  attach their effects automatically (including local registry registrations),
  scoped registrations share effects across explicit target scopes and the
  active fiber, and plugin stop methods no longer duplicate cleanup for
  effect-managed managers, gateways, and services. Plugin and transaction
  reports now include detached owned-effect summaries via
  `plugin-info-owned-effects`, `kernel-plugin-owned-effects`, and
  `plugin-transaction-owned-effects`.
- Kernel isolation is now a shared primitive: `make-scope`, `make-context`,
  and `make-service-registry` support `:isolated t` strict lookup boundaries
  without parent fallback; `isolate` and `with-isolated-service` provide
  snapshot/empty isolated context, scope, and service-registry views; capability
  `*-for-scope` views share `scope-copy-view-entries` copy rules; and subagent
  run scopes/contexts use strict kernel isolation.
- The All-Plugin context-operation allowlist now retains only the kernel
  diagnostics infrastructure key, and unused `context-get`/`context-set`/
  `context-has-p`/`context-remove` imports were removed from production
  package definitions that no longer perform context operations. Added
  `context-diagnostics-sink` as the public kernel diagnostics helper, migrated
  LLM diagnostics reads to it, and restricted direct diagnostics context-key
  operations to `src/kernel/diagnostics.lisp`.
- Tool approval and question interactions are now optional service contracts:
  `:tool-approval-provider` and `:question-provider` are served by fail-closed
  default provider plugins (`:provider/tool-approval-provider`,
  `:provider/question-provider`), tool pipeline resolution honors per-call and
  scoped agent-context provider overrides before executor hooks, and control
  hosts publish per-agent scoped provider services instead of mutating shared
  tool executor hooks.
- Browser/computer-use adapters are now published as optional
  `:browser-adapter`/`:computer-use-adapter` services by the built-in
  `:provider/browser-adapter`/`:provider/computer-use-adapter` plugins and may
  also be injected through `make-execution-core-plugin`; approval, question,
  and security-governance hooks now use core plugin construction/config
  injection. The legacy hook and adapter context keys were removed from the
  reviewed boundary allowlist, leaving only diagnostics as a non-service
  context key.
- Kernel `:cascade` event dispatch now follows Cordis continuation semantics:
  listeners receive `(context next)`, `next` continues the remaining chain or
  optional terminal continuation, omitting `next` short-circuits, double or
  post-return `next` signals `invalid-event-handler`, and errors propagate.
  `:waterfall` is a compatible alias for `:cascade`. Security policy
  (`:security/policy`), approval (`:security/approval`), and tool question
  (`:tool/question`) interception points dispatch through injected kernel event
  registries as cascade chains with validated fail-closed results, while
  standalone constructors without a registry keep the direct hook path.
- Runtime lookup is now host-service based only: `make-runtime` no longer
  writes an `:ailh-runtime/runtime` context pointer, `context-runtime` is
  removed, and profile/application services resolve `:host/runtime` through the
  bootstrap host (or accept an explicit runtime).
- Credential provider injection is now the optional `:credential-provider`
  service served by the built-in `:core/credential-provider` plugin; provider
  plugins and provider config resolve it through the service registry, while
  the legacy `:ailh-llm-providers/credential-provider` context key and
  `+credential-provider-context-key+` declaration were removed.
- Service contract schema no longer carries the `:context-key` field; all
  service contract entries were migrated, and reintroduced context-key fields
  are rejected as unknown contract fields.
- Documentation describes the current All-Plugin architecture directly:
  profiles use `:plugin-bundles`/`:plugins` rows, capability behavior is
  provided by core/provider plugins and versioned service contracts, and
  runtime/control/CLI/Emacs entrypoints resolve through the bootstrap host.
- Architecture guards enforce package/system dependency direction, host and
  constructor allowlists, plugin manifest/service contracts, and the profile/
  plugin-tree boot matrix.
- Runtime assembly is service-only: `make-runtime` requires a kernel service
  registry with no direct-constructor fallback, runtime configuration contains
  only core runtime settings, and legacy flat runtime capability keys
  (`:bundles`, `:disabled-bundles`, `:mcp-servers`, `:lsp-servers`, `:web`,
  `:skill-directories`, `:workflow-directories`, `:context`) are rejected.
- Runtime test fixtures build explicit service registries and call production
  runtime/profile constructors directly; legacy flat-option capture wrappers
  were removed from the test support layer. Built-in tools services now record
  injected web-search function availability for runtime readiness reports.
- Built-in core runtime row config defaults and memory-to-file provider
  variants are declared as descriptor `:runtime-config` metadata and composed
  by the generic bootstrap plugin-tree pass, replacing the
  capability-specific host-composition mapping table. Subagent session
  directory handling moved into the subagent-manager plugin, and session
  backend selection is centralized in `ailh-session`; the reviewed
  replaceable-constructor allowlist tightened from 111 to 87 sites.
- Removed the `ailh-product-adapter` compatibility facade system and package;
  consumers import the core `ailh-orchestration-runtime` API or resolve the
  `:orchestration-runtime` service through
  `ailh-orchestration-runtime-protocol` directly. Headless profile creation
  shares one host-service composition helper between `load-headless-profile`
  and `make-headless-profile`.
- Control hosts no longer assemble fallback agents/tools: `control-host-create-agent`
  requires an explicit `:agent-factory` supplied by host composition/runtime
  services and fails closed when missing. Standalone tests inject an explicit
  test factory; the reviewed replaceable-constructor allowlist tightened from
  87 to 84 sites.
- Runtime assembly now requires and resolves the `:context-controller` service
  through the agent protocol interface, invokes `context-controller-for-run`
  for each agent model/budget, and fails closed when the service is absent; it
  no longer constructs a concrete context governor or imports the context
  bridge implementation.
- Runtime agent creation now requires and resolves the `:agent-loop` service
  through the service registry and calls `agent-loop-build-runtime`; it no
  longer reads the agent-loop context key or falls back directly to
  `make-agent`, and remains replaceable by alternate loop plugins.
- Runtime agent scope construction now delegates prompt/provider/skill/tool
  registry and model gateway creation to the owning capability generic,
  preserving custom component subtypes and removing the default model gateway
  fallback.
- `:core/builtin-tools` now requires `:content-store` and `:attachment-store`
  services and fails closed when they are missing; the built-in registration
  catalog no longer creates fallback in-memory stores, while explicit
  standalone/test callers pass memory stores deliberately. The reviewed
  replaceable-constructor allowlist tightened from 84 to 82 sites.
- Removed the profile-recomposition compatibility path that copied externally
  injected provider registries into reloaded contexts. Provider registries are
  now sourced only from active provider plugin rows and services, and the
  `runtime-copy-provider-registry-if-missing` API is removed. The reviewed
  replaceable-constructor allowlist tightened from 82 to 81 sites.
- External `plugin.sexp` manifests now accept bounded, normalized `:metadata`
  with known `:runtime-config` bindings/variants validated before composition;
  runtime/profile plugin-tree composition resolves external descriptors from
  the host catalog as well as built-in core descriptors, giving external
  provider replacements the same declarative row-config defaults and variants
  as built-ins while explicit row config still wins.
- Removed test-only `make-skill-loader-executor` and
  `make-task-tool-executor` helpers from production packages; tests bind tool
  handlers to `make-tool-executor` explicitly. Low-level `make-agent`,
  `make-subagent`, and `make-context-governor` now require explicitly injected
  collaborators instead of constructing default registries, policies, or
  stores; the reviewed replaceable-constructor allowlist tightened from 81 to
  73 sites. Removed the unused `:core/context-artifacts` plugin and
  `:context-artifacts` service contract (55 to 54 active contracts).
- Renamed the LLM `legacy-stream-v2-adapter` production protocol adapter to
  `stream-v2-adapter` / `make-stream-v2-adapter`, and documented remaining
  session v1 import, `:legacy-unrecorded` composition status, XDG dot-directory
  fallback, and task status aliases as persisted-data/protocol compatibility
  rather than All-Plugin architecture remnants.

### Verification

- `./scripts/check.sh` runs clean compilation, FiveAM tests, Emacs ERT,
  documentation consistency, boundary/compliance checks, benchmark/coverage,
  and reproducible release smoke checks.

## [0.3.1] — Internal prototype baseline

### Added

- Common Lisp/SBCL agent harness with plugin kernel, provider-neutral model
  gateway, guarded tool execution, durable sessions, skills/workflows/
  orchestration, observability, and CLI/Emacs/control interfaces.
- All-Plugin runtime composition with built-in core plugins, provider plugins,
  protected service contracts, and session plugin composition metadata.

### License

- GNU Affero General Public License v3.0 only (`AGPL-3.0-only`).
