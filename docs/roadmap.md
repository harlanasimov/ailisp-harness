# Roadmap

The roadmap is organized into milestones. Each milestone is bounded so it can
be planned, implemented, tested, and reviewed independently.

## M0 — Engineering bootstrap (complete)

- Project structure, ASDF systems, package layout, Git repository.
- Minimal plugin kernel: `<kernel>`, `<plugin>`, plugin protocol, context.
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
2. **Structured lifecycle events** — `<lifecycle-event>` for `:registered`,
   `:initialized`, `:started`, `:stopped`, `:failed`, and `:unregistered`;
   per-kernel observers; isolated observer errors; `<recording-observer>`.
3. **Kernel introspection** — `<plugin-info>`, `<kernel-snapshot>`,
   `plugin-info`, `kernel-snapshot`, `describe-plugin`, `describe-kernel`.
4. **Plugin discovery and loading** — `plugin.sexp` manifests,
   `load-plugin-descriptor`, `discover-plugin-descriptors`,
   `<plugin-catalog>`, `catalog-load-plugin` (load/instantiate/register without
   auto-start), wrapped ASDF errors.
5. **Dynamic plugin operations** — registration while running,
   `kernel-start-plugin`, `kernel-stop-plugin`, `kernel-unload-plugin`,
   `kernel-replace-plugin`, dependency checks, and `:unregistered` status.
   Kernel restart remains unsupported; create a new kernel.
6. **Dependency enhancements** — `plugin-optional-dependencies`,
   `plugin-version-requirements` with inclusive numeric dotted version bounds,
   `compare-versions`, aggregated missing-dependency reporting, and
   dependency-not-started checks for single-plugin start.
7. **Diagnostics boundary** — context-injected `<diagnostics-sink>` with null,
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
  (`<provider-registry>`, `install-provider-registry`, `resolve-provider`).
- Deterministic scripted `<fake-provider>` and `<fake-stream>` with call
  recording, error injection, mid-stream errors, and configurable delays.
- Canonical provider error hierarchy, `retryable-error-p`, `map-provider-status`,
  and `make-provider-error` (`conditions.lisp`, `errors.lisp`).
- `<retry-policy>` with capped exponential backoff, `call-with-retry`,
  per-attempt SBCL timeout handling, rate-limit `retry-after` support, and
  `complete-with-context` / `stream-with-context` integration (`retry.lisp`,
  `client.lisp`).
- Retry diagnostics through the kernel context; no hardcoded credentials.
- New FiveAM suites for model, provider/registry/fake, and retry/timeout/error
  mapping; `scripts/check.sh` updated to compile `lisp-harness/llm`.

**Acceptance verification:** `./scripts/check.sh` passes with zero compiler
warnings and all checks passing; no concrete API credentials appear in source.

## M3 — Agent Runtime loop (complete)

Goal: provide a bounded tool-calling agent loop over the LLM abstraction with
explicit separation between tool definition, registration, and execution.

Delivered:

- `lisp-harness/tools` system: `<tool-call>`, `<tool-parameter>`,
  `<tool-definition>`, `validate-tool-arguments`, `<tool-registry>`,
  `<tool-execution-context>`, `<tool-executor>`, and `execute-tool-call`.
- Definition registry and handler executor are separate; definitions contain no
  executable code and handler lookup/validation happens in the execution layer.
- LLM model extensions: assistant tool-call metadata, tool observation
  correlation fields, request `tools` list, fake-provider `:tool-calls` scripting.
- `lisp-harness/agent` system: `<conversation>`, `<agent>`, `<agent-run-result>`,
  bounded model → tool call → observation loop with max-turn protection and
  reentrancy guard.
- Tool failures converted to error observations with errored tool steps;
  provider failures recorded as errored model steps and re-signaled.
- Structured `<model-step>`/`<tool-step>` trace with indexes, turns, statuses,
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

1. **Permission declarations** — `<tool-permission>` with tool id, canonical
   filesystem read/write roots, process executable allowlist, process working
   directories, risk level (`:low`/`:medium`/`:high`), and approval
   requirement; invalid declarations signal `invalid-tool-permission`.
2. **Executor permission registry** — register/find/remove/list permissions on
   `<tool-executor>`; duplicate registrations signal
   `duplicate-tool-permission`.
3. **Approval hooks** — `<approval-request>`, `<approval-hook>`,
   `request-tool-approval`, `<function-approval-hook>`,
   `make-function-approval-hook`, `<allow-all-approver>`, and
   `<deny-all-approver>`; high-risk or explicitly flagged tools require
   approval and denials signal `tool-approval-denied` with a reason.
4. **Execution enforcement** — `execute-tool-call` validates arguments, binds
   the active permission into `<tool-execution-context>` with `unwind-protect`,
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
   `<tool-process-result>` with exit code/stdout/stderr.
7. **Security tests** — new `:lisp-harness.tools.security` FiveAM suite covering
   declarations, approval hooks, executor enforcement/restoration, filesystem
   containment/traversal/symlinks, process allowlists/environment, and agent
   integration for denied tool steps.

**Acceptance verification:** `./scripts/check.sh` passes with zero compiler
warnings and all checks passing; `<tool-definition>`/`<tool-parameter>` and the
LLM protocol are unchanged.

## M5 — Session persistence and replay (complete)

Goal: persist agent conversation and trace state behind a pluggable store and
provide deterministic replay/inspection without coupling the agent loop to
storage.

Delivered:

1. **Session snapshot model** — immutable `<session>` with validated safe id,
   metadata plist, chronological `<message>` list, and chronological
   `<model-step>`/`<tool-step>` list; `make-session`, readers, counts, and
   `session-from-agent` snapshot capture.
2. **Pluggable store protocol** — `<session-store>` and generic
   `session-store-save`, `session-store-load`, `session-store-delete`,
   `session-store-ids`, `session-store-contains-p`; context key
   `+session-store-context-key+`, `install-session-store`,
   `context-session-store`.
3. **Memory and file stores** — insertion-ordered
   `<memory-session-store>`; `<file-session-store>` with safe session-id
   filenames, atomic temp-file replacement, deterministic sorted ids, unknown
   session handling, wrapped I/O errors, and strict malformed-file rejection.
4. **Safe serialization** — versioned S-expression format for messages, tool
   calls, completion requests/responses, token usage, tool
   definitions/parameters, trace steps, and condition metadata; files read with
   `*read-eval*` NIL, copied standard readtable, trailing-data rejection, id
   match checks, and size-safe id validation preventing traversal.
5. **Replay and inspection** — `restore-session-conversation`,
   `restore-session-trace`, `<session-replay>`/`replay-session`,
   `session-summary`, `describe-session`; replayed conditions retain original
   type name and message via `session-replayed-condition`.
6. **Agent integration helpers** — `save-session-with-context`,
   `load-session-with-context`, `persist-agent-session`,
   `persist-agent-session-with-context`.
7. **Session tests** — `:lisp-harness.session` FiveAM suite covering validation,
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

1. **Skills** — `<skill>` model, `<skill-registry>`, deterministic prompt
   selection by keyword/id/name scoring with registration-order ties,
   `render-skill-prompt`, safe `skill.sexp` descriptor loading (inline or safe
   bare-filename instruction file), directory discovery, sorted registry
   loading, and context-resolved skill registries.
2. **Workflow definitions** — `<workflow-step>`, `<workflow>`,
   `<workflow-registry>`, validation of unique steps and budgets, and
   deterministic `{{input}}`/`{{previous}}`/`{{step:ID}}` prompt template
   rendering with explicit template/execution error conditions.
3. **Workflow execution** — sequential `run-workflow` over an injected agent
   factory, skill prompt prefixing, per-step/workflow `max-turns`, structured
   `<workflow-step-result>`/`<workflow-run-result>`, and stop-on-first-error
   behavior with condition capture.
4. **Isolated subagents** — `<subagent>` specs, fresh child contexts cloned
   from parent provider registries, `run-subagent`, structured
   `<subagent-run-result>` with agent/context/errors/budget flags, and
   `run-subagent-tasks` sequential orchestration with fresh contexts/budgets
   per task.
5. **Budgets** — agent `max-turns` plus an internal budgeted tool executor
   enforcing `max-tool-calls` and signaling `subagent-budget-exceeded` with
   kind/limit/used/tool-id; budget exhaustion is visible in `budget-exceeded-p`
   and agent trace tool errors.
6. **Orchestration tests** — `:lisp-harness.orchestration` FiveAM suite covering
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

1. **Control plane** — `lisp-harness/control` system with `<control-plane>`
   registries for kernels, agents, and session stores, explicit/default plane
   selection, case-insensitive fallback lookup, and typed control conditions.
2. **Slime/Slynk-friendly inspection commands** — deterministic data functions
   (`kernel-data`, `plugins-data`, `sessions-data`, `session-data`,
   `agents-data`, `agent-trace-data`) and readable render strings
   (`render-kernel`, `render-plugins`, `render-sessions`, `render-session`,
   `render-agents`, `render-agent-trace`) for kernel state/plugins, sessions,
   and agent conversations/traces.
3. **Emacs package** — project-local `emacs/lisp-harness.el` with read-only
   `lisp-harness-mode` buffers, refresh (`g`)/quit (`q`) bindings, SLY/SLIME or
   injected-evaluator transport, and commands for kernel, plugins, sessions,
   session details, agents, and agent traces.
4. **Tests and checks** — Lisp `:lisp-harness.control` FiveAM suite plus Emacs
   ERT tests (`emacs/lisp-harness-test.el`) and `scripts/check-emacs.sh`
   performing warning-as-error byte compilation and ERT execution in a
   temporary directory; `scripts/check.sh` invokes it when Emacs is available.

**Acceptance verification:** `./scripts/check.sh` passes with zero SBCL
compiler warnings, all FiveAM checks, warning-free Emacs byte compilation, and
all ERT tests; no user global Emacs/SBCL configuration is modified.

## Next extension candidates

- Concrete LLM HTTP provider adapters with external credential resolution.
- Optional session persistence hooks and workflow result persistence.
- Parallel subagent execution and richer budget/approval policies.
- Richer Emacs UI (structured widgets, live refresh, interactive approvals).

## Out of scope for now

- Web UI.
- Multi-user server deployment.
- Non-SBCL runtime support guarantees.
