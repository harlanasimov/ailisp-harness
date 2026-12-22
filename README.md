# Lisp Harness

English | [简体中文](README.zh.md)

A Lisp-native AI Agent Harness built with Common Lisp and SBCL.

The goal is a production-oriented agent runtime with a small plugin-based
kernel, explicit interfaces, and native Lisp extensibility — not a thin wrapper
around an LLM API.

## Status

**M0 — Engineering bootstrap (complete)**
**M1 — Plugin Kernel (complete)**
**M2 — LLM Provider abstraction (complete)**
**M3 — Agent Runtime loop (complete)**
**M4 — Tool execution and permissions (complete)**
**M5 — Session persistence and replay (complete)**
**M6 — Skills, workflows, and subagents (complete)**
**M7 — Emacs-native interface (complete)**
**M8 — Event-sourced runtime foundation (complete)**
**M9 — Durable persistence, recovery, projections, query, and replay (complete)**
**M10 — Context governance, prompt assembly, compaction, and artifacts (complete)**
**M11 — Centralized tool execution pipeline, sandbox backend, and concurrency (complete)**
**M12 — LLM streaming protocol v2, cancellation, and fault/replay test support (complete)**
**M13 — Concrete provider adapters and external credential resolution (complete)**
**M14 — Plugin kernel 2.0: services, effects, scopes, and layered configuration (complete)**
**M15 — Orchestration 2.0: skills catalog, durable subagents, teams, planning (complete)**
**M16 — UI-neutral control protocol, CLI/headless profiles, and Emacs adapter (complete)**
**M17 — External integrations: MCP and LSP tools (complete)**
**M18 — Observability, quality gates, and distribution hardening (complete)**
**M19 — Default runtime assembly, Profile v2, and MCP/tool wiring (complete)**
**M20 — Core built-in tools and guarded execution (complete)**
**M21 — Interactive CLI/TUI, streaming events, cancellation, and approvals (complete)**
**M22 — Headless automation, session lifecycle UX, and context visibility (complete)**
**M23 — Orchestration productization: skills, planning, tasks, jobs, subagents, workflows (complete)**
**M24 — Plugin/profile management, bundles/patches, and distribution UX (complete)**
**M25 — External protocols, attachments, and advanced execution (complete; M25.1–M25.5)**
**Productization wrap-up — E2E acceptance, performance/stability baseline, and user docs (complete)**
**Optional live acceptance — real provider + user market-data MCP template with cost warning and user-priced token estimate (complete; opt-in)**
**Market-data MCP health — diagnostics command, profile template, and local wrapper example (complete; no LLM API key)**
**Bilingual RFC series and glossary — 18 English/Chinese RFC pairs plus terminology reference (complete; docs/rfcs)**

M1 delivers:

- Declarative plugin configuration with defaults, required keys, and type
  validation.
- Structured lifecycle events and isolated observers, including a built-in
  recording observer.
- Context-injected diagnostics with null, stream, and recording sinks.
- Read-only kernel/plugin snapshots and human-readable descriptions.
- Plugin descriptor manifests (`plugin.sexp`), discovery, catalog, and ASDF
  loading without automatic start.
- Dynamic start, stop, unload, and replace operations with dependency checks.
- Optional dependencies, minimum/maximum version requirements, and aggregated
  missing-dependency reporting.

M2 delivers:

- Provider-independent message, request, response, token usage, and stream
  event models with validation.
- Generic-function protocol for completion and streaming plus `collect-llm-stream`.
- Provider registry resolved through the kernel context.
- Deterministic scripted fake provider for tests and local development.
- Retry policy with exponential backoff, per-attempt timeout handling,
  rate-limit `retry-after` support, and canonical provider error mapping.
- Context diagnostics integration for retry warnings; no hardcoded credentials.

M3 delivers:

- Tool call, parameter, and definition models with argument schema validation.
- Separate tool definition registry and tool executor (`execute-tool-call`).
- Conversation model and agent state with explicit context/provider injection.
- Bounded model → tool call → observation turn loop with max-turn protection.
- Structured model-step and tool-step traces with statuses and conditions.
- Tool failures converted to error observations so the loop can continue;
  provider failures recorded as errored model steps and re-signaled.

M4 delivers:

- Explicit `<tool-permission>` declarations registered on the executor,
  covering allowed filesystem read/write roots, process executables, process
  working directories, risk level, and approval requirements.
- Approval request model and hook protocol (`request-tool-approval`),
  including allow-all, deny-all, and function hooks; high-risk tools require
  approval before their handler runs.
- Filesystem boundary helpers (`authorize-tool-path`, `read-tool-file`,
  `write-tool-file`) with canonical-path containment, symlink resolution, and
  untrusted input checks.
- Process boundary helper (`run-tool-process`) with executable allowlists,
  working-directory containment, no shell invocation, explicit arguments, and
  a clean non-inherited environment.
- Executor enforcement order: unknown handler → argument validation → active
  permission binding → approval gate → handler invocation, with permission
  context restored on success or failure.
- New FiveAM security suite covering permission declarations, approvals,
  filesystem escapes/traversal/symlinks, process allowlists/environment, and
  agent integration for denied tool steps.

M5 delivers:

- `lisp-harness/session` system with immutable `<session>` snapshots capturing
  chronological conversation messages and model/tool trace steps plus metadata.
- Pluggable `<session-store>` generic protocol (`session-store-save`,
  `session-store-load`, `session-store-delete`, `session-store-ids`,
  `session-store-contains-p`) resolved through the kernel context.
- In-memory store preserving insertion order and a file store writing one
  safely read S-expression per session with atomic replacement.
- Serialization for messages, tool calls, completion requests/responses, token
  usage, tool definitions/parameters, trace steps, and error condition metadata;
  stored files are read with `*read-eval*` disabled and validated strictly.
- Replay and inspection utilities (`session-from-agent`,
  `restore-session-conversation`, `restore-session-trace`, `replay-session`,
  `session-summary`, `describe-session`) plus agent persistence helpers.
- Session FiveAM suite covering validation, agent snapshots, memory/file store
  round trips, malformed/traversal/eval-injection file handling, condition
  replay, context resolution, and replay isolation.

M6 delivers:

- `lisp-harness/orchestration` system with reusable `<skill>` instruction
  bundles, a `<skill-registry>`, deterministic keyword/id/name selection
  (`select-skill`, `select-skills`), prompt rendering, descriptor loading from
  `skill.sexp` files (inline or `instructions-file`), and context-resolved
  skill registries.
- `<workflow-step>`/`<workflow>` sequential definitions and
  `<workflow-registry>`; prompt templates supporting `{{input}}`,
  `{{previous}}`, and `{{step:ID}}`; skill-prefixed prompts; agent-factory
  execution with per-step/workflow `max-turns`; structured step/run results
  with first-error stopping.
- Isolated bounded subagents: `<subagent>` specifications, fresh child contexts
  cloned from parent provider registries, `<budgeted-tool-executor>` enforcing
  `max-tool-calls`, agent `max-turns` budgets, structured
  `<subagent-run-result>` with captured errors/budget flags/agent/context, and
  sequential multi-task orchestration with fresh contexts/budgets per task.
- New `:lisp-harness.orchestration` FiveAM suite covering skills, descriptor
  loading/security, selection, workflows, templates, errors, max-turns budgets,
  subagent isolation, tool/turn budgets, and task orchestration.

M7 delivers:

- `lisp-harness/control` system with an explicit `<control-plane>` registry for
  kernels, agents, and session stores, duplicate/unknown-id conditions, and an
  optional default plane for SLY/SLIME/Emacs entry points.
- SLY/SLIME-friendly read-only control commands returning deterministic
  inspection plists or formatted strings for kernel state/plugins, session
  lists/details, agent lists, and agent conversation/trace inspection.
- Project-local Emacs package `emacs/lisp-harness.el` using `sly-eval`,
  `slime-eval`, or an injected `lisp-harness-eval-function`, with read-only
  `lisp-harness-mode` buffers, refresh (`g`), and commands:
  `lisp-harness-kernel`, `lisp-harness-plugins`, `lisp-harness-sessions`,
  `lisp-harness-session`, `lisp-harness-agents`, `lisp-harness-agent-trace`.
- Emacs ERT tests (`emacs/lisp-harness-test.el`) and
  `scripts/check-emacs.sh`, which byte-compiles with warnings as errors in a
  temporary directory and runs the ERT suite; `scripts/check.sh` invokes it
  when Emacs is available.

M8 delivers:

- Serializable `<session-event>` classes for turn/step boundaries, messages
  (including `:developer`), tool-schema snapshots, assistant attempts/streams,
  tool calls, permissions, approvals, side-effect intents, results, retries,
  interruptions, and closers.
- Append-only `<session-log>` with sequence assignment, validation, freezing,
  derived model-message/conversation/trace projections, event-log replay, and
  recovery of unmatched tools/steps/turns as `:unknown` outcomes.
- Event-backed `<conversation>` and `<agent-trace>` compatibility views,
  optional agent resume from an existing event log, and safe S-expression
  event/log codecs in `lisp-harness/session`.
- Explicit `<agent-run-state>` turn/step state machine, per-step tool-schema
  snapshots, agent-owned durable retry attempts using single-attempt LLM
  helpers, and hook points (`pre-step`, `prepare-request`, `request-error`,
  `assistant-stream`, `turn-stopping`).
- Cooperative cancellation tokens, inbox `steer`/`inject`/`followup` controls,
  and tool executor observer events recording permission, approval, and frozen
  argument intent before handler execution.
- New `:lisp-harness.agent.events` FiveAM coverage for event validation,
  freeze/projections, retries, cancellation, hooks, snapshots, inbox controls,
  approval/intent ordering, recovery, streaming, log resume, and serialization.

M9 delivers:

- Durable `<session-backend>` and `<session-handle>` APIs with `:read`/`:write`
  modes, single-writer ownership, bounded write-behind batching, checkpoints,
  metadata, bounded event reads, materialization, fork/lineage, and backend
  query/import/delete operations.
- In-memory and file event backends. The file backend stores immutable
  `genN.sexp` generations plus an append-only checksummed `journal.sexp` per
  session directory, truncates torn tails on recovery, atomically materializes
  new generations with fsync, and imports legacy M5 snapshot files.
- Versioned storage format 2, canonical checksums, immutable
  `<session-generation>` values, and adjacent v1 snapshot to v2 event migration
  (`migrate-session-data`, `session-log-from-snapshot`).
- Agent checkpoint seam before model requests and top-level tool side effects,
  plus session helper `make-session-checkpoint-function`.
- Session projections for tool usage, token usage, trace/conversation view, and
  compaction state; event search, metadata/id queries, and balanced session
  forks.
- Deterministic `<session-fixture>` save/load/refresh/replay and LLM
  `<recording-provider>`/`<replay-provider>` wrappers for credential-free
  complete/streaming replay tests.
- New `:lisp-harness.session.m9` FiveAM suite covering handle lifecycle/writer
  locks, batching and checkpoints, torn-tail/crash recovery, immutable
  generations, migration/legacy import, projections, query/search/fork,
  fixtures, and recorded provider replay.

M10 delivers:

- `lisp-harness/context` system with an ordered `<prompt-section-registry>`,
  static/context-resolved prompt sections, replacement/retirement notices, and
  deterministic cache-safe `<prompt-snapshot>` values.
- Bounded workspace instruction chain loading (`AGENTS.md` and configurable
  equivalents), refreshable loader with file-edit detection, and sourced
  `<instruction-event>` durable messages with superseding/retirement behavior.
- Per-model `<context-budget>` and `<context-budget-registry>`, conservative
  `<token-meter>` heuristics calibrated by provider usage anchors, and
  normal/elevated/critical pressure classification.
- Log-only `<compaction-event>` records for region summaries and tool-result
  pruning, deterministic summary generation, `compact-region`, `compact-now`,
  `compact-if-needed`, and provider context-overflow classification/recovery.
- Immutable content-addressed artifacts in memory/file stores with opaque
  `artifact://` locators, retrieval guidance, spill policies for oversized tool
  outputs, durable `<artifact-event>` references, and safe event serialization.
- Agent context-controller seam before model requests, around responses, for
  overflow recovery, and before logging tool observations; `<context-governor>`
  wires metering, compaction, and spill storage into the agent loop.
- New `:lisp-harness.context.governance` FiveAM suite covering prompt snapshots,
  instruction loading/refresh/budgets, token budgets/anchors, artifacts/spill
  persistence, compaction projection/determinism, pressure compaction, overflow
  recovery, and agent tool-output spill replay.

M11 delivers:

- Centralized `execute-tool-call` pipeline with pre-execute waterfall hooks,
  monotonic deny-only guards, one-shot `:ask`/`:never` approval, deep-copied
  frozen argument snapshots, deterministic argument digests, timeout/retry/
  cancellation wrappers, output validation/content projection, and deterministic
  executor metrics.
- Extended `<tool-definition>` metadata: output type/validator, content
  projector, timeout, host mode, concurrency safety (`:parallel-safe` or
  `:exclusive`), and side-effect classification, persisted in tool-schema
  snapshots.
- Fail-closed `<sandbox-policy>` (`:read-only`, `:workspace-write`,
  `:danger-full-access`) with canonical workspace/additional roots and a
  `<sandbox-backend>` protocol reporting `:full`/`:partial`/`:none` enforcement;
  best-effort macOS Seatbelt, Linux bwrap/Landlock, and Windows restricted-token
  backend implementations (unavailable hosts fail closed).
- Cancellable, timeout-bounded process execution with process-tree cleanup,
  sandbox command wrapping, and explicit unknown-outcome semantics
  (`tool-outcome-unknown`) when side-effecting handlers fail ambiguously.
- Durable `<tool-guard-event>`, `<sandbox-event>`, and permission outcome audit
  events with safe replay serialization; cooperative tool cancellation propagated
  from agent cancellation tokens; parallel-safe tool batches with deterministic
  event/result ordering and an agent-level `parallel-tool-execution-p` switch.
- New `:lisp-harness.tools.pipeline` FiveAM suite covering adversarial argument
  immutability, denial/approval invariants, sandbox fail-closed behavior,
  process cancellation/timeout/tree cleanup, audit replay, unknown outcomes,
  deterministic parallel scheduling, and agent cancellation integration.

M12 delivers:

- Provider-neutral content blocks (`<text-block>`, `<reasoning-block>`,
  `<image-block>`, `<file-block>`, `<tool-call-block>`) on assistant messages
  with derived text content and tool calls, plus safe session/recorded
  serialization.
- Closed streaming protocol v2: block start/end, text/reasoning/tool-call deltas,
  usage events, closed terminal finish reasons (`:stop`, `:tool-calls`,
  `:max-tokens`, `:error`, `:aborted`, legacy `:length`), optional timing
  metadata, and terminal error conditions.
- `<stream-block-assembler>` and `<assistant-stream-accumulator>` for ordered
  block assembly, merged tool-call argument deltas, usage, timing, raw events,
  and response/message construction with fail-closed malformed-sequence checks.
- Legacy-to-v2 stream adapter (`provider-stream-v2`,
  `<legacy-stream-v2-adapter>`), cooperative cancellation propagation
  (`<cancellable-llm-stream>`, `llm-stream-cancel`,
  `llm-cancellation-requested-p`), and agent integration converting stream
  cancellation/aborts into durable cancelled attempts.
- Structured provider failures (`kind`, `code`, `request-id`, `message`,
  `status-code`, `retry-after`), `llm-stream-cancelled`, request freezing/digest
  helpers, and single-attempt `stream-v2-once-with-context`; durable replayed
  conditions retain provider failure metadata.
- Extended fake provider scenarios: partial disconnect, stream stall, empty
  response, malformed data, context overflow/rate limit, tool-call deltas,
  cancel-after, and completion content blocks.
- Lossless recording/replay of v2 events, blocks, timings, structured errors,
  and partial stream faults, with deterministic assembled message/event
  equality across replay.
- New `:lisp-harness.llm.stream` FiveAM suite covering blocks/messages, event
  validation, assembler/accumulator, adapters, cancellation/stall handling,
  structured faults, request freezing, recorded/replay parity, and agent v2
  streaming/retry/cancellation/durable log replay.

M13 delivers:

- New separate `lisp-harness/providers` system with concrete DeepSeek Messages
  (Anthropic-compatible) and OpenAI-compatible chat-completions HTTP/SSE
  adapters. Both adapters translate provider wire formats to/from the
  provider-independent completion/request and v2 streaming protocols.
- Credential-reference abstraction (`:credential-reference`,
  `:credential-env`, `:credential-name`) with environment and explicit local
  memory credential providers. Raw secret values are rejected, resolved secrets
  are held only transiently per operation, and config summaries, diagnostics,
  errors, and logs never include secret values.
- Isolated curl-backed HTTP transport: request headers/config are passed through
  curl stdin config, request/response bodies use a private temporary directory,
  timeouts are enforced as idle/total wall-clock limits, cooperative stream
  cancellation terminates the subprocess, and curl/HTTPS failures map to the
  canonical structured provider error hierarchy with redacted messages.
- DeepSeek Messages support: model capability catalog (advisory),
  attribution/user-agent headers, app `X-Title`/`HTTP-Referer` headers,
  message/tool schema conversion, tool-result grouping, non-stream/stream
  parsing, tool-call JSON argument assembly, structured SSE errors, incomplete
  stream detection, `retry-after` parsing (seconds and HTTP-date), and
  context-overflow classification.
- OpenAI-compatible support: configurable base URL/endpoint/model/custom
  headers, optional `stream_options.include_usage`, chat message/tool schema
  conversion, reasoning/content/tool-call delta assembly (including multiple
  tool calls), `[DONE]` handling, and structured failure mapping.
- Declarative provider factory/config (`make-provider-from-config`,
  `install-provider-from-config`), context credential-provider and diagnostics
  injection, provider registry installation/resolution, safe
  `provider-config-summary`, `provider-credential-available-p`, and redacted
  provider diagnostics.
- Mock-server (`sb-bsd-sockets`) FiveAM suite `:lisp-harness.providers` covering
  JSON, credentials/redaction, config/context selection, wire payloads,
  non-stream and SSE success, tool calls, rate limits/retry-after, context
  overflow, malformed/incomplete streams, idle/total timeout, cancellation, and
  diagnostics. Live DeepSeek/OpenAI-compatible E2E tests are opt-in via
  `LISP_HARNESS_LIVE_E2E=1` plus provider API keys and self-skip when keyless.

M14 delivers:

- Reversible `<effect>` disposers with idempotent disposal, failure capture,
  and deterministic reverse-order aggregation (`dispose-effects`).
- Hierarchical `<scope>` objects with inherited/overridden contributions,
  LIFO disposal, child cascade cleanup, isolation between sibling scopes, and
  dynamic plugin lifecycle bindings.
- Named `<service-registry>` definitions with explicit dependencies, inject
  mappings, factory/value definitions, singleton/transient lifetimes, cycle
  detection, cached resolution, and reversible registration effects.
- Typed event registry and `<runtime-event>`/`<event-context>` with `:emit`,
  `:waterfall`, `:parallel`, `:serial`, and `:bail` dispatch modes, listener
  priorities, once listeners, scoped eligibility, isolated errors, and
  kernel-level helpers.
- Scoped tool, provider, skill, and prompt registries; agents and subagents
  accept live scopes and create scoped default tool registries; subagent runs
  create and dispose a fresh child run scope.
- Plugin lifecycle helpers for reversible effects, scoped contributions,
  services, and event listeners that are automatically disposed on stop,
  unload, or failed start.
- Transactional plugin unload and replacement with validation before mutation,
  context snapshot rollback, old-plugin restart on replacement failure,
  rollback diagnostics, and audit records in `kernel-transactions`.
- Layered configuration (`defaults < bundle < profile < project < local`) with
  schema/type validation, defaults/required keys, effective-config and schema
  dumps/renderers, and kernel startup diagnostics.
- Control-plane introspection for layered config, service definitions, and
  transaction records (`kernel-config-data`, `kernel-services-data`,
  `kernel-transactions-data`, and renderers).

M15 delivers:

- Layered skill catalog (`<skill-catalog>`, `<skill-layer>`) with
  `bundled < user < local < project` override priority, deterministic reload and
  provenance, scoped skill resolution, revisioned visibility invalidation, and
  durable model-facing catalog injection through superseding `instruction`
  events.
- Lazy `:skill` loader tool (`skill-loader-tool-definition`,
  `skill-loader-handler`, `install-skill-loader`, `make-skill-loader-executor`)
  that loads full instructions on demand while the catalog message contains
  metadata only.
- Durable task DAG (`<task-store>`, `<task-record>`): task statuses,
  `blockedBy` edges with cycle/unknown checks, owner ids, advisory write scopes,
  compare-and-set revisions, deterministic projections/replay, and model tools
  (`:task_create`, `:task_update`, `:task_query`).
- Planning and background primitives over durable extension events: todo write
  event/tool, soft plan mode plus `:exit_plan` tool, same-session goals with
  continuation counts/messages, background job host with `registered`/`settled`
  lifecycle events, bounded output ring, one-shot/recurring schedules, and job
  tools (`:job_list`, `:job_status`, `:job_run`).
- Managed subagent runtime (`<subagent-manager>`, `<managed-subagent>`): named
  provider registry with local spawn/fork providers, optional external adapter
  interface generics, async handles, durable child session ownership through a
  session backend, fork from parent session history via `session-fork`,
  `max-active-subagents`/`max-depth` limits, name/session-id lookup, message
  delivery, interrupt, wait, cancel, and structured child results with
  name/session/depth/fork metadata.
- Durable sequential workflows: extension-event run/step records, projection
  and replay, structured step outputs through output parsers, cancellation
  tokens, synchronous approval boundaries, and `resume-workflow` from the
  projected next unfinished step without rerunning completed steps.
- Generic safe `<extension-event>` added to the agent event model and session
  serialization codec for deterministic orchestration domain records.
- New FiveAM suite `:lisp-harness.orchestration.m15`
  (`tests/orchestration-m15-tests.lisp`).

M16 delivers:

- Versioned UI-neutral control protocol (`+control-protocol-version+` = 1) with
  safe S-expression envelopes (`make-control-request`, response/error helpers,
  codec with reader-eval disabled and bounded wire data), local auth tokens,
  capability discovery, structured error codes, and request/response validation.
- `<control-host>` owning a control plane, durable session backend, context,
  async agent runs, ordered bounded event ring with cursor follow/reconnect and
  `resync-required` backpressure, polling subscriptions, and snapshots including
  kernels, agents, durable sessions, runs, pending approvals/questions.
- Session lifecycle over durable backends (create/list/get/resume/query/delete),
  agent lifecycle/control (create/register/remove, prompt with async or wait,
  steer, followup, cooperative cancel), and protocol inspection methods
  wrapping existing kernel/plugin/config/session/agent inspection.
- Approval and question roundtrips: host approval hook emits
  `approval.requested`, blocks tool execution until `approval/decide` (or
  timeout/run cancellation), and emits `approval.decided`; question
  ask/list/answer with pending/timeout waits and events.
- Local line-delimited stdio and loopback TCP (`127.0.0.1`) transports with
  local auth enforcement and structured malformed-request responses.
- Protocol-backed Emacs adapter (`lisp-harness-protocol-transport-function`,
  snapshot/events/approvals buffers and commands, approval prompt flow) while
  retaining legacy SLY/SLIME inspection commands when no transport is set.
- Separate `lisp-harness/cli` system with safe S-expression headless profile
  loader (profile provider configs, plugin directory loading, durable session
  directory), one-shot `run` and interactive `chat` modes, session commands,
  config/schema/diagnostics dumps, `serve` stdio control server, documented
  exit codes, and executable wrapper `scripts/lisp-harness`.
- New FiveAM suites `:lisp-harness.control.m16` and `:lisp-harness.cli`, plus
  protocol/approval ERT coverage and CLI smoke checks in `scripts/check.sh`.

M17 delivers:

- Separate `lisp-harness/integrations` system with MCP stdio and Streamable
  HTTP (JSON/SSE) clients, initialize protocol negotiation, paginated tool and
  resource discovery, JSON Schema subset validation, tool-call result
  projection, bounded payload/result sizes, structured MCP conditions, and
  cooperative timeout/cancellation handling.
- MCP manager with settings-driven server configurations, eager/lazy tool
  loading, allow/deny tool filters (exact and trailing `*`), resource tools,
  server-instruction prompt sections, pipeline-registered scoped tools, and
  per-server diagnostics.
- LSP Content-Length JSON-RPC client for local language servers plus an LSP
  manager/tool installer for definition, references, document symbols,
  workspace symbols, and pull diagnostics. Tools are normal read-only remote
  tool definitions whose paths pass the M11 permission/sandbox boundary and are
  confined to the selected server's canonical workspace roots.
- Untrusted external arguments/results are schema-validated and normalized;
  MCP tools run through the existing approval/guard/observer/pipeline path;
  large MCP outputs flow through M10 spill/artifact persistence and replay.
- Deterministic mock SBCL MCP/LSP server (`tests/mock-integration-server.lisp`)
  and FiveAM suite `:lisp-harness.integrations`
  (`tests/integrations-m17-tests.lisp`) covering stdio/HTTP/SSE transports,
  pagination, filtering, lazy loading, path denial, timeout/cancellation,
  malformed payloads, pipeline approval/guards, and durable spill replay.

M18 delivers:

- Runtime version metadata (`lisp-harness-version-string`, `lisp-harness-runtime-info`), a root `VERSION` file (`0.1.0`), and release suffix reporting in the CLI.
- Control-host and CLI session-inspection surfaces: `:session/projection`, `:session/search`, `:errors`, `:inspect/error-codes`, and `:diagnostics/report`, plus CLI `sessions projection`, `sessions search`, `errors`, and `diagnostics report`.
- A structured control-protocol/provider error-code reference (`docs/error-codes.md`) and diagnostics report combining runtime info, protocol version, capabilities, session/backend diagnostics, and error codes.
- Separate `lisp-harness/observability` ASDF system with an optional OTLP/HTTP JSON log exporter (injected transport or curl fallback, endpoint/header validation, batching, bounded records, typed errors) and CLI `export otlp SESSION-ID --endpoint URL [--header K=V] [--max-records N]`.
- Deterministic session fixture (`tests/fixtures/m18-session.sexp`) and replay/fault matrix suite `:lisp-harness.hardening` covering fixture byte-identical refresh, recorded-provider replay/rewind/exhaustion, provider fault kinds and mid-stream faults, projections/search/diagnostics, OTLP payload/export, and CLI observability commands.
- Quality-gate scripts: deterministic `scripts/bench.sh`, SBCL `sb-cover` LCOV coverage gate `scripts/check-coverage.sh`, reproducible source archive and standalone SBCL executable builders (`scripts/build-release.sh`, `scripts/build-executable.sh`, `scripts/check-release.sh`), all wired into `scripts/check.sh`.
- Release documentation (`docs/release-notes.md`) and observability documentation (`docs/observability.md`).

M19 delivers:

- A new `lisp-harness/runtime` ASDF system (`src/runtime/`) that assembles the
  default runtime from a validated `<runtime-config>`: provider-compatible
  context wiring, prompt registry, workspace instruction loader, budget
  registry/token meters, compaction/spill policies, artifact store, tool
  registry/executor, permission/sandbox defaults, skill registry, and
  MCP/LSP managers with startup diagnostics and cleanup.
- Safe Profile v2 schema and validation for `:workspace-root`,
  `:workspace-directory`, `:additional-roots`, `:sandbox-mode`,
  `:approval-policy`, `:allow-network-p`, `:mcp-servers`, `:lsp-servers`,
  `:skill-directories`, `:enabled-tools`, `:disabled-tools`,
  `:instruction-files`/bounds, and nested `:context` budget/compaction/spill/
  artifact settings. Unknown/duplicate keys, unsafe values, duplicate servers,
  bad paths, and invalid configs fail with config exit code `4`; effective
  dumps redact environment values and HTTP header values.
- Control-host agent factory wiring: the host prepares durable session handles
  and event logs, passes `:EVENT-LOG`, `:SESSION-HANDLE`, `:HOOKS`, and
  `:SESSION-CREATED-P` to the factory, and the CLI `run`/`chat`/`serve` paths
  create agents from the assembled runtime instead of an empty tool executor.
- Context governance is active by default for assembled agents: system prompt
  sections (including MCP server instructions), workspace instruction events,
  token-meter budgets, compaction/pruning policy, and tool-output spill/
  artifact storage. Runtime context keys expose the runtime, tool registry,
  and tool executor so plugins loaded after assembly can contribute tools.
- MCP/LSP profile startup with per-server error isolation, diagnostics,
  `:disabled-tools`/`:enabled-tools` filtering, and manager close on CLI
  teardown; `config dump`, `schema dump`, and `diagnostics` include effective
  runtime configuration, schema, and live manager diagnostics.
- New FiveAM suite `:lisp-harness.runtime.m19` (`tests/runtime-m19-tests.lisp`)
  covering profile/runtime validation and redaction, default agent assembly
  with mock MCP tool calls and an MCP-compatible plugin tool contribution,
  workspace instructions, token budgets/compaction/spill policies, malformed
  MCP server isolation, LSP tool installation, tool filters, and CLI profile
  file run/config/schema/diagnostics flows.

M20 delivers:

- A new `lisp-harness/builtins` ASDF system (`src/builtins/`) registering the
  default tool catalog during runtime assembly: `read`, `write`, `edit`,
  `apply_patch`, `glob`, `grep`, `bash`, `web_fetch`, `web_search`,
  `ask_user_question`, and `read_artifact`. Definitions remain separate from
  handlers, and all calls flow through the M11 centralized pipeline,
  permissions, approval policy, sandbox, cancellation, metrics, and audit
  events.
- Filesystem tools with canonical workspace and additional-root containment,
  symlink-safe authorization and traversal, bounded line/byte output, atomic
  multi-edit patching, safe parent-directory creation, literal/simple-regex
  grep with include filters, glob `**` matching, and artifact spill/retrieval
  for large files.
- One-shot guarded `bash` execution via `/bin/sh -c` with explicit clean
  environment, working-directory containment, timeout, cooperative
  cancellation, process-tree cleanup, sandbox wrapping, and bounded
  stdout/stderr.
- Injectable web transport seam plus curl fallback, bounded redirects/content/
  timeout, allowed/denied domain and private-network policy, sandbox network
  enforcement, untrusted external-content wrapping, and explicit search backend
  configuration (`:tavily` via environment credential reference or injected
  search function; no hardcoded credentials).
- `ask_user_question` backed by the control host question roundtrip
  (`question.requested`/`question.answered`, client answer, timeout, and run
  cancellation), plus an artifact retrieval tool for spilled session content.
- Profile v2 `:web` configuration, sanitized effective config/schema/
  diagnostics, default risk/approval policy (`read` low, edits medium,
  `bash` high requiring approval), enable/disable filters, and the
  `:lisp-harness.builtins.m20` FiveAM suite (179 checks) including a
  deterministic US-equity quant reference flow over mock MCP market/news tools,
  mock web transport, shell calculation, durable session replay, and denial
  paths.


M21 delivers:

- Control-host live event bridging: agent assistant-stream chunks become
  `assistant.delta` / `assistant.tool-call-delta` / `assistant.usage` /
  `assistant.stream-finished` / `assistant.block` events; pre-step/tool-event
  hooks add `turn.started`, `step.started`, `tool.requested`, `tool.started`,
  `tool.finished`, `tool.denied`, `tool.failed`, `step.finished`, and
  `turn.finished` over the same bounded ordered ring with cursor/resync
  semantics; run summaries gain token usage; additive capabilities advertise
  `:live-events`, `:streaming`, `:human-commands`, and `:interactive-control`.
- Streaming terminal client for `run`/`chat`: incremental assistant text,
  tool progress/result previews, usage/step/turn/status lines, error/cancel
  reporting, cooperative Ctrl-C cancellation (SBCL signal handler), `--stream`/
  `--no-stream` overrides, and non-TTY final-message fallback.
- Interactive approval and question UI: tool/arguments/risk prompts with
  approve/deny in a terminal, question answer prompts, and fail-safe
  non-interactive behavior (auto-deny approvals, auto-answer questions with a
  clear notice) plus host approval timeouts that fail closed without hanging.
- CLI permission controls: `--permission-mode` (`read-only`,
  `workspace-write`, `danger-full-access`), `--approval-policy` (`ask`,
  `never`), and repeatable `--add-dir DIR`; overrides rebuild the runtime
  configuration while preserving profile/session/provider setup.
- Human/slash command registry in the control plane with
  `control-host-register-human-command`/`control-host-dispatch-human-command`,
  default `/help`, `/session`, `/resume`, `/model`, `/permissions`, `/skills`,
  `/compact`, and `/quit` commands, durable `:human-command` extension events
  in the target session, and model-message isolation.
- Full-screen TUI facade (`chat --tui`, default on TTY, `--plain` for the
  line REPL) with ANSI alternate-screen rendering, scrollback, status bar,
  tool cards, input history/completion helpers, and approval/question prompts
  over the same event stream.
- New FiveAM suite `:lisp-harness.cli.m21` (139 checks) covering live event
  ordering/usage/tool lifecycle, streaming first-token timing, mid-run
  cancellation, approval allow/deny/timeout, non-interactive fail-safe,
  permission presets/add-dir enforcement, slash-command persistence and
  `/resume`, human-command registry extension, and TUI snapshots/completion.

M22 delivers:

- Versioned NDJSON headless mode: `run --json` emits
  `lisp-harness.run.event` v1 envelopes for streaming deltas, usage, tool
  lifecycle, run finish (including final message), attachments, and
  `cli.error`; `run -` reads bounded stdin prompts; `--session-id` aliases
  `--session`; documented exit codes and schema in
  [docs/json-events.md](docs/json-events.md).
- Session lifecycle UX: titles/lineage in summaries/detail; `sessions
  update`, `fork` (cut sequence + lineage metadata), `export` (JSON schema
  `lisp-harness.session.transcript` v1 or Markdown with event-log provenance,
  optional `--output`), `replay`, and a numbered `sessions pick`/`chat
  --pick-session` resume picker; metadata merges preserve events.
- Context/usage visibility: `context [SESSION-ID]` CLI command and `/context`
  slash command show provider/model diagnostics, context budget/pressure,
  estimated tokens, token usage, compaction state/policy/count, prompt
  sections/digest, and workspace instruction sources (optionally with prompt
  text/instruction content); `--compact` compacts before the first prompt and
  emits `agent.compacted`.
- Provider/model UX: `model [PROVIDER-ID]` command and enhanced `/model`
  output surface safe provider summaries, credential availability, model
  capability catalogs/context limits, and reasoning-effort health;
  declarative `:model-capabilities` plists/strings normalize to
  `<model-capability>`; OpenAI-compatible providers accept validated
  `:reasoning-effort` (`:low`/`:medium`/`:high`) in config, request body, and
  summary, while DeepSeek rejects it with a clear config error.
- Bounded text attachments and workspace completion: repeatable `--attach` and
  inline `@path` ingestion (max 4 files, 64 KiB each, 128 KiB total, UTF-8,
  NUL/binary rejection, canonical workspace/additional-root containment),
  annotated prompt blocks, `attachment.ingested` events, and deterministic
  `@` file completion in the TUI/helper; binary/image attachments remain
  M25.2 (`--image`/`--file` with the bounded multimodal store; `--attach`
  itself stays UTF-8 text only).
- New FiveAM suite `:lisp-harness.cli.m22` (133 checks) covering NDJSON
  streaming/stdin/errors, session id resume/replay, fork/export/update/picker,
  context/model visibility, reasoning-effort/config validation, control
  methods/agent context, and attachment bounds/completion/events.

M23 delivers:

- Runtime orchestration productization through `src/orchestration/product.lisp`:
  `<orchestration-runtime>` and per-session `<orchestration-session-state>`
  bind layered skill catalogs, workflow registries, task DAG stores, job
  managers, and managed subagent managers to assembled runtime agents.
- Model-facing orchestration tools registered by default and filterable via
  `:enabled-tools`/`:disabled-tools`: `skill`; `todo_write`, `plan_enter`,
  `exit_plan_mode`, `goal_get/set/continue/complete/cancel`;
  `task_create/update/query`; `job_list/status/run/run_due`;
  `subagent_spawn/fork/list/status/wait/message/cancel/interrupt`; and
  `workflow_list/status/run/resume` (28 tools), all reusing the existing
  tool pipeline, permissions, audit, and durable extension events.
- Layered skill discovery from user (`~/.lisp-harness/skills`), workspace,
  project, and profile `:skill-directories`; durable catalog prompt injection
  per agent/session; lazy `skill` loading; and `skills list/reload` / `/skill`
  reload without restarting the runtime.
- Durable planning, goal, task DAG, and background job projections with
  cross-session runtime job templates (`runtime-register-job`), `/plan`,
  `/todos`, `/goal`, `/tasks`, `/jobs`, `/orchestration` slash commands, and
  CLI `orchestration [SESSION-ID]` / `orchestration --json`.
- Managed subagent tools with local/fork providers, capacity/depth bounds from
  `:subagent-max-active`/`:subagent-max-depth`, optional file-backed child
  session storage (`:subagent-session-directory`), parent-visible durable
  `:subagent` extension projections, and `/subagents` cancel/interrupt.
- Workflow descriptor loading from `workflows/<id>/workflow.sexp` plus
  `:workflow-directories` (later directories override earlier), `workflows
  list/run/resume/status` CLI, `/workflow`, model tools, structured outputs,
  cancellation/resume, and durable replayable run/step events; programmatic
  workflows keep Lisp output parsers via `runtime-register-workflow`.
- Control-host M23 surfaces: session projection/detail include `:orchestration`;
  snapshot includes the orchestration runtime report; capabilities advertise
  `:orchestration`, `:skill-catalog`, `:tasks`, `:jobs`, `:subagents`,
  `:workflows`, `:workflow-runs`; additive methods `:orchestration/get`,
  `:orchestration/skills/reload`, `:orchestration/workflow/run`,
  `:orchestration/workflow/resume`, `:orchestration/subagents`, and
  `:orchestration/subagent/cancel`; tool completion emits
  `:orchestration.updated` events with the session state; TUI status fields and
  lines render plan/goal/todos/tasks/jobs/subagents/workflows.
- New FiveAM suite `:lisp-harness.orchestration.m23` (238 checks) covering
  skill layering/reload, planning/goals/tasks/jobs, task DAG CAS/readiness,
  subagent spawn/fork/wait/cancel/depth bounds, workflow descriptors/CLI/
  control/cancel/resume, NDJSON events, durable projections, and TUI rendering.

M24 delivers:

- Layered safe profile composition in new `lisp-harness/management` system
  (`src/management/profile.lisp`): shipped defaults (`:bundle` defaults,
  workspace-write/ask, max-turns 8), shipped compositions `headless`/`tui`/
  `serve` (`--composition`), `:extends` profile inheritance chains, `:patches`
  overlays, repeatable CLI `--patch FILE`, ordered provenance layers with
  priority/source, deep merging for `:context`/`:web`, control-key stripping,
  cycle/depth/unsafe-file validation, `--dump-config`, `--dump-default-config`,
  and `--dump-config-schema` (profile/runtime/bundle schema), while keeping
  `*read-eval*` disabled and raw secrets rejected.
- Default pluggable runtime bundles (`:builtin-tools`, `:workspace-instructions`,
  `:orchestration`, `:mcp`, `:lsp`) configurable through profile keys
  `:bundles`/`:disabled-bundles` or `make-runtime-config`; disabled bundles gate
  built-in tools, workspace instructions, orchestration/skills/workflows/
  subagents, and MCP/LSP managers, report enabled/disabled definitions, and are
  visible in runtime diagnostics/effective config without putting capability
  knowledge into the kernel.
- Local plugin management CLI and store (`~/.lisp-harness/plugins/` by default,
  profile `:plugin-directory`/`:plugin-directories`, CLI `--plugin-dir`):
  `plugin list`, `plugin add PATH|--system SYSTEM --id ID --factory FACTORY`,
  `plugin remove ID`, `plugin why ID`, `plugin doctor [ID]`, `plugin reload ID`,
  and `plugin restart ID` with `--force`, descriptor/catalog validation,
  transactionally copied installs, safe ID/path checks, and kernel
  transactional replace/restart diagnostics.
- Health and reload UX (`src/management/health.lisp`): runtime
  `runtime-reload-mcp`/`runtime-reload-lsp`/`runtime-reload-skills` with old
  tool removal, server restart, rollback on startup failure, and
  `:bundle-disabled` reasons; `runtime-reload-all`; combined
  `management-health-report` (runtime/MCP/LSP/tools, kernel/plugin state,
  plugin doctor, composition layers, bundles, issues); CLI `health [--json]` and
  `reload [all|skills|mcp|lsp]`; text formatters and degraded/not-started
  diagnostics.
- Distribution hardening: checked-in `.github/workflows/check.yml` mirroring
  `scripts/check.sh` (Quicklisp/FiveAM setup, SBCL/Emacs/curl, release artifact
  upload), `scripts/build-release.sh` derives the manifest release from
  `src/kernel/version.lisp` (M24), and M24 installation/profile/plugin notes.
- New FiveAM suite `:lisp-harness.management.m24` (200 checks) covering layered
  composition/patches/compositions/dumps/schema, bundle gating/reporting,
  plugin store install/remove/why/doctor/reload/restart and CLI, MCP/LSP/skill
  reload with mock servers, health/degraded reports, and diagnostics output.

M25.1 delivers external protocol adapters over the existing M16 control host:

- New `lisp-harness/protocols` system (`src/protocols/`): JSON-RPC 2.0 codec,
  error mapping, minimal line-oriented stdio client, JSON/control wire
  conversion, and `<control-adapter>` authenticating internal calls with the
  host token (no kernel or runtime changes).
- ACP stdio server (`make-acp-server`, `acp-serve-stream`) over line-delimited
  JSON-RPC 2.0: `initialize`, `session/new`, `session/load` (resumes durable
  control sessions and replays user/assistant text as `session/update`),
  `session/prompt` with async control runs translated into `agent_message_chunk`
  / `agent_thought_chunk` / `tool_call` / `tool_call_update` notifications,
  `session/cancel` notification/request cancellation, and approval bridging via
  `session/request_permission` -> control `:approval/decide`. Text prompt
  content only; non-empty ACP `mcpServers` are rejected with profile guidance.
- SDK JSON-RPC 2.0 stdio endpoint (`make-sdk-server`, `sdk-serve-stream`):
  `initialize`, `ping`, `shutdown`, explicit `control/call` (method + params),
  and direct control-method dispatch (e.g. `session/create`, `session/list`,
  `snapshot`) with JSON params/results, JSON-RPC error mapping, and
  incremental line handling.
- CLI `serve [control|acp|sdk]` selects the existing S-expression control
  transport (still requires auth token), ACP stdio, or SDK JSON-RPC stdio;
  ACP/SDK stdio modes are local-trust adapters that use the profile's provider/
  model/max-turns defaults and authenticate internally to the control host.
- Control `:agent/create` accepts optional `:streaming-p` so adapters can enable
  token streaming without changing existing callers.
- New FiveAM suite `:lisp-harness.protocols.m25` (78 checks) covers codec/error
  mapping/client, SDK endpoint and `serve sdk` CLI smoke, ACP initialize/session/
  prompt streaming/load replay/errors, cancellation, approval bridge, and
  `serve acp` CLI smoke.

M25.2 delivers multimodal attachments and bounded local attachment storage:

- New `lisp-harness/attachments` system (`src/attachments/`): base64
  encode/decode, deterministic FNV-1a digest, PNG/JPEG/GIF/WebP media sniffing,
  immutable `<attachment>` records with `attachment://id` locators, and a
  bounded memory- or file-backed `<attachment-store>` (defaults: 8 files,
  2 MiB/image, 1 MiB/file, 4 MiB total; deduplication, per-kind/total/count
  checks, persisted `.bytes`/`.meta` files). `attachment->image-block` and
  `attachment->file-block` produce base64 `:data` payloads by default.
- LLM model/content blocks: user messages accept ordered text/image/file content
  blocks; `<image-block>`/`<file-block>` carry optional bounded base64 `:data`;
  session snapshots, recorded/fake providers preserve data and request digests
  include it when present. System/developer/tool messages still reject blocks.
- Provider payload conversion: DeepSeek user messages encode text/image/document
  content arrays with base64 `source` (or URL when no inline data); existing
  assistant encoding is unchanged. OpenAI-compatible user messages encode
  `text`, `image_url` (data URI or URI), and `file` parts (data URI when
  inline, otherwise a textual file placeholder).
- Runtime/profile config: `:attachment-directory`, `:attachment-max-files`,
  `:attachment-max-image-bytes`, `:attachment-max-file-bytes`, and
  `:attachment-max-total-bytes`; runtime accepts an injected
  `:attachment-store`, exposes `runtime-attachment-store`, passes the shared
  store to built-in tools, and reports `:attachments` in effective config and
  diagnostics.
- Built-in `read_image` tool (`src/builtins/image.lisp`): low-risk read-root
  permission (no approval), workspace containment/symlink protection, image
  validation, bounded ingestion into the runtime attachment store, and JSON
  descriptor metadata (`attachment_id`, `locator`, `kind`, `media_type`,
  `size`, `digest`, `alt_text`). It executes through the standard built-in
  permission/audit pipeline and returns metadata, not a model-visible image
  block.
- CLI `run`/`chat` `--image FILE` and `--file FILE` (repeatable): ingest bounded
  workspace-contained attachments through the runtime store, emit
  `attachment.ingested` events with kind/media-type/attachment-id/locator, and
  send user image/file content blocks with prompt text. Existing `--attach`
  UTF-8 text semantics are preserved; chat media applies to the next prompt and
  clears after submission.
- Control host `:agent/prompt` accepts optional `:content-blocks` wire plists
  (`:type :text|:image|:file`) and `control-host-start-agent-prompt`/
  `control-host-prompt` accept `:content-blocks` block objects; empty prompt
  strings are allowed when blocks are present.
- New FiveAM suite `:lisp-harness.multimodal.m25` (164 checks) covers
  base64/media sniffing, store dedup/bounds/persistence, block/model/session
  roundtrips, DeepSeek/OpenAI payloads, CLI `--image`/`--file` (run and chat),
  control content blocks, and guarded `read_image` behavior.

M25.3 delivers advanced execution tools and adapters over the existing runtime/tool pipeline:

- New `lisp-harness/execution` system (`src/execution/`):
  - `<terminal-config>` and `<terminal-manager>`: persistent shell sessions over
    PTY (SBCL `run-program :pty`) or pipes with background reader threads,
    bounded pending buffers/output bytes, cancellation-aware waits, session
    limits, close/close-all, and safe session summaries.
  - `<run-code-config>`: configured external language allowlist with default
    shell/Lisp/Python/Node discovery (Python/Node only when present), source,
    timeout, and output bounds; scripts always execute in child processes, never
    in the harness Lisp image.
  - `<worktree-config>` and `<worktree-manager>`: git worktrees under a safe
    workspace-relative directory, per-agent active worktree state, create/
    enter/exit/list/remove operations, counts/path/symlink containment, and
    permission-gated git commands.
  - `<browser-adapter>` / `<computer-use-adapter>` protocols with fail-closed
    disabled defaults, function-backed adapters for trusted injection, HTTP(S)
    URL validation, active browser session tracking, and action/argument checks.
  - `<advanced-execution>` facade combining configs, managers, adapters,
    workspace resolution, close, and safe execution report.
- Built-in tools (`src/builtins/advanced.lisp`): `terminal_open`, `terminal_send`,
  `terminal_read`, `terminal_close`, `terminal_list`, `run_code`, `browser`,
  `computer`, `worktree_create`, `worktree_enter`, `worktree_exit`,
  `worktree_list`, and `worktree_remove` (13 tools). High-risk process/computer/
  git operations require approval; every tool runs through the existing
  permission, approval, fail-closed sandbox, audit observer, timeout/cancellation,
  output validation, and M10 spill/artifact pipeline.
- Runtime/workspace integration: profile/runtime keys `:terminal`, `:run-code`,
  and `:worktrees` validate into execution configs; `make-runtime` accepts
  `:execution`, `:browser-adapter`, and `:computer-use-adapter`, shares
  `runtime-execution`, reports `:execution` in effective config/schema/diagnostics,
  and closes terminal/browser sessions on runtime close. Built-in filesystem,
  image, bash, terminal, and run_code handlers resolve the active workspace
  through the worktree manager, so `worktree_enter` redirects subsequent tool
  calls without changing global process state.
- `run_code` writes a uniquely named bounded script under the active workspace,
  runs the configured executable through `prepare-tool-process`/`run-tool-process`
  (permission allowlist, sandbox wrapper, clean environment, timeout/cancel,
  output bounds), formats language/exit/stdout/stderr, and always cleans up the
  script. `:arguments` appends explicit argv entries; unsupported languages are
  rejected with the available language list.
- Terminal tools return bounded JSON summaries/output and reuse spill artifacts
  for oversized results; shell/TTY sessions are runtime-owned and terminated by
  `runtime-close`. Browser/computer tools return JSON adapter results and remain
  disabled/fail-closed unless a trusted adapter is injected.
- Worktree tools create/remove real git worktrees with safe names, optional
  branches, max-worktree limits, and per-agent active enter/exit switching;
  worktree directories must remain under the workspace root and symlink escapes
  fail closed.
- New FiveAM suite `:lisp-harness.execution.m25` (173 checks) covers execution
  config/schema/wiring, persistent pipe/PTY terminal state/bounds/policy,
  run_code languages/bounds/approval/sandbox/timeout/cleanup, browser/computer
  adapters/network policy/audit, worktree create/enter/exit/remove/symlink
  rejection, and advanced-tool output spill reuse.

M25.4 delivers advanced LSP/MCP capabilities while preserving M17–M25.3 behavior:

- **MCP prompt templates:** paginated `prompts/list` and `prompts/get` client
  APIs (`mcp-client-list-prompts`, `mcp-client-get-prompt`) with validated
  prompt descriptors/arguments and bounded text/resource content projection;
  managers install `MCP__<SERVER>__LIST_PROMPTS` and `__GET_PROMPT` tools when
  the server advertises the `prompts` capability, using the standard
  permission/approval/audit/timeout pipeline.
- **MCP resource subscriptions and notifications:** client capability
  advertisement, `resources/subscribe`/`unsubscribe`, bounded notification
  queue/accessors, best-effort `mcp-client-poll-notifications` (optionally
  ping-flushing stdio input), and manager tools `SUBSCRIBE_RESOURCE`,
  `UNSUBSCRIBE_RESOURCE`, and `POLL_NOTIFICATIONS` when the server advertises
  subscription support. Update notifications are captured while reading
  responses or during an explicit ping poll.
- **MCP elicitation:** stdio server-initiated `elicitation/create` requests
  validate the flat primitive `requestedSchema`, map to the standard tool
  question hook when configured (`:elicitation-policy :ask`), accept validated
  JSON object replies, and fail closed to `decline` with no hook; disabled
  clients advertise no elicitation capability and return JSON-RPC `-32601`.
- **MCP sampling:** opt-in `:sampling-policy :allow` + injected or
  runtime-provider-backed sampling handler (bounded messages/systemPrompt/
  maxTokens/temperature/stopSequences, text content only) advertises client
  sampling capability; runtime builds a provider-registry-backed handler using
  `:mcp-sampling-provider`/`:mcp-sampling-model` (profile provider/model by
  default) and bounded completion requests. Disabled clients return `-32601`.
- **MCP roots:** validated explicit `:roots` directories exposed as
  `file://` URIs, roots capability advertisement, server `roots/list` replies,
  and `mcp-client-set-roots`/`mcp-manager-set-roots` update notifications.
- **MCP OAuth/remote authorization:** HTTP server `:authorization` configs for
  environment bearer tokens, OAuth client-credentials, and refresh-token grants
  (`:token-url`, `:client-id`, `:client-secret-env`, `:refresh-token-env`,
  `:scope`, `:audience`, `:client-auth-method`, `:timeout`). Tokens are cached
  with expiry, retried once on HTTP 401, and never exposed in diagnostics/
  errors; secrets come only from environment references; conflicting raw
  `Authorization` headers are rejected. HTTP server-initiated callbacks remain
  fail-closed/unsupported.
- **LSP document synchronization and guarded editing:** client
  `didOpen`/`didChange`/`didClose`/sync tracking; formatting preview/apply;
  rename preview/apply (`changes`/`documentChanges` text edits); code-action
  listing and apply (workspace edit or `workspace/executeCommand`); workspace
  edits are parsed with UTF-16 position conversion, overlap/bounds/version
  checks, and write-path authorization under the selected server workspace and
  active permission; file create/rename/delete operations are rejected. Server
  `workspace/applyEdit` requests require an explicit per-call handler and
  otherwise return `applied: false`.
- **LSP tools:** 9 new guarded tools (`lsp_open_document`, `lsp_change_document`,
  `lsp_close_document`, `lsp_format`, `lsp_apply_format`, `lsp_rename`,
  `lsp_apply_rename`, `lsp_code_actions`, `lsp_apply_code_action`); apply tools
  are medium risk with approval and read/write workspace roots; capability
  checks return `lsp-capability-error`; diagnostics expose open documents.
- **Config/runtime wiring:** MCP profile keys `:authorization`, `:roots`,
  `:sampling-policy`, `:sampling-max-tokens`, `:elicitation-policy` normalize
  and appear safely in effective config/schema/diagnostics; runtime accepts
  `:mcp-sampling-handler`/`:mcp-sampling-provider`/`:mcp-sampling-model`,
  exposes `runtime-mcp-sampling-handler`, preserves sampling handler across
  MCP reload, and CLI profiles pass provider/model for sampling.
- **Tests:** new `:lisp-harness.integrations.m25` suite (183 checks) covers
  config validation/schema/redaction, bearer/OAuth providers and 401 retry,
  prompts/manager tools, subscriptions/roots/callbacks, elicitation/sampling
  (disabled/invalid/tool-question/runtime provider), LSP sync/format/rename/
  code actions/UTF-16/approval/path/capability checks and unauthorized server
  applyEdit.

M25.5 delivers provider/session ecosystem extensions while preserving M19–M25.4 behavior:

- **Provider capability catalog:** `<model-capability>` adds advisory
  `supports-streaming-v2-p`, `supports-system-prompt-p`, `supports-temperature-p`,
  `supports-max-tokens-p`, `supports-tool-choice-p`, and
  `supports-parallel-tool-calls-p`; `provider-capability-catalog` returns a safe
  provider-level catalog (adapter/model features, default model, models,
  credential availability, summary), with routing providers exposing targets and
  fallback policy. Config plists normalize the new flags, `runtime-model-report`
  includes `:provider-catalog`, and CLI `model` shows the richer capabilities.
- **Model routing/fallback (`src/providers/routing.lisp`):** `<routing-provider>`
  tries ordered provider/model targets with `:fallback-on` failure kinds
  (timeout/rate-limit/transient/response/unexpected/authentication/unknown-
  provider; default configurable, `NIL` disables fallback), request model
  overrides per target, feature-gated targets (`:requires` checked against model
  capability catalogs), attempt records, redacted fallback diagnostics, and
  fail-closed behavior for ineligible/nested routes. `complete`, `stream`, and
  `stream-v2` setup fallback are supported (mid-stream failure propagation is
  unchanged). Profiles accept `:model-routes` config plists and install them
  after `:providers`; route provider defaults derive the first effective model;
  `provider-capability-catalog`/model reports expose routing targets safely.
- **Single-user remote control client (`src/control/client.lisp`):**
  `<control-client>` stream/socket clients with `control-client-request`
  (validated response envelopes/correlation), `control-client-call` (signals
  typed `control-remote-error` with code/details/response), ping/capabilities/
  snapshot/follow helpers with cursor tracking, close/disconnect errors, and
  `connect-control-socket-client` restricted to loopback `127.0.0.1`/`localhost`
  with optional timeout. CLI adds `serve socket [--port N]` (loopback TCP,
  prints the bound address, requires auth token) and `remote` subcommands
  (ping/capabilities/snapshot/follow/approvals/questions/request with safe
  `--params-file`), mapping remote error codes to CLI exit codes. This remains
  a single-user loopback/tunneled adapter, not multi-user deployment.
- **OTLP traces and metrics (`src/observability/telemetry.lisp`):**
  `otlp-trace-payload` derives deterministic turn/step spans (trace/span IDs,
  parent relationships, status, token attributes, timestamps via
  `:timestamp-function` or sequence fallback) from session events;
  `otlp-metrics-payload` derives cumulative session counters and token sums;
  `session-telemetry-summary` returns counts/tokens; `otlp-export-traces`/
  `otlp-export-metrics` and session-handle convenience exporters POST to derived
  or explicit `/v1/traces`/`/v1/metrics` endpoints (`traces-endpoint`/
  `metrics-endpoint` validation); CLI `export otlp --signal logs|traces|metrics`.
- **Tests:** new `:lisp-harness.ecosystem.m25` suite (287 checks) covers
  capability catalog/config/runtime/CLI output, route validation/fallback/
  streaming/feature gating/all-fail/profile loading, socket/stream control
  clients and CLI remote commands, and OTLP trace/metrics payload/export/CLI
  signals.

M14 plugin-kernel capabilities are delivered in `src/kernel/`, with scoped
registries in tools/LLM/orchestration/context and control-plane introspection.
Concrete LLM provider adapters and credential resolution are delivered in
`lisp-harness/providers` (M13). See [docs/roadmap.md](docs/roadmap.md) for the
next milestones.

## Productization, live acceptance, and RFCs

Beyond the milestone series above, the repository includes productization and
documentation work aimed at real-world use:

- **Offline E2E acceptance** — `tests/product-acceptance-tests.lisp` and
  `scripts/check-acceptance.sh` exercise a real CLI subprocess, local HTTP
  OpenAI-compatible SSE provider, built-in tools, durable sessions and resume,
  interactive approval/`bash`, profile MCP stdio integration, and OTLP HTTP
  traces/metrics. See [docs/acceptance.md](docs/acceptance.md).
- **Deterministic performance/stability baseline** — `scripts/benchmark.lisp`
  and `scripts/bench.sh` cover session projection/search/fixture, agent loop,
  runtime assembly/idempotent close, file-backed persistence, and OTLP
  trace/metric derivation with digest/invariant gates; timings are
  informational. See [docs/performance.md](docs/performance.md).
- **Optional live acceptance** — `scripts/check-live-acceptance.sh`,
  `scripts/live-acceptance-verify.lisp`, and
  `profiles/live-acceptance-{deepseek,openai}.sexp.example` provide an explicit
  `LISP_HARNESS_LIVE_E2E=1` opt-in flow for a real provider and a user-edited
  market-data MCP. It prints a cost/token warning, supports `--dry-run`,
  validates preflight, verifies NDJSON/session/MCP results, and optionally
  estimates cost from user-supplied `--price-input-per-million` /
  `--price-output-per-million` / `--price-currency` values (local estimate, not
  a provider invoice). It is never part of `scripts/check.sh` and skips cleanly
  when opt-in gates are absent. See [docs/acceptance.md](docs/acceptance.md).
- **Market-data MCP health** — `scripts/check-market-mcp.sh` diagnoses a
  user-configured MCP server configured in a safe profile without any LLM call
  or provider API key. It reports server readiness and discovered/filtered
  tools, and can optionally execute one tool through the guarded tool pipeline.
  `profiles/market-mcp.sexp.example` and
  `examples/market-data-mcp/market-data-mcp-wrapper.sh.example` show the
  secret-free profile and local env/keychain wrapper pattern.
- **Bilingual RFCs and glossary** — `docs/rfcs/` contains RFC-0001 through
  RFC-0018 in English and Simplified Chinese, plus
  [docs/rfcs/README.md](docs/rfcs/README.md) and
  [docs/rfcs/glossary.md](docs/rfcs/glossary.md). The glossary defines canonical
  Chinese/English terms and RFC references.

## Headless CLI and control protocol

Build/load the CLI system and run the executable wrapper:

```sh
./scripts/lisp-harness help
./scripts/lisp-harness version
```

A safe S-expression profile configures session storage, plugin loading,
provider configs, runtime workspace/sandbox/context settings, and MCP/LSP
servers (raw secrets are never stored in profiles):

```lisp
(:id "local"
 :session-directory "/tmp/lisp-harness-sessions/"
 :plugin-directory "/path/to/lisp-harness/plugins/"
 :start-plugins t
 :workspace-root "/path/to/workspace"
 :sandbox-mode :workspace-write
 :approval-policy :ask
 :allow-network-p t
 :instruction-files ("AGENTS.md" "AGENTS.txt")
 :web (:enabled t
       :allowed-domains ("research.example.com" "api.example.com")
       :denied-domains ("internal.example.com")
       :max-redirects 3
       :max-bytes 65536
       :timeout 15)
 :model-routes
 ((:id :auto
   :targets ((:provider-id :deepseek)
             (:provider-id :backup :model "gpt-4o-mini"))
   :fallback-on (:timeout :rate-limit :transient)))
 :mcp-servers
 ((:id "market-data"
   :transport :stdio
   :command "/usr/local/bin/market-mcp"
   :arguments ("--stdio")
   :environment ((:API_MODE . "readonly"))
   :allow-tools ("quote" "fundamentals")
   :tool-loading-policy :eager))
 :context (:context-window 32768
           :output-reserve 2048
           :keep-recent-turns 2
           :spill-max-inline-bytes 4096)
 :max-turns 8)
```

Typical commands:

```sh
./scripts/lisp-harness --profile profile.sexp sessions create s1 --metadata owner=team
./scripts/lisp-harness --profile profile.sexp sessions list
./scripts/lisp-harness --profile profile.sexp sessions query --metadata owner=team
./scripts/lisp-harness --profile profile.sexp sessions resume s1
./scripts/lisp-harness --profile profile.sexp config dump
./scripts/lisp-harness --profile profile.sexp schema dump
./scripts/lisp-harness --profile profile.sexp diagnostics
./scripts/lisp-harness --profile profile.sexp diagnostics report
./scripts/lisp-harness --profile profile.sexp sessions projection s1 --with-messages --with-trace
./scripts/lisp-harness --profile profile.sexp sessions search s1 fixture --limit 20
./scripts/lisp-harness --profile profile.sexp errors
./scripts/lisp-harness --profile profile.sexp export otlp s1 --endpoint http://127.0.0.1:4318/v1/logs
./scripts/lisp-harness --profile profile.sexp run "hello"
./scripts/lisp-harness --profile profile.sexp --stream run "hello"
./scripts/lisp-harness --profile profile.sexp run --json --stream --session-id s1 "hello"
./scripts/lisp-harness --profile profile.sexp run --json - < task.txt
./scripts/lisp-harness --profile profile.sexp run --attach notes.txt "summarize @notes.txt"
./scripts/lisp-harness --profile profile.sexp sessions update s1 --title "Renamed"
./scripts/lisp-harness --profile profile.sexp sessions fork s1 s2 --title "Fork"
./scripts/lisp-harness --profile profile.sexp sessions export s1 --format markdown --output s1.md
./scripts/lisp-harness --profile profile.sexp sessions export s1 --format json
./scripts/lisp-harness --profile profile.sexp sessions replay s1
./scripts/lisp-harness --profile profile.sexp sessions pick
./scripts/lisp-harness --profile profile.sexp chat --pick-session
./scripts/lisp-harness --profile profile.sexp context s1 --with-instructions
./scripts/lisp-harness --profile profile.sexp model
./scripts/lisp-harness --profile profile.sexp run --compact --json "hello"
./scripts/lisp-harness --profile profile.sexp --permission-mode workspace-write --approval-policy ask --add-dir /data chat
./scripts/lisp-harness --profile profile.sexp chat --tui
./scripts/lisp-harness --profile profile.sexp chat --plain
./scripts/lisp-harness --profile profile.sexp --auth-token "$TOKEN" serve
./scripts/lisp-harness --profile profile.sexp --auth-token "$TOKEN" serve socket --port 0
./scripts/lisp-harness --auth-token "$TOKEN" remote --remote-port 12345 ping
./scripts/lisp-harness --profile profile.sexp export otlp s1 --signal traces --endpoint http://127.0.0.1:4318/v1/logs
./scripts/lisp-harness --profile profile.sexp export otlp s1 --signal metrics --endpoint http://127.0.0.1:4318/v1/logs
```

Exit codes: `0` ok, `1` runtime error, `2` usage, `3` not found, `4`
profile/config error. `serve` speaks the versioned line-delimited control
protocol on stdio and requires a local auth token (`--auth-token` or
`LISP_HARNESS_CONTROL_TOKEN`). In Lisp, construct a host directly:

```lisp
(asdf:load-system "lisp-harness/control")
(let* ((host (lisp-harness.control:make-control-host
              :auth-token "local-secret"
              :context context))
       (response (lisp-harness.control:control-host-call
                  host :snapshot)))
  (getf response :ok))
```

## Requirements

- [SBCL](https://www.sbcl.org/) (tested with 2.6.11)
- ASDF (bundled with SBCL; tested with 3.3.1)
- [Quicklisp](https://www.quicklisp.org/beta/) for FiveAM (tested with 1.4.3)
- Git
- `curl` (default `/usr/bin/curl`) for the M13 HTTP/HTTPS transport and M18
  OTLP export fallback; tests use local mock servers and do not require network
  access
- `git` (release archive construction), `shasum` or `sha256sum` (release
  digests), and optionally GNU `tar` (`gtar`) for byte-reproducible archives;
  the release script falls back to `bsdtar` with normalized mtimes
- SBCL contrib `sb-cover` (bundled with SBCL) for the coverage gate
- Optional: Emacs (for byte-compile/ERT interface checks) and `security`
  (macOS Keychain helper used by the market-data wrapper example)

The project is not installed into Quicklisp's local projects; systems are loaded
directly from the repository's `.asd` files as shown below.

## Quick start

Load the core kernel system:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "lisp-harness.asd"))' \
  --eval '(asdf:load-system "lisp-harness")'
```

Run the example plugin through the manifest loader:

```lisp
(let* ((catalog (lisp-harness.kernel:make-plugin-catalog
                 :descriptors
                 (lisp-harness.kernel:discover-plugin-descriptors #P"plugins/")))
       (kernel (lisp-harness.kernel:make-kernel)))
  (lisp-harness.kernel:catalog-load-plugin catalog :example :kernel kernel)
  (lisp-harness.kernel:kernel-start kernel)
  (lisp-harness.kernel:context-get
   (lisp-harness.kernel:kernel-context kernel)
   lisp-harness.plugin.example:+greeting-service-key+))
```

Run the deterministic fake LLM provider through a context-resolved registry:

```lisp
(asdf:load-system "lisp-harness/llm")
(let* ((context (lisp-harness.kernel:make-context))
       (provider (lisp-harness.llm:make-fake-provider
                  :id :fake
                  :responses (list "hello from fake")))
       (request (lisp-harness.llm:make-completion-request
                 :model "fake-model"
                 :messages (list (lisp-harness.llm:make-user-message "Hi")))))
  (lisp-harness.llm:install-provider-registry
   context
   (lisp-harness.llm:make-provider-registry :providers (list provider)))
  (lisp-harness.llm:complete-with-context context :fake request))
```

Configure a concrete provider from a declarative plist and install it in a
context (credentials are resolved from the referenced environment variable):

```lisp
(asdf:load-system "lisp-harness/providers")
(let ((context (lisp-harness.kernel:make-context)))
  (lisp-harness.providers:install-provider-from-config
   context
   (list :kind :deepseek
         :id :deepseek
         :model "deepseek-chat"
         :credential-env "DEEPSEEK_API_KEY"
         :app-name "my-agent"
         :app-url "https://example.invalid/my-agent"))
  (lisp-harness.llm:complete-with-context
   context :deepseek
   (lisp-harness.llm:make-completion-request
    :model "deepseek-chat"
    :messages (list (lisp-harness.llm:make-user-message "Hello")))))
```

Run a bounded agent turn with a tool call:

```lisp
(asdf:load-system "lisp-harness/agent")
(let* ((provider
         (lisp-harness.llm:make-fake-provider
          :id :fake
          :responses (list (list :tool-calls
                                 (list (list :id "c1" :name :echo
                                             :arguments (list :text "hi"))))
                           "done")))
       (context (lisp-harness.kernel:make-context))
       (definition
         (lisp-harness.tools:make-tool-definition
          :id :echo
          :description "Echo text."
          :parameters (list (lisp-harness.tools:make-tool-parameter
                             :name :text :type 'string :required-p t))))
       (executor
         (lisp-harness.tools:make-tool-executor
          :handlers (list :echo
                          (lambda (arguments execution-context)
                            (declare (ignore execution-context))
                            (format nil "echo:~A" (getf arguments :text))))))
       (agent (lisp-harness.agent:make-agent
               :context context
               :provider-id :fake
               :model "fake-model"
               :system-prompt "You are helpful."
               :tool-registry (lisp-harness.tools:make-tool-registry
                               :definitions (list definition))
               :tool-executor executor)))
  (lisp-harness.llm:install-provider-registry
   context
   (lisp-harness.llm:make-provider-registry :providers (list provider)))
  (lisp-harness.agent:conversation-append-message
   (lisp-harness.agent:agent-conversation agent)
   (lisp-harness.llm:make-user-message "say hi"))
  (lisp-harness.agent:agent-run-result-final-message
   (lisp-harness.agent:run-agent agent)))
```

Persist an agent run (using `agent` from the previous example) and replay it:

```lisp
(asdf:load-system "lisp-harness/session")
(let* ((store (lisp-harness.session:make-memory-session-store))
       (session (lisp-harness.session:persist-agent-session store "demo" agent))
       (replayed (lisp-harness.session:replay-session session)))
  (values (lisp-harness.session:session-message-count session)
          (lisp-harness.agent:conversation-length
           (lisp-harness.session:session-replay-conversation replayed))
          (lisp-harness.agent:agent-trace-length
           (lisp-harness.session:session-replay-trace replayed))))
```

## Emacs interface

In the Lisp image, load `lisp-harness/control` and install an explicit control
plane (the optional default plane is the entry point Emacs commands use):

```lisp
(asdf:load-system "lisp-harness/control")
(setf lisp-harness.control:*control-plane*
      (let ((plane (lisp-harness.control:make-control-plane)))
        (lisp-harness.control:control-kernel-register plane :main kernel)
        (lisp-harness.control:control-store-register plane :default store)
        (lisp-harness.control:control-agent-register plane :main agent)
        plane))
```

In Emacs with a live SLY or SLIME connection, load the project-local package
without modifying global configuration:

```elisp
(add-to-list 'load-path "/path/to/lisp-harness/emacs")
(require 'lisp-harness)
;; M-x lisp-harness-kernel / lisp-harness-plugins / lisp-harness-sessions
;; M-x lisp-harness-session / lisp-harness-agents / lisp-harness-agent-trace
```

Inspection buffers use `lisp-harness-mode` (read-only `special-mode` derived);
press `g` to refresh and `q` to quit the window. You can also call control
commands directly in the REPL, for example
`(lisp-harness.control:render-kernel)` or
`(lisp-harness.control:agent-trace-data :main)`.

For protocol-backed buffers and approval prompts, install a default control
host in the Lisp image and bind `lisp-harness-protocol-transport-function`
(or use the default SLY/SLIME bridge calling
`lisp-harness.control:control-default-call`):

```elisp
(setq lisp-harness-protocol-transport-function
      (lambda (request)
        ;; In tests/custom transports return a response plist; the default
        ;; bridge evaluates control-default-call through SLY/SLIME.
        (lisp-harness--eval
         (list 'lisp-harness.control:control-default-call
               (list 'quote (plist-get request :method))
               (list 'quote (plist-get request :params))))))
;; M-x lisp-harness-snapshot / lisp-harness-events / lisp-harness-approvals
;; M-x lisp-harness-prompt-pending-approvals
```

The existing inspection commands consume protocol methods when a protocol
transport is configured and otherwise keep the legacy SLY/SLIME compatibility
path. Approval buffers support `a` approve, `d` deny, `g` refresh, and `q`
quit; `lisp-harness-prompt-pending-approvals` prompts via
`lisp-harness-read-approval-function` (default `y-or-n-p`).

## Running tests and checks

Run the test suite:

```sh
./scripts/run-tests.sh
```

Run the full quality gate from one command (clean forced recompilation that
fails on any compiler warning, FiveAM tests, Emacs byte-compile/ERT checks when
Emacs is available, CLI smoke tests, deterministic benchmark, coverage gate, and
reproducible release/executable smoke tests):

```sh
./scripts/check.sh
```

Individual gates:

```sh
./scripts/run-tests.sh          # FiveAM suite (includes acceptance + live-acceptance + market-mcp suites)
./scripts/check-acceptance.sh   # focused E2E product acceptance suite (66 checks)
./scripts/check-market-mcp.sh --help # optional market-data MCP health/diagnostics check (no LLM API key)
./scripts/check-live-acceptance.sh # optional real-provider + market-data MCP live template (skips unless opted in)
./scripts/check-emacs.sh        # Emacs byte-compile + ERT
./scripts/bench.sh              # deterministic benchmark + stability invariants + digests
./scripts/check-coverage.sh     # SBCL sb-cover LCOV gate (default minimum 40%)
./scripts/check-release.sh      # reproducible archive + packaged CLI smoke
./scripts/build-release.sh      # write dist archive + sha256 digest
./scripts/build-executable.sh   # build standalone SBCL executable
```

Current quality baseline: `./scripts/check.sh` passes with zero compiler
warnings, 6412 FiveAM checks (6410 pass, 2 opt-in live-provider skips), 6 Emacs
ERT tests, CLI smoke, benchmark/stability, coverage gate (~66.6%), and
reproducible release/executable smoke. The focused suites are `66` acceptance
checks, `95` live-acceptance checks, and `88` market-MCP health checks.

See [docs/acceptance.md](docs/acceptance.md) for the automated scenario matrix,
manual acceptance checklist, and the **optional live acceptance template**
(`scripts/check-live-acceptance.sh` + `profiles/live-acceptance-*.sexp.example`)
that makes real DeepSeek/OpenAI-compatible + user market-data MCP calls with
explicit `LISP_HARNESS_LIVE_E2E=1` gating, clear token/cost warnings, dry-run
preflight, optional user-configured token price estimates (`--price-input-per-million`
/ `--price-output-per-million` / `--price-currency`, local estimate only — not a
provider invoice), and skip conditions. Never put provider or MCP secrets in profiles.
To validate only a user market-data MCP server without any LLM request, use
`./scripts/check-market-mcp.sh --profile FILE` with
`profiles/market-mcp.sexp.example` and the local wrapper example
`examples/market-data-mcp/market-data-mcp-wrapper.sh.example`.
See [docs/performance.md](docs/performance.md) for the workload definitions,
invariants, and recorded baseline.

Coverage minimum can be overridden with `LISP_HARNESS_COVERAGE_MIN` (set it to
`0` only for diagnostics). Benchmark accepts optional positional integers
`TURNS` and `ITERATIONS` (defaults 40 and 2), e.g. `./scripts/bench.sh 80 3`.
The default benchmark runs 10 workload cycles each of agent loop, runtime
assembly/teardown, file-backed persistence, and OTLP trace/metric derivation in
addition to the synthetic session projection/search/fixture workload; it gates
on deterministic digests and structural invariants, while timings are
informational.

Or invoke ASDF directly:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "lisp-harness.asd"))' \
  --eval '(asdf:load-asd (truename "lisp-harness-tests.asd"))' \
  --eval '(asdf:test-system "lisp-harness")'
```

## Optional market-data MCP health and live acceptance

### Market-data MCP health (no LLM calls)

Use this to validate a user-installed market-data MCP server before spending
provider tokens:

```sh
cp profiles/market-mcp.sexp.example ~/.config/lisp-harness/market-mcp.sexp
# edit /path/to/... placeholders and point :COMMAND at your MCP server or wrapper
./scripts/check-market-mcp.sh --profile ~/.config/lisp-harness/market-mcp.sexp

# optional one-shot read-only tool probe through the guarded pipeline
./scripts/check-market-mcp.sh \
  --profile ~/.config/lisp-harness/market-mcp.sexp \
  --server market-data --call-tool quote --arguments '{"symbol":"AAPL"}'
```

The helper (`scripts/market-mcp-health.lisp`) starts only configured MCP
servers, requires no LLM provider key or network API call from Lisp Harness,
and reports `MCP_STATUS`, `MCP_READY`, `MCP_DISCOVERED_TOOLS`,
`MCP_FILTERED_TOOLS`, `MCP_TOOLS`, `MCP_TOOL_COUNT`, and `MCP_LAST_ERROR`.
Without `--call-tool` no tool is invoked; with it, the call goes through the
existing permission/approval/sandbox/audit/output-bounds pipeline. Exit codes:
`0` healthy, `1` unhealthy/profile/config error, `2` usage. Never put API keys
or market-data secrets in profiles; use environment variables or a local
wrapper/keychain command. The profile template and wrapper example are
`profiles/market-mcp.sexp.example` and
`examples/market-data-mcp/market-data-mcp-wrapper.sh.example`.

### Live acceptance (opt-in)

Live acceptance makes real DeepSeek or OpenAI-compatible requests and may incur
API charges. It is disabled unless all gates are present:

```sh
export DEEPSEEK_API_KEY="..."
export LISP_HARNESS_LIVE_E2E=1
export LISP_HARNESS_LIVE_PROVIDER=deepseek
export LISP_HARNESS_LIVE_PROFILE="$HOME/live-acceptance.sexp"

# Inspect profile/MCP setup and print the cost warning, without a live call:
./scripts/check-live-acceptance.sh --dry-run

# Run after reviewing costs; optionally provide prices per million tokens:
LISP_HARNESS_LIVE_OUTPUT_DIR="$HOME/live-acceptance-results" \
  ./scripts/check-live-acceptance.sh \
  --price-input-per-million 0.27 --price-output-per-million 1.10 --price-currency USD
```

The script requires `LISP_HARNESS_LIVE_E2E=1`, a provider name, the matching API
key, and an edited copy of `profiles/live-acceptance-*.sexp.example`. Missing
gates print `SKIP:` and exit 0. `LISP_HARNESS_LIVE_REQUIRE_MCP=0` (or
`--skip-mcp-check`) permits a provider-only smoke test; other supported options
include `--model`, `--prompt`, `--max-turns`, and
`LISP_HARNESS_LIVE_OUTPUT_DIR`. Before a live call, validate the market-data MCP
with `scripts/check-market-mcp.sh`. See
[docs/acceptance.md](docs/acceptance.md) for complete skip conditions, output
fields, cost-estimate semantics, and artifacts.

## Project layout

```text
lisp-harness/
├── AGENTS.md                       # Development rules for coding agents
├── README.md                       # English README (this file)
├── README.zh.md                    # 简体中文 README
├── lisp-harness.asd                # Kernel, tools, LLM, agent, session, orchestration, control, example systems
├── lisp-harness-tests.asd          # FiveAM test system
├── VERSION                         # Release version metadata (0.1.0)
├── profiles/
│   ├── market-mcp.sexp.example       # Optional market-data MCP health check profile (no provider needed)
│   ├── live-acceptance-deepseek.sexp.example # Optional live DeepSeek + market-data MCP template
│   └── live-acceptance-openai.sexp.example   # Optional live OpenAI-compatible + market-data MCP template
├── examples/
│   └── market-data-mcp/
│       └── market-data-mcp-wrapper.sh.example # Local env/keychain wrapper example for a real market MCP server
├── scripts/
│   ├── run-tests.sh                # Run the FiveAM suite through ASDF
│   ├── check-acceptance.sh         # Focused E2E product acceptance suite
│   ├── check-market-mcp.sh         # Optional market-data MCP health/diagnostics (no LLM calls/API key)
│   ├── market-mcp-health.lisp      # Market MCP health preflight/filter/tool-probe helper
│   ├── check-live-acceptance.sh    # Optional live acceptance orchestrator (cost warning + skip gates)
│   ├── live-acceptance-verify.lisp # Live preflight and post-run session/NDJSON/MCP verifier
│   ├── check-emacs.sh              # Byte-compile Elisp (warnings as errors) + ERT
│   ├── lisp-harness                # Executable CLI wrapper (headless profile/control CLI)
│   ├── check.sh                    # Full quality gate: compile + tests + Emacs + CLI + bench + coverage + release
│   ├── bench.sh / benchmark.lisp   # Deterministic benchmark: projection, agent loop, runtime, persistence, telemetry
│   ├── check-coverage.sh / coverage-run.lisp # SBCL sb-cover instrumentation and LCOV gate
│   ├── build-executable.sh         # Standalone SBCL executable builder
│   ├── build-release.sh            # Reproducible source archive + sha256 writer
│   └── check-release.sh            # Reproducibility and packaged CLI smoke checks
├── emacs/
│   ├── lisp-harness.el             # Protocol-backed + legacy SLY/SLIME inspection/approval buffers
│   └── lisp-harness-test.el        # ERT tests with injected evaluation/protocol transports
├── src/
│   ├── kernel/
│   │   ├── package.lisp            # Public kernel API exports
│   │   ├── version.lisp            # Runtime version/release metadata and runtime info
│   │   ├── protocol.lisp           # Plugin, observer, and config generics
│   │   ├── conditions.lisp         # Condition hierarchy
│   │   ├── context.lisp            # Dependency-injection context
│   │   ├── diagnostics.lisp        # Context-injected diagnostics sinks
│   │   ├── effects.lisp            # Reversible <effect> disposers
│   │   ├── scopes.lisp             # Hierarchical <scope> contributions/lifetimes
│   │   ├── events.lisp             # Lifecycle events and recording observer
│   │   ├── config.lisp             # Plugin configuration validation
│   │   ├── layered-config.lisp     # Layered config, schema, effective config
│   │   ├── services.lisp           # Named injectable service registry
│   │   ├── typed-events.lisp       # Typed events and dispatch modes
│   │   ├── versions.lisp           # Version parsing and requirement checks
│   │   ├── plugin.lisp             # <plugin> base class
│   │   ├── kernel.lisp             # <kernel>, lifecycle, scopes, services, config
│   │   ├── kernel-events.lisp      # Kernel typed-event helpers
│   │   ├── dynamic.lisp            # Transactional start/stop/unload/replace
│   │   ├── introspection.lisp      # Snapshots and describe functions
│   │   └── loader.lisp             # Descriptors, catalog, and ASDF loading
│   ├── tools/
│   │   ├── package.lisp            # Public tools API exports
│   │   ├── protocol.lisp           # Execution and approval generics
│   │   ├── conditions.lisp         # Tool condition hierarchy
│   │   ├── tool-call.lisp          # <tool-call> model
│   │   ├── definition.lisp         # Parameters, definitions, validation
│   │   ├── registry.lisp           # <tool-registry> definitions only
│   │   ├── permissions.lisp        # <tool-permission> declarations
│   │   ├── approval.lisp           # Approval requests and hooks
│   │   ├── execution-context.lisp  # <tool-execution-context>, cancellation
│   │   ├── sandbox.lisp            # Sandbox policies and OS backend protocol
│   │   ├── executor.lisp           # <tool-executor>, pipeline config, metrics
│   │   ├── pipeline.lisp           # Centralized guarded execution pipeline
│   │   └── boundaries.lisp         # Filesystem and process boundary helpers
│   ├── builtins/
│   │   ├── package.lisp            # Public built-in tool/transport/config API exports
│   │   ├── conditions.lisp         # Built-in tool operational errors
│   │   ├── util.lisp               # Path/byte/regex/glob/safe-walk/env helpers
│   │   ├── web-config.lisp         # Web policy and search backend configuration
│   │   ├── filesystem.lisp         # read/write/edit/apply_patch/glob/grep tools
│   │   ├── advanced.lisp           # terminal, run_code, browser/computer, worktree tool handlers
│   │   ├── process.lisp            # Guarded one-shot bash tool
│   │   ├── web.lisp                # web_fetch/web_search tools and transports
│   │   ├── interaction.lisp        # ask_user_question and read_artifact tools
│   │   └── catalog.lisp            # Default catalog registration and permissions
│   ├── llm/
│   │   ├── package.lisp            # Public LLM API exports
│   │   ├── protocol.lisp           # Provider, stream, v2, and cancellation generics
│   │   ├── conditions.lisp         # LLM/provider/cancellation conditions
│   │   ├── blocks.lisp             # Text/reasoning/image/file/tool-call blocks
│   │   ├── model.lisp              # Messages, requests, responses, stream base
│   │   ├── stream-events.lisp      # V2 block/delta/usage/finish stream events
│   │   ├── errors.lisp             # Structured errors, status mapping, retryability
│   │   ├── provider.lisp           # Provider base class and registry
│   │   ├── stream.lisp             # Assembler, accumulator, adapter, cancellation
│   │   ├── retry.lisp              # Retry policy, backoff, and timeouts
│   │   ├── fake.lisp               # Deterministic fake/fault-injecting provider
│   │   ├── recorded.lisp           # Recording and replay providers
│   │   └── client.lisp             # Single-attempt and context completion helpers
│   ├── providers/
│   │   ├── package.lisp            # Public provider/credential API exports
│   │   ├── conditions.lisp         # Provider adapter/credential/JSON/transport conditions
│   │   ├── json.lisp               # JSON parser/encoder with depth and error checks
│   │   ├── credentials.lisp        # Credential references, env/memory providers, redaction
│   │   ├── transport.lisp          # HTTP transport protocol and curl subprocess backend
│   │   ├── provider-base.lisp      # Shared HTTP provider, capabilities, errors, diagnostics
│   │   ├── adapter-util.lisp       # JSON/schema/message conversion helpers
│   │   ├── sse-stream.lisp         # Shared SSE v2 HTTP stream and cancellation
│   │   ├── deepseek.lisp           # DeepSeek Messages HTTP/SSE adapter
│   │   ├── openai-compatible.lisp  # OpenAI-compatible HTTP/SSE adapter
│   │   ├── config.lisp             # Declarative provider factory/capability normalization
│   │   └── routing.lisp            # Model route targets, routing provider, fallback
│   ├── agent/
│   │   ├── package.lisp            # Public agent API exports
│   │   ├── conditions.lisp         # Agent condition hierarchy
│   │   ├── event.lisp              # Serializable <session-event> classes
│   │   ├── log.lisp                # Append-only <session-log> and projections
│   │   ├── conversation.lisp       # Event-backed <conversation> view
│   │   ├── trace.lisp              # Event-backed steps and <agent-trace>
│   │   ├── controls.lisp           # Cancellation tokens and inbox controls
│   │   ├── hooks.lisp              # Agent hook callbacks
│   │   ├── state.lisp              # Explicit turn/step state machine
│   │   ├── agent.lisp              # <agent>, make-agent, run result
│   │   └── loop.lisp               # Bounded model/tool turn loop
│   ├── session/
│   │   ├── package.lisp            # Public session API exports
│   │   ├── conditions.lisp         # Session/store/condition-replay conditions
│   │   ├── model.lisp              # <session> snapshot model
│   │   ├── checksum.lisp           # Canonical S-expression checksums
│   │   ├── serialization.lisp      # Safe S-expression encoding/decoding
│   │   ├── event-serialization.lisp # Event and session-log codecs
│   │   ├── replay.lisp             # Snapshot, replay, and inspection helpers
│   │   ├── store.lisp              # Store protocol, memory/file stores, context
│   │   ├── migration.lisp          # Versioned generations and v1->v2 migration
│   │   ├── persistence.lisp        # Backend seam and durable session handles
│   │   ├── projections.lisp        # Tool/token/compaction projections
│   │   ├── query.lisp              # Event search and backend queries
│   │   ├── memory-backend.lisp     # In-memory durable backend
│   │   ├── file-backend.lisp       # Journal + immutable generation backend
│   │   └── fixture.lisp            # Session replay fixtures
│   ├── orchestration/
│   │   ├── package.lisp            # Public orchestration API exports
│   │   ├── conditions.lisp         # Skill/catalog/task/planning/workflow/subagent conditions
│   │   ├── util.lisp               # Validation, reading, durable extension helpers
│   │   ├── skill.lisp              # Skills, registry, selection, descriptor loading
│   │   ├── skill-catalog.lisp      # Layered catalog, injection, lazy :skill tool
│   │   ├── task.lisp               # Durable task DAG, projections, task tools
│   │   ├── planning.lisp           # Todos, plan mode, goals, background jobs/tools
│   │   ├── workflow.lisp           # Workflow definitions, durable runs, resume
│   │   ├── subagent.lisp           # Subagent specs, isolation, budgets, sync runs
│   │   └── subagent-runtime.lisp   # Providers, async managers, fork, limits
│   ├── context/
│   │   ├── package.lisp            # Public context governance API exports
│   │   ├── conditions.lisp         # Context governance conditions
│   │   ├── util.lisp               # Canonical digests and UTF-8 helpers
│   │   ├── prompt.lisp             # Prompt sections, registry, snapshots
│   │   ├── instructions.lisp       # Workspace instruction chain loader/sync
│   │   ├── token-meter.lisp        # Context budgets, meter, pressure
│   │   ├── artifacts.lisp          # Artifacts, content stores, spill policy
│   │   ├── compaction.lisp         # Log compaction/pruning operations
│   │   └── governor.lisp           # Agent context controller and overflow recovery
│   ├── control/
│   │   ├── package.lisp            # Public control/protocol/host/transport/client API exports
│   │   ├── conditions.lisp         # Control-plane and M16 protocol/approval/host/client conditions
│   │   ├── protocol.lisp           # Versioned envelopes, safe wire data, codec, auth tokens
│   │   ├── errors.lisp             # Structured control/provider error-code reference
│   │   ├── plane.lisp              # <control-plane> registries and default plane
│   │   ├── inspect.lisp            # Kernel/plugin/config/service/transaction/session/agent data and renderers
│   │   ├── human-command.lisp      # UI-neutral human/slash command registry
│   │   ├── host.lisp               # UI-neutral host: sessions/agents/runs/events/approvals/questions
│   │   ├── transport.lisp          # Line-delimited stdio and loopback TCP transports
│   │   └── client.lisp             # Single-user stream/loopback socket control client
│   ├── observability/
│   │   ├── package.lisp            # Public observability exports
│   │   ├── conditions.lisp         # OTLP configuration/export conditions
│   │   ├── otlp.lisp               # OTLP/HTTP JSON log payload, batching, export
│   │   └── telemetry.lisp          # OTLP traces/metrics derived from session events
│   ├── execution/
│   │   ├── package.lisp            # Public advanced execution exports
│   │   ├── conditions.lisp         # Terminal/run_code/adapter/worktree conditions
│   │   ├── config.lisp             # Terminal/run_code/worktree configs and executable discovery
│   │   ├── adapters.lisp           # Browser/computer-use adapter protocols and function adapters
│   │   ├── terminal.lisp           # Persistent PTY/pipe terminal manager and bounded output
│   │   ├── worktree.lisp           # Git worktree manager and per-agent active state
│   │   └── execution.lisp          # <advanced-execution> facade, browser/computer actions, report
│   ├── attachments/
│   │   ├── package.lisp            # Public attachment/bounds/store exports
│   │   ├── conditions.lisp         # Attachment validation/limit/not-found conditions
│   │   ├── base64.lisp             # Base64 encode/decode and deterministic digest
│   │   ├── media.lisp              # PNG/JPEG/GIF/WebP image sniffing and media types
│   │   └── store.lisp              # <attachment>, bounded store, block adapters
│   ├── runtime/
│   │   ├── package.lisp            # Public runtime/config/agent-factory exports
│   │   ├── conditions.lisp         # Runtime configuration error conditions
│   │   ├── config.lisp             # Profile v2 config validation, schema, effective dump
│   │   └── runtime.lisp            # Runtime assembly, managers, context/agent factory
│   ├── cli/
│   │   ├── package.lisp            # Public CLI/profile API exports
│   │   ├── profile.lisp            # Safe headless profile loader and validation
│   │   ├── json.lisp               # Versioned NDJSON event and JSON conversion helpers
│   │   ├── attachments.lisp        # Bounded text @file/--attach plus multimodal --image/--file ingestion
│   │   ├── interactive.lisp        # Streaming/NDJSON renderers, TUI facade, approvals, event loop
│   │   ├── commands.lisp           # Default slash commands wired to CLI state
│   │   └── cli.lisp                # CLI parser/commands/exit codes and cli-main
│   ├── management/
│   │   ├── package.lisp            # Public management API exports
│   │   ├── conditions.lisp         # Management condition hierarchy
│   │   ├── profile.lisp            # Layered profile composition, dumps, schema
│   │   ├── plugins.lisp            # Local plugin store and plugin CLI support
│   │   └── health.lisp             # Health reports and runtime reload helpers
│   ├── protocols/
│   │   ├── package.lisp            # Public protocol adapter API exports
│   │   ├── conditions.lisp         # Protocol/JSON-RPC conditions
│   │   ├── wire.lisp               # JSON <-> control wire conversion
│   │   ├── json-rpc.lisp           # JSON-RPC 2.0 codec, errors, minimal client
│   │   ├── adapter.lisp            # Control host adapter and method mapping
│   │   ├── sdk.lisp                # SDK JSON-RPC stdio endpoint
│   │   └── acp.lisp                # ACP stdio server and approval bridge
│   └── integrations/
│       ├── package.lisp            # Public MCP/LSP integration API exports
│       ├── conditions.lisp         # Integration/MCP/LSP conditions
│       ├── util.lisp               # JSON schema subset, URI, config, deadline helpers
│       ├── process.lisp            # Interactive subprocess with line/Content-Length framing
│       ├── mcp-client.lisp         # MCP stdio/HTTP JSON-RPC client and config
│       ├── mcp-manager.lisp        # MCP server manager, filters, lazy loading, tools
│       ├── lsp-client.lisp         # LSP Content-Length JSON-RPC client and config
│       └── lsp-manager.lisp        # LSP manager and guarded navigation tools
├── plugins/
│   └── example/
│       ├── package.lisp
│       ├── example.lisp            # Example plugin (separate ASDF system)
│       └── plugin.sexp             # Plugin descriptor manifest
├── tests/
│   ├── package.lisp
│   ├── suite.lisp
│   ├── test-plugin.lisp            # Shared test plugin helper
│   ├── context-tests.lisp
│   ├── config-tests.lisp
│   ├── events-tests.lisp
│   ├── diagnostics-tests.lisp
│   ├── kernel-tests.lisp
│   ├── dynamic-tests.lisp
│   ├── introspection-tests.lisp
│   ├── loader-tests.lisp
│   ├── llm-test-helpers.lisp
│   ├── llm-model-tests.lisp
│   ├── llm-provider-tests.lisp
│   ├── llm-retry-tests.lisp
│   ├── llm-stream-tests.lisp
│   ├── tools-tests.lisp
│   ├── tools-security-tests.lisp
│   ├── tools-pipeline-tests.lisp
│   ├── agent-tests.lisp
│   ├── agent-event-tests.lisp
│   ├── session-tests.lisp
│   ├── session-m9-tests.lisp
│   ├── context-governance-tests.lisp
│   ├── orchestration-tests.lisp
│   ├── orchestration-m15-tests.lisp
│   ├── control-tests.lisp
│   ├── control-m16-tests.lisp
│   ├── cli-tests.lisp
│   ├── integrations-m17-tests.lisp # MCP/LSP client, manager, pipeline and spill tests
│   ├── mock-integration-server.lisp # Deterministic stdio MCP/LSP test server
│   ├── m18-hardening-tests.lisp    # Replay/fault matrix, OTLP, projections, CLI gates
│   ├── m21-cli-tests.lisp          # Live events, streaming CLI/TUI, approvals, slash commands
│   ├── m22-tests.lisp              # Headless NDJSON, session lifecycle, context visibility tests
│   ├── m23-tests.lisp              # Orchestration productization tests
│   ├── m24-tests.lisp              # Profile composition, plugin store, health/reload tests
│   ├── m25-tests.lisp              # JSON-RPC codec, SDK/ACP adapters, CLI smoke tests
│   ├── m25-advanced-protocol-tests.lisp # MCP/LSP advanced capability tests
│   ├── m25-ecosystem-tests.lisp    # Provider catalog/routing, remote client, OTLP traces/metrics
│   ├── product-acceptance-tests.lisp # Real CLI/provider/tool/session/MCP/OTLP acceptance workflows
│   ├── live-acceptance-tests.lisp  # Live template skip gates, cost warning/dry-run, token cost estimate, mock live orchestration
│   ├── market-mcp-health-tests.lisp # Market MCP health command, example profile/wrapper, filtering, guarded probe
│   ├── runtime-m19-tests.lisp      # Profile v2, runtime assembly, MCP/LSP, context tests
│   ├── builtins-m20-tests.lisp     # Built-in tools, guarded shell/web/question, quant reference
│   ├── fixtures/
│   │   └── m18-session.sexp        # Deterministic committed session fixture
│   ├── example-plugin-tests.lisp
│   └── kernel-v2-tests.lisp
└── docs/
    ├── architecture.md
    ├── architecture-decisions.md
    ├── user-guide.md             # 中文功能列表与使用指南
    ├── acceptance.md             # E2E acceptance matrix, runbook, and manual checklist
    ├── performance.md            # Deterministic benchmark workloads, invariants, and baseline
    ├── error-codes.md            # Control protocol/CLI/provider error and exit-code reference
    ├── observability.md          # Projections, search, diagnostics report, OTLP export
    ├── json-events.md            # Headless NDJSON event schema, errors, exit codes
    ├── release-notes.md          # 0.1.0/M18-M25.5 and productization highlights, build/package
    ├── roadmap.md
    └── rfcs/
        ├── README.md             # RFC-0001–RFC-0018 English/Chinese index
        ├── glossary.md           # Canonical bilingual RFC terminology
        ├── RFC-0001-lisp-harness-architecture.md
        ├── RFC-0001-lisp-harness-architecture.zh.md
        ├── ...
        └── RFC-0018-governance-oversight-policy(.zh).md
```

## Design at a glance

- **Minimal kernel** — `lisp-harness.kernel` knows about plugins, lifecycle,
  dependencies, configuration, events, diagnostics, introspection, and
  manifest loading. It has no knowledge of agents, LLMs, tools, or sessions.
- **CLOS + generic functions** — capabilities extend the system by subclassing
  `<plugin>` and specializing `plugin-config-spec`, `plugin-initialize`,
  `plugin-start`, and `plugin-stop`.
- **Explicit lifecycle** — plugins move through `:new → :registered →
  :initialized → :started → :stopped → :unregistered` (with `:failed` on
  lifecycle errors); stopped plugins may be started again in a running kernel.
- **Context injection** — plugins receive a `<context>` explicitly; services
  and the optional diagnostics sink are resolved from it by key. Core modules
  use no global mutable state.
- **Scopes, effects, and services** — reversible effects are owned by
  hierarchical scopes; named services declare dependencies/injection; scoped
  registries isolate per-agent/subagent contributions; plugin stop/unload/failed
  start disposes every contribution in LIFO order.
- **Typed events and layered config** — kernel events support emit, waterfall,
  parallel, serial, and bail modes with priorities/scopes; layered configuration
  validates schema, composes by priority, and exports effective config/schema.
- **Transactional plugin operations** — replacement/unload validate before
  mutation, restore context snapshots and restart the old plugin on failure, and
  record audit transactions with explicit rollback classification.
- **Layered skill catalog and lazy loading** — `bundled < user < local <
  project` discovery with scoped registries, durable superseding catalog
  messages, and an on-demand `:skill` loader tool.
- **Durable orchestration records** — safe generic extension events project into
  deterministic task DAGs, todo/plan/goal/job state, and durable workflow
  runs/steps; compare-and-set task updates, bounded job output rings, and
  workflow cancellation/approval/resumption are supported.
- **Managed subagents** — named spawn/fork providers, durable child sessions,
  fork history inheritance, capacity/depth limits, async wait/cancel/interrupt
  and message delivery, with structured child results.
- **Structured events** — observers receive `<lifecycle-event>` objects for
  transitions and failures; observer errors are isolated and recorded.
- **Manifest-driven loading** — `plugins/*/plugin.sexp` descriptors map plugin
  ids to ASDF systems and factories; loading never starts a plugin
  automatically.
- **LLM provider abstraction** — `lisp-harness/llm` defines provider,
  completion, and streaming protocols, resolved through a context-owned
  registry; it does not depend on any concrete LLM API.
- **Streaming protocol v2** — content blocks (text, reasoning, image, file,
  tool-call), closed block/delta/usage/finish chunks with timing metadata,
  block assembler/assistant-stream accumulator, and legacy adapters.
- **Deterministic fake and recorded providers** — scripted completion/stream
  behaviors, partial disconnect/stall/cancel/malformed fault injection, call
  recording, and lossless replay of v2 blocks/events/timings/structured errors.
- **Concrete provider adapters** — `lisp-harness/providers` adds DeepSeek
  Messages and OpenAI-compatible HTTP/SSE adapters, a curl-subprocess transport
  with idle/total timeout and cancellation, JSON schema/message conversion,
  advisory model capability metadata, retry-after/context-overflow mapping,
  redacted diagnostics, and declarative context/config provider installation.
- **Credential references** — providers accept only credential references
  (environment variable or named local credential provider), resolve secrets
  transiently per operation, and reject raw secret strings in configuration;
  summaries, diagnostics, and provider errors are secret-redacted.
- **Resilience layer** — structured provider error kind/code/request-id,
  HTTP-style status mapping, retry policy with exponential backoff,
  `retry-after` support, cooperative stream cancellation, per-attempt timeouts,
  and diagnostics reporting.
- **Tool definitions vs execution** — `lisp-harness/tools` keeps descriptive
  `<tool-definition>` metadata in a registry separate from handler execution in
  `<tool-executor>`; `execute-tool-call` validates untrusted arguments against
  the schema before invoking a handler.
- **Explicit permissions and approval** — `<tool-permission>` declarations bind
  filesystem roots, process allowlists, risk level, and approval requirements
  to tool ids; approval hooks are consulted after argument validation and
  before high-risk handlers run.
- **Centralized execution pipeline** — every tool call goes through hooks,
  deny-only guards, fail-closed sandbox resolution, one-shot approval, frozen
  argument intent, timeout/retry/cancellation wrappers, and output projection;
  `:parallel-safe` tool calls can run concurrently with deterministic ordering.
- **Boundary helpers and sandbox policy** — `authorize-tool-path`,
  `read-tool-file`, `write-tool-file`, and `run-tool-process` enforce canonical
  path containment,
  symlink-safe checks, executable allowlists, no shell, explicit arguments, and
  a clean environment; denials signal typed conditions.
- **Bounded agent loop** — `lisp-harness/agent` owns conversation, provider
  resolution through context, model → tool call → observation turns, max-turn
  protection, and structured model/tool step traces.
- **Context governance** — `lisp-harness/context` assembles ordered prompt
  sections, loads bounded workspace instruction chains, meters context pressure,
  compacts durable event history with log-only events, and spills oversized tool
  output into immutable artifact references.
- **Session snapshots and replay** — `lisp-harness/session` captures agent
  conversation and trace snapshots behind a pluggable store protocol, with
  context-resolved stores, safe S-expression file persistence, and replay into
  fresh conversation/trace objects.
- **Skills and selection** — `lisp-harness/orchestration` loads skill
  descriptors safely, scores keywords/id/name deterministically, and renders
  skill instructions into workflow prompts.
- **Sequential workflows** — workflow definitions compose agent-backed steps
  with prompt templates, optional skills, per-step budgets, and structured
  results that stop on first error.
- **Isolated budgeted subagents** — subagent specs run in fresh child contexts
  cloned from parent provider registries, enforce turn/tool-call budgets, and
  return structured results/errors; batch orchestration resets context and
  budgets per task.
- **UI-neutral control protocol** — the versioned control host exposes
  snapshots, bounded cursor-follow events, durable session/agent lifecycle,
  async prompts/steer/followup/cancel, approval/question roundtrips, capability
  discovery, and local-auth stdio/loopback socket transports.
- **Protocol-backed Emacs and headless CLI** — the project-local
  `emacs/lisp-harness.el` renders snapshots/events/approvals and legacy
  inspection through the protocol or compatibility SLY/SLIME path;
  `lisp-harness/cli` plus `scripts/lisp-harness` provide safe headless
  profiles, session/config/schema/diagnostics commands, one-shot/interactive
  chat, and a stdio control server.
- **Interactive CLI/TUI** — streaming assistant/tool events, Ctrl-C
  cancellation, terminal approval/question prompts, permission presets,
  `/help`/`/session`/`/resume`/`/model`/`/permissions`/`/skills`/`/compact`/
  `/quit` commands, and a full-screen TUI facade over the same control events.
- **External MCP and LSP integrations** — `lisp-harness/integrations` connects
  MCP stdio/Streamable HTTP servers and local LSP language servers as ordinary
  registered tools. MCP discovery validates schemas, filters allow/deny lists,
  supports lazy loading, resources and instruction prompt sections; LSP adds
  definition/reference/symbol/diagnostic tools with workspace-root path
  authorization. External arguments/results are untrusted, bounded, cancellable
  and audited through the M11 pipeline and M10 spill/artifact services.
- **Separated systems** — the tools, LLM, providers, agent, session,
  orchestration, control, integrations, example plugin, and tests are separate
  ASDF systems with a one-way dependency chain from kernel upward, demonstrating
  the intended decoupling.

## Documentation

- [中文 README](README.zh.md)
- [Architecture](docs/architecture.md)
- [Architecture decisions](docs/architecture-decisions.md)
- [RFC index (English + 中文)](docs/rfcs/README.md)
- [RFC glossary (English + 中文)](docs/rfcs/glossary.md)
- [User guide (中文)](docs/user-guide.md)
- [Acceptance guide](docs/acceptance.md)
- [Performance and stability baseline](docs/performance.md)
- [Error codes](docs/error-codes.md)
- [Observability](docs/observability.md)
- [Release notes](docs/release-notes.md)
- [Roadmap](docs/roadmap.md)
- [Coding agent rules](AGENTS.md)

## Current limitations

- Concrete provider adapters require an external `curl` executable (default
  `/usr/bin/curl`); there is no native Lisp HTTP/TLS stack or proxy
  configuration beyond curl's environment, and streaming uses HTTP/1.1.
- DeepSeek Messages and OpenAI-compatible chat completions are the only
  concrete wire adapters. Provider requests are single-attempt; retry policy and
  durable attempt accounting remain in the LLM/agent layers. Model capability
  catalogs are advisory and do not alter wire payloads.
- Provider configuration is programmatic plists, direct constructors, or safe
  S-expression profile files; there is no general settings/environment override
  loader or OS keychain/secret-manager credential provider yet. Resolved secrets
  are held transiently in memory for a request or stream and redacted from
  errors/diagnostics; arbitrary custom headers that look like auth headers are
  rejected.
- LLM message content blocks include user-side image/file request blocks via
  M25.2 attachments with DeepSeek and OpenAI-compatible payload conversion.
  DeepSeek reasoning blocks are not replayed back to the API because provider
  signatures are not modeled.
- Control protocol event delivery is cursor-polled (`follow`/subscriptions) over
  a bounded in-memory event ring; clients that fall behind retained events must
  request a fresh snapshot (`resync-required`). Live runs/approvals/questions
  and event history are host-process state and are not rehydrated after a host
  restart; durable sessions and session logs remain on the session backend.
- Local auth is a bearer token checked on each request; stdio and loopback TCP
  transports are local-only (the socket server binds `127.0.0.1` and rejects
  other addresses), with no TLS or multi-user authorization. ACP and SDK stdio
  adapters are implemented as local-trust adapters that authenticate internally
  to the control host; the optional Web Remote API (HTTP/WebSocket/SSE) is not
  implemented, and the remote control client is single-user loopback/tunneled.
- Emacs inspection and approval buffers are plain read-only text refreshed by
  commands (`g`); there is no live push watcher, structured widget, or
  completion UI. The default SLY/SLIME bridge evaluates
  `control-default-call` in the image, while tests/custom clients can inject
  `lisp-harness-protocol-transport-function`. Elisp ERT checks use injected
  transports and do not start a live SLY/SLIME server integration test.
- Headless CLI profiles are safe S-expression files for session directory,
  plugin descriptors, provider configs, runtime workspace/sandbox/context/web
  settings, MCP/LSP servers, and tool filters; provider raw secrets are not
  accepted, effective config dumps redact environment/header values, and
  plugin loading executes trusted ASDF code. M19/M20/M21 wire the assembled
  runtime, built-in filesystem/shell/web/interaction tools, MCP/LSP tools, and
  streaming/approval/TUI flows into `run`/`chat`/`serve`; there is still no
  daemonization/config migration. Built-in `bash` is high risk and requires
  approval: interactive terminals prompt, non-interactive runs auto-deny, and
  programmatic callers can inject a runtime approval hook. The TUI facade reads
  input line-by-line inside an ANSI full-screen shell (history/slash completion
  helpers are exposed; raw-mode key navigation is not implemented). Filesystem
  writes are workspace-contained and medium risk. The CLI wrapper launches SBCL
  per invocation and expects the repository ASDF systems to be available.
- MCP integrations cover stdio and Streamable HTTP (JSON or SSE) with initialize
  protocol negotiation, paginated tool/resource/prompt discovery, tool calls,
  server instructions, prompts, resource subscriptions, elicitation, sampling,
  roots, and OAuth bearer/client-credentials/refresh authorization. Remaining
  limits: HTTP server-initiated callbacks (elicitation/sampling/roots) are not
  supported and fail closed (stdio only); OAuth does not implement interactive
  browser authorization-code/PKCE, metadata discovery, or token persistence
  beyond process memory; subscriptions capture notifications encountered while
  reading responses or via explicit ping-poll (no background reader push for
  idle clients); sampling is disabled unless configured with a handler/provider
  and supports text content only; elicitation supports flat primitive schemas
  and requires a question hook or handler (otherwise declines); MCP roots are
  explicit configured roots; stdio subprocesses require absolute existing
  commands/directories and explicit environments. MCP tools are only exposed
  through manager registration and remain subject to the guarded pipeline;
  eager servers record startup failures in diagnostics rather than aborting
  other servers, and lazy servers install a loader tool on demand.
- LSP integrations are stdio-only and cover definition, references, document
  symbols, workspace symbols, pull diagnostics, document synchronization,
  formatting, rename, and code actions/commands. Workspace edit file
  create/rename/delete operations are rejected; only UTF-16 positions are
  supported; push diagnostics/completion and non-stdio transports remain
  unsupported; server `workspace/applyEdit` requests apply only through an
  explicitly supplied handler (e.g. the code-action command path) and otherwise
  return `applied: false`. Tool paths must be existing files under the selected
  server's canonical workspace roots, apply tools require medium-risk approval
  and read/write roots, and external language server processes are trusted
  configured executables.
- Skills are local property-list descriptors (`skill.sexp` with inline or
  bare-filename instruction files); there is no markdown front-matter parser or
  skill parameter schema yet.
- Workflow execution is sequential, single-agent-factory based, and does not
  branch/parallelize; agent-factory callers must construct fresh agents.
  Durable workflow run/step state is recorded as extension events when run with
  a session/event log (M15/M23), but active runs are not automatically
  rehydrated by a daemon after restart.
- Subagent contexts copy only the parent provider registry; tools, diagnostics,
  and other context services must be configured explicitly on subagent specs.
- The batch `run-subagent-tasks` API is sequential (no concurrency), while
  managed subagent APIs provide async wait/cancel/interrupt. Tool budget
  exhaustion is surfaced as agent tool-error observations plus
  `budget-exceeded-p`/trace conditions rather than aborting the agent loop
  immediately.
- Tool permissions, guards, sandbox policy, and boundaries are enforced by the
  centralized executor pipeline and boundary helpers. In-process handlers that
  bypass the helpers still run with the host Lisp privileges; OS sandbox
  backends only apply to wrapped child processes, are best-effort
  (`sandbox-exec` on macOS, `bwrap`/external Landlock helper on Linux), and the
  Windows restricted-token backend currently reports unavailable and fails
  closed.
- Sandbox and process execution are SBCL-specific for process-tree cleanup and
  cancellation (best-effort `/bin/ps` descendant discovery); non-SBCL fallbacks
  have no timeout/cancellation process wrapper. There are no CPU/memory/file
  descriptor or output-size resource limits.
- Tool handler timeouts use `sb-ext:with-timeout`; side-effecting handlers that
  fail after invocation surface `tool-outcome-unknown` rather than claiming the
  side effect did not occur. Handlers must be explicitly classified
  `:parallel-safe` to run concurrently, and parallel batch audit events are
  collected per worker and logged in deterministic call order after join.
- Agent/provider/tool scheduling is single-threaded except for optional
  parallel-safe tool batches (SBCL threads); the session event log is not a
  general-purpose thread-safe store, so concurrently running handlers must not
  append to shared logs directly.
- Streaming protocol v2 is implemented by the concrete DeepSeek and
  OpenAI-compatible HTTP/SSE adapters as well as fake/recorded providers.
  Cancellation is cooperative at chunk boundaries or via `llm-stream-cancel`
  (which terminates the curl subprocess); blocking calls that ignore cancellation
  cannot be preempted. Stream retries restart the model step rather than
  resuming mid-stream, and image/file chunks arrive as complete blocks at block
  end rather than incremental payloads. Live provider E2E tests self-skip
  unless `LISP_HARNESS_LIVE_E2E=1` and the corresponding API key are set.
- Timeout enforcement uses SBCL's `sb-ext:with-timeout`; other implementations
  currently fall back to no timeout.
- Agent retries execute at durable step boundaries using single-attempt LLM
  helpers (`complete-once-with-context`, `stream-once-with-context`,
  `stream-v2-once-with-context`); standalone
  `complete-with-context`/`stream-with-context` retain legacy retry behavior for
  completion calls and stream establishment only. Recorded mid-stream faults
  replay as partial event streams followed by the recorded error.
- Stream backoff uses deterministic exponential delays without jitter.
- Kernels cannot be restarted after shutdown; create a new kernel instance.
- Version strings are numeric dotted components (for example `1.2.3`); semver
  pre-release and build metadata are not supported.
- Plugin manifests are local trusted files, and loading a plugin system executes
  its Lisp code through ASDF.
- Plugin replacement/unload is transactional for plugin registry state, context
  snapshots, plugin scopes/contributions, and old-plugin restart, but rollback
  cannot undo arbitrary side effects performed by plugin code or failed
  old-plugin restart; such cases are reported as `:rollback-failed` with
  rollback errors. Plugin root-scope lifetimes are not persisted across kernel
  restarts (kernels cannot restart).
- Layered configuration is programmatic/in-memory (defaults/bundle/profile/
  project/local layers, schema validation, dumps, renderers, and startup
  diagnostics); M16 adds a safe headless CLI profile file for plugin/provider/
  session setup, but there is no general kernel/plugin settings loader,
  environment override resolver, or marketplace/module HMR.
- M15 orchestration state is durable through session logs/handles and
  extension events, but manager/runtime registries (subagent handles, job
  schedules, resolver caches) are reconstructed only from stored sessions/events
  by callers; there is no daemon that rehydrates active background jobs or
  running subagents after restart. Job output rings are bounded in-memory and
  job runs are synchronous when `run-due-jobs` or `job-manager-run-job` is
  called (no OS timer thread); schedules are in-memory. Todo/plan/goal state is
  same-session and advisory; workflows remain sequential with synchronous
  approval hooks and no parallel/DAG or scripted PTC engine. Extension-event
  data must be safe serializable values, and workflow structured output parsers
  must return such values to persist.
- Permission roots and process allowlists are canonicalized at declaration time;
  changing filesystem symlinks concurrently between authorization and I/O is a
  residual TOCTOU risk inherent to path-based checks in-process.
- Approval hooks are synchronous and receive the model-suggested call,
  normalized arguments, and permission declaration; M16 adds host approval
  requests/decisions and Emacs approval prompts, but there is no persistent
  approval policy store and pending approvals are in-memory host state.
- Process execution uses SBCL subprocess launching (UIOP fallback on other
  implementations) with an explicit environment, no shell, cancellable polling,
  timeout enforcement, and process-tree cleanup; resource limits (CPU/memory/
  file descriptors) and output-size limits are not enforced.
- M5 snapshot stores remain available as compatibility APIs. M9 durable event
  sessions use per-session directories with readable S-expression generations
  and journals; there is no compression, SQLite/FTS backend, or cross-process
  file locking yet. Writer ownership is enforced within one Lisp process, and
  fsync support uses SBCL `sb-posix`.
- M10 token estimates are conservative heuristics calibrated by provider usage
  anchors; they are not exact model tokenizers. Default compaction summaries are
  deterministic extractive summaries and can be replaced through the
  `summarize-compaction-region` seam or a policy summarizer; no LLM-based
  summarization is built in.
- Prompt registries and workspace instruction loaders are explicit context
  components; callers wire assembled prompt messages and loaded instruction
  chains into agents. Artifact content stores are content-addressed and have no
  compression, garbage collection, or encrypted-at-rest storage yet.
- Session migrations support adjacent format edges (v1 snapshots to v2 event
  generations); arbitrary version jumps or multi-step migrations are rejected.
- File session stores use readable Lisp values for metadata and tool arguments;
  atomic replacement protects individual saves, and journal truncation protects
  torn tails, but concurrent writers across OS processes are not coordinated.
- Replayed trace conditions are reconstructed as `session-replayed-condition`
  preserving the original type name, report text, and provider failure metadata
  (kind/code/request-id/status-code/retry-after), not the original condition
  instance; replay reconstructs conversation/trace state and does not re-execute
  model or tool calls.

- M18 session projections/search/error-code/diagnostics methods read durable
  sessions through the configured backend; CLI projection/search require a
  profile with a session backend, and `diagnostics report` requires a profile
  that installs a kernel/control plane. Projection output is bounded only by the
  session contents (messages/trace are opt-in); search is a linear event scan
  with no index, and there is no cross-session search endpoint.
- OTLP export supports JSON logs, traces, and metrics over HTTP (no protobuf/
  gRPC or retry/queue daemon); log payloads are batched in memory/bounded by
  `--max-records`, while trace/metric payloads are one synchronous POST derived
  from the session event list with sequence/timestamp-function timing. Endpoint
  validation requires absolute `http(s)` URLs (traces/metrics derive sibling
  `v1/traces`/`v1/metrics` paths unless explicitly configured); headers are
  explicit key/value pairs, default transport shells out to `curl`, and export
  failures surface as typed `otlp-export-error` conditions / CLI exit code 1
  without retry. Trace spans cover turns and model/tool steps only (no generic
  tool-call spans or distributed context propagation).
- `sb-cover` instrumentation is SBCL-specific and runs the full suite with
  forced system loading (~20s); LCOV output covers `src/` systems only, and the
  gate enforces aggregate line coverage rather than per-file/expression or
  branch thresholds. Coverage numbers vary with opt-in skipped tests and are
  not comparable across SBCL versions.
- Release archives are reproducible source tarballs generated from Git-tracked
  and non-ignored files (`git ls-files --cached --others --exclude-standard`),
  with normalized mtimes/ownership and gzip `-n`; untracked build/coverage
  outputs are excluded. Byte reproducibility depends on GNU `tar` (fallback
  `bsdtar` is best-effort). The standalone executable is SBCL-saved with
  `sb-ext:save-lisp-and-die`, is platform/architecture-specific, bundles no
  Quicklisp/FiveAM, and has no code signing/notarization or installer.
- The performance/stability baseline (`scripts/benchmark.lisp`) is
  deterministic: it covers synthetic session projection/search/fixture round
  trips, agent loop with real built-in tool execution, runtime assembly and
  idempotent close, file-backed session persistence/reopen, and OTLP
  trace/metric derivation with digest and structural invariants. Timings are
  informational and there is no comparative history, profiling harness, memory
  benchmark, or latency SLO gate; ordinary acceptance tests are offline and
  call no external LLM or market-data service. The optional
  `scripts/check-live-acceptance.sh` flow is the explicit opt-in exception: it
  requires `LISP_HARNESS_LIVE_E2E=1`, a provider key, and a user-edited profile
  with a real market-data MCP; it prints token/cost warnings before running,
  optionally estimates costs from user-supplied prices and session token totals
  (local estimate only, not a provider invoice), and skips (exit 0) when
  opt-in gates are absent. `scripts/check-market-mcp.sh` separately validates a
  configured market-data MCP server without an LLM call and optionally probes
  one tool through the guarded pipeline; the MCP process itself may access the
  network or consume quota, and the repository bundles no vendor market-data
  adapter. Profiles must not contain raw secrets; user MCP credentials need an
  environment/keychain-managing wrapper.
  A GitHub Actions workflow (`.github/workflows/check.yml`) mirrors
  `scripts/check.sh`, but it requires network access to install
  Quicklisp/FiveAM and has not been run on a hosted runner from this local
  session.
- M19 runtime assembly creates a shared tool executor/registry per runtime;
  concurrent control-host agents share that executor and its approval hook
  (host registration replaces the executor approval hook). MCP/LSP startup
  failures are isolated per server into `runtime-diagnostics`; `:enabled-tools`
  and `:disabled-tools` filter tools present at runtime creation (and again
  when an agent is created), while lazy MCP loading should use per-server
  `:allow-tools`/`:deny-tools`. MCP env/header values are not echoed by
  effective config dumps, but profiles can still contain non-secret literal
  environment/header values and plugin ASDF code remains trusted.
- M23 orchestration tools are registered by default in `make-runtime` and can
  be filtered with `:enabled-tools`/`:disabled-tools`; orchestration tools
  report medium risk without approval prompts, while underlying filesystem/
  shell actions keep their own permissions/sandbox/approval enforcement.
  Workflow execution is sequential (no branching/parallel steps) and relies on
  the runtime agent factory; `workflow.sexp` descriptors cannot encode custom
  Lisp output parsers (use `runtime-register-workflow` for those). Background
  job schedules are in-memory and ticked explicitly (`job_run_due` or caller),
  goals/plan mode are advisory session state, and subagent child sessions use
  the memory backend unless `:subagent-session-directory` is configured.
  Workflow resume/cancel relies on durable workflow extension events; skill
  catalog injection only occurs when the catalog is non-empty. Role/team
  collaboration is limited to parent-child managed subagents plus the task DAG
  and parent-visible subagent events; there is no separate multi-agent chat bus.
- M25.1 external adapters are stdio-only and local-trust: `serve acp`/`serve
  sdk` use the profile's provider/model defaults and internally authenticate to
  the control host (the process launch boundary is trusted; the existing
  `serve` S-expression transport still requires a client token). ACP supports
  text prompt content and approval-permission bridging only: non-empty
  `mcpServers` in `session/new`/`session/load` are rejected (configure MCP via
  profile/runtime), `cwd` is recorded but does not override the profile
  workspace, interactive questions are answered with an unsupported notice, and
  no Web Remote API/websocket/SSE/HTTP remote adapter is implemented yet.
  SDK JSON-RPC exposes the control protocol over local stdio; it does not
  implement HTTP/TLS or authorization beyond the adapter-managed host token.
- M25.2 multimodal attachments are bounded local base64/file payloads, not a
  rich media pipeline: default store bounds are 8 files, 2 MiB per image, 1 MiB
  per file, 4 MiB total (configurable); supported images are PNG/JPEG/GIF/WebP
  (no SVG), stored attachment payloads are also embedded as bounded base64
  `:data` in content blocks/session logs (roughly 4/3 size inflation and
  payload duplication with file-backed stores), and there is no eviction beyond
  `attachment-store-clear`. `read_image` authorizes/validates/stores an image
  and returns JSON metadata/locator; it does not return a model-visible image
  block or perform OCR/vision analysis. The CLI attaches `--image`/`--file`
  blocks to user messages (`run`, or the next `chat` prompt), `--attach` remains
  UTF-8 text only (4 files/64 KiB each/128 KiB total), and ACP prompts remain
  text-only. Control `:agent/prompt :content-blocks` is subject to the control
  wire's bounded string limit for inline base64 data; in-process CLI paths are
  not. OpenAI-compatible file blocks without inline data fall back to a textual
  placeholder.
- M25.4 advanced LSP/MCP adds prompts, subscriptions/notifications, elicitation,
  sampling, roots, OAuth/bearer HTTP authorization, and LSP document sync/edit
  tools within the M17 integration layer; HTTP server-initiated MCP callbacks
  remain unsupported/fail closed, notifications are read/ping-poll only, OAuth
  is configured-token/environment only, sampling is opt-in text-only, and LSP
  remains stdio/UTF-16 with no file operations/push diagnostics. M25.5 model
  routing/fallback is provider-level and sequential: routes do not nest, feature
  `:requires` checks rely on advisory capability catalogs (missing capability
  entry is ineligible), streaming fallback applies only to stream setup (mid-
  stream failures propagate), and routing attempt records/diagnostics are
  in-memory. Remote control clients are single-user loopback (`127.0.0.1`/
  `localhost`) line-protocol clients without TLS/multi-user authorization; use
  SSH port forwarding for remote hosts. OTLP trace/metrics derivation uses
  deterministic synthetic span IDs and session/log timestamps rather than live
  wall-clock spans.
- M25.3 advanced execution is a guarded local capability layer, not a complete
  OS/desktop automation product: persistent terminals use SBCL POSIX PTY/pipe
  support (PTY unavailable on non-SBCL/non-POSIX hosts; pipe fallback always
  requires a POSIX shell), terminal sessions are shared within one runtime by id
  and capture text output only (no terminal emulation/screen model/cursor
  control), and wait/close helpers use bounded sleeps/cooperative cancellation.
  `run_code` executes only externally configured language executables (default
  shell/Lisp/Python/Node discovery when available) in child processes; there is
  no live tool-callback bridge back into harness tools, scripts are transient
  workspace files with clean `LANG=C` environments, and Python/Node default
  availability depends on the host. Browser/computer-use adapters are disabled
  by default and require trusted programmatic adapter injection—no bundled
  Playwright/browser engine or real OS input/display driver is shipped; browser
  HTTP(S) URL validation/network policy checks happen before adapter calls, and
  adapter behavior itself is trusted code outside the sandbox. Worktrees require
  a git repository with a `.git` entry (real `git worktree add/remove`),
  live under a workspace-relative managed directory with symlink/escape checks,
  track only entries created in the current runtime (restart does not recover
  old entries), do not relocate git hooks/config or rewrite workspace
  instructions for the entered worktree, and `worktree_create/remove` require
  high-risk approval plus git permission. Sandboxed git operations on macOS
  Seatbelt now explicitly permit writes to `/dev/null` (needed by git).
- M24 plugin management is local and copy-based: `plugin add` copies a local
  directory containing `plugin.sexp` into the store (or writes a manifest for
  an existing ASDF system); there is no package manager/version solver,
  marketplace, download/signature verification, or automatic watched reload.
  `plugin why/doctor` inspect ASDF availability in the current image, and
  factory binding checks require the plugin package/factory to be readable from
  that image. `plugin reload` replaces an already registered kernel plugin
  transactionally (or registers an unloaded one), while `plugin restart` only
  starts a stopped kernel plugin; reload still executes trusted ASDF/plugin
  code and cannot undo arbitrary side effects. Profile composition layers use
  replace semantics for all keys except `:context`/`:web` (deep merged), and
  composition control keys cannot appear in patch overlays. MCP/LSP reload
  restarts managers wholesale without retiring stale prompt instruction
  sections; there is no daemon/watch mode or config migration command yet.
- M22 headless NDJSON is line-oriented stdout output (streaming chunks only
  when streaming is enabled; `--json` is not a full bidirectional protocol);
  `--attach`/`@path` attachments are bounded UTF-8 text only (multimodal
  `--image`/`--file` blocks are provided separately by M25.2; no PDF extraction
  or markdown file-reference parsing beyond whitespace `@path` tokens), and
  attachment paths resolve relative to the workspace directory (absolute paths and
  workspace/additional-root containment are enforced). Session metadata
  updates require the session not be held by a live agent write handle, and
  context/model diagnostics are read-only snapshots. Reasoning effort is sent
  only by the OpenAI-compatible adapter; DeepSeek rejects it. The TUI `@`
  completion helper is not yet wired to raw-mode key completion.
- M19/M21 provide workspace instructions and context governance to assembled
  agents; CLI/tui stream assistant/tool events, prompt for approvals/questions,
  support cooperative Ctrl-C cancellation, stdin/SBCL SIGINT handling,
  permission presets, and slash commands, but the TUI uses line input rather
  than raw-mode key editing and the control event stream remains in-memory
  cursor polling rather than push transport.
- M20 built-in tools are deliberately bounded and workspace-oriented: `glob`/
  `grep` skip symlinks and cap traversal/results; `grep` regex is a small
  subset (`. * + ? ^ $`, escapes, character classes/ranges) rather than a full
  PCRE engine; `read`/`write`/`edit` cap file sizes and output bytes; `bash` is
  one-shot shell-only (no persistent PTY, job control, or per-child executable
  allowlist beyond the `/bin/sh` permission); `web_fetch`/`web_search` use the
  injectable transport or curl fallback with post-download byte bounding,
  support only `:tavily` as a built-in search backend (API key via env var), and
  deny private hosts unless explicitly allowed; `ask_user_question` requires a
  question hook (installed by the control host) and otherwise fails; concurrent
  agents in one runtime still share one tool executor/approval/question hook.
