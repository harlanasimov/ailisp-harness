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

## M1 — Plugin Kernel (next)

Goal: turn the minimal kernel into a production-ready extension foundation
without adding agent or LLM dependencies.

Planned tasks, in suggested order:

1. **Plugin configuration contract**
   - Define how plugins receive validated configuration (for example a
     `<plugin-config>` object or initarg validation helpers).
   - Keep configuration explicit and testable; no global config variables.

2. **Structured lifecycle events**
   - Add an observer/hook interface (generic function or context-provided sink)
     notified of register, initialize, start, stop, and failure transitions.
   - Support a built-in recording observer used by tests and future
     introspection.

3. **Kernel introspection**
   - Provide read-only snapshot/describe functions for kernel state, plugins,
     lifecycle statuses, and declared dependencies.
   - Foundation for the future Emacs interface.

4. **Plugin discovery and loading**
   - Define a manifest/descriptor convention and a loader that maps plugin ids
     to ASDF systems.
   - Support loading without automatically starting.

5. **Dynamic unload and reload semantics**
   - Allow stopping and removing a plugin, or replacing it, with clear
     dependency checks.
   - Decide whether kernels can restart or whether a new kernel is always
     created.

6. **Dependency enhancements**
   - Optional dependencies and/or version constraints if needed.
   - Clear error reporting for multiple missing dependencies at once.

7. **Diagnostics and logging boundary**
   - Define a minimal logging/diagnostics facility injected through the context
     rather than hardwired into the kernel.

8. **Test and CI hardening**
   - Expand unit tests for each new kernel feature.
   - Add a script or CI job to verify clean compilation with zero warnings and
     passing tests.

**Acceptance criteria for M1:** kernel still has no agent/LLM/tool dependencies,
all new interfaces are documented, and `./scripts/run-tests.sh` passes with zero
compiler warnings from a clean build.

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
