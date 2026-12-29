# Architecture Decisions

This document records the durable architecture decisions for AILisp Harness.
The code, tests, [Architecture](architecture.md), and
[RFC index](rfcs/README.md) are the source of truth for current behavior.

## D1 — Keep the kernel small and capability-free

`ailh-kernel` owns only context, service/event registries, plugin lifecycle,
scopes, effects, protections, and introspection. It knows nothing about
agents, LLM providers, tools, sessions, workflows, or host modes.

## D2 — Compose runtime capabilities through the bootstrap host and plugin tree

`ailh-boot` resolves RFC-0005 Profiles/Bundles/Compositions, composes the
active plugin tree from canonical `:configuration`/`:bundles`/`:plugins`
sections and `:governance`, orchestrates the host-owned Runtime instance
lifecycle, activates plugins transactionally, and exposes composition,
configuration, health, and host-mode launch. Profiles describe capabilities as
plugins and service contracts, not as direct package wiring; Runtime instance
lifecycle is not a Kernel component (D48).

## D3 — Publish built-in capabilities as core plugins and replaceable providers

Built-in capabilities are compiled-in core plugins with `:core/*` IDs;
replaceable implementations use `:provider/*` IDs. Storage, execution, model
provider, session, and persistence backends are selected through versioned
service contracts, and required services fail closed when unavailable.

## D4 — Route runtime assembly through kernel services

`ailh-services` resolves active capability services through the kernel service
registry, assembles/closes the host-owned Runtime instance facade, and binds
services into runtime/agent contexts. Host-facing operations live in
`ailh-application`, `ailh-management` (plugin store only), and `ailh-services`
(runtime instance assembly, profiles, health, host facades); protocol/control
codecs live in `ailh-protocols` and `ailh-control`. `ailh-runtime` was deleted
in R5. Runtime
configuration is core-only, capability consumers use public protocol
interfaces, and direct concrete construction is limited to reviewed embedding
and test seams; Runtime instance lifecycle is host orchestration, not a Kernel
component (D48).

## D5 — Separate interfaces, implementations, and host layers

Kernel/platform/foundation sit at the bottom; protocol and capability modules
sit in the middle; host composition, application services, protocols, control,
management, and CLI sit above. Concrete providers are implementation systems
that capability consumers must not import directly. One-way dependencies are
enforced by package-boundary and compliance tests.

## D6 — Model protected services as versioned contracts with explicit trust

High-risk contracts (security, execution, model gateway, and
session/persistence backends) are protected contracts registered by the
bootstrap host. Every registration path checks trusted plugin identity,
declared manifest permissions, and compatible contract versions. External
replacement requires explicit profile `:governance (:trusted-plugins ...)`
authorization; security, execution, approval, and governance decisions remain
separate. Framework-internal scope overlays (for example scoped agent gateway
wiring) may shadow a protected service only outside plugin lifecycles and only
when the inherited definition came from a trusted plugin with the required
permission; caller-supplied owners are never treated as trust.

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

(Pre-R0 API terminology: the cleanup-ownership mechanism called "effect fiber"
here is renamed `resource-owner`/`scope-resource` by D32; execution `fiber` is
reserved for RFC-0002 concurrency.)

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

## D21 — Keep the minimal kernel runtime contract capability-free

RFC-0002 formalizes the kernel/runtime boundary: Context, Service Registry,
Event Dispatcher, Fiber Management, Effect Handling, Scope Management, and
Plugin Lifecycle are mechanisms only. Higher-level capabilities (agents,
providers, tools, sessions, memory, workflows, UI) stay plugins; the kernel
never depends on higher-level plugins, and package/symbol visibility is not a
security boundary. `ailh-kernel` remains the current anchor.

## D22 — Make plugin lifecycle, scope ownership, and effects explicit

RFC-0003 defines plugin lifecycle states from Discovered through Unloaded
(with Failed), dependency-aware activation and shutdown, plugin-owned Scopes,
context propagation and cancellation, and controlled Effect execution through
registered handlers after authorization and policy checks. Effect construction
is never execution; cleanup is deterministic, idempotent, and isolated from
individual cleanup failures.

## D23 — Treat service registry and event system as in-memory kernel infrastructure

RFC-0004 defines service registration/lifecycle/replacement and typed event
publication/subscription with synchronous and asynchronous dispatch. The
service registry models a closed lifecycle (`Registered -> Initialized ->
Available -> Unavailable -> Unregistered`, plus `Failed`), resolves only
`Available` definitions, validates required/optional dependency constraints and
cycles, and supports controlled replacement with consumer-impact analysis,
ownership preservation, cache invalidation, and fail-safe rejection of
incompatible versions or active consumers unless explicitly overridden.
Registration auto-activates definitions by default for direct embedding use,
while `:auto-activate nil` supports staged lifecycle transitions. Optional
registry/event authorizer hooks provide governance without implying
authorization from discovery or resolution.

Runtime events carry immutable id/type/version/source/timestamp/correlation/
causation/payload metadata; subscriptions support priority, scope/owner cleanup,
one-shot delivery, and optional filters; dispatch supports synchronous modes
and managed asynchronous execution with explicit deterministic waiting.
Handler failures are isolated, recorded, and reported through diagnostics; they
are never silently discarded. In-memory delivery is explicitly process-local,
best-effort, non-durable across process termination, may duplicate under
async execution or retry, and provides no global ordering. Durable delivery is
a dedicated plugin responsibility, and registrations follow owner lifecycle.

## D24 — Compose runtime from declarative profiles, bundles, and capability plans

RFC-0005 requires declarative Profiles and Bundles, deterministic dependency
resolution, configuration precedence (Plugin Defaults → Bundle → Profile →
Environment → Explicit Runtime Overrides), validated composition lock
manifests, controlled profile switching, and one shared kernel implementation
across profiles. R4 realizes this in `ailh-boot` as Bundle/Profile/Composition/
Composition Plan/Composition Lock Manifest models plus a Composition Manager
that resolves deterministically, validates dependencies/conflicts/governance
before activation, applies lifecycle operations through the kernel plugin
manager, protects active executions during profile switching, and rolls back
failed switches while recording history. Lock manifests are schema-version 1
deterministic S-expression data containing versions, dependencies,
configuration fingerprints, compatibility/governance metadata, and a digest;
configuration values themselves (especially secrets) are never serialized.
RFC-0029 adds capability contracts, plugin-layer capability catalog/query,
and provider resolution results over RFC-0004/RFC-0008 metadata; RFC-0005
remains the sole owner of Profiles/Composition/Composition Plans/Lock
Manifests/activation. A Runtime Capability is distinct from an authorization
Capability, and discovery/resolution never grants invocation permission.

## D25 — Execute agents as bounded Runs with replaceable Agent Loops

RFC-0007 separates Agent definition from Run execution: every Run has unique
identity, lifecycle, Context, Scope, cancellation signal, execution limits,
observable events, and a terminal state. The Run Manager owns lifecycle
validation and cleanup; Agent Loop implementations are replaceable through
stable interfaces. Model and tool invocations remain provider-independent,
independently traceable, and routed through Effect/governance controls.

## D26 — Keep Session, Workspace, Task, and Artifact as distinct domain entities

RFC-0010 defines independent identities and lifecycles for Sessions
(interaction context), Workspaces (resource environment), Tasks (bounded work),
Artifacts (persistent outputs with provenance and versioning), and Runs (one
Agent execution). Cross-entity links use stable identifiers, closing one
entity does not implicitly delete others, and persistence backends remain
replaceable and outside the kernel.

## D27 — Govern live programming and self-modification as controlled change

RFC-0025 defines managed Lisp Image lifecycle, live programming, Definition
Registry tracking, structured introspection, and runtime change management;
image persistence must account for external resources that cannot be
serialized. RFC-0026 requires every production self-modification to be an
explicit Change/ChangeSet with risk classification, validation independent of
deployment authorization, separation of code generation from approval and
deployment authority, controlled deployment, and recovery readiness. Kernel
changes require stronger controls than plugin changes; rollback cannot reverse
external side effects.

## D28 — Model recursive inference as a bounded programmable runtime capability

RFC-0027 defines the Recursive Inference Runtime (RIR): a programmable Context
Environment, inference nodes and child inferences, inherited budgets (depth,
nodes, model calls, tokens, time, concurrency, context/tool use), result
aggregation, and inference traces. RLM is an inference capability, not a Memory
or Knowledge system; recursive delegation inherits identity, policy, and budget
constraints.

## D29 — Distinguish checkpoints, undo, and recovery

RFC-0028 defines Checkpoint (recoverable execution state at a valid boundary),
Undo (explicit reversal of reversible or compensatable operations), and
Recovery (restoration to a valid execution state). Checkpoints declare
captured, referenced, reconstructible, and non-recoverable state; unknown
outcome external operations are reconciled rather than blindly repeated;
partial recovery is explicit; restoration never re-enables obsolete
permissions.

## D30 — Enforce production security boundaries outside Lisp namespaces

RFC-0030 distinguishes Host, Trusted Kernel, Trusted Plugins, Untrusted
Execution, Agent Execution, Tenant, and External System domains and defines
isolation levels 0–4 from logical Context/Scope isolation through OS
processes, sandboxes/containers, and VMs/microVMs. Lisp packages, symbols,
lexical environments, dynamic bindings, and namespaces are never security
boundaries; untrusted code requires OS-level isolation, tenant isolation covers
persistent storage and integrations, production disables unrestricted runtime
mutation by default, and incident recovery follows RFC-0026/RFC-0028 without
restoring revoked credentials or permissions.

## D31 — Freeze a compatibility-free target module map

The RFC-0002–RFC-0030 refactor has no compatibility or migration burden: no
external system or user depends on AILisp Harness. The target ASDF module map
is frozen in `docs/architecture.md` (R0 table): retain `ailh-platform`,
`ailh-kernel`, `ailh-foundation`, and the existing capability/protocol/host
modules unless explicitly merged; rename `ailh-agent` and merge
`ailh-agent-lifecycle` into `ailh-agent-runtime`; delete `ailh-runtime` by
folding composition into `ailh-boot`/`ailh-services`; narrow `ailh-management`
to plugin store/management; add the RFC-owned modules `ailh-workspace`,
`ailh-task`, `ailh-recovery`, `ailh-identity`, `ailh-governance`,
`ailh-capability`, `ailh-isolation`, `ailh-memory`, `ailh-inference`,
`ailh-image`, `ailh-change`, `ailh-dsl`, `ailh-operations`, `ailh-evaluation`,
`ailh-devtools`, and `ailh-testing`. Target dependency directions are frozen in
`docs/package-dependencies.md`: execution protocol depends on isolation
contracts (not vice versa), session/content/task/workspace/persistence are
domain base modules independent of agent/LLM/tool/orchestration, `ailh-task` is
shared below workflow/orchestration, `ailh-security` never depends on
identity/governance, `ailh-recovery` depends only on persistence/domain/security
contracts (not image/operations), and host/boot modules remain capability-free
while UI/devtools/testing consume public services/protocols only.

## D32 — Freeze canonical runtime terminology

R0 fixes one meaning per core term and requires qualified names where domains
overlap. `effect`/`effect-handler`/`effect-pipeline` mean controlled kernel
operations; reversible cleanup resources are `cleanup`/`scope-resource`, never
`effect`. `fiber`/`fiber-supervisor`/`cancellation-token` mean execution
concurrency and cancellation; existing `effect-fiber` cleanup ownership is
renamed `resource-owner`/`scope-resource`. Runtime capabilities
(`runtime-capability`), authorization grants (`auth-capability`), and skill
bundles (`skill-bundle`) are distinct. `workspace` is a domain entity,
`task` is an RFC-0010 entity consumed by both orchestration and workflow,
`image` covers RFC-0025 in `ailh-image` while RFC-0016 owns development environment/REPL integration, `isolation-*` belongs to
`ailh-isolation` while `execution-backend` remains in `ailh-execution-core`,
and `checkpoint`/`undo-record`/`recovery-plan` are distinct under
`ailh-persistence`/`ailh-recovery`.

## D33 — Generate service contract artifacts from one source catalog

`docs/service-contracts.sexp` is no longer a hand-maintained source of truth.
The canonical data lives in the compiled source catalog
`src/boot/service-contract-catalog-core.lisp`,
`src/boot/service-contract-catalog-runtime.lisp`,
`src/boot/service-contract-catalog-platform.lisp`, and
`src/boot/service-contract-catalog.lisp` (plus built-in plugin descriptors and
protected contracts). `ailh-boot:service-contract-inventory-data` exposes it,
and `scripts/contract-matrix.lisp` generates `docs/service-contracts.sexp`,
`docs/contract-matrix.md`, the generated inventory sections, orchestration
export-map counters, and the package dependency baseline. `--check` fails on
drift; contributors regenerate with `./scripts/contract-matrix.sh --write`.

## D34 — Measure roadmap completion by RFC refactor acceptance

`docs/roadmap.md` status values describe whether work has been refactored to
the new RFC architecture and accepted, not whether a pre-refactor feature
merely exists. `Refactored` means the RFC scope is implemented according to
the target module map/naming/dependency rules and its acceptance tests pass;
`Partial` means some RFC scope is refactored and accepted; `Baseline` means only
the pre-refactor implementation exists; `Planned` means no implementation yet.
RFC and milestone statuses are reclassified against this definition as the
refactor progresses.

## D35 — Expose execution Fibers in the kernel with platform-owned scheduling

R1a separates execution concurrency from resource ownership. `ailh-kernel`
exports the Fiber abstraction (`make-fiber`, parent/child links, cancellation
propagation, Supervisor failure reporting, execution metadata, Context/Scope
association), while `ailh-platform` provides the default `platform-fiber`,
scheduler, and hierarchical `cancellation-token` implementation. Existing
cleanup ownership is migrated to `resource-owner`/`scope-resource` and is no
longer called an effect fiber. A fiber failure is reported to its Supervisor
and remains observable even when no caller joins it.

## D36 — Make Context structured and Scope cleanup resource-based

R1b replaces arbitrary context-key dependency injection with structured
execution metadata: runtime ID, execution ID, parent, plugin identity, active
Scope, cancellation token, trace/correlation metadata, and diagnostics sink.
Services resolve only through the bound service registry. Scopes gain unique
identities, explicit lifecycle status (`:active`/`:closing`/`:closed`),
parent-linked cancellation tokens, `scope-resource` cleanup records, and
deterministic reverse-order cleanup with isolated failures. Nested scope cleanup
cannot release parent resources, and each resource belongs to one owning Scope
or resource owner.

## D37 — Execute Effects only through the controlled handler pipeline

R1c introduces the declarative `effect` model and `effect-pipeline`. Effect
construction records type, payload, context, scope, cancellation token,
deadline, and audit metadata but never executes. Submission resolves Context,
checks cancellation/deadline, policy, and authorization, resolves a registered
`effect-handler`, executes it (bounded by the deadline), and records an
`effect-result` with an audit/trace plist. Missing handlers, denial,
unauthorized, cancellation, timeout, handler failure, and success are explicit
outcomes. Reserved `:service/call`, `:event/publish`, and `:tool/execute`
handler contracts are defined for later Phase 2 integration; no business module
bypasses the guarded tool or service paths in R1.

## D38 — Make the plugin manager the single lifecycle authority with manifest v2

R2 replaces the old plugin status machine and manifest fields with the
manifest-v2 contract and a kernel-owned `plugin-manager`. Manifests declare
plugin ID, version and Kernel compatibility, structured required/optional
dependencies, lifecycle entry points, provided/consumed services and
published/subscribed events, configuration requirements, capabilities,
permissions, and metadata; legacy keys are rejected rather than adapted.

The lifecycle is Discovered → Registered → Resolved → Initialized → Activated
→ Deactivating → Stopped → Unloaded, with Failed reachable from any lifecycle
operation. Resolve validates dependencies, versions, and compatibility;
activation requires initialized state plus satisfied required dependencies and
services; deactivation/stop are dependency-aware and bounded by platform
timeouts. Failed initialization/activation/unload isolates the failure and
cleans plugin-owned scopes, while shutdown-stop failures roll the plugin back
to its active state and emit a failure event so callers can apply cleanup
policy without corrupting unrelated plugins. Optional-service degradation
remains Activated and is surfaced through health and degraded/recovered events,
while unavailable required services keep a plugin blocked in Resolved state.
Restart, recovery, and transactional replacement (including descriptor
replacement through `plugin-manager-replace`) go through the same manager so
recovery cannot bypass dependency or compatibility validation; manifest
`:health`/`:migrate` entry points dispatch through the same hook resolver and
emit health-changed/replaced lifecycle events. `define-plugin` expands
declarative clauses into manifest-v2 descriptor/factory metadata without
lifecycle side effects.

## D39 — Converge host/application layers into one composition-only host

R5 deletes `ailh-runtime`; its runtime configuration, profiles, context
bindings, health reports, and time context move to `ailh-services`.
`ailh-management` retains only plugin-store management and conditions.
`ailh-boot` owns the RFC-0005 Composition Manager and bootstrap host with no
legacy profile object or separate host plugin-tree/profile slots; activation
consumes the composed runtime plugin tree. CLI, control, ACP/SDK, and Emacs
adapters consume the new Composition/Plugin/Service contracts, inspect
surfaces expose composition/plan/lock manifests, and example profiles use the
canonical `:version`/`:configuration`/`:bundles`/`:plugins` format.

## D40 — Make the Run Manager the sole owner of Run lifecycle state

RFC-0007 replaces the baseline `agent-run-state`/`src/agent/registry.lisp`
Run state with a versioned `:run-manager` service contract in
`ailh-agent-protocol`, implemented by `ailh-agent-runtime` and provided by the
`:core/run-manager` plugin. `:agent-registry` owns immutable Agent definitions
and `:agent-loop` is the replaceable execution strategy; the legacy
`:agent-manager` contract is retired. Run states are
`created → queued → starting → running ↔ waiting → finalizing` with terminal
`completed`, `failed`, `cancelled`, and `timed-out`; terminal Runs are
immutable, cancellation/timeout propagate through cancellation tokens and child
Scopes, and every transition is validated, observable through registered Run
events, and persisted through the event store/outbox when persistence is
configured. Limits are resolved from Agent/Profile/policy with the most
restrictive value winning.

This separates Agent definitions, Run execution, and orchestration policy;
alternatives of keeping Run state in an Agent registry or exposing mutable Run
records across services were rejected because they duplicate lifecycle authority
and make cancellation/recovery inconsistent. Implementation lives in `ailh-agent-runtime`: canonical Run values/conditions
and service contracts are owned by `ailh-agent-protocol`, the Run Manager and
`:core/run-manager` service publish Run lifecycle events and enforce limits,
cancellation, timeout, and finalization cleanup, and the legacy
`ailh-agent-lifecycle` system, `:core/agent-manager` plugin, and
`:agent-manager` contract were removed in M37A. Contract details are frozen in
[Phase 2 contracts](phase-2-contracts.md).

Implementation note (M37/M37A): `ailh-agent-runtime` and `:core/run-manager`
implement the RFC-0007 Run Manager contract with deterministic
lifecycle/limits/timeout/cancellation/handoff tests; the merged runtime also
owns `:core/agent-registry` and `:core/agent-loop`. Services, control, CLI,
orchestration, workflow, and examples consume `:run-manager`,
`:agent-registry`, `:agent-loop`, and `ailh-agent-runtime` public APIs
directly.

#Implementation note (M37A): `ailh-llm` now exposes the RFC-0006 canonical
message metadata/extensions, `model-request`/`model-response` and accessors,
canonical stream events with envelope stamping and terminal subclasses, typed
RFC error categories and HTTP mapping, `model-capabilities` modality/
structured-output/tool-choice/sampling negotiation, extended retry policy, and
fallback request preservation; `ailh-llm-providers` keeps vendor payloads,
credentials, and transport details isolated. The contract gap matrix is
[RFC-0006 gap matrix](rfc-0006-gap-matrix.md). M37A also aligned request
context/middleware/router/circuit-breaker/access-policy/redaction/accounting
and the Model Effect boundary: `:core/model-gateway` registers
`:model/complete` and `:model/stream-open` handlers on the Kernel Effect
pipeline, and Agent Runtime/MCP sampling never call the gateway directly.
Model lifecycle events (`:model/request-*`/`:model/stream-*`) are emitted with
redacted usage/cost/audit metadata, aggregated by observability, and persisted
through event-store/outbox codecs and optional `:core/run-manager` wiring.
`ailh-llm-providers` now also provides Anthropic and Gemini adapters plus
recorded HTTP/SSE offline contract fixtures; provider plugins register only
through `:provider-registry` and credential configuration accepts references
(environment or named) only. RFC-0006/0007 are Refactored in 0.5.0; multimodal
media limits and other non-blocking hardening remain post-0.5.0 follow-ups.

# D41 — Keep Session, Workspace, Task, and Artifact as independent L2 domains

RFC-0010 freezes four independent domain modules with stable-ID links and
explicit lifecycles. `ailh-session` owns interactions/session projections,
new `ailh-workspace` owns workspace identity/ownership/resources/lifecycle,
new `ailh-task` owns work units/dependencies/completion criteria, and
`ailh-content` owns Artifact identity/metadata/versioning/provenance over the
content/attachment stores. No new `ailh-artifact` module is introduced.
`ailh-orchestration` and `ailh-workflow` consume `ailh-task`; `ailh-task` sits
below scheduling and never constructs Runs. Domain entities use opaque
Run/Task/Workspace/Session IDs for cross-entity links and never import
agent/LLM/tool/orchestration/workflow implementations. Workspace file/process
access is effect-mediated through workspace/execution providers, not direct
filesystem I/O in the domain module. Closing/archiving/deleting one entity does
not implicitly delete associated entities; retention policies are explicit.

## D42 — Put model gateway, agent runtime, and context behind service/effect contracts

RFC-0006/0009 contracts are provider-neutral and effect-mediated. `ailh-llm`
owns message IR, model request/response/stream, capability negotiation,
gateway/routing/middleware and provider-registry protocols; concrete provider
payloads/credentials stay in `ailh-llm-providers` plugins. `ailh-agent-runtime`
consumes `:model-gateway`, `:context-controller`, `:tool-executor`,
`:security-manager`, and persistence/event contracts through service handles.
Agent Runtime never calls providers directly: model calls are `:model/complete`
or `:model/stream-open` Effects handled by `:core/model-gateway`, and tool calls
are `:tool/execute` Effects handled by `:core/tool-executor`. Context is an
explicit bounded `context-snapshot` with provenance and untrusted-data markers,
assembled by `ailh-context`/`ailh-context-bridge` under `:context-budgets`,
`:context-compaction`, and `:context-spill` contracts; it is not arbitrary
context-key DI or a persistent domain entity. Cancellation/deadlines propagate
through Run/Scope tokens and Effect context; recovery persists snapshots without
replaying model/tool side effects.

## D43 — Separate execution backend selection from isolation enforcement

RFC-0023 owns identity/authorization/auth-capability/Trust/Tenant and the
Security Manager coordination entry point; its implementation is split between
`ailh-security` (authorization/policy/capability/audit pipeline) and
`ailh-identity` (identity/authentication/tenant/trust records), with
`ailh-security` never importing `ailh-identity`. RFC-0012 owns execution
backends/requests/sessions/profiles and consumes RFC-0023 decisions plus
RFC-0024 governance; `ailh-isolation` defines isolation levels 0–4, profiles,
and provider contracts and verifies external enforcement; `ailh-execution-core`
defines execution request/result/session/profile/state-machine and the
`:execution-service`/backend registry contracts; `ailh-execution-adapters`
implement concrete backends and never evaluate authorization or import
`ailh-tools`. Execution Service accepts only `:execution/submit` Effects,
authorizes through the RFC-0023 Security Manager, selects a backend whose
certified isolation capability is at least the profile requirement, opens an
isolation session through a registered provider, and never downgrades isolation. Remote
worker placement is orthogonal to isolation level: a remote backend must still
meet the required enforced level. Missing or unverified enforcement fails
closed; unknown external outcomes become `:indeterminate` and are never
auto-retried.

## D44 — Separate durable persistence from recovery decisions

RFC-0015/0028 define `ailh-persistence` as the durable substrate (repositories,
append-only event store, transactional outbox/inbox, idempotency records,
runtime epoch/lease fencing, checkpoint payload store, definition snapshots,
migrations) and `ailh-recovery` as semantic checkpoint/undo/recovery
orchestration (checkpoint selection/validation/restore, undo/compensation
records, recovery plans/attempts, reconciliation decisions, resumption policy).
Persistence never imports recovery or domain implementations; recovery depends
on persistence/security/domain public protocols and may not import
`ailh-image`, `ailh-operations`, or `ailh-change`. Kernel event dispatch is
process-local and best-effort; durable domain events commit with aggregate state
through the outbox and may be dispatched afterward. Recovery revalidates
current authorization/policy, does not restore revoked credentials or outdated
permissions, treats uncertain external effects conservatively, and reports
partial recovery explicitly.

## D45 — Adapt workflow, tools, and skills through activity/effect contracts

RFC-0021/0022 keep workflow, tool, and skill ownership separate.
`ailh-workflow` owns durable definitions/instances/steps/activities, timers,
signals, approvals, retries, compensation, and workflow recovery; it consumes
`ailh-task`, persistence/security/recovery protocols and dispatches Agent/Tool/
Execution work as `:workflow/activity-dispatch` Effects handled by registered
activity handlers, with stable logical idempotency keys and persisted step
results before downstream scheduling. `ailh-tools` separates tool definitions
from provider bindings; every invocation goes through `:tool/execute` Effects
and `:tool-executor` with authorization/approval/bounds/audit, while built-ins
and MCP/LSP integrations are providers registered through Scope ownership.
`ailh-skills` owns skill definitions/catalog/selection/loading as bounded
reference guidance injected into context with provenance; skills never execute
code or grant permission, and capability bundles/marketplace metadata attach
through identity/governance/content/persistence contracts without a parallel
registry. Workflow recovery remains at-least-once plus idempotency,
reconciliation, explicit indeterminate outcomes, and compensation; exactly-once
external side effects are not assumed.

## D46 — Freeze Kernel runtime immutability

Runtime Kernel code and Kernel definitions are immutable within a running
Image/process. Extensibility is provided exclusively through plugins, versioned
services, registered events, Effect handlers, Profiles, and Definitions; no
capability/runtime layer may expose or invoke Kernel mutation APIs.

Kernel evolution requires an offline source change, versioned build, and
controlled deployment/switch to a new validated Image/process with compatibility
validation under RFC-0025. RFC-0026 self-modification is limited to plugins,
Agent/Workflow/Tool Definitions, configuration, and data; it must reject
attempts to target Kernel code, packages, or definitions. RFC-0030 treats
runtime Kernel mutation attempts as fail-closed security violations. This keeps
Kernel behavior reproducible and guarantees new upper-layer features compose
through stable extension points without modifying the Kernel. Enforced by RFC
documentation checks and architecture guards against Kernel mutation APIs in
capability/runtime layers.

## D47 — Consolidate capability, recovery, and image/live-programming ownership

Single ownership is enforced across the RFC set to prevent parallel registries, lifecycle state machines, and recovery specifications:

- **Services and composition:** RFC-0004 remains the sole lower-layer Service Registry and Event System. RFC-0005 remains the sole authority for Profiles, Bundles, Composition Manager, Composition Plan, Composition Lock Manifest, profile switching, and activation/deactivation. RFC-0029 is limited to a plugin-layer Capability Catalog/Query/Resolution over RFC-0004/RFC-0008 metadata; its resolution results are side-effect-free inputs to RFC-0005 and MUST NOT define a parallel composition lifecycle, plan, lock, or activation API.
- **Persistence and recovery:** RFC-0015 owns only the persistence substrate (repositories, codecs, event log, outbox/inbox, idempotency, runtime epoch/lease fencing, checkpoint payload/metadata storage, definition snapshots). RFC-0028 owns execution semantics: checkpoint scope/selection/restore, undo/compensation, execution journal semantics, Recovery Plan/Operation/Lifecycle/Decision, reconciliation decisions, and resumption. D44 remains the implementation boundary between `ailh-persistence` and `ailh-recovery`.
- **Images and live programming:** RFC-0025 is the sole normative owner of Lisp Image lifecycle, Live Programming, Definition change protocols, runtime introspection, and image consistency/recovery; `ailh-image` implements these contracts. RFC-0016 is limited to development environment, REPL session, mode policy, compile/load workflow delegation, and remote development access over RFC-0025/RFC-0008/RFC-0014 public contracts, and MUST NOT define Image Manager, image lifecycle, or live-update lifecycles.

Enforced by RFC documentation and architecture guards that require the ownership phrases and reject duplicate composition/recovery/image lifecycle APIs in the subordinate RFCs.

## D48 — Keep Runtime instance lifecycle in host/operations, not Kernel

The runtime concepts have one canonical relationship:

- **Lisp Image (RFC-0025, `ailh-image`):** versioned Lisp environment/build artifact started as a process; image lifecycle, metadata, compatibility, and save/restore are owned by RFC-0025.
- **Runtime instance:** one host-orchestrated execution of a composition inside a Lisp Image/process. It has a runtime ID, composition/profile and plan/lock references, one Kernel instance, one active plugin tree, host-owned services, Scope/resource ownership, health/readiness, and lifecycle state. Normally one primary Runtime instance runs per process; multiple isolated Runtime instances in one process are limited to embedding/tests.
- **Bootstrap/application host (RFC-0001/0005, `ailh-boot`/`ailh-services`, future `ailh-operations`):** owns Runtime instance lifecycle orchestration (create/start/drain/stop/shutdown), profile/composition resolution, Kernel creation, plugin-tree boot/shutdown, mode launch, and health facades. There is no Kernel Runtime Manager and no Kernel `create-runtime`/`start-runtime`/`stop-runtime`/`dispose-runtime` API.
- **Kernel (RFC-0002, `ailh-kernel`):** owns only single-Kernel start/stop and Context/Scope/Fiber/Effect/Service/Event/Plugin lifecycle mechanisms. It MUST NOT own Runtime instance orchestration, runtime leases/fencing, worker registry, or scheduler recovery.
- **Plugin tree (RFC-0005/0008):** active plugins resolved by the Composition Manager and managed by the Plugin Manager inside a Runtime instance; it is not a Runtime definition.

Runtime Lease/Fencing durable records belong to RFC-0015 `ailh-persistence`. Lease coordination, heartbeat, ownership transfer, worker registry, and scheduler-recovery coordination belong to future `ailh-operations` core plugin capabilities (and existing scheduler/orchestration plugin services); Kernel MUST NOT add lease, scheduling, or worker-registry primitives. Enforced by RFC documentation and architecture guards.

## D49 — Treat PostgreSQL as a replaceable persistence provider, not a Kernel dependency

Persistence is accessed only through RFC-0015 persistence protocols and service contracts. PostgreSQL is the initial default backend provider selected through plugin/profile composition; it may be replaced by another persistence backend without changing the Kernel or domain contracts.

The Kernel MUST NOT depend on PostgreSQL or any database driver. Domain and capability modules depend only on persistence protocols/services and MUST NOT connect to a database directly. Durable events are stored and delivered through event-store/outbox core plugin services; the in-memory Event Bus remains process-local, best-effort, and is never the durable event source. PostgreSQL HA, backup, migrations, and operational procedures are provider-specific deployment concerns, not Kernel or domain requirements.

## D50 — Split Agent-facing capability domain from generic capability discovery

RFC-0022 is the single owner of the Agent-facing Skills, Tools, Tool Providers,
Skill Packages, Capability Bundles, and Marketplace domain model, including its
domain registries and distribution/packaging rules. RFC-0029 is the generic
lower-layer capability metadata, Capability Catalog, query, and provider
candidate resolution contract; it consumes RFC-0004 Service Registry, RFC-0008
plugin lifecycle metadata, and domain definition registries without defining a
Skill/Tool/Marketplace domain model or domain registry.

RFC-0022 consumes RFC-0029 for generic capability queries/provider candidates
and MUST NOT define a second generic Capability Registry, Service Registry, or
provider resolver. Both reuse RFC-0004 Service Registry, RFC-0005 Composition
Manager (sole runtime Composition Plan/Lock/activation authority), RFC-0008
plugin lifecycle, and RFC-0003 Effect/governance boundaries. Authorization
remains owned by RFC-0023 (with RFC-0024 governance and RFC-0012 execution
isolation consuming its decisions); neither discovery nor Capability Resolution
grants execution permission or creates a second authorization path. Enforced by
RFC dependency declarations, documentation guards, and architecture tests.

## D51 — Enforce RFC metadata schema, lifecycle authority, and stable baseline gate

RFC headers use one canonical two-column metadata table with the fields `RFC`,
`Title`, `Status`, `Implementation`, `Category`, `Version` (semver), `Depends
On`, and `Related RFCs`. `Status` records design lifecycle (`Draft`, `Proposed`,
`Accepted`, `Superseded`); `Implementation` mirrors the roadmap maturity
vocabulary (`Planned`, `Partial`, `Baseline`, `Refactored`). Repository tests
validate metadata schema, filename/title/number consistency, dependency and
related-RFC syntax, README/roadmap synchronization, and the acyclic dependency
graph.

RFC-0003 is the sole normative owner of plugin lifecycle states, transitions,
operation semantics, dependency-ordered activation/deactivation, and failure/
recovery behavior. RFC-0008 is limited to plugin packaging, manifest v2,
Plugin Manager APIs/resolution implementation, and lifecycle entry points
consuming RFC-0003 semantics; it must not restate a competing state model.
Other RFCs and implementation tests reference the RFC-0003 lifecycle.

The stable implementation baseline is frozen as RFC-0002, RFC-0003, RFC-0004,
RFC-0005, and RFC-0008. Implementation proceeds in dependency order: RFC-0007
Run execution substrate, then RFC-0009 Agent Runtime/Context, then RFC-0010
Session/Workspace/Task/Artifact domain layer. All remaining RFCs integrate
through stable plugin, service, and Effect contracts. Any new Kernel mechanism
requires an explicit ADR, at least two independent upper-layer consumers, and a
versioned compatibility/migration plan. Enforced by RFC documentation and
architecture guards.


## D52 — Repair cross-RFC ownership, dependency order, and legacy terminology

A full RFC-0000–RFC-0030 consistency review found overlapping/legacy ownership
surfaces; this ADR records the normative consolidation:

- **Security/authorization:** RFC-0023 is the sole owner of identity,
  Principal, authentication, authorization decisions, `auth-capability`
  issuance/validation/delegation/revocation, Trust, Tenant, security policy
  decisions, and the Security Manager coordination entry point. RFC-0012 owns
  execution backends/isolation and consumes RFC-0023/RFC-0024 decisions;
  RFC-0024 owns governance/risk/approval/policy lifecycle; RFC-0030 owns
  isolation levels/providers/trust boundaries and exposes no authorization or
  capability issuance API.
- **Agent/Run/Task:** RFC-0007 owns bounded Run and Execution Step lifecycle
  plus `:run-manager`; RFC-0009 owns immutable Agent Definitions,
  `:agent-registry`, Context, default Agent Loop, and Handoff; RFC-0010 owns
  Session/Workspace/Task/Artifact including Task state. No mutable Agent
  Instance, Agent State machine, persistent Turn entity, or duplicate Task
  state machine is part of the target model.
- **Recovery and lifecycle:** RFC-0015 owns persistence storage primitives
  only; RFC-0028 owns execution checkpoint/undo/recovery semantics; RFC-0026
  uses a distinct Change Recovery Manager for code/runtime-change recovery.
  RFC-0003 remains the sole plugin lifecycle semantics authority and RFC-0008
  owns packaging/manifest v2/Plugin Manager implementation.
- **Events and providers:** RFC-0004 is the sole Service Registry and Event
  System/Event Bus authority; PostgreSQL remains a replaceable initial default
  persistence provider behind RFC-0015 protocols, never a Kernel dependency.
- **Dependency order:** RFC `Depends On` fields list direct contract RFCs only
  and form an acyclic graph; implementation order freezes RFC-0002–0005 +
  RFC-0008 first, then RFC-0007 Run/Step substrate, RFC-0009 Agent
  Runtime/Context, and RFC-0010 domain layer, with all later RFCs integrating
  through plugin/service/Effect contracts. RFC-0009 no longer depends on
  RFC-0010; RFC-0024/0028/0030 do not depend on Planned RFC-0026/0027; and
  cross-domain recovery/live-programming references point to the sole owner.

Enforced by RFC metadata/dependency tests, documentation ownership guards, and
architecture tests that reject duplicate security/capability APIs, legacy
Agent Instance/Agent State/Turn target terminology, stale RFC-0015 recovery
ownership, RFC-0001 Event Bus ownership, duplicate plugin lifecycle models, and
non-acyclic or coarse dependency declarations.

## D53 — Centralize Kernel governance hooks, Effect draining, and fatal escalation

RFC-0002/0003/0004/0008 require governance enforcement points, coordinated
Effect/plugin lifecycle, and host-orchestrated shutdown without a Kernel Runtime
Manager. Kernel implementation adds one optional governance hook at
`make-kernel :authorize` (default allow-all) invoked through `kernel-authorize`
before plugin load/instantiation/registration/activation/restart/recovery/
replacement, Scope resource and contribution acquisition, Service Registry
lifecycle mutations, Event Bus publish/subscribe, and catalog loading. Existing
component authorizers remain additive and backward compatible. Two independent
upper-layer consumers share this entry point: host composition
(`ailh-boot` catalog load/start paths) and management (`ailh-management`
reload/upgrade paths), with Security Manager/Governance policies injectable as
the hook predicate. Denials fail closed with `kernel-governance-denied`.

Effect handlers and pipelines remain the controlled execution path; Effect
ownership is checked against activated plugin state, in-flight Effects are
tracked by plugin/Scope, and plugin stop plus `kernel-stop` cancel and drain
them under bounded timeouts. Lifecycle operations are serialized per plugin and
per Kernel. Fatal consistency failures are reported as structured
`kernel-failure` records and delivered to the optional host `:on-failure`
callback, which owns Runtime shutdown orchestration.

Compatibility/migration: omitting `:authorize` preserves allow-all behavior,
existing service/event authorizers continue to apply, and no new Runtime
Manager, lease, or worker-registry Kernel primitives are introduced.

## D54 — Complete Kernel SHOULD contracts, edge semantics, and observability

RFC-0002/0003/0004 also specify SHOULD-level Effect contracts, safe edge
semantics for Event/Service operations, and operational introspection. Effects
gain a `:side-effect` classification (default `:external`, optional `:pure`),
handlers gain a validated `:retry-policy`, and `effect-retry-eligible-p` only
allows retry when a handler is retryable and the Effect is pure or the handler
is explicitly idempotent. Sequential/parallel Effect composition helpers route
through `submit-effect` with ordered results and bounded parallel deadlines.
Effect pipeline audit history is bounded (`:audit-limit`, default 1000) with
dropped counts, audit sink failures are retained and emitted as diagnostics,
and audit state is explicitly clearable.

Event listeners accept optional `:timeout` values and enforce them with
`event-handler-timeout`. Event Bus lock scope excludes user handlers, and async
contexts are tracked until wait/cancel completion. `service-registry-unregister`
returns a consumer impact report and offers opt-in `:check-dependents` /
`:force` guarded teardown while preserving default compatibility for existing
lifecycle and rollback paths.

Kernel and supervisor history are bounded (`:history-limit`,
`fiber-supervisor-failure-limit`, defaults 100) and clearable; cleanup failures
are recorded as structured diagnostics; `kernel-snapshot` exposes active
fibers, in-flight Effects, pending async Events, cleanup failures, supervisor
failures, observer errors, and supervisor summaries, and `describe-kernel`
prints these counts.

Compatibility/migration: all new arguments and classifications have backward-
compatible defaults (`:side-effect :external`, `:check-dependents nil`, bounded
history/audit with NIL opt-out), existing Effect/Event/Service contracts remain
valid, and no new dependency or Kernel Runtime primitive is introduced.

## D55 — Adopt Kernel Effect/Fiber execution across upper layers through explicit bridges

K10–K12 extend the Kernel execution model into tools, agents, LLM requests,
orchestration, workflow, and control without adding capability semantics to
`ailh-kernel`. New public Kernel surface is limited to `context-kernel`, which
resolves the owning Kernel from a Context service registry. The mechanism has
multiple consumers (tools, agents, LLM, orchestration, workflow, control), so
it satisfies the D51 new-Kernel-mechanism gate; no other Kernel API is added.

Tool execution becomes the Effect-pipeline pilot. The guarded pipeline runs
unchanged first, then invokes the resolved tool handler through a single
`:tool/execute` Effect handler registered by the executor's Effect pipeline.
The Effect records tool metadata, inherits the execution-context Scope, maps
outcomes to existing tool conditions, and disables automatic Effect retry so
tool policy stays authoritative. Executors constructed without
`:effect-pipeline` preserve their previous direct execution path.

Agent model/tool steps, LLM gateway requests, orchestration scheduler and
coordination callbacks, managed subagents, workflow parallel activities, and
control host runs migrate to managed Kernel Fibers with inherited
Context/Scope/cancellation/telemetry propagation. LLM request contexts gain an
optional `kernel-context` bridge and Fiber wrapper, but explicit/current
telemetry remains higher priority and function-based cancellation tokens keep
their established streaming semantics. Platforms without threading fall back
to direct or sequential execution. Subagent child contexts and scoped
registries explicitly clear the transient Fiber resource owner because they
outlive the spawning Fiber, and control event handlers resolve active runs from
the host table when dynamic bindings cannot cross Fiber threads.

Compatibility/migration: all additions are optional or activated through
existing core plugin activation; existing standalone tool executors, telemetry
precedence, cancellation contracts, and stream event timing are preserved.
Kernel remains capability-free and no new external dependency is introduced.

## D56 — Domain-owned persistence codecs and durable outbox dispatcher

RFC-0015 domain wiring keeps the persistence substrate storage-only while
letting each owning domain register its own event payload codecs and aggregate
snapshot codecs through `ailh-persistence`. Session, agent runtime, workspace,
task, content/artifact, orchestration, workflow, and security domains register
load-time codecs and expose explicit registration functions; `ailh-governance`
will register through the same seam when it lands. Domain modules depend only
on persistence protocols, never on PostgreSQL/SQLite providers or database
drivers. Security codecs normalize embedded security objects to safe plists and
redact sensitive keys before persistence. Unregistered types and malformed
payloads fail closed with `invalid-persistence-codec`.

The durable outbox dispatcher lives in `ailh-persistence` as a protocol-driven
primitive (`make-outbox-dispatcher`, `make-persistence-service-outbox-dispatcher`,
`dispatch-outbox`) with an injected destination handler. It claims due records
by optional destination, loads persisted events, records publication under an
`:outbox-publish` idempotency scope, supports inbox deduplication, retries with
backoff/dead-letter, and records reconciliation-required markers for
`outbox-delivery-uncertain` outcomes instead of blindly republishing. The
dispatcher never turns the in-memory Event Bus into a durable source and keeps
semantic reconciliation/resumption decisions in `ailh-recovery`.

Compatibility/migration: existing memory/file/SQL stores, `pconf-check-*`
contracts, and callback-free persistence usages remain valid; destination
filtering is an optional keyword on `outbox-pending`/`claim-outbox`, and new
codecs are additive registrations with `:replace t`.

## D57 — Compose identity authorization as AILH-SECURITY policy callbacks with durable identity records

RFC-0023 authorization remains owned by `ailh-security`: `ailh-identity`
supplies validated `security-principal`, `security-request`, capability, and
policy-input values through public `ailh-security` protocols, and its
authorization engine is composed as a `security-policy` callback registered on
the existing `security-manager` (`make-identity-security-policy`,
`register-identity-security-policy`). The callback validates principal
registry activity, trusted tenant context and cross-tenant boundaries,
delegation chains/narrowed capability registration, and contextual trust, then
returns `POLICY-DECISION` values through `authorize-security-request`. There is
no second authorization entry point, and `ailh-security` never depends on
`ailh-identity`; identity merely depends on the security public protocol.

Identity records (identity, principal, credential reference, tenant,
delegation, trust evidence/policy/record, federation/mapping) gain explicit
safe plist serialization, owner-registered persistence snapshot codecs, and an
`identity-store` over `ailh-persistence` `state-repository`/`persistence-service`
protocols. `persist-identity-service` / `restore-identity-service` restore
registry state as the authoritative persisted source without emitting domain
events, and plugin activation attaches/resolves the persisted store through the
`:persistence-service` service when present. Credential snapshots retain only
opaque provider references (no secret material); event payloads and diagnostic
`credential-data` continue to redact credential locators. Memory, file, and SQL
provider backends work through the same persistence protocols with no database
driver imports in capability modules.

Compatibility/migration: existing in-memory service creation remains valid
(store is optional), existing identity codecs remain additive with `:replace t`,
and security policies remain opt-in composition rather than a default policy
attached to every manager.


## D58 — Append-only security audit log, authorization trace data, revocation epochs, and handoff re-authorization

Security audit facts are redacted once at audit-record construction and can be
appended to `security-audit-log`, a hash-chained append-only log over
AILH-PERSISTENCE `state-repository` protocols. Entries receive monotonic
zero-padded sequence ids, the previous entry hash, and a digest over the
sequence/previous-hash/redacted-record content; `security-audit-log-verify`
checks sequence continuity and hash links. The log exposes no update, delete,
or clear API, and every read returns a detached copy. `ailh-security` remains
storage-provider-neutral and never imports a database driver.
`security-audit-record-trace-data` and
`security-decision-result-trace-data` expose normalized RFC-0023 trace fields
without secret material.

`ailh-identity` advances a per-service revocation epoch on revocation,
suspension, credential rotation/revocation, delegation creation/revocation,
trust revocation, and tenant revocation. Authorization cache keys include that
epoch together with principal/tenant/policy/delegation/capability identity, so
a cached decision cannot bypass revocation; requests also carry
`identity-trace-id` and revocation-epoch metadata. Identity/principal/tenant
kill switches cascade to directly held security capabilities as well as
delegations and narrowed capabilities.

`ailh-agent-runtime` composes handoff authorization through the existing
`ailh-security` pipeline (`authorize-security-request`, action
`:agent-handoff`) when a security pipeline is explicitly supplied or resolvable
from context; existing standalone handoff behavior without a security
configuration remains compatible. `handoff-validate`, `handoff-accept`, and
`handoff-start` re-authorize so revocation between stages fails closed;
cross-tenant handoff requires explicit tenant boundary authorization. The
resulting authorization trace is attached to handoff event payloads and the
handoff APIs return the trace as a second value without changing existing
single-value callers. `ailh-security` still never depends on `ailh-identity`,
and no second authorization path is added.


## D59 — Scope RFC-0023 Refactored to the 0.6.0 identity/trust exit gate

RFC-0023 is Refactored for the 0.6.0 release train's identity/trust scope while
keeping governance, policy lifecycle/oversight, and Phase 6 workbench visualization/policy simulation under RFC-0024 and later milestones. The exit gate requires the identity/trust acceptance criteria to be executable rather than prose-only:

- `t/identity/identity-acceptance-tests.lisp` maps identity/principal, agent definition/run identity, workload identity, trusted tenant context/ownership/repository filtering, structured Allow/Deny/Approval/Indeterminate and RBAC/ABAC/ReBAC policy composition, capability subject/audience/scope/expiry/revocation, delegation narrowing/depth/ancestor revocation, trust evidence/policy versioning and trust-not-permission behavior, federation/system-principal rejection, identity/tenant/capability/delegation kill switches, credential references/rotation, append-only audit/trace evidence, restart recovery, and plugin config/service/event contracts to assertions.
- `:core/identity` declares a kernel config schema (`:service-name`, `:restore-p`) and activation consumes the validated values; identity records persist `:tenant-id` metadata and `identity-store` supports tenant-scoped saves/loads/lists/deletes without importing database drivers.
- `ailh-security` supports `:indeterminate` as a fail-closed authorization decision (distinct predicate, denied/allowed fail-closed behavior, and combine ordering) and explicit capability `:audience` constraints validated against request context.
- Service contract entries list identity domain events, target release notes, RFC index metadata, roadmap/milestone state, architecture, developer/configuration/persistence/contract inventories, and the RFC-0023 scope note are synchronized with the Refactored status.

Compatibility/migration: existing identity/security constructors and records
remain valid (new keywords/fields are optional); RFC-0024 governance continues
to attach through `security-governance-hook`, `security-approval-hook`, and
audit sinks without becoming an identity dependency or creating a second
authorization path.

## D60 — Converge Execution Service, backend registry, and isolation-session boundaries (M45A)

`ailh-execution-core` now separates the `execution-backend-registry` from the
Execution Service and exposes target request/result/session/state-machine
contracts while preserving legacy execution APIs. `:core/execution-service`
publishes both protected `:execution-service` and
`:execution-backend-registry` contracts and installs the `:execution/submit`
Effect handler; direct service submission and `execution-submit-request` share
one lifecycle covering authorization, profile resolution, fail-closed backend
selection, execution/isolation events, isolation-session prepare/enforce/
verify/release, quotas, explicit request idempotency, cancellation, deadlines,
and cleanup. A local isolation provider bound to declared backend capabilities
bridges M45A until `ailh-isolation` providers land in M45B; missing or
unverified enforcement fails closed with `execution-isolation-unverified`, and
meaningful isolation requirements (`L2+` or explicit requests) never silently
downgrade while legacy `L0`/`L1` default profiles remain compatible.

`ailh-execution-adapters` consumes execution-context/process generics and
isolation sessions, registers its backend host through the service registry,
and no longer depends on `ailh-tools` or calls tool authorization helpers.
Tool-facing security denials from the execution service are translated back to
`security-policy-denied` at the `ailh-tools` boundary so tool contracts remain
stable without adapter-level authorization. Compatibility/migration: existing
backend/provider plugins continue to use the legacy generics through target
aliases, request/result legacy accessors project the same data as target
fields, tool process timeout/cancellation results map back to tool conditions,
and new service/event/contract entries are additive.

## D61 — Converge in-process orchestration over Run Manager, Task service, and security boundaries (M44A)

`ailh-orchestration` remains the scheduling/coordination policy layer and does
not create a second Task state machine or Run lifecycle authority. Task
creation/decomposition/assignment/resource requirements operate over RFC-0010
Task records with optional `:task-service` mirroring, and execution dispatches
RFC-0007 Agent Runs through `:run-manager` (`create-orchestration-run`,
`execute-orchestration-run`, `make-run-manager-agent-executor`) with explicit
handoff/assignment context. `ailh-task` stays the Task state authority and
`ailh-workflow` owns durable workflow execution; `ailh-orchestration` never
depends on `ailh-workflow`.

Coordination strategy plans are validated (schema, dependency cycles,
assignments, member capability/availability, budget, security policy) before
commit/execution, and coordination runs persist planned/dispatched/finalized/
suspended/resumed/cancelled lifecycle events with restore semantics. Message
routing keeps at-least-once delivery, explicit acknowledgement/retry/dead
letter, deduplication, expiration, and per-ordering-scope sequence numbers with
durable `:agent-message` events. Scheduler policies (`:fifo`, `:priority`,
`:deadline`, `:capability`, `:resource`) filter capability/resource/deadline
eligibility and enforce per-agent concurrency; supervisors support the RFC-0011
restart policies with backoff, stuck-child detection, health reports, and
child restart accounting. Hierarchical budgets cover token/model/tool/agent-run/
child-task/depth/time/memory/network/concurrency dimensions with coordination
budget accessors. Capability delegation is the intersection of parent, policy,
and target capabilities; selection and handoff checks enforce tenant isolation
and fail closed on mismatched tenants or unavailable agents.

Durable orchestration messages, task plans, agent groups, coordination runs,
tasks, and supervisor state are serialized through RFC-0015 persistence codecs/
snapshots; failed/cancelled coordination recovery preserves interrupted/
recoverable or cancelled status rather than replaying uncertain side effects.
The M44A baseline is in-process; remote agent workers and distributed message
transport remain future evolution. Verified by `:ailh-rfc0011`,
`:ailh-orchestration`, `:ailh-m35`, `:ailh-orchestration-conformance`,
`:ailh-orchestration-plugins`, and `:ailh-architecture` export/facade budgets.

## D62 — Implement RFC-0013 memory and knowledge as an opt-in L2 capability

**Decision:** Implement memory and knowledge in a new `ailh-memory` capability
system at `src/memory/` owning memory records (working, episodic, semantic,
procedural, relational, artifact), scopes, ACLs, provenance, lifecycle
validation/versioning/dedupe/expiry, policy-gated write/read/delete operations,
keyword/exact/episodic/semantic/hybrid-RRF/graph retrieval, token-bounded
context projection with explicit untrusted and instruction-authority markers,
knowledge graph entities/relations/bounded traversal, summaries/fact
extraction/conflict detection/consolidation, declarative memory DSL macros,
configuration schema `:memory`, event/definition descriptors, and persistence
codecs. `:core/memory` is registered as a built-in core plugin in the opt-in
`:core-memory` bundle providing `:memory-service` v1.0; base runtime bundles
remain unchanged.

**Rationale:** Memory is a first-class structured knowledge capability, not a
session-history cache or thin provider wrapper. Keeping it at L2 with explicit
dependencies on kernel/platform/foundation/content/persistence/security
protocols prevents circular dependencies and concrete provider imports while
allowing replaceable vector stores, embedding providers, knowledge graph
stores, and storage adapters. Requiring provenance for long-term records,
rejecting sensitive secret persistence unless redacted, validating references
through `ailh-content`, and checking scope/tenant/ACL/capability and optional
`ailh-security` decisions before reads/writes/deletes preserves default-deny
and tenant isolation. Context projection always marks memory as untrusted data
with `instruction-authority-p nil`, so retrieved memory can never override
system/developer instructions or policy. Durable snapshot storage layers over
the existing RFC-0015 state-repository protocol rather than adding a parallel
persistence stack; concrete PostgreSQL/pgvector or external embedding/graph
providers remain future adapters. The opt-in plugin/bundle prevents memory from
altering default runtime composition or bundle behavior.

**Verification:** `t/memory/rfc0013-tests.lisp` (`:ailh-memory`) covers
model/serialization, write pipeline/versioning/dedupe/forget, provenance and
sensitivity redaction, tenant/scope/ACL/capability/security-policy denial,
retrieval modes/temporal/token-bounded projection/untrusted markers, vector
semantic/hybrid/index-failure preservation, bounded graph traversal/auth,
facts/conflicts/summaries/consolidation/expiry, DSL, event codecs, and durable
repository roundtrip; `t/memory/memory-core-plugin-tests.lisp` covers
`:core/memory` catalog/config/service/health; architecture, service-contract,
all-plugin boundary/compliance, and baseline documentation synchronization
suites pass with RFC-0013 marked Refactored.

## D63 — Implement RFC-0021 workflow, planning, and durable execution in `ailh-workflow`

**Decision:** Implement the RFC-0021 Phase 2 workflow contracts inside the
existing `ailh-workflow` L2 capability system. `:core/workflow` provides both
`:workflow-registry` and `:workflow-service` v1.0, publishes workflow event
contracts/projections, installs a guarded `:workflow/activity-dispatch` Kernel
Effect handler when a pipeline is available, and optionally resolves
`:task-service`, `:security-manager`, `:security-pipeline`, and
`:skill-registry` rather than constructing concrete providers. Model the
workflow definition/step definition -> immutable `workflow-version`, workflow
instance/step-instance transition tables, deterministic planning protocol
(goal interpretation, constraints, candidate plans, validation, risk,
optimization, approval, compilation, immutable revisions), durable activity
records/idempotency/indeterminate reconciliation, approval binding/expiry,
persistent timers/signals, step leases/checkpoints/recovery classification,
bounded retry policies/workflow budgets, Task adaptation, declarative DSL
macros, and safe declarative output parsers.

**Rationale:** Workflow state, planning, and durable execution are a distinct
capability from RFC-0011 scheduling/coordination and RFC-0010 Task state.
Keeping them in `ailh-workflow` preserves one-way dependency flow (no
dependency on `ailh-orchestration`), keeps `ailh-task` as the Task state
authority, and routes side effects through the Kernel Effect pipeline so
policy/authorization/audit cannot be bypassed. Idempotency keys and explicit
indeterminate records preserve at-least-once activity dispatch without
claiming impossible exactly-once external guarantees; approvals bind immutable
action hashes/parameters/resource/principal/version; checkpoint recovery
revalidates security before restore/resume. Declarative output parsers use
safe readers with `*read-eval* nil`, trailing-data rejection, and bounds
rather than evaluating model output; DSL macros expand at compile/load time to
public constructors/plists without hidden global state. The `:workflow-service`
contract and `:workflow/activity-dispatch` Effect are additive to the core
`:core/workflow` plugin and remain compatible with the existing
`:workflow-registry` API and legacy workflow execution.

**Verification:** `t/workflow/rfc0021-tests.lisp` (`:ailh-workflow`) covers DSL
definitions/plans/activities/approval/compensation policies, version
compilation/hashes, state transitions/conflicts, safe output parsers,
retry/backoff/budgets, planning/validation/risk/optimizer/compiler/plan
revisions, workflow service lifecycle/events/idempotency, Effect denial and
Task adaptation, approval binding/expiry/human tasks, timers/signals/lease
fencing, checkpoints, and recovery classification; `:ailh-m35`,
`:ailh-orchestration-conformance`, `:ailh-orchestration-plugins`,
`:ailh-architecture`, and `:ailh-all-plugin-compliance` validate legacy
compatibility, export budgets, service contracts, and plugin boundaries.
Multi-worker scheduling, workbench exploration, and simulation/fault-injection
remain with RFC-0018/0019/0020.

## D64 — Implement RFC-0022 skills, tool discovery, and marketplace in existing domain modules

**Decision:** Implement the RFC-0022 Phase 2 contracts inside `ailh-tools` and
`ailh-skills` instead of adding new systems. `ailh-tools` owns versioned
`tool-definition` metadata, the `:tool-provider-registry` domain registry
(provided by `:core/tool-registry`), provider/binding models, discovery
requests/results, capability-aware selection/failover, the declarative
`define-tool`/`define-tool-provider` DSL, and RFC condition names while
retaining `tool-registry`/`tool-executor` and the guarded `:tool/execute`
pipeline unchanged. `ailh-skills` owns versioned immutable skill definitions
and lifecycle transitions, generic registry/catalog/discovery/selection/
bounded marked context APIs, agent-facing capability bundles/graphs/immutable
dependency locks, local/private marketplace publisher trust, HMAC-SHA256
manifest/content-bound signatures with injected external verifiers, integrity
and revocation checks, quality metadata, guarded package
install/update/uninstall with fail-closed authorization/approval hooks,
declarative DSLs, persistence snapshot/event codecs, and event contracts.

**Rationale:** RFC-0022 is the Agent-facing domain model over existing
registries and must not create a second service registry, generic capability
catalog (RFC-0029), runtime composition manager (RFC-0005), plugin lifecycle
(RFC-0008), or authorization path (RFC-0023). Adding the provider registry to
the existing `:core/tool-registry` plugin keeps service ownership and scoped
registry lifecycle coherent. Embedded package declarations are parsed with
`*read-eval* nil`, bounded sizes, trailing-data rejection, and path/symlink
escape checks; executable packages never execute on install and require
explicit approval plus RFC-0012 isolation for execution. Signing uses a
dependency-free SHA-256/HMAC-SHA256 implementation bound to both manifest and
content hashes, with a fail-closed injected verifier seam for external
Ed25519/signature providers and publisher key rotation/revocation metadata.
`ailh-skills` depends on `ailh-content` artifact creation, `ailh-persistence`
codecs/snapshots, `ailh-security` policy/approval hook types, `ailh-platform`
time, and `ailh-event-catalog` contracts through public APIs only; package
installations retain historical records while uninstall checks active
dependents and references.

**Verification:** `t/tools/rfc0022-tests.lisp` (`:ailh-tools`) and
`t/orchestration/rfc0022-tests.lisp` (`:ailh-orchestration`) cover tool/skill
models, DSL normalization, versioned registries and lifecycle, provider health
and failover, discovery/selection/no-compatible-capability status, bounded
marked untrusted skill contexts, capability graph/cycle/conflict/permission
expansion/lock determinism, package manifests/path traversal/integrity,
signature/marketplace trust/revocation/quality metadata, unauthorized and
unapproved executable package denial, package artifact/event hooks, update and
dependency-conflict uninstall behavior, persistence roundtrips, and data
normalization; `:ailh-architecture`, `:ailh-all-plugin-compliance`,
`:ailh-boot`, `:ailh-tools-integration-plugins`, `:ailh-core-plugins`, and
`:ailh-orchestration` suites plus contract-matrix generation validate service
contracts, export budgets, package dependencies, and documentation sync.
Generic runtime capability catalog/query/resolution remains RFC-0029, runtime
composition/activation remains RFC-0005/0008, and external marketplace network
transport/Ed25519 key distribution remain deployment/integration extensions.

## D65 — Use Qlot for dependencies and Clingon for CLI parsing

Project dependencies are declared in `qlfile`, pinned in `qlfile.lock`, and
installed under `.qlot/` with `qlot install`; scripts that load project systems
run through `qlot exec sbcl`. The L4 `ailh-cli` system depends on the external
`clingon` library for command-line parsing and builds an explicit command tree
with shared option specifications used by parsing, normalization, and
validation. Existing CLI options, exit codes, JSON error envelopes, and
handler/service boundaries are preserved, and top-level/subcommand help is
generated by Clingon from the command tree instead of a hand-maintained usage
string.

**Rationale:** Qlot provides reproducible project-local dependency versions
without requiring global Quicklisp configuration, and Clingon replaces the
hand-written option loop with declarative commands, options, and restarts while
keeping `ailh-cli` limited to public services/protocols plus one reviewed
external parser dependency. A project-local `uiop` system declaration prevents
external dependency resolution from overriding the UIOP bundled with ASDF.

**Verification:** `t/cli/cli-tests.lisp` covers Clingon option parsing,
repeatable option merging across command levels, and near-miss subcommand
handling; `t/architecture/architecture-tests.lisp` and
`t/architecture/system-boundary-tests.lisp` allow only the reviewed external
`clingon` dependency for `ailh-cli`.
