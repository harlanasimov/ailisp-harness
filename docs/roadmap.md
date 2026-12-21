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

## M2 — LLM Provider abstraction

- Generic-function protocol for chat/completion and streaming.
- Provider registry resolved through the context.
- Deterministic fake/mock provider for tests.
- Explicit handling of retries, timeouts, and provider errors.
- No API credentials in source; environment/config-based resolution only.

## M3 — Agent Runtime loop

- Message and conversation model.
- Bounded agent turn loop: model call → tool calls → observations.
- Tool registry and tool definition protocol, separate from execution.
- Structured trace of agent steps.

## M4 — Tool execution and permissions

- Tool execution layer with explicit permission declarations.
- Approval hooks for high-risk actions.
- Filesystem and process boundaries.
- All model-suggested arguments validated as untrusted input.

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
