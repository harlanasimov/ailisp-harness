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

## M4 — Tool execution and permissions

- Tool execution layer with explicit permission declarations.
- Approval hooks for high-risk actions.
- Filesystem and process boundaries.
- All model-suggested arguments validated as untrusted input.
- Harden the M3 `<tool-executor>`/`execute-tool-call` path with policy wrappers
  without changing tool definitions.

## M5 — Session persistence and replay

- Pluggable session store interface.
- Persist conversation events and agent steps.
- Replay/inspection utilities and deterministic tests.

## M6 — Skills, workflows, and subagents

- Skill loading and selection.
- Workflow definitions over agent steps.
- Subagent orchestration with isolated contexts and budgets.

## M7 — Emacs-native interface

- Slime/Slynk-friendly control commands.
- Runtime introspection in Emacs buffers.
- Inspect kernel state, plugins, sessions, and agent traces.

## Out of scope for now

- Web UI.
- Multi-user server deployment.
- Non-SBCL runtime support guarantees.
