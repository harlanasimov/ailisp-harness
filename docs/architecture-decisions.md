# Architecture Decisions

This document records the architecture decisions made so far. Each entry
follows a lightweight ADR format.

## ADR-0001: SBCL, ASDF, and CLOS as the foundation

**Status:** Accepted (M0)

**Context:** The project is a Lisp-native agent runtime. We need a reliable
Common Lisp implementation, a standard build/load mechanism, and an extension
model idiomatic to Lisp.

**Decision:** Target SBCL as the primary runtime, manage systems with ASDF, and
use CLOS classes plus generic functions as extension points. Avoid Python or
Node.js as core runtime dependencies.

**Consequences:**

- SBCL provides fast compilation, strong diagnostics, and mature threading for
  later milestones.
- Generic functions give open, inspectable extension points without plugin
  interface boilerplate.
- Code should avoid SBCL-specific shortcuts in the kernel unless necessary, to
  keep interfaces portable across implementations where practical.

## ADR-0002: Keep the kernel small and capability-free

**Status:** Accepted (M0)

**Context:** Agent runtimes tend to grow into monoliths where LLM, tools, and
sessions become entangled with the runtime core.

**Decision:** The kernel only provides plugin registration, lifecycle,
dependency ordering, and a context. It has no references to agents, LLM
providers, tools, sessions, or workflows. Capabilities are added as plugins or
as modules built on top of kernel interfaces.

**Consequences:**

- Future modules can be developed and tested independently.
- The kernel's public surface stays small and stable.
- Some cross-cutting features (for example shared logging) must be provided
  through the context or dedicated plugins rather than hardwired into the
  kernel.

## ADR-0003: Separate ASDF systems for core, example plugin, and tests

**Status:** Accepted (M0)

**Context:** Putting the example plugin or tests inside the core system would
hide accidental coupling and bloat the runtime dependency graph.

**Decision:** Define three systems:

- `lisp-harness` — core kernel only;
- `lisp-harness/plugin-example` — example plugin, depends on `lisp-harness`;
- `lisp-harness-tests` — tests, depends on core, example plugin, and FiveAM.

**Consequences:**

- The dependency direction is enforced by ASDF: core never depends on plugins
  or tests.
- Test-only dependencies (FiveAM) never leak into the runtime system.
- `asdf:test-system "lisp-harness"` delegates to `lisp-harness-tests`.

## ADR-0004: Explicit plugin lifecycle with strict transitions

**Status:** Accepted (M0)

**Context:** Plugins that initialize and release resources need predictable
startup and shutdown ordering. Implicit hooks make failures hard to reason
about.

**Decision:** Use an explicit state machine:

```text
:new → :registered → :initialized → :started → :stopped
                         │               │
                         └── failure ────┴──► :failed
```

The kernel owns all status transitions. `plugin-initialize`, `plugin-start`,
and `plugin-stop` are generic functions with no-op defaults on `<plugin>`.
Invalid operations signal `invalid-plugin-status` or `invalid-kernel-state`.

**Consequences:**

- Misuse (for example registering a plugin twice, or starting a stopped kernel)
  fails loudly with structured conditions.
- `plugin-stop` must tolerate being called after `:initialized` without a
  preceding `:started`, enabling rollback.
- Restarting a kernel is not supported in M0 to avoid re-initialization
  ambiguity.

## ADR-0005: Dependency injection through an explicit context

**Status:** Accepted (M0)

**Context:** Global registries and special variables make tests order-dependent
and hide dependencies between components.

**Decision:** Each kernel owns a `<context>` mapping non-nil symbol keys to
values. The context is passed explicitly to every plugin lifecycle method and
is available via `kernel-context`. Core modules introduce no global mutable
state.

**Consequences:**

- Tests create fresh kernels and contexts per test case.
- Services published by one plugin are discovered by id through the context,
  not by requiring plugins to know each other's packages directly.
- Context keys are effectively part of the service contract and should be
  documented/exported by the providing plugin.

## ADR-0006: Plugin identifiers are non-nil symbols

**Status:** Accepted (M0)

**Context:** Plugins need stable identifiers for registration, lookup, and
dependency declarations.

**Decision:** `plugin-id` is a non-nil symbol, with keywords recommended. The
same representation is used for keys in `plugin-depends-on`.

**Consequences:**

- Lookup is cheap (`eq` comparison).
- Validation is simple and catches accidental `nil` or string ids early.
- Keywords are interned globally; a package-qualified keyword naming convention
  avoids collisions between unrelated plugins.

## ADR-0007: Dependency ordering at start with cycle detection

**Status:** Accepted (M0)

**Context:** Plugins declaring dependencies must not start before those
dependencies, and misconfigured dependency graphs should fail before side
effects run.

**Decision:** At `kernel-start`, validate that all declared dependencies are
registered, then topologically sort plugins using registration order as the
tie-breaker. Missing dependencies signal `plugin-dependency-error`; cycles
signal `plugin-dependency-cycle`. Validation happens before any lifecycle
method is invoked. Shutdown stops plugins in reverse start order.

**Consequences:**

- Deterministic start and stop order.
- Failed validation leaves the kernel in `:created` with no plugin side effects.
- Version constraints and optional dependencies are deferred to M1.

## ADR-0008: Minimal dependency footprint

**Status:** Accepted (M0)

**Context:** Every dependency adds maintenance and portability cost. The
bootstrap should prove the architecture with standard Common Lisp and as few
external libraries as possible.

**Decision:** The runtime system uses only standard Common Lisp. FiveAM is the
only test-time dependency and is loaded through the existing Quicklisp
installation. Do not add runtime dependencies without a documented
justification.

**Consequences:**

- Low setup and maintenance cost.
- Some conveniences (for example Alexandria utilities) are implemented locally
  where needed.
- Future additions (JSON, HTTP, SQLite) will require explicit ADRs.

## ADR-0009: Untrusted LLM output is a security boundary

**Status:** Accepted (policy; enforcement planned for M3/M4)

**Context:** The harness will execute tools suggested by model output. Model
output is untrusted input and must not be able to execute arbitrary Lisp in the
main process.

**Decision:** Treat all model output as untrusted data. Tool definitions and
tool execution are separate layers; tools declare explicit permissions and
high-risk actions require approval. The main Lisp process must not evaluate
LLM-generated code.

**Consequences:**

- Tool execution will be implemented with explicit capability checks rather
  than a generic `eval`.
- File and process boundaries must be enforceable per tool.
- Secrets must never be hardcoded and must not leak into model prompts by
  default.
