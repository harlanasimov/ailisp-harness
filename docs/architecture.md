# Architecture

This document describes the current architecture of Lisp Harness (M7) and the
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

## Current scope (M7)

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

M2 added a provider-independent LLM layer in `lisp-harness/llm`:

- message, token usage, completion request/response, and stream event models;
- generic-function completion and streaming protocols;
- provider registry resolved through the kernel context;
- deterministic scripted fake provider with call recording;
- canonical provider error hierarchy, HTTP-style status mapping, retry policy
  with exponential backoff, and per-attempt timeout handling;
- context diagnostics integration for retry warnings.

M3 added tools and the agent runtime in separate systems:

- `lisp-harness/tools`: `<tool-call>`, `<tool-parameter>`,
  `<tool-definition>`, argument schema validation, definition registry, and a
  separate `<tool-executor>` behind `execute-tool-call`;
- `lisp-harness/agent`: `<conversation>`, `<agent>`,
  `<agent-run-result>`, structured `<model-step>`/`<tool-step>` trace, and a
  bounded model → tool call → observation turn loop with max-turn protection.

M4 hardened tool execution without changing tool definitions or the LLM
protocol:

- `<tool-permission>` declarations with canonical filesystem read/write roots,
  process executable allowlists, process working directories, risk level, and
  approval requirements (`permissions.lisp`);
- `<approval-request>`, `<approval-hook>`, `request-tool-approval`, function and
  allow/deny approvers, and executor approval enforcement (`approval.lisp`,
  `executor.lisp`);
- executor permission registry, active-permission binding/restoration, and
  enforcement order in `execute-tool-call`;
- filesystem/process boundary helpers (`boundaries.lisp`): canonical path
  containment and symlink-safe reads/writes, allowlisted canonical executables,
  permitted working directories, explicit arguments, no shell, and a clean
  non-inherited process environment;
- the `:lisp-harness.tools.security` FiveAM suite, including agent-loop
  integration for denied tool steps.

M5 added session persistence and replay in `lisp-harness/session`:

- immutable `<session>` snapshots of conversation messages and model/tool trace
  steps with validated safe ids and metadata;
- pluggable `<session-store>` generic operations with context resolution,
  an insertion-ordered memory store, and an S-expression file store with atomic
  replacement;
- safe serialization/deserialization of messages, tool calls, completion
  requests/responses, token usage, tool definitions/parameters, trace steps,
  and error condition metadata (`*read-eval*` disabled, strict validation);
- replay/inspection helpers (`session-from-agent`,
  `restore-session-conversation`, `restore-session-trace`, `replay-session`,
  `session-summary`, `describe-session`) and agent persistence helpers;
- the `:lisp-harness.session` FiveAM suite covering model validation, snapshots,
  memory/file stores, malformed/traversal/eval-injection files, replayed
  condition metadata, context integration, and replay isolation.

M6 added skills, workflows, and subagents in `lisp-harness/orchestration`:

- `<skill>`, `<skill-registry>`, deterministic selection
  (`select-skill`/`select-skills`), prompt rendering, safe `skill.sexp`
  descriptor loading (inline or bare-filename instruction file), and
  context-resolved skill registries;
- `<workflow-step>`/`<workflow>` definitions, `<workflow-registry>`, prompt
  templates (`{{input}}`, `{{previous}}`, `{{step:ID}}`), skill-prefixed
  prompts, sequential `run-workflow` over an injected agent factory with
  step/workflow `max-turns` and structured results that stop on first error;
- `<subagent>` specs, isolated child contexts cloned from parent provider
  registries, `<budgeted-tool-executor>` enforcing `max-tool-calls` alongside
  agent `max-turns`, structured `<subagent-run-result>` values capturing
  errors/budget flags/agent/context, and `run-subagent-tasks` sequential
  orchestration with fresh contexts and budgets per task;
- the `:lisp-harness.orchestration` FiveAM suite covering model validation,
  loading/selection, templates, workflow success/error/budgets, isolation,
  subagent tool/turn budgets, provider failures, and task orchestration.

M7 added Emacs-native inspection in `lisp-harness/control` and
`emacs/lisp-harness.el`:

- explicit `<control-plane>` registries for kernels, agents, and session stores
  with duplicate/unknown/invalid-id conditions and an optional default plane
  used by SLY/SLIME/Emacs entry points;
- SLY/SLIME-friendly read-only control commands returning deterministic
  inspection plists (`kernel-data`, `plugins-data`, `sessions-data`,
  `session-data`, `agents-data`, `agent-trace-data`) and formatted render strings
  (`render-kernel`, `render-plugins`, `render-sessions`, `render-session`,
  `render-agents`, `render-agent-trace`);
- project-local Emacs Lisp `emacs/lisp-harness.el` with `lisp-harness-mode`
  read-only buffers, refresh/quit bindings, SLY/SLIME/injected-evaluator
  transport, and inspection commands;
- Lisp `:lisp-harness.control` FiveAM tests plus Emacs ERT tests and
  `scripts/check-emacs.sh` byte-compilation with warnings as errors.

It intentionally does **not** implement concrete LLM HTTP provider adapters,
OS-level sandboxing, or concurrency.

## Layered view

```text
  ┌─────────────────────────────────────────────┐
  │ Emacs-native interface (implemented M7)     │
  │  SLY/SLIME control plane · read-only buffers│
  ├─────────────────────────────────────────────┤
  │ Orchestration (implemented M6)              │
  │  skills · workflows · isolated subagents    │
  ├─────────────────────────────────────────────┤
  │ Session persistence & replay (implemented M5)│
  │  snapshots · stores · serialization · replay │
  ├─────────────────────────────────────────────┤
  │ Agent Runtime (implemented M3)              │
  │  conversation · bounded turn loop · trace   │
  ├─────────────────────────────────────────────┤
  │ Tools (implemented M3–M4)                   │
  │  definitions · registry · executor          │
  │  permissions · approval · boundaries        │
  ├─────────────────────────────────────────────┤
  │ LLM Provider abstraction (implemented M2)   │
  │  messages · requests · responses · streams  │
  │  provider protocol · registry · retry · fake│
  ├─────────────────────────────────────────────┤
  │ Plugin Kernel (implemented M0–M1)           │
  │  registry · lifecycle · config · events     │
  │  diagnostics · introspection · loader       │
  │  <kernel> · <plugin> · <context>            │
  └─────────────────────────────────────────────┘
        Plugins extend the kernel and future layers
```

The kernel is the foundation: it must remain independent of any specific
capability. Dependency direction is strictly one-way:
`kernel ← tools ← llm ← agent`, with `session`, `orchestration`, and `control`
as separate consumers above the agent runtime (control also depends on session
for inspection). Future interfaces build on top of these layers (or ship as
plugins), never inside the kernel.

## Source layout and ASDF systems

| System | Path | Responsibility |
| --- | --- | --- |
| `lisp-harness` | `src/kernel/` | Core plugin kernel |
| `lisp-harness/tools` | `src/tools/` | Tool calls, definitions, registry, permissions, approvals, executor, boundaries |
| `lisp-harness/llm` | `src/llm/` | LLM provider abstraction and fake provider |
| `lisp-harness/agent` | `src/agent/` | Conversation, bounded turn loop, step trace |
| `lisp-harness/session` | `src/session/` | Session snapshots, serialization, stores, replay, inspection |
| `lisp-harness/orchestration` | `src/orchestration/` | Skills, workflows, isolated budgeted subagents |
| `lisp-harness/control` | `src/control/` | Control-plane registries and read-only Emacs/SLY inspection |
| `lisp-harness/plugin-example` | `plugins/example/` | Example plugin |
| `lisp-harness-tests` | `tests/` | FiveAM tests; depends on core, tools, LLM, agent, session, orchestration, control, and example plugin |
| `emacs/lisp-harness.el` | `emacs/` | Emacs Lisp inspection buffers/commands (separate, not an ASDF system) |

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

Load order inside `lisp-harness/tools` is serial:

1. `package.lisp` — exports the public tools API.
2. `protocol.lisp` — `execute-tool-call` and `request-tool-approval` generics.
3. `conditions.lisp` — tool condition hierarchy.
4. `tool-call.lisp` — `<tool-call>`.
5. `definition.lisp` — parameters, definitions, `validate-tool-arguments`.
6. `registry.lisp` — `<tool-registry>`.
7. `permissions.lisp` — `<tool-permission>`, validation, canonicalization.
8. `approval.lisp` — `<approval-request>`, `<approval-hook>`, approvers.
9. `executor.lisp` — `<tool-execution-context>`, `<tool-executor>`, permission
   registry, approval hook, enforced `execute-tool-call`.
10. `boundaries.lisp` — filesystem and process boundary helpers.

Load order inside `lisp-harness/llm` is serial:

1. `package.lisp` — exports the public LLM API.
2. `protocol.lisp` — provider, stream, and retryability generics.
3. `conditions.lisp` — LLM and provider condition hierarchy.
4. `model.lisp` — messages, tool-call metadata, token usage, requests, responses,
   stream events.
5. `errors.lisp` — status-code mapping and retryable error classification.
6. `provider.lisp` — `<llm-provider>` base class and `<provider-registry>`.
7. `retry.lisp` — retry policy, timeout helper, and `call-with-retry`.
8. `fake.lisp` — deterministic `<fake-provider>` and `<fake-stream>`.
9. `client.lisp` — `complete-with-context` and `stream-with-context`.

Load order inside `lisp-harness/agent` is serial:

1. `package.lisp` — exports the public agent API.
2. `conditions.lisp` — agent condition hierarchy.
3. `conversation.lisp` — `<conversation>`.
4. `trace.lisp` — steps and `<agent-trace>`.
5. `agent.lisp` — `<agent>`, `make-agent`, `<agent-run-result>`.
6. `loop.lisp` — `run-agent` and the bounded turn loop.

Load order inside `lisp-harness/session` is serial:

1. `package.lisp` — exports the public session API.
2. `conditions.lisp` — session/store conditions and replayed-condition type.
3. `model.lisp` — `<session>`, id/metadata validation, accessors.
4. `serialization.lisp` — safe S-expression encoding and decoding.
5. `replay.lisp` — agent snapshots, replay, summaries, descriptions.
6. `store.lisp` — store generics, memory/file stores, context helpers.

Load order inside `lisp-harness/orchestration` is serial:

1. `package.lisp` — exports the public orchestration API.
2. `conditions.lisp` — skill, workflow, and subagent condition hierarchy.
3. `util.lisp` — internal list/metadata/file validation helpers.
4. `skill.lisp` — `<skill>`, registry, selection, rendering, descriptor loading,
   context helpers.
5. `workflow.lisp` — workflow steps/definitions/registry, templates, results,
   `run-workflow`.
6. `subagent.lisp` — `<subagent>`, isolated contexts, budgeted executor,
   results, `run-subagent`, `run-subagent-tasks`.

Load order inside `lisp-harness/control` is serial:

1. `package.lisp` — exports the public control API.
2. `conditions.lisp` — control-plane condition hierarchy.
3. `plane.lisp` — `<control-plane>`, registries, default plane, id lookup.
4. `inspect.lisp` — data conversion and formatted render functions.

The Emacs Lisp interface lives outside ASDF in `emacs/lisp-harness.el` with
tests in `emacs/lisp-harness-test.el`.

## Packages

The project uses explicit package definitions and avoids accidental exports.

| Package | Purpose |
| --- | --- |
| `lisp-harness.kernel` | Kernel, context, plugin protocol, config, events, diagnostics, introspection, loader, conditions |
| `lisp-harness.tools` | Tool calls, definitions, validation, registry, permissions, approval hooks, executor, filesystem/process boundaries |
| `lisp-harness.llm` | LLM model (including tool-call metadata), provider protocol/registry, retry/errors, fake provider |
| `lisp-harness.agent` | Conversation, agent configuration, bounded loop, step trace |
| `lisp-harness.session` | Session snapshots, context-resolved stores, serialization, replay/inspection |
| `lisp-harness.orchestration` | Skills/loading/selection, workflow definitions/execution, isolated budgeted subagents |
| `lisp-harness.control` | Control-plane registries and kernel/plugin/session/agent inspection data and renderers |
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

## LLM provider abstraction (M2)

The `lisp-harness/llm` system is provider-independent: it defines value objects,
protocols, resolution, and resilience behavior, but does not depend on any
concrete LLM HTTP API.

### Message, request, and response model

- `<message>` carries a `:role` (`:system`, `:user`, `:assistant`, or `:tool`)
  and string `:content`. Assistant messages may carry a list of `<tool-call>`
  objects (`message-tool-calls`); tool messages may carry correlation metadata
  `tool-call-id` and `tool-name`. Constructors: `make-message`,
  `make-system-message`, `make-user-message`, `make-assistant-message`,
  `make-tool-message`.
- `<token-usage>` carries optional `prompt-tokens`, `completion-tokens`, and
  computed or explicit `total-tokens`. Constructed with `make-token-usage`.
- `<completion-request>` carries `model` (non-empty string), non-empty
  `messages` list, optional non-negative `temperature`, optional positive
  `max-tokens`, and optional `tools` list of `<tool-definition>` objects.
  Constructed with `make-completion-request`.
- `<completion-response>` carries an `:assistant` `<message>`,
  `finish-reason`, `model`, and optional `<token-usage>`. Constructed with
  `make-completion-response`.

All constructors validate their inputs and signal `invalid-llm-message`,
`invalid-completion-request`, `invalid-completion-response`, or
`invalid-stream-event` with a reason string.

### Streaming protocol

- `<stream-event>` subclasses: `<text-delta>` (`text-delta-text`) and
  `<stream-finish>` (`stream-finish-finish-reason`, `stream-finish-usage`).
- `<llm-stream>` is consumed with `llm-stream-next` returning the next event or
  NIL, and closed with `llm-stream-close`.
- `collect-llm-stream` drains a stream and returns `(values text
  finish-reason usage events)`, closing the stream in an `unwind-protect` unless
  `:close nil` is supplied.

### Provider protocol and context registry

- `<llm-provider>` has a non-nil symbol `provider-id` and subclasses implement
  `provider-complete (provider request)` and `provider-stream (provider
  request)`.
- `<provider-registry>` maps provider ids to provider instances in registration
  order (`make-provider-registry`, `provider-registry-register`,
  `provider-registry-find`, `provider-registry-remove`,
  `provider-registry-providers`, `provider-registry-ids`).
- A registry is installed in a kernel context under
  `+provider-registry-context-key+` via `install-provider-registry`.
  `resolve-provider` looks up a provider id from that context and signals
  `provider-registry-missing` or `unknown-provider` as appropriate.
- No global provider registry or provider state is used.

### Errors, retries, and timeouts

LLM conditions derive from `llm-error`, which derives from the kernel's
`harness-error`. Provider failures share a canonical `provider-error` base with
`provider-id`, `message`, `cause`, and optional `status-code` slots:

- retryable: `provider-timeout-error`, `provider-rate-limit-error` (optional
  `retry-after`), `provider-transient-error`;
- non-retryable: `provider-authentication-error`,
  `provider-invalid-request-error`, `provider-response-error`,
  `provider-unexpected-error`.

`retryable-error-p` classifies conditions. `map-provider-status` maps HTTP-style
status codes (408/504 timeout, 429 rate limit, 5xx transient, 401/403
authentication, 4xx invalid request). `make-provider-error` constructs canonical
conditions by kind.

`<retry-policy>` (`make-retry-policy`) defines `max-attempts`, `base-delay`,
`max-delay`, and `multiplier`. `retry-policy-delay` computes capped exponential
backoff per failed attempt. `call-with-retry` runs an operation with:

- per-attempt timeout (on SBCL via `sb-ext:with-timeout`, mapped to
  `provider-timeout-error`; other implementations currently fall back to no
  timeout);
- retries only for retryable errors up to `max-attempts`, using a caller-supplied
  `sleep-function` (injectable for deterministic tests);
- rate-limit delays extended to at least `retry-after`;
- mapping of non-provider errors into `provider-unexpected-error` with cause.

`complete-with-context` and `stream-with-context` resolve a provider through the
context, apply the retry policy and timeout, validate response/stream types, and
report retries through context diagnostics at `:warn`. Retries apply to
completion calls and stream establishment; mid-stream iteration errors are
surfaced without automatic replay. When `stream-with-context` is given a
timeout, each `llm-stream-next` call is also bounded by that timeout.

### Deterministic fake provider

`<fake-provider>` implements the protocol with scripted behaviors and no network
access:

- Completion behaviors: success strings, prebuilt `<completion-response>`
  objects, condition objects, or plists with `:content`, `:finish-reason`,
  `:usage`, `:model`, `:delay`, `:tool-calls` (list of `<tool-call>` objects or
  `(:id ... :name ... :arguments ...)` plists), and error keys (`:error`,
  `:kind`, `:status`, `:message`, `:cause`, `:retry-after`). When tool calls are
  present without an explicit finish reason, `:tool-calls` is used.
- Stream behaviors: strings, condition objects, or plists with `:deltas` or
  explicit `:events`, `:finish-reason`, `:usage`, `:delay`, `:chunk-delay`,
  setup error keys, and optional `:mid-error` after `:after` events.
- The last scripted behavior repeats after the script is exhausted.
- `fake-provider-calls` returns chronological call records
  (`:operation`/`:request`); `fake-provider-clear-calls` resets the log.

### Credential policy

The abstraction contains no credentials and no hardcoded API keys. Real provider
adapters introduced later must resolve credentials from environment variables or
external configuration, never from source literals, and must not log or persist
secrets. The fake provider needs no credentials.

## Tools and separated execution (M3–M4)

The `lisp-harness/tools` system separates descriptive tool definitions from
execution, and layers explicit permissions, approval hooks, and
filesystem/process boundaries on top of execution without changing tool
metadata or model-facing schemas.

### Tool calls

`<tool-call>` represents a model-requested invocation:

- `tool-call-id`: non-empty correlation string;
- `tool-call-name`: non-nil symbol identifying the tool;
- `tool-call-arguments`: property list with non-nil symbol keys (copied).

Invalid values signal `invalid-tool-call`.

### Tool parameters and definitions

- `<tool-parameter>` declares `name`, `type` (Common Lisp type specifier,
  default `T`), `description`, `required-p`, and optional `default` with
  `default-supplied-p`. Invalid declarations signal
  `invalid-tool-parameter`; a default that fails its declared type is rejected.
- `<tool-definition>` holds `id`, `description`, and a list of unique
  `<tool-parameter>` objects. Definitions contain **no executable code** and
  signal `invalid-tool-definition` when malformed.
- `tool-definition-find-parameter` looks up a parameter by name.
- `validate-tool-arguments` checks that arguments form a proper property list,
  rejects non-symbol/duplicate/unknown keys, enforces required parameters and
  parameter types, applies defaults, and returns a normalized plist ordered by
  the definition's parameters. Failures signal `invalid-tool-arguments` with
  tool id, original arguments, and reason.

### Definition registry

`<tool-registry>` stores definitions by id in registration order
(`make-tool-registry`, `tool-registry-register`, `tool-registry-find`,
`tool-registry-remove`, `tool-registry-definitions`, `tool-registry-ids`).
Registering a duplicate id signals `duplicate-tool`. The registry never
executes tools.

### Execution layer

- `<tool-execution-context>` carries an optional kernel `context`, the
  `<tool-definition>` used for per-call validation, and the active
  `<tool-permission>` bound by the executor for the duration of a call.
- `<tool-executor>` maps tool ids to handler functions independently of the
  definition registry (`make-tool-executor`, `tool-executor-register`,
  `tool-executor-find`, `tool-executor-unregister`, `tool-executor-ids`).
  `make-tool-executor :handlers` accepts a plist of ids to function designators.
  Duplicate handlers signal `duplicate-tool-handler`; malformed or non-callable
  handlers signal `invalid-tool-handler`.
- `<tool-executor>` also owns a permission registry
  (`tool-executor-register-permission`, `tool-executor-find-permission`,
  `tool-executor-remove-permission`, `tool-executor-permissions`) and an
  approval hook (`make-tool-executor :permissions`, `:approval-hook`;
  `tool-executor-approval-hook`, `tool-executor-set-approval-hook`). Duplicate
  permissions signal `duplicate-tool-permission`; invalid hooks signal
  `invalid-tool-approval-hook`.
- `execute-tool-call (executor tool-call execution-context)` is the stable
  execution entry point and enforces this order:
  1. looks up the handler for `tool-call-name`; missing handlers signal
     `unknown-tool-handler`;
  2. when the execution context carries a definition, validates and normalizes
     untrusted arguments with `validate-tool-arguments`;
  3. looks up the tool id's permission and binds it into the execution context
     for the call, restoring the previous value with `unwind-protect` on
     success or error;
  4. when the permission requires approval, calls the configured approval hook
     (if any) with an `<approval-request>`; a missing hook or denial signals
     `tool-approval-denied` and prevents handler execution. Approval is not
     consulted for low-risk tools or before argument validation succeeds;
  5. invokes the handler as `(arguments execution-context)` and returns its
     result. Handler errors propagate to the caller.

### Tool permissions

`<tool-permission>` is an explicit capability declaration keyed by tool id,
constructed with `make-tool-permission`:

- `filesystem-read-roots` and `filesystem-write-roots` — lists of existing
  absolute directories, canonicalized with `truename`;
- `process-executables` — list of existing absolute non-directory paths whose
  canonical names form the executable allowlist;
- `process-working-directories` — list of existing absolute canonical
  directories allowed as process working directories;
- `risk-level` — `:low` (default), `:medium`, or `:high`;
- `requires-approval-p` — explicit approval flag; effective approval is true
  when the flag is true or `risk-level` is `:high`.

Invalid ids, risk levels, flags, relative/missing roots, missing executables,
or directory-as-executable declarations signal `invalid-tool-permission`.
Empty capability lists deny the corresponding capability.

### Approval hooks

`<approval-request>` carries the `<tool-call>`, optional `<tool-definition>`,
`<tool-permission>`, validated argument plist, and `<tool-execution-context>`.
`<approval-hook>` defines the `request-tool-approval (hook request)` generic
protocol. Built-in implementations are `<function-approval-hook>` (wrapping a
function or fbound symbol via `make-function-approval-hook`),
`<allow-all-approver>`, and `<deny-all-approver>`. A hook returns true to
approve, or `(values nil reason)` to deny; the denial reason is attached to
`tool-approval-denied`. External policy stores or UIs can subclass
`<approval-hook>` without changing executor callers.

### Filesystem boundary

`boundaries.lisp` provides helpers that use the execution context's active
permission and signal `tool-permission-denied` with tool id, operation,
target, and reason when authorization fails:

- `authorize-tool-path (execution-context path mode)` supports `:read` and
  `:write`. It rejects missing active permissions, non-string/non-pathname
  values, NUL characters, and relative paths. Existing targets resolve through
  `truename` so symlinks and `..` traversal are checked at their canonical
  destination. For new write targets the file name and an existing canonical
  parent directory are required, and the target is merged into the canonical
  parent. The canonical target must be under a canonical root from the
  matching read/write roots by directory-component prefix.
- `read-tool-file` authorizes `:read`, requires the target to name a regular
  file, and returns UTF-8 content.
- `write-tool-file` authorizes `:write`, validates string content and
  `:if-exists` (`:error` default, `:supersede`, `:append`), requires a file
  name, writes UTF-8, and returns the canonical pathname.

### Process boundary

`run-tool-process (execution-context program arguments &key directory
environment)`:

- requires an active permission and an absolute `program` whose canonical
  `truename` is a regular file exactly matching a `process-executables` entry;
- requires an absolute existing `directory` whose canonical `truename` is under
  a permitted `process-working-directories` root (there is no implicit current
  directory);
- requires `arguments` to be a list of strings without NUL, and runs the
  program directly via UIOP with a command list and `:force-shell nil` (no
  shell interpretation);
- never inherits the parent environment. When `environment` is omitted or NIL,
  only `((:lang . "C"))` is passed; caller-supplied environments must be
  `(keyword . string)` pairs without NUL;
- returns `<tool-process-result>` with exit code, stdout, and stderr; launch
  failures or malformed process requests signal `tool-process-error`.
  Nonzero exit codes are returned in the result rather than raised.

These are application-layer policies: handlers must call the helpers for
enforcement, and there is no OS-level sandbox or resource limiting yet.

## Agent runtime loop (M3)

The `lisp-harness/agent` system implements a bounded, tool-calling agent loop
on top of the LLM provider abstraction and tool protocol. Agent state is kept
in the agent instance (conversation and trace); persistent session snapshots
are captured and replayed by `lisp-harness/session` (M5).

### Conversation

`<conversation>` is an append-only message history owned by an agent:

- `make-conversation` accepts initial `:messages` and an optional
  `:system-prompt` prepended as a `:system` message;
- `conversation-append-message` / `conversation-append-messages` append
  validated `<message>` objects;
- `conversation-messages` returns a fresh chronological list;
  `conversation-length` and `conversation-last-message` inspect state.

### Agent configuration

`<agent>` (created with `make-agent`) holds:

- `context` — kernel `<context>` used for provider resolution and tool
  execution context;
- `provider-id` and `model` — resolved through `complete-with-context` at run
  time;
- `conversation` — `<conversation>` (or a new one seeded with
  `:system-prompt`);
- `tool-registry` and `tool-executor` — tool definitions and execution handlers;
- `trace` — `<agent-trace>`;
- `max-turns` — positive turn budget (default 8);
- `temperature`, `max-tokens` — optional request settings;
- `retry-policy`, `timeout` — provider retry/timeout settings.

Invalid settings signal `invalid-agent-configuration`.

### Bounded turn loop

`run-agent (agent &key max-turns)` enforces a reentrancy guard
(`agent-already-running`) and resets the running flag in `unwind-protect`. Each
turn:

1. Builds a `<completion-request>` from the current conversation, model,
   temperature/max-tokens, and the registry's tool definitions.
2. Calls `complete-with-context` with the agent's context, provider id, retry
   policy, and timeout.
3. Records a `<model-step>` (request and response) and appends the assistant
   message to the conversation.
4. If the assistant message has `message-tool-calls`, executes them in order:
   - looks up the `<tool-definition>` (missing definitions become `unknown-tool`
     errors);
   - creates a `<tool-execution-context>` with the kernel context and
     definition and calls `execute-tool-call`;
   - converts the handler result to text, appends a `:tool` `<message>` with
     `tool-call-id`/`tool-name`, and records a `<tool-step>`;
   - on any execution error, appends an observation beginning with
     `"Tool error:"` and records an errored `<tool-step>` with the condition;
   - continues to the next turn after all tool calls.
5. If there are no tool calls, returns an `<agent-run-result>` with stop reason
   `:completed`.

If the turn budget is exhausted, the loop stops with stop reason `:max-turns`.
Provider failures record an errored `<model-step>` and are re-signaled.

### Structured step trace

Every trace step is an `<agent-step>` with `index` (1-based, assigned by
`agent-trace-add-step`), `turn`, `kind`, `status` (`:ok` or `:error`), and
optional error `condition`:

- `<model-step>` (`:model-call`) carries the request and optional response;
- `<tool-step>` (`:tool-call`) carries the `<tool-call>`, raw arguments, and
  observation result.

`<agent-trace>` supports `agent-trace-add-step`, `agent-trace-steps` (fresh
chronological list), `agent-trace-length`, and `agent-trace-clear`.

### Run result

`<agent-run-result>` exposes `final-message`, `stop-reason` (`:completed` or
`:max-turns`), `turns` (model calls performed), and `last-response`.

## Session persistence and replay (M5)

The `lisp-harness/session` system captures agent state as immutable snapshots
and persists them behind a pluggable store abstraction. It depends on the agent
runtime and does not alter the agent loop or provider protocol.

### Session model

- `<session>` holds a validated safe `id` (non-empty string of at most 128
  ASCII letters, digits, `-`, `_`, or `.`, excluding `.` and `..`), a metadata
  property list, chronological `<message>` objects, and chronological
  `<model-step>`/`<tool-step>` objects.
- `make-session` validates all fields and copies top-level lists; readers
  `session-metadata`, `session-messages`, and `session-steps` return fresh
  lists. `session-message-count` and `session-step-count` report sizes.
- `session-from-agent` snapshots `(agent-conversation agent)` messages and
  `(agent-trace agent)` steps without modifying the agent; later agent activity
  does not mutate the captured session.

### Stores and serialization

- `<session-store>` defines a generic protocol: `session-store-save` (upsert),
  `session-store-load`, `session-store-delete`, `session-store-ids`, and
  `session-store-contains-p`. Stores are resolved from `<context>` under
  `+session-store-context-key+` via `install-session-store` and
  `context-session-store`; missing stores signal `session-store-missing`.
- `<memory-session-store>` stores snapshots by id in insertion order and
  supports seeding via `make-memory-session-store :sessions`.
- `<file-session-store>` stores one `<id>.sexp` file per session in an absolute
  directory. Save validates ids, writes a temporary file, and atomically
  replaces the target; listing returns sorted ids. File I/O failures are
  wrapped in `session-persistence-error`, missing sessions signal
  `unknown-session`, and malformed content signals `invalid-session-data`.
- The S-expression format includes an explicit version marker and encodes
  messages, tool calls, completion requests/responses, token usage, tool
  definitions/parameters, trace steps, and error condition type/message
  metadata. Reading binds `*read-eval*` to NIL, uses a copied standard
  readtable, rejects empty/trailing data, validates ids/versions/shapes, and
  rejects files whose stored id differs from the requested id.
- Serialized conditions cannot be reconstructed as arbitrary condition classes;
  they become `session-replayed-condition` instances preserving the original
  type name and report text while remaining `error` conditions for trace steps.

### Replay and inspection

- `restore-session-conversation` returns a fresh `<conversation>` from session
  messages; `restore-session-trace` clones steps into a fresh `<agent-trace>`
  with chronological indexes.
- `replay-session` returns a `<session-replay>` containing session id,
  metadata, the restored conversation, and the restored trace. Repeated replays
  are isolated from each other and from the session snapshot.
- `session-summary` returns a deterministic plist of counts (messages, steps,
  model steps, tool steps, error steps, metadata); `describe-session` writes a
  human-readable summary to a stream and returns the session.
- `save-session-with-context`, `load-session-with-context`,
  `persist-agent-session`, and `persist-agent-session-with-context` provide
  convenience integration without coupling the agent loop to persistence.

## Skills, workflows, and subagents (M6)

The `lisp-harness/orchestration` system depends on kernel, tools, LLM, and
agent. It provides three related capabilities without modifying the agent loop:
reusable skills, sequential workflows over agent-backed steps, and isolated
budgeted subagents.

### Skills

- `<skill>` holds a non-nil symbol `id`, non-empty `name` and `instructions`,
  a `description`, keyword symbols, and metadata plist. `make-skill` validates
  fields; `skill-keywords`/`skill-metadata` return fresh copies.
- `<skill-registry>` stores skills by id in registration order with
  `skill-registry-register` (duplicate -> `duplicate-skill`),
  `skill-registry-find`, `skill-registry-remove`, `skill-registry-skills`,
  `skill-registry-ids`, and `resolve-skill` (unknown -> `unknown-skill`).
- Selection is deterministic: `select-skills` lowercases the prompt and scores
  keyword substring matches (weight 2), id substring matches, and name
  substring matches; ties preserve registration order. `select-skill` returns
  the top match or NIL; optional `:limit` must be a positive integer.
- `render-skill-prompt` prefixes a prompt with `Skill: <name>`, instructions,
  and a blank line.
- Loading: `load-skill-file` reads a property-list `skill.sexp` descriptor with
  `*read-eval*` disabled and trailing-data rejection. Accepted keys are `:id`
  (required), `:name`, `:description`, `:keywords`, `:metadata`, and exactly
  one of `:instructions` or `:instructions-file`; instruction files must be
  safe bare filenames resolved next to the descriptor. Malformed descriptors
  signal `invalid-skill-descriptor`; I/O failures signal `skill-load-error`.
  `discover-skill-files` finds immediate-subdirectory `skill.sexp` files sorted
  by namestring; `load-skill-registry` loads and registers skills sorted by id.
- Context helpers: `+skill-registry-context-key+`, `install-skill-registry`,
  and `context-skill-registry` (missing -> `skill-registry-missing`).

### Workflows

- `<workflow-step>` holds `id`, `description`, `prompt` template, optional
  `skill-id`, optional `max-turns`, and metadata. `<workflow>` holds `id`,
  `description`, a non-empty list of unique steps, optional workflow
  `max-turns`, and metadata; duplicate step ids signal
  `duplicate-workflow-step`. `<workflow-registry>` supports register/find/
  remove/lists with `duplicate-workflow` on duplicate ids.
- `render-workflow-prompt` substitutes `{{input}}`, `{{previous}}`, and
  `{{step:ID}}` (matching step-id symbol names case-insensitively) from an
  outputs alist; empty/unknown/unclosed placeholders signal
  `invalid-workflow-template`, while invalid argument types signal
  `invalid-workflow-execution`.
- `run-workflow` validates arguments, then runs steps sequentially. For each
  step it renders the prompt, prefixes instructions from the resolved skill
  (explicit `:skill-registry`, else `skill-registry-missing`), calls the
  injected agent factory as `(factory step rendered-prompt)`, appends a `:user`
  message with the rendered prompt, and runs the returned agent with effective
  max-turns `(or step-max-turns workflow-max-turns)` (or agent default when
  both NIL).
- Each step produces a `<workflow-step-result>` (step, step-id, index, rendered
  prompt, output, agent-run-result, status `:ok`/`:error`, condition). The
  first error stops execution and returns a `<workflow-run-result>` with stop
  reason `:error`, accumulated step results, previous final output, and the
  error condition; all-success runs return `:completed` with final output.

### Subagents

- `<subagent>` specifies `id`, `provider-id`, `model`, optional `system-prompt`,
  `tool-registry`, `tool-executor`, `max-turns` (default 4), `max-tool-calls`
  (default 8; NIL unlimited), `temperature`, `max-tokens`, `retry-policy`, and
  `timeout`; invalid settings signal `invalid-subagent`.
- `make-isolated-subagent-context` creates a fresh `<context>` containing a new
  provider registry populated with the parent's providers when present; other
  parent entries are not copied and child mutations do not affect the parent.
- `run-subagent` validates arguments, creates a fresh child context (default
  isolated context or explicit `:context-factory (parent subagent)`), wraps the
  subagent tool executor in an internal `<budgeted-tool-executor>`, creates an
  `<agent>` with `max-turns`, appends a `:user` task message, and runs it.
  The budgeted executor counts allowed tool calls and signals
  `subagent-budget-exceeded` (kind/limit/used/tool-id) when `max-tool-calls` is
  exceeded; the agent records that as a tool error observation and continues,
  while the result reports `budget-exceeded-p` when tool budget is hit or
  `run-agent` stops at `:max-turns`.
- `<subagent-run-result>` exposes subagent id, task, status (`:ok`/`:error`),
  condition, agent-run-result, output, stop-reason, turns, tool-call-count,
  budget-exceeded-p, the created agent, and child context. Execution errors are
  captured with status `:error`; invalid call arguments/context factories are
  validated or captured as `invalid-subagent-execution`.
- `run-subagent-tasks` runs a list of task strings sequentially as separate
  isolated invocations with fresh contexts and budgets, returning results in
  order.

## Emacs-native interface (M7)

The `lisp-harness/control` system provides a read-only control plane and
inspection commands designed to be called from SLY/SLIME or any external
evaluator. The Emacs Lisp package `emacs/lisp-harness.el` renders their results
in read-only buffers.

### Control plane and registries

- `<control-plane>` explicitly registers kernels, agents, and session stores
  keyed by non-nil symbol or non-empty string ids, preserving registration
  order. Operations: `control-kernel-register/find/remove/ids`,
  `control-agent-register/find/remove/ids`, and
  `control-store-register/find/remove/ids`. Duplicate ids signal
  `duplicate-control-entry`; invalid ids signal `invalid-control-id`; lookup
  failures signal `unknown-control-entry`.
- `*control-plane*` is an optional default plane used only when command callers
  omit an explicit `plane`; `install-control-plane`/`default-control-plane`
  manage it and missing defaults signal `control-plane-missing`.
- Lookup by omitting an id selects the first registered entry. Lookup by a
  symbol/string differing only in case or symbol-name falls back to a
  case-insensitive name match, which makes Emacs string prompts convenient while
  preserving exact ids for registration.

### Inspection data and Slime/Slynk-friendly commands

All inspection functions accept an optional explicit `plane`; when omitted they
use `*control-plane*`. They return deterministic plists or formatted strings
that SLY/SLIME can marshal as simple values:

- Kernel/plugins: `kernel-data` (id, state, start order, context keys, plugin
  plists), `plugins-data`, `render-kernel`, `render-plugins`.
- Sessions: `sessions-data` (summary plists with `:store-id`),
  `session-data` (summary plus message and step plists),
  `render-sessions`, `render-session`. Session id NIL selects the first stored
  session; store id NIL selects the first store.
- Agent traces: `agents-data` (id/provider/model/running/message and step
  counts), `agent-trace-data` (conversation message plists and structured step
  plists), `render-agents`, `render-agent-trace`. Agent id NIL selects the first
  registered agent.
- Message plists carry role/content/tool-call metadata. Model step plists carry
  request model/message count/tool ids and response message/finish/model/usage
  data; tool step plists carry call id/name/arguments/result; error conditions
  are represented as report text plus original condition type name.

### Emacs buffers and transport

- `emacs/lisp-harness.el` evaluates Lisp control forms through `sly-eval`, then
  `slime-eval`, or an injected `lisp-harness-eval-function` (used for tests and
  custom transports); with none available it signals a user error.
- Commands `lisp-harness-kernel`, `lisp-harness-plugins`,
  `lisp-harness-sessions`, `lisp-harness-session`,
  `lisp-harness-agents`, and `lisp-harness-agent-trace` evaluate the matching
  render command and display the string in a read-only `lisp-harness-mode`
  buffer (derived from `special-mode`). Session/agent prompts accept an empty
  string to select the first entry.
- `g` refreshes the buffer by re-evaluating its form, `q` quits the window, and
  buffer refresh functions are buffer-local. Loading the package does not alter
  global Emacs configuration or keybindings.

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
├── plugin-descriptor-error
│   ├── invalid-plugin-descriptor
│   ├── duplicate-plugin-descriptor
│   ├── unknown-plugin-descriptor
│   ├── plugin-load-error
│   └── invalid-plugin-instance
├── llm-error
│   ├── invalid-llm-message
│   ├── invalid-completion-request
│   ├── invalid-completion-response
│   ├── invalid-stream-event
│   ├── invalid-retry-policy
│   ├── provider-registry-missing
│   ├── unknown-provider
│   ├── duplicate-provider
│   └── provider-error
│       ├── provider-timeout-error
│       ├── provider-rate-limit-error
│       ├── provider-transient-error
│       ├── provider-authentication-error
│       ├── provider-invalid-request-error
│       ├── provider-response-error
│       └── provider-unexpected-error
├── tool-error
│   ├── invalid-tool-call
│   ├── invalid-tool-parameter
│   ├── invalid-tool-definition
│   ├── invalid-tool-arguments
│   ├── invalid-tool-handler
│   ├── duplicate-tool
│   ├── unknown-tool
│   ├── duplicate-tool-handler
│   ├── unknown-tool-handler
│   ├── invalid-tool-permission
│   ├── duplicate-tool-permission
│   ├── invalid-tool-approval-hook
│   ├── tool-approval-denied
│   ├── tool-permission-denied
│   └── tool-process-error
├── agent-error
│   ├── invalid-agent-configuration
│   └── agent-already-running
├── session-error
│   ├── invalid-session-id
│   ├── invalid-session
│   ├── invalid-session-data
│   ├── invalid-session-store
│   ├── session-store-missing
│   ├── unknown-session
│   └── session-persistence-error
├── orchestration-error
│   ├── skill-error
│   │   ├── invalid-skill
│   │   ├── duplicate-skill
│   │   ├── unknown-skill
│   │   ├── skill-registry-missing
│   │   ├── invalid-skill-descriptor
│   │   ├── skill-load-error
│   │   └── invalid-skill-selection
│   ├── workflow-error
│   │   ├── invalid-workflow
│   │   ├── invalid-workflow-step
│   │   ├── duplicate-workflow
│   │   ├── duplicate-workflow-step
│   │   ├── invalid-workflow-template
│   │   └── invalid-workflow-execution
│   └── subagent-error
│       ├── invalid-subagent
│       ├── invalid-subagent-execution
│       └── subagent-budget-exceeded
└── control-plane-error
    ├── invalid-control-id
    ├── duplicate-control-entry
    ├── unknown-control-entry
    └── control-plane-missing
```

Conditions carry reader accessors for programmatic inspection. Replayed trace
conditions use `session-replayed-condition`, a direct `error` subclass carrying
the original condition type name and report message.

## Boundaries and non-goals

- Dependency direction is one-way: `kernel ← tools ← llm ← agent`, with
  `session`, `orchestration`, and `control` as separate consumers above the
  agent runtime (control also depends on session). The kernel must not depend
  on tools, LLM, agent, session, orchestration, or control modules.
- Tool definitions contain no executable code; execution lives in
  `<tool-executor>` with explicit permission declarations, approval hooks, and
  boundary helpers. Security is application-layer: handlers that bypass the
  boundary helpers still run in-process, and no OS-level sandbox, privilege
  separation, or resource limits are enforced.
- The agent loop currently uses non-streaming `provider-complete`; streaming
  agent loop integration is deferred.
- Agent/provider/tool operations are single-threaded; no concurrency guarantees.
- Kernel lifecycle operations are single-threaded; no concurrency guarantees.
- Kernels are not restartable after `:stopped`.
- Plugin manifests are local trusted files; loading a plugin system executes
  Lisp code through ASDF.
- Version strings are numeric dotted components; semver pre-release/build
  metadata is not supported.
- No environment/file configuration loader yet; configuration is programmatic
  through plugin initargs and factories.
- No concrete LLM HTTP adapters yet; credentials must be resolved from
  environment/configuration by future adapters and never hardcoded.
- Timeout enforcement is SBCL-specific (`sb-ext:with-timeout`); retries do not
  replay mid-stream failures; backoff has no jitter.
- LLM output and model-suggested tool arguments are untrusted; schema
  validation, permission declarations, approval hooks, and boundary helpers are
  enforced before tool execution, but path-based checks retain a residual
  TOCTOU window and resource limits are not implemented.
- Sessions are whole-snapshot captures with no incremental event append,
  compaction, schema migration beyond a version check, or automatic persistence
  hook in `run-agent`.
- File session stores rely on readable Lisp values for metadata and arguments,
  have no file locking or cross-process concurrency control, and serialize only
  the currently supported model/tool step types; replayed conditions preserve
  type name/report text rather than original condition objects.
- Replay reconstructs conversation and trace state only; it does not re-execute
  model calls or tool handlers.
- Skills are local property-list descriptors with inline or bare-filename
  instruction text; there is no markdown front-matter parser or typed skill
  parameter schema yet.
- Workflows are sequential and single-factory; there is no branching,
  concurrency, or automatic persistence of workflow results into sessions.
- Subagent child contexts copy only parent provider registries; tools,
  diagnostics, permissions, and other services must be configured explicitly on
  the subagent spec. Batch orchestration is sequential, and tool-budget
  exhaustion becomes an agent tool error observation rather than immediately
  aborting the loop.
- Emacs inspection buffers are synchronous plain text rendered from control
  commands; there are no live push updates, structured widgets, completion
  lists, or approval UI. Emacs commands use the optional default control plane
  unless callers invoke control functions explicitly with a plane.
- Elisp ERT checks use an injected evaluation function and byte compilation;
  they do not start a live SLY/SLIME server integration test.
