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

**Status:** Accepted (M0); extended by ADR-0015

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

## ADR-0010: Declarative plugin configuration validated at instantiation

**Status:** Accepted (M1)

**Context:** Plugins need configuration without introducing global variables or
ad hoc validation in each plugin. Misconfiguration should fail early and
identically across plugins.

**Decision:** Plugins declare accepted keys through `plugin-config-spec`, using
`make-config-spec` entries with optional type, default, and required flags.
Before `initialize-instance :after` completes, `<plugin>` validates the `:config`
initarg, applies defaults, rejects unknown or duplicate keys, and stores a
normalized plist. `plugin-config` returns a copy; `plugin-config-value` performs
lookups with an optional default.

**Consequences:**

- Configuration is explicit, testable, and scoped to each plugin instance.
- Plugins fail at construction time with structured conditions
  (`missing-plugin-config-key`, `unknown-plugin-config-key`,
  `invalid-plugin-config-value`, `invalid-plugin-configuration`,
  `invalid-plugin-config-spec`).
- Static config-only plugins do not need a custom `make-*` helper, though
  factories can still supply initargs.
- Specs and configuration use property lists; deeply nested schemas and
  environment/file loaders are deferred.

## ADR-0011: Structured lifecycle events with isolated observers

**Status:** Accepted (M1)

**Context:** Introspection, logging, tests, and the future Emacs interface need
visibility into lifecycle transitions. Hardwiring callbacks into the kernel
would couple it to specific consumers.

**Decision:** The kernel emits `<lifecycle-event>` objects with type, kernel,
plugin, plugin id, and optional failure condition. Observers are arbitrary
objects implementing the `observe-lifecycle-event` generic function and are
registered per kernel, either at construction or via `kernel-add-observer`.
Observer errors are isolated: they are recorded in `kernel-observer-errors`,
reported through diagnostics, and never interrupt lifecycle operations. A
built-in `<recording-observer>` supports tests and introspection.

**Consequences:**

- Event consumers are decoupled from the kernel and from each other.
- A faulty observer cannot corrupt kernel state or prevent plugin startup.
- Observer errors are observable through kernel introspection and diagnostics.
- There is no global observer bus; observers are explicit per-kernel state.

## ADR-0012: Diagnostics injected through the context

**Status:** Accepted (M1)

**Context:** The kernel needs to report operational information and failure
context, but logging must not be hardwired into the kernel or use global streams.

**Decision:** Define a minimal diagnostics protocol (`diagnostics-write`) with
null, stream, and recording sinks. `diagnostics-emit` looks up an optional sink
in the kernel context under `+diagnostics-context-key+`. Diagnostics are
best-effort: missing or failing sinks never interrupt kernel operations. The
kernel emits diagnostics for lifecycle events, kernel start/stop outcomes, and
observer failures.

**Consequences:**

- Applications choose their logging backend by publishing a sink in the context.
- Tests can capture diagnostics deterministically with
  `<recording-diagnostics>`.
- Diagnostics failures are swallowed by design; richer error reporting must use
  lifecycle events or conditions instead.
- Structured logging libraries can be integrated later by implementing a sink.

## ADR-0013: Manifest-based plugin discovery and loading

**Status:** Accepted (M1)

**Context:** Plugins should be loadable by id without hardcoding package details
into callers, while keeping the loader decoupled and safe against code execution
during manifest parsing.

**Decision:** Each plugin directory provides a `plugin.sexp` property-list
manifest with `:id`, `:system`, `:factory`, and optional `:description`.
`load-plugin-descriptor` reads exactly one form using `*read-eval*` NIL and
standard IO syntax, validates its structure, and returns a
`<plugin-descriptor>`. `discover-plugin-descriptors` scans immediate
subdirectories of a plugins directory. A `<plugin-catalog>` maps ids to
descriptors. `catalog-load-plugin` loads the ASDF system (skipping systems
already loaded in the image), resolves the factory (function, symbol, or
package-qualified string read after loading), instantiates the plugin, validates
its type and id, and optionally registers it with a kernel without starting it.

**Consequences:**

- Plugin loading is explicit and id-based; callers do not need to know plugin
  package names.
- Manifest parsing never evaluates code, but loading the referenced ASDF system
  executes trusted local Lisp code and is therefore a trust boundary.
- ASDF load failures are wrapped in `plugin-load-error` with plugin id, system,
  and cause.
- Versioned catalogs, remote manifests, and signature verification are out of
  scope.

## ADR-0014: Dynamic plugin operations with dependency checks

**Status:** Accepted (M1)

**Context:** Real applications need to add, stop, remove, or replace plugins
after a kernel is running without restarting the process or rebuilding the
kernel.

**Decision:** Allow registration while the kernel is `:created` or `:running`,
but never auto-start a plugin registered in a running kernel. Add
`kernel-start-plugin`, `kernel-stop-plugin`, `kernel-unload-plugin`, and
`kernel-replace-plugin`. Stopping or replacing blocks on started/initialized
required dependents; unloading blocks on any registered required dependent.
Optional dependents never block. Stopped plugins remain registered and may be
re-initialized by `kernel-start-plugin`. Unloaded/replaced plugins end in status
`:unregistered` and cannot be reused. Kernel restart after `:stopped` remains
unsupported.

**Consequences:**

- Kernels support bounded dynamic composition with explicit lifecycle states.
- Dependency safety is enforced before mutations except where noted.
- Replacement is not transactional: if the new plugin fails to start, the old
  plugin remains unregistered and the new one remains `:failed`.
- Kernel shutdown remains terminal; callers needing a fresh lifecycle create a
  new kernel.

## ADR-0015: Optional dependencies, version requirements, and aggregated errors

**Status:** Accepted (M1)

**Context:** M0 only checked that required dependency ids existed and ordered
plugins acyclically. Plugins also need soft dependencies and compatibility
bounds, and hidden partial failures in dependency declarations are hard to
diagnose.

**Decision:** Add `plugin-optional-dependencies` for ordering-only dependencies
that never block startup when absent. Add `plugin-version-requirements` with
plists `(:id ID :min-version STRING :max-version STRING)` using inclusive
numeric dotted version comparisons (`compare-versions`). Missing required
dependencies for a plugin are reported together via
`plugin-dependency-error-dependencies`. Version violations signal
`plugin-version-mismatch`. Invalid declarations fail at plugin instantiation
with `invalid-plugin-version-requirement`. Single-plugin start additionally
checks required dependencies are already started, signaling
`plugin-dependency-not-started`.

**Consequences:**

- Optional integrations can participate in deterministic ordering without
  becoming mandatory.
- Numeric dotted versions (for example `1.2.3`) are validated at construction;
  semver pre-release/build metadata is not supported.
- Dependency validation remains side-effect free and reports complete missing
  sets per plugin.
- Future version models can extend `compare-versions` without changing the
  requirement schema.
