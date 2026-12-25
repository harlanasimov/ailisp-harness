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
that protocol package. `ailh-product-adapter` remains a plugin-free
application-layer compatibility facade. Host/application packages are
plugin-free, and the All-Plugin boundary checker fails on any host/application
core-plugin factory or stale exception.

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
owned scopes, context bindings, effects, service registrations, and resources.
External plugin code is trusted in-process Lisp code; the architecture protects
contract-level provisioning, not arbitrary Lisp execution.

**Rationale.** Safe parsing and reversible lifecycle behavior make plugin
management predictable and diagnosable while keeping the trust boundary
explicit.

## D8 — Record plugin composition in sessions and replay surfaces

**Decision.** Session metadata records effective plugin composition (plugin
IDs, versions, statuses, declared service contracts, and service providers).
Replay, fork, export, and import validate or migrate composition metadata;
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

**Decision.** Shared registries (`ailh-event-registry`,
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

**Decision.** Service resolution is authoritative through the kernel service
registry associated with a context. Service-contract context keys are retained
only as compatibility observation/migration projections for standalone
contexts and legacy tooling; new code must not read them as the primary
service lookup. `context-resolve-service` resolves through the bound registry
and only consults a compatibility key when the context has no registry binding.
Kernel and runtime contexts are bound to their registry, agent/service scopes
publish scoped overrides into owned registry overlays, and registry-bound
contexts fail closed when a required service is absent instead of silently
falling back to a context key. The All-Plugin boundary guard scans production
source for direct `context-get`/`context-has-p` reads of service-contract
context keys and permits them only in plugin lifecycle compatibility bindings
and kernel context infrastructure.

**Rationale.** A single truth source prevents plugin replacement, scoped
overrides, and service diagnostics from diverging from the compatibility
context projection, while preserving standalone embedding and migration paths
without leaving a hidden primary resolution path.
