# Architecture History

This document preserves the incremental milestone implementation history
(M0–M35) and the refactoring/hardening execution logs (R1–R6 and post-R6 ADRs)
that were extracted from [Architecture](architecture.md) so the current
architecture document stays focused on stable responsibilities, boundaries,
contracts, and the package map. Current contract definitions for R1-04, R1-06,
R4-06, R5-07, R6-04, and R6-05 remain in
[Architecture contracts](architecture.md#current-contracts-and-conformance).
Decisions live in [Architecture decisions](architecture-decisions.md); task
status and completion records live in the [Roadmap](roadmap.md) and
[Refactoring Roadmap](refactoring-roadmap.md).

## Milestone implementation history (M0–M35)

The notes below are the incremental implementation history from M0 through
M35, retained from the original architecture log. Current architecture and
scope live in [Architecture](architecture.md).

M0 delivered the engineering foundation and minimal plugin kernel. M1 turned the
kernel into a production-ready extension foundation:

- declarative plugin configuration with validation (`config.lisp`);
- structured lifecycle events and observers (`events.lisp`);
- context-injected diagnostics (`diagnostics.lisp`);
- read-only kernel and plugin introspection (`introspection.lisp`);
- plugin descriptors, catalog, and ASDF loading (`loader.lisp`);
- dynamic start, stop, unload, and replace operations (`dynamic.lisp`);
- optional dependencies, version requirements, and aggregated missing-dependency
  reporting (`versions.lisp`, `kernel.lisp`);
- expanded FiveAM suite and `scripts/check.sh` (clean compile + tests).

M2 added a provider-independent LLM layer in `ailh-llm`:

- message, token usage, completion request/response, and stream event models;
- generic-function completion and streaming protocols;
- provider registry resolved through the kernel context;
- deterministic scripted fake provider with call recording;
- canonical provider error hierarchy, HTTP-style status mapping, retry policy
  with exponential backoff, and per-attempt timeout handling;
- context diagnostics integration for retry warnings.

M3 added tools and the agent runtime in separate systems:

- `ailh-tools`: `tool-call`, `tool-parameter`,
  `tool-definition`, argument schema validation, definition registry, and a
  separate `tool-executor` behind `execute-tool-call`;
- `ailh-agent`: `conversation`, `agent`,
  `agent-run-result`, structured `model-step`/`tool-step` trace, and a
  bounded model → tool call → observation turn loop with max-turn protection.

M4 hardened tool execution without changing tool definitions or the LLM
protocol:

- `tool-permission` declarations with canonical filesystem read/write roots,
  process executable allowlists, process working directories, risk level, and
  approval requirements (`permissions.lisp`);
- `approval-request`, `approval-hook`, `request-tool-approval`, function and
  allow/deny approvers, and executor approval enforcement (`approval.lisp`,
  `executor.lisp`);
- executor permission registry, active-permission binding/restoration, and
  enforcement order in `execute-tool-call`;
- filesystem/process boundary helpers (`boundaries.lisp`): canonical path
  containment and symlink-safe reads/writes, allowlisted canonical executables,
  permitted working directories, explicit arguments, no shell, and a clean
  non-inherited process environment;
- the `:ailh-tools-security` FiveAM suite, including agent-loop
  integration for denied tool steps.

M5 added session persistence and replay in `ailh-session`:

- immutable `session` snapshots of conversation messages and model/tool trace
  steps with validated safe ids and metadata;
- durable memory/file `session-backend` implementations with handle-based
  reads/writes, sorted session ids, legacy snapshot reading, and snapshot
  import;
- safe serialization/deserialization of messages, tool calls, completion
  requests/responses, token usage, tool definitions/parameters, trace steps,
  and error condition metadata (`*read-eval*` disabled, strict validation);
- replay/inspection helpers (`session-from-agent`,
  `restore-session-conversation`, `restore-session-trace`, `replay-session`,
  `session-summary`, `describe-session`) and agent persistence helpers;
- the `:ailh-session` FiveAM suite covering model validation, snapshots,
  memory/file backends, malformed/traversal/eval-injection files, replayed
  condition metadata, and replay isolation.

M6 added skills, workflows, and subagents in `ailh-orchestration` (workflows
were extracted to `ailh-workflow` in R4-03 and skills to `ailh-skills` in
R4-04):

- `skill`, `skill-registry`, deterministic selection
  (`select-skill`/`select-skills`), prompt rendering, safe `skill.sexp`
  descriptor loading (inline or bare-filename instruction file), and
  context-resolved skill registries;
- `workflow-step`/`workflow` definitions, `workflow-registry`, prompt
  templates (`{{input}}`, `{{previous}}`, `{{step:ID}}`), skill-prefixed
  prompts, sequential `run-workflow` over an injected agent factory with
  step/workflow `max-turns` and structured results that stop on first error;
- `subagent` specs, isolated child contexts cloned from parent provider
  registries, `budgeted-tool-executor` enforcing `max-tool-calls` alongside
  agent `max-turns`, structured `subagent-run-result` values capturing
  errors/budget flags/agent/context, and `run-subagent-tasks` sequential
  orchestration with fresh contexts and budgets per task;
- the `:ailh-orchestration` FiveAM suite covering model validation,
  loading/selection, templates, workflow success/error/budgets, isolation,
  subagent tool/turn budgets, provider failures, and task orchestration.

M7 added Emacs-native inspection in `ailh-control` and
`emacs/ailisp-harness.el`:

- explicit `control-plane` registries for kernels, agents, and session stores
  with duplicate/unknown/invalid-id conditions and an optional default plane
  used by SLY/SLIME/Emacs entry points;
- SLY/SLIME-friendly read-only control commands returning deterministic
  inspection plists (`kernel-data`, `plugins-data`, `sessions-data`,
  `session-data`, `agents-data`, `agent-trace-data`) and formatted render strings
  (`render-kernel`, `render-plugins`, `render-sessions`, `render-session`,
  `render-agents`, `render-agent-trace`);
- project-local Emacs Lisp `emacs/ailisp-harness.el` with `ailisp-harness-mode`
  read-only buffers, refresh/quit bindings, SLY/SLIME/injected-evaluator
  transport, and inspection commands;
- Lisp `:ailh-control` FiveAM tests plus Emacs ERT tests and
  `scripts/check-emacs.sh` byte-compilation with warnings as errors.

M8 refactored the agent runtime around append-only session events:

- serializable `session-event` classes for turn/step boundaries, messages,
  tool-schema snapshots, assistant attempts and stream chunks, tool calls,
  permissions, approvals, side-effect intents, results, retries, interruptions,
  and synthetic closers;
- `session-log` append/validate/freeze operations and derived model-message,
  conversation, trace, and replay projections;
- event-backed `conversation` and `agent-trace-log` compatibility views plus
  optional resume from an existing event log;
- explicit `agent-run-state` turn/step phase machine with `pre-step`,
  request-preparation, request-error, assistant-stream, and turn-stopping hooks;
- inbox/steer/inject/followup controls and cooperative cancellation tokens;
- per-step tool-schema snapshots and agent-owned retry attempts using
  single-attempt LLM helpers (`complete-once-with-context`,
  `stream-once-with-context`);
- executor observer events recording permission/approval/side-effect intent
  before handler execution;
- `session-log-recover` to close unmatched tools/steps/turns with unknown
  outcomes rather than re-running side effects;
- safe S-expression encoding/decoding for individual events and complete logs.

M9 added durable session persistence, recovery, projections, query, and
replay:

- `session-backend` and `session-handle` capability seam with `:read` and
  `:write` modes, per-session single-writer ownership in the backend, bounded
  write-behind batching, checkpoint callbacks, metadata, bounded event reads,
  materialization, fork/lineage, import, and backend query/delete operations;
- `memory-session-backend` and `file-session-backend`: the single memory/file
  storage layer after R2-03. The file backend stores immutable `genN.sexp`
  generations and an append-only checksummed `journal.sexp` per
  `<session-id>/` directory, truncates torn tails when opened for write,
  atomically materializes new generations with fsync, and imports legacy M5
  `<id>.sexp` snapshot files;
- versioned storage format 2 (`+session-storage-format-version+`), canonical
  FNV-1a checksums, `session-generation` encode/decode, adjacent v1 snapshot
  to v2 event-log migration (`migrate-session-data`,
  `session-log-from-snapshot`);
- agent checkpoint seam before model requests and top-level tool side effects
  (`agent-checkpoint-function`, `make-session-checkpoint-function`);
- projections for tool usage, token usage, trace/conversation views, and
  compaction state (`project-session-log`, `project-session-handle`);
- event search, metadata/id backend queries, and balanced session forks
  (`session-fork`, `session-handle-fork`, `session-lineage`);
- deterministic `session-fixture` save/load/refresh/replay helpers and LLM
  `recording-provider`/`replay-provider` wrappers for credential-free
  complete and streaming replay tests.

M10 added context governance, prompt assembly, compaction, and artifacts:

- ordered `prompt-section-registry` with static/context-resolved sections,
  replacement/retirement notices, and deterministic cache-safe
  `prompt-snapshot` values;
- bounded workspace instruction chain loading (`AGENTS.md` and configurable
  equivalents), refreshable loader with edit detection, and sourced durable
  `instruction-event` messages with superseding/retirement support;
- `context-budget` per-model budgets, `context-budget-registry`, and a
  conservative `token-meter` calibrated by provider usage anchors with
  normal/elevated/critical pressure thresholds;
- log-only `compaction-event` records, deterministic region summaries,
  tool-result pruning, `compact-region`, `compact-now`, `compact-if-needed`,
  projection-aware history derivation, and context-overflow classification and
  recovery;
- immutable content-addressed `artifact` values in `memory-content-store`
  and `file-content-store`, `artifact://` locators and retrieval guidance,
  spill policies for oversized tool output, and durable `artifact-event`
  references;
- protocol-owned `context-controller` seams (`ailh-agent-protocol`) and the
  agent-side `ailh-context-bridge` `context-governor` integration around model
  request preparation, response observation, overflow recovery, and
  tool-output projection.

M11 centralized tool execution and added sandbox/concurrency controls:

- one guarded execution pipeline (`pipeline.lisp`) for every `execute-tool-call`:
  pre-execute waterfall hooks, monotonic deny-only guards, fail-closed sandbox
  resolution, one-shot approval (`:ask`/`:never`), deep-copied frozen argument
  snapshots with deterministic digests, timeout/retry/cancellation wrappers,
  output validation/content projection, and deterministic metrics;
- extended `tool-definition` metadata: output type/validator, content
  projector, timeout, host mode, concurrency safety, and side-effect flag, with
  schema metadata persisted in tool-schema snapshots;
- `sandbox-policy` (`:read-only`, `:workspace-write`, `:danger-full-access`)
  with canonical workspace/additional roots and a `sandbox-backend` protocol;
  best-effort macOS Seatbelt, Linux bwrap/Landlock, and Windows restricted-token
  backends that report `:full`/`:partial`/`:none` enforcement and fail closed
  when unavailable;
- `tool-execution-context` moved to `execution-context.lisp` with sandbox
  policy/backend/enforcement, cancellation token, and timeout fields; a
  `tool-cancellation-requested-p` generic bridges agent cancellation tokens;
- cancellable/timeout-bounded process execution with process-tree cleanup and
  sandbox command wrapping in `boundaries.lisp`, plus explicit
  `tool-outcome-unknown` semantics when side-effecting handlers fail;
- durable `tool-guard-event`, `sandbox-event`, and permission `outcome`
  audit fields with safe serialization; agent loop parallel scheduling of
  consecutive `:parallel-safe` tool calls with deterministic event/result order
  and a `parallel-tool-execution-p` control.

M12 upgraded the LLM streaming and failure contract:

- provider-neutral content blocks (`text-block`, `reasoning-block`,
  `image-block`, `file-block`, `tool-call-block`) carried on assistant
  messages with derived text content and tool calls;
- closed v2 stream chunks (`block-start`, `block-end`, `text-delta` with
  block index, `reasoning-delta`, `tool-call-delta`, `usage-event`, and
  terminal `stream-finish` with closed finish reasons plus optional error) and
  optional boundary/timing metadata (`stream-event-index`,
  `stream-event-elapsed-seconds`);
- `stream-block-assembler` and `assistant-stream-accumulator` assembling
  blocks, tool-call argument deltas, usage, terminal state, raw events, and
  timing deterministically; `collect-llm-stream-accumulator` and compatible
  `collect-llm-stream`;
- legacy-to-v2 stream adapter (`legacy-stream-v2-adapter`,
  `provider-stream-v2`) plus `cancellable-llm-stream`, `llm-stream-cancel`,
  and `llm-cancellation-requested-p` cancellation propagation;
- structured provider failures with `kind`, `code`, `request-id`, `message`,
  `status-code`, and `retry-after`, plus `llm-stream-cancelled`; durable
  session condition metadata retains provider failure fields;
- request freezing/digesting (`freeze-completion-request`,
  `completion-request-digest`) and single-attempt v2 streaming helper
  (`stream-v2-once-with-context`);
- extended fake provider scenarios (partial disconnect, stall, empty response,
  malformed data, structured overflow/rate-limit errors, tool-call deltas,
  cancel-after) and lossless recorded/replay support for v2 blocks/events,
  timings, structured errors, and partial stream faults.

It intentionally does **not** yet implement concrete LLM HTTP provider adapters,
production OS sandboxing beyond best-effort process wrappers, SQLite/FTS
storage, compression, cross-process file locking/concurrency, LLM-based
compaction summarization, or artifact garbage collection/encryption.

M13 added concrete provider adapters and external credential resolution in
`ailh-providers`:

- DeepSeek Messages (Anthropic-compatible) and OpenAI-compatible chat
  completions HTTP/SSE adapters translating wire payloads to/from the
  provider-neutral completion and v2 streaming protocols;
- credential references and environment/memory credential providers with
  per-operation resolution, secret redaction, raw-secret rejection, and safe
  config summaries/diagnostics;
- an isolated curl-subprocess HTTP transport with stdin config, private temp
  directory, idle/total timeouts, cooperative cancellation, and structured
  transport error mapping;
- declarative provider configuration and context installation/selection via the
  provider registry, advisory model capability catalogs, attribution headers,
  and redacted provider diagnostics;
- mock-server HTTP/SSE tests and key-gated live E2E tests that self-skip
  without credentials.

M14 evolved the plugin kernel into a service/scope/effect kernel:

- reversible `effect` disposers with idempotent disposal, failure capture,
  and reverse-order aggregation (`effects.lisp`);
- hierarchical `scope` contributions with inheritance/overrides, sibling
  isolation, LIFO child/effect disposal, and dynamic plugin bindings
  (`scopes.lisp`);
- named `service-registry` definitions with explicit dependencies, inject
  maps, factory/value definitions, singleton/transient resolution, cycles, and
  reversible registration (`services.lisp`);
- typed `runtime-event`/`event-context` and `event-registry` with
  `:emit`/`:waterfall`/`:parallel`/`:serial`/`:bail` modes, priorities, once
  listeners, scoped eligibility, and isolated errors (`typed-events.lisp`,
  `kernel-events.lisp`);
- scoped tool/provider/skill/prompt registries and scoped agent/subagent tool
  registries, with fresh per-subagent-run child scopes;
- per-plugin scopes with lifecycle helpers (`plugin-register-effect`,
  `plugin-contribute`, `plugin-provide-service`, `plugin-listen-event`) that
  auto-dispose on stop/unload/failed start;
- transactional unload/replace with validation before mutation, context
  snapshot restoration, old-plugin restart rollback, diagnostics, and
  `plugin-transaction` audit records (`kernel.lisp`, `dynamic.lisp`);
- layered configuration (the original `layered-config.lisp` was later removed
  by ADR-0139 so schema/layer/effective resolution lives only in `ailh-config`);
  priorities, schema/type validation, defaults/required keys, effective/schema
  dumps/renderers, and kernel startup diagnostics;
- control-plane config, service, and transaction introspection (`control`).

M15 evolved orchestration in `ailh-orchestration` (now depending on
`ailh-session`) and added generic durable extension events to the agent
event model/session codec:

- layered skill catalog (`src/skills/skill-catalog.lisp`, extracted to `ailh-skills` in R4-04) with project/local/user/bundled
  discovery priority, provenance, scoped resolution, durable superseding
  catalog instruction messages, visibility invalidation, and lazy `:skill`
  loader tool/executor;
- durable task DAG (`task.lisp`/`task-result.lisp`/`task-record.lisp`, split into projection/store/store-action companions in R4-05/R6-02) with the full RFC-0003 task lifecycle
  (`:created`/`:queued`/`:assigned`/`:running`/`:waiting`/`:paused`/
  `:completed`/`:failed`/`:cancelled`/`:blocked`, legacy `:pending`/
  `:in-progress` retained), strict transition/terminal-state enforcement,
  `task-result`/structured errors, input/assigned-agent/parent/budget/deadline
  metadata, `blockedBy` validation/cycles, owner ids, advisory write scopes,
  compare-and-set revisions, deterministic projections/replay, and
  `:task_create`/`:task_update`/`:task_query` tools;
- planning/background primitives (`planning.lisp`): durable todo write
  event/tool, soft plan mode and `:exit_plan` tool, same-session goals with
  continuation, background job host with registered/settled lifecycle events,
  bounded output ring, one-shot/recurring schedules, and job tools;
- managed subagent runtime (`subagent-provider.lisp`, `subagent-runtime.lisp`,
  `subagent-local-provider.lisp`, `subagent-handles.lisp`): named provider
  registry, local spawn/fork providers and adapter generics, async handles,
  durable child session ownership, fork history via `session-fork`,
  capacity/depth limits, name/session-id lookup,
  messaging/interrupt/wait/cancel, structured child results;
- durable workflows (`src/workflow/workflow-definition.lisp`/`workflow-run.lisp`, extracted to `ailh-workflow` in R4-03):
  extension-event run/step records, structured output parsers, cancellation
  tokens, approval boundaries, and `resume-workflow` from the projected next
  unfinished step.

M16 added a UI-neutral control protocol, headless CLI/profile launcher, and a
protocol-backed Emacs adapter:

- versioned S-expression control envelopes with safe wire data validation,
  reader-eval disabled decoding, local bearer-token auth, structured error
  responses, capability discovery, and request/response validation
  (`protocol.lisp`);
- `control-host` hosting control-plane registries, a durable session backend,
  context, async agent runs, ordered bounded event ring with cursor
  follow/reconnect/resync, polling subscriptions, snapshots, session lifecycle,
  agent lifecycle/prompt/steer/followup/cancel, approval/questions roundtrips,
  diagnostics, and protocol dispatch (`host.lisp`);
- line-delimited stdio and loopback TCP (`127.0.0.1`) transports with local auth
  and malformed-request handling (`transport.lisp`);
- protocol-backed Emacs snapshot/events/approval buffers and prompt flow;
  inspection commands and the SLY/SLIME fallback use public protocol methods and
  `ailh-protocols:protocol-control-default-call` only;
- separate `ailh-cli` system with safe headless profile files, plugin/
  provider/session setup, one-shot/interactive runs, session/config/schema/
  diagnostics commands, exit codes, stdio `serve` mode, and executable wrapper
  `scripts/ailisp-harness`.

M17 added external integration support in `ailh-integrations`:

- MCP stdio and Streamable HTTP (JSON/SSE) clients with initialize version
  negotiation, paginated tool/resource discovery, JSON Schema subset validation,
  cancelled/timed-out requests, bounded result sizes, and typed conditions;
- MCP manager configurations with tool allow/deny filters, eager/lazy loading,
  resource tools, server-instruction prompt sections, pipeline-installed tools,
  and deterministic per-server diagnostics;
- LSP stdio Content-Length clients and a manager exposing definition,
  references, document/workspace symbols, and pull diagnostics as guarded
  navigation tools with workspace-root path containment;
- deterministic mock MCP/LSP server and FiveAM integration tests covering
  stdio/HTTP/SSE, filtering/lazy loading, path denial, approval/guards,
  timeout/cancellation, and durable M10 spill replay.

M25.4 extends the same system with MCP prompt templates, resource
subscriptions/notifications, elicitation, sampling, roots, and OAuth bearer/
client-credentials/refresh authorization; and with LSP document synchronization,
formatting, rename, and code-action tools over the guarded edit pipeline. See
"Advanced LSP/MCP capabilities (M25.4)" below. M25.5 adds provider capability
catalog fields/provider catalogs, sequential model routing/fallback, a
single-user loopback control client, and OTLP trace/metric exporters over
session events; see "Provider capability catalog, model routing, remote client,
and telemetry (M25.5)" below.

M18 added observability, quality gates, and distribution hardening without
creating a new runtime layer:

- runtime version metadata in the kernel (`version.lisp`) and a root `VERSION`
  file;
- a structured control/provider error-code reference (`errors.lisp`) and new
  control-host inspection methods `:session/projection`, `:session/search`,
  `:errors`, `:inspect/error-codes`, and `:diagnostics/report`;
- CLI commands `sessions projection/search`, `errors`, `diagnostics report`, and
  `export otlp`, with version output carrying the release suffix;
- a separate `ailh-observability` system with an optional OTLP/HTTP JSON
  log exporter (`otlp.lisp`) using an injected HTTP transport or curl fallback;
- deterministic committed session/recorded-provider fixtures and the
  `:ailh-hardening` FiveAM suite covering replay/fault matrices,
  projections/search/diagnostics, OTLP payload/export, and CLI surfaced
  commands;
- reproducible build/release tooling (`scripts/build-executable.sh`,
  `scripts/build-release.sh`, `scripts/check-release.sh`), a deterministic
  synthetic benchmark (`scripts/bench.sh`), an SBCL `sb-cover` LCOV
  coverage gate (`scripts/check-coverage.sh`), and a README
  consistency check (`scripts/check-docs.sh`), all invoked by
  `scripts/check.sh`.

M19 added a default runtime assembly layer and Profile v2 so normal CLI/control
agents use configured tools, MCP/LSP integrations, and context governance:

- new `ailh-runtime` ASDF system (`src/runtime/`, extracted in R5-02) with validated
  `runtime-configuration`, `runtime-config-from-profile-plist`,
  `runtime-config-schema`, `runtime-config-effective-plist`, `runtime`,
  `make-runtime`, `runtime-create-agent`, `runtime-make-agent-factory`,
  `runtime-close`, `runtime-effective-config`, and `runtime-diagnostics`;
- Profile v2 keys for workspace roots/directories/instructions, additional
  read-only roots, sandbox mode/approval policy/network policy, MCP/LSP server
  definitions, skill directories, enabled/disabled tools, and nested `:context`
  token-budget/compaction/spill/artifact settings;
- runtime context wiring: prompt registry, workspace instruction loader, token
  meter budgets, compaction/spill policies, content store, tool registry/executor
  with sandbox policy, skill registry, and auto-started MCP/LSP managers with
  per-server startup error isolation and teardown;
- control-host factory handoff for durable session handles/event logs/hooks,
  and CLI `run`/`chat`/`serve` agents created from the assembled runtime instead
  of empty tool registry/executor; runtime context keys expose the registry and
  executor for plugin tool contributions;
- effective config/schema/diagnostics CLI integration and the
  `:ailh-runtime-m19` FiveAM suite (`t/runtime/`) covering profile validation/redaction,
  mock MCP tool loops, plugin-style tool contribution, workspace instructions,
  context policies, malformed server isolation, LSP tools, and tool filters.

M20 added a default built-in tool pack and guarded execution surface on top of
the runtime assembly:

- new `ailh-builtins` ASDF system (`src/builtins/`, extracted in R3-04) with a catalog of
  built-in tool definitions and handlers registered only by `make-runtime`
  through the public tool registry/executor APIs:
  filesystem (`read`, `write`, `edit`, `apply_patch`, `glob`, `grep`), process
  (`bash`), web (`web_fetch`, `web_search`), interaction (`ask_user_question`),
  and artifact retrieval (`read_artifact`);
- filesystem containment and bounded-output helpers: lexical path normalization,
  canonical permission/sandbox authorization, symlink-safe lstat directory
  traversal, line/byte-bounded reads, safe parent-directory creation, literal
  and small-subset regex search, and glob `**` matching;
- guarded one-shot shell execution through the existing `run-tool-process`
  boundary with clean explicit environments, working-directory containment,
  timeout/cancellation, process-tree cleanup, sandbox wrapping, and bounded
  stdout/stderr;
- web configuration/policy and transport seam: Profile v2 `:web` options for
  enabled/domain allow-deny/private-network/redirect/byte/timeout/search
  backend settings, injectable `web-transport` for tests, curl fallback,
  untrusted external-content wrapping, and Tavily search via environment
  credential reference (no hardcoded keys);
- control-host question hook roundtrip for `ask_user_question`
  (`question.requested`/`question.answered`, timeout and run cancellation), and
  an artifact retrieval tool for M10 spilled tool outputs;
- tool risk/approval defaults (`read`/`web`/interaction low; edits medium;
  `bash` high requiring approval), enable/disable filtering, permission/sandbox
  audit events, executor metrics, and the `:ailh-builtins-m20` FiveAM
  suite including a deterministic MCP/web/shell quant reference and replay/
  denial paths.

M21 added a streaming, interactive terminal surface and live control events over
the existing runtime, tools, control host, and session model:

- agent `:tool-event` hook and generic `agent-compact-context` seam;
- control-host assistant/tool/step/turn/usage/status event bridge over the same
  bounded ordered cursor/resync ring, with additive protocol-v1 capabilities;
- `ailh-cli` streaming renderer, approval/question handling, cooperative
  Ctrl-C state, permission override runtime rebuild, default slash commands,
  and ANSI TUI facade;
- UI-neutral human-command registry (`src/control/human-command.lisp`) with
  durable `:human-command` extension events in the target session.

M22 added headless automation, session lifecycle UX, context/model visibility,
and bounded text attachments:

- versioned NDJSON renderer (`cli-json-renderer` and `src/cli/json.lisp`)
  emitting `ailisp-harness.run.event` v1 envelopes and `cli.error` events;
- session metadata update/export/fork/replay control methods, titles/lineage in
  summaries/detail, `src/session/export.lisp` transcript JSON/Markdown with
  event-log provenance, and `sessions` update/fork/export/replay/pick CLI plus
  `chat --pick-session`;
- `agent-context-report` generic and `runtime-model-report` /
  `runtime-prompt-report` diagnostics driving `context`/`model` CLI commands
  and `/context`/`/model` slash commands;
- provider model-capability config normalization, generic-provider default
  methods, and OpenAI-compatible `:reasoning-effort` validation/request/summary;
- bounded UTF-8 `@path`/`--attach` ingestion, `attachment.ingested` events,
  annotated prompt blocks, and deterministic `@` file completion
  (`src/services/attachments.lisp`, consumed by the CLI through the service facade).

M23 productized existing orchestration capabilities for ordinary model and CLI
use without adding new orchestration engines:

- `src/product-adapter/runtime.lisp` and the focused
  `planning-tools.lisp`, `job-task-tools.lisp`, `subagent-tools.lisp`,
  `workflow-tools.lisp`, and `tools.lisp` modules (moved out of orchestration
  in R4-02) wrap the existing skill catalog, planning/goal/job, task DAG,
  workflow, and managed subagent components in `orchestration-runtime` and
  per-session `orchestration-session-state`, and register 28 model tools through
  the standard tool registry/executor/permission pipeline (`skill`;
  `todo_write`/`plan_enter`/`exit_plan_mode`/goals; `task_*`; `job_*`;
  `subagent_*`; `workflow_*`);
- runtime assembly builds layered skill catalogs (user/workspace/project/
  profile), loads safe `workflow.sexp` descriptors, creates the managed
  subagent manager, injects the skill catalog into assembled agents, and
  installs the orchestration runtime in the kernel context;
- control host exposes `:orchestration` session projections/detail, runtime
  report in snapshot, additive methods/capabilities, and `:orchestration.updated`
  events; CLI adds `orchestration`, `skills`, and `workflows` commands plus
  orchestration slash commands; TUI status/rendering surfaces plan/goal/todos/
  tasks/jobs/subagents/workflows.

M24 added profile/plugin operations without expanding kernel responsibilities:

- standalone `ailh-management` (`src/management/`, extracted in R5-03) owns layered safe profile
  composition (`compose-profile`, `:extends`/`:patches`, shipped
  `headless`/`tui`/`serve` compositions, provenance layers, deep-merged
  `:context`/`:web`, dumps/schema/default config);
- local plugin store management (`plugin-store`, transactional
  install/remove/why/doctor/reload/restart) and CLI `plugin` commands;
- runtime bundle gating (`:bundles`/`:disabled-bundles` for built-ins,
  instructions, orchestration, MCP, LSP), combined health reporting, and manual
  skill/MCP/LSP reload/rollback helpers (`runtime-reload-*`,
  `runtime-reload-all`, `management-health-report`, CLI `health`/`reload`);
- distribution hardening: checked-in CI workflow, release manifest release
  derived from kernel version metadata, and M24 user/profile/plugin docs.

M25.1 added external protocol adapters over the M16 control host without
changing the kernel or default runtime/TUI paths:

- new `ailh-protocols` system (`src/protocols/`) with JSON/control wire
  conversion, JSON-RPC 2.0 codec/error mapping/minimal client, and a
  `control-adapter` that authenticates internal control-host calls;
- ACP stdio server (`initialize`, `session/new`, `session/load`, `session/prompt`
  streaming translation, `session/cancel`, approval permission bridge);
- SDK JSON-RPC stdio endpoint (`initialize`, `ping`, `shutdown`, `control/call`,
  direct control-method dispatch) and CLI `serve [control|acp|sdk]`.

M25.2 added bounded multimodal attachments without changing the kernel or
bypassing the tool/security pipeline:

- `ailh-content` (`src/content/`, extracted in R2-04) owns shared content
  identity/locator/media-type/digest
  contracts, base64/digest helpers, PNG/JPEG/GIF/WebP media sniffing, immutable
  `attachment` records, bounded memory-/file-backed `attachment-store`, and
  image/file block adapters embedding bounded base64 `:data`;
  attachment bytes, digests, and persisted metadata are validated fail-closed
  (`invalid-attachment`/`attachment-corrupt`);
- LLM user messages accept ordered text/image/file content blocks; session
  serialization, recorded/fake providers, and request digests preserve inline
  attachment data;
- DeepSeek user payloads encode text/image/document blocks (`source` base64 or
  URL) and OpenAI-compatible user payloads encode `text`/`image_url`/`file`
  parts (data URIs or textual file fallback); the RFC-0002 block extension adds
  DeepSeek document/refusal/untrusted/JSON text mapping and fail-closed
  audio/video rejection, plus OpenAI-compatible document/file and
  `input_audio` mapping, refusal response parsing, and fail-closed
  video/audio-without-data rejection;
- runtime/profile attachment bounds and store injection (`runtime-attachment-store`),
  effective-config/schema/diagnostics reporting, built-in guarded `read_image`,
  CLI `--image`/`--file` ingestion with `attachment.ingested` events, and
  control `:agent/prompt :content-blocks` support.

M25.3 added advanced execution services over the existing tool pipeline:

- standalone `ailh-execution-adapters` system (`src/execution/adapters/`) with validated
  terminal/run_code/worktree configs, executable discovery, persistent PTY/pipe
  terminal manager, run_code adapter, git worktree manager with per-agent active
  workspace state, browser/computer-use adapter protocols, and an
  `advanced-execution` facade; `ailh-tools` depends only on the execution core
  protocol and does not include adapter implementations; `advanced-protocol.lisp`
  implements the `ailh-execution-core` advanced execution adapter port;
- built-in tools (`src/builtins/advanced.lisp`) for terminal sessions,
  sandboxed external `run_code`, browser/computer adapter actions, and worktree
  create/enter/exit/list/remove, calling only the execution-core adapter port
  generics;
- runtime profile keys `:terminal`, `:run-code`, `:worktrees`, runtime
  `:execution` injection/browser/computer adapters, `:execution` reporting in
  effective config/schema/diagnostics, and active-worktree workspace resolution
  for filesystem/image/bash/terminal/run_code tools;
- all advanced tools flow through permissions, approval, fail-closed sandbox,
  audit observer, timeout/cancellation, and M10 spill/artifact projection.


## Refactoring and hardening execution history

The execution logs below record how the R1–R6 refactoring and post-R6 hardening
stages arrived at the current boundaries. Stable contracts remain in
[Architecture](architecture.md#current-contracts-and-conformance); detailed
decisions are in [Architecture decisions](architecture-decisions.md).

### Persistence recovery and MCP client responsibility splits (R6-01)

R6-01 splits the two remaining large persistence/integration files without
changing public package symbols, behavior, or tests:

- Persistence recovery (`src/persistence/`): `recovery.lisp` owns recovery
  policy/candidate/result models, `recovery-manager` state, lease
  initialization/epoch accessors, and `recovery-status`; `recovery-scan.lisp`
  owns unfinished-work scanners, `validate-recovery-candidate`,
  `select-recovery-checkpoint`, and `restore-agent-run`; `recovery-handlers.lisp`
  owns `%recover-candidate`, per-kind `recover-*` handlers,
  `reconcile-external-execution`, and `run-recovery-cycle`.
- MCP client (`src/integrations/`): `mcp-client.lisp` owns the client model,
  construction/lifecycle, shared JSON-RPC/deadline/response helpers, and roots
  accessor; `mcp-client-handlers.lisp` owns notification queueing and
  server-initiated sampling/elicitation/roots/ping handlers;
  `mcp-client-transport.lisp` owns stdio/HTTP/SSE transport and auth header/401
  retry; `mcp-client-requests.lisp` owns high-level request/notification
  orchestration, telemetry spans, and roots updates.
- `ailh-persistence.asd` and `ailh-integrations.asd` register the new files in
  serial dependency order. The `r601` architecture guard verifies file
  responsibilities, ordering, and the 1000-line bound; behavior suites
  (`:ailh-m33`, `:ailh-persistence-conformance`, `:ailh-integrations`,
  `:ailh-integrations-m25`) pass unchanged.

### Execution remote and orchestration task/coordination responsibility splits (R6-02)

R6-02 splits the remote execution backend and the orchestration task and
coordinator files by responsibility without changing public package symbols,
behavior, or tests:

- Execution remote (`src/execution/execution-core/`, loaded in `ailh-execution.asd`
  before `service.lisp`):
  - `remote.lisp` — protocol constants, remote-worker identity/health/capacity
    checks, and the thread-safe worker registry/discovery;
  - `remote-message.lisp` — `remote-execution-message` envelope model,
    validation, canonical payload digest, and remote result-payload validation;
  - `remote-channel.lisp` — the abstract `remote-execution-channel` protocol
    and `function-remote-channel` adapter;
  - `remote-backend.lisp` — `remote-worker-execution-backend` worker selection,
    dispatch, result validation, cancellation/status/cleanup, and lifecycle
    methods.
- Orchestration task family (`src/orchestration/`, loaded in
  `ailh-orchestration.asd`):
  - `task.lisp` — RFC task statuses, transition table, task classes, and
    validation helpers;
  - `task-result.lisp` — task result construction, accessors, plist codec, and
    result normalization;
  - `task-record.lisp` — task record construction, accessors, and plist codec;
  - `task-store.lisp` — durable task store, DAG validation, CAS update, and
    transition primitive;
  - `task-store-actions.lisp` — queue/assign/start/wait/pause/resume/block/
    requeue/complete/fail/cancel convenience actions.
- Orchestration coordinator (`src/orchestration/`, loaded before the strategy
  modules):
  - `coordinator.lisp` — coordinator model/constructor, handoffs, task
    submission, and usage/ledger sync;
  - `coordinator-selection.lisp` — descriptor load/exhaustion checks,
    security/budget authorization, and automatic selection;
  - `coordinator-dispatch.lisp` — task dispatch, broadcast/run waves/graphs,
    cancellation propagation, and `coordinator-report`.
- The `r602` architecture guard verifies file responsibilities, serial ASDF
  ordering, and the 600-line split bound; existing behavior suites
  (`:ailh-m32`, `:ailh-orchestration`, `:ailh-m35`,
  `:ailh-orchestration-conformance`, `:ailh-security-execution-conformance`)
  pass unchanged.

### Foundation config and application service responsibility splits (R6-03)

R6-03 splits the remaining large foundation config and application service files
by responsibility without changing public package symbols, behavior, or tests:

- Foundation config schema (`src/foundation/config/`, loaded in
  `ailh-foundation.asd`):
  - `schema.lisp` — field/domain/registry model, registration/inheritance,
    metadata spec normalization, type acceptance, and schema/field dumps;
  - `schema-normalizers.lisp` — built-in keyword/URL/env-var/domain-list/path/
    safe-relative-directory normalizers;
  - `schema-validation.lisp` — validation error context, field type/numeric
    checks, normalizer/validator application, plist normalization/validation,
    key validation, and effective values.
- Application service (`src/services/`, loaded in `ailh-services.asd` after
  profile/attachments and before human-command/control-client/console):
  - `application.lisp` — `application-service` model, component service
    classes, construction/coercion, and shared host accessor only;
  - `application-profile.lisp` — service profile/session-backend resolution,
    permission-override runtime cloning, and owned-runtime cleanup;
  - `application-control.lisp` — control-host delegates for events/transports,
    sessions, agents, approvals/questions, and orchestration;
  - `application-diagnostics.lisp` — diagnostics/runtime reports, effective
    config/schema dumps, context report, OTLP export, and reload;
  - `application-management.lisp` — plugin store, health report, and attachment
    ingestion facades;
  - `application-orchestration.lisp` — plan-mode/todo/goal/job/skill helpers;
  - `application-recovery.lisp` — startup recovery over the service session
    backend.
- The `r603` architecture guard verifies file responsibilities, serial ASDF
  ordering, and the 600-line split bound; existing config/services/protocol
  suites (`:ailh-config`, `:ailh-configuration`, `:ailh-services`,
  `:ailh-protocols`, `:ailh-protocols-m25`) pass unchanged.

### Dependency closeout and final verification (R6-06)

R6-06 removes the final temporary dependency allowlist entries and closes the
R0–R6 refactoring series:

- `ailh-execution-core/advanced.lisp` defines the advanced execution adapter
  port (generic functions and condition hierarchy); `ailh-execution-adapters`
  implements it in `advanced-protocol.lisp`; `ailh-builtins` depends on
  `ailh-execution` and imports no concrete adapter symbols. Condition
  inheritance preserves existing terminal/run-code/browser/computer/worktree
  catch behavior.
- Shared HTTP secret redaction (`redact-secret`/`redact-secrets`) lives in
  `ailh-transport` (`http.lisp`); all consumers, including
  `ailh-llm-providers` and `ailh-integrations`, import it directly from
  `ailh-transport` (the temporary provider re-export was removed by the
  post-R6 compatibility cleanup in ADR-0138).
- `*dependency-rule-exceptions*` in `t/architecture/package-graph-tests.lisp`
  is empty; architecture guards assert no temporary exceptions, the builtins
  dependency boundary, and the final package graph. No residual architecture
  waivers remain.

R6-06 closeout metrics were 38 packages, 202 package edges, 0 cycles, 5751
exported symbols, 401 production Lisp source files, and 105593 production
lines. The post-R6 compatibility cleanup (ADR-0138) then removed the
`ailh-attachments` compatibility package, package-level compatibility
re-exports, the `session-store` facade, and the CLI attachment compatibility
surface, and the configuration-ownership cleanup (ADR-0139) removed kernel
layered configuration in favor of a minimal kernel configuration protocol.
After ADR-0139 the reproducible metrics were 37 packages, 211 package edges, 0 cycles,
5365 exported symbols, 399 production Lisp source files, and 104631 production
lines (see [Architecture Baseline Metrics](architecture-baseline.md)).
The full quality gate passes with zero compiler warnings, including 19178
FiveAM checks (19176 pass, 2 opt-in live-provider skips, 0 failures), Emacs,
CLI smoke, documentation consistency, benchmark, coverage (66.8%), and release
checks. The ASDF granularity
split (ADR-0140) promoted platform, providers, and the four agent subpackages to
standalone systems with exact package-derived dependencies without changing the
package graph. The service facade cleanup (ADR-0141) replaced the 12 lower-layer
re-exports with service-owned APIs, removed two duplicate service export
entries, and added `src/services/conditions.lisp`. The dependency and package
hygiene cleanup (ADR-0142) prunes stale unused imports, removes duplicate
imports/exports, flattens the control host service files into
`src/control/host-*.lisp`, removes the stale
`ailh-control -> ailh-orchestration`,
`ailh-agent-lifecycle -> ailh-agent-protocol`, and
`ailh-builtins -> ailh-telemetry` edges, and freezes the `ailh-kernel` (365)
and `ailh-services` (183) export budgets; production metrics at ADR-0142 were
37 packages, 208 edges, 0 cycles, 5362 exported symbol entries, 400 source
files, and 103930 lines.

### Post-R6 compatibility cleanup (ADR-0138)

With the R0–R6 roadmap complete, the temporary compatibility shims retained for
incremental migration were removed:

- the `ailh-attachments` compatibility package (`src/content/compat/`) was
  deleted; callers use `ailh-content` directly;
- package-level compatibility re-exports in `ailh-tools`, `ailh-context`,
  `ailh-agent`, `ailh-llm-providers`, `ailh-protocols`, `ailh-cli`, and
  `ailh-session` were removed, and all consumers import symbols from the
  canonical owners (`ailh-ir`, `ailh-content`, `ailh-agent-protocol`,
  `ailh-platform`, `ailh-llm`, `ailh-json`, `ailh-transport`, `ailh-services`,
  `ailh-agent`);
- the M5 `session-store` facade (`src/session/store.lisp`), its snapshot
  capability generics (`persistence-session-snapshot-*`), and
  `session-store-missing` were removed; control inspection registers
  `session-backend` objects and reconstructs session views through handles and
  log projections while keeping the control wire registry kind unchanged;
- CLI-named attachment compatibility helpers in `ailh-services` were renamed to
  service-owned `service-*`/`%service-*` APIs; `ailh-cli` imports them from
  `ailh-services` without re-exporting them.

Runtime, file-format, and protocol compatibility remain intact: legacy session
snapshot files and migrations, legacy task statuses, event upcasters, control
`:inspect/*` methods, and profile/control/ACP/SDK schemas keep their documented
behavior. ADR-0138 initially kept a 12-symbol UI-facing facade of lower-layer
control conditions, report formatters, and safe profile readers in
`ailh-services`; ADR-0141 removes that re-export facade in favor of
service-owned APIs (see below).

### Unified configuration ownership (ADR-0139)

Application/profile configuration has a single schema, layer, and
effective-resolution owner: `ailh-config` (`src/foundation/config/`).
`src/kernel/config.lisp` retains plugin-local configuration specs and
validation, while the kernel exposes only the minimal opaque configuration
protocol in `src/kernel/config-protocol.lisp`:

- `kernel-configuration-p` recognizes configuration objects;
- `kernel-configuration-dump` returns a `:layers`/`:effective`/`:schema` view;
- `nil` is a valid empty kernel configuration;
- `kernel-start` validates/diagnoses the dump view before plugin lifecycle;
- control inspection (`kernel-config-data`, `kernel-config-schema-data`,
  `render-kernel-config*`) renders the protocol view while preserving the
  existing control wire methods and result keys.

`ailh-management`'s `profile-composition` implements the protocol from the
single foundation-resolved profile configuration, and `load-headless-profile`
passes that composition to `make-kernel`. The old kernel `layered-config`,
`config-layer`, `effective-config`, dump/renderer functions, and associated
kernel config conditions were removed; their validation and precedence coverage
now lives in `ailh-config` tests.

### ASDF system granularity and package boundaries (ADR-0140)

Post-R6 hardening promotes previously bundled package boundaries into standalone
ASDF systems so package ownership, source directories, and ASDF systems are
one-to-one:

- `ailh-platform` (`src/kernel/platform/`, `ailh-platform.asd`) is a
  dependency-free system; `ailh-kernel` depends only on it.
- `ailh-llm-providers` (`src/llm/providers/`, `ailh-llm-providers.asd`) is a
  standalone concrete-adapter system; `ailh-llm` never depends on it.
- `ailh-agent-protocol`, `ailh-agent-codec`, `ailh-context`, and
  `ailh-context-bridge` are standalone systems in `src/agent/{protocol,codec,context,context-bridge}/`;
  `ailh-agent` depends on `ailh-agent-protocol` but not on the codec/context
  systems.
- Every production module system's `:depends-on` list is the exact set of
  owning systems for its packages' `defpackage` imports plus qualified
  `package:` references; obsolete broad dependencies in control/runtime/
  observability/management/security/plugin boundaries were removed.
- `t/architecture/system-boundary-tests.lisp`
  (`system-vs-package-dependency-boundaries`) derives package ownership from
  the ASDF component tree, checks every direct system dependency in both
  directions, rejects system cycles, asserts the single-package rule (with the
  documented `ailh-foundation` bundle and `ailh-execution` ->
  `ailh-execution-core` package exception), and requires `ailh-product` to
  depend on exactly all 31 production module systems.

The package dependency graph, exports, and production source metrics are
unchanged by the system split (37 packages, 211 edges, 0 cycles, 5365 exports,
399 source files, 104631 lines). All existing CLI, profile, control/ACP/SDK,
session, and event compatibility surfaces remain unchanged.

### Service-owned UI facade (ADR-0141)

The 12 lower-layer symbols that `ailh-services` previously re-exported are
replaced by service-owned APIs, so every external symbol of `ailh-services` is
interned in that package:

- `harness-error` → `service-error-kind` (classifies a condition as
  `:not-found`, `:error`, or `:unexpected` for UI adapters; service errors and
  lower harness conditions map to `:error`, missing session conditions map to
  `:not-found`);
- `unknown-session` → `service-unknown-session` (service-owned condition; the
  service classifier also recognizes lower `unknown-session` from session
  stores and reports it as `:not-found`);
- the seven control condition re-exports map to service-owned
  `service-control-error`, `service-control-error-code`,
  `service-control-error-reason`, `service-control-client-error`,
  `service-control-client-transport-error`, `service-control-remote-error`, and
  `service-control-resync-required`; the service control facade translates
  escaped lower `control-protocol-error` conditions into this hierarchy;
- `read-safe-profile-file` → `service-read-profile-file`;
- `format-health-report` / `format-plugin-report` →
  `service-format-health-report` / `service-format-plugin-report`.

The services package export list also removes duplicate
`application-service-orchestration` and `application-service-diagnostics`
entries. `t/architecture/system-boundary-tests.lisp`
(`services-export-surface-is-service-owned`) asserts every external services
symbol has home package `ailh-services`, rejects the 12 old re-export names,
requires the 12 replacement APIs, and checks the source `:export` list has no
duplicates. `t/services/services-extraction-tests.lisp` covers UI error
classification and service-owned control error translation. After ADR-0141
the package graph was 37 packages / 211 edges / 0 cycles, with 5363 export
entries, 400 source files, and 104794 lines. ADR-0142 then removed the three
stale package edges above, flattened the control host modules into
`src/control/host-*.lisp`, and froze the kernel/services export budgets; the
graph at ADR-0142 was 37 packages / 208 edges / 0 cycles, with 5362 export
entries, 400 source files, and 103930 lines.

### Dependency and package hygiene (ADR-0142)

The follow-up hardening cleanup removes dead imports and overbroad system
dependencies without changing public runtime behavior:

- all production `package.lisp` definitions are pruned to the symbols actually
  referenced by their owned source files; duplicate import and export entries
  are removed and import-from blocks use canonical formatting; a compliance test
  rejects duplicates, standalone closing parens, and malformed import option
  lines;
- `ailh-control` consumes subagent cancellation/status through
  `ailh-product-adapter` (`orchestration-cancel-subagent`,
  `orchestration-interrupt-subagent`, `orchestration-runtime-subagent-list`)
  instead of importing `ailh-orchestration` directly, so `ailh-control.asd`
  drops that dependency; `ailh-agent-lifecycle.asd` drops its unused
  `ailh-agent-protocol` dependency and `ailh-builtins` drops its unused
  `ailh-telemetry` package import (its system still depends on `ailh-foundation`
  through other foundation packages);
- the eight control host service files moved from
  `src/control/host-services/` to `src/control/host-*.lisp` under the existing
  `ailh-control` package, so every production source directory has a
  `package.lisp` boundary and the compliance exception is removed;
- `ailh-kernel` and `ailh-services` have reviewed export ceilings (`365` and
  `183`) enforced by `kernel-and-services-export-budgets` in
  `t/architecture/system-boundary-tests.lisp`, alongside duplicate/foreign
  resymbol checks.

The reproducible graph at ADR-0142 had 37 packages, 208 edges, 0 cycles, 5362
export entries, 400 production source files, and 103930 production lines.

### XDG Base Directory compliance (ADR-0144)

The `ailh-platform` system gained `src/kernel/platform/xdg.lisp` with XDG Base
Directory helpers (`xdg-config-home`, `xdg-data-home`, `xdg-state-home`,
`xdg-cache-home`, `xdg-runtime-directory`, and application-directory helpers)
over the injectable runtime environment. Default user skills/workflows moved to
`$XDG_CONFIG_HOME/ailisp-harness/{skills,workflows}/`, the default plugin store
moved to `$XDG_DATA_HOME/ailisp-harness/plugins/` (adding the
`ailh-management -> ailh-platform` package edge), and explicit CLI/profile
directories remain higher priority. The reproducible metrics at ADR-0144 were
37 packages, 209 edges, 0 cycles, 5371 exported symbol entries, 401 production
source files, and 104046 production lines; residual waivers: none.

### Opt-in default profile discovery (ADR-0145)

`ailh-management:default-profile-path` exposes
`$XDG_CONFIG_HOME/ailisp-harness/profile.sexp`; `resolve-service-profile`
discovers it only with `--discover-profile` or
`AILISP_HARNESS_DISCOVER_PROFILE=1`, leaving explicit `--profile` and no-profile
behavior unchanged. The current reproducible metrics are 37 packages, 209
edges, 0 cycles, 5372 exported symbol entries, 401 production source files, and
104079 production lines; residual waivers: none.

### XDG and legacy default user-directory compatibility (ADR-0148)

`ailh-platform` gained `user-config-directory`, `user-data-directory`,
`user-state-directory`, `user-cache-directory`, `user-config-directories`, and
`user-data-directories`. Default user paths now prefer a valid absolute
`XDG_*_HOME` value, then an existing legacy `$HOME/.ailisp-harness/` directory,
then the XDG specification fallback. Runtime skills/workflows scan both
existing config locations; `ailh-management` adds `default-profile-paths` and
`default-plugin-directories` for discovery while explicit CLI/profile paths
continue to win. The reproducible metrics at ADR-0148 are 37 packages, 209
edges, 0 cycles, 5380 exported symbol entries, 401 production source files, and
104221 production lines; residual waivers: none.

### State/cache user-directory defaults (ADR-0149)

Runtime storage defaults now use the resolved user state/cache directories:
profile/CLI sessions use state `sessions/`, subagent sessions use
`subagent-sessions/`, the attachment store uses `attachments/`, and the
artifact/content store uses cache `artifacts/`. Explicit paths keep precedence
and explicit `nil` selects the memory backends/stores; unavailable user home
directories fall back to memory. Test/coverage/acceptance/benchmark scripts
isolate XDG directories from the host. The reproducible metrics at ADR-0149 are
37 packages, 209 edges, 0 cycles, 5380 exported symbol entries, 401 production
source files, and 104277 production lines; residual waivers: none.
