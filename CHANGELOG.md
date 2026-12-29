# Changelog

All notable changes to AILisp Harness are documented in this file. The project
uses Semantic Versioning and is licensed under AGPL-3.0-only. Detailed release
notes live in [docs/release-notes.md](docs/release-notes.md).

## [Unreleased]

### Changed

- Switched dependency management to Qlot (`qlfile`/`qlfile.lock`) and migrated
  `src/cli` command-line parsing, dispatch, and generated help output to
  Clingon while preserving existing CLI options, exit codes, and handler
  behavior.
- Pretty-printed CLI S-expression output for human-readable command results.

## [0.7.0]

### Highlights

- **RFC-0014 Lisp-native DSL and definition versioning (M41):** added the L3
  `ailh-dsl` module with declarative definition macros for agents, tools,
  workflows, policies, plugins, memory, execution profiles, models, teams, and
  runtime profiles; compile-time validation and expansion introspection; a
  unified versioned registry facade over `ailh-definition-registry`; dependency
  constraint/cycle/graph resolution; atomic activation/switch/rollback with
  audit trail and structured restarts; immutable definition snapshots via
  `ailh-persistence`; owning-domain adapters, Security Manager policy
  integration, and REPL introspection.
- **RFC-0012 execution and isolation boundaries (M45A):** Execution Service
  and separate backend registry, target request/result/session/state-machine
  contracts, profiles/quotas/idempotency, isolation-session provider protocol,
  `:execution/submit` Effect handling, and adapter migration without adapter
  authorization or `ailh-tools` dependency.
- **RFC-0011 multi-agent orchestration (M44A):** message routing/delivery,
  task plans/assignments, coordination plans/runs over Run Manager, scheduler
  policies, supervisor health/restarts, hierarchical budgets, capability
  delegation, tenant-isolated selection, durable codecs/projections, and
  declarative group DSL.
- **RFC-0013 memory and knowledge (M40):** `ailh-memory` models/scopes/ACLs/
  provenance/lifecycle, guarded writes and policy-gated reads, hybrid
  retrieval, token-bounded untrusted context projection, knowledge graph,
  consolidation, durable protocol stores, DSL macros, and optional
  `:core/memory` plugin.
- **RFC-0021 workflow planning and durable execution (M48A):** unified
  definitions/versions/state machines, deterministic planning/validation/risk/
  compile/revisions, durable activities/checkpoints/recovery,
  approvals/timers/signals, retries/budgets/compensation, Task adaptation,
  declarative DSL, and safe output parsers.
- **RFC-0022 skills, tool discovery, and marketplace (M48):** versioned
  skill/tool/provider registries and lifecycle, capability bundles/graphs/locks,
  declarative DSLs, local/private marketplace signing/trust/revocation,
  guarded package lifecycle, and `:tool-provider-registry` service contract.
- **Release convergence:** synchronized `VERSION` 0.7.0, release notes,
  changelog, README, architecture, service/event/contract inventories,
  package dependencies, roadmap, and documentation; full quality gate passes
  with zero compiler warnings.

## [0.6.0]

### Highlights

- **RFC-0015 persistence substrate:** converged repository/event-log/outbox/
  inbox/idempotency/optimistic-concurrency/checkpoint/definition-snapshot/
  lease-fencing/recovery-candidate/reconciliation/migration protocols and moved
  semantic recovery into the separate `ailh-recovery` module (RFC-0028).
- **Replaceable providers:** shared `ailh-persistence-sql` substrate plus
  PostgreSQL (`:provider/persistence-postgres`) and optional SQLite
  (`:provider/persistence-sqlite`) provider plugins; memory/file providers and
  `pconf-check-*` conformance checkers pass; capability modules import no
  database drivers.
- **Domain wiring and durable delivery:** owning-domain event/snapshot codecs
  (session, agent runtime, workspace, task, artifact/content, security,
  orchestration, workflow, identity) and durable outbox dispatch with inbox
  deduplication, retries, dead-letter handling, and reconciliation markers.
- **RFC-0023 identity/authorization/trust (0.6.0 scope):** added L2
  `ailh-identity` (`:core/identity` protected services), credential-reference
  authentication providers, trusted tenant boundaries, delegation chains and
  narrowing, trust evidence/policy/evaluation, federation adapters, security
  policy-callback composition without a second authorization path, fail-closed
  tenant/isolation/revocation/kill-switch/handoff checks, trace data, and an
  append-only hash-chained security audit log.
- **Breaking cleanup and release convergence:** removed superseded semantic
  recovery APIs from `ailh-persistence` and the legacy runtime-lease
  `:lease-seconds` option (`:ttl` is canonical); synchronized `VERSION` 0.6.0,
  release notes, README, architecture, contract/service/event inventories, and
  documentation; full quality gate passes with zero compiler warnings.

## [0.5.0]

### Highlights

- **Runtime convergence:** merged `ailh-agent`/`ailh-agent-lifecycle` into
  `ailh-agent-runtime`, removed legacy agent modules and `:agent-manager`
  contracts, and aligned consumers to `:run-manager`, `:agent-registry`,
  `:agent-loop`, and RFC-0007/0009 APIs.
- **RFC-0006 model gateway:** provider-neutral message/request/response/stream/
  error/capability contracts, request context, middleware, routing, circuit
  breaker, bounded retry/fallback, access policy, idempotency/uncertain
  execution, redaction, token/cost accounting, and Model Effect handlers.
- **Model events and persistence:** ordered `:model/request-*`/`:model/stream-*`
  events, observability usage/cost aggregation, persistence codecs, event-store
  replay, and outbox integration.
- **Provider adapters and contracts:** DeepSeek, OpenAI-compatible, Anthropic,
  and Gemini provider plugins with credential-reference configuration and
  offline recorded HTTP/SSE fixtures and contract tests.
- **Exit convergence:** RFC-0006 and RFC-0007 are Refactored; contract matrix,
  service/event catalogs, architecture/security/observability/configuration
  docs, and deterministic quality gates are synchronized.

## [0.4.0]

### Highlights

- All-Plugin runtime: capability-free bootstrap host, built-in core plugin
  catalog and bundles, layered profile rows, protected versioned service
  contracts, and transactional plugin lifecycle.
- Provider-independent model gateway with native block streaming, DeepSeek and
  OpenAI-compatible providers, capability catalogs, and routing/fallback.
- Event-sourced sessions and conversations with projections, recovery, fork,
  export, and replay; guarded tool execution with permissions, approvals,
  sandbox policy, and audit.
- Skills, tasks, workflows, subagents, orchestration, MCP/LSP integrations,
  multimodal attachments, execution adapters, and observability/OTLP export.
- CLI/TUI, control protocol, ACP/SDK adapters, Emacs interface, and
  deterministic offline quality gates.

## [0.3.1] — Internal prototype baseline

Initial Common Lisp/SBCL harness with plugin kernel, provider-neutral model
gateway, guarded tool execution, durable sessions, orchestration,
observability, and CLI/Emacs/control interfaces.
