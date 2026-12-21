# Architecture

This document describes the current architecture of Lisp Harness (M1) and the
boundaries that later milestones must preserve.

## Goals

Lisp Harness is a Lisp-native AI Agent Harness written in Common Lisp for SBCL.
It aims to be a production-oriented agent runtime with:

- a small, capability-free kernel;
- plugins as the primary unit of extension;
- generic functions and CLOS as stable extension points;
- explicit dependency injection through a context object;
- no global mutable runtime state in core modules;
- clear separation between agent logic, LLM providers, tools, and sessions.

## Current scope (M1)

M0 delivered the engineering foundation and minimal plugin kernel. M1 turns the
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

It intentionally does **not** implement agents, LLM providers, tools, memory,
sessions, workflows, subagents, or the Emacs interface.

## Layered view

```text
        Future layers (not implemented yet)
  ┌─────────────────────────────────────────────┐
  │ Emacs interface / introspection             │  M7
  ├─────────────────────────────────────────────┤
  │ Agent Runtime                               │  M2–M6
  │  agent loop · tools · sessions · skills     │
  │  workflows · subagents                      │
  ├─────────────────────────────────────────────┤
  │ LLM Provider abstraction                    │  M2+
  ├─────────────────────────────────────────────┤
  │ Plugin Kernel (implemented)                 │
  │  registry · lifecycle · config · events     │
  │  diagnostics · introspection · loader       │
  │  <kernel> · <plugin> · <context>            │
  └─────────────────────────────────────────────┘
        Plugins extend the kernel and future layers
```

The kernel is the foundation: it must remain independent of any specific
capability. Future agent, provider, tool, and session modules will be built on
top of the kernel interfaces (or delivered as plugins), never inside it.

## Source layout and ASDF systems

| System | Path | Responsibility |
| --- | --- | --- |
| `lisp-harness` | `src/kernel/` | Core plugin kernel |
| `lisp-harness/plugin-example` | `plugins/example/` | Example plugin |
| `lisp-harness-tests` | `tests/` | FiveAM tests; depends on core and example plugin |

Load order inside the core system is serial:

1. `package.lisp` — exports the public kernel API.
2. `protocol.lisp` — generic functions for plugins, observers, and config.
3. `conditions.lisp` — condition hierarchy.
4. `context.lisp` — `<context>` and accessor functions.
5. `diagnostics.lisp` — context-injected diagnostics sinks.
6. `events.lisp` — `<lifecycle-event>` and `<recording-observer>`.
7. `config.lisp` — plugin configuration specs and validation.
8. `versions.lisp` — version parsing, comparison, and requirement validation.
9. `plugin.lisp` — `<plugin>` base class and initialization validation.
10. `kernel.lisp` — `<kernel>`, registry, dependency resolution, bulk lifecycle,
    event emission, and diagnostics integration.
11. `dynamic.lisp` — single-plugin start/stop, unload, and replace.
12. `introspection.lisp` — plugin info, kernel snapshots, describe functions.
13. `loader.lisp` — descriptors, catalog, discovery, and ASDF loading.

## Packages

The project uses explicit package definitions and avoids accidental exports.

| Package | Purpose |
| --- | --- |
| `lisp-harness.kernel` | Kernel, context, plugin protocol, config, events, diagnostics, introspection, loader, conditions |
| `lisp-harness.plugin.example` | Example plugin and its greeting service |
| `lisp-harness.tests` | FiveAM test suites and runner |

Each package exports only its public API. Internal helpers are prefixed with `%`
and remain unexported.

## Kernel

`<kernel>` owns:

- `context` — the dependency-injection container shared with plugins;
- `observers` — lifecycle observers in invocation order;
- `observer-errors` — recorded `(observer . condition)` failures;
- `plugins` — registered plugins in registration order;
- `start-order` — resolved dependency order used for reverse-order shutdown;
- `state` — `:created`, `:running`, or `:stopped`.

Public operations:

| Function | Allowed kernel state | Behavior |
| --- | --- | --- |
| `make-kernel` | — | Creates kernel, context, and initial observers |
| `kernel-register-plugin` | `:created`, `:running` | Registers fresh plugin as `:registered`; never auto-starts |
| `kernel-start` | `:created` | Validates dependencies, initializes and starts all plugins, state → `:running` |
| `kernel-stop` | `:created`, `:running` | Stops started plugins in reverse start order, state → `:stopped` |
| `kernel-start-plugin` | `:running` | Starts one `:registered` or `:stopped` plugin |
| `kernel-stop-plugin` | `:running` | Stops one active plugin, leaving it registered as `:stopped` |
| `kernel-unload-plugin` | `:created`, `:running` | Stops if active, removes plugin, status → `:unregistered` |
| `kernel-replace-plugin` | `:created`, `:running` | Unregisters old plugin and registers (and starts when active) a fresh replacement |
| `kernel-add-observer`, `kernel-remove-observer`, `kernel-observers`, `kernel-observer-errors` | any | Observer management and error introspection |
| `kernel-find-plugin`, `kernel-plugins`, `kernel-running-p` | any | Lookup and basic inspection |

Invalid operations signal `invalid-kernel-state` or `unknown-plugin`.

Kernel state is terminal after `:stopped`. A stopped kernel cannot be started or
restarted; create a new kernel instance instead.

## Plugin protocol

Plugins are CLOS instances subclassing `<plugin>`. The protocol is defined by
generic functions:

| Generic function | Role |
| --- | --- |
| `plugin-id` | Unique non-nil symbol identifier |
| `plugin-name` | Human-readable name (defaults to the id's symbol name) |
| `plugin-version` | Numeric dotted version string (defaults to `"0.1.0"`) |
| `plugin-depends-on` | Required dependency ids |
| `plugin-optional-dependencies` | Optional dependency ids used for ordering when present |
| `plugin-version-requirements` | Version bound plists for declared dependencies |
| `plugin-status` | Current lifecycle status keyword |
| `plugin-config` | Validated configuration plist copy |
| `plugin-config-spec` | Declarative configuration spec entries |
| `plugin-initialize (plugin context)` | Prepare resources |
| `plugin-start (plugin context)` | Activate the plugin and publish services |
| `plugin-stop (plugin context)` | Deactivate and release resources |

`plugin-config-value` looks up a key in the validated configuration, returning a
supplied default or signaling `missing-plugin-config-key`.

Default methods for `plugin-config-spec` return NIL; default methods for
`plugin-initialize`, `plugin-start`, and `plugin-stop` are no-ops returning the
plugin.

Status transitions are owned by the kernel. `plugin-status` is exported as an
accessor for introspection, but mutating it directly is outside the contract.

## Plugin lifecycle

```text
              register               initialize              start
   :new ───────────────► :registered ───────────► :initialized ─────► :started
                              │                       │                  │
                              │          failure ─────┤      failure ────┤
                              │                       ▼                  ▼
                              │                    :failed            :failed
                              │
                              │       :initialized ── stop ──► :stopped
                              │       :started     ── stop ──► :stopped
                              │                                  │
                              │                  kernel-start-plugin (re-initialize)
                              │                                  ▼
                              │                             :initialized
                              │
                              └───────────── unload / replace ──► :unregistered
   (:initialized, :started, :stopped, :failed) ── unload / replace ──► :unregistered
```

Rules:

- `kernel-register-plugin` requires plugin status `:new`; reusing a plugin
  instance after unload is rejected with `invalid-plugin-status`.
- `plugin-initialize` is called after registration and before start.
- `plugin-start` is called after initialization.
- `plugin-stop` may be called after `:initialized` or `:started`. This allows
  rollback to release resources when a later plugin fails to start.
- A plugin whose initialize or start method signals an error transitions to
  `:failed`. The plugin must clean up partial resources acquired by the failing
  method itself; rollback only stops plugins that reached `:initialized` or
  `:started`.
- A failed `plugin-stop` leaves the plugin status unchanged, emits a `:failed`
  event, and is re-signaled.
- In a running kernel, `kernel-stop-plugin` leaves the plugin registered in
  status `:stopped`; `kernel-start-plugin` re-initializes and starts it.
- `kernel-unload-plugin` and `kernel-replace-plugin` end the old plugin's
  lifecycle in `:unregistered`.
- `plugin-stop` failures do not prevent bulk `kernel-stop` from attempting to
  stop the remaining plugins.

## Configuration contract

Plugins declare accepted configuration with `plugin-config-spec`, returning a
list of entries built with `make-config-spec`:

```lisp
(defmethod plugin-config-spec ((plugin <example-plugin>))
  (list (make-config-spec :greeting
                          :type 'string
                          :default "Hello from the example plugin.")))
```

At instantiation, the `:config` initarg (a property list) is validated against
the spec:

- defaults are applied;
- required keys without defaults signal `missing-plugin-config-key`;
- unknown keys signal `unknown-plugin-config-key`;
- values failing `:type` signal `invalid-plugin-config-value`;
- malformed property lists or duplicate keys signal
  `invalid-plugin-configuration`;
- malformed specs signal `invalid-plugin-config-spec`.

The normalized configuration is stored in spec order. `plugin-config` returns a
fresh copy; `plugin-config-value` reads a key with an optional default. There
are no global configuration variables.

## Lifecycle events and observers

Every kernel transition emits a `<lifecycle-event>` with:

- `lifecycle-event-type` — `:registered`, `:initialized`, `:started`,
  `:stopped`, `:failed`, or `:unregistered`;
- `lifecycle-event-kernel` — the emitting kernel;
- `lifecycle-event-plugin` and `lifecycle-event-plugin-id` — the affected plugin;
- `lifecycle-event-condition` — the error condition for `:failed`, otherwise NIL.

Observers implement `observe-lifecycle-event (observer event)`. Register them
via `make-kernel :observers` or `kernel-add-observer`; invocation order matches
registration order. `<recording-observer>` stores events in memory
(`make-recording-observer`, `recording-observer-events`,
`recording-observer-clear`).

Observer failures are isolated: the kernel records `(observer . condition)`
pairs in `kernel-observer-errors`, emits a diagnostics warning, and continues
notifying remaining observers.

## Diagnostics

A minimal diagnostics facility is injected through the context under
`+diagnostics-context-key+`, keeping logging out of kernel state:

| Type / function | Role |
| --- | --- |
| `<diagnostics-sink>` | Base class for sinks |
| `diagnostics-write (sink level message &key data)` | Sink generic function |
| `<null-diagnostics>` | Discards messages |
| `<stream-diagnostics>` | Prints `[LEVEL] message data` to a stream |
| `<recording-diagnostics>` | Records entries for tests/introspection |
| `diagnostics-emit (context level message &key data)` | Resolves sink from context |

Levels are `:debug`, `:info`, `:warn`, and `:error`. `diagnostics-emit` is
best-effort: missing or failing sinks never interrupt kernel operation. The
kernel logs lifecycle events (errors for `:failed`, info otherwise), kernel
start/stop results, and observer warnings through this facility.

## Introspection

Introspection returns detached data structures:

- `plugin-info` → `<plugin-info>` with id, name, version, status, required and
  optional dependencies, version requirements, config, and class name.
- `kernel-snapshot` → `<kernel-snapshot>` with state, ordered plugin infos,
  start-order ids, and sorted context keys.
- `describe-plugin` and `describe-kernel` write human-readable summaries to a
  stream and return their argument.

Snapshots copy metadata so later kernel mutations do not affect captured
snapshots. These functions are the intended foundation for the future Emacs
interface.

## Plugin discovery and loading

Each plugin directory contains a `plugin.sexp` manifest. Example:

```lisp
(:id :example
 :system "lisp-harness/plugin-example"
 :factory "LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN"
 :description "Example plugin that publishes a greeting service while started.")
```

Loading pipeline:

1. `load-plugin-descriptor` reads one plist with `*read-eval*` NIL and
   `with-standard-io-syntax`, validates allowed keys, and returns a
   `<plugin-descriptor>`. No code is evaluated while reading.
2. `discover-plugin-descriptors` scans immediate subdirectories of a directory
   for `plugin.sexp` and returns descriptors sorted by plugin id.
3. `make-plugin-catalog` / `catalog-register-descriptor` build an id → descriptor
   catalog preserving registration order.
4. `load-plugin-system` skips systems already loaded in the image; otherwise it
   calls `asdf:load-system` and wraps failures in `plugin-load-error`.
5. `catalog-load-plugin` resolves the factory (function, symbol, or
   package-qualified string read after system load), calls it with `:initargs`,
   validates the result is a `<plugin>` with the expected id, and optionally
   registers it with `:kernel` without starting it.

`catalog-load-plugin-system` loads only the system for an id.

## Dynamic operations

- `kernel-start-plugin` starts one registered or stopped plugin in a running
  kernel. Required dependencies must be registered and started; missing ones
  signal `plugin-dependency-error` / `plugin-dependency-not-started`.
- `kernel-stop-plugin` stops one active plugin. Started or initialized required
  dependents block stopping with `plugin-has-dependents`.
- `kernel-unload-plugin` checks all required dependents (registered, regardless
  of status), stops the plugin when active, removes it from registry and start
  order, sets status `:unregistered`, and emits `:unregistered`. Optional
  dependents do not block unload.
- `kernel-replace-plugin` requires a fresh plugin with the same id, blocks when
  required dependents exist, stops and unregisters the old plugin, registers the
  new plugin, and starts it when the old plugin was active in a running kernel.
  Replacement is not transactional: if the new plugin fails to start, the old
  plugin stays `:unregistered` and the new one remains registered as `:failed`.

## Dependency ordering and versions

`plugin-depends-on` declares required plugin ids; `plugin-optional-dependencies`
declares optional ids.

At `kernel-start`:

1. Required dependencies must be registered. All missing required dependencies
   for a plugin are reported together in `plugin-dependency-error`
   (`plugin-dependency-error-dependencies`; `...-dependency` returns the first).
2. Declared version requirements are checked against registered dependencies
   (including optional ones that are present). Inclusive numeric dotted bounds
   use `compare-versions`; violations signal `plugin-version-mismatch`.
3. Plugins are ordered topologically, treating registered optional dependencies
   as ordering edges. Ties are broken by registration order.
4. Unresolvable cycles signal `plugin-dependency-cycle` with unresolved ids.

All validation happens before any lifecycle method runs. On validation failure
the kernel remains in `:created` with plugin statuses unchanged.

Shutdown uses the reverse of the resolved start order, so dependents stop before
their dependencies.

## Context and dependency injection

`<context>` is a per-kernel container mapping non-nil symbol keys (keywords are
recommended) to arbitrary values. It is passed explicitly to every plugin
lifecycle method and is accessible through `kernel-context`.

| Function | Behavior |
| --- | --- |
| `make-context` | Create an empty context |
| `context-set` | Associate a key with a value and return the value |
| `context-get` | Look up a key; return supplied default, or signal `missing-context-entry` |
| `context-remove` | Remove a key; return true if it was present |
| `context-has-p` | Test for a key without signaling |
| `context-keys` | Return a fresh unordered list of keys |

Keys must be non-nil symbols; other values signal a type error.

This design keeps the kernel free of global registries and extends naturally to
diagnostics sinks and future services.

## Example plugin

`lisp-harness/plugin-example` demonstrates the protocol:

- `<example-plugin>` subclasses `<plugin>` and declares a `:greeting`
  configuration spec with a string type and default.
- `plugin-start` publishes a `<greeting-service>` into the context under
  `+greeting-service-key+`.
- `plugin-stop` removes that service.
- `plugins/example/plugin.sexp` describes how to load it.
- The plugin lives in its own ASDF system and depends only on `lisp-harness`,
  proving the kernel does not depend on plugins.

## Error model

All harness conditions derive from `harness-error`:

```text
harness-error
├── context-error
│   └── missing-context-entry
├── invalid-version-string
├── kernel-error
│   ├── invalid-kernel-state
│   ├── duplicate-plugin
│   ├── unknown-plugin
│   └── kernel-stop-error
├── plugin-error
│   ├── invalid-plugin-status
│   ├── plugin-dependency-error
│   ├── plugin-dependency-not-started
│   ├── plugin-dependency-cycle
│   ├── plugin-has-dependents
│   ├── plugin-id-mismatch
│   ├── plugin-version-mismatch
│   ├── invalid-plugin-version-requirement
│   ├── invalid-plugin-configuration
│   ├── unknown-plugin-config-key
│   ├── missing-plugin-config-key
│   ├── invalid-plugin-config-value
│   └── invalid-plugin-config-spec
└── plugin-descriptor-error
    ├── invalid-plugin-descriptor
    ├── duplicate-plugin-descriptor
    ├── unknown-plugin-descriptor
    ├── plugin-load-error
    └── invalid-plugin-instance
```

Conditions carry reader accessors for programmatic inspection.

## Boundaries and non-goals

- The kernel must not depend on agent runtime, LLM, tool, or session modules.
- Kernel lifecycle operations are single-threaded; no concurrency guarantees.
- Kernels are not restartable after `:stopped`.
- Plugin manifests are local trusted files; loading a plugin system executes
  Lisp code through ASDF.
- Version strings are numeric dotted components; semver pre-release/build
  metadata is not supported.
- No environment/file configuration loader yet; configuration is programmatic
  through plugin initargs and factories.
- LLM output is untrusted by policy; future tool execution must enforce
  permissions and approval separately from tool definitions.
