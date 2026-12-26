# Architecture Decisions

This document records the durable architecture decisions for AILisp Harness.
The code, tests, [Architecture](architecture.md), and
[RFC index](rfcs/README.md) are the source of truth for current behavior.

## D1 — Keep the kernel small and capability-free

`ailh-kernel` owns only context, service/event registries, plugin lifecycle,
scopes, effects, protections, and introspection. It knows nothing about
agents, LLM providers, tools, sessions, workflows, or host modes.

## D2 — Compose runtime capabilities through the bootstrap host and plugin tree

`ailh-boot` resolves layered profiles and plugin rows
(`:plugin-bundles`, `:disabled-plugin-bundles`, `:trusted-plugins`,
`:plugins`), composes the active plugin tree, activates plugins
transactionally, and exposes composition, configuration, health, and host-mode
launch. Profiles describe capabilities as plugins and service contracts, not
as direct package wiring.

## D3 — Publish built-in capabilities as core plugins and replaceable providers

Built-in capabilities are compiled-in core plugins with `:core/*` IDs;
replaceable implementations use `:provider/*` IDs. Storage, execution, model
provider, session, and persistence backends are selected through versioned
service contracts, and required services fail closed when unavailable.

## D4 — Route runtime assembly through kernel services

`ailh-runtime` resolves active capability services through the kernel service
registry and binds them into runtime/agent contexts. Host-facing operations
live in `ailh-application`, `ailh-management`, and `ailh-services`;
protocol/control codecs live in `ailh-protocols` and `ailh-control`. Runtime
configuration is core-only, capability consumers use public protocol
interfaces, and direct concrete construction is limited to reviewed embedding
and test seams.

## D5 — Separate interfaces, implementations, and host layers

Kernel/platform/foundation sit at the bottom; protocol and capability modules
sit in the middle; host composition, application services, protocols, control,
management, and CLI sit above. Concrete providers are implementation systems
that capability consumers must not import directly. One-way dependencies are
enforced by package-boundary and compliance tests.

## D6 — Model protected services as versioned contracts with explicit trust

High-risk contracts (security, execution, and session/persistence backends)
are protected contracts registered by the bootstrap host. Every registration
path checks trusted plugin identity, declared manifest permissions, and
compatible contract versions. External replacement requires explicit profile
`:trusted-plugins` authorization; security, execution, approval, and
governance decisions remain separate.

## D7 — Use safe manifests, transactional lifecycle, and explicit cleanup

Plugin descriptors and profile/config S-expressions are parsed with
`*read-eval* nil`, bounded input/nesting, and trailing-data rejection. Plugin
activation is dependency-ordered and transactional; failure rolls back owned
scopes, effects, registrations, and resources. External plugin code is trusted
in-process Lisp code; the architecture protects contract-level provisioning,
not arbitrary Lisp execution.

## D8 — Record plugin composition in sessions and replay surfaces

Session metadata records effective plugin composition (plugin IDs, versions,
statuses, declared contracts, and service providers). Replay, fork, export,
and import validate composition metadata and fail closed on incompatible
compositions. Control, CLI, diagnostics, and dumps expose composition and
health while redacting secrets.

## D9 — Keep configuration and credentials explicit

Layered profiles have explicit merge/replace rules, schema validation, and
attribution. Secrets are references (environment/keychain names), never
profile literals; dumps and diagnostics redact secret values. User directories
resolve through `ailh-platform`, defaulting to `$HOME/.ailisp-harness` while
honoring explicit XDG Base Directory environment variables.

## D10 — Extend through published seams, not new registries

Shared contracts in `ailh-event-catalog`, `ailh-definition-registry`,
`ailh-config`, `ailh-telemetry`, `ailh-persistence`, and `ailh-transport` are
the extension points for future domains. New work attaches through documented
seams in the [Future RFC Module Map](future-module-map.md) rather than adding
parallel registries or hidden global state.

## D11 — Treat the service registry as the single authoritative service source

Service resolution uses only the kernel service registry bound to a context.
Service contracts have no context-key field; standalone contexts bind an
explicit registry on demand, and scoped contexts publish local registry
overlays. Missing services fail closed. Context keys are reserved for the
reviewed diagnostics infrastructure boundary.

## D12 — Model isolation as kernel lookup boundaries and one view-copy rule

`make-scope`, `make-context`, and `make-service-registry` support strict
`:isolated t` lookup boundaries. `isolate` and `with-isolated-service` create
isolated views with explicit copy semantics. Capability `*-for-scope` methods
share one copy rule so tool, provider, prompt, skill, and subagent views do
not diverge or leak scoped state.

## D13 — Unify reversible registration under kernel effect fibers

Reversible registrations attach to kernel effect fibers owned by plugin,
scope, or transaction boundaries. Registrations for services, events, tools,
permissions, providers, prompts, skills, and scopes share one ownership and
reverse-order cleanup path. Plugin and transaction reports expose detached
owned effects for diagnostics.

## D14 — Use Cordis-compatible cascade middleware for interception chains

Kernel event dispatch `:cascade` runs listeners as `(handler context next)`
with continuation semantics: omitting `next` short-circuits, repeated or
post-return `next` fails, and errors propagate. Security policy, approval, and
tool-question interception use injected cascade chains; standalone constructors
without an event bus keep direct hook evaluation.

## D15 — Generate contract/event matrices and enforce descriptor invariants

Event descriptors declare payload schemas, dispatch modes, and key-event
invariants; kernel dispatch validates descriptors before listeners run.
`scripts/contract-matrix.sh` generates contract/event matrices and verifies
inventory, export-map, and package-dependency counts so documentation and
invariants do not drift.

## D16 — Make service injection tracked and provider replacement reactive

Plugin service injections resolve through tracked handles backed by the live
kernel registry, without caching values. Replacing a provider stops and
restarts dependent consumers in dependency order, validates required services,
and rolls back to the previous provider and consumers on failure.

## D17 — Separate event bus, event contract registry, and event catalog concepts

The kernel separates dispatch (`event-bus`), descriptor/contract storage
(`event-contract-registry`), and the descriptor/codec/handler facade
(`event-catalog`). Registries support explicit isolation boundaries; session
and domain codecs reuse the same descriptor catalog.

## D18 — Serve the security decision pipeline as a protected service

`:core/security-manager` publishes the protected `:security-pipeline` service.
Execution and tool boundaries resolve that service instead of constructing
pipelines directly; explicit standalone pipeline construction remains an
embedding helper in `ailh-security`.

## D19 — Scope interaction providers and forbid runtime executor hook mutation

Control hosts publish approval and question providers as per-agent scoped
services and fail closed when an agent scope lacks a service-registry overlay.
Runtime paths must not mutate shared tool executor hooks; the standalone hook
setters remain embedding/test helpers only and are rejected by compliance
guards in production paths.

## D20 — Keep one canonical ID per security service contract

`:core/security-manager` publishes one canonical contract ID per security
capability: `:security-manager`, `:security-policy`, `:capability-service`,
`:approval-service`, `:audit-service`, and `:security-pipeline`. Protected
service checks reject undeclared IDs so provider injection, replacement, and
external plugin authoring share one contract surface.
