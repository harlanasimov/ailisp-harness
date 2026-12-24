# Roadmap

The roadmap is organized into milestones. Each milestone is bounded so it can
be planned, implemented, tested, and reviewed independently. The execution plan
for the architecture refactoring workstream is in the
[Refactoring Roadmap (R0–R6)](refactoring-roadmap.md); the plan for the
All-Plugin Architecture migration is in the
[All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md).
Product milestones that depend on refactored boundaries must wait for the
corresponding gate.

## Current product scope

The current early-version product is a personal Agent platform focused on
session-level chat: **Session is the sole business persistence core** and
**Context is an independent runtime capability**. The current focus is sessions,
messages, recovery, and history management. Cross-session memory, long-term
project management, and personal knowledge bases are deliberately deferred to
later RFCs such as RFC-0007 / M36 (Memory & Knowledge). The current code audit
of RFC-0001–RFC-0006 core capabilities is in
[RFC-0001–RFC-0006 core status](rfc-0001-0006-core-status.md).

## M0 — Engineering bootstrap (complete)

- Project structure, ASDF systems, package layout, Git repository.
- Minimal plugin kernel: `kernel`, `plugin`, plugin protocol, context.
- Explicit plugin lifecycle with rollback on startup failure.
- Dependency ordering with cycle detection.
- Example plugin in a separate ASDF system.
- FiveAM test suite and runner script.
- Architecture, decisions, and roadmap documentation.

## M1 — Plugin Kernel (complete)

Goal: turn the minimal kernel into a production-ready extension foundation
without adding agent or LLM dependencies.

Delivered:

1. **Plugin configuration contract** — `plugin-config-spec`,
   `make-config-spec`, defaults, required keys, type checks, normalized
   `plugin-config`, `plugin-config-value`, and structured config conditions.
2. **Structured lifecycle events** — `lifecycle-event` for `:registered`,
   `:initialized`, `:started`, `:stopped`, `:failed`, and `:unregistered`;
   per-kernel observers; isolated observer errors; `recording-observer`.
3. **Kernel introspection** — `plugin-info`, `kernel-snapshot`,
   `make-plugin-info`, `make-kernel-snapshot`, `describe-plugin`, `describe-kernel`.
4. **Plugin discovery and loading** — `plugin.sexp` manifests,
   `load-plugin-descriptor`, `discover-plugin-descriptors`,
   `plugin-catalog`, `catalog-load-plugin` (load/instantiate/register without
   auto-start), wrapped ASDF errors.
5. **Dynamic plugin operations** — registration while running,
   `kernel-start-plugin`, `kernel-stop-plugin`, `kernel-unload-plugin`,
   `kernel-replace-plugin`, dependency checks, and `:unregistered` status.
   Kernel restart remains unsupported; create a new kernel.
6. **Dependency enhancements** — `plugin-optional-dependencies`,
   `plugin-version-requirements` with inclusive numeric dotted version bounds,
   `compare-versions`, aggregated missing-dependency reporting, and
   dependency-not-started checks for single-plugin start.
7. **Diagnostics boundary** — context-injected `diagnostics-sink` with null,
   stream, and recording implementations; best-effort `diagnostics-emit`; kernel
   lifecycle/start/stop/observer diagnostics.
8. **Test and CI hardening** — expanded FiveAM suites covering all M1 features
   plus `scripts/check.sh` for forced clean compilation with zero warnings
   followed by tests.

**Acceptance verification:** kernel has no agent/LLM/tool dependencies, all new
interfaces are documented, and `./scripts/check.sh` passes with zero compiler
warnings and all checks passing.

## M2 — LLM Provider abstraction (complete)

Goal: define a provider-independent LLM interface with deterministic test
support and explicit failure handling.

Delivered:

- Message, token usage, completion request/response, and stream event value
  objects with validation (`model.lisp`).
- Generic-function protocol for completion and streaming
  (`provider-complete`, `provider-stream`, `llm-stream-next`,
  `llm-stream-close`) plus `collect-llm-stream` (`protocol.lisp`, `model.lisp`).
- Provider registry resolved through the kernel context
  (`provider-registry`, `install-provider-registry`, `resolve-provider`).
- Deterministic scripted `fake-provider` and `fake-stream` with call
  recording, error injection, mid-stream errors, and configurable delays.
- Canonical provider error hierarchy, `retryable-error-p`, `map-provider-status`,
  and `make-provider-error` (`conditions.lisp`, `errors.lisp`).
- `retry-policy` with capped exponential backoff, `call-with-retry`,
  per-attempt SBCL timeout handling, rate-limit `retry-after` support, and
  `complete-with-context` / `stream-with-context` integration (`retry.lisp`,
  `client.lisp`).
- Retry diagnostics through the kernel context; no hardcoded credentials.
- New FiveAM suites for model, provider/registry/fake, and retry/timeout/error
  mapping; `scripts/check.sh` updated to compile `ailh-llm`.

**Acceptance verification:** `./scripts/check.sh` passes with zero compiler
warnings and all checks passing; no concrete API credentials appear in source.

## M3 — Agent Runtime loop (complete)

Goal: provide a bounded tool-calling agent loop over the LLM abstraction with
explicit separation between tool definition, registration, and execution.

Delivered:

- `ailh-tools` system: `tool-call`, `tool-parameter`,
  `tool-definition`, `validate-tool-arguments`, `tool-registry`,
  `tool-execution-context`, `tool-executor`, and `execute-tool-call`.
- Definition registry and handler executor are separate; definitions contain no
  executable code and handler lookup/validation happens in the execution layer.
- LLM model extensions: assistant tool-call metadata, tool observation
  correlation fields, request `tools` list, fake-provider `:tool-calls` scripting.
- `ailh-agent` system: `conversation`, `agent`, `agent-run-result`,
  bounded model → tool call → observation loop with max-turn protection and
  reentrancy guard.
- Tool failures converted to error observations with errored tool steps;
  provider failures recorded as errored model steps and re-signaled.
- Structured `model-step`/`tool-step` trace with indexes, turns, statuses,
  and conditions.
- FiveAM suites for tools and agent; `scripts/check.sh` compiles tools, LLM,
  agent, plugin, and tests.

**Acceptance verification:** `./scripts/check.sh` passes with zero compiler
warnings and all checks passing; dependency direction remains one-way
(`kernel ← tools ← llm ← agent`).

## M4 — Tool execution and permissions (complete)

Goal: harden the M3 execution path with explicit permissions, approval gates,
and filesystem/process boundaries without changing tool definitions or the LLM
protocol.

Delivered:

1. **Permission declarations** — `tool-permission` with tool id, canonical
   filesystem read/write roots, process executable allowlist, process working
   directories, risk level (`:low`/`:medium`/`:high`), and approval
   requirement; invalid declarations signal `invalid-tool-permission`.
2. **Executor permission registry** — register/find/remove/list permissions on
   `tool-executor`; duplicate registrations signal
   `duplicate-tool-permission`.
3. **Approval hooks** — `approval-request`, `approval-hook`,
   `request-tool-approval`, `function-approval-hook`,
   `make-function-approval-hook`, `allow-all-approver`, and
   `deny-all-approver`; high-risk or explicitly flagged tools require
   approval and denials signal `tool-approval-denied` with a reason.
4. **Execution enforcement** — `execute-tool-call` validates arguments, binds
   the active permission into `tool-execution-context` with `unwind-protect`,
   consults the approval hook only for approval-requiring tools after argument
   validation, and restores the previous permission on success or error.
5. **Filesystem boundary** — `authorize-tool-path`, `read-tool-file`, and
   `write-tool-file` reject relative/missing/NUL paths, canonicalize symlinks
   and parent directories, enforce canonical root containment, and signal
   `tool-permission-denied` with operation/target/reason.
6. **Process boundary** — `run-tool-process` requires an active permission,
   allowlisted canonical executable, permitted working directory, explicit
   string arguments, and an explicit clean environment (default `LANG=C`, no
   parent environment inheritance), prohibits shell invocation, and returns a
   `tool-process-result` with exit code/stdout/stderr.
7. **Security tests** — new `:ailh-tools-security` FiveAM suite covering
   declarations, approval hooks, executor enforcement/restoration, filesystem
   containment/traversal/symlinks, process allowlists/environment, and agent
   integration for denied tool steps.

**Acceptance verification:** `./scripts/check.sh` passes with zero compiler
warnings and all checks passing; `tool-definition`/`tool-parameter` and the
LLM protocol are unchanged.

## M5 — Session persistence and replay (complete)

Goal: persist agent conversation and trace state behind a pluggable store and
provide deterministic replay/inspection without coupling the agent loop to
storage.

Delivered:

1. **Session snapshot model** — immutable `session` with validated safe id,
   metadata plist, chronological `message` list, and chronological
   `model-step`/`tool-step` list; `make-session`, readers, counts, and
   `session-from-agent` snapshot capture.
2. **Pluggable store protocol** — the original M5 `session-store` API and its
   `session-store-save`/`-load`/`-delete`/`-ids`/`-contains-p` operations and
   context helpers (later removed by the post-R6 compatibility cleanup,
   ADR-0138, in favor of durable `session-backend` APIs).
3. **Memory and file stores** — the original `memory-session-store` and
   `file-session-store` APIs (later replaced by `memory-session-backend` and
   `file-session-backend` in ADR-0138), with safe session-id filenames, atomic
   temp-file replacement, deterministic sorted ids, unknown session handling,
   wrapped I/O errors, and strict malformed-file rejection.
4. **Safe serialization** — versioned S-expression format for messages, tool
   calls, completion requests/responses, token usage, tool
   definitions/parameters, trace steps, and condition metadata; files read with
   `*read-eval*` NIL, copied standard readtable, trailing-data rejection, id
   match checks, and size-safe id validation preventing traversal.
5. **Replay and inspection** — `restore-session-conversation`,
   `restore-session-trace`, `session-replay`/`replay-session`,
   `session-summary`, `describe-session`; replayed conditions retain original
   type name and message via `session-replayed-condition`.
6. **Agent integration helpers** — `save-session-with-context`,
   `load-session-with-context`, `persist-agent-session`,
   `persist-agent-session-with-context`.
7. **Session tests** — `:ailh-session` FiveAM suite covering validation,
   snapshots, summaries, memory/file round trips, malformed/eval-injection/
   traversal files, condition replay, context resolution, and replay isolation.

**Acceptance verification:** `./scripts/check.sh` passes with zero compiler
warnings and all checks passing; dependency direction remains one-way
(`kernel ← tools ← llm ← agent ← session`).

## M6 — Skills, workflows, and subagents (complete)

Goal: add reusable skills, sequential workflow definitions over agent steps,
and isolated budgeted subagents without coupling the agent loop to
orchestration concerns.

Delivered:

1. **Skills** — `skill` model, `skill-registry`, deterministic prompt
   selection by keyword/id/name scoring with registration-order ties,
   `render-skill-prompt`, safe `skill.sexp` descriptor loading (inline or safe
   bare-filename instruction file), directory discovery, sorted registry
   loading, and context-resolved skill registries.
2. **Workflow definitions** — `workflow-step`, `workflow`,
   `workflow-registry`, validation of unique steps and budgets, and
   deterministic `{{input}}`/`{{previous}}`/`{{step:ID}}` prompt template
   rendering with explicit template/execution error conditions.
3. **Workflow execution** — sequential `run-workflow` over an injected agent
   factory, skill prompt prefixing, per-step/workflow `max-turns`, structured
   `workflow-step-result`/`workflow-run-result`, and stop-on-first-error
   behavior with condition capture.
4. **Isolated subagents** — `subagent` specs, fresh child contexts cloned
   from parent provider registries, `run-subagent`, structured
   `subagent-run-result` with agent/context/errors/budget flags, and
   `run-subagent-tasks` sequential orchestration with fresh contexts/budgets
   per task.
5. **Budgets** — agent `max-turns` plus an internal budgeted tool executor
   enforcing `max-tool-calls` and signaling `subagent-budget-exceeded` with
   kind/limit/used/tool-id; budget exhaustion is visible in `budget-exceeded-p`
   and agent trace tool errors.
6. **Orchestration tests** — `:ailh-orchestration` FiveAM suite covering
   skill validation/registry/selection/loading/security/context, workflow
   definitions/templates/success/error/max-turns, subagent config/isolation/
   budgets/errors, and task orchestration.

**Acceptance verification:** `./scripts/check.sh` passes with zero compiler
warnings and all checks passing; dependency direction remains one-way with
orchestration above kernel/tools/LLM/agent.

## M7 — Emacs-native interface (complete)

Goal: expose runtime introspection through SLY/SLIME-friendly control commands
and render it in project-local Emacs buffers without modifying global Emacs
configuration.

Delivered:

1. **Control plane** — `ailh-control` system with `control-plane`
   registries for kernels, agents, and session stores, explicit/default plane
   selection, case-insensitive fallback lookup, and typed control conditions.
2. **Slime/Slynk-friendly inspection commands** — deterministic data functions
   (`kernel-data`, `plugins-data`, `sessions-data`, `session-data`,
   `agents-data`, `agent-trace-data`) and readable render strings
   (`render-kernel`, `render-plugins`, `render-sessions`, `render-session`,
   `render-agents`, `render-agent-trace`) for kernel state/plugins, sessions,
   and agent conversations/traces.
3. **Emacs package** — project-local `emacs/ailisp-harness.el` with read-only
   `ailisp-harness-mode` buffers, refresh (`g`)/quit (`q`) bindings, SLY/SLIME or
   injected-evaluator transport, and commands for kernel, plugins, sessions,
   session details, agents, and agent traces.
4. **Tests and checks** — Lisp `:ailh-control` FiveAM suite plus Emacs
   ERT tests (`emacs/ailisp-harness-test.el`) and `scripts/check-emacs.sh`
   performing warning-as-error byte compilation and ERT execution in a
   temporary directory; `scripts/check.sh` invokes it when Emacs is available.

**Acceptance verification:** `./scripts/check.sh` passes with zero SBCL
compiler warnings, all FiveAM checks, warning-free Emacs byte compilation, and
all ERT tests; no user global Emacs/SBCL configuration is modified.

## DeepSeek Harness comparison and post-M7 plan

Reference baseline researched on 2026-12-21:

- Official repository: `https://github.com/deepseek-ai/deepseek-harness`
  (MIT, TypeScript, developer preview, commit `9e7a0955611d0ce6ad198b8b750cbb90ee1d120b`,
  version `0.3.0-rc.4`, 2026-12-17).
- Official documentation: `https://deepseek-harness.github.io/deepseek-harness/`.
- Official package: `https://www.npmjs.com/package/@deepseek-ai/dsh`.
- DeepSeek Harness is an experimental developer preview and explicitly warns
  about compatibility-breaking changes and that sandbox/approval controls are
  mitigations, not a security boundary.

Verified architectural findings from official docs and source:

1. **Plugin kernel** — vendored Cordis gives named services, `inject`
   dependencies, typed events with `emit`/`waterfall`/`parallel`/`serial`/`bail`
   dispatch, reversible effects/disposers, scoped registrations, profiles,
   bundles, layered patches, config schema/dump, diagnostics and runtime
   inspection.
2. **Event-sourced agent runtime** — an append-only `SessionEvent` log is the
   single source of truth; model history is derived from the log
   (“model-visible means logged”). Turns contain steps (one model request plus
   its tool calls), failed/retried attempts are recorded without entering model
   history, and retries execute at durable agent-step boundaries.
3. **Guarded tool pipeline** — one centralized pipeline logs tool calls, runs
   pre-execute hooks, enforces monotonic deny-only guards, performs fail-closed
   one-shot approval (`ask`/`never`), freezes arguments before approval, runs
   execute/post-execute wrappers, and records durable result events. Tools have
   schemas, output contracts, timeout metadata, concurrency classification and
   optional projectors. Sandbox policy is per-call and fail-closed when no
   backend is usable.
4. **Provider-neutral LLM streaming** — closed stream chunk protocol with
   content blocks (text, reasoning, image, file, tool-call), block assembly,
   usage/finish/error/abort terminal states, structured failure codes, idle
   timeouts, adapter-owned raw tool-call JSON, and replay/fault-injection test
   support.
5. **Durable sessions and context governance** — single-writer persistence
   handles, write-behind batching, checkpoint policy before model calls/top-level
   tool side effects, crash-recovery closers, projections, fork/query/search,
   versioned format migrations, prompt section assembly, workspace instruction
   loading, token metering, compaction, tool-result pruning, attachments/spill.
6. **Skills and multi-agent** — layered skill registries with a durable
   model-facing catalog and lazy loader; subagent provider registry with local
   spawn/fork, durable child sessions, capacity/depth limits, messaging,
   interruption; Agent Teams task DAG; todo, plan mode, goals, schedules and
   background jobs. There is no first-class workflow engine in the current
   DeepSeek Harness tree (an older dynamic-workflow design is archived).
7. **External surfaces** — ACP server, JSON-RPC SDKs, Web Remote API and runtime
   inspection; there is no official Emacs/SLY integration. DeepSeek Harness does
   not ship an owned long-term vector memory store, an evaluation harness, OTel
   trace spans or container packaging.

### What AILisp Harness should preserve

- CLOS/generic-function protocols, explicit context dependency injection, small
  plugin kernel and one-way ASDF dependency layering.
- Plugin lifecycle, config contract, events, diagnostics, introspection and
  manifest loader (evolve, do not discard).
- Provider-neutral fake provider, canonical error taxonomy, timeout/retry layer
  and deterministic test discipline.
- Tool definition vs execution separation, explicit permission declarations,
  approval hook protocol and application-level filesystem/process boundaries.
- Structured conversation/trace snapshots, safe S-expression persistence,
  replay isolation, control-plane inspection and project-local Emacs buffers —
  Emacs integration is ahead of DeepSeek Harness and should remain a first-class
  adapter.
- Zero-warning forced compilation, FiveAM suites, Emacs ERT checks and ADR/
  architecture documentation.

### P0 — must refactor before adding broad capabilities

| Area | Current M0–M7 state | Required change |
| --- | --- | --- |
| Agent/session source of truth | Conversation and trace are separate mutable agent objects; session persistence stores a whole snapshot | Introduce append-only session event log; derive model-visible messages and trace projections from events; explicit turn/step state machine and durable attempt/retry records |
| Tool security pipeline | Permission/approval checks live inside executor method; trace records raw model arguments; no pre/post pipeline, audit events, monotonic guards, cancellation or concurrency classification | Centralize execution pipeline; freeze arguments before approval; record exact normalized/executed arguments and approval decisions as durable events; deny-only guards; sandbox policy seam |
| LLM stream/error/retry contract | Stream supports only text delta + finish; retry wraps provider call at client helper; no cancellation, reasoning/content blocks, structured failure code, durable retry events | Streaming v2 with content blocks and terminal error/abort; structured error codes; cancellation; retry moved to durable agent-step boundary |
| Kernel services/scopes | Context is a simple key/value service bag; plugin registrations lack disposers/effects and per-agent scoping; replacement not transactional | Service injection/declarations, typed event dispatch modes, reversible effects/disposers, scoped registries, transactional plugin replacement and layered config introspection |
| Control plane | Emacs/SLY calls read live Lisp objects and render strings synchronously | Define UI-neutral versioned protocol with snapshots/cursors/reconnect and lifecycle/prompt/cancel/approval RPC; make SLY/Emacs one adapter |
| Orchestration durability | Workflows/subagents are in-memory with no durable child sessions, fork, cancellation, capacity or structured run persistence | Durable subagent sessions/providers and workflow run state; structured outputs; cancellation; task DAG/planning primitives |

### P1 — missing core capabilities

- Durable session handles, checkpoints, crash recovery, projections, queries,
  fork and format migrations; recorded-session replay provider and snapshot
  fixtures.
- Context governance: ordered system-prompt sections, cache-safe dynamic prompt
  context, workspace instruction chains (`AGENTS.md` etc.), token meter,
  compaction and tool-result pruning, attachment/spill abstractions.
- Concrete DeepSeek and OpenAI-compatible HTTP/SSE providers with credential
  references resolved externally and key-gated e2e tests; no hardcoded secrets.
- OS-level sandbox backend protocol (best-effort Linux bwrap/Landlock, macOS
  Seatbelt, Windows restricted token) with per-call policy, fail-closed
  availability and explicit full/partial enforcement reporting.
- Layered skills catalog/lazy `skill` tool; durable subagent sessions, fork,
  capacity/depth, messaging/cancel; task DAG, todo/plan/goals, schedules/jobs.
- MCP client/manager/resources exposed through the guarded tool pipeline;
  LSP-backed code navigation tools.
- Headless CLI/profile launcher, config dump/introspection, and versioned
  external control protocol.
- Adversarial fault-injection fake/mock provider, replay/record/refresh
  snapshot tests, performance/coverage gates and structured error-code docs.

### Explicitly deferred / do not blindly copy

- Full module HMR, plugin marketplace, package-manager UI and version-exemption
  workflows (large edge-case surface; keep loader/profiles minimal first).
- Web/Desktop UI, multi-user server deployment and remote multi-client UI.
- Owned long-term vector memory store (DeepSeek Harness does not ship one;
  use durable sessions/query/session references and optional MCP memory first).
- A scripted first-class workflow engine (DeepSeek Harness archived its dynamic
  workflow design; keep declarative workflows but add durability, cancellation
  and structured outputs only when required).
- Tool execution protocol PTC/`run_code`, Office skills, image pricing/product
  telemetry and full Windows sandbox parity.
- OTel distributed trace spans and model-quality evaluation harness (neither is
  shipped by DeepSeek Harness; keep event-log observability first).
- ACP/Web Remote compatibility adapters before the Lisp/Emacs-native protocol
  is stable (`ACP`/SDK adapters can be added later as protocol clients).

## M8 — Event-sourced runtime foundation (complete)

Type: Refactor M3/M5 foundation. Depends on M0–M7. Priority: P0.

Goal: make durable, append-only session events the single source of truth for
model-visible history and runtime state, and replace the implicit loop with an
explicit turn/step state machine.

Scope:

- Define serializable `session-event` types for turn/step boundaries, user/
  developer/system/assistant messages, assistant attempts/streams, tool calls/
  results, approvals/permissions, retries, interruption and closers.
- Add an append-only session log with validation/freeze/derived message history
  and trace projections; keep compatibility views for existing conversation and
  trace callers during migration.
- Refactor `run-agent` into an explicit turn/step state machine with hooks
  (`pre-step`, request preparation, request error, assistant stream, turn
  stopping), per-step tool-schema snapshots, inbox/steer/inject/followup/cancel
  controls and cancellation tokens.
- Move retry execution from provider client helpers to durable agent-step
  boundaries; record attempt/retry events and failed/cancelled attempts without
  adding them to model history.
- Record permission/approval/tool-side-effect intent before execution and record
  recovered/unknown outcomes instead of blindly retrying.

Acceptance verification: replaying events reproduces identical model history,
conversation views and trace; interruption/cancel/retry attempts are visible in
events but excluded from model messages; tool schema snapshots remain stable
within a step; all existing suites and new event/state-machine tests pass.

## M9 — Durable persistence, recovery, projections, query, and replay (complete)

Type: Extend/refactor M5. Depends on M8. Priority: P0.

Goal: replace snapshot-only persistence with durable append-oriented session
handles and deterministic replay/query infrastructure.

Scope:

- Persistence capability seam with per-session read/append/flush/close handles,
  single-writer ownership, bounded write-behind batching, and checkpoint policy
  before model requests and top-level tool side effects.
- Backends: append-only S-expression event log with atomic materialization,
  optional compression/checksums and torn-tail truncation; retain memory and
  snapshot import compatibility. Keep SQLite/FTS optional/deferred.
- Crash recovery: preserve interrupted turns by appending synthetic closers for
  missing tool errors, step end and turn interrupted under write ownership.
- Versioned session format with adjacent migration edges and immutable
  generations; projections for messages, trace, tool usage, token usage and
  compaction state.
- Session query: id/metadata filters, bounded exact-event reads, lineage/fork
  cut, full-text search over events; session fork with balanced closers.
- Recorded replay provider and session snapshot fixtures for replay/record/
  refresh tests without live model credentials.

Delivered:

1. **Durable handle seam** — `session-backend`, `session-handle` read/write
   modes, single-writer ownership, bounded batching, checkpoints, bounded
   event reads, materialization, import, query, and fork/lineage
   (`persistence.lisp`).
2. **Backends** — in-memory event backend and file backend with immutable
   `genN.sexp` generations, checksummed append-only `journal.sexp`, torn-tail
   truncation, atomic fsync-backed materialization, and legacy snapshot import
   (`memory-backend.lisp`, `file-backend.lisp`).
3. **Recovery and checkpoints** — agent `checkpoint-function` seams before
   model requests and tool side effects, `make-session-checkpoint-function`,
   and `session-log-recover`-based crash recovery on write open.
4. **Versioned format and migrations** — storage format version 2, canonical
   checksums, `session-generation` codecs, and adjacent v1 snapshot to v2
   event migration (`checksum.lisp`, `migration.lisp`).
5. **Projections and query** — tool/token/compaction projections, event
   search, metadata/id backend queries, and balanced session forks
   (`projections.lisp`, `query.lisp`).
6. **Replay fixtures** — deterministic session fixtures and LLM recording/replay
   providers for credential-free complete/stream replay tests
   (`fixture.lisp`, `llm/recorded.lisp`).
7. **Tests** — `:ailh-session-m9` suite covering handle lifecycle,
   writer locks, batching/checkpoints, torn-tail/crash recovery, immutable
   generations, migrations/legacy import, projections, query/search/fork,
   fixtures, and recorded provider replay.

Acceptance verification: torn-tail/crash recovery tests, checkpoint/fsync
ordering tests, migration tests, fork/query tests and byte-for-byte deterministic
replay from fixtures pass; existing M5 store APIs remain available as
compatibility wrappers. SQLite/FTS, compression, and cross-process locking are
deferred.

## M10 — Context governance, prompt assembly, compaction, and artifacts (complete)

Type: New core capability. Depends on M8/M9. Priority: P1.

Goal: control what the model sees and keep context within provider limits
without losing durable facts.

Scope:

- Ordered prompt-section registry with stable names, static/context-resolved
  text, replacement/retirement notices and cache-safe dynamic prompt snapshots.
- Workspace instruction chain loader (`AGENTS.md` and equivalent) with budgets
  and refresh after edits, recorded as sourced durable messages.
- Token meter using provider usage anchors plus conservative heuristics;
  per-model context budget and pressure thresholds.
- Compaction capability seam (`compact-if-needed`, `compact-now`, region
  compaction) with log-only compaction events, summary replacement messages,
  tool-result pruning and context-overflow handling.
- Attachable immutable content store and spill storage for oversized tool
  outputs/session references with opaque locators and retrieval guidance;
  optional deliverable/workspace-diff events.

Delivered:

1. **Prompt assembly** — ordered `prompt-section-registry` with static and
   context-resolved sections, replacement/retirement notices, and deterministic
   cache-safe `prompt-snapshot` values (`prompt.lisp`).
2. **Workspace instructions** — bounded root-to-target instruction chain loaded
   from `AGENTS.md` and equivalents with path containment, truncation markers,
   refreshable loader, digest change detection, and durable sourced
   `instruction-event` messages with superseding/retirement behavior
   (`instructions.lisp`).
3. **Token governance** — per-model `context-budget` and budget registry,
   conservative `token-meter` heuristics calibrated by provider usage
   anchors, and normal/elevated/critical pressure classification
   (`token-meter.lisp`).
4. **Compaction** — log-only `compaction-event` records for region summaries
   and tool-result pruning, deterministic default summarizer plus
   `summarize-compaction-region` seam, `compact-region`, `compact-now`,
   `compact-if-needed`, projection-aware history, and context-overflow
   classification/recovery (`compaction.lisp`, `governor.lisp`).
5. **Artifacts and spill** — immutable content-addressed `artifact` records,
   memory/file content stores with opaque `artifact://` locators, retrieval
   guidance, spill policies for oversized tool output, and durable
   `artifact-event` references (`artifacts.lisp`).
6. **Agent integration** — `context-controller` seams and
   `context-governor` before model requests, around responses, for overflow
   recovery, and before logging tool outputs, bounded by
   `max-context-recoveries`.
7. **Tests** — `:ailh-context-governance` suite covering prompt
   snapshots/notices, workspace instruction budgets/refresh, token meter/budgets
   and anchor calibration, artifact/content-store/spill persistence,
   deterministic compaction and pruning projections, pressure compaction,
   overflow classification/recovery, and agent spill replay through durable
   file sessions.

Acceptance verification: long-history compaction preserves event log facts and
deterministic replay; token pressure triggers pruning/compaction; context
overflow classifies and recovers; attachment/spill references survive replay and
file persistence. Default summaries are deterministic extractive summaries;
custom summarizers are pluggable, while LLM-based summarization and artifact
garbage collection/encryption remain future work.

## M11 — Centralized tool execution pipeline, sandbox backend, and concurrency (complete)

Type: Refactor M3/M4. Depends on M8/M9. Priority: P0.

Goal: make one guarded execution pipeline the only path from model tool call to
side effect, with immutable arguments, auditability, cancellation and
fail-closed sandbox policy.

Scope:

- Pipeline: durable `tool/call` event → pre-execute waterfall hooks → monotonic
  deny-only guards → fail-closed one-shot approval (`ask`/`never`) → argument
  snapshot/freeze → execute wrappers (timeout/retry/metrics/cancellation) →
  post-execute/content projection → durable `tool/result` event.
- Never allow pre-execute hooks or approval callbacks to rewrite arguments after
  approval; record exact normalized/executed arguments, permission outcome,
  approval decision and denial reason in trace/events.
- Extend tool definitions (without breaking M3/M4 metadata) with output schema/
  validation, optional content projectors, timeout metadata, host mode and
  concurrency-safety classification; support parallel-safe vs exclusive tool
  scheduling in the agent loop.
- Sandbox backend protocol: per-call read-only/workspace-write/danger-full-access
  policy, workspace/additional roots, fail-closed `sandbox-unavailable`, full/
  partial enforcement reporting, and best-effort OS backends (macOS Seatbelt,
  Linux bwrap/Landlock, Windows restricted token) plus process-tree cleanup and
  cancellation.
- Audit/observability events for approval asked/decided and sandbox policy;
  explicit unknown-outcome semantics for tools whose side effect status cannot
  be proven.

Delivered:

- Centralized `execute-tool-call` pipeline (`pipeline.lisp`) covering pre-execute
  waterfall hooks, monotonic deny-only guards, one-shot `:ask`/`:never` approval,
  deep-copied frozen argument snapshots/digests, fail-closed sandbox resolution,
  timeout/retry/cancellation wrappers, output validation/content projection, and
  deterministic executor metrics.
- Extended `tool-definition` metadata: output type/validator/projector,
  timeout, host mode, concurrency safety (`:parallel-safe`/`:exclusive`), and
  side-effect classification, with persisted schema-snapshot metadata.
- `sandbox-policy` with canonical workspace/additional roots and
  `sandbox-backend` protocol; best-effort macOS Seatbelt, Linux bwrap/Landlock,
  and Windows restricted-token backends with explicit `:full`/`:partial`/`:none`
  enforcement and fail-closed `sandbox-unavailable` behavior.
- Cancellable, timeout-bounded process execution with process-tree cleanup,
  sandbox command wrapping, and `tool-outcome-unknown` semantics for ambiguous
  side-effecting handler failures.
- Durable `tool-guard-event`, `sandbox-event`, and permission outcome audit
  fields with safe replay serialization; cooperative tool cancellation from
  agent tokens; deterministic parallel-safe tool batches controlled by
  `parallel-tool-execution-p` with buffered audit events replayed in call order.
- New `:ailh-tools-pipeline` FiveAM suite covering adversarial argument
  immutability, denial/approval invariants, sandbox policy/backends, process
  cancellation/timeout/tree cleanup, audit replay, unknown outcomes, parallel
  scheduling, and agent cancellation integration.

Acceptance verification: adversarial tests prove denial cannot be re-allowed,
arguments cannot mutate after approval, denied calls never invoke handlers,
cancel kills child processes, unavailable sandbox fails closed, and exact
executed arguments/audit events replay deterministically. All checks pass via
`./scripts/check.sh` (zero compiler warnings, FiveAM and Emacs ERT suites).

## M12 — LLM streaming protocol v2, cancellation, and fault/replay test support (complete)

Type: Refactor M2. Depends on M8/M9. Priority: P0.

Goal: provide a complete provider-neutral streaming and failure contract that
supports reasoning/content blocks, tool-call deltas, cancellation, structured
errors and adversarial testing.

Scope:

- Closed stream chunk protocol: block start/end, text delta, reasoning delta,
  tool-call delta, usage, and terminal finish with stop/tool-calls/max-tokens/
  error/aborted reasons; content blocks for text, reasoning, images, files and
  tool calls.
- Block assembler and assistant-stream accumulator preserving exact stream
  boundaries/timing data for durable attempts and replay.
- Structured provider failure codes with message/status/retry-after/request-id/
  kind; cancellation propagation through provider and stream; prepare-call
  immutability and adapter-owned replay state.
- Keep adapters single-attempt (library retries disabled); integrate durable
  retry scheduling with M8/M9 rather than hiding retries in stream providers.
- Extend fake/mock provider with partial disconnect, stream stall, empty
  response, malformed data, context overflow, rate limit, tool-call delta and
  cancellation scenarios; add replay provider for recorded sessions.

Delivered:

- Provider-neutral content blocks (`text-block`, `reasoning-block`,
  `image-block`, `file-block`, `tool-call-block`) with message derivation,
  copying, session serialization, and recorded/replay parity.
- Closed v2 stream chunks: block start/end, text/reasoning/tool-call deltas,
  usage events, terminal finish reasons (`:stop`, `:tool-calls`, `:max-tokens`,
  legacy `:length`, `:error`, `:aborted`) with optional terminal error and
  event index/elapsed timing metadata.
- `stream-block-assembler` and `assistant-stream-accumulator` assembling
  blocks, merged tool-call argument deltas, usage, timings, raw events, and
  response/message construction with fail-closed malformed-sequence validation.
- Legacy-to-v2 adapter (`provider-stream-v2`, `legacy-stream-v2-adapter`),
  cooperative cancellation (`llm-stream-cancel`, `llm-cancellation-requested-p`,
  `cancellable-llm-stream`), and agent streaming integration with durable
  cancelled/error/retry attempts.
- Structured provider failures (`kind`, `code`, `request-id`, `message`,
  `status-code`, `retry-after`), `llm-stream-cancelled`, request freezing/digest
  helpers, single-attempt `stream-v2-once-with-context`, and durable session
  condition metadata retention.
- Extended fake provider scenarios (partial disconnect, stall, empty response,
  malformed data, context overflow/rate limit, tool-call deltas, cancel-after,
  content blocks) and lossless recording/replay of v2 events, blocks, timings,
  structured errors, and partial stream failures.
- New `:ailh-llm-stream` FiveAM suite covering the v2 model, assembler/
  accumulator, adapters, cancellation/stalls, structured faults, freezing,
  recorded/replay parity, and agent streaming/retry/cancellation/session-log
  replay.

Acceptance verification: all stream terminal states and mid-stream failures are
covered; cancellation closes streams and leaves durable attempt records;
replaying recorded streams yields identical assembled messages and events;
existing providers/tests remain compatible through adapter wrappers. All checks
pass via `./scripts/check.sh` (zero compiler warnings, FiveAM and Emacs ERT
suites).

## M13 — Concrete provider adapters and external credential resolution (complete)

Type: New core capability. Depends on M12. Priority: P1.

Goal: connect AILisp Harness to real models without embedding credentials or
leaking provider details into the agent loop.

Scope:

- DeepSeek Messages adapters over HTTP/SSE (streaming and non-streaming
  compatibility) with model capability metadata, app attribution headers,
  idle/total timeouts, retry-after parsing and context-overflow classification.
- OpenAI-compatible HTTP/SSE adapter for gateways and self-hosted endpoints with
  configurable base URL, headers and model ids; model catalog is advisory.
- Credential reference abstraction: config stores env/credential references, not
  values; resolution from environment or explicit local credential provider;
  no hardcoded secrets, no logging/persisting secret values.
- Provider selection via context registry/config; provider diagnostics and
  key-gated e2e tests that self-skip without credentials; no global state.

Delivered:

- New `ailh-providers` ASDF system (depends on kernel/tools/llm, not
  agent) with DeepSeek Messages and OpenAI-compatible chat-completions HTTP/SSE
  adapters, native v2 stream translation, and declarative config/factory.
- Credential reference model (`environment-credential-reference`,
  `named-credential-reference`), environment/memory credential providers,
  context credential-provider injection, raw-secret rejection, per-operation
  resolution, secret clearing, and redaction across config summaries,
  diagnostics, and errors.
- Isolated curl HTTP transport with stdin config, private `0700` temp directory,
  HTTP status/header/body or SSE line streaming, idle/total timeouts, cooperative
  cancellation via subprocess termination, and curl exit-code mapping to
  canonical provider conditions.
- DeepSeek adapter: system/user/assistant/tool message and tool schema
  conversion, grouped tool results, thinking/text/tool_use non-stream parsing,
  native v2 SSE blocks/deltas/usage/finish, streamed JSON argument assembly,
  stop-reason/usage handling, structured SSE errors, incomplete-stream failures,
  request-id/retry-after parsing (seconds and HTTP-date), and context-overflow
  classification.
- OpenAI-compatible adapter: configurable base URL/endpoint/model/custom headers,
  chat message/tool conversion, reasoning/content/indexed tool-call delta
  assembly (including multiple tool calls), finish/usage handling, optional
  `stream_options.include_usage`, `[DONE]` termination, and structured failures.
- Advisory model capability metadata with DeepSeek default catalog,
  attribution (`X-Title`/`HTTP-Referer`) and custom header validation,
  redacted provider diagnostics, safe `provider-config-summary` and
  `provider-credential-available-p`.
- Mock-server FiveAM suite `:ailh-llm-providers` (JSON codec, credentials/
  redaction, config/context selection, diagnostics, wire payloads, non-stream/
  SSE success, tool calls, rate limits/retry-after, context overflow, malformed
  and incomplete streams, idle/total timeout, cancellation, transport failures)
  and key-gated live E2E tests that self-skip without opt-in credentials.

Acceptance verification: mock-server HTTP/SSE tests cover success, streaming,
tool calls, rate limit, timeout, context overflow, malformed responses and
cancellation; credential values never appear in logs/config dumps/errors; real
API e2e tests are opt-in and deterministic when keyless. All checks pass via
`./scripts/check.sh` (zero compiler warnings, 3105 FiveAM checks with 2 opt-in
skips, and 3 Emacs ERT tests).

## M14 — Plugin kernel 2.0: services, effects, scopes, and layered configuration (complete)

Type: Refactor M0/M1. Depends on M8–M11 (can run in parallel after M8).
Priority: P0/P1.

Goal: evolve the kernel into a service/scope/effect kernel while keeping it
small and Lisp-native; avoid copying package-manager/HMR complexity.

Delivered:

- Reversible `effect` disposers (`effects.lisp`): idempotent
  `effect-dispose`, disposed/failed flags, captured condition, metadata, and
  reverse-order error-aggregating `dispose-effects`.
- Hierarchical `scope` model (`scopes.lisp`): parent/child lifetimes,
  namespaced contributions with inheritance and in-place overrides, sibling
  isolation, `scope-register/find/get/remove/keys/effective-entries`, LIFO
  child/effect disposal, disposal error aggregation, `with-scope`, kernel root
  scope, per-plugin child scopes, and dynamic lifecycle bindings.
- Named `service-registry` (`services.lisp`): explicit dependencies,
  injection maps, factory/value definitions, singleton/transient lifetimes,
  cycle/missing/factory error conditions, cache reset, `service-inject`, and
  reversible registration effects.
- Typed events (`typed-events.lisp`, `kernel-events.lisp`): `runtime-event`,
  `event-context`, `event-listener`, `event-registry`, priorities, once
  listeners, scoped eligibility, `:emit`/`:waterfall`/`:parallel`/`:serial`/
  `:bail` dispatch modes, isolated handler errors, deterministic parallel merge,
  and kernel event helpers.
- Scoped registries: tool, provider, skill, and prompt registries accept an
  optional scope and layer scoped contributions over local entries; agents and
  subagents validate live scopes, create scoped default tool registries, and
  subagent runs create/dispose a fresh child run scope.
- Plugin lifecycle helpers (`plugin-register-effect`, `plugin-contribute`,
  `plugin-provide-service`, `plugin-listen-event`) attached to the active plugin
  scope and disposed on stop/unload/failed start; failed plugin scopes are
  disposed before rollback.
- Transactional unload/replace (`kernel.lisp`, `dynamic.lisp`): validation
  before mutation, context/registry/start-order snapshots, old-scope disposal,
  new-plugin rollback and old-plugin reinitialize/restart, `:rolled-back`/
  `:rollback-failed` audit records, diagnostics, and `plugin-unload-error` /
  `plugin-replace-error` with cause and rollback errors.
- Layered configuration (originally `layered-config.lisp`; later removed by
  ADR-0139 so schema/layer/effective resolution is exclusively owned by
  `ailh-config`; the post-R6 ASDF granularity split in ADR-0140 promotes
  platform, providers, and agent subpackages to standalone systems with exact
  package-derived dependencies, ADR-0141 replaces the 12 lower-layer re-exports
  in `ailh-services` with service-owned UI error/report/profile APIs, and
  ADR-0142 prunes stale package imports, removes duplicate package entries and
  stale system edges, flattens control host services into
  `src/control/host-*.lisp`, and freezes the kernel/services export budgets): named priority-ordered layers
  (defaults < bundle < profile < project < local), schema/type/default/required
  validation, unknown-key rejection, deterministic effective config, schema and
  effective dumps/renderers, and kernel startup configuration diagnostics.
- Control-plane M14 introspection: `kernel-config-data`,
  `kernel-config-schema-data`, `kernel-services-data`,
  `kernel-transactions-data`, and matching `render-kernel-*` renderers.
- FiveAM suite `:ailh-kernel-v2` (`t/kernel-v2-tests.lisp`) and
  updated dynamic rollback tests covering effects/scopes, services, events,
  scoped registries/agents/subagents, plugin lifecycle disposal, transactional
  unload/replace/rollback-failure, layered config validation/precedence/startup
  diagnostics, and control-plane data/renderers.

Acceptance verification: unloading/stopping/failed-start disposes every
plugin contribution; scoped tools/skills/prompts/providers differ per agent and
sibling scope; event dispatch ordering/short-circuit/parallel/scope tests pass;
config composition/dump/validation/precedence tests pass; transactional replace
success/rollback/rollback-failed and unload failure restore tests pass; no
regressions in plugin lifecycle/manifest suites. All checks pass via
`./scripts/check.sh` (zero compiler warnings, 3583 FiveAM checks with 2 opt-in
skips, and 3 Emacs ERT tests).

## M15 — Orchestration 2.0: skills catalog, durable subagents, teams, planning (complete)

Type: Refactor/extend M6. Depends on M8, M9, M14. Priority: P1.

Goal: turn skills/workflows/subagents from in-memory helpers into durable,
scoped, cancellable orchestration primitives.

Delivered:

- Generic `extension-event` in the agent event model and session codec
  (symbol kind, safe serializable data, source) for deterministic durable
  orchestration projections without domain coupling.
- Layered skill catalog (`skill-catalog.lisp`): `skill-layer` standard
  priorities (`:bundled` 0, `:user` 10, `:local` 20, `:project` 30; unknown
  100), duplicate detection per layer, higher-layer override, provenance,
  id-sorted deterministic registry, scoped override support, monotonic
  visibility revision, explicit reload/invalidation, metadata-only model-facing
  catalog rendering, durable superseding `"skill-catalog"` instruction-event
  injection, lazy `:skill` loader tool definition/handler/installer/executor,
  and existing deterministic selection retained as auxiliary helper.
- Durable task DAG (`task.lisp`): `task-record` statuses/blockedBy/owner/
  advisory write scopes/metadata/revision, `task-store` over logs/handles,
  creation validation (duplicates, unknown blockers, cycles), CAS updates with
  `task-revision-conflict`, ready/status/owner queries, deterministic
  projections and session-codec replay, and `:task_create`/`:task_update`/
  `:task_query` model tools.
- Planning/background (`planning.lisp`): durable todo write event/tool, soft
  plan-mode events with `:exit_plan` tool, same-session goals with continuation
  count/message/completion/cancellation, background job host with
  registered/started/settled events, bounded output ring, one-shot and recurring
  schedules via `run-due-jobs`, and `:job_list`/`:job_status`/`:job_run` tools.
- Managed subagent runtime (`subagent-runtime.lisp`): named provider registry
  with local spawn/fork providers and adapter generics
  (`subagent-provider-open-session`/`run`), async `managed-subagent` handles,
  durable child session ownership, fork history/lineage via `session-fork`,
  `max-active-subagents`/`max-depth` limits, name/session-id lookup, durable
  message delivery, interrupt/wait/cancel, and structured child results with
  name/session-id/depth/fork metadata.
- Durable workflows (`workflow.lisp`): optional step output parsers and
  structured outputs/run ids, run/step extension events, deterministic
  projections/replay, cancellation tokens, synchronous approval boundaries,
  durable step/run error records, and `resume-workflow` from the projected next
  unfinished step without rerunning completed steps.
- New FiveAM suite `:ailh-orchestration-m15`
  (`t/orchestration-m15-tests.lisp`) covering layered priority/duplicates/
  scoped catalog/injection/invalidation/lazy loading, task DAG CAS/cycles/ready/
  replay/tools, todos/plan-mode/goals/jobs/schedules/job tools, provider
  registry/subagent spawn/fork/capacity/depth/cancel/interrupt/messaging/
  durable sessions, and workflow structured outputs/cancellation/approval/
  resume/replay.

Acceptance verification: layered skill priority and lazy loading tested;
forked subagent has independent session and inherited history; capacity/depth
and cancellation tested; task DAG dependencies/revisions/projections replay
deterministically; workflow cancellation and durable resumption tests pass; all
existing orchestration and plugin lifecycle suites pass. All checks pass via
`./scripts/check.sh` (zero compiler warnings, 3790 FiveAM checks with 2 opt-in
skips, and 3 Emacs ERT tests).

## M16 — UI-neutral control protocol, CLI/headless profiles, and Emacs adapter (complete)

Type: Refactor M7. Depends on M8/M9 (and M14/M15 for full orchestration controls).
Priority: P1.

Goal: replace live-object SLY-only control with a versioned protocol that can
drive agents/sessions asynchronously and support SLY/Emacs, CLI and future
clients.

Delivered:

- Versioned protocol envelopes (`+control-protocol-version+` = 1) with safe
  bounded wire data, reader-eval-disabled S-expression codec, request/response
  validation, capability discovery, structured error codes, and local bearer-token
  auth (`protocol.lisp`).
- `control-host` (`host.lisp`): control plane + durable session backend +
  context + mutex; bounded ordered event ring with monotonic cursor follow,
  bounded batches, reconnect/resync-required, and polling subscriptions;
  snapshots; session create/list/get/resume/query/delete; agent create/register/
  remove/prompt/steer/followup/cancel; async SBCL runs with session-handle
  flushing and run lifecycle events; protocol inspection compatibility methods;
  diagnostics; dispatch and in-process/default bridge helpers.
- Approval and question roundtrips: host approval hook emits `approval.requested`
  and blocks tool execution until `approval/decide`, timeout, or run
  cancellation, then emits `approval.decided`; questions support ask/list/
  answer/wait/events. Agent inbox queue operations are mutex-protected for
  concurrent steering.
- Local line-delimited stdio and loopback-only TCP (`127.0.0.1`) transports
  enforcing local auth and returning structured invalid-request responses.
- Protocol-backed Emacs adapter: injected transport or SLY bridge, snapshot
  buffer with cursor, event follow buffer without duplicates, approval buffer
  mode/commands and prompt flow, while existing inspection commands preserve
  legacy render-form compatibility when no transport is configured.
- Separate `ailh-cli` system: safe S-expression headless profile loader
  (plugins/providers/session directory/start/auth), one-shot `run` and
  interactive `chat`, session CRUD/query/resume, config/schema dumps,
  diagnostics, `serve` stdio server, documented exit codes (0/1/2/3/4), and
  executable `scripts/ailisp-harness` wrapper.
- New FiveAM suites `:ailh-control-m16` and `:ailh-cli`, new
  Emacs ERT protocol/approval tests, and CLI smoke checks in `scripts/check.sh`.

Acceptance verification: reconnect resumes from cursor without duplicate/lost
events and bounded ring overflow returns `resync-required`; approval roundtrip
blocks tool execution until decision and emits ordered request/decision/run
events; cancel aborts an active run and cooperatively closes process tools via
the M11 pipeline cancellation token; multiple clients observe identical ordered
event batches; Emacs ERT tests cover protocol-backed buffers and approval
prompts (6 ERT tests); CLI headless smoke tests cover profile sessions, config/
schema/diagnostics/stdio serve, one-shot run, interactive chat, exit codes, and
the executable wrapper. All checks pass via `./scripts/check.sh` (zero compiler
warnings, 3989 FiveAM checks with 2 opt-in skips, 6 Emacs ERT tests, and CLI
smoke checks).

## M17 — External integrations: MCP and LSP tools (complete)

Type: New integration capability. Depends on M11/M12/M14. Priority: P1/P2.

Goal: expose external tool and code-intelligence ecosystems through the single
guarded tool pipeline without bypassing permissions, audit or cancellation.

Delivered:

- Separate `ailh-integrations` ASDF system with typed integration/MCP/
  LSP conditions, JSON Schema subset validation and value conversion, UTF-8 URI/
  path/config helpers, and deterministic deadline/cancellation utilities.
- Interactive SBCL subprocess layer with explicit no-shell launches, private
  stderr capture, byte line framing for MCP stdio, `Content-Length` framing for
  LSP, bounded frames, polling cancellation/timeouts, and cleanup.
- MCP stdio and Streamable HTTP (JSON/SSE) client: initialize negotiation
  (`2025-03-26` with `2024-11-05` accepted), `notifications/initialized`,
  paginated tool/resource discovery, schema validation, tool-call content
  projection, resources list/read, 4 MiB bounds, cancellation notifications,
  per-request timeout on stdio/HTTP, and typed protocol/transport/JSON-RPC/tool
  errors.
- MCP manager with settings-driven `mcp-server-config` (stdio or HTTP, allow/
  deny filters with trailing `*`, eager/lazy tool loading, approval defaults),
  normal scoped tool registration through registry/executor, resource tools,
  server-instruction prompt sections, lazy loader tool, and deterministic
  per-server diagnostics with isolated startup errors.
- LSP Content-Length JSON-RPC client and manager with initialize/capabilities,
  server request/notification handling while waiting, timeout/cancellation with
  `$/cancelRequest`, result normalization/validation for locations, document/
  workspace symbols, and pull diagnostics, plus five guarded navigation tools
  (`:lsp_definition`, `:lsp_references`, `:lsp_document_symbols`,
  `:lsp_workspace_symbols`, `:lsp_diagnostics`) confined to workspace roots and
  M11 path authorization.
- Deterministic mock SBCL MCP/LSP server and FiveAM suite
  `:ailh-integrations` (`t/integrations-m17-tests.lisp`) covering
  stdio/HTTP/SSE discovery, calls, pagination, filtering, lazy loading,
  instructions, pipeline approval/guards/observer events, path denial, unknown
  server, timeout/cancellation, malformed input, and MCP agent output spill with
  durable session replay/pruning.

Acceptance verification: mock MCP stdio/HTTP servers exercise discovery, tool
calls, cancellation, denial and malformed input; MCP tools cannot bypass
permission/approval/guard pipeline; LSP tests run against a deterministic mock
server with workspace-root denial before requests; spill/pruning tests preserve
durable artifact locators and replay. All checks pass via `./scripts/check.sh`
(zero compiler warnings, 4125 FiveAM checks with 2 opt-in skips, 6 Emacs ERT
tests, and CLI smoke checks).

## M18 — Observability, quality gates, and distribution hardening (complete)

Type: Cross-cutting hardening. Depends on M8–M17 (incremental). Priority: P2.

Goal: make the runtime measurable, testable and distributable without copying
DeepSeek Harness’s non-core surfaces.

Scope:

- Session query/projection inspection in control plane/CLI; structured
  error-code reference and diagnostics reports; optional OTLP/HTTP log/event
  exporter (keep session log primary; no distributed trace-span requirement).
- Recorded-session snapshot suites (`replay`/`record`/`refresh`), mock provider
  fault suite, coverage reporting gate, performance benchmarks with synthetic
  inputs, and regression checks in `scripts/check.sh`/CI.
- Build/package a reproducible SBCL executable or ASDF distribution recipe,
  version metadata and release notes; document external dependencies and
  runtime requirements.
- Keep model-quality evaluation harness out of scope unless a separate task
  requires it; DeepSeek Harness has no shipped eval framework to mirror.

Delivered:

- Kernel runtime version/commit metadata (`src/kernel/version.lisp`) and root
  `VERSION` (`0.3.1`); CLI version output reports the build-time commit ID.
- Control error-code reference (`src/control/errors.lisp`,
  `control-error-code-reference`, `control-error-code-find`) covering control
  protocol codes and canonical provider kinds.
- Control-host methods `:session/projection`, `:session/search`, `:errors`,
  `:inspect/error-codes`, and `:diagnostics/report`, new capability features,
  opt-in message/trace projection payloads, protocol version/runtime/health
  diagnostics report, and safe error-code reference output.
- CLI commands `sessions projection`, `sessions search`, `errors`,
  `diagnostics report`, and `export otlp`, with options `--with-messages`,
  `--with-trace`, `--case-sensitive`, `--endpoint`, `--header`,
  `--max-records`.
- New `ailh-observability` ASDF system (`src/observability/`) with
  `otlp-exporter`, validated OTLP/HTTP configuration, OTLP JSON log payloads
  (resource/scope/attributes/optional timestamps), bounded batching, injected
  transport or curl HTTP POST, and typed `observability-error`/
  `invalid-otlp-config`/`otlp-export-error` conditions; CLI depends on it.
- Deterministic committed fixture `t/fixtures/m18-session.sexp` and new
  FiveAM suite `:ailh-hardening` (`t/m18-hardening-tests.lisp`) with
  163 checks covering fixture load/replay/refresh byte identity,
  recorded-provider replay/rewind/exhaustion, mock provider fault matrix
  (8 error kinds + mid-stream fault), control projections/search/capabilities/
  error reference/diagnostics report, OTLP payload/batching/headers/timestamps/
  errors, and CLI version/errors/projection/search/diagnostics/export OTLP
  against a local mock HTTP server.
- Quality gates: deterministic synthetic benchmark (`scripts/benchmark.lisp`,
  `scripts/bench.sh`, digest-verified), SBCL `sb-cover` LCOV coverage runner
  and threshold gate (`scripts/coverage-run.lisp`, `scripts/check-coverage.sh`),
  and unified `scripts/check.sh` running clean compile (including observability),
  tests, Emacs, CLI smoke, benchmark, coverage, and release checks.
- Distribution tooling: standalone SBCL executable builder
  (`scripts/build-executable.sh`), reproducible source archive builder
  (`scripts/build-release.sh` with `BUILD-MANIFEST.sexp`, normalized mtimes/
  ownership, `gzip -n`, `.sha256`), and reproducibility/packaged-smoke verifier
  (`scripts/check-release.sh`).
- Documentation: `docs/error-codes.md`, `docs/observability.md`,
  `docs/release-notes.md`, M18 architecture/architecture-decision updates
  (ADR-0065 to ADR-0067), README requirements/quality gates/limitations.

Acceptance verification: `./scripts/check.sh` runs all documented quality gates
from one command (clean warning-free compile, FiveAM suite, Emacs checks, CLI
smoke, benchmark, coverage, release); replay fixtures and benchmarks are
deterministic (fixture copy/refresh byte-identical, benchmark digest verified);
packaged archive and standalone CLI start and pass version/help/errors/
capabilities/sessions smoke tests; error-code and observability documentation is
complete. Full run at completion: zero compiler warnings, 4288 FiveAM checks
(4286 passed, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests,
coverage 22695/35720 lines (63.5%, minimum 40%), deterministic benchmark gate,
and reproducible release archive digest + executable smoke passed.

## Post-M18 plan: dsh tui parity and productized runtime

The M19–M25 plan closes the gap found in the post-M18 user-facing review. The
underlying libraries for tools, MCP, context governance, skills, subagents,
durable sessions, and the control protocol already exist; the main gap is that
the default CLI/runtime path does not assemble them into an agent a normal user
can operate. The order below is dependency-driven: M19 is the foundation, M20
and M21 make the everyday tool-using workflow usable, and later milestones
productize sessions, orchestration, plugins, and ecosystem adapters.

Priority key: **P0** blocks the core “LLM + MCP tools” user journey; **P1** is
needed for practical parity with DeepSeek Harness CLI/TUI workflows; **P2** is
optional or ecosystem-facing and does not block ordinary use.

### Dependency order

```text
M19
├──> M20 ──> M21 ──> M22 ──> M25
│              └────> M23 (complete)
└──> M24 (next, can run in parallel after M19)
```

| Milestone | Priority | Depends on | Primary outcome |
| --- | --- | --- | --- |
| M19 — Default runtime assembly, profile v2, MCP/tool wiring | P0 | M14, M16, M17, M18 | `run`/`chat` uses a fully assembled agent with configured tools/MCP/context |
| M20 — Core built-in tools and guarded execution | P0 | M19, M11 | Filesystem, shell/process, web, and ask-user tools work under permissions/sandbox |
| M21 — Interactive CLI/TUI streams, cancellation, approvals | P0 | M19, M20 | Streaming terminal chat with tool progress, cancel, approval prompts, slash commands |
| M22 — Headless automation, sessions, and context visibility (complete) | P0/P1 | M19, M21 | JSON run events, session resume/fork/export, usage/compaction visibility, model UX |
| M23 — Orchestration productization (complete) | P1 | M19, M20, M21 | Skills, plan/todo/goal, tasks, jobs, subagents/teams, workflows exposed to users |
| M24 — Plugin/profile management and distribution UX | P1 | M14, M19 | Layered profiles/bundles/patches, local plugin management, shipped default bundles |
| M25 — External protocols, attachments, advanced execution (complete) | P2 | M21, M22 | ACP/SDK adapters, multimodal attachments, persistent terminal/PTC/browser, advanced LSP/MCP, provider routing/remote client/telemetry |

### M19 — Default runtime assembly, profile v2, and MCP/tool wiring (complete, P0)

Type: Architecture/productization. Depends on M14/M16/M17/M18. Priority: P0.

Goal: replace the bare `control-host-create-agent` default agent (empty tool
registry/executor) with an explicit runtime assembly layer driven by the safe
profile, so a normal `run`/`chat` session can use configured tools, MCP servers,
prompt sections, workspace instructions, and context governance.

Tasks:

1. **M19.1 Profile v2 schema and validation** — extend the safe profile with
   workspace roots, MCP/LSP server definitions, permission/approval/sandbox
   settings, additional directories, skill directories, tool enable/disable
   settings, and context/prompt budgets. Keep reader eval disabled, reject
   unknown/duplicate keys, and never accept raw secrets. Update
   `docs/user-guide.md`, `config dump`, `schema dump`, and config diagnostics.
2. **M19.2 Runtime assembly system** — add a dedicated `ailh-runtime`
   ASDF system above the existing kernel/tools/llm/agent/context/session/
   orchestration/control/integrations/providers systems. It builds the provider
   registry, prompt registry and workspace instruction chain, token meter/budgets,
   compaction policy/artifact stores, tool registry/executor, permission/sandbox
   defaults, and manager lifecycle without putting capability knowledge into the
   kernel.
3. **M19.3 Default agent factory for control host/CLI** — wire `run`/`chat`,
   `control-host-create-agent`, and the control host `:agent-factory` to the
   assembled runtime. Agent creation must attach the profile’s tool
   registry/executor, approval hook, context controller, hooks, checkpoints, and
   session handle; plugin-contributed services/tools must be discoverable by the
   assembled runtime.
4. **M19.4 Context and prompt assembly wiring** — ensure every default agent
   gets ordered system prompt sections, workspace `AGENTS.md`/instruction
   loading, token metering/pressure, log compaction/pruning, and artifact/spill
   handling. Expose effective prompt/context settings in diagnostics.
5. **M19.5 MCP/LSP manager lifecycle and diagnostics** — auto-start configured
   MCP servers (stdio/HTTP), install discovered tools/resources/instructions
   through the guarded pipeline, expose per-server status/errors in diagnostics,
   isolate startup failures, and close managers on exit. Support LSP server
   configuration and tool installation through the same assembly lifecycle.
6. **M19.6 Assembly tests and compatibility gate** — add deterministic profiles
   using a mock MCP server and fake/recorded provider; assert `run`/`chat`
   executes a tool call, records the tool event in the durable session, applies
   workspace instructions/compaction, and preserves existing profile/config
   exit codes and tests.

Delivered:

- New `ailh-runtime` ASDF system (`src/runtime/package.lisp`,
  `conditions.lisp`, `config.lisp`, `runtime.lisp`) with `runtime-configuration`,
  `make-runtime-config`, `runtime-config-from-profile-plist`,
  `runtime-config-schema`, sanitized `runtime-config-effective-plist`,
  `runtime`, `make-runtime`, `runtime-create-agent`,
  `runtime-make-agent-factory`, `runtime-close`, `runtime-effective-config`,
  and `runtime-diagnostics`; runtime context keys expose the runtime, tool
  registry, and tool executor for plugin contributions.
- Profile v2 validation for workspace/instruction settings, additional
  read-only roots, sandbox/approval/network policy, MCP/LSP server configs
  (relative path resolution and duplicate/path/schema validation), skill
  directories, enabled/disabled tools, and nested context window/compaction/
  spill/artifact settings. Invalid runtime config maps to CLI exit code `4`;
  effective config dumps redact environment/header values.
- Context/prompt assembly wiring: shared prompt section registry (MCP server
  instructions included), workspace instruction sync (`AGENTS.md` chain),
  per-model token meter/budget registry, compaction/spill policies, file or
  memory artifact content store, and `context-governor` attached to agents.
- Control-host `:agent-factory` handoff now passes host-prepared `:event-log`,
  `:session-handle`, `:session-created-p`, and `:hooks`; CLI `run`/`chat`/
  `serve` use the runtime factory and durable session handles instead of the
  empty default tool executor. MCP/LSP managers auto-start with per-server
  error isolation, diagnostics, tool filtering, and idempotent teardown.
- CLI `config dump`/`schema dump`/`diagnostics` include effective runtime
  config, runtime schema, and live runtime diagnostics; `headless-profile-runtime` is exposed and CLI-owned runtimes are closed at command teardown.
- New FiveAM suite `:ailh-runtime-m19` (`t/runtime-m19-tests.lisp`,
  97 checks) covering config validation/schema/redaction, mock MCP tool loop,
  plugin-style tool registration through context keys, workspace instructions,
  token/compaction/spill/artifact policies, malformed MCP server isolation,
  LSP tools, tool filters, and CLI profile-file run/config/schema/diagnostics.
- Documentation updates: `README.md`, `docs/user-guide.md`,
  `docs/architecture.md`, `docs/architecture-decisions.md` (ADR-0068),
  `docs/release-notes.md`, and this roadmap.

Acceptance verification: a profile declaring a mock read-only MCP server lets a
`chat`/`run` session invoke that tool and complete a multi-step model/tool loop;
tool calls and results are replayable from the durable session; workspace
instructions, token budgets, and compaction are active by default; startup
failures are isolated per server and reported by diagnostics; existing M0–M18
tests and `scripts/check.sh` remain green. Full completion run: zero compiler
warnings, 4385 FiveAM checks (4383 passed, 2 opt-in live-provider skips, 0
failures), 6 Emacs ERT tests, benchmark gate, coverage 22822/35825 lines
(63.7%, minimum 40%), and reproducible release archive/executable smoke checks
passed.

### M20 — Core built-in tools and guarded execution (complete, P0)

Type: Capability. Depends on M19 and M11/M17. Priority: P0.

Goal: ship the baseline tool set a user expects from an agent CLI (comparable to
dsh’s default fs/shell/web/interaction tools), enforced through the existing
centralized pipeline, permissions, approval, sandbox, cancellation, and audit
events.

Tasks:

1. **M20.1 Filesystem tools** — `read`, `write`, `edit`/`apply_patch`, `glob`,
   and `grep` with canonical workspace containment, symlink-safe checks,
   permission declarations, bounded output, and artifact spill for large files.
2. **M20.2 Process/shell tools** — one-shot `bash`/shell execution with explicit
   arguments/environment, working-directory containment, timeout, cooperative
   cancellation, process-tree cleanup, and sandbox policy. Persistent PTY
   terminals are deferred to M25.
3. **M20.3 Web tools** — `web_fetch` and `web_search` behind a provider/transport
   seam (injectable HTTP transport for tests, curl fallback), with bounded
   redirects/content/size, domain allow/deny policy, untrusted-content handling,
   and explicit configuration for search backends; no hardcoded API credentials.
4. **M20.4 Interaction and artifact tools** — `ask_user_question` backed by the
   control host question roundtrip; tool output/artifact presentation helpers
   where needed by CLI/TUI clients.
5. **M20.5 Tool catalog, defaults, and policy** — default registration only in
   the assembled runtime, enable/disable controls, risk/approval defaults,
   additional-directory permissions, fail-closed sandbox checks, audit events,
   and executor metrics.
6. **M20.6 Deterministic quant-reference integration test** — mock market-data/
   news MCP server + mock web transport + shell calculation + provider fixture
   covering a prompt → tool calls → grounded answer → durable replay/denial
   paths. This test proves the reference “US equity quant analysis” flow without
   live vendor APIs or network access.

Acceptance verification: filesystem escapes and symlink attacks are denied;
shell runs under policy with timeout/cancel; web outputs are bounded and
untrusted; `ask_user_question` blocks/resumes correctly; mock quant reference
test completes with tool facts recorded in the session and replays
deterministically; all existing suites pass.

M20 delivered:

- `ailh-builtins` system (`src/control/builtins/`) with `register-builtin-tools`
  called only by `make-runtime`: `read`, `write`, `edit`, `apply_patch`,
  `glob`, `grep`, `bash`, `web_fetch`, `web_search`, `ask_user_question`,
  `read_artifact`, with permissions/risk defaults and enable/disable filters.
- Filesystem containment via lexical normalization + canonical authorization,
  symlink-safe lstat walking for glob/grep, bounded reads/writes/edits, safe
  parent directory creation, single/multi-edit patching, and artifact spill/
  retrieval for large files.
- Guarded one-shot `/bin/sh -c` shell tool with clean explicit environment,
  workspace directory containment, timeout/cancellation, process-tree cleanup,
  sandbox wrapping, and bounded stdout/stderr.
- Web policy/transport seam (`web-transport`, function transport, curl
  fallback), URL/domain/private-host/sandbox checks, bounded redirects/bytes/
  timeouts, untrusted-content wrapping, Profile v2 `:web` config, and explicit
  Tavily env-credential or injected search backend.
- Control-host question hook roundtrip for `ask_user_question` (answer,
  timeout, cancellation) and `read_artifact` retrieval from the runtime content
  store.
- `:ailh-builtins-m20` FiveAM suite (179 checks) covering FS escape/
  symlink/edit/glob/grep/spill, shell policy/timeout/cancel/metrics/audit,
  web config/policy/redirect/bounds/curl fallback/search, question roundtrip/
  timeout/cancel, built-in filtering, and deterministic quant reference over
  mock MCP market/news + web transport + shell calculation + durable replay/
  denial paths.

M20 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 4564 FiveAM checks (4562 passed, 2 opt-in live-provider skips, 0
failures), 6 Emacs ERT tests, CLI smoke, benchmark gate, coverage
23023/36147 lines (63.7%, minimum 40%), and reproducible release/executable
smoke checks.

### M21 — Interactive CLI/TUI, streaming events, cancellation, and approvals (complete, P0)

Type: Interaction/UX. Depends on M19 and M20. Priority: P0.

Goal: make the terminal experience usable for real tool-driven tasks: live
model streaming, visible tool progress, cancellation, approval/question UI,
permission presets, human slash commands, and a TUI/rich REPL facade over the
same protocol/event stream.

Tasks:

1. **M21.1 Host/protocol live event stream** — extend the control host and
   protocol with incremental assistant-stream chunks, tool lifecycle
   (requested/started/finished/denied/failed), step/turn transitions, usage, and
   status events. Keep bounded ordering/reconnect/resync semantics and a
   versioned, backward-compatible wire contract.
2. **M21.2 Streaming interactive terminal client** — stream assistant output and
   tool progress as events arrive; render status, token/context usage, errors,
   and tool results; support Ctrl-C cooperative cancellation, `--session`
   resume, and non-TTY fallback.
3. **M21.3 Approval, question, and permission controls** — interactive terminal
   approve/deny/show-arguments flow for tool approvals; question answer prompts;
   `--permission-mode` presets (such as `workspace-write` and
   `danger-full-access`), `--approval-policy` (`ask`/`never`), and `--add-dir`.
   Non-interactive runs must fail safely rather than hang.
4. **M21.4 Human commands and slash commands** — plugin-extensible human-command
   registry; initial `/help`, `/session`, `/resume`, `/model`, `/permissions`,
   `/skills`, `/compact`, and `/quit` commands that dispatch without adding
   model messages; persist command lifecycle events.
5. **M21.5 TUI front door** — provide a full-screen TUI facade (input history/
   completion, scrollback, status bar, tool cards, session/permission/model
   selectors, approval prompts) over the same event stream, with the streaming
   line-oriented REPL remaining available for minimal terminals and tests.
6. **M21.6 UX and protocol tests** — fake/mock provider tests for first-token
   streaming, mid-run cancel, approval allow/deny, timeout, reconnect/resync,
   non-interactive policy failure, slash commands, and TUI rendering snapshots
   where practical.

Acceptance verification: `chat`/TUI shows streaming content before run
completion; a tool-approval test blocks until a terminal decision and then
continues; cancellation stops an active tool/run; permission presets and
additional directories change enforcement as selected; slash commands work in
both TUI and non-TUI modes; no hangs in headless/non-interactive execution.

M21 delivered:

- **M21.1 Live events:** control-host hooks now bridge `assistant.delta`,
  `assistant.tool-call-delta`, `assistant.usage`, `assistant.stream-finished`,
  `assistant.block`, `turn.started/finished`, `step.started/finished`,
  `tool.requested/started/finished/denied/failed`, and run status events; run
  summaries include usage; capabilities advertise the additive live/interactive
  features without breaking protocol v1.
- **M21.2 Streaming client:** `run`/`chat` use an async event loop that renders
  streamed assistant text, tool cards/progress/results, usage/step/turn/status
  lines, errors, and cancellation; SBCL SIGINT sets a cooperative cancel flag;
  operations fail-safe non-interactively; `--stream`/`--no-stream` and
  `--session` resume work.
- **M21.3 Approvals/permissions:** terminal approve/deny prompts show tool,
  arguments, risk, and permission context; questions prompt for answers;
  `--permission-mode`, `--approval-policy`, and repeatable `--add-dir` rebuild
  validated runtime config; non-interactive approval auto-denies, questions
  auto-answer with a notice, and host timeouts fail closed.
- **M21.4 Human commands:** plugin-extensible registry in the control plane;
  default `/help`, `/session`, `/resume`, `/model`, `/permissions`, `/skills`,
  `/compact`, and `/quit` commands; dispatch emits lifecycle events and appends
  durable `:human-command` extension events without adding model messages.
- **M21.5 TUI facade:** full-screen ANSI alternate-screen facade with
  scrollback, status bar, tool cards, history/completion helpers, selectors via
  slash commands, and approval/question prompts; line-oriented streaming REPL
  remains for non-TTY/minimal terminals.
- **M21.6 Tests:** `:ailh-cli-m21` suite (139 checks) covers live event
  ordering/usage/tool lifecycle, cancellation, approvals allow/deny/timeout,
  non-interactive fail-safe, permission/add-dir enforcement, slash-command
  persistence and `/resume`, registry extension, and TUI snapshots/completion.

M21 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 4703 FiveAM checks (4701 passed, 2 opt-in live-provider skips, 0
failures), 6 Emacs ERT tests, CLI smoke checks, benchmark gate, coverage gate,
and reproducible release/executable smoke checks.

### M22 — Headless automation, session lifecycle UX, and context visibility (complete, P0/P1)

Type: Productization and automation. Depends on M19 and M21. Priority: P0/P1.

Goal: give scripts and power users a stable machine-readable headless mode and
make durable sessions, context usage, and model selection visible and
controllable without reaching into Lisp objects.

Tasks:

1. **M22.1 Headless JSON/NDJSON event mode** — add a `--json` (or equivalent
   versioned events) mode for `run` with stable event envelopes for turn/step,
   assistant chunks/final message, tool calls/results, approvals, usage, and
   finish; support stdin task (`-`), `--session-id` resume, permission/approval/
   additional-directory flags, and documented exit codes.
2. **M22.2 Session lifecycle UX** — session list/resume picker, fork, export
   transcript (Markdown/JSON) preserving event-log provenance, delete, metadata,
   and title selection; surface projection/search/replay results consistently in
   CLI/TUI.
3. **M22.3 Context and usage visibility** — show token usage/estimate, context
   pressure, compaction state, effective prompt sections/workspace instruction
   sources, and manual/automatic compaction controls (`/compact`, `--compact`);
   keep log-only compaction events and replay behavior intact.
4. **M22.4 Provider and model UX** — effective model/provider diagnostics
   without secrets, runtime model selection/switch (`/model` and CLI flag),
   capability/context-limit display, reasoning-effort fields only where
   concrete adapters support them, and clear validation/error messages for
   profile/config failures.
5. **M22.5 File references and text attachments** — initial workspace file
   reference completion and bounded text attachment ingestion in the terminal
   client; binary/image attachments remain M25.

Acceptance verification: a script can consume versioned NDJSON events and
resume a session by id; a session can be forked/exported/replayed without losing
events; `/compact` and context pressure produce observable events and replay;
model switching takes effect on the next model request; existing CLI commands
and exit codes remain compatible.

M22 delivered:

- **M22.1 NDJSON headless mode:** `run --json` emits
  `ailisp-harness.run.event` v1 envelopes (`schema`, `version`, `type`,
  `sequence`, `run_id`, snake_case `data`) for assistant deltas/usage, turn/
  step/tool lifecycle, approvals, `attachment.ingested`, `agent.compacted`,
  and `run.finished` (final message + usage); `cli.error` envelopes preserve
  exit codes; `run -` reads bounded stdin; `--session-id` aliases `--session`;
  schema/exit codes documented in `docs/json-events.md`.
- **M22.2 Session lifecycle UX:** session summaries/detail include title and
  lineage; `sessions update`, `fork` (cut sequence + lineage), `export`
  (`ailisp-harness.session.transcript` v1 JSON or Markdown with event-log
  provenance and optional `--output`), `replay`, and numbered `sessions pick`/
  `chat --pick-session`; metadata merge/rematerialization preserves events;
  control protocol adds `:session/update`, `:session/fork`,
  `:session/export`, `:session/replay` and additive capabilities.
- **M22.3 Context/usage visibility:** `agent-context-report` generic and
  `context [SESSION-ID]`/`/context` show model/context budget, estimated
  tokens, pressure, usage anchors, compaction policy/state/count, prompt
  sections/digest, and workspace instruction sources with optional prompt/
  instruction content; `--compact` and `/compact` emit `agent.compacted` while
  preserving log-only compaction events/replay; automatic compaction unchanged.
- **M22.4 Provider/model UX:** `model [PROVIDER-ID]` and `/model` output safe
  provider summaries, credential availability, capability catalog/context
  limits, and reasoning effort; profile/provider `:model-capabilities`
  normalizes plists/strings to `model-capability`; OpenAI-compatible accepts
  validated `:reasoning-effort` (`:low`/`:medium`/`:high`) in config, request
  body, and summary while DeepSeek rejects it with a clear config error;
  generic providers get safe default report methods.
- **M22.5 Text attachments and completion:** repeatable `--attach` and inline
  `@path` bounded UTF-8 ingestion (max 4 files, 64 KiB each, 128 KiB total,
  canonical workspace/additional-root containment, binary/NUL/invalid-UTF-8
  rejection, deduplication), annotated prompt blocks, `attachment.ingested`
  events, and deterministic hidden-filtered `@` completion wired into TUI
  completion helpers.
- **Tests:** `:ailh-cli-m22` (133 checks) covers NDJSON
  streaming/stdin/errors, session-id resume/replay, fork/export/update/picker,
  context/model/slash visibility, reasoning-effort/config validation, control
  methods/agent context, and attachment bounds/completion/events.

M22 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 4836 FiveAM checks (4834 passed, 2 opt-in live-provider skips, 0
failures), 6 Emacs ERT tests, CLI smoke checks, benchmark gate, coverage gate,
and reproducible release/executable smoke checks.

### M23 — Orchestration productization (complete, P1)

Type: Capability/UX. Depends on M19, M20, and M21. Priority: P1.

Goal: expose the already-built M6/M15 orchestration capabilities as ordinary
model tools and user-visible controls instead of Lisp-only APIs.

Tasks:

1. **M23.1 Skills catalog and lazy loading** — layered skill discovery from
   profile/workspace/user paths, durable catalog prompt injection, `skill` tool
   lazy loading, `/skill` command, cache invalidation/reload.
2. **M23.2 Planning, tasks, and goals** — expose `todo_write`, plan mode/
   `exit_plan_mode`, session goals, task DAG tools (`task_create`,
   `task_update`, `task_query`), and job list/status/run tools through the
   assembled runtime with durable projections.
3. **M23.3 Subagent and team tools** — expose local spawn/fork/managed subagent
   tools, list/wait/message/interrupt controls, capacity/depth limits, durable
   child sessions, and team task-board tools; surface status and cancellation in
   CLI/TUI.
4. **M23.4 Workflow productization** — expose workflow definitions/runs/resume
   through profile/files/tools/CLI where appropriate, including structured
   outputs, approval/cancellation, and durable run/step events; keep sequential
   execution semantics explicit.
5. **M23.5 Orchestration visibility and tests** — render active plan/todos/
   tasks/jobs/subagents in TUI status and session projections; add deterministic
   tests for skill selection, task dependencies/CAS, job runs, workflow resume,
   subagent fork/messaging/cancel, and durable replay.

Acceptance verification: in one `chat`/TUI session an agent can load a skill,
update a plan/task DAG, spawn and wait for a bounded subagent, run a due job,
and resume a durable workflow; all actions are visible in projections/events and
replay deterministically; orchestration remains behind explicit tools/policies.

M23 delivered:

- **M23.1 Layered skills + lazy loading:** runtime builds ordered skill layers
  (user `$XDG_CONFIG_HOME/ailisp-harness/skills`, fallback `~/.config`, workspace, project, profile
  `:skill-directories`), injects a durable skill-catalog instruction into
  agent sessions only when skills exist, registers the lazy `skill` tool and
  `skills list/reload` CLI plus `/skill` slash commands, and invalidates/reloads
  catalog visibility without restarting the runtime.
- **M23.2 Planning, goals, tasks, and jobs:** `src/orchestration/product.lisp`
  registers `todo_write`, `plan_enter`, `exit_plan_mode`,
  `goal_get/set/continue/complete/cancel`, `task_create/update/query`, and
  `job_list/status/run/run_due` over durable session extension events; runtime
  job templates (`runtime-register-job`) are synced into per-session job
  managers; CLI/slash projections (`orchestration`, `/plan`, `/todos`,
  `/goal`, `/tasks`, `/jobs`) render the same durable state.
- **M23.3 Bounded subagents:** `subagent_spawn/fork/list/status/wait/message/cancel/interrupt` tools reuse the delegated agent/tool/sandbox pipeline,
  enforce runtime `:subagent-max-active`/`:subagent-max-depth`, support optional
  file-backed child session storage (`:subagent-session-directory`), append
  parent-visible `:subagent` events, and expose `/subagents` list/cancel/
  interrupt plus control methods.
- **M23.4 Workflow productization:** safe `workflows/<id>/workflow.sexp`
  descriptors load from workspace/user/`:workflow-directories` (later
  directories override earlier) with sequential steps, skill injection,
  structured outputs, and durable run/step events; `workflow_list/status/run/resume` tools, `workflows list/run/resume/status` CLI, `/workflow`, and
  control methods share `run-orchestration-workflow`/
  `resume-orchestration-workflow`; cancellation after a step and durable resume
  replay deterministically.
- **M23.5 Visibility and tests:** control host adds `:orchestration` to session
  projections/detail, adds orchestration report to snapshot/capabilities/
  methods, emits `:orchestration.updated` NDJSON/control events, and TUI status
  renders plan/goal/todos/tasks/jobs/workflows/subagents. New FiveAM suite
  `:ailh-orchestration-m23` (238 checks) covers the acceptance flow and
  durable replay end to end.

M23 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 5074 FiveAM checks (5072 passed, 2 opt-in live-provider skips, 0
failures), 6 Emacs ERT tests, CLI smoke checks, benchmark gate, coverage gate,
and reproducible release/executable smoke checks. Known M23 limits: orchestration
tools are medium risk without approval prompts (underlying fs/shell tools keep
their own approvals/sandbox); workflows are sequential and descriptor files
cannot encode Lisp output parsers; job schedules are caller-ticked in memory;
goals/plan mode are advisory; subagent child sessions default to memory unless
configured; team collaboration is parent-child/task-DAG based without a separate
agent chat bus.

### M24 — Plugin/profile management, bundles/patches, and distribution UX (complete, P1)

Type: Ecosystem/operations. Depends on M14 and M19. Priority: P1.

Goal: bring the plugin-kernel capability to a user-installable workflow and
make profile composition reproducible, inspectable, and shareable.

Tasks:

1. **M24.1 Layered profiles, bundles, and patches** — ordered safe layers
   (shipped defaults, user profile, explicit patch overlay), `--dump-config`,
   `--dump-config-schema`, `--dump-default-config`, and shipped `tui`/
   `headless`/`serve` compositions. Keep S-expression safety and no raw secrets.
2. **M24.2 Local plugin management CLI** — `plugin list/add/remove/why/doctor`
   for local path/ASDF system plugins and profile directories, manifest and
   dependency validation, activation/unload diagnostics, and clear errors when
   a plugin cannot load. Package-manager integration is optional and isolated.
3. **M24.3 Default pluggable bundles** — package built-in tools, MCP/LSP
   managers, context/prompt services, skills, and UI adapters as default bundles
   that can be disabled/replaced through profiles without putting capability
   knowledge into the kernel.
4. **M24.4 Reload and health diagnostics** — plugin/server health reporting,
   manual reload/restart, and optional watched reload where safe; transactional
   replacement semantics and rollback diagnostics remain authoritative.
5. **M24.5 Distribution and CI hardening** — installation/upgrade instructions,
   standalone executable/archive smoke tests, profile/config migration notes,
   documented runtime dependencies, and a checked-in CI workflow mirroring
   `scripts/check.sh`.

Acceptance verification: a user can install/list/remove a local plugin through
the CLI, compose a profile with an overlay patch, dump the effective config and
schema, and see plugin/MCP/context contributions in diagnostics; bundled
defaults can be disabled without breaking kernel isolation; CI and release
checks pass reproducibly.

M24 delivered:

- **M24.1 Layered profiles/compositions/patches:** new `ailh-management`
  system composes ordered safe layers (shipped defaults, `headless`/`tui`/`serve`
  compositions, `:extends` profile chains, profile `:patches`, repeatable CLI
  `--patch` overlays) with provenance priorities, `:context`/`:web` deep merge,
  replace semantics elsewhere, cycle/depth/unsafe-file checks, effective config
  plus layers dump (`--dump-config`), default dump, and profile/runtime/bundle
  schema (`--dump-config-schema`) with raw secrets still rejected.
- **M24.2 Local plugin management:** `plugin-store` (`$XDG_DATA_HOME/ailisp-harness/plugins/`, fallback `~/.local/share`
  default, profile `:plugin-directory`/`:plugin-directories`, CLI
  `--plugin-dir`) supports transactional directory/manifest installs
  (`plugin-install`, `plugin-install-system`), safe removal, descriptor/duplicate
  discovery, `plugin list/add/remove/why/doctor/reload/restart` CLI with
  `--force`/`--system`/`--id`/`--factory`, kernel transactional replace/restart,
  and clear diagnostics for missing ASDF systems/factories/dependencies.
- **M24.3 Default bundles:** runtime config `:bundles`/`:disabled-bundles`
  default to `(:builtin-tools :workspace-instructions :orchestration :mcp :lsp)`, gate built-in tool registration, workspace instructions, skill/
  workflow/subagent/orchestration runtime tools, and MCP/LSP managers, and
  report enabled/disabled definitions through `runtime-bundle-report` and
  diagnostics/effective config.
- **M24.4 Health/reload:** `runtime-reload-mcp`/`runtime-reload-lsp` remove old
  tools, close/replace managers, reapply filters, roll back on failure, and
  return `:bundle-disabled` when gated; `runtime-reload-skills`/`runtime-reload-all`,
  combined `management-health-report` (runtime/MCP/LSP/tools, kernel/plugin
  state, plugin doctor, composition, bundles, issues), CLI `health [--json]` and
  `reload [all|skills|mcp|lsp]`, and text formatters/degraded diagnostics.
- **M24.5 Distribution/CI:** `.github/workflows/check.yml` checks in a CI job
  mirroring `scripts/check.sh` with Quicklisp/FiveAM setup and artifact upload;
  `scripts/build-release.sh` derives version metadata from `VERSION` and commit
  metadata from `git describe --tags --always --dirty`; installation/upgrade/
  profile/plugin notes and limitations documented in README/user guide.
- New FiveAM suite `:ailh-management-m24` (200 checks) covers layered
  composition/patches/compositions/dumps/schema, bundle gating/reporting, plugin
  store/CLI/reload/restart, mock MCP/LSP/skill reload, health/degraded reports,
  and diagnostics/JSON output.

M24 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 5274 FiveAM checks (5272 passed, 2 opt-in live-provider skips, 0
failures), 6 Emacs ERT tests, CLI smoke checks, benchmark gate, coverage gate,
and reproducible release/executable smoke checks. Known M24 limits: plugin store
is local copy/manifest based without package manager/marketplace/watched reload;
ASDF/factory inspection depends on the current image; transactional reload
cannot undo arbitrary plugin side effects; only `:context`/`:web` deep-merge;
MCP/LSP reload restarts managers without prompt-section retirement; CI workflow
requires network Quicklisp setup and has not run on a hosted runner yet.

### M25 — External protocols, attachments, and advanced execution (complete; M25.1–M25.5, P2)

Type: Ecosystem/multimodal. Depends on M21 and M22. Priority: P2.

Goal: fill non-blocking parity capabilities after the terminal workflow is
solid; keep the kernel and core agent loop independent of these adapters.

Tasks:

1. **M25.1 External protocol adapters (complete)** — ACP stdio server, SDK JSON-RPC stdio
   endpoint, and optional Web Remote API built as clients/adapters over the M16
   control protocol; add smoke tests against a minimal client.
2. **M25.2 Multimodal attachments (complete)** — user-side image/file content blocks,
   attachment storage/bounds, `read_image`, and provider adapter support where
   the wire API permits it.
3. **M25.3 Advanced execution (complete)** — persistent terminal/PTY tools, PTC-style
   `run_code` in a sandboxed execution boundary, browser/computer-use adapters
   and worktree enter/exit tools; all reuse M20 permissions/sandbox/audit.
4. **M25.4 Advanced LSP/MCP capabilities (complete)** — LSP document
   synchronization and edit/format/rename/code-action tools; MCP prompt
   templates, elicitation, resource subscriptions, sampling, OAuth/remote
   authorization, and MCP roots where the protocol and security model justify
   them.
5. **M25.5 Provider/session ecosystem extensions (complete)** — model
   fallback/routing, richer provider capability catalogs, single-user remote
   control clients (not multi-user server deployment), and optional telemetry
   extensions beyond log-only OTLP.

Acceptance verification: each adapter is independently testable without
changing the kernel or default TUI path; attachments and advanced tools remain
subject to the same permission/approval/sandbox/audit pipeline; enabling none of
M25 leaves M19–M24 functional and tested.

M25.1 delivered:

- **JSON-RPC 2.0 foundation:** new `ailh-protocols` system with safe
  JSON/control wire conversion (`json-to-protocol-data`, `protocol-data-to-json`),
  JSON-RPC request/notification/response codec, standard error mapping
  (`-32700`/`-32600`/`-32601`/`-32602`/`-32603` plus control-code mapping to
  `-32004`/`-32001`/`-32000`), minimal line-oriented `json-rpc-client`, and
  `control-adapter` that calls the M16 control host with its auth token.
- **ACP stdio server (`src/protocols/acp.lisp`):** `initialize` capability
  advertisement, `session/new` (creates control session + streaming agent from
  adapter/provider/model defaults), `session/load` (resumes durable session and
  replays user/assistant text), `session/prompt` (text content blocks only;
  async control run translated into `session/update` notifications for assistant/
  reasoning chunks, tool calls/updates, and final stop reason), `session/cancel`
  notification/request cancellation via control `:agent/cancel`, and approval
  bridging via `session/request_permission` -> control `:approval/decide`.
  Non-empty `mcpServers` are rejected with profile guidance; interactive
  questions are answered with an unsupported notice.
- **SDK JSON-RPC stdio endpoint (`src/protocols/sdk.lisp`):** `initialize`,
  `ping`, `shutdown`, `control/call` (method + params), direct dispatch of
  advertised control methods, incremental JSON lines, parse-error continuation,
  and JSON-RPC error responses with control error data.
- **CLI/control integration:** `serve [control|acp|sdk]` (control mode retains
  existing token requirement; ACP/SDK stdio are local-trust adapters using
  internal host token), optional `:streaming-p` on control `:agent/create`, and
  no changes to kernel/runtime default paths.
- **Smoke tests:** new `:ailh-protocols-m25` suite covers codec/error
  mapping/minimal client, SDK endpoint and `serve sdk` CLI, ACP initialize/
  session/prompt streaming/load replay/errors, cancellation, approval bridging,
  and `serve acp` CLI against the deterministic runtime provider/MCP test
  harness.

M25.1 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 5352 FiveAM checks (5350 passed, 2 opt-in live-provider skips, 0
failures; `:ailh-protocols-m25` adds 78 checks), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage gate, and reproducible
release/executable smoke checks. Known M25.1 limits:
stdio-only local-trust adapters; optional Web Remote API is not implemented;
ACP supports text prompts and permission approval bridging only (no images/
resource links, no ACP-managed MCP servers, no interactive question mapping);
`cwd` is recorded but runtime workspace remains profile-defined; SDK endpoint
has no HTTP/TLS transport or per-call authorization beyond the internal token.

M25.2 delivered:

- **Attachment subsystem (`src/session/attachments/`, later moved to
  `ailh-content` in `src/content/` and the temporary `ailh-attachments` alias
  removed in ADR-0138):** base64/digest helpers, PNG/JPEG/GIF/WebP media sniffing,
  immutable `attachment` records (`attachment://id` locators), bounded
  memory-/file-backed `attachment-store` (defaults 8 files, 2 MiB/image,
  1 MiB/file, 4 MiB total; dedup/limits/persistence), and
  `attachment-to-image-block`/`file-block` adapters embedding bounded base64
  `:data` by default.
- **Content model/providers:** optional non-empty base64 `:data` on image/file
  blocks; user messages accept ordered text/image/file blocks; session snapshots,
  recorded/fake providers, and request digests preserve data when present;
  DeepSeek user payloads encode text/image/document with base64 or URL source;
  OpenAI-compatible user payloads encode `text`/`image_url`/`file` (data URI or
  textual file fallback). Existing text-only payloads and assistant blocks stay
  compatible.
- **Runtime/tools/config:** profile/runtime `:attachment-directory`,
  `:attachment-max-files`, `:attachment-max-image-bytes`,
  `:attachment-max-file-bytes`, `:attachment-max-total-bytes`; runtime
  `:attachment-store` injection, `runtime-attachment-store`, shared store with
  built-in tools, effective-config/schema/diagnostics `:attachments`; guarded
  built-in `read_image` (low risk, read roots, no approval, workspace/symlink
  containment, image validation, bounded ingestion, JSON descriptor metadata)
  through the standard permission/audit pipeline.
- **CLI/control:** repeatable `--image`/`--file` for `run`/`chat` with
  workspace-contained ingestion, extended `attachment.ingested` event data
  (kind/media-type/attachment-id/locator), and user content blocks (chat media
  clears after the next prompt); `--attach` retains M22 UTF-8 text semantics.
  Control `:agent/prompt` accepts optional safe `:content-blocks` wire plists and
  host prompt helpers accept block objects (empty prompt allowed with blocks).
- **Tests:** new `:ailh-multimodal-m25` suite (164 checks) covers
  base64/media sniffing, store dedup/bounds/persistence, block/model/session
  roundtrips, DeepSeek/OpenAI payloads, CLI `--image`/`--file` (run and chat),
  control content blocks, and guarded `read_image` behavior.

M25.2 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 5520 FiveAM checks (5518 passed, 2 opt-in live-provider skips, 0
failures; `:ailh-multimodal-m25` adds 164 checks), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage gate, and reproducible
release/executable smoke checks. Known M25.2 limits: bounded local base64/file
payloads (PNG/JPEG/GIF/WebP only, no SVG/OCR/eviction), inline `:data` duplicated
in content blocks/session snapshots (~4/3 inflation), `read_image` returns
metadata/locator not a model-visible image block, CLI media options apply to
`run`/next `chat` prompt while `--attach` stays text-only, ACP prompts remain
text-only, OpenAI file blocks without data become text placeholders, and control
wire inline data is limited by the control string bound.

M25.3 delivered:

- **Execution system (`src/tools/execution-adapters/`):** new `ailh-execution-adapters` system
  with validated terminal/run_code/worktree configs and executable discovery,
  persistent PTY/pipe terminal manager, git worktree manager with per-agent
  active workspace state, browser/computer-use adapter protocols with fail-closed
  defaults and function adapters, and the `advanced-execution` facade/report.
- **Built-in tools (`src/control/builtins/advanced.lisp`):** `terminal_open`,
  `terminal_send`, `terminal_read`, `terminal_close`, `terminal_list`, `run_code`,
  `browser`, `computer`, `worktree_create`, `worktree_enter`, `worktree_exit`,
  `worktree_list`, `worktree_remove`; high-risk approvals, permission allowlists,
  fail-closed sandbox wrapping, cancellation/timeout, audit events, and spill
  projection reused through the standard tool pipeline.
- **run_code boundary:** configured external languages (default shell, external
  SBCL with explicit core, Python/Node when available), transient workspace
  script cleanup, explicit argv `:arguments`, source/output/timeout limits, and
  no evaluation in the host Lisp image.
- **Runtime/workspace wiring:** `:terminal`/`:run-code`/`:worktrees` profile keys,
  runtime `:execution`/adapter injection, `runtime-execution` and `:execution`
  diagnostics/effective config, active worktree resolution for filesystem/image/
  bash/terminal/run_code tools, runtime-close cleanup, and Seatbelt `/dev/null`
  write allowance for git.
- **Tests:** new `:ailh-execution-adapters-m25` suite (173 checks) covers config/
  schema/wiring, terminal pipe/PTY state/bounds/policy/audit, run_code languages/
  bounds/approval/sandbox/timeout/cleanup, browser/computer adapters/network
  policy/audit, worktree lifecycle/symlink rejection/approval, and output spill.

M25.3 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 5693 FiveAM checks (5691 passed, 2 opt-in live-provider skips, 0
failures; `:ailh-execution-adapters-m25` adds 173 checks), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage gate, and reproducible
release/executable smoke checks. Known M25.3 limits: terminal capture is
text-only without emulation and shared per runtime; PTY is SBCL/POSIX-only;
run_code depends on external interpreters and has no live tool-callback bridge;
browser/computer-use adapters default disabled and require trusted injection
(no bundled browser/OS driver; adapter code runs outside the sandbox); worktrees
require git, track only current-runtime entries, do not migrate config/hooks/
instructions, and create/remove require high-risk approval.

M25.4 delivered:

- **MCP authorization (`mcp-auth.lisp`):** validated HTTP-only `:authorization`
  configs for env bearer, OAuth client-credentials, and refresh-token grants
  (env secret references, token URL validation, cached expiry/mutex, one 401
  retry, redacted descriptions/errors, raw Authorization conflict rejection).
- **MCP client/manager:** configured roots with `roots/list` and list-changed
  notifications; prompt list/get APIs and manager prompt tools; resource
  subscribe/unsubscribe, bounded notification queue/polling and manager tools;
  stdio server-initiated ping/roots/elicitation/sampling handling with opt-in
  capabilities, schema/content bounds, execution-context question hook
  integration, typed JSON-RPC errors, and fail-closed HTTP behavior; runtime
  provider-backed sampling handler with profile provider/model wiring and reload
  preservation; new profile keys/effective config/schema/diagnostics.
- **LSP client/edit/manager:** open-document tracking and `didOpen`/`didChange`/
  `didClose`/sync; formatting, rename, code actions and executeCommand methods;
  UTF-16 position conversion/surrogate handling; WorkspaceEdit parsing and
  version/overlap/bounds checks; guarded write application rejecting file
  operations; 9 new guarded tools (5 navigation + 9 = 14 total) with approval
  and read/write roots for apply tools; server `workspace/applyEdit` handler
  opt-in (`applied:false` default); reload removes all 14 LSP tools; diagnostics
  expose open documents; new conditions and exports.
- **Tests:** deterministic mock MCP/LSP advanced behaviors and FiveAM suite
  `:ailh-integrations-m25` (183 checks).

M25.4 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 5876 FiveAM checks (5874 passed, 2 opt-in live-provider skips, 0
failures; `:ailh-integrations-m25` adds 183 checks), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage gate, and reproducible
release/executable smoke checks. Known M25.4 limits: MCP HTTP server-initiated
callbacks fail closed; notifications are captured while reading or via
ping-poll; OAuth supports configured token endpoints only (no browser
authorization-code/PKCE, discovery, or persistent storage); sampling is opt-in
text-only; elicitation requires a question hook/handler for acceptance and flat
primitive schemas; LSP remains stdio/UTF-16-only without push diagnostics,
completion, or workspace file operations; server-initiated `workspace/applyEdit`
requires an explicit authorized handler.

M25.5 delivered:

- **Provider capability catalog:** new advisory model capability flags,
  `model-capability-feature-p`/`model-capability-features`/`model-capability-plist`,
  `provider-adapter-features`, and `provider-capability-catalog`; runtime model
  report `:provider-catalog`, CLI `model` extended output, config normalization.
- **Model routing/fallback:** `model-route-target`/`routing-provider`,
  `:model-routes` profile configs installed after providers, ordered targets
  with model overrides/feature requirements/`:fallback-on`, complete/stream/
  stream-v2 setup fallback, attempt records, redacted diagnostics, route
  summaries/default model derivation, and typed `invalid-model-route` errors.
- **Remote control client:** `control-client` stream/socket clients, typed
  remote/transport errors, request/call/ping/capabilities/snapshot/follow
  helpers, loopback socket connect timeout, CLI `serve socket` and `remote`
  commands with safe params file and mapped exit codes.
- **OTLP traces/metrics:** deterministic trace/metric payload builders,
  `session-telemetry-summary`, trace/metric exporters with derived/explicit
  endpoints, CLI `export otlp --signal`, and docs/error-code updates.
- **Tests:** new `:ailh-ecosystem-m25` suite (287 checks).

M25.5 completion verification: `./scripts/check.sh` passes with zero compiler
warnings, 6163 FiveAM checks (6161 passed, 2 opt-in live-provider skips, 0
failures; `:ailh-ecosystem-m25` adds 287 checks), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage gate, and reproducible
release/executable smoke checks. Known M25.5 limits: routing is sequential and
non-nested, feature gating depends on advisory capability catalogs, streaming
fallback covers setup only, remote clients are single-user loopback clients
without TLS/multi-user auth, and OTLP trace/metric export is synchronous JSON
without generic tool spans/protobuf/async retry.

## Productization wrap-up: E2E acceptance, performance/stability baseline, and user docs (complete)

- **E2E acceptance:** `t/product-acceptance-tests.lisp`
  (`:ailh-acceptance`, 66 checks) and `scripts/check-acceptance.sh`
  cover a real CLI subprocess, local real HTTP OpenAI-compatible SSE provider,
  built-in tools, durable session lifecycle/resume, interactive approval with
  `bash`, profile MCP stdio tool loop, and OTLP HTTP traces/metrics export.
  `docs/acceptance.md` records the scenario matrix and manual acceptance
  checklist (including a US-equity quant-analysis workflow and honest
  data-source limitations).
- **Performance/stability baseline:** `scripts/benchmark.lisp` extends the
  synthetic session workload with deterministic agent-loop, runtime
  assembly/idempotent teardown, file-backed persistence/reopen, and OTLP
  trace/metric workloads with invariant/digest gates; timings remain
  informational. Baseline and methodology are recorded in
  `docs/performance.md`; `scripts/check.sh` runs the gate.
- **Docs productization:** README, `docs/user-guide.md`, `docs/observability.md`,
  `docs/architecture.md`, release notes, and roadmap link the acceptance and
  performance guides and document current limitations.
- **Optional live acceptance template:** `examples/profiles/live-acceptance-deepseek.sexp.example`
  and `examples/profiles/live-acceptance-openai.sexp.example` plus
  `scripts/check-live-acceptance.sh` and `scripts/live-acceptance-verify.lisp`
  provide an explicit opt-in (`AILISP_HARNESS_LIVE_E2E=1`) real-provider +
  user-market-data-MCP flow with dry-run preflight, prominent token/cost
  warning, `:DEFAULT-MAX-TOKENS 512`/`--max-turns 4` caps, clean SKIP behavior
  when gates are missing, optional user-configured token price cost estimation
  (local estimate, not a provider invoice), and post-run NDJSON/session/MCP
  result verification. Deterministic `:ailh-live-acceptance` coverage
  (95 checks) runs in
  the full suite and exercises templates, skip gates, dry-run cost warnings,
  provider mismatch, optional user-configured token price validation/cost
  estimation, and local mock provider+MCP orchestration.
- **Optional market-data MCP health/example:** `examples/profiles/market-mcp.sexp.example`
  and `examples/market-data-mcp/market-data-mcp-wrapper.sh.example` provide a
  secret-free local wrapper pattern (env/keychain) for a user-installed market
  MCP server; `scripts/check-market-mcp.sh`/`scripts/market-mcp-health.lisp`
  diagnose server readiness and allow/deny tool filtering without any LLM call,
  optionally execute one tool through the guarded permission/approval/sandbox
  pipeline, and print one-line truncated result diagnostics. Deterministic
  `:ailh-market-mcp` coverage (88 checks) runs in the full suite.

Verification: `./scripts/check.sh` passes with zero compiler warnings, 6412
FiveAM checks (6410 pass, 2 opt-in live-provider skips, 0 failures; acceptance
66 checks + live-template 95 checks + market-MCP 88 checks), 6 Emacs ERT tests,
CLI smoke, benchmark/stability, coverage, and reproducible release smoke checks.

## Architecture modernization program (post-M25.5)

This program translates the RFC gap analysis into bounded, dependency-ordered
milestones. P0 milestones are behavior-preserving architecture hardening and
must complete before new product features are layered on top. P1 milestones
close the core RFC runtime/security/persistence contracts. P2 milestones build
longer-term RFC subsystems once the foundations are stable.

### Dependency order

```text
M26 (shared IR)
  |
  +--> M27 (shared JSON/transport)
  |      |
  |      +--> M28 (config schema)
  |      +--> M31 (Model Gateway)
  |      +--> M32 (execution/security)
  |
  +--> M30 (events/platform) [complete]
  |
  +--> M29 (services/control/CLI)
         |
         +--> M33 (persistence/recovery)
         |      |
         |      +--> M34 (agent/plugin lifecycle)
         |      +--> M35 (orchestration/workflow)
         |      +--> M36 (memory)
         |      +--> M39 (identity/governance)
         |
         +--> M37 (DSL)
         +--> M38 (evaluation/simulation/workbench)
         +--> M40 (image lifecycle/deployment/HA)
```

### M26 — Shared model/tool IR and dependency inversion (complete)

Priority: P0. Depends on: none.

Tasks:

- [x] Introduce `ailh-ir` for model/tool schema objects and their base
  conditions.
- [x] Move `tool-call`, `tool-parameter`, `tool-definition`, constructors,
  accessors, and validation conditions to the shared IR package.
- [x] Make `ailh-tools` re-export the IR API for compatibility and keep
  tool execution-specific types in tools (compatibility re-export later
  removed in ADR-0138; `ailh-tools` now imports `ailh-ir` directly).
- [x] Change `ailh-llm` (and concrete providers) to depend on the IR
  layer instead of `ailh-tools`.
- [x] Add an architecture dependency test asserting the one-way system graph
  and updated package boundaries.

Exit criteria: no `llm -> tools` or `providers -> tools` dependency for model
IR; existing tool/LLM/provider behavior and public symbols remain compatible;
zero compiler warnings; full FiveAM suite passes.

Verification: `ailh-ir` introduced; source moved from
`src/tools/tool-call.lisp` and the class/condition parts of
`src/tools/definition.lisp`; `ailh-llm` and `ailh-providers`
now depend on `ailh-ir`; `:ailh-architecture` covers system
dependency direction and symbol compatibility; full quality gate passes.

### M27 — Shared JSON codec and transport foundation (complete)

Priority: P0. Depends on: M26.

Tasks:

- [x] Extract the canonical JSON parser/encoder from providers into a shared
  low-level codec system and re-export compatibility symbols (provider
  re-exports removed in ADR-0138; canonical owners are `ailh-json` and
  `ailh-transport`).
- [x] Consolidate JSON value/schema conversion and bounded validation helpers
  used by providers, integrations, protocols, CLI, builtins, and observability.
- [x] Move generic JSON-RPC message codec, line framing, Content-Length framing,
  request/response correlation, timeout, cancellation, and bounded I/O into a
  shared transport/RPC layer.
- [x] Extract a shared HTTP transport boundary so provider and builtin web
  clients no longer maintain separate curl invocation/escaping logic.
- [x] Add process runner wrappers with explicit cancellation, timeout, output
  bounds, and process-tree cleanup.

Exit criteria: MCP, LSP, ACP, SDK, control, provider, web, and OTLP code share
the codec/framing/HTTP primitives; existing protocol tests and error semantics
remain compatible.

Verification: `ailh-json` and `ailh-transport` introduced;
`:ailh-json`, `:ailh-transport`, provider/protocol/integration/
builtins/observability/CLI suites and the full quality gate pass; ADR-0080
records the boundaries and temporary compatibility re-exports (removed in ADR-0138).

### M28 — Unified configuration schema and validation (complete)

Priority: P0. Depends on: M27.

Tasks:

- [x] Introduce a declarative configuration schema registry with domain
  registration, defaults, type constraints, normalizers, and effective-value
  dumps.
- [x] Unify profile, runtime, provider, web, execution, MCP, LSP, and
  attachment config validation behind that registry.
- [x] Remove duplicate profile/runtime key lists and validators from CLI,
  management, runtime, and subsystem config modules.
- [x] Document precedence for base profiles, patches, bundles, environment
  overrides, and secret references.

Exit criteria: `--dump-config-schema`, profile loading, runtime assembly, and
effective diagnostics derive from the same schema; invalid configs fail closed;
existing profile v2 files remain readable.

Verification: `ailh-config` introduced with canonical domains and
schema/effective dumps; profile/runtime/provider/web/execution/MCP/LSP/
attachment validation and key constants derive from the registry;
`:ailh-configuration` and architecture boundary tests pass; ADR-0081
and [configuration.md](configuration.md) document design and precedence.

### M29 — Application service layer and control/CLI decomposition (complete)

Priority: P0. Depends on: M26, M27, M28, M30.

Tasks:

- [x] Split `control/host.lisp` into session, agent, approval/question,
  orchestration, management, diagnostics, and transport/protocol services.
- [x] Introduce a single application service facade consumed by control,
  CLI, TUI, Emacs, ACP, SDK, and remote clients.
- [x] Split `cli/cli.lisp` into command registry, argument parsing, command
  handlers, rendering, and session lifecycle modules.
- [x] Replace process-global `*cli-*` dynamic variables with explicit
  `cli-context`/`cli-session` state.
- [x] Remove direct UI-layer access to internal runtime/management/observability
  implementation details.
- [x] Split large integration/orchestration files along domain boundaries
  (`mcp-client`, `lsp-client`, `orchestration/product`, `workflow`,
  `agent/loop`).

Exit criteria: control and CLI become thin transport/UI layers over services;
public CLI/control/protocol behaviors remain backward compatible; focused CLI,
control, Emacs, ACP, and SDK tests pass.

Completion notes: `ailh-services` now owns safe profile composition,
CLI attachment policy, and `application-service` delegates; control domain
services live under `src/control/host-*.lisp`; CLI uses `cli-context` and
`cli-session` with no `*cli-*` globals, and protocols accept `:service` while
preserving `:host` compatibility. MCP/LSP/orchestration/agent files are split
with unchanged package APIs. `:ailh-services` and M29 architecture
boundary checks pass alongside the existing CLI/control/Emacs/ACP/SDK tests.

### M30 — Event registry, versioning, and platform runtime primitives (complete)

Priority: P0. Depends on: M26.

Tasks:

- [x] Replace manual event class/encoder/decoder/projector edits with an event
  registry supporting type metadata, versioning, encoding, decoding, and
  upcasting.
- [x] Consolidate event serialization, projection, telemetry, control, and
  NDJSON mappings behind registered event handlers.
- [x] Abstract clock, deadline, sleeper, cancellation token, scheduler/worker,
  lock, atomic, and process operations behind injectable platform interfaces.
- [x] Migrate core modules away from scattered `sb-thread`, `sb-ext:with-timeout`,
  `sb-posix`, and polling-sleep implementations.
- [x] Add deterministic clock/scheduler fixtures for tests.

Exit criteria: adding an event requires one definition + registration; old
session logs remain readable; core behavior can be tested deterministically
without real sleeps or SBCL-specific call sites.

Verification: `ailh-platform` and `ailh-event-registry` added;
all 23 built-in session event types register descriptors; malformed/legacy/
current-version envelope decoding and v1-compatible encoding are covered;
projection/telemetry/control/NDJSON handlers are registry-driven;
`:ailh-platform` (64 checks), `:ailh-event-registry` (136
checks), and M30 architecture boundary checks pass; ADR-0082 documents the
design and limitations.

### M31 — Model Gateway and observability instrumentation (complete)

Priority: P1. Depends on: M27, M30.

Tasks:

- [x] Add `model-gateway`, `model-request-context`, middleware chain,
  capability validation, request lifecycle, retry/fallback, and token/cost
  accounting.
- [x] Move routing/fallback policy out of provider implementation details while
  keeping provider adapters thin.
- [x] Propagate trace/span/correlation context through gateway, agent, tools,
  MCP/LSP, execution, and session events.
- [x] Add metrics/cost attribution and generic model/tool/execution spans.
- [x] Keep OTLP exporters optional and decouple observability from provider
  transport implementation.

Exit criteria: all model calls go through a gateway with structured context and
observability; existing provider/stream/routing tests remain compatible.

Verification: `ailh-telemetry` was added (correlation context, spans,
metrics, logs, bounded collector, optional exporter protocol);
`ailh-llm` now owns model capability metadata, routing/fallback policy,
and `model-gateway`/`model-request-context` with validation, budget,
telemetry, retry, capability, pricing/accounting, and streaming middleware;
providers originally re-exported moved symbols (removed in ADR-0138) and
remain thin adapters. Agent run/turn/
model/tool spans, tool execution spans/metrics, MCP/LSP request spans,
execution spans, session-event correlation fields (v1-compatible optional
envelope keys), runtime gateway installation, and an optional OTLP telemetry
bridge are covered by `:ailh-m31` (272 checks) and architecture
boundary checks; ADR-0084 records the design.

### M32 — Unified execution backends and security manager (complete)

Priority: P1. Depends on: M27, M30.

Tasks:

- [x] Define `execution-backend`, `execution-request`, `execution-result`,
  `execution-profile`, and generic execute/cancel/status/terminate/health
  operations.
- [x] Introduce an explicit Security Manager/policy-decision interface for
  capability, risk, approval, sandbox, filesystem, network, and process policy.
- [x] Route the tool pipeline through Security Manager and execution backends;
  migrate terminal, `run_code`, browser, worktree, and subprocess execution.
- [x] Add resource limits, backend health/availability, and fail-closed
  behavior; position container and remote workers as future backends.

Exit criteria: decision and execution are separated; no tool or backend grants
itself permissions; existing guarded-tool/security/execution tests pass.

Verification: `ailh-security` provides principal/request/policy-
decision/policy/manager records, restrictive policy combination, obligations,
explanation, and context injection; `ailh-execution-core` provides
profiles, requests/results, backend lifecycle/execute generics with fail-closed
`execute :around`, function backend adapter, execution service routing/health/
close, and context injection. Tools evaluate security decisions in the
pipeline and shared boundary helper (`authorize-tool-operation`), enforce
process timeout/output obligations, and run subprocesses through the
`:local-process` backend/service. Execution routes terminal/browser/computer/
worktree/local-process through registered backends while preserving telemetry;
runtime installs manager/service and reports health. `:ailh-m32` (250
checks) and M32 architecture boundary checks pass; ADR-0085 records the design.

RFC-0006 follow-up (complete): `capability.lisp` implements capability
issue/register/validate/effective/delegate/revoke/expiry lifecycle with
subject/resource/action/constraints and constrained delegation; execution
requests accept capability tokens validated by the execution service.
`ledger.lisp` implements `execution-usage-ledger` with per-backend budgets,
principal/agent attribution, bounded records, portable data round-trips, and
service integration; result metadata and cursor-based feedback sync connect
backend usage to RFC-0005 selection/budget feedback. M32 suite has 382 checks
at that step; ADR-0090 records the design.

RFC-0006 delegation and resource accounting follow-up (complete): capability
delegation evaluates Security Manager `:capability-delegate`/`:capability-grant`
policies with structured denial decisions; capabilities carry revocation
policies (`:prevent-new`/`:cancel-active`/`:terminate-active`) and listener
hooks, and the execution service cancels/terminates active requests through
backend hooks (with `:prevent-new` leaving them running). Ledger reservations
(`execution-usage-ledger-reserve/commit/release`) count pending capacity
against budgets atomically; the service tracks active executions, merges
profile/request `:resource-limits` and signals `resource-limit-exceeded` after
recording usage, while function and local-process backends report wall-clock/
process/output metrics. M32 suite had 467 checks after this step; ADR-0091
records the design.

RFC-0006 remote/container isolation and unified quota enforcement follow-up
(complete): `isolation.lisp` adds RFC isolation/quota plan negotiation
(`prepare-execution-isolation`, `validate-execution-isolation`,
`execution-isolation-unsupported`, `execution-quota-unsupported`) and
backend capability descriptors (`backend-declared-isolation-level`,
`backend-enforces-resource-p`, `backend-supports-isolation-level-p`), while
`service.lisp` attaches plans to backend requests/results and keeps service
enforcement as defense-in-depth. `container.lisp` adds `container-profile`
security validation, abstract driver/lifecycle boundary, container backend
native quotas, request override rejection, and guaranteed cleanup;
`remote.lisp` adds authenticated worker identity/registry/capacity discovery,
versioned message validation with replay/auth/deadline/result integrity checks,
abstract channel boundary, worker backend selection/deduplication, and
cancel/status routing. Matching `:L3` container-sandbox and `:L5`
remote-worker profiles are provided. Concrete Docker/Podman execution and
mTLS/transport/signature implementations remain deferred. M32 suite now has
682 checks; ADR-0092 records the design.

### M33 — Persistence, checkpoints, recovery, and leases (complete)

Priority: P1. Depends on: M30, M29.

Tasks:

- [x] Define state repository, event store, checkpoint store, definition
  snapshot store, outbox/inbox, recovery manager, and runtime lease interfaces.
- [x] Adapt the existing session file/memory backends to the event-store
  interface without breaking session formats.
- [x] Add transactional event/state update seams, idempotency keys, dedup, and
  uncertain-side-effect reconciliation.
- [x] Add startup recovery for unfinished agent runs, tasks, workflows, and
  approvals.
- [x] Provide an optional relational/SQLite/PostgreSQL backend implementation
  plan without making it mandatory for local runs.

Exit criteria: unfinished work can be identified and recovered after restart;
session compatibility and replay behavior remain intact.

Verification: `ailh-persistence` provides optimistic-concurrency state
repositories (memory/file), append-only event stores (memory plus a
session-backend adapter storing standard `:persistence-event` extension events
so existing session formats/replay remain intact), checkpoint and immutable
definition-snapshot stores with schema/hash validation, transactional
outbox/inbox delivery, idempotency records, side-effect reconciliation, runtime
leases with epoch fencing, and a recovery manager with conservative policy,
incomplete-work scanners, checkpoint fallback, recovery events, and no
re-execution of uncertain tool side effects. `commit-state-transition` updates
state, appends events, and enqueues outbox records with rollback on failure;
`application-service-recovery` exposes startup recovery over the application
service's session backend. `:ailh-m33` (337 checks) and M33 architecture
boundary checks pass; the optional relational/SQLite/PostgreSQL plan is in
[persistence-backends.md](./persistence-backends.md); ADR-0086 records the design.

### M34 — Agent runtime and plugin lifecycle completion (complete)

Priority: P1. Depends on: M29, M31, M33.

Tasks:

- [x] Split immutable `agent-definition`, runtime `agent-instance`,
  `agent-run`, and run state; add AgentManager/Registry and scheduler seams.
- [x] Implement pause/resume, checkpointing, recovery, and middleware ordering.
- [x] Extend plugin manifests with schema validation, bundle/version
  compatibility, explicit resolve/install/dispose/health/upgrade/migration
  operations, and versioned service contracts.
- [x] Migrate hardwired runtime capability wiring to plugin/service provider
  registration.

Exit criteria: agent definitions are immutable/versioned; agent runs recover
through persistence; plugin lifecycle is explicit and testable; existing
plugin and agent behavior remains compatible.

Verification: new `ailh-agent-lifecycle` provides immutable/versioned
`agent-definition` with content hash/snapshot round-trip, `agent-registry`
discovery, `agent-instance`/`agent-run` transition tables and history,
ordered middleware chains, scheduler protocol plus synchronous scheduler, and
`agent-manager` orchestration over persistence (definition snapshots, state
records, run events, checkpoints, recovery). Agent loop supports pause checks,
`:initial-turn`, and a paused result; `pause-agent-run`/`resume-agent-run`
continue from checkpoint payloads (messages, next-turn, remaining-turns) and
`checkpoint-agent-run`/`recover-managed-agent-run` round-trip through M33
persistence. Kernel plugin descriptors validate manifest schema, runtime
version range, dependencies, and versioned service contracts; bundle and
compatibility reports gate loading; explicit resolve/install/dispose/health/
migrate/upgrade operations and `plugin-store-upgrade` are testable, with
migration-before-replace upgrade semantics. Runtime capability registry and
`runtime-capability-plugin` replace hardwired wiring for prompts, content/
attachments, security, execution, tools, model gateway, and agent manager,
with context-installed providers and visible effective configuration. Added
`:ailh-m34` (203 checks) and M34 architecture boundary checks (74
checks); existing runtime/kernel/management suites remain compatible. ADR-0087
records the design.

### M35 — Orchestration and workflow core decomposition (complete)

Priority: P1. Depends on: M29, M33, M34.

Tasks:

- [x] Split orchestration into agent registry/descriptor, task graph,
  coordinator, scheduler, message protocol/router, handoff, supervisor,
  budget/deadline, job, and projection modules.
- [x] Implement hierarchical budgets, delegation depth limits, task cancellation
  propagation, and durable supervisor state.
- [x] Introduce workflow activity/step/version model with DAG/branch/parallel
  execution, retry/timeout/compensation, timers/signals, durable approvals, and
  immutable version pinning.
- [x] Move M23 productization wrappers out of `product.lisp` into focused tool
  modules.

Exit criteria: orchestration and workflow APIs are explicit, async-safe, and
recoverable; sequential workflow behavior remains compatible while new control
flow is added behind versioned definitions.

Verification: orchestration is decomposed into explicit modules: `budget.lisp`
(thread-safe hierarchical resource budgets with ancestor propagation,
timeouts, inherited deadlines, and snapshots), `agent-registry.lisp`
(versioned immutable agent descriptors and capability/task discovery),
`message.lisp` (typed orchestration messages and thread-safe
publish/subscribe router with bounded history), `handoff.lisp` (delegation
depth contexts and explicit handoff transitions/projection),
`scheduler.lisp` (policy-ordered priority/FIFO ready-task waves with bounded
concurrency and task-graph execution), `supervisor.lisp` (delegated children,
budget/depth enforcement, cancellation propagation, durable event projection,
and restore), `coordinator.lisp` (task submission, descriptor dispatch,
handoffs, graph execution, transitive task cancellation, root cancellation),
`projection.lisp` (durable orchestration projections), and focused
`product-*-tools.lisp` modules (`product-tools.lisp` reduced to combined
registration/action helpers). Versioned workflow graphs are added in
`workflow-version-definition.lisp` (immutable `workflow-activity` DAGs with
`workflow-version` content hashes/pinning, cycle validation, and
multi-version registry), `workflow-version-events.lisp` (durable events,
projection, approval decisions, and signal delivery),
`workflow-version-activity.lisp` (handler/agent/timer/signal/approval
execution, retry policy, timeout, output parsers, branch conditions), and
`workflow-version-run.lisp` (branch/skip propagation, parallel ready waves,
reverse compensation, budget/cancellation handling, waiting/resume, and
version/hash mismatch enforcement). Existing sequential `workflow` behavior
and APIs remain unchanged. Added `:ailh-m35` (initially 339 checks) and M35
architecture boundary checks (107 checks); ADR-0088 records the design.

RFC convergence follow-up (complete): RFC-0002 added extended multimodal
content blocks and fail-closed provider mapping; RFC-0003 completed the full
task state machine/result/error model and scheduler/recovery integration;
RFC-0005 added agent groups (`group.lisp`), unified coordination strategies
(`coordination-strategy.lisp`, `coordination-strategies.lisp`), result
aggregation/conflict resolution (`result-aggregation.lisp`), and versioned
shared blackboards (`blackboard.lisp`).

RFC-0005 advanced selection and persistent collaboration follow-up (complete):
`selection.lisp` connects coordinator/strategy agent selection to Security
Manager policy evaluation (`:agent-dispatch`) with principal/context metadata,
per-agent `coordination-budget-feedback` limits/usage/load, root budget
pre-charge/usage charging, and `agent-selection-denied`; `coordination-run.lisp`
persists planned/dispatched/finalized run events and restores non-finalized
runs as `:interrupted`/`:recoverable-p`; group snapshots and blackboard
artifact/version histories persist through `:agent-group`/`:blackboard`
extension events with projection/restore across log serialization; tests cover
permission denial, budget/token exhaustion, feedback-driven selection, recovery,
and crash recovery. The M35 suite now has 782 checks; full gate baseline is
9836 FiveAM checks (9834 pass, 2 opt-in live-provider skips).

### M36 — Memory and knowledge subsystem (planned)

Priority: P2. Depends on: M33, M34.

Owner boundary (R6-05): future `ailh-memory` (`src/memory/`, L2 capability) owns
memory models/protocols, scopes/provenance, lifecycle/retention, retrieval, and
backend protocols; it depends on kernel/platform/foundation, content,
persistence, security/LLM/agent/context public protocols and is composed by
runtime/services. See the [Future RFC Module Map](future-module-map.md) for the
full dependency and forbidden-import table.

Tasks:

- [ ] Add an independent `ailh-memory` subsystem with working,
  episodic, semantic, and procedural memory models.
- [ ] Implement scoped memory APIs, provenance, permissions, retention/forget,
  consolidation, hybrid retrieval, and backend protocols.
- [ ] Integrate opt-in memory retrieval with agent context assembly without
  making memory authoritative over instructions or policy.

Exit criteria: memory operations are scoped, traceable, and backend-pluggable;
agent runs can opt into retrieval with token bounds and provenance.

### M37 — Lisp-native DSL and definition versioning (planned)

Priority: P2. Depends on: M26, M28, M34.

Owner boundary (R6-05): existing `ailh-definition-registry` and `ailh-config`
(L1 foundation) own definition descriptors/versioning and schema validation;
future `ailh-dsl` (`src/dsl/`, L3 authoring layer) owns macros, compile-time
validation, expansion introspection, and versioned activation/audit helpers over
public CLOS/registration APIs. Capability modules never import the DSL. See the
[Future RFC Module Map](future-module-map.md).

Tasks:

- [ ] Add `ailh-dsl` declarative macros for agents, tools, workflows,
  models, policies, memory, plugins, and runtimes over existing CLOS APIs.
- [ ] Add compile-time validation, expansion introspection, immutable definition
  versions, registration, activation, and audit hooks.
- [ ] Preserve direct CLOS/Generic Function APIs as first-class alternatives.

Exit criteria: DSL definitions compile to inspectable/versioned objects; invalid
definitions fail at compile/validation time; REPL inspection and dynamic
activation use existing lifecycle guarantees.

### M38 — Evaluation, simulation, and workbench (planned)

Priority: P2. Depends on: M31, M33, M35, M37.

Owner boundary (R6-05): future `ailh-evaluation` (`src/evaluation/`, L3
quality/engineering), `ailh-testing` (`src/testing/`, L4 developer/testing
tooling), and `ailh-devtools` (`src/devtools/`, L4 experience/workbench).
Evaluation consumes public trace/event/provenance records outside exporter core;
testing provides opt-in offline fixtures/scenarios; workbench uses public
`ailh-services`/`ailh-protocols` clients only. See the
[Future RFC Module Map](future-module-map.md).

Tasks:

- [ ] Add evaluation datasets, evaluators, scoring, regression comparison, and
  human feedback on top of trace/event storage.
- [ ] Add a reusable test/simulation DSL with deterministic clocks, simulated
  model/tool/environment providers, fault injection, and contract suites.
- [ ] Build unified workbench read models and commands for REPL/CLI/Emacs:
  trace explorer, agent inspector, definition studio, model playground, tool
  explorer, memory explorer, evaluation console, and runtime console.

Exit criteria: model/prompt/tool/definition changes can be quality-regressed;
simulation and contract tests run offline; workbench operations use public
service/trace APIs rather than internal state.

### M39 — Identity, authorization, and governance (planned)

Priority: P2. Depends on: M32, M33, M35.

Owner boundary (R6-05): existing `ailh-security` (L2) remains the sole
authorization/policy/capability/audit pipeline; future `ailh-identity`
(`src/identity/`, L2) owns identity/authentication/tenant/trust/delegation
records, and future `ailh-governance` (`src/governance/`, L2) owns risk,
governance, policy lifecycle, oversight, and emergency control through security
hooks and durable persistence/workflow approval protocols. Security never
depends on identity/governance; execution adapters never evaluate either. See
the [Future RFC Module Map](future-module-map.md).

Tasks:

- [ ] Add Principal/identity context, capability grants, policy decision,
  delegation constraints, tenant/scope boundaries, and authorization audit.
- [ ] Add risk classification, behavior boundaries, approval workflows,
  policy lifecycle/versioning/simulation/rollback, dual-approval, and emergency
  control.
- [ ] Integrate policy decisions centrally with Security Manager and control
  surfaces; keep single-user local mode as a first-class profile.

Exit criteria: permissions are derived from explicit principals/capabilities;
approvals and policy changes are durable, auditable, and cannot be bypassed by
agent delegation or task splitting.

### M40 — Image lifecycle, deployment operations, and HA (planned)

Priority: P2. Depends on: M33, M34, M39.

Owner boundary (R6-05): future `ailh-image` (`src/image/`, L3 operations/
authoring) owns image lifecycle/identity/manifest/artifact compatibility/hot
update/rollback/state migration; future `ailh-operations` (`src/operations/`,
L3 operations) owns deployment/upgrade/backup/restore/rolling/blue-green,
supervision/readiness/graceful shutdown, worker registration, scheduler recovery
coordination, and explicit HA ownership/failover. Runtime/persistence/platform
and execution/orchestration public protocols remain the reused seams; persistence
owns leases/fencing and optional relational backends; single-node remains the
default. See the [Future RFC Module Map](future-module-map.md).

Tasks:

- [ ] Separate image lifecycle from runtime lifecycle; add Runtime Manager,
  controlled hot update/rollback, and state migration.
- [ ] Add runtime lease/ownership, worker registration, health/readiness,
  graceful shutdown, and scheduler recovery.
- [ ] Add deployment/upgrade/backup/restore/rolling/blue-green primitives and
  optional relational persistence backend.
- [ ] Keep single-node local execution as the default; require explicit
  configuration for multi-node/HA.

Exit criteria: runtime ownership is explicit, restarts/upgrades are controlled,
and data/execution recovery is verifiable without breaking single-node usage.

## Out of scope for now

- Cross-session memory, long-term project management, and personal knowledge
  bases until M36 / RFC-0007 Memory & Knowledge; the early version stays focused
  on session-level chat and keeps Session as the sole business persistence core.
- Advanced RFC-0001–RFC-0006 surface not yet implemented (for example
  per-request tool-choice control, incremental multimodal streaming deltas,
  Anthropic/Gemini adapters, distributed/multi-process coordination runs and
  blackboards, shared/remote execution ledgers and OS-enforced quotas,
  cryptographically signed/remote capabilities, container/remote-worker/GPU
  execution backends, and mandatory SQLite/PostgreSQL persistence); see
  [RFC-0001–RFC-0006 core status](rfc-0001-0006-core-status.md).
- Web UI and Desktop UI (terminal/TUI and protocol adapters come first;
  workbench read models are scheduled in M38).
- Multi-user server deployment until identity/governance and ops foundations
  (M39/M40) are implemented.
- Non-SBCL runtime support guarantees; platform interfaces are abstractions,
  not a portability promise.
- Full plugin marketplace/HMR UI until M34 plugin lifecycle and capability
  distribution foundations are complete.
- Hosted vendor market-data services; deterministic mocks and injectable
  transports remain the default verification path.
