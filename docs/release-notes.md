# Release Notes

## 0.7.0

### Highlights

- **Lisp-native DSL and definition versioning (RFC-0014, M41):** new L3
  `ailh-dsl` module provides `define-agent`, `define-tool`, `define-workflow`,
  `define-policy`, `define-plugin`, `define-memory-*`,
  `define-execution-profile`, `define-model`, `define-team`,
  `define-runtime-profile`, and `define-definition` macros that expand to
  public CLOS/registry APIs without evaluating user code. It adds compile-time
  validation and expansion introspection (`macroexpand-definition`,
  `show-definition-expansion`, `inspect-definition`, `describe-definition`,
  `show-definition-source`), a unified versioned registry facade over
  `ailh-definition-registry`, namespace-isolated lookups, dependency
  constraint/missing/cycle/graph resolution, atomic activation/switching/
  rollback/audit with structured restarts, immutable definition snapshots via
  `ailh-persistence`, owning-domain adapters, Security Manager policy callbacks
  without authorization bypass, and RFC-0012/RFC-0023 boundary guards.
- **Execution backend and isolation boundaries (RFC-0012, M45A):** converged
  `ailh-execution-core` and `ailh-execution-adapters` with a separate
  execution-backend registry, target request/result/session/state-machine
  models, profiles/quotas/idempotency, isolation-session provider contract,
  `:execution/submit` Effect handler, fail-closed backend selection and
  cleanup, and adapter isolation boundaries without adapter authorization or
  `ailh-tools` imports.
- **Multi-agent orchestration (RFC-0011, M44A):** expanded
  `ailh-orchestration` over `:run-manager`, `:task-service`, security/tenant
  checks, and persistence with message routing/delivery/ordering/retry/dead
  letters, task plans/assignments/resource requirements, coordination
  plans/runs, scheduler deadline/capability/resource policies, supervisor
  restarts/backoff/stuck detection/health, hierarchical budgets, capability
  delegation, tenant-isolated selection, durable codecs/projections, and
  declarative group DSL.
- **Memory and knowledge (RFC-0013, M40):** `ailh-memory` delivers memory
  records, scopes/ACLs/provenance/lifecycle/versioning/dedupe/retention,
  guarded writes and policy-gated reads through `ailh-security`,
  keyword/exact/episodic/semantic/hybrid-RRF/graph retrieval, token-bounded
  untrusted context projection, knowledge graph traversal, summaries/fact
  extraction/conflict handling/consolidation, durable repository/vector
  protocols, event/definition/persistence registration, DSL macros, and
  optional `:core/memory` plugin bundle.
- **Workflow planning and durable execution (RFC-0021, M48A):**
  `ailh-workflow` provides definitions/versions/state machines, deterministic
  planning/validation/risk/compile/revisions, durable activity dispatch and
  checkpoints/recovery, approvals/timers/signals, retries/budgets/
  compensation, Task adaptation, declarative DSL, and safe output parsers.
- **Skills, tool discovery, and marketplace (RFC-0022, M48):** versioned
  skill/tool/provider models, registries and lifecycle, metadata/context/
  hybrid discovery, capability bundles/graphs/locks, declarative DSLs,
  local/private marketplace trust/signing/integrity/revocation, guarded
  package install/update/uninstall, and `:tool-provider-registry` contract.
- **Release convergence:** `VERSION`, release notes, changelog, README,
  architecture, service/event/contract inventories, package dependencies,
  developer/acceptance/performance documentation, and roadmap are synchronized
  to `0.7.0`; `./scripts/check.sh` passes with zero compiler warnings.

This release follows the pre-1.0 direct-breaking-change policy: superseded
APIs, services, and compatibility shims were removed rather than retained.
Remaining refactor scope is tracked in the [Roadmap](roadmap.md).

See the [User guide](user-guide.md), [Architecture](architecture.md),
[CHANGELOG](../CHANGELOG.md), and [Error codes](error-codes.md).

## 0.6.0

### Highlights

- **Persistence substrate convergence (RFC-0015):** `ailh-persistence`
  implements the RFC-0015 repository, append-only event log with schema
  versioning/upcasting, transactional outbox/inbox, idempotency,
  optimistic concurrency, checkpoint payload/metadata storage, definition
  snapshots, runtime epoch/lease fencing, recovery-candidate queries,
  reconciliation markers, and schema migration primitives. Semantic recovery
  decisions, checkpoint restore, and reconciliation decisions moved to the
  separate L2 `ailh-recovery` module (RFC-0028).
- **Replaceable persistence providers:** shared transactional SQL substrate in
  `ailh-persistence-sql`, the initial relational PostgreSQL provider plugin
  (`:provider/persistence-postgres`) over native libpq, and optional SQLite
  adapter (`:provider/persistence-sqlite`) over native libsqlite3 implement the
  same persistence protocols and pass `pconf-check-*` conformance, migration,
  transaction, concurrency, and recovery tests. Memory/file providers remain
  available; capability modules never import database drivers.
- **Domain persistence wiring and durable outbox:** owning domains register
  event/snapshot codecs through `ailh-persistence` (session, agent runtime,
  workspace, task, artifact/content, security, orchestration, workflow, and
  identity), and the outbox dispatcher provides destination filtering,
  idempotent publish recovery, inbox deduplication, retry/backoff, dead-letter
  handling, and reconciliation-required markers.
- **Identity, authorization, and trust (RFC-0023, 0.6.0 scope):** new L2
  `ailh-identity` module and protected `:core/identity` services provide
  identity/principal registries, agent/run/workload identity, credential
  reference-only authentication providers, trusted tenant contexts and
  isolation boundaries, delegation chains with capability narrowing/max depth
  and ancestor revocation, trust evidence/policies/evaluation, and federation
  identity-mapping adapters.
- **Security integration and fail-closed controls:** authorization remains owned
  by `ailh-security`; identity composes as a `security-policy` callback and
  supplies validated principals/requests/capabilities/policy inputs without a
  second authorization path (`ailh-security` never depends on `ailh-identity`).
  Added deterministic Allow/Deny/Approval/Indeterminate decisions and capability
  audience constraints, tenant ownership/repository filtering, revocation
  epoch/cache-key and kill-switch cascades, agent handoff re-authorization,
  redacted authorization trace data, and an append-only hash-chained security
  audit log.
- **Release convergence (breaking cleanup):** RFC-0015 and the RFC-0023
  identity/trust scope are Refactored; superseded RFC-0028 semantic recovery
  APIs are owned only by `ailh-recovery`, and the legacy runtime-lease
  `:lease-seconds` storage option is removed in favor of the RFC-0015 canonical
  `:ttl` option. `VERSION`, release notes, changelog, README, architecture,
  service/event/contract inventories, configuration, performance, and
  acceptance documentation are synchronized to `0.6.0`; `./scripts/check.sh`
  passes with zero compiler warnings.

This release follows the pre-1.0 direct-breaking-change policy: superseded
APIs, services, and compatibility options were removed rather than retained as
shims. RFC-0023 governance/policy lifecycle/oversight and Phase 6 workbench
items remain tracked by RFC-0024 and later milestones.

See the [User guide](user-guide.md), [Architecture](architecture.md),
[CHANGELOG](../CHANGELOG.md), [Persistence backends](persistence-backends.md),
and [Error codes](error-codes.md).

## 0.5.0

### Highlights

- **Agent surface convergence (RFC-0007/0009, breaking):** `ailh-agent` and
  `ailh-agent-lifecycle` are merged into `ailh-agent-runtime`; legacy agent
  instance/run/scheduler/middleware modules and `:agent-manager` service
  contracts are removed. Runtime consumers use `:run-manager`,
  `:agent-registry`, `:agent-loop`, and the RFC-0007/0009 public APIs.
- **Model gateway contract alignment (RFC-0006):** provider-neutral message,
  request/response/usage, stream, error, and capability contracts; request
  context, deterministic middleware, routing/aliases, circuit
  breaker/health, bounded retry/fallback, access policy, idempotency and
  uncertain execution, redaction, and token/cost accounting.
- **Model Effect boundary:** `:core/model-gateway` registers `:model/complete`
  and `:model/stream-open` Effect handlers; Agent Runtime and MCP sampling route
  model calls through the Kernel Effect pipeline with policy, authorization,
  cancellation, deadline, budget, and audit enforcement.
- **Model events, usage, and persistence:** ordered `:model/request-*` and
  `:model/stream-*` lifecycle events, observability cost-record conversion and
  usage/cost aggregation, model event persistence codecs, replay helpers, and
  `:core/run-manager` event-store/outbox integration.
- **Provider adapters and offline contracts:** DeepSeek, OpenAI-compatible,
  Anthropic Messages, and Gemini generateContent provider plugins register only
  through `:provider-registry` and plugin lifecycle; plugin configuration uses
  credential references only. Recorded HTTP/SSE fixtures under
  `t/fixtures/providers/` and the `:ailh-llm-provider-contract` suite cover
  streams, error mapping/retry-after/redaction, usage statistics,
  cancellation/timeouts, idempotent retry/duplicate handling, and plugin
  install/replace/uninstall.
- **Exit convergence:** RFC-0006 and RFC-0007 are Refactored; legacy agent
  modules/services are absent; model calls flow through Effects; contract
  matrix and documentation are synchronized and `./scripts/check.sh` passes.

This release follows the pre-1.0 direct-breaking-change policy: superseded
modules, services, and APIs were removed rather than retained as compatibility
shims. Post-0.5.0 hardening follow-ups (multimodal conversion/media limits,
model-spec/tri-state flags, and provider buffering/per-call context extensions)
are tracked in the [RFC-0006 gap matrix](rfc-0006-gap-matrix.md) and
[Roadmap](roadmap.md).

See the [User guide](user-guide.md), [Architecture](architecture.md),
[CHANGELOG](../CHANGELOG.md), and [Error codes](error-codes.md).

## 0.4.0

### Highlights

- All-Plugin runtime with a capability-free bootstrap host, built-in core
  plugins and bundles, protected service contracts, and replaceable providers.
- Unified native block streaming, model capability catalogs, routing/fallback,
  diagnostics, and observability.
- Event-sourced sessions and conversations with projections, replay, fork,
  export, recovery, and durable interaction providers.
- Expanded CLI/TUI, control protocol, ACP/SDK adapters, Emacs interface, and
  deterministic offline acceptance and quality gates.

See the [User guide](user-guide.md), [Architecture](architecture.md),
[CHANGELOG](../CHANGELOG.md), and [Error codes](error-codes.md).
