# Architecture

This document describes the current architecture of Lisp Harness (M0) and the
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

## Current scope (M0)

M0 delivers the engineering foundation and a minimal plugin kernel:

- plugin protocol (generic functions and `<plugin>` base class);
- kernel registry and lifecycle (`<kernel>`);
- context for dependency injection (`<context>`);
- conditions for kernel, plugin, and context errors;
- one example plugin in its own ASDF system;
- FiveAM test suite.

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
  │  <kernel> · <plugin> protocol · <context>   │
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
| `lisp-harness/plugin-example` | `plugins/example/` | Minimal example plugin |
| `lisp-harness-tests` | `tests/` | FiveAM tests; depends on core and example plugin |

Load order inside the core system is serial:

1. `package.lisp` — exports the public kernel API.
2. `protocol.lisp` — generic functions for the plugin protocol.
3. `conditions.lisp` — condition hierarchy.
4. `context.lisp` — `<context>` and accessor functions.
5. `plugin.lisp` — `<plugin>` base class and default lifecycle methods.
6. `kernel.lisp` — `<kernel>`, registry, dependency resolution, lifecycle.

## Packages

The project uses explicit package definitions and avoids accidental exports.

| Package | Purpose |
| --- | --- |
| `lisp-harness.kernel` | Kernel, context, plugin protocol, conditions |
| `lisp-harness.plugin.example` | Example plugin and its greeting service |
| `lisp-harness.tests` | FiveAM test suites and runner |

Each package exports only its public API. Internal helpers are prefixed with `%`
and remain unexported.

## Kernel

`<kernel>` owns:

- `context` — the dependency-injection container shared with plugins;
- `plugins` — registered plugins in registration order;
- `start-order` — resolved dependency order used for reverse-order shutdown;
- `state` — `:created`, `:running`, or `:stopped`.

Public operations:

| Function | Allowed kernel state | Behavior |
| --- | --- | --- |
| `make-kernel` | — | Creates a kernel; creates a context unless one is supplied |
| `kernel-register-plugin` | `:created` | Registers a fresh plugin (`:new → :registered`) |
| `kernel-start` | `:created` | Resolves dependencies, initializes and starts plugins, state → `:running` |
| `kernel-stop` | `:created`, `:running` | Stops plugins in reverse start order, state → `:stopped` |
| `kernel-find-plugin` | any | Looks up a registered plugin by id |
| `kernel-plugins` | any | Returns registered plugins in registration order |
| `kernel-running-p` | any | True when state is `:running` |

Invalid operations signal `invalid-kernel-state`.

Kernel state is terminal after `:stopped`. A stopped kernel cannot be started or
restarted; create a new kernel instance instead.

## Plugin protocol

Plugins are CLOS instances subclassing `<plugin>`. The protocol is defined by
generic functions:

| Generic function | Role |
| --- | --- |
| `plugin-id` | Unique non-nil symbol identifier |
| `plugin-name` | Human-readable name (defaults to the id's symbol name) |
| `plugin-version` | Version string (defaults to `"0.1.0"`) |
| `plugin-depends-on` | List of plugin ids this plugin depends on |
| `plugin-status` | Current lifecycle status keyword |
| `plugin-initialize (plugin context)` | Prepare resources |
| `plugin-start (plugin context)` | Activate the plugin and publish services |
| `plugin-stop (plugin context)` | Deactivate and release resources |

Default methods for `plugin-initialize`, `plugin-start`, and `plugin-stop` are
no-ops returning the plugin, so subclasses only override what they need.

Status transitions are owned by the kernel. `plugin-status` is exported as an
accessor for introspection, but mutating it directly is outside the contract.

## Plugin lifecycle

```text
              register               initialize              start
   :new ───────────────► :registered ───────────► :initialized ─────► :started
                                                      │                  │
                                         failure ─────┤      failure ────┤
                                                      ▼                  ▼
                                                   :failed            :failed

   :initialized ── stop ──► :stopped
   :started     ── stop ──► :stopped
```

Rules:

- `kernel-register-plugin` requires plugin status `:new`; reusing a plugin
  instance in another kernel is rejected with `invalid-plugin-status`.
- `plugin-initialize` is called once after registration.
- `plugin-start` is called once after initialization.
- `plugin-stop` may be called after `:initialized` or `:started`. This allows
  rollback to release resources when a later plugin fails to start.
- A plugin whose initialize or start method signals an error is marked
  `:failed`. The plugin must clean up any partial resources acquired by the
  failing method itself; rollback only stops plugins that reached
  `:initialized` or `:started`.
- `plugin-stop` failures do not prevent the kernel from attempting to stop the
  remaining plugins.

## Dependency ordering

`plugin-depends-on` declares plugin ids that must be started before the plugin.
At `kernel-start`:

1. Every declared dependency must be registered; otherwise
   `plugin-dependency-error` is signaled.
2. Plugins are ordered topologically (dependencies before dependents), breaking
   ties by registration order.
3. If a dependency cycle exists, `plugin-dependency-cycle` is signaled with the
   ids that could not be resolved.

Dependency validation and ordering happen before any lifecycle method runs. On
failure the kernel remains in `:created` with plugin statuses unchanged.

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

This design keeps the kernel free of global registries. Tests construct fresh
kernels and contexts per case, and future subsystems can resolve collaborators
from the context instead of reaching for globals.

## Example plugin

`lisp-harness/plugin-example` demonstrates the protocol:

- `<example-plugin>` subclasses `<plugin>`.
- `plugin-start` publishes a `<greeting-service>` into the context under
  `+greeting-service-key+`.
- `plugin-stop` removes that service.
- The plugin lives in its own ASDF system and depends only on `lisp-harness`,
  proving the kernel does not depend on plugins.

## Error model

All harness conditions derive from `harness-error`:

```text
harness-error
├── context-error
│   └── missing-context-entry
├── kernel-error
│   ├── invalid-kernel-state
│   ├── duplicate-plugin
│   └── kernel-stop-error
└── plugin-error
    ├── invalid-plugin-status
    ├── plugin-dependency-error
    └── plugin-dependency-cycle
```

Conditions carry reader accessors for programmatic inspection, for example
`invalid-kernel-state-state`, `plugin-dependency-error-dependency`, and
`kernel-stop-error-errors`.

## Boundaries and non-goals

- The kernel must not depend on agent runtime, LLM, tool, or session modules.
- Plugins are not discovery-loaded in M0; callers instantiate and register them.
- No configuration system, logging, metrics, or dynamic reload yet.
- No concurrency support yet; kernel lifecycle is expected to run on one thread.
- LLM output is untrusted by policy; future tool execution must enforce
  permissions and approval separately from tool definitions.
