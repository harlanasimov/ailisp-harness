# RFC-0001–RFC-0006 Core Implementation Status

English | [中文概览](rfc-0001-0006-core-status.zh.md)

This document audits the current implementation against the core capabilities
of RFC-0001 through RFC-0006. It describes the code that exists today, not only
the long-term design targets in the RFCs.

## Product positioning (current early version)

The current product is an **early-version personal Agent platform focused on
session-level chat**:

- **Session is the sole business persistence core.** Messages, turns, tool
  calls, trace entries, token usage, compaction events, history projections,
  recovery, fork/export/replay, and fixtures are event-sourced in
  `ailh-session`.
- **Context is an independent runtime capability.** Context assembly,
  workspace instructions, prompt sections, context governance, token budgets,
  compaction, artifacts, and context controller seams live in
  `ailh-context` and the agent runtime; they consume session history but
  are not a second persistence business model.
- **Current focus:** sessions, messages, recovery, and history management.
- **Explicitly deferred to later RFCs (for example RFC-0007 / M36):**
  cross-session memory, long-term project management, and personal knowledge
  bases. The optional M33 persistence infrastructure (repositories,
  checkpoints, outbox/inbox, idempotency, leases, recovery) is runtime support,
  not a replacement business core.

## Status legend

| Status | Meaning |
| --- | --- |
| **Implemented** | The core capability is implemented and exercised by automated tests. |
| **Partial** | The core path exists, but one or more RFC clauses or integrations are missing or simplified. |
| **Deferred** | Explicitly outside the current early-version scope or planned for a later milestone/RFC. |

## Session, message, recovery, and history core

These are the current primary business capabilities and are **implemented**:

| Capability | Current implementation |
| --- | --- |
| Session model and lifecycle | Session records, summaries/titles/descriptions, lineage/fork metadata, create/list/update/delete/pick, control/CLI session commands (`src/session/`, `src/services/`, `src/cli/`). |
| Durable session storage | In-memory and portable S-expression file stores with generations, journal, checksums, atomic writes, and torn-tail recovery (`src/session/file-backend.lisp`, `src/session/persistence.lisp`). |
| Event-sourced messages and history | Durable session events and projections for messages, turns, tool calls/results, trace/state, token usage, compaction, planning, jobs, workflow versions, handoffs, supervisors, agent groups, blackboards, and coordination runs (`src/session/projections.lisp`, `src/session/model.lisp`, `src/orchestration/projection.lisp`). |
| Recovery | Session replay, synthetic completion of interrupted tool/turn records, checkpoint/restore, M33 persistence checkpoints and recovery manager, lease support (`src/session/replay.lisp`, `src/persistence/`, `tests/session-m9-tests.lisp`, `tests/m33-tests.lisp`). |
| History management | Query/search, history summaries, fork at a cut point, JSON/Markdown export, isolated replay, fixture record/replay, CLI/control access (`src/session/query.lisp`, `src/session/export.lisp`, `src/session/fixture.lisp`, `tests/m22-tests.lisp`). |
| Context boundary | Independent context runtime capability with agent context controller/governor seams; context snapshots are projected from session events, while Context itself is not the persistence layer (`src/context/`, `src/agent/`, `src/agent-lifecycle/`). |
| Recovery safety boundary | Replay is explicitly non-executing; uncertain external side effects are reconciled/recorded rather than blindly re-executed (`docs/persistence-backends.md`, `src/persistence/`, `tests/m33-tests.lisp`). |

Known session-centric limitations are listed in the
[user guide](user-guide.md) (section 9, 已知限制与注意事项) and the per-RFC
notes below. In particular, the default stores are memory/file based; the
optional SQLite/PostgreSQL persistence plan is not a mandatory runtime feature.

## RFC-0001: AILisp Harness Architecture — core implemented, long-term items deferred

| Area | Status | Notes |
| --- | --- | --- |
| Kernel, Context, services, effects/scopes, typed events, layered configuration, introspection, diagnostics | **Implemented** | Small injectable kernel (`src/kernel/`), context/service registries, declarative config schema (M28), event registry/versioning (M30), plugin kernel and dynamic operations (M1/M14/M24/M34). |
| Plugin architecture and lifecycle | **Implemented** | Native ASDF in-process plugins with manifests, dependencies, service/effect/config/event contributions, lifecycle and upgrade (see RFC-0004). External plugin protocol, marketplace, signatures, and plugin DSL are deferred. |
| Model gateway and provider abstraction | **Implemented** | Provider-independent message/request/response IR, streaming, routing/fallback/retry/capability/accounting/telemetry; see RFC-0002 detailed partial items. |
| Agent runtime and tool pipeline | **Implemented** | Event-sourced agent loop, tools/skills, middleware/hooks, pause/resume, checkpoint/recovery, budget/handoff orchestration (`src/agent/`, `src/agent-lifecycle/`, `src/tools/`, `src/orchestration/`). |
| Session persistence, replay, and execution history | **Implemented** | Session event log, projections, fork/export/replay/search/fixture, file/memory backends; M33 adds optional generic persistence/recovery primitives. PostgreSQL backend remains an optional plan (`docs/persistence-backends.md`). |
| Security and execution isolation | **Implemented / Partial** | Security manager, policy decisions, capability lifecycle, execution protocol/usage ledger, local backends, sandbox/network/approval boundaries; container, remote-worker, signed/remote capabilities, and advanced isolation are deferred (see RFC-0006). |
| Observability, protocols, and interoperability | **Implemented** | CLI/control/NDJSON/Emacs, MCP/LSP/ACP-facing integrations, telemetry/OTLP, metrics/tracing hooks (`src/control/`, `src/integrations/`, `src/protocols/`, `src/observability/`). |
| Memory layers (working/episodic/semantic/procedural) | **Deferred** | Deliberately not part of the early session-centric platform; planned for M36 / RFC-0007 Memory & Knowledge. No cross-session memory or personal knowledge base is implemented. |
| Declarative DSL, multi-user identity/governance, image lifecycle/HA/deployment | **Deferred** | Planned for later milestones (for example M37 DSL, M39 identity/governance, M40 deployment/HA). |
| Relational persistence | **Deferred (optional)** | Design plan exists in `docs/persistence-backends.md`; SQLite/PostgreSQL are not required and not implemented as default runtime dependencies. |

## RFC-0002: Model Gateway and Provider Protocol — core implemented, partial surface

| Area | Status | Notes |
| --- | --- | --- |
| Provider-independent message IR and completion protocol | **Implemented** | `src/llm/blocks.lisp` implements text, reasoning, image, file, audio (modes/transcript/duration/speaker), video (timestamped image frames), document (source/extraction), structured JSON (value/schema), refusal, untrusted-text, tool-result, and tool-call blocks with validation, copying, digest/freezing, stream assembly, recorded-fixture round-trips, and session serialization. |
| Tool calling protocol | **Partial** | Tool definitions/calls/results, correlation IDs, parallel tool calls in the agent loop, and capability metadata are implemented. `completion-request` does not expose a per-request tool-choice control; tool-choice/parallel support is advertised through model capabilities. |
| Streaming v2 | **Implemented** | Typed stream events, deltas, finish/usage, cancellation, provider streaming adapters (`src/llm/stream.lisp`, `src/providers/`). |
| Retry, timeout, cancellation, error taxonomy | **Implemented** | Retry classification/backoff, timeout/deadline handling, cancellation, stable provider error kinds (`src/llm/retry.lisp`, `src/llm/errors.lisp`, tests `llm-retry-tests.lisp`). |
| Routing, fallback, capability catalog, middleware, token/cost accounting, telemetry | **Implemented** | Route selection, fallback, model capability descriptors (including images/files/audio/video/documents features), middleware chain, usage/cost metadata, observability instrumentation (M31). Model aliases and a dedicated circuit breaker are not implemented. |
| Concrete providers | **Partial** | DeepSeek Messages (`src/providers/deepseek.lisp`) and generic OpenAI-compatible HTTP/SSE (`src/providers/openai-compatible.lisp`) adapters exist. DeepSeek maps text/image/file/document/refusal/untrusted/JSON blocks and rejects unsupported audio/video blocks fail-closed; OpenAI-compatible maps text/image/file/document/input_audio/refusal/untrusted/JSON blocks, parses response refusal fields, and rejects unsupported video/audio-without-data blocks fail-closed. Anthropic and Gemini adapters are not implemented. |
| Transport and protocol versioning | **Implemented** | HTTP/SSE transport abstraction with injectable transport/live-provider opt-in tests; provider request/response validation is fail-closed. |

## RFC-0003: Agent Runtime and Context Management — core implemented, task lifecycle simplified

| Area | Status | Notes |
| --- | --- | --- |
| Agent definitions, instances, runs, state machines | **Implemented** | M34 immutable/versioned agent definitions, instances, run states, lifecycle events, middleware, scheduler, pause/resume, checkpoint/recovery (`src/agent-lifecycle/`). |
| Execution loop, streaming, tool cycle, step/event log | **Implemented** | Agent loop with event-sourced state/trace, streaming assistant output, tool invocation loop, synthetic recovery closers, hooks/middleware. |
| Context management | **Implemented** | Context assembly pipeline, workspace instructions, prompt sections/ARTIFACTs, token budget, governance/compaction, provenance and context controller seams (`src/context/`, `src/agent/context-controller.lisp`). Context stays an independent runtime capability. |
| Task lifecycle, results, and errors | **Implemented** | Full RFC-0003 states (`:created :queued :assigned :running :waiting :paused :completed :failed :cancelled :blocked`), strict transition table/terminal-state enforcement, `<task-result>` with content/artifacts/metadata, structured errors, input/assigned-agent/parent/budget/deadline/created-at fields, lifecycle store APIs (`task-store-queue/assign/start/wait/pause/resume/block/requeue/complete/fail/cancel`), scheduler/recovery integration, and legacy `:pending`/`:in_progress` compatibility. |
| Task delegation and agent selection | **Partially implemented** | Handoffs, delegation depth, supervisor state, and coordinator dispatch/assignment are implemented (M35). RFC-0005 follow-up adds Security Manager policy evaluation, capability-aware execution validation, execution-usage-ledger synchronization, and budget-feedback-aware selection/coordinator dispatch; distributed selection remains deferred. |
| Context/session persistence and recovery | **Implemented** | Session event log is the durable core; checkpoints, recovery, reconcile/idempotency/leases are runtime infrastructure. PostgreSQL persistence is deferred; replay does not blindly re-execute uncertain side effects. |
| Budgets, cancellation, handoff/delegation | **Implemented** | Hierarchical thread-safe budgets, deadlines, recursive cancellation, delegation-depth and handoff state machines (M35). |
| Concurrency and scheduling | **Implemented** | Thread-safe scheduler with FIFO/priority ordering, bounded concurrency, task graph waves; durable state restored from session projections. |

## RFC-0004: Plugin Packaging and Lifecycle — core implemented, ecosystem partial

| Area | Status | Notes |
| --- | --- | --- |
| Manifest, discovery, version compatibility, dependencies | **Implemented** | `plugin.sexp` manifest validation, manifest version, runtime ranges, dependencies/optional ordering, package discovery (`src/kernel/loader.lisp`, tests `loader-tests.lisp`). |
| Explicit lifecycle | **Implemented** | Resolve, validate, initialize, start, health, stop, dispose, restart/reload, upgrade, migrate, transaction-safe replacement and versioned service contracts (`src/kernel/`, `src/management/plugins.lisp`, M34). |
| Contributions: services, scopes, effects, events, config schema, secret refs | **Implemented** | Plugins contribute services, effects/scopes, typed events, declarative config domains, and secret references through the kernel context. |
| Plugin manager and local install | **Implemented** | Local plugin store install/remove/list/why/doctor/reload/upgrade (`src/management/plugins.lisp`, `ailisp-harness plugin` CLI commands). |
| External plugin protocol, trust/signing, marketplace/package distribution | **Deferred** | Plugins are native in-process ASDF/Common Lisp plugins in the local store. Remote packages, signatures, marketplace, and sandboxed external plugin processes are not implemented. |
| Plugin DSL / persisted plugin registry | **Deferred** | Declarative plugin DSL is planned for M37; plugin administration uses local manifests/store rather than PostgreSQL tables. |

## RFC-0005: Multi-Agent Orchestration and Coordination — core, collaboration strategies, and local security/budget selection implemented

| Area | Status | Notes |
| --- | --- | --- |
| Agent descriptors/registry and task DAG store | **Implemented** | Immutable versioned descriptors with content hash and capability/task discovery; task DAG/records and planning tools (`src/orchestration/`). |
| Scheduler, message protocol/router, handoff/delegation | **Implemented** | FIFO/priority bounded scheduler, typed publish/subscribe message router, handoff requests with depth chains and durable projections, recursive cancellation. |
| Supervisor/worker execution, durable state and restore | **Implemented** | Delegated child supervision, depth/budget limits, durable supervisor events, projection/restore and cancellation (M35). |
| Hierarchical budgets and coordinator | **Implemented** | Thread-safe turns/tool-calls/tokens budgets with child limits, timeouts/deadlines, usage propagation, coordinator wiring (`budget.lisp`, `coordinator.lisp`). |
| Workflows | **Implemented** | Legacy sequential workflow API plus M35 versioned DAG workflows with agent/handler/timer/signal/approval activities, branch/skip propagation, parallel waves, retries/timeouts, compensation, version/hash checks (`workflow-version-*.lisp`). |
| Agent groups and coordination strategy interface | **Implemented** | Static/dynamic/hierarchical/peer `<agent-group>` models with immutable member records (role, allowed capabilities, communication/task-assignment policy, metadata), explicit lifecycle (`:created` → `:initialized` → `:active` → `:draining` → `:stopped` → `:disposed`), dynamic membership rules, registry, durable `:agent-group` audit/snapshot events with projection/restore, and `coordinate-agent-group`; unified `<coordination-strategy>` generic interface with sequential, parallel, hierarchical, supervisor-worker, debate/review, blackboard, and dynamic collaboration strategies (`group.lisp`, `coordination-strategy.lisp`, `coordination-strategies.lisp`). |
| Result aggregation, conflict resolution, shared blackboard | **Implemented** | `<agent-result>` validation/serialization (schema, task/source/artifacts, duplicate/staleness/completeness), `aggregate-results` (`:concatenate`, `:structured-merge`, `:priority`, `:vote`, `:consensus`, `:reviewer`, `:human-approval`, custom), conflict detection/resolution (`:conflict-report`, `:fail`, `:priority`, `:evidence`, `:vote`, `:consensus`, reviewer/human/custom), and versioned immutable `<blackboard>`/`<shared-artifact>` with optimistic concurrency, access policies, provenance/trust levels, snapshots, durable `:blackboard` event projection/restore, and shared-context APIs (`result-aggregation.lisp`, `blackboard.lisp`). |
| Advanced agent selection and budget feedback | **Implemented (local)** | Coordinator and strategy selection evaluate Security Manager `:agent-dispatch` policies with injected principal/context metadata, record policy decisions on plan assignments, skip feedback-exhausted agents, and signal `agent-selection-denied` with decisions/denied ids. `<coordination-budget-feedback>` tracks per-agent limits/used/load from result usage metadata and execution-ledger records (cursor-based idempotent sync); root orchestration budgets pre-charge turns, charge usage including backend `:execution-usage`, and propagate `:budget-exceeded` status. Distributed selection and remote/shared ledgers remain deferred (`selection.lisp`, `coordinator.lisp`, `coordination-strategy.lisp`). |
| Durable collaboration projection and crash recovery | **Implemented** | Group snapshots, blackboard artifacts/version history, and coordination run planned/dispatched/finalized events are appended as session extension events and exposed via `project-agent-groups`, `project-blackboards`, `project-coordination-runs`, and `restore-*`; non-finalized runs restore as `:interrupted`/`:recoverable-p` for crash recovery, and `project-orchestration-state` includes groups/blackboards/runs (`group.lisp`, `blackboard.lisp`, `coordination-run.lisp`, `projection.lisp`). Distributed/multi-process runs remain deferred. |

## RFC-0006: Execution Backend and Security Isolation — local core implemented, advanced backends deferred

| Area | Status | Notes |
| --- | --- | --- |
| Security Manager, principals, policy evaluation, decisions | **Implemented** | Security requests, principals, policy decisions/precedence, constraints/obligations, approval hooks and context-driven security manager (`src/security/`, M25.3/M32). |
| Execution core and unified service | **Implemented** | Execution profiles/isolation levels, request/result model with capability-token/resource-usage, backend lifecycle/health/capability protocol, service selection, capability validation, execution usage ledger/backend budgets, fail-closed `execute :around` authorization, isolation/quota plan negotiation (`prepare-execution-isolation`, `execution-isolation-unsupported`, `execution-quota-unsupported`), tool pipeline migration (`src/execution-core/`, `src/execution-adapters/`, tests `m32-tests.lisp`, `m32-isolation-tests.lisp`). |
| Execution backends | **Partial** | Function backend, local process backend, terminal/browser/computer-use/worktree facades, plus container and remote-worker adapter boundaries with injectable drivers/channels, worker registry/protocol validation, and native quota enforcement (`container.lisp`, `remote.lisp`). Concrete Docker/Podman/OCI runtimes, network transport/mTLS implementation, GPU worker scheduler, and remote signing keys are not bundled; remaining backends are future implementations of the protocol. |
| Filesystem/process/network/secret boundaries | **Implemented / Partial** | Path boundaries and read/write roots, process program allowlists/env filtering/cwd/timeouts, web URL/domain/private-network/sandbox network checks, secret environment references and redaction, and OS sandbox backends are implemented (`src/tools/boundaries.lisp`, `src/tools/sandbox.lisp`, `src/builtins/web*.lisp`). Kernel/OS-level network isolation for arbitrary processes is best-effort; container network policy is deferred with container backends. |
| Approval, audit, and telemetry | **Implemented** | Approval hooks, security decision context, audit/telemetry hooks and redaction across tool/execution paths. |
| Capability grants, delegation, revocation, expiry, session/task/agent-bound capabilities | **Implemented (local)** | `<capability>` issue/register/find/list/validate/effective/revoke/delegate lifecycle in `src/security/capability.lisp`: subject/resource/actions/constraints, expiry, revocation (including ancestor and cascade), constrained delegation with action/constraint/expiry/max-depth narrowing, session/task/agent/operation/resource-prefix constraints, and structured capability conditions. Delegation evaluates Security Manager `:capability-delegate`/`:capability-grant` policies and records the denying decision on `capability-delegation-denied`; capabilities carry a revocation policy (`:prevent-new`/`:cancel-active`/`:terminate-active`) and notifier listeners, and `:session-id`/`:task-id`/`:agent-id` convenience constraints plus `capability-constraint` are supported. Execution requests accept capability tokens validated by the service; revoking with `:cancel-active`/`:terminate-active` cancels or terminates active service executions through backend hooks. Cryptographically signed/remote capabilities remain deferred. |
| Execution usage ledger and backend-level budgets | **Implemented (local)** | `<execution-usage-ledger>` tracks backend/principal/agent usage, standard execution/agent resources, bounded sequence-numbered records, backend/default limits, remaining/exhausted checks, atomic budget enforcement (`execution-budget-exceeded`), pending `<execution-reservation>` reserve/commit/release capacity accounting, portable data round-trips, and service integration attaching `:execution-usage` metadata consumed by orchestration selection/budget feedback. Isolation/quota plans split limits into backend-enforced and service-enforced groups, attach plan data to backend requests/results, and fail closed when backend enforcement/isolation is required but unavailable (`execution-quota-unsupported`, `execution-isolation-unsupported`); `<execution-service>` tracks active executions, cancels/terminates them on capability revocation per policy, enforces profile/request resource limits (`resource-limit-exceeded`), and function/local-process/container/remote backends report timing and resource metrics (`src/execution-core/ledger.lisp`, `service.lisp`, `isolation.lisp`, `container.lisp`, `remote.lisp`). OS-enforced quotas and shared/remote ledgers remain deferred. |
| Remote/container isolation protocol, mTLS, image management/signatures | **Partial (adapter boundary)** | Container profile security validation (non-root, read-only root, restricted mounts, network/capability/seccomp/digest/registry/runtime allowlists), abstract container driver/backend lifecycle, authenticated worker registry/discovery/capacity checks, versioned remote execution messages with auth/sequence/replay/deadline/result integrity validation, remote backend channel/state/cancellation, and matching `:L3`/`:L5` profiles exist (`container.lisp`, `remote.lisp`). Concrete Docker/Podman/OCI execution, mTLS/TLS transport implementation, image signature verification/vulnerability scanning, artifact transfer transport, and remote worker signing remain deferred. |

## Verification baseline

The latest full quality gate (`./scripts/check.sh`) recorded:

- SBCL/ASDF compilation with zero compiler warnings.
- 9836 FiveAM checks: 9834 passed, 2 opt-in live-provider skips, 0 failures.
- M31 gateway suite: 278 checks; M32 security/execution suite: 682 checks;
  M33 persistence suite: 342 checks; M35 suite: 782 checks; architecture boundary
  suite: 699 checks; 6 Emacs ERT tests.
- Documentation consistency check (16 headings, 11 code blocks, 62 relative
  links), release, CLI, benchmark/stability, and coverage (66.9%) checks passed.

Run `./scripts/check-docs.sh` after documentation changes and
`./scripts/check.sh` for the complete quality gate.
