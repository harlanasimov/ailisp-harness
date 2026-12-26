# Architecture Decisions

This document records the current architecture decisions and trade-offs for
the All-Plugin architecture. It replaces historical milestone records; the
code, tests, [Architecture](architecture.md), and the
[RFC index](rfcs/README.md) are the source of truth.

## D1 — Keep the kernel small and capability-free

**Decision.** `ailh-kernel` owns only context, service/event registries,
plugin lifecycle, scopes, effects, protections, and introspection. It knows
nothing about agents, LLM providers, tools, sessions, workflows, or host modes.

**Rationale.** A small kernel provides stable lifecycle and extension
primitives without coupling capability domains or creating hidden global
registries. Capability behavior is provided by plugins and layered modules.

## D2 — Compose runtime capabilities through the bootstrap host and plugin tree

**Decision.** `ailh-boot` is a capability-free bootstrap host. It resolves
layered profiles and plugin rows (`:plugin-bundles`, `:disabled-plugin-bundles`,
`:trusted-plugins`, `:plugins`), composes the active plugin tree, activates
plugins transactionally, and exposes health, diagnostics, plugin composition,
effective config, and host mode launch. Profiles describe capabilities as
plugins and versioned service contracts, not as direct package wiring or flat
runtime fields.

**Rationale.** One composition boundary makes plugin selection, trust,
replacement, diagnostics, and mode entrypoints consistent. The host can change
mode or composition without teaching the kernel about business capabilities.

## D3 — Publish built-in capabilities as core plugins and replaceable providers

**Decision.** Built-in capabilities are compiled-in core plugins with
`plugin.sexp`-equivalent descriptors in the bootstrap core catalog and `:core/*`
IDs. Provider plugins use `:provider/*` IDs. Storage, execution, model provider,
session, and persistence backends are selected through versioned service
contracts; disabling or replacing a provider fails closed when a required
service is unavailable. Built-in core bundles are additive and can be disabled
or replaced by profile rows using standard patch rules.

**Rationale.** Core capabilities remain available by default while respecting
the same plugin lifecycle, service contracts, and profile composition rules as
extension plugins. Replaceable provider contracts avoid hardwiring concrete
implementations into capability consumers.

## D4 — Route runtime assembly through kernel services

**Decision.** `ailh-runtime` resolves active capability services from the
kernel service registry and binds them into runtime/agent contexts. Host-facing
application operations live in `ailh-application`, `ailh-management`, and
`ailh-services`; protocol/control codecs live in `ailh-protocols` and
`ailh-control`. Capability consumers depend on public protocol/interface
systems and do not construct concrete provider or capability classes.
`make-runtime` requires a kernel service registry and resolves every core
component through plugin service contracts; runtime configuration is core-only
and legacy flat capability fields fail closed. A small reviewed constructor
allowlist covers embedding/test fixtures and remaining trusted constructors,
and is enforced by compliance tests.

**Rationale.** Service-driven assembly removes hidden coupling and makes
plugin replacement, scoped services, diagnostics, and architecture checks
possible without reverse dependencies.

## D5 — Separate interfaces, implementations, and host layers

**Decision.** One package per module with explicit imports and dependency
direction is enforced: kernel/platform/foundation at the bottom; protocol and
capability modules in the middle; host composition, application services,
protocols, control, management, and CLI above. Concrete providers
(`ailh-llm-providers`, `ailh-execution-adapters`) are implementation systems
that consumers must not import directly. The core
`ailh-orchestration-runtime` package implements the `:core/orchestration`
product runtime and plugin behind the stable
`ailh-orchestration-runtime-protocol` generic-function interface; consumers
such as `ailh-control`, `ailh-runtime`, and `ailh-application` depend only on
that protocol package. Host/application packages are plugin-free, and the
All-Plugin boundary checker fails on any host/application core-plugin factory or
stale exception.

**Rationale.** One-way dependencies keep the system inspectable, allow
independent systems/tests, and prevent a monolithic application from forming.

## D6 — Model protected services as versioned contracts with explicit trust

**Decision.** High-risk contracts (security manager/policy/approval/
capability/audit, execution service/backends/usage ledger, session/persistence
backends) are protected contracts registered by the bootstrap host. Every
registration path checks trusted plugin identity, declared manifest permissions,
and compatible contract versions, including scoped overlays and direct registry
calls. External replacement requires explicit profile `:trusted-plugins`
authorization; built-in plugins are trusted by construction but still declare
permissions. Policy, approval, governance, and execution remain separate
decisions.

**Rationale.** Fail-closed protection at the kernel boundary prevents a plugin
or misconfigured profile from bypassing security and execution guarantees.

## D7 — Use safe manifests, transactional lifecycle, and explicit cleanup

**Decision.** Plugin descriptors and profile/config S-expressions are parsed
with `*read-eval* nil`, bounded input/nesting/size, and trailing-data
rejection. Plugin descriptors validate identity, version bounds, dependencies,
service contracts, permissions, and required/optional service injections.
Plugin activation is dependency-ordered and transactional; failure rolls back
owned scopes, effects, service registrations, and resources.
External plugin code is trusted in-process Lisp code; the architecture protects
contract-level provisioning, not arbitrary Lisp execution.

**Rationale.** Safe parsing and reversible lifecycle behavior make plugin
management predictable and diagnosable while keeping the trust boundary
explicit.

## D8 — Record plugin composition in sessions and replay surfaces

**Decision.** Session metadata records effective plugin composition (plugin
IDs, versions, statuses, declared service contracts, and service providers).
Replay, fork, export, and import validate composition metadata;
incompatible compositions fail with a structured condition rather than running
against an unexpected service surface. Control, CLI, diagnostics, and dumps
expose composition and health while redacting secrets.

**Rationale.** Durable sessions must remain reproducible and explainable when
plugins change over time, and operators need visible composition/degradation
information.

## D9 — Keep configuration and credentials explicit

**Decision.** Layered profiles have explicit merge/replace rules, schema
validation, and attribution; profile patches cannot use control keys to bypass
composition rules. Secrets are references (environment/keychain names) rather
than profile literals, and dumps/diagnostics redact schema-marked secrets and
secret-like keys while runtime execution retains effective values. XDG user
directories are resolved through `ailh-platform` with legacy user-directory
fallback for real user data locations.

**Rationale.** Explicit configuration and redaction boundaries prevent
accidental credential leakage and keep behavior predictable across layers.

## D10 — Extend through published seams, not new registries

**Decision.** Shared registries (`ailh-event-catalog`,
`ailh-definition-registry`, `ailh-config`, `ailh-telemetry`,
`ailh-persistence`, `ailh-transport`) are the extension points for future
domains. Future evaluation/quality, identity/governance, memory, DSL, testing,
devtools, image, and operations work attaches through the documented seams and
[docs/future-module-map.md](future-module-map.md) ownership rules; no parallel
registry or hidden global state is introduced. The modular monolith remains
the deployment default, with optional external/HA capabilities explicit and
opt-in.

**Rationale.** Reusing existing contracts keeps future modules consistent with
the All-Plugin architecture, preserves dependency direction, and avoids
duplicating policy or storage mechanisms.


## D11 — Treat the service registry as the single authoritative service source

**Decision.** Service resolution is authoritative only through the kernel service
registry associated with a context; service context-key compatibility was
removed in one pass. Service contracts no longer have a `:context-key` field,
and `context-resolve-service` resolves only through the bound registry, returning
`(values value found-p)`. `ensure-context-service-registry` creates and binds a
standalone registry for standalone embedding/test contexts, and
`context-install-service` installs service values into the authoritative
registry. Kernel and runtime contexts are bound to their registry, agent and
service scopes publish scoped overrides into owned registry overlays, and
missing services fail closed. Context keys remain only for the reviewed
infrastructure diagnostics injection key; `context-diagnostics-sink` is the
public accessor, and direct operations on that key are restricted to
`src/kernel/diagnostics.lisp`. Approval/question hooks, security governance
hooks, and browser/computer-use adapters use plugin construction/config
injection or optional adapter services. The All-Plugin boundary guard rejects
unknown service-contract fields such as a reintroduced `:context-key`, context
operations outside that reviewed allowlist, direct diagnostics key operations
outside `src/kernel/diagnostics.lisp`, and dynamic context keys outside
`src/kernel/context.lisp`.

**Rationale.** A single truth source prevents plugin replacement, scoped
overrides, and service diagnostics from diverging across layers. Removing the
compatibility projection avoids keeping a hidden primary resolution path or an
ambiguous ownership boundary while the project is still a prototype and can
adopt the strict All-Plugin contract directly. Standalone contexts obtain an
explicit standalone registry on demand instead of relying on context-key
fallbacks.


## D12 — Model isolation as kernel lookup boundaries and one view-copy rule

**Decision.** Scope, context, and service-registry isolation is a kernel
primitive. `make-scope`, `make-context`, and `make-service-registry` accept
`:isolated t`; isolated boundaries keep parent links only for ownership and
kernel inheritance and stop all lookup chains (context keys, scope
contributions, and service definitions) at the boundary. `isolate` creates a
strictly isolated view of a context, scope, or service registry, copying
current effective state by default (`:copy-p t`) or starting empty
(`:copy-p nil`). `with-isolated-service` creates an isolated derived context
and registry, installs one service value, and disposes the boundary after the
body. `context-get`/`context-set` key copying stays inside the kernel context
implementation; isolation does not reintroduce context-key service lookup.

Capability `*-for-scope` methods use the shared kernel copy rule
`scope-copy-view-entries`: copy local capability state, keep scoped entries
live when the target scope's lookup chain already sees them, and materialize
only scoped entries from scopes outside the target lookup chain (including
strict isolated targets). Subagent run scopes/contexts use strict isolation
instead of each caller maintaining independent scope logic.

**Rationale.** A single lookup-boundary and copy rule prevents tool, provider,
prompt, skill, and subagent paths from diverging on parent fallback, snapshot
staleness, or sibling leakage, while preserving custom registry subtypes
through the existing capability generics.


## D13 — Unify reversible registration under kernel effect fibers

**Decision.** Reversible registrations share one ownership path through kernel
effect fibers. An `effect-fiber` associates an owner identity with a scope;
plugin lifecycles bind a `:plugin` fiber over the active plugin scope.
`context-set`, `context-install-service`/`service-registry-register`,
`event-bus-register`, `tool-registry-register`, `tool-executor-register`,
`tool-executor-register-permission`, `provider-registry-register`,
`prompt-registry-register`, `skill-registry-register`, and `scope-register`
attach their reversible effects to the active fiber automatically for both
local and scoped registrations. When a scoped registration targets a different
scope, the same idempotent effect is owned by both the target scope and the
active fiber, so plugin stop/unload/failure removes the target contribution
while target-scope disposal still releases it. `scope-register` internal views
(`scope-copy-view-entries`) suppress fiber ownership.

Plugin stop methods no longer duplicate cleanup of effect-managed resources:
services, context keys, listeners, tools, permissions, managers, gateways, and
execution services register their disposer at registration/start time and are
released by reverse-order scope disposal. `plugin-info-owned-effects`,
`kernel-plugin-owned-effects`, and `plugin-transaction-owned-effects` list
detached effect summaries (description, owner, disposed/failed state, and
condition), and those summaries are included in control and management plugin
and transaction reports.

**Rationale.** A single effect ownership path prevents plugin stop rollback from
drifting from registration rollback, makes failed start/unload/replace cleanup
consistent, and gives operators an auditable inventory of resources owned by a
plugin or transaction.


## D14 — Use Cordis-compatible cascade middleware for interception chains

**Decision.** Kernel event dispatch `:cascade` matches Cordis `cascade`
semantics: listeners run outermost-first as `(handler context next)`, `next`
continues the remainder of the chain or an optional zero-argument terminal
continuation, omitting `next` short-circuits, calling `next` more than once or
after the handler returns signals `invalid-event-handler`, and errors propagate
without being swallowed into `event-context-errors`. `:waterfall` remains a
compatible alias for `:cascade` with identical behavior; `:emit`, `:serial`,
`:bail`, and `:parallel` are unchanged. `dispatch-event` and
`kernel-dispatch-event` accept an optional `:continuation` terminal callback.

Security policy evaluation (`:security/policy`), approval resolution
(`:security/approval`), and tool question requests (`:tool/question`) dispatch
through injected kernel event registries as cascade chains whose terminal
continuations invoke the existing direct policy evaluator, approval hook, or
question provider. Event chain results retain strict shapes: policy results are
coerced to `policy-decision` and fail closed on `nil`; approval results are
validated as `(:approved-p BOOL :reason STRING/NIL :timed-out-p BOOL)` and fail
closed on malformed results or errors; question chain results become the final
answer. Standalone managers, pipelines, and executors constructed without an
event registry keep the direct hook path for embedding compatibility.

**Rationale.** Cordis-compatible continuation middleware keeps interception
composable and plugin-replaceable without adding parallel hook mechanisms.
Existing policy evaluators, approval hooks, and question providers remain the
terminal implementations, while middleware can observe, transform, short-
circuit, or fail closed uniformly through one event contract.


## D15 — Generate contract/event matrices and enforce descriptor invariants

**Decision.** `ailh-event-catalog` descriptors may declare a payload schema,
dispatch mode, and key-event marker. Key dispatch events require a payload
schema, dispatch mode, owner/category metadata, and automatic validation at
kernel dispatch; key session events require a payload schema plus
encoder/decoder codecs. Kernel `event-contract-registry` owns a unified
descriptor/contract store initialized from an optional parent registry; default
registries inherit the process-wide default host contract registry populated by
loaded modules, while isolated registries stop parent fallback for
host/kernel/context/scope isolation. Foundation `event-descriptor` instances
subclass the kernel `event-contract` protocol and delegate storage and lookup
to the kernel contract store. Registering a descriptor creates a reversible
effect attached to an explicit scope and/or the active effect fiber, so plugin
stop or scope disposal removes the contract and dispatch no longer validates
against it. `dispatch-event` resolves the descriptor through the scope overlay
or bus contract registry and validates dispatch mode and payload schema before
any listener runs, signaling `event-contract-violation` or
`invalid-event-payload` fail-closed; `validate-event-payload` remains an
explicit inspection/validation API. Session and domain codec functions accept
either an `event-catalog` or kernel `event-contract-registry`, letting isolated
kernels and hosts reuse the same descriptor catalog. Payload schemas use a bounded,
domain-neutral declarative form and are validated at descriptor registration,
`validate-event-payload`, and encode/decode boundaries for descriptors that
declare schemas. `event-catalog-contract-report` and
`bootstrap-service-contract-diagnostics` generate deterministic summary,
descriptor/service matrices, and issue lists without global side effects.

`scripts/contract-matrix.sh` generates `docs/contract-matrix.md` and syncs
marked regions in the service contract inventory, orchestration export map
counters, and package dependency baseline; `--check` fails on drift and is
part of `./scripts/check.sh`.

**Rationale.** Deriving documentation, diagnostics, and invariant tests from
descriptors and service contracts prevents hand-maintained inventories, export
maps, and doc counts from drifting, while keeping key event payloads and
dispatch semantics verifiable at runtime and in contract tests.


## D16 — Make service injection tracked and provider replacement reactive

**Decision.** The kernel materializes a tracked `service-handle` for each
declared required/optional plugin service injection. Handles are accessible
through `plugin-service-handles`, `plugin-service-handle`, and
`current-plugin-service-handle`, and expose the service id, contract version,
required flag, owner plugin, live availability, current provider id,
generation, resolution count, and a detached report via
`service-handle-report`. They do not cache values: `service-handle-resolve`
and `plugin-resolve-service` resolve through the current kernel service
registry, support `:optional t` for optional injections, and update tracking
state from service registry change notifications. Core execution, tool,
context-controller, model-gateway/provider, and orchestration-runtime plugins
resolve declared services through these handles and clear start-time cached
references in `plugin-stop`.

Replacing or upgrading an active provider discovers active consumers of every
changed service contract (including optional injections and transitive service
consumers), stops them in reverse start order, stops the old provider, starts
the replacement, validates required services per consumer, and restarts
consumers in start order with fresh handle resolution. On any failure, any
consumers restarted against the replacement are stopped, the old provider and
all original consumers are restored and restarted, and `plugin-replace-error`
wraps `plugin-service-rebind-error` when required services are not restored.
Optional consumers restarted without their optional service become `:degraded`.

**Rationale.** Injection declarations previously gated activation without
providing a tracked binding, and active provider replacement left consumers
running with stale component references. Explicit handles make injection
resolvable and auditable without storing values, while stop/swap/restart
reactive replacement changes consumer behavior deterministically and preserves
transactional rollback.


## D17 — Separate event bus, event contract registry, and event catalog concepts

**Decision.** Kernel APIs no longer overload the name `event-registry`.
`event-bus` / `make-event-bus` owns typed listeners and `dispatch-event`;
`event-contract-registry` / `make-event-contract-registry` owns the unified
contract/descriptor catalog with parent/isolated lookup and effect-owned
registrations; foundation package `ailh-event-catalog` exports `event-catalog`
/ `make-event-catalog` for descriptor definitions, upcasters, codecs, and
consumer handlers. `register-event-contract` and `find-event-contract` operate
on the kernel contract registry; `event-bus-register`, `event-bus-listeners`,
and `kernel-event-bus` operate on buses; `current-event-catalog`,
`event-catalog-types`, and `event-catalog-contract-report` operate on catalogs.
Descriptors are shared through the kernel contract registry referenced by
kernels, contexts, scopes, and catalogs, and session/domain codecs accept either
a catalog or a contract registry.

**Rationale.** Separate names remove the ambiguity between dispatch listeners,
descriptor contracts, and codec/handler facades, while preserving one shared
catalog and explicit isolation boundaries for host, kernel, context, and
scope.


## D18 — Serve the security decision pipeline as a protected service

**Decision.** `:core/security-manager` publishes the protected
`:security-pipeline` contract backed by a `security-pipeline-service` that owns
the injected security manager, event bus, audit sink, and configured
governance/approval defaults. `security-pipeline-service-make-pipeline` and
`security-decision-pipeline-for-context` build per-request
`security-decision-pipeline` instances from that service, with event bus and
manager always injected and request-specific approval/governance overrides
merged or replaced explicitly. The security manager retains a manager-owned
pipeline service for standalone embedding and fallback resolution.

`:core/execution-service` and `:core/tool-executor` declare
`:security-pipeline` as a required service injection; workflow approval,
execution authorization, tool boundary, and tool executor entry points resolve
the service rather than constructing pipelines. `make-security-decision-pipeline`
remains the explicit standalone embedding helper inside `ailh-security`, and
the All-Plugin compliance direct-constructor allowlist permits it only there.

**Rationale.** Direct construction duplicated audit-sink, event-bus, and
governance/approval wiring across workflow, execution, and tool layers and
bypassed replacement of the security provider's pipeline configuration.
Publishing a versioned protected service keeps those defaults consistent,
makes provider replacement reactive for consumers, and gives the architecture
guard a concrete boundary for reviewing security-sensitive construction.


## D19 — Scope interaction providers and forbid runtime executor hook mutation

**Decision.** Control hosts publish approval and question providers as local
services in each agent's scoped service-registry overlay. `make-control-host-agent-scope`
is the public scoped-agent construction helper for a dedicated scope/context
with a service registry, and `control-host-ensure-agent-scope` attaches one to
a scope-less agent or returns an existing provider-capable scope. Agents whose
existing scope has no service-registry overlay fail closed instead of falling
back to mutating `agent-tool-executor`. Failed provider installation is rolled
back from the control plane. `tool-executor-set-approval-hook` and
`tool-executor-set-question-hook` remain exported only as standalone/embedding
helpers for direct construction and tests; the All-Plugin compliance guard
rejects calls to them anywhere in production `src/` so runtime paths must use
scoped `:tool-approval-provider`/`:question-provider` services or context
provider overrides.

**Rationale.** Mutating a shared executor from a control host leaks one host's
or agent's approval/question policy into other agents and hosts that share that
executor. Scoped provider services preserve per-agent isolation and match the
rest of the All-Plugin service model, while keeping explicit standalone helper
semantics for embedding and test fixtures without allowing runtime drift.


## D20 — Keep one canonical ID per security service contract

**Decision.** `:core/security-manager` publishes only the canonical contracts
`:security-manager`, `:security-policy`, `:capability-service`,
`:approval-service`, `:audit-service`, and `:security-pipeline`. The redundant
compatibility aliases `:policy-service`, `:policy`, `:capability-token`,
`:approval`, and `:security-audit` are removed from the plugin descriptor,
protected-service registry, catalog, service contract inventory, diagnostics,
and tests rather than deprecated indefinitely. Protected service checks now
reject alias IDs and assert they are not published.

**Rationale.** The alias publications all resolved to the same manager, pipeline,
or audit service objects and existed only as historical naming layers. Keeping
multiple contracts for one implementation expanded the protected surface,
confused provider injection/replacement ownership, and made future identity and
governance contracts harder to reason about. A single versioned canonical ID
per service gives provider replacement, documentation generation, and external
plugin authoring one clear contract surface. This is an intentional breaking
service-ID change documented for the current prototype release; external
plugins must bind to the canonical IDs.


## D21 — Remove event-catalog metadata and transitional validation shims

**Decision.** `ailh-event-catalog` no longer exports
`check-event-dispatch-mode`; kernel `dispatch-event` resolves descriptor
contracts and validates dispatch mode/payload schema automatically.
`register-event-type` accepts `:dispatch-mode` and `:payload-schema` only as
explicit keyword arguments; those keys inside `:metadata` are rejected with
`invalid-event-catalog-entry`. Architecture tests guard against reintroducing
the removed symbol and metadata compatibility fallback.

**Rationale.** The descriptor contract is the authoritative declaration, and
dispatch already fail-closes on mismatches. Keeping a manual checker and a
second metadata-based declaration path duplicated the contract and preserved
an old registration shape with no internal callers. Explicit rejection prevents
old plugins from silently registering descriptors without dispatch or schema
constraints.


## D22 — Remove public API and CLI compatibility aliases

**Decision.** The compatibility aliases `runtime-reload-skills`,
`token-meter-request-estimate`, `session-handle-projection`,
`save-session-fixture`, and `task-state` are removed from their packages;
consumers use `runtime-reload-skill-catalog`, `estimate-request-tokens`,
`project-session-handle`, `write-session-fixture`, and `task-status`. The CLI
`--session-id` alias is removed in favor of `--session`. Architecture tests
guard the removed symbols and CLI flag, and verify the canonical APIs remain
exported.

**Rationale.** These aliases had no distinct behavior and duplicated public
surfaces across Lisp APIs and CLI parsing. Removing them keeps one name per
capability, avoids stale aliases in generated inventories, and makes
user-facing behavior and errors unambiguous.


## D23 — Remove persisted-data compatibility and migration paths

**Decision.** Historical session v1 snapshot migration and legacy flat-file
fallback are removed; session storage uses only the current event-generation
format. Session plugin composition has one recorded schema with no
`:legacy-unrecorded` state or migration report field. Task lifecycle states are
limited to RFC-0003 states, with no `:pending`/`:in-progress` aliases, and
content/persistence identity uses only canonical digest paths with no legacy
digest fallback. Architecture tests guard the removed symbols, conditions,
source strings, and file backend compatibility paths.

**Rationale.** The prototype does not need historical-data compatibility.
Removing migration branches eliminates dual formats and fallback-only failure
modes, keeps storage and lifecycle contracts single-sourced, and makes legacy
data fail explicitly instead of being silently translated.


## D24 — Unify LLM streaming on the native block protocol

**Decision.** `provider-stream` is the single provider streaming protocol and
emits block-protocol events (`block-start`, typed deltas, `block-end`,
`usage-event`, `stream-finish`) natively. Providers no longer rely on a
protocol adapter, and all v2-specific API and capability names
(`provider-stream-v2`, `stream-v2-adapter`, `gateway-stream-v2`,
`stream-v2-once-with-context`, `:stream-v2`, and `:streaming-v2`) are removed.

**Rationale.** The previous adapter existed only to translate legacy
text/finish streams into block events after every provider already emitted
native block events or could do so directly. Keeping one protocol removes the
adapter compatibility branch, eliminates dual streaming entry points in the
gateway and capability catalog, and gives providers, tests, and embeddings a
single unambiguous streaming contract.


## D25 — Remove generic payload fallback and standalone conversation cache

**Decision.** Persistent event encode/decode requires a registered event codec;
unregistered event types fail with `invalid-persistence-codec` rather than
preserving or returning raw payloads. Conversations are always event-backed
through a session log (standalone conversations create an internal log), and
the local newest-first message cache fallback is removed.

**Rationale.** Both paths were compatibility affordances for extension/API
callers rather than architectural plugin paths. Requiring codecs makes durable
event contracts explicit and fail-closed, while event-backed-only conversations
keep one source of truth for model-visible history across standalone agents,
attached agents, replay, and recovery.
