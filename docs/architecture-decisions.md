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

## ADR-0003: Separate ASDF systems for core, reference plugin, and tests

**Status:** Accepted (M0)

**Context:** Putting the reference plugin or tests inside the core system would
hide accidental coupling and bloat the runtime dependency graph.

**Decision:** Define three systems:

- `ailh` — core kernel only;
- `ailh-plugin-hello` — reference plugin, depends on `ailh-kernel`;
- `ailh-tests` — tests, depends on core, reference plugin, and FiveAM.

**Consequences:**

- The dependency direction is enforced by ASDF: core never depends on plugins
  or tests.
- Test-only dependencies (FiveAM) never leak into the runtime system.
- `asdf:test-system "ailh"` delegates to `ailh-tests`.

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
and `plugin-stop` are generic functions with no-op defaults on `plugin`.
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

**Decision:** Each kernel owns a `context` mapping non-nil symbol keys to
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
Before `initialize-instance :after` completes, `plugin` validates the `:config`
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

**Decision:** The kernel emits `lifecycle-event` objects with type, kernel,
plugin, plugin id, and optional failure condition. Observers are arbitrary
objects implementing the `observe-lifecycle-event` generic function and are
registered per kernel, either at construction or via `kernel-add-observer`.
Observer errors are isolated: they are recorded in `kernel-observer-errors`,
reported through diagnostics, and never interrupt lifecycle operations. A
built-in `recording-observer` supports tests and introspection.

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
  `recording-diagnostics`.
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
`plugin-descriptor`. `discover-plugin-descriptors` scans immediate
subdirectories of a plugins directory. A `plugin-catalog` maps ids to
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

**Status:** Accepted (M1); transactional unload/replace semantics superseded by ADR-0053 (M14)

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
- Replacement was originally not transactional: if the new plugin failed to
  start, the old plugin remained unregistered and the new one remained
  `:failed`. M14 supersedes this with the rollback behavior recorded in
  ADR-0053.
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

## ADR-0016: LLM provider abstraction as a separate system above the kernel

**Status:** Accepted (M2)

**Context:** The kernel must remain capability-free, while the agent runtime
needs a provider-independent chat/completion and streaming interface. Concrete
adapters will vary by API and transport and must not leak into kernel or agent
logic.

**Decision:** Implement the LLM abstraction in a separate ASDF system
`ailh-llm` (package `ailh-llm`) that depends on `ailh`
for context and diagnostics. Model messages, token usage, completion requests,
completion responses, and stream events as validated CLOS value objects.
Expose generic functions `provider-complete` and `provider-stream` on
`llm-provider` and a cursor-based stream protocol (`llm-stream-next`,
`llm-stream-close`) with explicit `text-delta` and `stream-finish` events,
plus `collect-llm-stream` for draining.

**Consequences:**

- The dependency direction is enforced by ASDF: kernel never depends on LLM.
- Providers implement a small generic-function surface and return validated
  value objects.
- Streaming consumers can process chunks incrementally or drain deterministically.
- Multimodal content, tool-call payloads, and richer finish metadata will extend
  the model rather than change the transport layer.

## ADR-0017: Provider registry resolved through the kernel context

**Status:** Accepted (M2)

**Context:** Provider selection must be explicit and testable, without global
registries or provider instances baked into call sites.

**Decision:** Provide `provider-registry` mapping non-nil symbol provider ids
to provider instances and preserving registration order. Install a registry in
a kernel `context` under `+provider-registry-context-key+` with
`install-provider-registry`; resolve providers by id with `resolve-provider`,
which signals `provider-registry-missing` or `unknown-provider`. Managed entry
points `complete-with-context` and `stream-with-context` resolve through this
context path.

**Consequences:**

- Tests and applications can create isolated contexts with distinct providers.
- Provider lookup failures are explicit structured conditions.
- Provider selection can later be driven by plugin configuration without
  changing the LLM protocol.
- Callers using raw `provider-complete`/`provider-stream` still need a provider
  object; the context layer adds resolution, retries, and diagnostics.

## ADR-0018: Deterministic scripted fake provider

**Status:** Accepted (M2)

**Context:** LLM-facing tests must be fast, deterministic, and free of network
access, while still exercising retries, errors, streaming, mid-stream failures,
and timeouts.

**Decision:** Implement `fake-provider` with separate scripted queues for
completion and stream behaviors. Behaviors may be strings, prebuilt response
objects, condition instances, or plists describing content, finish reason,
usage, delays, setup errors, mid-stream errors after an event count, chunk
delays, and explicit events. The last behavior repeats after the queue is
exhausted. Every call is recorded in chronological order and exposed through
`fake-provider-calls` / `fake-provider-clear-calls`.

**Consequences:**

- Tests can assert request flow, retry attempt counts, and streaming behavior
  without real timers or network calls.
- Optional `:delay` / `:chunk-delay` behaviors allow real timeout tests with
  short deadlines.
- The fake provider is test tooling, not a production model implementation.

## ADR-0019: Canonical errors, status mapping, retries, and timeouts

**Status:** Accepted (M2)

**Context:** Provider failures have heterogeneous shapes (timeouts, rate limits,
auth failures, malformed responses, transport errors). Agent logic needs a
uniform, inspectable classification and bounded retry behavior without leaking
provider-specific details.

**Decision:** Define `llm-error` (subclass of kernel `harness-error`) and a
canonical `provider-error` hierarchy with retryable subclasses
(`provider-timeout-error`, `provider-rate-limit-error` with `retry-after`,
`provider-transient-error`) and non-retryable subclasses
(`provider-authentication-error`, `provider-invalid-request-error`,
`provider-response-error`, `provider-unexpected-error`). `map-provider-status`
maps HTTP-style status codes to these conditions; `make-provider-error` builds
conditions by kind; `retryable-error-p` classifies them.

`retry-policy` defines `max-attempts`, `base-delay`, `max-delay`, and
`multiplier`; `retry-policy-delay` computes capped exponential backoff.
`call-with-retry` applies per-attempt timeout (`sb-ext:with-timeout` on SBCL,
mapped to `provider-timeout-error`), retries only retryable errors up to the
attempt limit, honors `retry-after` when larger than computed backoff, accepts an
injectable `sleep-function`, invokes an optional `on-retry` callback, and maps
non-provider errors to `provider-unexpected-error`. `complete-with-context` and
`stream-with-context` integrate retries, timeout, response/stream type
validation, and `:warn` diagnostics on retries.

**Consequences:**

- Agent and UI layers can classify provider failures uniformly and inspect
  cause/status metadata.
- Tests inject sleep functions for deterministic backoff assertions.
- Retries cover completion calls and stream establishment; mid-stream errors are
  surfaced rather than replaying partial output.
- Timeout enforcement is SBCL-specific; other implementations currently call the
  operation without a deadline.
- Backoff is deterministic (no jitter); jitter can be added later as policy
  configuration.

## ADR-0020: Credential policy for LLM providers

**Status:** Accepted (M2)

**Context:** The harness must never ship hardcoded API keys or leak secrets into
logs, prompts, or persisted configuration.

**Decision:** The LLM abstraction carries no credentials. Future concrete
provider adapters must resolve API keys and endpoints from environment variables
or external configuration, must not define credential literals in source, and
must not log or persist secret values. Diagnostics data must exclude secrets.
The fake provider requires no credentials.

**Consequences:**

- No credentials exist in the repository or default runtime.
- Provider adapter tasks must include configuration resolution and redaction in
  their acceptance criteria.
- Tests for real adapters will use fake transports or injected credential
  providers rather than live secrets.

## ADR-0021: Tool definitions separated from tool execution

**Status:** Accepted (M3)

**Context:** Tool descriptions are model-facing metadata, while execution must
later enforce permissions, approvals, and filesystem/process boundaries. Mixing
executable handlers into definitions would make policy insertion brittle and
couple schemas to implementation details.

**Decision:** Introduce a separate `ailh-tools` system (below LLM and
agent) with:

- `tool-call` for model-requested invocations (id, symbol name, arguments
  plist);
- `tool-parameter` and `tool-definition` as pure metadata;
- `validate-tool-arguments` for untrusted argument schema validation
  (required/type/defaults/unknown/duplicate keys);
- `tool-registry` storing definitions only;
- `tool-executor` storing handler functions separately, accessed exclusively
  through the `execute-tool-call` generic function with
  `tool-execution-context`.

Handlers receive `(normalized-arguments execution-context)`. Handler errors
propagate to the caller (the agent loop converts them to observations).

**Consequences:**

- Definitions contain no code and can be rendered/transmitted by providers.
- Execution can be wrapped or specialized in M4 without changing definitions or
  the LLM protocol.
- Definition registry and handler executor must be wired together explicitly by
  the application/agent.
- Argument validation is structural and type-based; permission checks remain a
  separate M4 concern.

## ADR-0022: Agent state and bounded turn loop

**Status:** Accepted (M3); refactored by ADR-0034 and ADR-0035

**Context:** The runtime needs a tool-calling loop over the LLM abstraction with
explicit bounds, deterministic testability, and separation from persistent
session state (M5).

**Decision:** Introduce a separate `ailh-agent` system depending on
kernel, tools, and LLM. An `agent` owns its context, provider id, model,
`conversation`, tool registry/executor, `agent-trace-log`, turn budget
(`max-turns`, default 24), request options (temperature/max-tokens), and
retry/timeout settings. `run-agent` enforces a reentrancy guard, resets it in
`unwind-protect`, and runs up to `max-turns` turns:

1. build a completion request from the conversation and registered tool
   definitions;
2. call `complete-with-context`;
3. append the assistant message;
4. execute each requested tool call, append a `:tool` observation message, and
   continue;
5. finish with `:completed` when no tool calls remain, or `:max-turns` when the
   budget is exhausted.

Provider failures record an errored `model-step` and are re-signaled. Tool
execution failures are converted into `"Tool error: ..."` observations and
errored `tool-step`s so the model can react and the loop continues.

**Consequences:**

- Agent state is in-memory and instance-scoped; no global state; sessions can
  persist the conversation later.
- Runs are deterministic with the fake provider and bounded even when the model
  always requests tools.
- Tool failures degrade gracefully into model-visible observations; model
  failures remain fatal to the run.
- The loop is synchronous and non-streaming; streaming integration is deferred.
- Conversation is mutable and append-only across repeated runs; callers may seed
  or extend it directly.

## ADR-0023: Structured model and tool step trace

**Status:** Accepted (M3); extended by ADR-0034

**Context:** Debugging and later Emacs introspection need a structured record
of what the agent did, not free-form logs.

**Decision:** Model the trace as `agent-trace-log` containing indexed
`agent-step` subclasses: `model-step` (`:model-call`, request/response) and
`tool-step` (`:tool-call`, tool-call, raw arguments, observation result).
Each step carries 1-based `index`, `turn`, `status` (`:ok`/`:error`), and
optional error `condition`. Trace operations return fresh step lists and support
clearing.

**Consequences:**

- Tests and UIs can inspect every model and tool step with status and error
  causes.
- Trace accumulates across repeated runs on the same agent until cleared.
- Full prompt/response payloads are retained in trace steps; future session or
  logging layers must consider redaction/size limits.

## ADR-0024: Tool-call protocol in the LLM message and request model

**Status:** Accepted (M3)

**Context:** Providers must advertise available tools and return assistant tool
calls plus correlate tool observations with calls. The tool layer already owns
tool definitions; duplicating schemas in the LLM system would be redundant.

**Decision:** Keep the tools system below the LLM system
(`kernel ← tools ← llm ← agent`). Extend LLM `message` with assistant
`tool-calls` and tool message `tool-call-id`/`tool-name` metadata; extend
`completion-request` with an optional `tools` list of `tool-definition`
objects. Fake provider completion behaviors gain `:tool-calls` scripting
support and default finish reason `:tool-calls` when calls are present.

**Consequences:**

- One canonical tool schema is shared between agent requests and provider
  serialization.
- LLM depends on tools; tools remain independent of LLM.
- Existing M2 message/request constructors remain backward compatible through
  optional keyword arguments and NIL defaults.
- Provider adapters must serialize `tool-definition` metadata to wire formats
  when implemented.

## ADR-0025: Explicit tool permissions and approval hooks

**Status:** Accepted (M4)

**Context:** M3 separates tool definitions from execution, but an executor that
invokes any registered handler with model-suggested arguments has no policy
boundary. Filesystem roots, executable allowlists, and approval requirements
must be declared explicitly and enforced by the execution layer without changing
model-facing `tool-definition` metadata or the LLM protocol.

**Decision:**

- Add `tool-permission` declarations keyed by tool id. A declaration carries
  canonical absolute filesystem read roots, filesystem write roots, process
  executable paths, process working directories, a `risk-level`
  (`:low`/`:medium`/`:high`), and `requires-approval-p`. `:high` risk always
  requires approval. Invalid declarations signal `invalid-tool-permission`; all
  roots/executables are validated and canonicalized at construction.
- Store permissions on `tool-executor` in a separate registry
  (`tool-executor-register-permission`, `tool-executor-find-permission`,
  `tool-executor-remove-permission`, `tool-executor-permissions`). Duplicate
  declarations signal `duplicate-tool-permission`.
- Model approvals with `approval-request` (tool call, definition, permission,
  normalized arguments, execution context), an extensible `approval-hook` base
  class, and the `request-tool-approval` generic function. Provide
  `function-approval-hook`, `allow-all-approver`, and `deny-all-approver`.
  Hooks return true to approve or `(values nil reason)` to deny.
- Extend `tool-executor` with an approval hook (`tool-executor-approval-hook`,
  `tool-executor-set-approval-hook`) and bind the active declaration into
  `tool-execution-context` for the duration of each handler call using
  `unwind-protect`, restoring the previous value on success or error.
- Enforce order in `execute-tool-call`: resolve handler → validate untrusted
  arguments against the definition → bind permission → if the permission
  requires approval, require an approval hook and consult it → invoke handler.
  Missing hooks and denials signal `tool-approval-denied`; handlers never run
  when validation, permission binding, or approval fails.

**Consequences:**

- Tool definitions remain pure metadata and the LLM protocol is unchanged.
- High-risk tools fail closed when no approval hook is configured.
- Approval hooks are synchronous functions/classes; a UI or policy store can be
  injected later without changing executor callers.
- Handlers without permission declarations keep the M3 behavior for backward
  compatibility; security-sensitive handlers must have declarations and use the
  boundary helpers.
- `make-tool-executor` remains backward compatible: `:permissions` and
  `:approval-hook` are optional.

## ADR-0026: Application-layer filesystem and process boundaries

**Status:** Accepted (M4)

**Context:** Model-suggested tool arguments are untrusted. Even with schema
validation and permissions, path traversal, symlink escapes, shell
metacharacters, inherited secrets, and non-allowlisted programs must be denied
before I/O or process launch. The runtime is still a single in-process SBCL
image, so boundaries must be explicit helpers rather than implicit global
policy.

**Decision:**

- Provide boundary helpers in `ailh-tools` that read the active
  permission from `tool-execution-context` and signal
  `tool-permission-denied` with operation, target, reason, and tool id.
- Filesystem authorization (`authorize-tool-path`):
  - reject relative paths and NUL characters;
  - canonicalize existing paths with `truename` (so symlinks resolve and
    traversal via `..` is checked at the real target);
  - for new write targets, require a file name and resolve the parent directory
    via `truename`, then merge the target into that canonical parent;
  - require the canonical target to be under at least one canonical read/write
    root by directory-component prefix; missing or relative roots are denied.
- `read-tool-file` and `write-tool-file` authorize first, require a regular file
  target, use UTF-8, and never follow an escaping symlink; writes default to
  `:if-exists :error`.
- Process execution (`run-tool-process`):
  - require an active permission and an absolute program path whose canonical
    `truename` exactly matches an allowed `process-executables` entry;
  - require an explicit absolute working directory existing under a permitted
    `process-working-directories` root, canonicalized with `truename`;
  - require arguments as a list of strings without NUL, invoking UIOP with a
    command list and `:force-shell nil`;
  - never inherit the parent environment: default to `((:lang . "C"))`, and
    validate any caller-supplied environment as `(keyword . string)` pairs
    without NUL;
  - return `tool-process-result` with exit code, stdout, and stderr, and wrap
    launch failures in `tool-process-error`.

**Consequences:**

- Path and process checks fail closed and produce typed, inspectable
  conditions; denied operations become tool error observations in the agent
  loop.
- Boundaries are only effective when handlers use the boundary helpers; a
  custom handler can still access the host process directly.
- Path checks are inherently subject to a residual TOCTOU window between
  canonicalization and I/O; stronger isolation requires OS-level sandboxing
  outside this milestone.
- Process environment strips parent variables by default, which may require
  explicit environment entries for tools that need locale or tool-specific
  variables.
- No resource limits (CPU/memory/output size) are enforced yet.

## ADR-0027: Session snapshots and pluggable session stores

**Status:** Accepted (M5)

**Context:** Agent state is currently in-memory conversation and trace state.
Future workflows, subagents, and the Emacs interface need durable inspection and
replay without coupling the agent loop to a storage backend. Session state must
remain separate from agent state, and persistence must not introduce global
mutable state.

**Decision:**

- Introduce a separate `ailh-session` system above the agent runtime
  (`kernel ← tools ← llm ← agent ← session`), depending on agent, LLM, tools,
  and kernel.
- Model `session` as an immutable snapshot with a validated safe string id
  (ASCII letters/digits/`-`/`_`/`.`, length at most 128, excluding `.`/`..`), a
  metadata plist, chronological `message` objects, and chronological
  `model-step`/`tool-step` objects. Readers return fresh top-level lists;
  `session-from-agent` captures conversation and trace without mutating the
  agent.
- Define `session-store` and generic operations `session-store-save` (upsert),
  `session-store-load`, `session-store-delete`, `session-store-ids`, and
  `session-store-contains-p`. Resolve stores through the kernel context under
  `+session-store-context-key+` (`install-session-store`,
  `context-session-store`).
- Provide `memory-session-store` with insertion-order ids and
  `file-session-store` rooted at a validated absolute directory, one `<id>.sexp`
  file per session, safe id-based filenames, atomic temp-file replacement using
  UIOP's rename overwrite helper, sorted listing, `unknown-session` on missing
  loads, and wrapped I/O failures (`session-persistence-error`).
- Provide agent integration helpers (`persist-agent-session`,
  `persist-agent-session-with-context`, `save-session-with-context`,
  `load-session-with-context`) rather than hooking persistence into `run-agent`
  automatically.

**Consequences:**

- Agent runtime remains storage-agnostic; callers decide when to snapshot.
- Stores can be replaced by implementing subclasses/generics without changing
  session or agent code.
- Sessions are whole snapshots; incremental event append, compaction, and
  automatic persistence are deferred.
- File stores have no cross-process locking; atomic replacement protects
  individual writes from partial files but not concurrent writers.
- Session ids are deliberately restricted to ASCII filename-safe characters;
  arbitrary external ids must be mapped by callers.

## ADR-0028: Safe S-expression persistence and condition replay

**Status:** Accepted (M5)

**Context:** Session files must be human-readable and dependency-free while
remaining safe against untrusted file content. Trace steps may contain error
conditions from arbitrary condition classes, which cannot generally be
reconstructed portably on load. Replay must return isolated conversation and
trace state that callers can mutate without corrupting stored sessions.

**Decision:**

- Encode sessions as a versioned S-expression
  `(:ailisp-harness-session :version 1 :id ... :metadata ... :messages ... :steps ...)`
  using explicit tagged forms for messages, tool calls, token usage, completion
  requests/responses, tool parameters/definitions, model/tool steps, and
  serialized condition metadata.
- Read files with `*read-eval*` bound to NIL, a copied standard readtable, and a
  fixed package; reject empty files and trailing forms; validate version, top
  level shape, ids, and all nested constructors; reject files whose stored id
  does not match the requested session id. Any malformed/decode failure becomes
  `invalid-session-data` rather than a raw reader/constructor error.
- Serialize an error condition's class name and report text and reconstruct it
  as `session-replayed-condition`, an `error` subclass that satisfies
  `agent-step` validation while preserving original type name and message.
- `restore-session-conversation` creates a fresh `conversation`;
  `restore-session-trace` clones steps into a fresh `agent-trace-log` with
  chronological indexes; `replay-session` returns a `session-replay` holding
  id, metadata, conversation, and trace. Each replay produces fresh state so
  mutating one replay does not affect the session or other replays.
- Provide deterministic inspection with `session-summary` (counts and metadata
  plist) and `describe-session` (writes summary to a stream and returns the
  session).

**Consequences:**

- Stored sessions are human-inspectable and require no external serialization
  library, while reader-eval attacks and malformed files fail closed.
- Metadata and tool argument values must be readable Lisp values for file
  persistence; unserializable objects fail with a persistence error rather than
  being silently dropped.
- Replayed error conditions are wrappers, not original condition instances;
  consumers must inspect `session-replayed-condition-type-name` and
  `session-replayed-condition-message`.
- Format version checks allow future schema evolution but there is no automatic
  migration yet; older/newer unsupported versions are rejected.

## ADR-0029: Deterministic skill descriptors, selection, and prompt rendering

**Status:** Accepted (M6)

**Context:** Agents and workflows need reusable instructions selected
deterministically from local files without adding external parsing
dependencies or allowing untrusted descriptor content to execute code.

**Decision:**

- Add `ailh-orchestration` above the agent runtime and model `skill`
  with non-nil symbol id, non-empty name/instructions, description, keyword
  symbols, and metadata plist. Provide an insertion-ordered `skill-registry`
  with duplicate/unknown conditions and context installation helpers.
- Load skills from property-list `skill.sexp` descriptors read with
  `*read-eval*` NIL, a copied readtable, trailing-data rejection, strict key
  validation, and safe bare-filename `:instructions-file` resolution next to
  the descriptor. Malformed descriptors signal `invalid-skill-descriptor`; I/O
  and path errors signal `skill-load-error`.
- Select skills deterministically from a prompt by scoring keyword substring
  matches (weight 2), id substring matches, and name substring matches; ties
  preserve registration order. `select-skills` supports a positive `:limit`,
  and `render-skill-prompt` defines the standard prompt prefix format.
- Discover immediate-subdirectory `skill.sexp` files sorted by namestring and
  register loaded skills sorted by id.

**Consequences:**

- Skill loading is human-editable, local, and free of external dependencies or
  reader-eval risks, while malformed descriptors fail closed.
- Selection is predictable and testable; simple substring scoring can produce
  false positives, and there is no semantic/embedding selection or typed skill
  parameter schema yet.
- Instruction files are intentionally restricted to bare filenames to avoid
  path traversal; descriptors cannot reference subdirectories or absolute paths.

## ADR-0030: Sequential workflow definitions over injected agent factories

**Status:** Accepted (M6)

**Context:** Multi-step agent flows need declarative definitions and
deterministic prompt composition without coupling workflow execution to
concrete providers, tool setups, or global agent state.

**Decision:**

- Model `workflow-step` (`id`, `description`, `prompt`, optional `skill-id`,
  optional `max-turns`, metadata) and `workflow` (id, description, unique
  non-empty steps, optional `max-turns`, metadata), plus an insertion-ordered
  `workflow-registry` with duplicate-workflow detection.
- Implement `render-workflow-prompt` for `{{input}}`, `{{previous}}`, and
  `{{step:ID}}` placeholders using explicit trimming and fail-closed errors for
  unknown/empty/unclosed placeholders.
- Execute workflows sequentially in `run-workflow` with an injected
  `agent-factory` called as `(factory step rendered-prompt)`. The runner
  resolves optional step skills (explicit registry or `skill-registry-missing`),
  prefixes instructions via `render-skill-prompt`, appends a `:user` message
  with the rendered prompt, and runs the agent with effective
  `max-turns = (or step workflow default)`.
- Record each step as `workflow-step-result` and stop on the first error,
  returning `workflow-run-result` with stop reason `:error`, prior output,
  step results, and condition; successful runs return `:completed` with final
  output.

**Consequences:**

- Workflow definitions are pure declarative data and remain independent of
  provider/tool construction, which callers supply via the factory.
- Prompt composition and failure behavior are deterministic and inspectable.
- Execution is sequential only; branching, retries, parallel steps, and
  automatic session persistence of workflow results are deferred.
- Callers own agent-factory correctness; invalid factory results become
  structured step errors rather than agent-level exceptions.

## ADR-0031: Isolated subagent contexts with enforced turn and tool budgets

**Status:** Accepted (M6)

**Context:** Subagents must not mutate parent context state or run unbounded,
but they still need access to the parent's LLM providers. Budget enforcement
should be visible in structured results and agent traces.

**Decision:**

- Model `subagent` with provider/model/system-prompt configuration, tool
  registry/executor, `max-turns` (default 4), `max-tool-calls` (default 8, NIL
  unlimited), and agent request/retry options.
- Provide `make-isolated-subagent-context` which creates a fresh `context`
  and installs a new provider registry populated with the parent's providers
  when present; no other parent entries are copied. `run-subagent` accepts an
  optional `:context-factory (parent subagent)` override.
- Wrap the subagent executor in an internal `budgeted-tool-executor` subclass
  whose `execute-tool-call` method counts allowed calls and signals
  `subagent-budget-exceeded` (kind, limit, used, tool-id) once the limit is
  reached, delegating to the inner executor otherwise. Agent `max-turns` remains
  the turn budget.
- Return `subagent-run-result` with status (`:ok`/`:error`), condition,
  agent-run-result, output, stop-reason, turns, tool-call-count,
  budget-exceeded-p, the created agent, and child context. Execution errors are
  captured in the result; invalid call arguments/factories fail validation.
- Provide `run-subagent-tasks` to execute a list of task strings sequentially,
  creating fresh isolated contexts and fresh budgets per task.

**Consequences:**

- Parent context mutations are isolated from subagent runs, while provider
  registries are cloned per run; provider instances themselves are shared.
- Budgets are explicit and observable, including an errored tool step in the
  agent trace when tool budget is exceeded.
- Tool-budget exhaustion does not abort the agent loop immediately; the agent
  observes a tool error and continues until completion or turn budget.
- Orchestration is sequential and single-threaded; parallel subagents and
  cross-context service copying policies are deferred.

## ADR-0032: Explicit control plane with SLY/SLIME-friendly inspection commands

**Status:** Accepted (M7)

**Context:** Emacs commands need a stable way to inspect kernels, plugins,
sessions, and agent traces from a connected Lisp image without coupling core
modules to the Emacs interface or relying on global mutable state. SLY/SLIME
eval transports reliably carry simple strings/lists, while arbitrary CLOS
objects are awkward to marshal and unsafe to assume.

**Decision:**

- Add `ailh-control` above kernel, tools, LLM, agent, and session,
  providing an explicit `control-plane` with insertion-ordered registries for
  kernels, agents, and session stores. Registration validates ids (non-nil
  symbol or non-empty string) and object types; duplicates/unknown entries
  signal typed control conditions.
- Support explicit `plane` arguments on all inspection/registry operations and
  an optional `*control-plane*` default used only when callers omit a plane;
  `install-control-plane`/`default-control-plane` manage it and missing default
  signals `control-plane-missing`. Core modules never read the default.
- Expose paired deterministic data functions (plists of simple values) and
  readable render functions (single strings) for kernel state/plugins, session
  lists/details, agent lists, and agent conversation/trace details. Data
  functions convert model/tool steps, messages, requests/responses, usage, and
  error conditions (report text plus original condition type name) into plain
  plists; render functions format the same information for Emacs buffers.
- Session selection defaults to the first session and first store when ids are
  NIL; agent/kernel selection defaults to the first registered entry. Lookup
  supports case-insensitive symbol-name/string fallback for interactive input
  while registration uses exact equality.

**Consequences:**

- Control commands are callable directly from a SLY/SLIME REPL or any external
  evaluator and return marshal-friendly values.
- Multiple kernels/agents/stores can coexist; callers can inject explicit planes
  in tests or scripts, while Emacs has a single named default entry point.
- The optional default plane is a control-layer convenience, not core global
  runtime state; callers needing strict isolation should pass planes explicitly.
- Inspection is read-only; control has no agent execution or mutating runtime
  operations beyond registry management.

## ADR-0033: Project-local Emacs read-only buffers with injectable transport

**Status:** Accepted (M7)

**Context:** Emacs integration must work with either SLY or SLIME and be
testable without a live Lisp server, while leaving user global Emacs
configuration untouched.

**Decision:**

- Provide `emacs/ailisp-harness.el` as a standalone project-local package loaded
  explicitly by users. It defines `ailisp-harness-mode` derived from
  `special-mode` with read-only buffers, `g` refresh, and `q` quit bindings.
- Abstract evaluation through `ailisp-harness--eval`, which uses
  `ailisp-harness-eval-function` when set, else `sly-eval` when available, else
  `slime-eval`, else signals `user-error`. Commands build quoted Lisp forms
  calling `ailh-control:render-*` and display formatted results in
  fixed named buffers; empty interactive prompts pass NIL to select first
  entries.
- Store each buffer's refresh closure in a buffer-local variable and set
  `revert-buffer-function`; refresh re-evaluates the same form, and buffer
  content is coerced with `format "%s"` for tolerance of non-string results.
- Provide ERT tests using an injected evaluation function to assert exact forms,
  read-only behavior, refresh, and coercion. `scripts/check-emacs.sh` copies
  sources into a temporary directory, byte-compiles with
  `byte-compile-error-on-warn` enabled, and runs ERT; `scripts/check.sh` invokes
  it when Emacs is present.

**Consequences:**

- No global Emacs configuration or keybindings are modified; users explicitly
  add load-path, require the package, and bind keys if desired.
- The Elisp layer is deterministic and testable without SLY/SLIME; it relies on
  SLY/SLIME being available in real use or an application-provided evaluator.
- Buffers are synchronous read-only text snapshots with manual refresh; live
  updates, structured widgets, and interactive UI flows remain future work.
- Render command names and data shapes form the contract between Lisp control
  and Emacs; changing them requires updating both sides and tests.

## ADR-0034: Append-only session event log is the runtime source of truth

**Status:** Accepted (M8)

**Context:** M3 kept mutable conversation messages and trace steps as separate
in-memory structures, while M5 captured snapshots. Retries, cancelled attempts,
permissions, and tool side-effect intent could not be replayed or distinguished
from model-visible messages, making crash recovery and faithful inspection
ambiguous.

**Decision:**

- Add serializable `session-event` classes covering turn/step boundaries,
  message events (including `:developer` role support), per-step tool-schema
  snapshots, assistant attempt/stream events, tool calls, permissions,
  approvals, side-effect intents, results, retries, interruptions, and closers.
- Add an append-only `session-log` that assigns contiguous sequences,
  validates events, and freezes against further mutation. Model history and
  trace state are projections: only message events and tool result observations
  enter model messages; attempts/retries/interruptions/closers never do.
- Make `conversation` and `agent-trace-log` compatibility views over a log when
  attached to an agent; standalone instances retain local storage. Manual trace
  additions translate to events, and event-backed traces are not cleared.
- Keep events and complete logs safely serializable as S-expressions in
  `ailh-session` (conditions become `session-replayed-condition`).
- Provide `session-log-recover` to close unmatched tools/steps/turns with
  `:unknown` outcomes and closer events instead of re-executing side effects.

**Consequences:**

- Replaying a log reproduces model history, conversation views, and trace
  projections; tests can assert exact event facts alongside compatibility views.
- Failed/cancelled attempts and retries are inspectable but cannot leak into
  model prompts.
- Session snapshots remain M5 compatibility artifacts; durable on-disk event
  sessions, checkpoints, and projections are handled in M9.
- Event payloads currently include full requests/responses and normalized tool
  arguments; redaction/size/spill policy is deferred to later context/tool work.

## ADR-0035: Explicit turn/step state machine with hooks, controls, and agent-owned retries

**Status:** Accepted (M8)

**Context:** The M3 loop was an implicit nested loop that delegated retries to
the LLM client helper. M8 needs observable step boundaries, steer/inject/
followup/cancel controls, stable tool schemas per step, and retries recorded as
durable attempt events.

**Decision:**

- Introduce `agent-run-state` phases (`:idle`, `:turn-start`, `:model-step`,
  `:tool-step`, `:turn-end`, terminal states) and drive `run-agent` explicitly
  through them.
- Add `agent-hook-set` callbacks for `pre-step`, `prepare-request`,
  `request-error`, `assistant-stream`, and `turn-stopping`; all receive an info
  plist, and `prepare-request` may return a replacement request.
- Add `cancellation-token` cooperative cancellation plus `agent-inbox-queue`
  queues: `agent-inject-message` logs immediately, steer drains before the next
  model step, followup drains after a no-tool turn when budget remains.
- Snapshot tool definitions after request preparation and reuse the same
  request/schema snapshot for every retry attempt inside the step. Agent runs
  call single-attempt `complete-once-with-context` /
  `stream-once-with-context`; retry policy, backoff, diagnostics, attempt events,
  and cancellation checks live at the agent step boundary.
- Add executor observer callbacks on `tool-execution-context` so the agent logs
  permission, approval request/decision, and frozen-argument side-effect intent
  before handler execution; tool results record status/outcome/condition.
- Keep `complete-with-context` and `stream-with-context` as standalone LLM retry
  conveniences for callers outside the agent runtime.

**Consequences:**

- Retry attempts, tool intent, approvals, and cancellations are durable,
  replayable event facts while existing conversation/trace APIs remain usable.
- Request-preparation hooks can alter requests once per step but cannot change
  the tool schema between retry attempts.
- Hooks and cancellation tokens are single-threaded cooperative controls; no
  preemptive cancellation or thread-safety guarantees are introduced.
- Streaming support at this stage records existing `text-delta`/`stream-finish`
  events and projects completion responses into equivalent stream summaries;
  rich streaming protocol v2 is deferred to M12.


## ADR-0036: Explicit session handles and backends with single-writer ownership

**Status:** Accepted (M9)

**Context:** M5 exposed whole-snapshot save/load stores, while M8 made the
append-only session log the runtime source of truth. Durable operation needs
bounded appends, checkpointing, crash recovery, and isolation between read
views and writers without coupling the agent loop to a specific store.

**Decision:**

- Introduce `session-backend` as the persistence capability seam with
  low-level load/append/sync/materialize operations plus session listing,
  existence/delete/query/import operations. Backends track active write owners
  and reject a second writer with `session-write-locked`.
- Introduce `session-handle` as the per-session durable interface with
  `:read` and `:write` modes, shared `session-log`, generation metadata,
  bounded pending write batching, auto-flush, and explicit
  `session-handle-flush`/`session-handle-checkpoint`/
  `session-handle-materialize`/`session-handle-close` operations.
- Add an agent `checkpoint-function` seam invoked before model attempts and
  before top-level tool side effects; `make-session-checkpoint-function` adapts
  a handle to flush at those boundaries.
- Recovery runs under write ownership using `session-log-recover` and appends
  synthetic closers for unmatched tool results/steps/turns rather than
  re-executing side effects.

**Consequences:**

- Callers can choose memory or file durability, inspect bounded event ranges,
  materialize immutable generations, and fork balanced sessions through one
  protocol. Existing M5 snapshot stores remain separate compatibility APIs.
- Writer ownership is in-process only; cross-process locking is not provided.
- Checkpoints are cooperative callbacks from the single-threaded agent loop,
  not preemptive durability guarantees.

## ADR-0037: Generation plus journal file format with canonical checksums

**Status:** Accepted (M9)

**Context:** A single snapshot file cannot support durable append or torn-tail
recovery, while rewriting the full session on every checkpoint is unsafe and
inefficient. Stored data must also remain inspectable and tamper-evident enough
for deterministic replay.

**Decision:**

- Store each file-backed session under `<directory>/<session-id>/` as immutable
  `genN.sexp` generations plus an append-only `journal.sexp` of checksummed
  records tied to a base generation.
- Use storage format version 2 for `session-generation` values
  (`:ailisp-harness-session :version 2 ...`) with deterministic canonical
  S-expression printing and FNV-1a 64 checksums; allow checksum omission only
  where explicitly requested.
- Write new generations via a temporary file plus atomic rename and fsync on
  SBCL; flush journal appends with fsync. On read, validate records and ignore
  an invalid torn tail; on write open, truncate the torn tail and rewrite valid
  journal records before appending.
- Detect legacy M5 `<id>.sexp` snapshot files and migrate them into
  `<id>/gen1.sexp` plus a journal on first write. `migrate-session-data`
  supports adjacent v1 snapshot to v2 event-generation migration; arbitrary
  jumps are rejected.

**Consequences:**

- Prior generations remain byte-for-byte immutable and can be inspected or
  recovered; journal truncation prevents a crash from poisoning future opens.
- Storage remains readable Lisp S-expressions, trading compactness and
  cryptographic integrity for auditability and zero dependencies. Compression,
  SQLite/FTS, and stronger hashes are deferred.
- SBCL-specific fsync hooks are used; other implementations would need a
  backend-specific sync strategy.

## ADR-0038: Deterministic replay fixtures and recorded LLM providers

**Status:** Accepted (M9)

**Context:** Tests and offline debugging need deterministic replay of complete
and streaming agent runs without live provider credentials, while keeping
untrusted model interactions as serializable data.

**Decision:**

- Add `session-fixture` values capturing a session id/metadata/log and an
  optional provider fixture, with deterministic encode/write/save/load/refresh
  and replay helpers.
- Add `recording-provider` and `replay-provider` (and stream wrappers) in
  `ailh-llm`. Recording serializes requests, complete responses,
  errors, and stream events as datums; replay matches request datums exactly
  and reconstructs responses, errors, or stream events through the standard
  provider protocol.
- Signal canonical mismatch/exhaustion/invalid-fixture conditions when replay
  diverges from the recorded script.

**Consequences:**

- Agent and workflow tests can replay deterministic sessions and streams
  without network access or credentials, and fixtures can be refreshed
  explicitly.
- Replay matches request datums exactly; changes to request serialization or
  provider options intentionally invalidate older scripts and require refresh.
- Provider fixture data is data, not executable code; decoding still follows
  the safe S-expression discipline.


## ADR-0039: Ordered prompt sections, instruction chains, and anchor-calibrated token budgets

**Status:** Accepted (M10)

**Context:** Agent conversations previously accepted one static system prompt
string and had no way to compose ordered prompt contributions, load workspace
instructions safely, measure context pressure, or refresh instructions after
edits without mutating prior history.

**Decision:**

- Add `prompt-section` and `prompt-section-registry` with stable symbol
  names, static or context-resolved content, cacheability metadata, ordered
  rendering, replacement/retirement notices, and immutable `prompt-snapshot`
  values whose deterministic digest covers resolved text and notices.
- Add bounded workspace instruction chain loading from root to target directory
  (default `AGENTS.md`, `AGENTS.txt`, `AGENTS.lisp`), with canonical path/symlink
  containment, per-file and total budgets, refreshable loaders, and durable
  `instruction-event` records that supersede prior instruction events and
  retire removed sources.
- Add `context-budget`, `context-budget-registry`, and `token-meter`
  using conservative message/tool/character heuristics plus provider usage
  anchors. Calibration ratios are clamped to >= 1.0 and anchors bounded, and
  pressure is classified as `:normal`, `:elevated`, or `:critical`.

**Consequences:**

- Prompt assembly and instruction loading stay explicit components above the
  kernel; callers compose snapshots/instruction messages into agents without
  global mutable prompt state.
- Instruction refreshes retain all historical events while projections only see
  the latest active sourced messages for each file.
- Token estimates are conservative approximations rather than exact model
  tokenizers; provider anchors improve calibration as runs proceed.

## ADR-0040: Log-only compaction events with deterministic projection and overflow recovery

**Status:** Accepted (M10)

**Context:** Context windows require reducing model-visible history, but M8
established the append-only session log as the source of truth. Removing or
rewriting events would destroy replay and audit facts, and provider context
overflow must be recoverable without losing the reason for compaction.

**Decision:**

- Add `compaction-event` records carrying strategy (`:region`, `:prune`,
  `:overflow`, `:manual`), reason, optional summary range, summary message,
  pruned tool-result sequences, artifact references, and metadata. Append
  validation enforces valid sequence references, tool-result prune targets, and
  non-overlapping ranges.
- Extend `session-log-model-messages` projection to apply compaction ranges
  (emit summary at range start and hide covered events), skip superseded
  instruction events, and substitute bounded placeholder tool messages for
  pruned tool results while preserving tool call correlation and artifact
  locators. Original events and trace projections remain untouched.
- Add `compaction-policy`, deterministic extractive summarizer, generic
  `summarize-compaction-region` seam, `compact-region`, `prune-tool-results`,
  `compact-now`, and `compact-if-needed`.
- Add `provider-context-overflow-error` and `:context-overflow` provider error
  mapping/status-413 mapping; classify overflow conditions and let the agent
  context controller force overflow compaction and return a replacement request
  within `max-context-recoveries`, logging a zero-delay retry event.

**Consequences:**

- Compaction is reversible in the sense that all original facts remain in the
  log and can be inspected or replayed; derived model history is deterministic
  and serializable.
- Summaries default to deterministic extractive text so tests and offline
  replay are stable; custom summarizers can be injected without changing event
  semantics.
- Region selection keeps recent turns/events and avoids overlapping ranges;
  a single pressure response may leave context elevated if no further
  compactions are possible.

## ADR-0041: Immutable content-addressed artifacts with explicit spill references

**Status:** Accepted (M10)

**Context:** Oversized tool output and session references can overwhelm model
context but must remain retrievable, replayable, and durable without embedding
large payloads in every model message or event.

**Decision:**

- Add immutable `artifact` metadata with deterministic content-addressed
  `artifact://<id>` locators, kind, media type, size, digest, and metadata.
- Define a `content-store` protocol with memory and atomic file-backed
  implementations; content payloads live in the store while durable
  `artifact-event` records hold locator/digest/size/kind and optional source
  event sequence.
- Add `spill-policy` and `spill-content`/`spill-tool-output`: content above
  the inline budget is stored as an artifact and replaced with bounded retrieval
  guidance plus a preview; inline content is returned unchanged.
- Agent context-controller tool-output projection may return a replacement
  observation and artifact payload; the agent appends the tool-result event and
  a following `artifact-event` linked by source sequence, preserving both
  through serialization, replay, and durable file sessions.

**Consequences:**

- Model context stays bounded while oversized observations remain retrievable
  by opaque locator from the attached content store.
- Artifact references survive event-log replay and file persistence; pruned
  tool-result placeholders can include the artifact locator.
- Content stores currently provide no garbage collection, compression, or
  encryption, and artifact payload bytes are not automatically bundled into
  session fixtures.

## ADR-0042: One centralized tool pipeline with immutable audit arguments

**Status:** Accepted (M11)

**Context:** M3/M4 spread argument validation, permissions, approval, and
handler invocation across the executor, while M8 observer callbacks recorded
audit events during execution. Hooks or approval callbacks could still hand
different argument objects to different stages, pre-execute logic had no
monotonic denial point, and there was no durable way to prove which exact
arguments were executed. Retries and timeouts also had no unified semantics.

**Decision:**

- Make `execute-tool-call` delegate to a single `execute-tool-pipeline` whose
  order is: handler resolution and schema validation → pre-execute waterfall
  hooks (argument replacement or denial) → permission audit → monotonic
  deny-only guards → fail-closed sandbox resolution → one-shot approval
  (`:ask`/`:never`) → frozen side-effect intent → timeout/retry/cancellation
  wrappers → output validation/content projection.
- Deep-copy and freeze arguments before every audit event and handler call
  (`freeze-tool-arguments`, `tool-arguments-digest`). Hook replacement arguments
  are revalidated; approval mutates only its own copy; handler mutations cannot
  change recorded permission/guard/sandbox/approval/intent facts.
- Emit observer events in deterministic order and require guards to be
  monotonic deny-only: any denial or guard error stops later guards, approval,
  and the handler, and cannot be re-allowed.
- Run approval once per call before handler retries; `:never` fails closed
  without invoking hooks. Handler errors after a side-effecting definition,
  medium/high-risk permission, or process host mode signal
  `tool-outcome-unknown`; known security denials are re-signaled directly.
- Extend `tool-definition` with output schema/validator/projector, timeout,
  host mode, concurrency safety, and side-effect metadata, and record
  deterministic executor metrics.

**Consequences:**

- Every tool call has a single auditable path and immutable argument facts that
  survive event log replay and serialization.
- Security denial conditions remain structured and cannot be downgraded to an
  ambiguous outcome by the wrapper layer.
- Handlers must accept that they receive fresh argument copies and that
  side-effect ambiguity is explicit rather than silently reported as a normal
  error.
- Output validators/projectors and scheduler metadata are runtime callbacks or
  metadata; persisted tool-schema snapshots preserve descriptive metadata but
  not callback function objects.

## ADR-0043: Fail-closed sandbox protocol with best-effort OS backends and process cancellation

**Status:** Accepted (M11)

**Context:** Permission roots and process allowlists constrained where
boundary helpers may act, but there was no per-call policy for limiting
filesystem writes or network access of child processes, no way to clean up
child process trees on cancellation, and no explicit distinction between an
enforced sandbox and one that is unavailable on the host. Silently running
without enforcement would violate fail-closed expectations.

**Decision:**

- Introduce `sandbox-policy` with `:read-only`, `:workspace-write`, and
  `:danger-full-access` modes, canonical workspace and read-only additional
  roots, and `allow-network-p`. `sandbox-authorize-path` enforces read/write
  rules in boundary helpers.
- Define `sandbox-backend` generics for name, availability, enforcement plist
  (`:level` `:full`/`:partial`/`:none`, `:mechanism`, `:available-p`), and
  command wrapping. Provide `unavailable-sandbox-backend`, macOS Seatbelt,
  Linux bwrap/Landlock, and Windows restricted-token backends; platform
  selection still reports availability explicitly.
- Fail closed: an active policy without an available backend signals
  `sandbox-unavailable` before approval or handler execution and records a
  denied sandbox audit event. Process execution requires readable working
  directories under policy and wraps commands through the backend.
- Move `tool-execution-context` to its own file with sandbox, cancellation,
  timeout fields and a `tool-cancellation-requested-p` generic so agent tokens
  can drive cooperative tool cancellation without tools depending on agent.
- Enforce handler timeouts (`sb-ext:with-timeout`), cancellable process polling,
  effective timeout = minimum of executor/definition/context values, and
  best-effort process-tree termination (`/bin/ps` discovery plus `sb-posix:kill`
  TERM then KILL) with temporary-file cleanup on SBCL.

**Consequences:**

- Hosts without an enforced backend never silently execute under a sandbox
  policy; callers can inspect `:level`/`:mechanism` enforcement reporting.
- macOS Seatbelt and Linux bwrap are best-effort wrappers and Landlock requires
  an external helper; Windows is currently an unavailable stub. Backends wrap
  child processes only, not in-process Lisp handlers.
- Process-tree cleanup depends on `/bin/ps` and SBCL process APIs; non-SBCL
  fallbacks retain UIOP execution without process timeout/cancellation.
- Sandbox policy enforces path containment at boundary calls but cannot prevent
  an in-process handler from using arbitrary Lisp I/O directly.

## ADR-0044: Deterministic parallel-safe tool scheduling with buffered audit logging

**Status:** Accepted (M11)

**Context:** Tool calls within a model turn were always sequential even when
handlers are side-effect free and independent, and concurrency must not make
durable event logs nondeterministic or introduce data races inside the session
log. Existing behavior and tests expect sequential ordering by default.

**Decision:**

- Classify tool definitions with `:concurrency-safety` (`:exclusive` default,
  `:parallel-safe` opt-in). Add agent setting `parallel-tool-execution-p`
  (default true) and only batch consecutive `:parallel-safe` calls within one
  model turn when SBCL threads are available.
- Run each parallel-safe call in its own worker with a worker-local observer
  buffer. Join workers, then replay buffered audit events through the agent's
  event observer and finalize tool results/trace steps in original call order.
- Keep `:exclusive` calls and unknown-tool definitions sequential, and keep all
  pre-step hooks, step-start/tool-call events, and state transitions ordered on
  the main thread. Translate tool cancellation into the existing
  `agent-cancelled` flow after durable cancelled results are recorded.
- Verify overlap with a handler barrier and verify deterministic message,
  trace, and event ordering in tests; leave the session log single-threaded and
  document that handlers must not append to it concurrently.

**Consequences:**

- Independent safe tools can overlap while event logs, messages, and trace
  projections remain deterministic and replayable.
- Parallel handlers are responsible for their own thread synchronization and
  must be explicitly marked parallel-safe; mutations to shared executor/session
  state are not magically isolated.
- Audit events for a parallel batch appear after all workers join rather than
  in real-time interleaving order; deterministic call order is preferred over
  wall-clock interleaving.

## ADR-0045: Closed v2 stream chunk protocol with content blocks and accumulator

**Status:** Accepted (M12)

**Context:** The M2 stream model exposed only text deltas and a finish event.
Reasoning content, tool-call argument deltas, non-text content, usage chunks,
structured terminal errors, and timing metadata could not be represented or
replayed deterministically. Malformed stream sequences were not rejected, and
legacy providers still had to remain compatible.

**Decision:**

- Add provider-neutral content blocks (`text-block`, `reasoning-block`,
  `image-block`, `file-block`, `tool-call-block`) and carry ordered blocks
  on assistant messages while keeping the legacy string `content` field
  (derived from text blocks when omitted).
- Define closed v2 stream chunks: numbered `block-start`/`block-end` pairs,
  block-scoped text/reasoning/tool-call deltas, `usage-event`, and
  `stream-finish` with a closed finish-reason set (including legacy `:length`
  and optional terminal error valid only with `:error`). Events carry optional
  index/elapsed timing metadata.
- Implement `stream-block-assembler` and `assistant-stream-accumulator` to
  validate sequencing fail-closed, merge tool-call argument fragments, collect
  usage/timing/raw events, and build deterministic content blocks, messages, or
  responses. Error finishes signal their condition or a structured response
  error; aborted finishes signal `llm-stream-cancelled`.
- Preserve legacy text/finish streams with an implicit block 0 and provide
  `provider-stream-v2` whose default method wraps legacy streams in
  `legacy-stream-v2-adapter` while passing native v2 chunks through. Keep
  `collect-llm-stream` compatible and add
  `collect-llm-stream-accumulator`.
- Extend session and recorded-provider serialization to preserve content blocks,
  v2 events, timing metadata, and finish errors.

**Consequences:**

- Providers and the agent can represent reasoning, tool-call streaming, usage
  chunks, and non-text content without leaking provider APIs.
- Malformed streams fail closed at assembly/finish instead of silently producing
  partial messages; legacy streams remain compatible through the implicit block
  and adapter.
- Image and file attachments are delivered as complete blocks at block end
  rather than incremental byte streams; an agent streaming step consumes legacy
  and v2 events through the same accumulator.

## ADR-0046: Structured provider failures, cooperative cancellation, and single-attempt adapters

**Status:** Accepted (M12)

**Context:** Provider errors carried message/status/cause but not stable codes or
request ids, cancellation could only be checked by agent loop boundaries, and
providers had no standard way to unblock stalled streams. Retrying inside
providers or library helpers would hide attempts from the durable event log.

**Decision:**

- Extend `provider-error` with structured `kind`, `code`, and `request-id`
  metadata (with class-derived kind/code defaults), map-provider-status default
  codes (`:HTTP-<status>`), and preserve provider metadata in recorded fixtures
  and `session-replayed-condition-metadata`.
- Add `llm-stream-cancelled`, generic `llm-stream-cancel`, generic
  `llm-cancellation-requested-p` (with agent cancellation-token specialization),
  and `cancellable-llm-stream` wrapping stream setup helpers with timeout and
  token checks before/after each chunk. Fake streams support cancel-after and
  cancellable stalls; agent stream cancellation/aborts become durable cancelled
  attempts/steps/turns.
- Keep provider primitives and new `provider-stream-v2` /
  `stream-v2-once-with-context` helpers single-attempt; the agent runtime owns
  durable retry attempts. Retain M2 `complete-with-context`/`stream-with-context`
  as compatibility retry helpers that only retry completion/stream setup.
- Add `freeze-completion-request` (deep copies messages, blocks, tool calls, tool
  definitions/parameters) and `completion-request-digest`; adapters such as
  recording/replay own per-instance call/replay state rather than globals.

**Consequences:**

- Failures have stable machine-readable identity across in-memory conditions,
  durable logs, and recorders; rich HTTP/SSE details remain M13 adapter work.
- Cancellation is cooperative: token checks occur at chunk boundaries or via
  explicit stream cancellation; blocking transports that ignore cancellation
  cannot be preempted.
- Retry/attempt accounting stays in the agent event log and replayed fixture
  data rather than being duplicated inside provider implementations.

## ADR-0047: Adversarial fake provider scenarios and lossless recorded replay

**Status:** Accepted (M12)

**Context:** M2 fake provider and M9 recorded/replay support handled successful
streams and simple setup errors. Fault scenarios (partial disconnect, stall,
empty response, malformed data, context overflow, rate limit, cancellation,
tool-call deltas) and replay parity for v2 blocks/timings/structured errors were
not covered, making transport adapters hard to test deterministically.

**Decision:**

- Extend `fake-provider` completion and stream behaviors with content-block
  specs, tagged event plists, timings, `:tool-call-deltas`, `:empty-response`,
  `:malformed-data`, `:partial-disconnect`, `:mid-error` structured fields,
  `:cancel-after`, stall settings, and request ids.
- Record stream events (including partial event lists for mid-stream failures and
  an `:error-phase :stream` marker) and structured provider error metadata in
  `recording-provider` fixtures; reconstruct v2 events/blocks/usage/timings and
  mid-stream errors in `replay-provider` at the same stream position.
- Keep recorded fixture version 1 and make new metadata optional so existing
  fixtures and tests remain compatible.

**Consequences:**

- All stream terminal states and mid-stream faults can be exercised without
  network access, and replaying recorded v2 streams yields identical assembled
  messages, blocks, events, and timing metadata.
- Recording a partial stream now retains the events observed before failure and
  the exact error position, while setup failures continue to replay at stream
  establishment.
- Fixture size grows with stream event counts; compression/GC of fixtures remains
  future work. Concrete HTTP/SSE adapters must translate transport failures into
  these canonical structured scenarios in M13.

## ADR-0048: Credential references, curl-isolated HTTP transport, and redacted provider diagnostics

**Status:** Accepted (M13)

**Context:** Concrete LLM providers need real network access without putting
secrets in source, environment dumps, command lines, logs, or error messages.
The project has no native HTTP/TLS stack, must remain usable on SBCL/macOS with
standard tools, and needs cooperative cancellation/timeout behavior consistent
with the M12 stream protocol without adding global state.

**Decision:**

- Add a separate `ailh-providers` system depending on kernel/tools/llm
  (not agent) containing concrete adapters, transport, JSON codec, credential
  resolution, capabilities, and declarative config/factory.
- Model credentials as `credential-reference` objects
  (`environment-credential-reference`, `named-credential-reference`),
  resolved through an injected `credential-provider`
  (`environment-credential-provider` with injectable getenv function or
  `memory-credential-provider`). Configuration rejects raw secret strings and
  invalid environment variable names without echoing values; missing/empty
  credentials signal `credential-not-found`, an authentication provider error
  carrying only the safe reference label. Context installation and credential
  provider key allow explicit local injection without globals.
- Implement `curl-http-transport` invoking a configurable curl executable as
  an isolated subprocess. Pass method/URL/headers/body through stdin curl config
  (`--config -`) instead of argv; create a private `0700` temporary directory
  per request for body/stderr files (body `0600`); parse HTTP status/headers/body
  or SSE lines through a background reader thread; enforce idle/total wall-clock
  timeouts and cooperative cancellation by terminating curl; map exit codes and
  protocol failures to structured `http-transport-error` kinds, then to
  canonical provider errors.
- Resolve the secret once per operation, hold it only transiently in request/
  stream state, clear it on close/cancel, and redact it from response/transport
  error messages and truncation. Reject custom headers with auth/cookie/token/
  secret/api-key names; attribution headers are generated only from validated
  app name/URL. Provider config summaries expose only credential-reference
  descriptions and header names; diagnostics emit safe structured events and
  never fail provider operation.

**Consequences:**

- Secrets never appear in process arguments, configuration summaries,
  diagnostics, or provider errors; HTTP transport failures become canonical
  structured provider conditions with request-id/retry-after/code metadata.
- Curl is an external runtime dependency (default `/usr/bin/curl`); streaming is
  HTTP/1.1, proxy behavior follows curl's environment, and blocking curl calls
  are cancellable only through subprocess termination. No native HTTP/TLS or
  OS keychain/secret-manager provider is introduced yet.
- A timeout/cancel path may terminate curl mid-transfer; completed events are
  preserved by the stream/agent layers while incomplete transfers fail closed.

## ADR-0049: Protocol-specific wire adapters with native v2 streaming and advisory model capabilities

**Status:** Accepted (M13)

**Context:** DeepSeek Messages (Anthropic-compatible) and OpenAI-compatible
chat completions differ substantially in message/tool schema, SSE event shapes,
tool-call argument streaming, error bodies, and usage fields. The agent loop
and LLM model must stay provider-neutral, while real adapters need deterministic
mock coverage and opt-in live verification.

**Decision:**

- Implement `deepseek-provider` and `openai-compatible-provider` as
  protocol-specific subclasses of a shared `http-llm-provider` in
  `ailh-providers`. Shared code handles validation, headers/attribution,
  timeouts, credential resolution, error mapping/redaction, model capabilities,
  diagnostics, and declarative config; subclasses own request encoding, response
  decoding, SSE event translation, and wire tool schema conversion.
- Translate SSE directly into native M12 v2 stream events (`block-start`/`end`,
  text/reasoning/tool-call deltas, usage, stream-finish), accumulating streamed
  JSON argument fragments and finalizing tool-call blocks at block/stream close.
  Malformed JSON, unknown event/finish/stop types, open blocks at stop, and
  incomplete streams fail closed with structured provider error codes
  (`:malformed-stream`, `:malformed-tool-arguments`, `:malformed-response`,
  `:incomplete-stream`).
- Keep model capabilities advisory (`model-capability` catalog, fresh copies,
  lookup helper; DeepSeek default catalog) and never send capability metadata
  on the wire. Convert tool definitions to provider JSON Schema using lowercase
  wire names and map incoming tool names/argument keys back to the request's
  tool-definition symbols (falling back to uppercase keywords).
- Extract request-id and retry-after headers, parse numeric and HTTP-date
  `retry-after`, extract structured error message/code safely, and classify
  context overflow from HTTP 413 or code/message patterns in addition to general
  status mapping.
- Provide declarative config/factory and context registry installation with
  fail-closed validation of unknown keys, unsupported per-kind options, raw
  credentials, and sensitive headers. Keep provider primitives single-attempt;
  durability/retry remains in the agent/LLM layers.
- Test adapters with deterministic local mock HTTP/SSE servers (no network) and
  key-gated live E2E tests that skip unless `AILISP_HARNESS_LIVE_E2E=1` and the
  corresponding API key are configured.

**Consequences:**

- Provider-specific wire complexity stays out of the agent loop and LLM model;
  new protocols can be added as adapter subclasses/config kinds without changing
  tool definitions or the v2 stream protocol.
- Adapter correctness is covered deterministically for success, streaming, tool
  calls, rate limit, timeout, context overflow, malformed/incomplete responses,
  cancellation, and redaction; live API validation remains opt-in so keyless
  runs stay deterministic.
- Only DeepSeek Messages and OpenAI-compatible chat completions are implemented;
  image/file user content blocks, provider signatures for reasoning replay, and
  non-chat endpoints remain future work.

## ADR-0050: Explicit effect disposers and hierarchical scopes for plugin contributions

**Status:** Accepted (M14)

**Context:** Plugin registrations previously had no ownership or cleanup model:
stopping or unloading a plugin could leave services, listeners, or registry
entries behind, and per-agent/per-subagent contributions needed isolation
without introducing global mutable registries. A package-manager/HMR system
would be disproportionate for the kernel.

**Decision:** Model every reversible registration as an `effect` wrapping an
idempotent disposer. `scope` objects own effects and namespaced contributions,
inherit from a parent scope with child overrides applied in place, keep sibling
scopes isolated, and dispose children in reverse creation order then effects in
reverse registration order. Disposal aggregates failures and optionally signals
`scope-disposal-error` after running every disposer. The kernel owns a `:kernel`
root scope and gives each plugin lifecycle a per-plugin child scope bound
dynamically (`*current-kernel*`, `*current-plugin-id*`,
`*current-plugin-scope*`). Plugin helpers attach effects/services/listeners to
the active scope and are rejected outside a lifecycle. Tool, provider, skill,
and prompt registries accept an optional scope and merge scoped contributions
over local registrations; agents and subagents validate live scopes and create
scoped default tool registries, and subagent runs create/dispose a fresh child
run scope. Scope names accept symbols, non-empty strings, or non-empty lists of
symbols (used for plugin and run names).

**Consequences:**

- Stop/unload/failed-start disposes plugin contributions in a deterministic
  LIFO order; failed disposers do not prevent remaining cleanup.
- Callers that need historical unscoped behavior keep local registries;
  scoped registrations return `effect` objects so disposal is explicit.
- Contributions only flow down a scope chain (children see ancestors); a plugin
  scope's contributions are not automatically visible to registries attached to
  the kernel root unless the contributor registers into the desired scope or
  exposes a service. Marketplace/HMR and cross-process scope persistence remain
  out of scope.

## ADR-0051: Named injectable service registry with explicit dependency resolution

**Status:** Accepted (M14)

**Context:** The kernel context is an untyped key/value bag; plugins previously
published services by writing keys directly into context. That made dependency
declarations, lifetimes, caching, and cleanup implicit and untestable.

**Decision:** Add `service-registry` owned by each kernel. A definition
declares an id, dependency ids, optional `:inject` key→service mapping, and
exactly one of `:factory` or `:value`, plus `:singleton` (default) or
`:transient` lifetime. Factories receive the injected dependency plist and
resolution context. Resolution validates unknown services, missing dependencies,
dependency cycles, and factory failures with typed conditions, caches singleton
values on the definition, and can be reset. Registration returns an `effect`
so plugin-provided services are disposed with the plugin scope; `service-inject`
resolves a list of ids to a plist. No global service locator is introduced.

**Consequences:**

- Service dependencies are explicit, declarative, testable, and reversible;
  plugin helpers (`plugin-provide-service`) tie registration to plugin lifetime.
- Cached singletons must be invalidated explicitly via
  `service-registry-reset-cache` after dependency mutation; transient services
  recompute on each resolution. Service definitions are synchronous and
  in-process.

## ADR-0052: Typed event registry with closed dispatch modes and scoped listeners

**Status:** Accepted (M14)

**Context:** Lifecycle observers are a fixed kernel protocol; plugins and
future orchestration need extensible typed events with deterministic ordering,
short-circuiting, concurrent fan-out, and scoped visibility without global
hooks.

**Decision:** Introduce `runtime-event`, `event-context`,
`event-listener`, and `event-registry` with a closed set of dispatch modes:
`:emit` (isolated errors, all listeners), `:waterfall` (non-NIL return
transforms value), `:serial` (all in order, non-NIL updates value, stops on
explicit stop/error), `:bail` (stops on first non-NIL/stop/error), and
`:parallel` (SBCL threads with deterministic merge in listener order). Listeners
sort by priority descending then registration sequence, support `:once-p` and
`:scope`, and registration returns an effect attached to the scope. Scoped
listeners are eligible only within their scope subtree. Kernel helpers emit
failures through diagnostics; parallel listener results/errors are merged
deterministically.

**Consequences:**

- Typed events have a small, testable dispatch contract with deterministic
  ordering and no global event bus.
- `:parallel` relies on SBCL threads and handler contexts are per-listener
  copies; handlers must synchronize their own shared state. Ordering,
  short-circuit, and scope eligibility tests cover each mode.

## ADR-0053: Layered configuration and transactional plugin replacement

**Status:** Accepted (M14)

**Context:** M14 requires deterministic configuration composition with schema
validation and a safe way to replace/unload plugins without corrupting kernel
state or leaving partial contributions on failure.

**Decision:**

- Implement `layered-config` with named `config-layer` overlays ordered by
  integer priority (defaults < bundle < profile < project < local), schema
  entries with types/defaults/required flags, validation on layer insertion and
  effective resolution, and deterministic dump/render functions. `kernel-start`
  validates effective config before lifecycle, emits error diagnostics without
  mutating kernel state on failure, and logs layer names/effective keys on
  success. Control-plane helpers expose config, service, and transaction data
  and renderers.
- Implement transactional unload/replace with `plugin-transaction` audit
  records stored on the kernel. Validate replacement before mutation; snapshot
  context, plugin registry, and start order; on active replacement stop/dispose
  old, register/start new, and commit; on failure dispose/remove new, restore
  snapshots, reinitialize/restart old, and record `:rolled-back` or
  `:rollback-failed` with diagnostics and typed cause/rollback error conditions.
- Keep external settings-file loaders, profiles, marketplace/HMR, and
  cross-process persistence deferred.

**Consequences:**

- Configuration precedence and validation are deterministic and inspectable;
  rollback covers registry/context/scope state and old-plugin restart, but
  cannot revert arbitrary external side effects performed by plugin code.
- Transaction status and rollback errors are auditable through
  `kernel-transactions` and the control plane; failed old-plugin restart is
  explicitly reported as `:rollback-failed` rather than silently claimed as
  success.

## ADR-0054: Generic durable extension events for orchestration state

**Status:** Accepted (M15)

**Context:** M15 needs durable, replayable records for skill-catalog injections,
task DAGs, todo/plan/goal/background-job state, and workflow runs/steps, while
keeping the agent event model independent of orchestration domain classes.
Adding domain classes to the agent log would couple layers and require codec
changes for every new feature.

**Decision:** Add one generic `extension-event` session event carrying a
symbol `kind`, safe recursively serializable data (symbols/strings/reals/NIL/T
and proper lists), and optional source. Extension events are log-only for model
projection, ignored by recovery, validated on encode/decode, and supported by
session log/fixture persistence. Orchestration modules append extension events
through shared log/handle helpers and build deterministic projections by
folding events in sequence order. Session-backed task/planning/job/workflow
stores flush durable handles at mutation boundaries.

**Consequences:**

- Orchestration durability reuses M8/M9 event logs, handles, backends, replay,
  and fixtures without changing the agent loop or adding new dependencies.
- Extension payloads are intentionally limited to safe serializable data;
  arbitrary objects/conditions must be summarized to text/structured data.
- Domain-specific validation/projection remains in orchestration modules, and
  there is no global registry/schema for extension kinds.

## ADR-0055: Layered skill catalog with durable superseding catalog messages and lazy loading

**Status:** Accepted (M15)

**Context:** Loading every skill's full instructions eagerly wastes context and
made skill discovery flat. The harness needs deterministic layered precedence,
scoped overrides, model-visible catalog state tracked durably in the session,
and an on-demand loader tool without hiding the full skill registry API.

**Decision:** Introduce `skill-layer`/`skill-catalog` with standard
priorities (`:bundled` 0, `:user` 10, `:local` 20, `:project` 30, unknown 100,
explicit override), id-sorted deterministic registries, duplicate detection per
layer, higher-layer override, and per-id provenance. The catalog owns a scoped
skill registry so M14 scoped contributions still override local entries.
`skill-catalog-reload`/`add-layer`/`remove-layer`/`invalidate` manage a
monotonic visibility revision. `inject-skill-catalog` renders metadata-only
catalog text into a system `instruction` event sourced `"skill-catalog"` with
revision/digest metadata and supersedes the previous catalog instruction when
stale or forced; `skill-catalog-injected-p` checks freshness. A lazy `:skill`
tool returns full instructions on demand (case-insensitive id resolution), with
handlers/executor helpers and registry installation.

**Consequences:**

- Model context contains only skill metadata until the model calls `:skill`;
  catalog updates supersede stale messages while preserving the full log.
- Reload/invalidation is explicit (no filesystem watcher); catalog message
  injection requires a session log/handle; `skill.sexp` remains the descriptor
  format (no markdown front matter or typed skill parameter schema).

## ADR-0056: Durable task DAG, planning state, and background job host

**Status:** Accepted (M15)

**Context:** Agents need durable coordination state across turns/restarts:
tasks with dependencies and compare-and-set revisions, todos/plan/goals in the
same session, and host-scheduled background jobs with observable output and
settled lifecycle.

**Decision:** Implement event-sourced projections over extension events:
`task-record`/`task-store` with string ids, closed statuses, `blockedBy`
reference and cycle validation, owner, advisory write scopes, metadata, and
compare-and-set `:expected-revision` updates; `:task_create`/`:task_update`/
`:task_query` model tools. Implement todo-list write events, advisory soft plan
mode with an `:exit_plan` tool, same-session goal events with continuation/
completion/cancellation and continuation message helper, and `job-manager`
with registered/started/settled events, bounded in-memory output ring, one-shot
and recurring schedules fired by `run-due-jobs`, and job tools. All mutations
validate untrusted tool/input data and flush handles.

**Consequences:**

- Task DAG projections and replay are deterministic and CAS-safe for stale
  writers; write scopes are advisory metadata, not enforced locks.
- Jobs run synchronously in the host tick/thread; schedules and output rings
  live in memory (schedules are not durable across restarts and output lines are
  not individually durable). Plan mode is advisory, not a hard tool gate.

## ADR-0057: Managed subagent providers with durable child sessions and fork history

**Status:** Accepted (M15)

**Context:** Synchronous `run-subagent` helpers had no naming/provider registry,
no durable child session ownership, no fork history, no concurrency controls,
and no wait/message/cancel lifecycle. External agent backends may later need an
adapter seam.

**Decision:** Add `subagent-provider-registry` and `subagent-provider` base
with local spawn/fork providers (defaults `:local`/`:fork`) plus adapter
generics `subagent-provider-open-session` and `subagent-provider-run`.
`subagent-manager` owns providers, a session backend, `max-active-subagents`,
`max-depth`, defaults, and name/session-id handle maps. Spawn validates
provider/parent/depth/capacity/uniqueness/live scope, synchronously opens a
durable child write session (new session for spawn or `session-fork` with
inherited history/lineage for fork), then runs a local provider in an SBCL
thread (synchronous fallback). Local runs create an agent backed by the child
session log with checkpointing, persist `:subagent` lifecycle extension events,
flush/close the handle, and return extended `subagent-run-result` metadata
(name/session-id/depth/forked-p). Handles support polling wait, cooperative
cancel, interrupt, and durable message-event delivery.

**Consequences:**

- Forked subagents have independent durable sessions inheriting parent history,
  while names and session ids resolve through the same manager map; capacity
  and depth limits are enforced before starting work.
- Manager state is in-memory and not rehydrated after restart; wait polls rather
  than using condition variables; concurrent message/log writes rely on caller
  coordination because the session log is not a multi-writer store; external
  ACP/Codex/Claude/DSH clients are not implemented, only the adapter interface.

## ADR-0058: Durable workflow runs with structured outputs, approval, cancellation, and resume

**Status:** Accepted (M15)

**Context:** Sequential workflows returned in-memory results only, had no
durable step trace, structured output channel, cancellation/approval boundaries,
or ability to continue after interruption, while a scripted PTC workflow engine
is explicitly out of scope.

**Decision:** Extend `workflow-step` with an optional output parser and
results/run results with structured outputs and run id. `run-workflow` accepts
optional event log/handle, run id, cancellation token, and synchronous approval
hook, and records `:workflow` extension events (`run-started`, `run-resumed`,
`step-started`, `step-finished`, `run-finished`) including next-step-index,
status/stop reason, condition text, outputs, and safe structured outputs.
`project-workflow-runs`/`project-workflow-run` fold deterministic run state.
Cancellation checks stop before/during steps with `workflow-cancelled`;
approval denials stop with `workflow-approval-denied`; step errors keep the
existing stop-on-first-error behavior while being persisted. `resume-workflow`
restores prior successful results/outputs from projection and continues at the
next unfinished step without rerunning completed steps.

**Consequences:**

- Workflow progress is replayable and resumable in the same durable session
  log, with structured outputs and clear approval/cancellation outcomes.
- Workflows remain sequential single-factory runs without branching/parallel
  execution or a PTC engine; approval hooks are synchronous; resume requires the
  same workflow definition/log and prior reconstructed step results lack agent
  run objects; structured output parsers must return extension-safe values.

## ADR-0059: Versioned UI-neutral control protocol with cursor event ring and local auth

**Status:** Accepted (M16)

**Context:** M7 control operations were synchronous live-object SLY calls with
no versioned wire protocol, no reconnect/cursor semantics, no backpressure, and
no transport for headless clients. ACP/Web/SDK compatibility is deferred, so the
protocol must be stable and client-neutral without coupling to one UI.

**Decision:** Define protocol version 1 using tagged S-expression envelopes
(`:ailisp-harness-control t`) with request id, bearer token, method keyword, and
safe bounded wire params; success/error responses carry structured error
code/message/details. Decoding disables reader evaluation, reads in the keyword
package, validates recursively, and rejects trailing forms/unsafe symbols.
`control-host` maintains a monotonic event sequence and bounded in-memory
event ring. `control-host-follow` returns bounded ascending batches after a
cursor with `:more-p` and `:latest-cursor`; stale cursors signal
`control-resync-required` and ahead cursors `invalid-control-cursor`.
`control-host-subscribe` is a polling cursor subscription. Local transports are
line-delimited stdio and loopback-only (`127.0.0.1`) TCP with bearer-token auth
on every request. ACP/Web Remote/SDK adapters remain future protocol clients.

**Consequences:**

- Any client can snapshot, follow/reconnect from a cursor, and handle bounded
  backpressure without holding live Lisp objects; event history and run/approval
  state are process-local and not durable across host restart.
- Wire data is deliberately limited to NIL/T/keywords/strings/finite reals/
  proper lists; transports are local-only with no TLS, multi-user auth, or
  remote access policy.

## ADR-0060: Control host lifecycle, async runs, approval/question roundtrips, and thread-safe controls

**Status:** Accepted (M16)

**Context:** Driving agents and durable sessions asynchronously from UI clients
needs lifecycle operations, cancellation, approval handshakes that block tool
execution, question waits, and consistent ordering across multiple clients.
Existing agents are single-run state machines and the inbox was unsynchronized.

**Decision:** `control-host` owns a control plane, durable session backend,
context, mutex, run/approval/question tables, and event ring. It exposes session
create/list/get/resume/query/delete over durable backends; agent
create/register/remove and prompt/steer/followup/cancel; capability discovery,
snapshots, diagnostics, and inspection compatibility methods. Prompts inject a
user message, refresh the agent cancellation token, run `run-agent` on an SBCL
thread, flush active session handles, and emit run.started/run.finished (plus
pre-step/turn-stopping hook events). Agent inbox queue operations are
mutex-serialized when threads are available, and cancellation flows through the
existing M11 tool pipeline process cleanup.

`control-approval-hook` routes `request-tool-approval` to the host: the host
emits `approval.requested` with safe permission/arguments data and blocks
polling until `approval/decide`, timeout, or active-run cancellation, then emits
`approval.decided` and returns the decision to the pipeline. Questions use the
same ask/list/answer/events pattern with wait timeouts. Dispatch validates
version/auth/params and maps conditions to structured error codes.

**Consequences:**

- Approval UI clients can gate high-risk tools without changing tool
  definitions; waiting is polling-based (no condition-variable wakeup) and
  pending approvals/questions live in memory. Replacing an agent executor's
  approval hook with the host hook is explicit on host registration.
- Registered external agents retain their own tools/context; host-created
  agents use an empty tool registry/executor in host context unless an agent
  factory is supplied. Session handles are flushed at run completion and
  unregister closes attached handles.

## ADR-0061: Protocol-backed Emacs adapter with legacy compatibility path

**Status:** Accepted (M16)

**Context:** The M7 Emacs commands evaluated render forms directly and had no
snapshot/events/approval UI. Existing users and tests still rely on legacy
inspection forms.

**Decision:** Add `ailisp-harness-protocol-transport-function`; when set, Emacs
commands send protocol request plists and validate `:ok`/`:error` responses.
When nil, the default bridge evaluates `ailh-control:control-default-call`
through SLY/SLIME or the existing injected evaluator. Existing kernel/plugins/
sessions/session/agents/agent-trace commands consume protocol
`:inspect/*`/`:session/*` methods when a transport is configured and otherwise
preserve the legacy render-form forms as a compatibility adapter. New commands
provide snapshot display with cursor, cursor-follow events buffer without
duplicate events, approval buffer (`a`/`d`/`g`/`q`) in
`ailisp-harness-approval-mode`, and prompt-based approvals using
`ailisp-harness-read-approval-function`. ERT tests inject both evaluator and
protocol transports.

**Consequences:**

- UI code consumes protocol snapshots/events instead of reaching into live CLOS
  objects; legacy SLY workflows and tests keep working unchanged.
- Buffers remain synchronous plain text without live push updates; the SLY
  bridge relies on `control-default-call` and an installed default host.

## ADR-0062: Safe headless CLI profiles, one-shot/interactive modes, and exit codes

**Status:** Accepted (M16)

**Context:** Headless operation needs a stable launcher for sessions, config/
schema dumps, plugin diagnostics, and control serving without evaluating
arbitrary profile code or embedding raw provider secrets.

**Decision:** Add a separate `ailh-cli` system depending on control,
session, and providers. `load-headless-profile` reads exactly one safe
S-expression plist with reader eval disabled, allowed/duplicate-key validation,
and supported keys for id, session directory, plugin directory/start, provider
configs, provider/model overrides, system prompt, max turns, and auth token.
Profiles assemble context/kernel/plane/session backend, load discovered plugin
descriptors via the safe catalog loader, and install providers through M13
config/reference resolution only. `run-cli` returns documented exit codes
(0 ok, 1 runtime, 2 usage, 3 not found, 4 profile/config) without quitting;
`cli-main` handles process exit and strips SBCL's leading `--`. Commands cover
snapshots/capabilities/follow/approvals/questions, durable session CRUD/resume/
query, config/schema dumps, diagnostics, stdio `serve` (token required), and
one-shot `run`/interactive `chat` over session-bound control agents. Provider
ids/models can come from profile or CLI overrides. `scripts/ailisp-harness`
wraps ASDF load + `cli-main` while keeping stdout clean by sending load output
to stderr.

**Consequences:**

- Profiles can configure runtime surfaces without arbitrary code evaluation or
  raw secrets, but plugin loading still executes trusted ASDF code; there is no
  general settings loader, daemon mode, config migration, or interactive CLI
  approval flow.
- The CLI wrapper launches SBCL per invocation and expects repository ASDF
  systems; M18 adds an optional standalone SBCL executable builder and
  reproducible source archive (ADR-0067).

## ADR-0063: MCP clients and manager over the guarded tool pipeline

**Status:** Accepted (M17)

**Context:** External MCP servers add tool and resource ecosystems, but their
processes, protocols, and model-visible outputs are untrusted and must not bypass
the M11 permission/approval/sandbox/audit boundaries or M10 output-size limits.

**Decision:** Add a separate `ailh-integrations` ASDF system with
`mcp-server-config` (stdio or Streamable HTTP), `mcp-client`, and
`mcp-manager`. Stdio uses newline-delimited JSON over an interactive SBCL
subprocess with explicit arguments/environment and no shell; HTTP reuses the
provider curl transport with JSON/SSE response parsing. Initialize negotiates
`2025-03-26` (also returning `2024-11-05` accepted), validates schemas/results,
bounds frames/results at 4 MiB, and maps failures to typed `mcp-*` conditions.
The manager validates allow/deny patterns (exact or trailing `*`), supports
eager or lazy (`mcp__<server>__load_tools`) loading, installs resource tools
when capabilities advertise resources, and turns server instructions into
prompt sections. Every discovered tool is registered as a normal
`tool-definition`/executor handler/permission with remote host mode, schema
parameter projection, timeout, and approval defaults derived from annotations
(read-only low-risk auto-approved by default; destructive/high-risk writes
require approval). Outputs flow through standard pipeline and M10 spill.

**Consequences:**

- MCP tools cannot bypass guards, approval hooks, observers, sandbox policy, or
  cancellation; they remain ordinary scoped tools once installed.
- MCP integrations do not implement prompt templates, elicitation, resource
  subscriptions, sampling, OAuth, or MCP roots. Stdio commands/directories must
  be absolute and existing; eager startup errors are isolated into diagnostics.
- HTTP transport requires the external curl executable, and MCP transport
  timeouts/cancellation are cooperative around the curl subprocess.

## ADR-0064: LSP navigation tools as workspace-confined read-only tools

**Status:** Accepted (M17)

**Context:** Code-navigation LSP servers add valuable agent capabilities, but
language servers are long-lived subprocesses and file-position requests must be
bounded by explicit workspace policy rather than implicit filesystem access.

**Decision:** Add `lsp-server-config` (absolute command, explicit args/env/
working directory, language id, timeout, canonical workspace roots),
`lsp-client` with `Content-Length` framed JSON-RPC over stdio, and
`lsp-manager` installing five read-only remote tools: `:lsp_definition`,
`:lsp_references`, `:lsp_document_symbols`, `:lsp_workspace_symbols`, and
`:lsp_diagnostics`. Clients send `initialize`/`initialized`, answer server
requests while waiting for matching responses, normalize/validate
Location/LocationLink/DocumentSymbol/SymbolInformation/Diagnostic data into
bounded JSON strings, and send `$/cancelRequest` on timeout/cancellation.
Path tools call `authorize-tool-path` with the active permission's canonical
read roots and additionally require containment in the selected server's
workspace roots; unknown servers signal `lsp-unknown-server`.

**Consequences:**

- Navigation tools are normal pipeline tools with explicit read-only low-risk
  permissions, timeout/cancellation, and audit events; path escapes are denied
  before any LSP request.
- LSP support is stdio-only and intentionally read-only/navigation-focused: no
  document synchronization, edits/rename/completion/formatting/code actions,
  push diagnostics, or non-stdio transports. Language-server executables are
  trusted configured commands.

## ADR-0065: Stable error-code reference, session projections/search, and diagnostics report

**Status:** Accepted (M18)

**Context:** Clients, CLI users, and operators need consistent failure codes and
bounded ways to inspect durable sessions without reading internal objects or
enabling unsafe wire data.

**Decision:** Add a static error-code reference in `ailh-control`
covering control protocol codes, provider failure kinds, and CLI exit codes,
with lookup by code; the reference returns fresh copies so callers cannot
mutate shared state. Extend `control-host` with `:session/projection`,
`:session/search`, `:errors`, `:inspect/error-codes`, and
`:diagnostics/report`; projection message/trace payloads are included only when
explicitly requested, search is a linear bounded event scan with optional case
sensitivity, and the diagnostics report composes runtime metadata (M18 version
metadata), protocol version, health `:ok`, capabilities, diagnostics, and the
error-code reference. Capabilities advertise the new methods and CLI commands
surface them with explicit flags.

**Consequences:**

- Error codes remain stable reference data; conditions still carry their
  existing structured metadata and typed hierarchy.
- Projection/search output is not indexed and is bounded only by session size;
  diagnostics reports require a host/control plane (CLI profiles provide one).

## ADR-0066: Optional OTLP/HTTP JSON log exporter with session log as source of truth

**Status:** Accepted (M18)

**Context:** Operators may want to ship runtime events to external telemetry
without making observability a core dependency or weakening safe serialization
and transport policies.

**Decision:** Add a separate `ailh-observability` ASDF system depending
on kernel, session, and providers. `otlp-exporter` validates absolute
`http(s)` endpoints, header names/values, service/scope metadata, positive
batch limits/timeouts, and a transport. `otlp-log-payload` encodes each event
as its canonical S-expression string body with event-type/sequence/session/
turn/step attributes and optional timestamps into OTLP JSON `resourceLogs`;
`otlp-export-events` batches bounded records and posts them through an injected
`http-transport` or the default curl transport, requiring 2xx and mapping
failures to typed `otlp-export-error` conditions. The session log stays the
durable source of truth; export is synchronous and best-effort.

**Consequences:**

- Telemetry storage/transport failures never alter session durability or agent
  behavior; callers decide whether to surface or retry export errors.
- No trace spans, metrics, protobuf/gRPC, async queue, or cross-session batching
  are implemented; external telemetry depends on curl unless a Lisp transport
  is injected.

## ADR-0067: One-command quality gates, deterministic benchmarks, and reproducible distribution

**Status:** Accepted (M18)

**Context:** Hardening requires repeatable evidence that builds are warning-
free, tests and coverage stay healthy, replay/benchmark inputs are
deterministic, and a distributable artifact starts without relying on a
developer checkout.

**Decision:** Add `scripts/benchmark.lisp`/`bench.sh` with a deterministic
synthetic event/projection workload verifying a stable encoded digest;
`scripts/coverage-run.lisp`/`check-coverage.sh` enabling SBCL `sb-cover`
coverage logging before forced system loads, running the FiveAM suite, writing
`coverage/lcov.info`, counting `src/` lines, and enforcing
`AILISP_HARNESS_COVERAGE_MIN` (default 40%). Add `build-executable.sh`
(`save-lisp-and-die` with `cli-main` toplevel), `build-release.sh`
(Git-visible file list + `BUILD-MANIFEST.sexp`, normalized metadata/mtimes and
gzip `-n`, `.sha256` digest), and `check-release.sh` (two-build digest equality
plus extracted CLI and standalone executable smoke tests). `scripts/check.sh`
runs clean compilation of every system (including observability), tests, Emacs,
CLI smoke, benchmark, coverage, and release checks. Runtime/version metadata
lives in the kernel and root `VERSION`.

**Consequences:**

- Every milestone can be validated by one documented command; coverage and
  release checks add ~25-30 seconds.
- Coverage is aggregate SBCL sb-cover line coverage, not per-file/branch
  policy; archive reproducibility depends on GNU `tar` (bsdtar fallback is
  best-effort), and the standalone executable is platform-specific and unsigned.

## ADR-0068: Default runtime assembly and Profile v2 above existing capabilities

**Status:** Accepted (M19)

**Context:** The capability systems already provide guarded tools, MCP/LSP
managers, prompt assembly, workspace instructions, token budgets/compaction,
and durable sessions, but the default CLI `run`/`chat` path constructed agents
with empty tool registry/executor and no context governance. Wiring capability
knowledge directly into the kernel or CLI would violate the one-way dependency
boundaries.

**Decision:** Add `ailh-runtime` as an assembly system above kernel,
tools, LLM, agent, session, context, orchestration, integrations, and providers,
with CLI depending on it. `runtime-configuration` parses and validates Profile v2
runtime keys (workspace/instructions, additional roots, sandbox/approval/network,
MCP/LSP configs, skill dirs, tool enable/disable, nested context budget/
compaction/spill/artifact settings). `make-runtime` builds and wires prompt
registry, instruction loader, budget registry, policies, content store, skill
registry, tool registry/executor with sandbox policy, and starts MCP/LSP
managers with per-server error isolation. Runtime context keys expose the
runtime, tool registry, and executor for plugin contributions. `runtime-create-agent` constructs agents with the runtime registry/executor, a per-model token
meter and `context-governor`, combined prompt sections, and synced workspace
instructions. Control-host `:agent-factory` handling is extended so the host
prepares durable session handles/logs/hooks and passes them to factories; CLI
`run`/`chat`/`serve` use `runtime-make-agent-factory`. CLI config/schema/
diagnostics append runtime effective config/schema/live diagnostics; effective
dumps include environment/header names only, never values.

**Consequences:**

- Normal CLI/control sessions can call profile-configured MCP/LSP tools and get
  default prompt/workspace/token/compaction/spill behavior without per-command
  Lisp glue; existing kernel boundaries stay intact.
- The runtime shares one tool executor/registry and approval hook among agents
  in that runtime; CLI output remains final-text until M21, built-in fs/shell/
  web tools are M20, and MCP/LSP servers are started/stopped per CLI process.
  Tool filters apply to installed tools; lazy MCP loading uses per-server
  allow/deny rules. Invalid runtime config is a profile/config error (exit 4).

## ADR-0069: Built-in tool catalog over the guarded pipeline with injectable web transport

**Status:** Accepted (M20)

**Context:** M19 assembled a runtime with MCP/LSP and plugin tools, but a
normal user still lacked basic filesystem, shell, web, interaction, and
artifact tools. Adding tools directly inside the runtime, CLI, or pipeline
would blur definition/execution separation and bypass permission, approval,
sandbox, spill, and audit guarantees.

**Decision:** Add `ailh-builtins` as a separate capability system above
tools/context/providers, depending on no CLI or control code. `make-runtime`
calls `register-builtin-tools` with canonical workspace/additional roots, the
runtime content store, web configuration, and optional approval/question hooks
or injectable web transport/search function. Built-in definitions remain
descriptive; handlers use the existing `authorize-tool-path`,
`write-tool-file`, `run-tool-process`, `sandbox-authorize-path`, and pipeline
paths. Filesystem tools normalize lexical paths, resolve symlinks through
canonical authorization, read/write with explicit byte/line bounds, and walk
directories with lstat symlink skipping for glob/grep. Shell execution is
one-shot `/bin/sh -c` with a clean explicit environment, working-directory
containment, timeout/cancellation, process-tree cleanup, and bounded output.
Web tools validate URLs and enforce sandbox network access, domain allow/deny,
private-host denial, bounded redirects/bytes/timeouts per hop, and wrap
untrusted external content; `web-transport` is injectable for tests with a
curl fallback, and search is explicit (`:none`, `:tavily`/`:brave` with an environment
credential variable, injected function, or search MCP server) with no hardcoded credentials.
`ask_user_question` uses a new generic `question-hook` bound by the control
host (blocking roundtrip with answer/timeout/run-cancellation); `read_artifact`
exposes M10 spilled content. Built-in permissions default to low-risk reads/
web/interaction, medium-risk workspace writes/edits, and high-risk `bash`
requiring approval, filtered by Profile v2 `:web` and
`:enabled-tools`/`:disabled-tools`.

**Consequences:**

- The default runtime gains a dsh-like baseline toolset without weakening the
  centralized pipeline, sandbox, approval, metrics, or audit event model;
  non-runtime registries remain unaffected.
- The tool surface is intentionally bounded: glob/grep skip symlinks and use a
  small regex subset, shell is not a persistent terminal and does not mediate
  commands spawned inside `/bin/sh`, curl downloads are byte-bounded after
  transfer, and Tavily/Brave search backends are built in. Interactive approval/TUI
  presentation remains M21 work; concurrent agents share one runtime hook.

## ADR-0070: Live control events, streaming CLI/TUI, approvals, and human commands

**Status:** Accepted (M21)

**Context:** M16 built a UI-neutral cursor-follow control host and M20 added
built-in tools, but the CLI still waited for a final message and printed only
text, had no interactive approval/question flow, and could not expose streaming
or slash-command UX without coupling CLI rendering into the agent loop or
putting presentation logic into the kernel/tool pipeline. Non-interactive runs
also risked hanging on approval/question waits.

**Decision:** Add a narrow observation seam to the agent (`:tool-event` hook and
`agent-compact-context` generic) and bridge it in the control host into additive
protocol-v1 events (`assistant.delta`, `assistant.tool-call-delta`,
`assistant.usage`, `assistant.stream-finished`, `assistant.block`,
`turn.started/finished`, `step.started/finished`,
`tool.requested/started/finished/denied/failed`, run status). Events reuse the
bounded sequence ring, cursor follow, resync, and safe wire-data conversion; no
protocol-version bump is required because new event types/features are additive.
The control host gains a UI-neutral `human-command-registry` and dispatch API
that emits lifecycle events and appends `:human-command` extension events to the
target session without touching model messages; `/compact` calls the
provider-neutral context generic.

The CLI splits rendering/input into `cli-event-renderer` and a `cli-tui`
subclass sharing one event renderer and an async run loop: assistants stream
text, tool cards/progress/results and usage/status lines render from events;
approval and question requests are answered through the existing control-host
roundtrips; non-interactive runs auto-deny approvals and auto-answer questions
with a clear notice instead of blocking; SBCL SIGINT sets a cooperative cancel
flag consumed by the loop; streaming defaults to TTY/`--stream` and non-TTY
falls back to final text unless requested. `--permission-mode`,
`--approval-policy`, and `--add-dir` rebuild a validated `runtime-configuration`
while preserving profile/session/provider setup. The TUI facade uses ANSI
alternate-screen redraw with scrollback/status bar/tool cards and line-oriented
input; history and slash completion helpers are exposed for tests/embedding.

**Consequences:**

- Users can run real tool-driven sessions interactively: streaming output,
  approvals with arguments/risk, questions, Ctrl-C cancellation, permission
  presets, `/resume` session switching, and slash commands work in both line
  and TUI modes, while non-interactive automation fails closed rather than
  hanging.
- Control clients keep protocol-v1 compatibility and gain live events by
  subscribing/following new event types; the in-memory bounded ring still
  requires resync on overflow.
- The TUI is a text facade over the same event stream, not a raw-terminal
  ncurses UI: input editing/history navigation and markdown/image rendering are
  intentionally bounded limitations, and Ctrl-C cancellation is cooperative
  and SBCL-specific.

## ADR-0071: Versioned NDJSON run events, session transcript export, and bounded text attachments

**Status:** Accepted (M22)

**Context:** M16/M21 provided a UI-neutral control protocol and streaming
CLI/TUI, but scripts had no stable machine-readable run stream, durable
sessions lacked title/fork/export/replay UX and provenance-preserving
transcripts, context/compaction/provider state was only visible through Lisp
objects, and prompts could not reference workspace files. Adding a second
headless runtime or provider-specific branches in the CLI would duplicate
control host behavior and risk coupling.

**Decision:** Reuse the existing control event stream, session handles, context
governor, runtime assembly, and providers package:

- Add `cli-json-renderer` to render every control event as one versioned
  `ailisp-harness.run.event` v1 envelope (`schema`, `version`, `type`,
  `sequence`, `run_id`, snake_case `data`). Errors become `cli.error`
  envelopes with matching exit codes; `run -` reads bounded stdin and
  `--session-id` aliases `--session`. Envelope schema is documented in
  `docs/json-events.md`. Interactive approvals/questions remain fail-closed in
  JSON mode.
- Add session metadata update and transcript export (`session-handle-update-metadata`, `session-handle-export-data`, `session-handle-export-markdown`)
  that rematerialize/export from the event log rather than mutating projections,
  preserving generation/lineage/cut-sequence provenance and encoded events.
  Extend control-host summaries/detail with title/lineage and add additive
  protocol methods/capabilities for `:session/update`, `:session/fork`,
  `:session/export`, `:session/replay`, `:agent/context`, `:agent/compact`.
  CLI `sessions update/fork/export/replay/pick` and `chat --pick-session` are
  thin adapters; titles on agent creation prepare session metadata through the
  same session handle.
- Add `agent-context-report` and `runtime-model-report`/`runtime-prompt-report`
  as read-only diagnostics built from context governor, provider capabilities/
  safe summaries, prompt snapshot, and instruction chain. CLI `context`/`model`
  and slash `/context`/`/model` only format these reports. Provider config
  normalizes declarative `:model-capabilities` plists/strings into
  `model-capability` and supports `:reasoning-effort` only on the
  OpenAI-compatible adapter (request body + safe summary); DeepSeek rejects it
  at config validation. Generic `llm-provider` defaults keep fake/custom
  providers safe.
- Add bounded text attachments (`src/cli/attachments.lisp`): explicit
  `--attach` and whitespace `@path` tokens resolve relative to the workspace
  directory, require canonical containment in workspace/additional roots,
  enforce 4 files/64 KiB each/128 KiB total, reject directories/NUL/binary/
  invalid UTF-8/oversize, deduplicate by canonical path, annotate the prompt
  with bounded text blocks, and emit `attachment.ingested` control events.
  Completion is bounded and hidden-filtered, wired into TUI `@` completion.

**Consequences:**

- Scripts can consume a stable NDJSON stream and resume by session id while
  existing CLI commands/exit codes and protocol-v1 compatibility remain intact.
- Session fork/export/replay/update preserve event-log provenance; exporting
  JSON uses a versioned transcript schema instead of leaking Lisp print syntax.
- Context/model/compaction visibility is observable from ordinary CLI/slash
  usage without exposing secrets; `/compact`, `--compact`, and automatic
  compaction still produce log/control events and replayable logs.
- Attachments remain deliberately narrow: text-only, bounded, workspace-root
  contained; binary/image/PDF and rich file-reference syntax wait for M25, and
  NDJSON is one-way stdout rather than a bidirectional protocol.

## ADR-0072: Orchestration productization via runtime-bound tools and durable projections

**Status:** Accepted (M23)

**Context:** M6/M15 built layered skills, planning/goals, task DAG, background
jobs, managed subagents, and durable workflows as Lisp APIs, but ordinary
`run`/`chat` agents could not invoke them and CLI/TUI/control surfaces had no
user-visible orchestration state. Adding a second orchestration stack, putting
schedule/state mutability into the kernel, or letting each surface read raw
orchestration objects would duplicate logic and weaken replay/permission
boundaries.

**Decision:** Keep orchestration engines unchanged and add one productization
layer:

- Introduce `orchestration-runtime` and `orchestration-session-state` in
  `src/orchestration/product.lisp`. The runtime binds the M15 skill catalog,
  workflow registry, subagent manager, and the active runtime tool registry/
  executor; session states lazily create task stores/job managers over a
  session log or durable handle. Tool handlers resolve the target session from
  the execution-context agent (`tool-execution-context-agent` → agent event
  log), preserving per-session durability for parent and child agents.
- Register orchestration capabilities as ordinary tool definitions/handlers/
  permissions in the existing tool pipeline: read tools are low risk, mutating
  tools medium risk with no orchestration-level approval prompt; risky actions
  still pass through underlying filesystem/shell/web permissions, sandboxing,
  approvals, spill, and audit. `:enabled-tools`/`:disabled-tools` remain the
  single filter.
- Build layered skills at runtime from existing directories (user, workspace,
  project, profile `:skill-directories`), inject a durable catalog instruction
  only when skills exist, expose lazy `skill` loading/reload, and preserve
  deterministic revision/digest/supersedes events.
- Load `workflows/<id>/workflow.sexp` descriptors with safe `*read-eval* nil`
  reading and keyword-package plists (later directories override earlier),
  while keeping sequential workflow execution, cancellation/resume, structured
  outputs, and durable run/step events in the M15 engine. Programmatic
  workflows with Lisp output parsers remain available through
  `runtime-register-workflow`; descriptor tool/CLI runs require explicit
  provider/model (or inherit them from the active agent/profile).
- Surface state exclusively through durable projections and existing control
  seams: add `:orchestration` to session projection/detail and snapshot,
  additive protocol methods/capabilities, `:orchestration.updated` events after
  orchestration tool completion, CLI `orchestration`/`skills`/`workflows`
  commands, orchestration slash commands, and TUI status fields. Subagent child
  sessions use the existing memory backend by default and the file backend when
  `:subagent-session-directory` is set. Job schedules remain in-memory and
  caller-ticked (`job_run_due`).

**Consequences:**

- Agents can use skills, plan/goal/todos, task DAGs, jobs, bounded subagents,
  and durable workflows through normal tool calls while all state stays
  event-sourced and replayable; no new global mutable runtime state or second
  execution stack is introduced.
- CLI/TUI/Emacs/control users see the same projections and can reload skills,
  run/resume workflows, inspect/cancel subagents, and render orchestration
  status without reading internal Lisp objects.
- Workflows remain sequential, descriptor files cannot carry arbitrary Lisp
  (output parsers require programmatic registration), orchestration tool calls
  do not add a second approval layer above tool permissions, job scheduling is
  not a persistent daemon, goals/plan mode are advisory, and team collaboration
  is parent-child + task-DAG based rather than a separate multi-agent chat bus.

## ADR-0073: Layered profile composition, local plugin store, and runtime capability bundles

**Status:** Accepted (M24)

**Context:** M14/M16/M19 provided kernel plugin lifecycle, a single safe
headless profile file, and runtime assembly, but users could not compose
profiles reproducibly, inspect effective configuration/schema, manage local
plugins, disable capability groups, or diagnose/reload MCP/LSP/plugin state.
Putting these operations in the kernel would couple it to providers, built-in
tools, and distribution policy; silently merging configuration or hiding
plugin failures would weaken the existing safety and isolation boundaries.

**Decision:** Keep operational UX in a new `ailh-management` system and
runtime/CLI seams:

- Compose profiles as ordered safe layers in `src/management/profile.lisp`:
  shipped defaults, shipped `headless`/`tui`/`serve` compositions, `:extends`
  parent chains, the leaf profile, profile `:patches`, and repeatable CLI
  `--patch` overlays. Only `:context`/`:web` deep-merge key-by-key; other keys
  replace. Strip `:extends`/`:patches`/`:composition` from effective values,
  validate all keys/types/cycles/depth and reject raw secrets, but preserve
  `*read-eval* nil` and safe readers for every layer and patch. Expose
  provenance layers, dumps, default dumps, and schema rather than hiding
  composition.
- Model default runtime capabilities as bundle names
  (`:builtin-tools`, `:workspace-instructions`, `:orchestration`, `:mcp`,
  `:lsp`) in runtime config (`:bundles`/`:disabled-bundles`), gating tool
  registration, workspace instruction loading, orchestration/skill/workflow/
  subagent assembly, and MCP/LSP managers without adding capability knowledge
  to the kernel. Reports/diagnostics list enabled/disabled definitions and
  unknown names fail validation.
- Implement a local file-based `plugin-store` in
  `src/management/plugins.lisp` (primary directory plus discovery extras):
  transactional directory copy for `plugin-add`, manifest writing for existing
  ASDF systems, safe removal, and why/doctor/reload/restart diagnostics through
  `kernel-replace-plugin`/`kernel-register-plugin`/`kernel-start-plugin`.
  Descriptor manifests are data; loading still executes trusted plugin/ASDF
  code and transactional replacement remains the rollback authority.
- Keep reload/health explicit and manual: `runtime-reload-mcp/lsp/skills`
  remove/recreate managers and tools with rollback on startup failure,
  `runtime-reload-all` aggregates results, and `management-health-report`
  combines runtime/kernel/plugin/composition/bundle diagnostics. CLI `health`
  and `reload` render text or JSON; no watcher/daemon is introduced.
- Harden distribution with a checked-in GitHub Actions workflow mirroring
  `scripts/check.sh` and derive release manifest metadata from
  `src/kernel/version.lisp`; document install/upgrade/profile/plugin limits.

**Consequences:**

- Users can switch between `headless`/`tui`/`serve` baseline profiles, extend or
  patch them with safe overlays, dump/verify effective configuration and schema,
  and disable whole capability bundles without breaking kernel isolation.
- Local plugins can be installed, inspected, replaced, removed, and diagnosed
  from CLI, while kernel replacement transactions and tool filters remain
  authoritative.
- Plugin management stays local copy/manifest based (no package manager,
  marketplace, signature verification, or watched reload), ASDF/factory checks
  depend on the current image, reload cannot undo arbitrary plugin side effects,
  only `:context`/`:web` deep-merge, and MCP/LSP reload restarts managers
  wholesale without retiring stale prompt instruction sections. The CI workflow
  requires network Quicklisp/FiveAM setup and is not validated on hosted runners
  from this session.

## ADR-0074: External protocol adapters as local stdio translations over the control host

**Status:** Accepted (M25.1)

**Context:** M16 built a UI-neutral control host/protocol with sessions, agents,
streaming events, approvals, questions, and local auth. External editors/clients
(ACP clients, SDK/tooling clients) speak JSON-RPC 2.0 over stdio, not the
control protocol's S-expression envelopes. Implementing a second agent loop,
session store, or tool pipeline in each protocol would duplicate behavior and
weaken replay/approval/security boundaries; adding protocol details to the
kernel would violate kernel isolation.

**Decision:** Add a new `ailh-protocols` system as a translation layer:

- Implement a strict line-delimited JSON-RPC 2.0 codec, standard error mapping,
  a minimal client, and JSON/control wire conversion in `src/protocols/`; open
  no sockets and add no new runtime dependency (reuse the M13 JSON codec).
- Wrap every adapter call in `control-adapter` → `control-host-request` with
  the host's local auth token, using existing control methods and preserving
  M16 session/agent/approval/question state and error envelopes. The only
  control protocol addition is the optional `:streaming-p` parameter on
  `:agent/create` so adapters can request streaming events.
- Implement ACP as a thin stdio server over control sessions/agents:
  `session/new` creates a durable control session + streaming agent,
  `session/prompt` starts an async control run and polls the control event
  stream to emit ACP `session/update` notifications and a final stop reason,
  `session/cancel` maps to `:agent/cancel`, `session/load` resumes and replays
  text messages, and approvals bridge to `session/request_permission` →
  `:approval/decide`. Keep unsupported ACP features explicit: text prompts
  only, reject non-empty `mcpServers` (profile owns MCP configuration), record
  `cwd` without changing workspace, and answer interactive questions with an
  unsupported notice.
- Implement the SDK endpoint as generic JSON-RPC 2.0 access to the control
  protocol (`initialize`, `ping`, `shutdown`, `control/call`, and direct
  advertised control-method dispatch), with JSON-object params and snake_case
  result conversion.
- Add CLI `serve [control|acp|sdk]`: control mode keeps its explicit token
  requirement, while ACP/SDK stdio modes are local-trust adapters launched by
  the user and authenticate internally to the control host. Default `run`,
  `chat`, TUI, kernel, and runtime paths remain unchanged.

**Consequences:**

- ACP and SDK clients can drive sessions, stream assistant/tool updates, cancel
  runs, and approve/deny high-risk tools through the same control host and
  tool/permission pipeline as CLI/TUI/Emacs, without kernel changes.
- Adapters are independently testable with deterministic fake providers and
  prebuilt stdio request/response streams (`:ailh-protocols-m25`).
- Limits are explicit: stdio-only/local-trust, no optional Web Remote HTTP/SSE/
  websocket adapter yet, text-only ACP prompt content, no ACP-managed MCP
  servers or question mapping, `cwd` does not override profile workspace, and
  SDK has no HTTP/TLS or per-call external authorization.


## ADR-0075: Bounded multimodal attachments with inline base64 payloads and a shared store

**Status:** Accepted (M25.2)

**Context:** Providers increasingly accept user-side image and file content
blocks, but AILisp Harness must keep kernel isolation, bounded memory/session
growth, workspace containment, provider independence, and the existing
permission/approval/audit pipeline. Session logs and replay must also remain
deterministic and replayable without silently dropping inline attachments or
changing historical request digests for existing text-only conversations.

**Decision:** Add a bounded attachment layer and extend the existing content
model rather than creating a separate media subsystem:

- Add `ailh-attachments` (`src/session/attachments/`) with base64/digest
  helpers, PNG/JPEG/GIF/WebP media sniffing, immutable `attachment` records
  (`att-<fnv1a64>` ids, `attachment://id` locators), and a bounded
  `attachment-store` (memory or file-backed `.bytes`/`.meta` safe files;
  defaults 8 files, 2 MiB/image, 1 MiB/file, 4 MiB total; configurable via
  `:attachment-*` profile/runtime keys). Validate kind/media/limits/count/total
  and deduplicate by digest-derived id; reject kind/media conflicts on dedup.
  Store persisted metadata as safe S-expressions (`*read-eval* nil`).
- Extend `image-block`/`file-block` with an optional non-empty base64
  `:data` slot; allow ordered text/image/file blocks on user messages while
  keeping system/developer/tool block rejection. Preserve `:data` in session
  snapshots, recorded/fake providers, and request digests only when present so
  existing fixtures/digests remain stable. `attachment-to-image-block`/
  `attachment-to-file-block` embed bounded base64 by default.
- Convert user blocks in the existing provider adapters: DeepSeek emits
  `text`/`image`/`document` parts with base64 `source` when data exists else URL
  source; OpenAI-compatible emits `text`, `image_url` (data URI or URI), and
  `file` parts (data URI when inline, otherwise textual placeholder). Messages
  without blocks keep the existing plain-string wire shape.
- Wire runtime/config/tools/CLI/control without touching the kernel: runtime
  builds or accepts an injected store (`make-runtime :attachment-store`), shares
  it with `register-builtin-tools`, reports `:attachments` in effective config/
  diagnostics, and configures bounds from profile keys. Add guarded `read_image`
  (low risk, read roots, no approval, workspace containment, image validation,
  bounded ingestion) returning JSON metadata/locator through the existing tool
  pipeline. CLI `run`/`chat` accept repeatable `--image`/`--file` (workspace
  contained, bounded, `attachment.ingested` events) while preserving M22
  `--attach` UTF-8 text semantics. Control `:agent/prompt` accepts optional
  `:content-blocks` wire plists (and host helpers accept block objects).
- Keep ACP prompts text-only in M25.2 and treat inline base64 over the control
  wire as subject to the existing wire string bound; in-process CLI paths are
  not serialized through that bound.

**Consequences:**

- Users can attach bounded images/files to `run`/`chat` prompts and control
  prompts; both shipped provider adapters translate them appropriately; sessions
  and recorded providers round-trip inline data deterministically.
- Security boundaries are reused: CLI/control paths enforce workspace roots,
  `read_image` goes through executor permissions/audit/sandbox behavior, and
  attachment sizes/counts are bounded by configurable store limits.
- Trade-offs are explicit: base64 `:data` is duplicated in content blocks/
  session logs (about 4/3 inflation) in addition to the attachment store; there
  is no eviction except `attachment-store-clear`, no arbitrary media/Ocr/SVG
  support, `read_image` returns metadata/locator rather than a model-visible
  block, OpenAI file blocks without data degrade to text placeholders, ACP
  prompts remain text-only, and control wire inline payloads are size-limited.


## ADR-0076: Guarded advanced execution services and adapter seams

**Status:** Accepted (M25.3)

**Context:** Users need persistent shell/PTY sessions, programmatic code
execution, browser/computer-use automation, and git worktree workflows without
turning the harness Lisp image into an arbitrary execution host or bypassing
M20 permissions, approvals, sandboxing, audit, or M10 output capacity limits.
External browser/desktop runtimes are optional and environment-specific, so the
core must remain kernel-neutral and fail closed without them.

**Decision:** Implement advanced execution as a runtime-owned service bundle
plus built-in tools over the existing pipeline:

- Add `ailh-execution-adapters` (`src/tools/execution-adapters/`) with validated
  `terminal-config`, `run-code-config`, and `worktree-config`, executable
  discovery, and `advanced-execution` facade. No kernel changes are required;
  profiles configure `:terminal`, `:run-code`, and `:worktrees` and runtime
  injection accepts `:execution`, `:browser-adapter`, `:computer-use-adapter`.
- Implement persistent terminals in `terminal.lisp`: sessions spawn shells via
  the exported `prepare-tool-process` boundary (active permission allowlist,
  authorized working directory, sandbox wrapper) using SBCL `:pty` or pipes;
  background reader threads gather output into bounded pending buffers; sends
  wait in cancellation-aware bounded slices; closes terminate process trees and
  runtime close closes all sessions. Tools return bounded JSON summaries and
  rely on the standard output/spill pipeline for oversized results.
- Implement `run_code` as an external-process-only boundary: supported languages
  are explicit config entries (defaults: shell, external SBCL with explicit core,
  Python/Node when present; profile entries merge/override by name) with
  validated absolute executables and `{script}` argument templates. The handler
  writes a transient script under the active workspace via `write-tool-file`,
  runs the executable through `run-tool-process` (permission allowlist,
  fail-closed sandbox, clean environment, timeout/cancellation, output bounds),
  and always removes the script. No code is evaluated in the host Lisp image and
  no live tool-callback bridge is exposed.
- Define `browser-adapter` and `computer-use-adapter` protocols with
  fail-closed disabled defaults and function-backed adapters for trusted
  injection. `advanced-execution` tracks the active browser session, validates
  HTTP(S) URLs and action argument shapes, and built-in `browser`/`computer`
  tools are high-risk/approval-gated and check sandbox network policy before
  browser network actions.
- Implement `worktree-manager` for real git worktrees under a safe
  workspace-relative directory with `.`/`..`/absolute/symlink escape rejection,
  max-worktree bounds, per-agent active worktree state, and git commands routed
  through `run-tool-process`. Runtime built-ins resolve active workspace through
  the worktree manager so filesystem/image/bash/terminal/run_code follow enter/
  exit without global chdir; permissions remain rooted at the base workspace.
  The macOS Seatbelt profile explicitly allows writes to `/dev/null`, which git
  requires even under workspace-write restrictions.
- Export `prepare-tool-process`/`terminate-tool-process` from the tools boundary
  module so persistent terminal spawning reuses the exact same permission,
  working-directory, environment, and sandbox enforcement as one-shot processes.

**Consequences:**

- Persistent terminal/PTY sessions, sandboxed external code execution,
  pluggable browser/computer-use adapters, and worktree enter/exit workflows are
  available to agents/control/CLI through standard tools with permission,
  approval, sandbox, audit, timeout/cancellation, and spill projection applied.
- Everything is independently testable with fake adapters, temporary git repos,
  and deterministic shell/Lisp scripts (`:ailh-execution-adapters-m25`).
- Limits are explicit: terminals capture text without emulation and are shared
  per runtime; PTY is SBCL/POSIX-only; `run_code` has no live tool bridge and
  depends on configured external interpreters; browser/computer-use adapters
  ship disabled and require trusted injection (no bundled browser/OS driver;
  adapter code executes outside the sandbox); worktrees require git and track
  only current-runtime entries without changing git config/hooks or workspace
  instructions.

## ADR-0077: MCP advanced protocol capabilities and guarded LSP document editing

**Status:** Accepted (M25.4)

**Context:** M17 provided guarded MCP tools/resources and read-only LSP
navigation/pull diagnostics. M25.4 adds MCP prompts, resource subscriptions and
notifications, elicitation, sampling, OAuth/remote authorization, and MCP roots,
plus LSP document synchronization and format/rename/code-action editing. These
features extend existing integrations and must not alter the kernel, default TUI
path, or M17–M25.3 behavior.

**Decision:**

- Keep all M25.4 code in `ailh-integrations` (`mcp-auth.lisp`,
  `mcp-client.lisp`, `mcp-manager.lisp`, `lsp-client.lisp`, `lsp-edit.lisp`,
  `lsp-manager.lisp`) with runtime/profile wiring only for configuration,
  provider-backed sampling, diagnostics, and reload cleanup.
- Make MCP capabilities explicitly opt-in and validate every schema/payload
  boundary with typed conditions and bounded sizes. Advertise sampling only with
  `:sampling-policy :allow` plus a handler, elicitation only with
  `:elicitation-policy :ask`, and advertise roots/notifications for configured
  roots and prompt/resource capabilities. No policy silently grants access.
- Resolve MCP authorization secrets only from environment references or the
  injected credential handler; never store raw secrets in configs, effective
  config, diagnostics, or error messages. Support env bearer and OAuth
  client-credentials/refresh-token grants over HTTP with cached expiry, one
  401 retry after invalidation, and mutual exclusion with raw Authorization
  headers. Leave interactive OAuth browser/PKCE and metadata discovery out of
  scope for M25.4.
- Handle stdio server-initiated requests (`ping`, `roots/list`,
  `elicitation/create`, `sampling/createMessage`) synchronously within the
  bounded request reader and fail closed for HTTP callbacks. Elicitation maps to
  the standard execution-context question hook or an injected handler, accepts
  only flat primitive JSON schemas (max 32 properties), and declines when no
  hook/valid response exists. Sampling delegates only to a configured handler/
  provider and never exposes harness tools to MCP servers; max tokens are
  clamped per server.
- Expose MCP prompts/subscriptions/notifications as manager tools and client
  APIs using the same guarded pipeline; notification queues are bounded and
  drained only while processing messages or via explicit ping-poll (no
  background reader thread).
- Track LSP open documents in the client and synchronize `didOpen`/`didChange`/
  `didClose` with bounded UTF-8 text and monotonic versions. Parse and normalize
  `TextEdit`/`WorkspaceEdit` (UTF-16 code units, including surrogate pairs),
  reject inverted/out-of-range/overlapping edits and result sizes over 4 MiB,
  and apply edits only after `authorize-tool-path :write` plus selected-server
  workspace-root containment and document-version checks. Reject file
  create/rename/delete resource operations.
- Never apply server-initiated `workspace/applyEdit` by default. The client
  accepts an explicit per-call handler; the LSP manager supplies one only for
  the authorized code-action command path (with document resync disabled while
  the client lock is held) and otherwise replies `applied: false`. New apply
  tools are medium risk with approval and read/write roots; preview/sync tools
  are low risk without approval.
- Wire runtime/profile: new MCP profile keys (`:authorization`, `:roots`,
  `:sampling-policy`, `:sampling-max-tokens`, `:elicitation-policy`), runtime
  sampling handler construction from the provider registry with
  `:mcp-sampling-provider`/`:mcp-sampling-model`, safe effective config/schema/
  diagnostics, and reload that removes all 14 LSP tools (`lsp-tool-definitions`)
  and preserves the sampling handler.

**Consequences:**

- MCP servers can provide prompts, resource update subscriptions (best effort),
  user-in-the-loop elicitation through the question hook, opt-in provider-backed
  sampling, roots, and env/OAuth HTTP authorization; LSP servers gain document
  sync and approval-gated format/rename/code-action tools.
- Security boundaries are preserved: no raw secrets in output, no implicit
  capability advertisement or server-initiated file edits, no acceptance without
  a question hook/handler, and all side-effect LSP tools use the existing
  permission/approval/sandbox/audit/timeout/cancellation/spill pipeline.
- Known limits: HTTP server-initiated MCP requests are unsupported and fail
  closed; notifications are not asynchronously pushed; OAuth supports only
  configured token endpoints and explicit env secrets (no interactive auth-code/
  PKCE/metadata discovery/persistent token cache); elicitation supports flat
  primitive schemas only; LSP remains stdio/UTF-16 only with no push diagnostics,
  completion, or workspace file operations; high-risk LSP apply handler
  validation failures surface as `tool-outcome-unknown`.

## ADR-0078: Provider capability catalog, model routing fallback, single-user remote client, and OTLP traces/metrics

**Status:** Accepted (M25.5)

**Context:** M13/M22 exposed advisory per-model capabilities and a simple
provider registry; M16 exposed local stdio/loopback control transports; M18
exported OTLP logs only. M25.5 extends provider diagnostics, adds sequential
model fallback/routing, provides a single-user remote control client, and adds
trace/metric telemetry without changing the kernel, default TUI path, or
M19–M25.4 behavior.

**Decision:**

- Extend `model-capability` with conservative advisory flags
  (`supports-streaming-v2-p`, `supports-system-prompt-p`,
  `supports-temperature-p`, `supports-max-tokens-p`, `supports-tool-choice-p`,
  `supports-parallel-tool-calls-p`), feature queries/plists, and
  `provider-capability-catalog` reporting adapter/model features, default model,
  credential availability, and safe summary. Runtime model reports and CLI
  `model` output include the catalog; config plists normalize the new flags.
  Capabilities remain descriptive metadata, never wire guarantees.
- Implement routing as a provider composition (`routing-provider` in
  `src/llm/providers/routing.lisp`) registered under a route id in the ordinary
  provider registry. Routes are ordered non-nested targets with optional model
  overrides and advisory feature requirements (`:requires`). Fallback occurs on
  configured `:fallback-on` failure kinds for `complete`, `stream`, and
  `stream-v2` setup; mid-stream failures propagate unchanged. Missing capability
  entries make feature-gated targets ineligible (fail closed), all-ineligible or
  self/nested routes signal typed errors, attempt records are bounded to the
  last invocation, and fallback diagnostics carry only safe provider/model/
  reason metadata. Profiles accept `:model-routes` installed after providers;
  route default models derive from the first target's explicit or configured
  model.
- Add a single-user line-protocol `control-client` (`src/control/client.lisp`)
  over existing stdio-like streams or a loopback-only TCP socket
  (`127.0.0.1`/`localhost`, optional connect timeout). Client requests validate
  response envelopes and correlation; `control-client-call` maps remote `:ok nil`
  envelopes to typed `control-remote-error` carrying code/details/response;
  transport/EOF failures map to `control-client-transport-error`. CLI adds
  `serve socket [--port N]` and `remote` subcommands (ping/capabilities/
  snapshot/follow/approvals/questions/request with safe `--params-file`) and maps
  remote codes to existing exit codes. No TLS, multi-user auth, or non-loopback
  server binding is introduced.
- Extend `ailh-observability` with `telemetry.lisp` building
  deterministic OTLP JSON traces (turn spans with child model/tool step spans,
  stable synthetic IDs, parent ids, status, token attributes, timestamp-function
  or sequence-derived times) and cumulative metrics (session event/turn/step/
  tool counts and token sums; aggregation temporality cumulative) from session
  events. Trace/metric endpoints derive sibling `/v1/traces`/`/v1/metrics` paths
  from a `/v1/logs` endpoint or can be configured/validated explicitly. Exports
  are one synchronous POST per signal; CLI `export otlp --signal logs|traces|metrics` preserves the log default. No protobuf/gRPC, async retry queue,
  generic per-tool-call spans, or distributed context propagation is added.

**Consequences:**

- Operators can inspect richer capability catalogs, configure ordered
  provider/model fallback with feature gates and redacted diagnostics, drive
  loopback control servers from a typed Lisp client or CLI `remote`, and export
  session traces/metrics alongside logs.
- Everything is independently testable with fake capability providers,
  deterministic socket servers, and in-memory/mock transports
  (`:ailh-ecosystem-m25`).
- Limits remain explicit: routing is sequential/non-nested and capability checks
  are advisory; streaming fallback covers setup only; remote clients are
  single-user loopback/tunneled without TLS/multi-user auth; OTLP traces cover
  turns/steps only and exports are synchronous JSON without retry queues.

## ADR-0079: Shared model/tool IR and one-way dependency inversion

**Status:** Accepted (M26)

**Context:** RFC-0002 requires the Model Gateway and provider adapters to stay
independent of the Tool Runtime. The existing implementation defined
`tool-call`, `tool-parameter`, and `tool-definition` in
`ailh-tools`, while `ailh-llm` and `ailh-providers`
imported those symbols from tools, creating a `llm -> tools` (and
`providers -> tools`) compile-time dependency.

**Decision:**

- Add `ailh-ir` (`src/foundation/ir/`) as the shared provider-independent model/tool
  intermediate representation. It owns tool-call, tool-parameter, tool-definition
  classes/constructors/accessors plus the base `tool-error`,
  `invalid-tool-call`, `invalid-tool-parameter`, and
  `invalid-tool-definition` conditions.
- Keep execution-specific types and validation in `ailh-tools`;
  `ailh-tools` imports and re-exports the moved IR symbols so existing
  callers and public package contracts remain compatible.
- Make `ailh-llm` and `ailh-providers` depend on
  `ailh-ir` instead of `ailh-tools`; update the architecture
  dependency test to assert the direct system graph.

**Consequences:**

- Model Gateway and concrete providers no longer depend on tool execution or
  sandbox/permission code; the dependency graph is strictly one-way.
- Existing packages and tests using `ailh-tools` symbols continue to
  work through re-exports; future shared model IR moves (messages/content blocks)
  can follow the same compatibility pattern.
- The shared IR remains deliberately small and free of kernel-agent/session
  coupling; tool execution semantics stay in `ailh-tools`.

## ADR-0080: Shared JSON codec/conversion and transport/RPC/HTTP/process foundation

**Status:** Accepted (M27)

**Context:** The M26 gap analysis found JSON parsing/encoding in
`ailh-providers`, JSON value/schema conversion duplicated in
`ailh-integrations` and `ailh-protocols`, generic JSON-RPC
message/client logic in protocols, line and Content-Length framing in
integrations, and separate curl invocation/escaping/termination code in
providers and builtins. RFC-0002 and RFC-0003 require provider adapters to use
a transport abstraction independent of the selected HTTP implementation and
require shared, bounded runtime infrastructure.

**Decision:**

- Add `ailh-json` (`src/foundation/json/`) as the shared low-level JSON system. It
  owns the `json-object`/`json-array` model, parser/encoder, key/value
  conversion, schema normalization, and bounded JSON Schema subset validation
  with `json-error`/`invalid-json`/`json-schema-error` conditions derived from
  `harness-error`. Providers, protocols, integrations, builtins, CLI, and
  observability import JSON symbols from this system; providers re-export the
  former public compatibility symbols.
- Add `ailh-transport` (`src/foundation/transport/`) depending only on
  `ailh` and `ailh-json`. It owns JSON-RPC 2.0 conditions,
  message parsing/building, wire conversion, line-delimited message
  read/write, and the minimal JSON-RPC client; line and Content-Length framing;
  `transport-process` launch/framing/close with deadline, cancellation
  predicate, bounded frames, stderr capture, and process-tree termination; and
  the generic `http-request`/`http-response`/`http-transport` plus curl
  buffered/streaming transport with stdin-config secret isolation, bounded
  headers/lines, timeout/cancellation cleanup, and cancellation via the generic
  `transport-cancellation-requested-p`.
- Protocols import and re-export the shared JSON-RPC API while keeping
  protocol-specific condition mapping (`protocol-control-error`). Integrations
  adapt shared transport/process conditions to `integration-*`/`mcp-*`/`lsp-*`
  conditions and keep MCP/LSP correlation logic. Providers re-export shared HTTP
  symbols and own the `invalid-provider-config`-mapping `make-http-request`
  wrapper; provider error mapping uses `transport-error-reason`. Built-in web
  fetch uses the shared curl transport and enforces policy, redirects, and
  response bounds on its stream. OTLP and provider HTTP use the same shared
  transport. Agent cancellation tokens specialize
  `transport-cancellation-requested-p`.
- System dependencies remain one-way: `kernel ← json ← transport`,
  `kernel ← ir ← tools`, `providers → ir/json/transport/llm`,
  `protocols → transport/control`, `observability → transport`; neither JSON nor
  transport depends on provider/tool/integration code. Architecture and JSON/
  transport suites cover the boundaries and shared behavior.

**Consequences:**

- HTTP, JSON, JSON-RPC, and subprocess framing no longer have separate
  implementations across provider, web, protocol, and integration paths;
  secrets continue to pass only through private config files, and existing
  provider/protocol error semantics remain compatible through re-exports and
  adapters.
- MCP/LSP still own their protocol-specific request correlation/validation
  rules; the control protocol remains its own line-delimited S-expression
  transport; the guarded tool sandbox process runner retains its
  permission/sandbox-specific policy wrapper. The shared process tree cleanup
  is best-effort and uses `/bin/ps`; HTTP remains curl-subprocess based with no
  persistent connection pool or asynchronous HTTP client.

## ADR-0081: Declarative configuration schema registry and unified validation

**Status:** Accepted (M28)

**Context:** Profile composition, runtime assembly, concrete providers, built-in
web policy, execution configs, attachment storage, MCP/LSP configuration, and
CLI profile loading each carried their own key lists, duplicate-key/keyword
checks, bounds checks, defaults, and schema dumps. RFC-0003 requires
configuration to be explicit, validated, redaction-safe, and testable, while
the M28 roadmap requires `--dump-config-schema`, profile loading, runtime
assembly, and effective diagnostics to derive from one schema.

**Decision:**

- Add `ailh-config` (`src/foundation/config/`) depending only on the kernel. It
  provides `config-field`, `config-domain`, `config-schema-registry`,
  domain registration with `:extends` inheritance, field metadata (key, type,
  type label, default/supplied-p, description, required/secret/
  secret-reference/control flags, choices, bounds, element/child/item domains,
  normalizer, validator, allow-nil), and conditions `config-error`,
  `invalid-config-domain`, `invalid-config-field`, and
  `invalid-configuration`.
- `validate-config-keys` / `validate-config-plist` validate shape, keyword and
  duplicate keys, unknown keys, control-key policy, required fields, type
  bounds, enum choices, nested child/item domains, and built-in normalizers
  (`:keyword`, `:boolean`, `:domain-list`, `:http-url`, `:env-var-name`,
  `:safe-relative-directory`, `:path-or-path-list`) or function normalizers.
  Callers supply an error function so existing subsystem condition classes
  and messages remain compatible. `normalize-config-plist`,
  `config-effective-values`, `config-default-value`, and schema dump helpers
  provide normalized/effective values and safe printable schema metadata.
- `default-config-schema-registry` registers canonical domains:
  `:runtime-context`, `:time-context`, `:web`, `:terminal`, `:run-code`,
  `:run-code-language`, `:worktree`, `:attachment`, `:mcp-authorization`,
  `:mcp-server`, `:lsp-server`, `:runtime`, `:profile-management`,
  `:profile-control`, `:profile`, `:provider`, `:model-capability`,
  `:model-route-target`, and `:model-route`.
- Wire consumers to the registry: provider/capability/route validation and key
  lists; web constructor normalization; terminal/run-code/worktree constructors
  and key lists; MCP authorization/server and LSP server constructors plus
  runtime MCP/LSP/web/terminal/run-code/worktree/context validation; attachment
  store validation and default constants; management profile validation and
  `profile-config-schema`; runtime `runtime-config-schema` generation; CLI
  profile key validation. Remove the superseded local key lists and basic
  validators from those modules. `profile-config-schema` includes schema
  version/domain names, and `--dump-config-schema` derives profile/runtime
  sections from the registry.
- Document precedence in [configuration.md](configuration.md): schema defaults,
  shipped composition layer, `:extends` parent chain, current profile,
  profile `:patches`, CLI `--patch`; `:context`/`:web` key-wise merge; bundle
  enable/disable semantics; explicit CLI/config injection overrides;
  environment-backed secret references and credential-provider precedence; raw
  secret rejection and redaction.

**Consequences:**

- Configuration schema/defaults/type checks are defined once and reused for
  validation, effective-value dumps, and CLI schema inspection; existing
  profile v2 files and public error conditions remain compatible. Schema
  objects are constructed per call with no global mutable registry state.
- Business-specific invariants (filesystem containment, executable existence,
  cross-field rules such as Tavily requiring endpoint+env, MCP stdio/HTTP
  conflict checks, provider kind-specific options) remain in subsystem
  constructors as domain normalizers/validators after generic schema checks.
- There is still no implicit environment-variable override layer for arbitrary
  profile scalars; environment variables act through declared secret references
  and explicit CLI/runtime options. MCP/LSP protocol-specific validation and
  client correlation behavior are unchanged. Schema versioning is a single
  integer (`1`) with no migration engine yet.

## ADR-0082: Event registry, versioned payload codecs, and injectable platform primitives

**Status:** Accepted (M30)

**Context:** Session event serialization, model/projection logic, telemetry
mapping, control hook mapping, and NDJSON envelope construction each contained
manual event-type branches. Concurrently, clock/timeout/lock/atomic/process and
sleep calls were scattered across core modules with direct `sb-thread`,
`sb-ext:with-timeout`, `sb-posix`, `get-internal-real-time`, `get-universal-time`,
and `sleep` calls, preventing deterministic tests and coupling core code to one
implementation. RFC-0009 requires payload versioning and upcasting while
preserving readability of older session logs.

**Decision:**

- Add the standalone `ailh-platform` system (`src/kernel/platform/`, no ASDF
  dependencies) as the lowest-level runtime abstraction. It defines
  `clock`/deadline/sleeper protocol, thread-safe cancellation tokens,
  priority-independent locks and atomics, `platform-scheduler` workers with a
  manual FIFO fixture, process kill/alive operations, and file sync/directory/
  metadata operations. `native-platform` implements these with SBCL/POSIX
  primitives; `fake-platform` provides a deterministic clock, recorded sleeps,
  synchronous workers, and an injectable timeout hook. `*current-platform*` is
  dynamically bindable through `with-platform`; the main system depends on
  platform and core modules use platform wrappers rather than SBCL-specific
  forms. HTTP/control socket syscalls remain implementation-specific, but
  locks, workers, timeouts, deadlines, sleeps, process signaling, and file sync
  go through platform primitives.
- Add `ailh-event-registry` (`src/foundation/event-registry/`) for declarative
  event type descriptors with keyword type, current version, optional class
  metadata, encoder/decoder functions, ordered upcasters, and metadata plists.
  Decoding defaults missing envelope versions to 1, rejects future or invalid
  versions, and applies registered upcasters in version order. Consumer
  handlers are registered by `(kind, type, name)` with priority ordering,
  replacement, and `:default` fallback (`:projection`, `:telemetry`, `:control`,
  `:ndjson`); core paths accept or dynamically bind a registry for overrides.
- Session serialization registers all 23 built-in event types through
  `register-event-type` and dispatches payload encode/decode through the
  registry. Version 1 remains implicit in encoded envelopes so existing
  canonical fixtures and logs stay byte-compatible; non-1 versions emit
  `:version` and decode through upcasters. Session tool/token/compaction
  projections, agent model-message projection, observability summary/metrics/
  span mappings, control live-hook mappings, and CLI NDJSON envelopes are
  registered handlers instead of manual per-type branches.
- Tests add `:ailh-platform` deterministic clock/deadline/sleeper/scheduler/
  lock/atomic/cancellation/native-worker coverage, `:ailh-event-registry`
  descriptor/upcaster/dispatch/override coverage, and architecture checks that
  platform is dependency-free and core source outside `src/kernel/platform/` contains
  no `sb-thread`, `sb-posix`, `sb-ext:with-timeout`, `get-internal-real-time`,
  `get-universal-time`, or `(sleep ...)` call sites.

**Consequences:**

- Adding an event requires one event class/constructor definition plus one
  descriptor registration; adding consumer behavior requires only registering
  a handler. Old logs without `:version` remain readable and v1 encoding is
  unchanged; payload upcasting is explicit and testable.
- Tests can inject a fake clock/platform and manual scheduler to verify wait,
  timeout, deadline, and cancellation decisions without real sleeps or SBCL
  call sites. Native behavior remains the default with no user-facing CLI or
  profile change.
- The platform scheduler is an in-process worker launcher, not a durable
  distributed scheduler; fake timeouts do not preempt arbitrary code (tests
  supply an explicit timeout hook). Control/transport TCP socket I/O and
  subprocess spawning still use SBCL APIs outside platform. Event handlers
  register into the default registry at load time; fresh registries can be used
  directly or via dynamic binding, but there is no persistent registry
  configuration file or automatic handler migration between versions.

## ADR-0083: Application service facade and control/CLI decomposition

**Status:** Accepted (M29)

**Context:** `control-host` had grown to own session, approval/question,
agent/run, orchestration, diagnostics, and protocol dispatch in one file, while
the CLI mixed profile loading, argument parsing, command handlers, rendering,
runtime/management/observability calls, and process-global `*cli-*` dynamic
state. Protocols and embedders depended on the concrete control host, large MCP,
LSP, orchestration, and agent-loop files mixed transport, catalog, runtime, and
loop concerns, and future transports could not share a stable application
boundary.

**Decision:**

- Introduce the `ailh-services` system under `src/services/`. Move the
  safe headless profile loader and CLI attachment policy there (CLI imports and
  re-exports the same symbols so existing package APIs remain compatible). Add
  `application-service` with component objects for session, agent,
  approval/question, orchestration, management, diagnostics, event, transport,
  and export services. The facade wraps a control host, optional profile, and
  runtime and exposes `application-service-*` delegates for control, plugin
  store, health, report, context, reload, and OTLP export operations.
  `make-application-service`, `make-profile-application-service`, and
  `ensure-application-service` provide service/profile/host coercion, and
  `resolve-service-profile` preserves owned-runtime tracking semantics.
- Split `src/control/host.lisp` into a core host model/event/capability file
  plus domain files (`host-*.lisp`) under `src/control/` in the same package:
  session, approval, agent, orchestration, management, diagnostics, and
  protocol dispatch. Public control symbols and behavior are unchanged.
- Split the CLI monolith into `context.lisp` (explicit `cli-context` and
  `cli-session` classes replacing all `*cli-*` dynamic variables),
  `parser.lisp`, `render.lisp`, `session-handlers.lisp`,
  `agent-handlers.lisp`, `management-handlers.lisp`,
  `transport-handlers.lisp`, and a smaller `cli.lisp` dispatcher/entry point.
  CLI handlers use application service wrappers and the CLI system no longer
  declares dependencies on runtime, management, observability, providers, or
  attachments. `run-cli` constructs the context per invocation and closes owned
  runtimes through `close-service-runtimes`.
- Extend protocol adapters (`make-control-adapter`, `make-sdk-server`,
  `make-acp-server`) to accept `:service` as well as `:host`; control requests,
  follow, and cursor reads use the application service facade, while protocol
  packages retain host-based callers for compatibility.
- Split large modules along domain boundaries while keeping package symbols and
  load order in ASDF: MCP config/client/features, LSP config/features, workflow
  definition/run, orchestration product runtime/tools, and agent loop
  steps/loop.

**Consequences:**

- CLI, TUI, ACP, SDK, remote clients, and embedders can share one service facade
  without reaching into runtime/management/observability internals; CLI state
  is explicit and safe for concurrent or nested invocations. Existing public
  CLI symbols and control/protocol `:host` signatures remain compatible.
- The application service is an in-process facade, not a remote service or
  process boundary; protocol adapters still translate wire requests and apply
  auth through the control host. Some CLI formatting/help text and control
  service files remain large but are domain-scoped; MCP/LSP client splits keep
  files under 1000 lines without changing their wire behavior.


## ADR-0084: Model gateway, telemetry correlation, and observability instrumentation

**Status:** Accepted (M31)

**Context:** Model invocation logic, retry/fallback behavior, capability
metadata, and provider introspection were split between `ailh-llm` and
`ailh-providers`, with routing configuration compiled into the provider
package. Requests lacked a structured lifecycle/accounting object, cost/token
attribution was only available through ad-hoc provider details, and trace/span/
correlation context could not flow from agents through tools, MCP/LSP, execution,
and session events. OTLP export derived synthetic spans from session events
rather than collecting generic runtime instrumentation, coupling observability
to the session-log format.

**Decision:**

- Add the standalone `ailh-telemetry` system (`src/foundation/telemetry/`) before
  `llm` and other runtime subsystems. It provides validated
  `telemetry-context` correlation IDs with child/override propagation,
  `telemetry-span`/`telemetry-metric`/`telemetry-log` records, a
  thread-safe bounded `telemetry-collector` (drop counters, health, flush,
  shutdown), generic exporter methods (`initialize-telemetry-exporter`,
  `export-telemetry-spans/metrics/logs`, health/dispose), and dynamically
  bindable `*telemetry-context*`/`*telemetry-collector*` helpers. The system
  depends only on the main system and platform so it cannot create cycles with
  llm, tools, agent, session, or providers.
- Move model capability metadata, provider introspection generics, and
  routing/fallback policy from `ailh-providers` into `ailh-llm`
  (`src/llm/model-capability.lisp`, `src/llm/routing.lisp`); providers import
  and re-export the same symbols for compatibility, keeping concrete HTTP/SSE
  adapters thin.
- Introduce `model-gateway` and `model-request-context` in
  `ailh-llm` with normalized ordered middleware (`model-middleware`,
  function adapters), default request-deadline validation, token budgets, and
  telemetry metadata middleware. Gateway completion/streaming resolves the
  provider, validates advisory model capabilities (feature support, context
  window, max output), runs the middleware chain, delegates retries to
  `CALL-WITH-RETRY`, reuses routing/fallback semantics for route providers,
  accounts provider/estimated usage, computes optional user-configured pricing
  cost, and exposes model request/attempt spans plus token/cost/stream metrics.
  Existing `complete-*`/`stream-*` context helpers route through the gateway
  and preserve previous cancellation, retry, and streaming semantics.
- Propagate correlation through instrumentation: agent runs establish a root
  telemetry context and record run/turn/model-step/tool-step spans and metrics;
  tool execution records `tool.execute` spans and `tool.executions` metrics;
  MCP and LSP requests record request spans; execution facades (browser,
  computer, terminal, worktree, run_code) record execution spans/metrics;
  runtime installs a model gateway in its context and MCP sampling uses the
  gateway-backed helpers. `session-event` gains optional trace/span/
  correlation slots stamped on append from the current telemetry context; the
  encoded session envelope emits these keys only when non-nil, preserving v1
  fixture bytes and decode compatibility.
- Keep OTLP optional and provider-transport-independent: existing session-log
  OTLP logs/traces/metrics APIs remain unchanged, and
  `src/observability/telemetry-bridge.lisp` adds an
  `otlp-telemetry-exporter` implementing the generic telemetry exporter
  protocol over the shared HTTP transport for collected spans, metrics, and
  logs. Observability gains only a `ailh-telemetry` dependency; no
  provider transport dependency is added.
- Add `:ailh-m31` (272 checks) covering telemetry context/collector/
  exporter behavior, gateway middleware/lifecycle/capability/budget/retry/
  fallback/accounting/pricing/streaming, agent/session/tool/MCP/LSP/execution
  propagation, runtime gateway installation, and the optional OTLP bridge, plus
  architecture dependency checks for telemetry/gateway boundaries.

**Consequences:**

- Every model call through context helpers, runtime agents, MCP sampling, or
  routing providers has structured request context, accounting, metrics, and
  trace correlation; provider adapters remain focused on wire transport.
- Existing provider, streaming, routing, and session-log behavior stays
  compatible. Session events created outside a telemetry context keep nil
  correlation fields and identical v1 encoding; legacy logs decode unchanged.
- Collector buffers are bounded and retained for inspection/flush; flush
  exports current buffers without clearing them (callers can clear explicitly
  or rely on shutdown), and OTLP bridge exports are synchronous through the
  existing HTTP transport with no background queue/retry daemon. Capability
  metadata remains advisory when a provider reports no entry, pricing is a
  user-configured estimate rather than provider billing, and pre-dispatch
  stream cancellation remains enforced by stream guards rather than middleware
  to preserve existing stream-creation semantics.

## ADR-0085: Unified execution backend protocol and explicit Security Manager

**Status:** Accepted (M32)

**Context:** Tool execution, terminal sessions, browser/computer-use adapters,
worktrees, `run_code`, and subprocess launching each performed authorization
and execution in their own modules. Permissions and approval gates were tool
pipeline-specific, while execution facades called adapters or process helpers
directly; there was no single policy-decision interface, no common request/
result contract for execution backends, and no way for a backend to prove or
enforce that a caller was authorized. Adding future remote/container workers
would have required duplicating policy and lifecycle logic.

**Decision:**

- Add `ailh-security` before `tools`/`execution` and depending only on
  the main system and platform. It provides `security-principal`,
  `security-request`, `policy-decision` (`:allow`, `:deny`,
  `:require-approval`, `:allow-with-constraints` with reason, matched rules,
  obligations, approval flag, audit level), `security-policy`, and a
  thread-safe `security-manager`. `evaluate-policy` combines baseline
  restrictions and prioritized policies using restrictive precedence, merging
  matched rules/obligations; `combine-policy-decisions`,
  `explain-policy-decision`, policy registration/removal/lookup, and context
  injection are public.
- Add `ailh-execution-core` depending on the main system, platform,
  and security. It defines `execution-profile` (isolation levels, allowed
  operations, filesystem/network/process/resource/secret/audit policy slots and
  default profiles), `execution-request`, `execution-result`,
  `execution-backend` lifecycle/operation generics, and a
  `function-execution-backend` adapter. `execute :around` enforces an allowed
  security decision, profile operation allowance, backend operation support,
  running status, and availability before any backend primary method runs, so
  backends cannot authorize themselves. `execution-service` registers
  backends, selects and auto-starts them, evaluates/combines security decisions
  against the service manager (restrictive decisions fail closed), provides
  health/close lifecycle, and installs through the kernel context.
- Add `ailh-tools` dependencies on security and execution-core.
  `tool-executor`/`tool-execution-context` carry explicit security-manager,
  security-decision, and execution-service fields; `security-policy-denied`
  subclasses `tool-permission-denied` with the decision attached. The tool
  pipeline evaluates `:tool-call` policy decisions after pre-execute hooks and
  before guards/sandbox/approval without changing observer event ordering;
  `:require-approval` decisions use the existing approval hook flow.
  `authorize-tool-operation` is shared by filesystem/process/web boundaries,
  and a function-backed `:local-process` execution backend runs prepared
  processes through `run-tool-process`/`execute-with-service`.
- Migrate `ailh-execution-adapters` onto the shared service with registered
  `:terminal`, `:browser`, `:computer`, `:worktree`, and `:local-process`
  backends. Facade functions keep existing telemetry spans/metrics and public
  signatures (adding optional execution-context/security arguments where
  needed), evaluate policies before routing, and unwrap execution results.
  Runtime creates/accepts both manager and service, passes them to execution
  and the tool executor, installs them in context, exposes their health in
  diagnostics/effective configuration, and disposes the service on close.
- Add `:ailh-m32` (250 checks) and M32 architecture boundary checks
  covering security policy model/precedence/context, execution profiles/
  requests/results/backend lifecycle/fail-closed authorization, service routing/
  health/close, tool/process/network security integration, runtime wiring and
  backend execution; existing guarded-tool/security/execution tests remain
  compatible.

**Consequences:**

- Every built-in execution path now goes through one Security Manager policy
  decision and one execution backend protocol, enabling future container/remote
  backends without duplicating policy logic. Denied or approval-requiring
  decisions fail closed in both the pipeline and execution service.
- Existing permissions, sandbox backends, approval hooks, telemetry spans/
  metrics, tool conditions, and execution result shapes stay compatible;
  in-process tool handlers still run with host Lisp privileges, and the OS
  sandbox remains a separate best-effort defense layer.
- Policies are synchronous in-process callbacks without persistent storage or
  decision provenance; obligations are enforced where implemented (process
  timeout/output bounds) and otherwise recorded for callers/backends.

## ADR-0086: Persistence protocols, checkpoints, recovery, and runtime leases

**Status:** Accepted (M33)

**Context:** Session logs already preserved agent events and supported
file/memory replay, while tasks, workflows, and approvals were projected from
extension events and control-host state. There was no common state repository,
event store, checkpoint/definition snapshot store, outbox/inbox, idempotency
record, side-effect reconciliation, or startup recovery manager, and a runtime
restart could leave unfinished runs, tasks, workflows, or approvals without an
explicit recovery decision or lease ownership boundary.

**Decision:**

- Add `ailh-persistence` depending only on the main system, platform,
  agent, and session (no control/runtime/orchestration dependency). It defines
  `persistent-entity`/`persistent-record`, `state-repository` with
  optimistic concurrency (`expected-version`, version transitions, filters,
  list/delete/restore), and memory/file S-expression implementations with
  `call-with-transaction` and `persist-state`.
- Define `persistent-event` and `event-store` generics (`append-event`,
  `get-event`, `query-events`, `get-event-position`, `replay-events`,
  `verify-event-chain`) with per-aggregate contiguous sequences, event-id and
  idempotency-key deduplication, query/replay filters, and chain verification.
  `memory-event-store` provides the reference implementation.
  `session-event-store` adapts an existing `session-backend` by writing
  standard `:persistence-event` extension events with source `"persistence"`
  and opening handles with recovery disabled, so existing session formats,
  readers, and replay stay compatible; unsafe aggregate ids map deterministically
  to safe session ids.
- Define checkpoints (`agent-checkpoint` with payload hash, schema/runtime
  versions, definition snapshot reference, status and invalidation) and
  immutable definition snapshots (`definition-snapshot` with content hash,
  normalized content, dependencies, and conflict detection) with memory/file
  stores, validation, latest/restore/invalidate operations, and fallback to
  previous valid checkpoints when the latest is invalid or references a missing
  definition snapshot.
- Define transactional outbox/inbox, idempotency records (`idempotency-begin`,
  `complete`, `fail`, `call-with-idempotency` with result replay, hash conflict,
  running/unknown suppression, failure retry, and expiration), reconciliation
  records, and evidence-based decisions. `persistence-service` bundles the
  stores and provides `commit-state-transition` with optimistic state write,
  event append, outbox enqueue, and rollback on failure.
- Define recovery policy, candidates/results, runtime leases with owner/epoch/
  expiration and fencing (`acquire`, `renew`, `release`, `runtime-lease-valid-p`),
  and a `recovery-manager` that scans session logs, event stores, and state
  repositories for unfinished agent runs, tasks, workflows, and approvals;
  selects/restores checkpoints; records attempts and recovery events; and
  performs recovery without re-executing uncertain tool side effects (synthetic
  unknown tool results/closers are appended by session recovery, and side
  effects are tracked for reconciliation). `run-recovery-cycle`/`recovery-status`
  expose full-cycle reports/status, and `application-service-recovery` wires
  startup recovery over the application service's session backend.
- Add `:ailh-m33` (337 checks) and M33 architecture boundary checks;
  document the optional relational/SQLite/PostgreSQL backend plan in
  [persistence-backends.md](./persistence-backends.md) without making any
  database dependency mandatory.

**Consequences:**

- Unfinished work is identified and classified after restart with explicit
  checkpoint/retry/reconcile/manual decisions, lease epoch fencing, and
  recovery audit events; session event logs remain compatible with existing
  formats, projections, and replay.
- Memory stores are process-local by design; file stores cover state
  repositories, checkpoints, and definition snapshots with portable
  S-expressions, while outbox/inbox/idempotency/reconciliation/lease stores are
  currently in-memory only. Lease fencing is cooperative within the runtime and
  does not provide cross-process mutual exclusion for file session writers.
- Recovery never re-executes an uncertain side effect automatically; it marks
  the run for reconciliation or retry according to evidence/policy. Checkpoints
  restore the caller-supplied payload plist, not a full Lisp/OS image.
- Relational backends remain an implementation plan/seam; no live SQLite or
  PostgreSQL driver is required for default local runs or CI.


## ADR-0087: Agent runtime manager and plugin lifecycle completion

**Status:** Accepted (M34)

**Context:** `ailh-agent` already provided an event-sourced agent loop,
pause-independent cancellation, hooks, and run state, while orchestration and
runtime assembled agents directly. Agent definitions, live instances, and runs
were not separate immutable/versioned records, runs had no manager-level
checkpoint/resume/recovery seam over persistence, and middleware/scheduler
ordering was implicit. Plugin manifests carried basic metadata but lacked
schema/version compatibility and bundle validation, explicit lifecycle
operations beyond start/stop, and versioned service contracts. Runtime also
constructed prompt/content/attachment/security/execution/tool/model-gateway/
agent-manager objects with hardwired code, so plugin/service providers could
not replace them.

**Decision:**

- Extend `ailh-agent` with `agent-paused`, a `pause-check` slot/setter
  invoked at turn boundaries (checkpoint function receives `:pause`), run-state
  `turn-limit`, `:paused` phase, and `:initial-turn` loop/resume support.
- Add `ailh-agent-lifecycle` depending only on main, platform, IR, LLM,
  agent, session, and persistence. It defines immutable/versioned
  `agent-definition` records with normalized content/data serialization,
  content hashes, and snapshot IDs; `agent-registry` definition discovery
  (latest per id, capability/task filters); `agent-instance` and `agent-run`
  records with explicit transition tables, history, and data round-trips.
- Add `agent-middleware` normalization/ordering (order, name, original index)
  and deterministic `run-agent-middleware-chain`; define `agent-scheduler`
  generics plus a synchronous reference scheduler and `run-with-agent-scheduler`.
  Add `agent-manager` tying registry, persistence service, scheduler,
  middleware, and agent builder together. It persists definition snapshots,
  state records, and run events, exposes create/initialize/run/pause/resume/
  checkpoint/recover operations, and restores definition snapshots during
  recovery. Run checkpoints store portable message plists, next-turn, and
  remaining-turns alongside the definition snapshot ID; pause/resume continues
  from that payload through the agent loop's `:initial-turn` seam.
- Complete kernel plugin lifecycle: descriptors gain manifest schema/runtime
  min/max version validation, dependency version requirements, service
  contracts, compatibility and bundle reports, and loading gates. Add
  `plugin-resolve`, `plugin-install-resources`, `plugin-dispose`, `plugin-health`,
  `plugin-migrate`, and `plugin-upgrade-instance` generics with default
  implementations; kernel operations resolve/install/dispose/health-check/
  upgrade plugins, where upgrade requires a higher version, runs migration
  before transactional replacement, and preserves the old plugin on migration
  failure. Service definitions carry dotted numeric contract versions.
  Management plugin store serialization, why/doctor diagnostics, and
  `plugin-store-upgrade` expose the new metadata/operations.
- Add a runtime capability registry and `runtime-capability-plugin` in
  `ailh-runtime`. Capabilities are registered with versioned contracts
  and context-injected factories/values; capability plugins register on
  start, unregister on stop, and report health. `register-default-runtime-capabilities` provides defaults for prompt registry, content/attachment
  stores, security manager, execution service/execution, tool registry/executor,
  model gateway, and agent manager. `make-runtime` builds/resolves these through
  the registry (accepting custom registry/manager/persistence service), updates
  the build context with effective M32 security/execution objects, and exposes
  capabilities/agent-manager in effective configuration and diagnostics.
- Add `:ailh-m34` (203 checks) and M34 architecture boundary checks
  (74 checks) covering definitions/registry/middleware/scheduler, run pause/
  resume/checkpoint/recovery, plugin manifest/compatibility/lifecycle/upgrade,
  and runtime capability provider registration/wiring.

**Consequences:**

- Agent definitions are immutable, versioned, hash-verified records separate
  from live instance and run state; runs can be paused, checkpointed, restored
  after a restart, and resumed from their persisted message/turn boundary.
- Plugin lifecycle operations are explicit generic functions with compatibility
  and migration seams, while existing plugins remain compatible through default
  methods and existing manifest keys. Upgrade is transactional but migration
  callbacks are trusted in-process Lisp code.
- Runtime subsystems are resolved through a version-checked capability registry
  and can be replaced by plugins/providers without editing runtime assembly;
  existing explicit runtime arguments still take precedence where supplied.
- Scope limits: middleware and scheduler reference implementations are
  synchronous/in-process; pause checks occur at turn boundaries; checkpoints
  restore message/turn payloads and definition snapshots, not arbitrary Lisp/OS
  images; run/instance history and capability registries are process-local;
  bundle validation checks manifest/ASDF metadata without cryptographic
  signatures; remote capability discovery and distributed scheduling remain
  future work.


## ADR-0088: Explicit orchestration modules, hierarchical budgets, and versioned workflow graphs

**Status:** Accepted (M35)

**Context:** Orchestration capability had grown across task, planning,
workflow, subagent, product-runtime, and product-tools files. Agents had no
versioned dispatch registry, messages and handoffs had no explicit protocol or
transition model, budgets only existed as per-subagent tool-call counters,
scheduling was an implicit ready-task query, supervisor/supervision state was
not durable, and workflows were sequential only. M35 required explicit,
async-safe, recoverable orchestration and workflow APIs while keeping the
existing sequential workflow APIs and M23 product tool behavior compatible.

**Decision:**

- Decompose orchestration into focused modules:
  - `budget.lisp`: `orchestration-budget` with thread-safe resource limits
    (`:turns`, `:tool-calls`, `:tokens`), timeout/deadline inheritance,
    ancestor-propagated usage, `charge-budget`/`check-budget`, and portable
    snapshots.
  - `agent-registry.lisp`: immutable versioned `agent-descriptor` records
    (capabilities, supported tasks, provider/model/tool hints, content hash)
    and a thread-safe registry with latest-version lookup and capability/task
    discovery.
  - `message.lisp`: `orchestration-message` protocol record plus
    `message-router` publish/subscribe with recipient/sender/kind patterns,
    bounded history, sequence/timestamp stamping, and per-handler error
    isolation.
  - `handoff.lisp`: immutable `delegation-context` depth chains with
    `delegation-depth-exceeded`, `handoff-request` state machine
    (`:requested`/`:accepted`/`:rejected`/`:completed`/`:failed`/`:cancelled`),
    descriptor-routed `request-handoff`, and durable handoff projection.
  - `scheduler.lisp`: `orchestration-scheduler` ready-task planning with
    FIFO/priority policy, bounded concurrency (parallel callbacks via platform
    threads when available), task-status updates, and wave/task-graph runners.
  - `supervisor.lisp`: `supervisor`/`supervisor-child` with delegation
    depth limits, child budgets, cancellation tokens, durable child lifecycle
    events, child execution, recursive cancellation propagation, projection,
    and recovery/restore.
  - `coordinator.lisp`: `orchestration-coordinator` tying task store,
    descriptor registry, scheduler, message router, supervisor, root budget,
    and handoffs together; descriptor dispatch creates handoffs; task and root
    cancellation propagate through dependent tasks, handoffs, and supervisor
    children.
  - `projection.lisp` and focused `product-*-tools.lisp` modules move durable
    projection functions out of `product-runtime.lisp` and split M23 model tool
    wrappers into planning/subagent/workflow/job-task modules.
- Introduce versioned workflow graphs alongside (not replacing) the existing
  sequential `workflow` API:
  - `workflow-activity` supports `:agent`, `:handler`, `:timer`, `:signal`,
    and `:approval` kinds with DAG dependencies, branch conditions, output
    parsers, retry attempts/delay/predicate, timeout, compensation hooks, and
    skill/turn metadata.
  - `workflow-version` validates unique activities, known dependencies, and
    cycles (`workflow-activity-cycle`), computes a content hash, and pins
    identity/version/hash in a multi-version registry.
  - Execution in `workflow-version-activity.lisp`/`workflow-version-run.lisp`
    propagates skips through branches, runs ready activities in parallel when
    enabled, enforces attempt retries, platform timeouts, activity/run budgets,
    cancellation, and reverse-order compensation on failure/cancel/budget/
    denial.
  - Durable events (`:workflow-version`) record run/activity/retry/waiting/
    compensation/approval/signal events and support `project-workflow-version-runs`; timer activities wait until `:now` reaches `:due-at`, signal
    activities wait for `workflow-version-signal`, and approval activities wait
    for `workflow-version-decide` or an approval hook. Resuming rejects a
    workflow whose version/hash differs from the pinned run definition
    (`workflow-version-mismatch`).
- Add `:ailh-m35` (339 checks) and M35 architecture boundaries (107
  checks), including orchestration dependency restrictions and module-size
  checks; existing orchestration and M23 suites remain compatible.

**Consequences:**

- Orchestration components can be used independently or composed through the
  coordinator/supervisor APIs; budgets and cancellation propagate explicitly,
  and task/supervisor/handoff/workflow state is observable and recoverable from
  session event logs.
- Workflow control flow is additive: sequential workflows keep their API and
  behavior, while DAG/branch/parallel/retry/timeout/compensation/approval/timer/
  signal behavior is opt-in through versioned workflow definitions.
- Scope limits: orchestration state, scheduler history, message router history,
  supervisor/coordinator registries, and active cancellation are process-local
  unless recorded in the session log; parallel scheduling/workflow execution
  uses in-process platform threads with deterministic result ordering;
  budgets count declared orchestration resources rather than actual provider
  token billing; workflow activity/version hashes cover normalized structural
  definitions and callable presence, not function implementation bodies;
  compensation hooks run in-process and are trusted Lisp callbacks; durable
  approvals/signals/decisions are append-only extension events with latest-
  decision semantics.

## ADR-0089: Security/budget-feedback agent selection and durable collaboration projection

**Status:** Accepted (RFC-0005 follow-up)

**Context:** RFC-0005 collaboration strategies and agent groups were
process-local; agent selection used capability/role/load hints without Security
Manager decisions, and strategy execution did not consume execution usage
feedback or persist groups, blackboards, and coordination runs for recovery.

**Decision:**

- Add `selection.lisp` as the orchestration-side selection policy seam:
  `evaluate-agent-selection-security` turns agent selection into a
  `:agent-dispatch` `security-request` (agent id as resource, task/principal
  metadata included) and `authorize-agent-selection` maps non-allowed policy
  decisions to `agent-selection-denied` with the decision and denied ids.
- Add thread-safe `coordination-budget-feedback` with per-agent limits
  (`:turns`/`:tool-calls`/`:tokens`), recorded usage and load, exhaustion
  checks, and portable snapshots. Coordinator and strategies filter exhausted
  candidates, sort by load, and record policy decisions on plan assignments.
- Strategy planning clones feedback to predict load distribution across
  tasks; assignment execution pre-charges one turn, extracts normalized usage
  from result metadata (`:usage`/`:coordination-usage` or provenance), records
  feedback, and charges usage to the root budget with an all-resource pre-check
  before mutation. Budget failures produce failed results tagged
  `:budget-exceeded-p` and plan/run status `:budget-exceeded`.
- Persist collaboration state through session extension events:
  `:agent-group` events include full group snapshots; `:blackboard` events
  include artifact/board snapshots and version history; `:coordination-run`
  events record planned/dispatched/finalized phases. Add projection/restore
  APIs and include groups, blackboards, and runs in
  `project-orchestration-state`. Non-finalized runs restore as `:interrupted`
  with `:interrupted-p`/`:recoverable-p`.
- Split built-in strategy methods into `coordination-strategies.lisp` to keep
  modules under the orchestration size boundary, and allow orchestration to
  depend on `ailh-security`.

**Consequences:**

- Selection is deterministic, auditable, and fails closed on policy denial or
  exhausted feedback; budget/usage accounting is explicit and recoverable, but
  still relies on executor-supplied usage metadata rather than execution-backend
  billing, and state remains single-process (no distributed blackboard/run or
  cross-process lease).
- Existing strategy/group/blackboard APIs remain compatible; persistence is
  opt-in through log/handle targets and older logs without snapshots still
  project their original audit fields.

## ADR-0090: Execution backend usage ledger and capability lifecycle

**Status:** Accepted (RFC-0006 follow-up)

**Context:** RFC-0006 calls for capability-based authorization and resource
accounting that can feed back into orchestration scheduling, while the current
implementation only had policy decisions, principals, and per-result usage
metadata without a backend ledger or a full capability lifecycle.

**Decision:**

- Add `src/execution/security/capability.lisp` with `capability` and
  `make-capability`, `issue-capability`, `register-capability`,
  `find-capability`, `list-capabilities`, `validate-capability`,
  `effective-capabilities`, `revoke-capability`, and `delegate-capability`.
  Capabilities bind issuer/subject/resource/actions/constraints/issued-at/
  expires-at/delegation policy/parent/revocation metadata; validation checks
  subject/resource/action, constraints (`:operations`, `:resource-prefix`,
  `:session-id`, `:task-id`, `:agent-id`), expiry, revocation, and ancestor
  expiry/revocation; delegation narrows actions, constraints, expiry, and
  delegation depth and forbids broadening authority; revocation can cascade.
- Extend execution requests with `:capability-token` and results with
  `:resource-usage`. `evaluate-execution-security`/`execute-with-service`
  validate capability tokens (requiring registration for service execution)
  before policy evaluation; capability failures signal structured conditions.
- Add `src/execution/execution-core/ledger.lisp` with thread-safe
  `execution-usage-ledger`, standard resource keys (including
  `:executions`, `:turns`, `:tool-calls`, `:tokens`, CPU/wall/memory/disk/
  output/network/process/artifact metrics), per-backend/default limits,
  per-backend/principal/agent attribution, bounded sequence-numbered records,
  all-resource pre-checked recording (`execution-budget-exceeded`), check/
  reserve helpers, snapshot/data/from-data/reset, and `execution-result-usage`
  extraction. `execution-service` owns a ledger, pre-checks execution budget,
  records actual result usage, and attaches `:execution-backend-id`,
  `:execution-usage`, and `:execution-usage-sequence` metadata to results.
- Connect RFC-0005 selection/budget feedback to ledger usage:
  `coordination-result-usage` recognizes `:execution-usage`/backend and
  resource usage metadata; strategies can pass an `:execution-ledger` context
  and automatically sync new ledger records for an agent; add cursor-based
  idempotent `coordination-budget-feedback-sync-execution-ledger`,
  `coordination-budget-feedback-record-execution-result`, and
  `coordinator-sync-execution-ledger`; coordinator optionally stores an
  execution ledger and exposes it in reports. Orchestration depends on
  `ailh-execution-core` for this boundary.

**Consequences:**

- Execution backends can enforce per-backend budgets before/after dispatch and
  usage can drive agent selection and root orchestration budgets without
  duplicate counting (result sequence metadata or cursor-based sync).
- Capability authorization is explicit, auditable, and fail-closed for local
  service calls; capabilities and the ledger remain in-process (portable
  snapshots for persistence, no signed remote tokens, shared ledger, or
  OS-enforced quotas). Existing request/result/service APIs remain compatible.

## ADR-0091: Policy-aware capability delegation, revocation policies, and ledger reservations

**Status:** Accepted (RFC-0006 follow-up)

**Context:** ADR-0090 introduced the local capability lifecycle and the
execution usage ledger. Delegation did not consult Security Manager policies,
revocation only blocked future validation without a way to affect in-flight
executions, and the ledger only checked budgets before execution without
reserving capacity for concurrent requests or enforcing request/profile
resource limits.

**Decision:**

- Make capability delegation policy-aware: `%capability-delegate-policy-check`
  evaluates `:capability-delegate` for the parent principal and
  `:capability-grant` for the target principal through the manager's policies
  and signals `capability-delegation-denied` carrying the denying
  `policy-decision` (`capability-delegation-denied-decision`). Delegation
  inherits the parent revocation policy and supports `:session-id`/`:task-id`/
  `:agent-id` convenience constraints (also on make/issue), with
  `capability-constraint` as the reader.
- Add revocation policies to capabilities (`:prevent-new` default,
  `:cancel-active`, `:terminate-active`) with `revoke-capability` accepting a
  per-call override and `register-capability-revocation-listener`/
  `unregister-capability-revocation-listener` notifying `(capability policy reason)` after state commits. `execution-service` installs a listener that
  calls new `execution-service-cancel-capability`, which invokes backend
  `cancel-execution`/`terminate-execution` hooks for matching active requests
  and isolates per-backend errors.
- Add ledger reservations: `execution-usage-ledger-reserve` atomically checks
  and creates a pending `execution-reservation` whose usage counts against
  effective budgets (committed plus pending); `execution-usage-ledger-commit`
  removes the reservation and atomically records actual usage (rejecting
  over-budget actuals without recording, returning updated usage and record
  sequence), and `execution-usage-ledger-release` frees capacity. Pending
  reservations are inspectable (`execution-usage-ledger-reserved-usage`,
  `execution-usage-ledger-reservations`) and included in snapshots but remain
  ephemeral across restore.
- Track active executions in `execution-service`
  (`execution-service-active-executions`), reserve/commit around backend
  execution (best-effort commit of one execution on backend error), attach
  result metadata, and enforce merged profile/request `:resource-limits`
  through `resource-limit-exceeded` after actual usage is committed. Request
  resource-limit entries are validated as keyword/non-negative-real pairs.
  Function backends measure wall-clock duration and attach `:wall-clock-time`;
  the local process handler reports duration, `:process-count`, and
  `:output-bytes`; `execution-result` gains start/completion/duration fields.

**Consequences:**

- Delegation is fail-closed under policy denial and auditable through the
  denying decision; revocation can now affect active executions when a backend
  implements cancellation/termination, while `:prevent-new` preserves running
  work. Listeners are synchronous in-process callbacks.
- Budget accounting is concurrency-safe within one process (pending
  reservations reduce available remaining capacity), but reservations do not
  persist across snapshots and limits are not OS-enforced quotas; resource
  limit violations are reported after recording usage without rolling back the
  ledger. Existing capability, ledger, and execution-service APIs remain
  compatible (reserve now returns a reservation object, which is truthy where a
  boolean was previously expected).

## ADR-0092: Remote/container isolation adapter boundaries and unified quota plans

**Status:** Accepted (RFC-0006 follow-up)

**Context:** RFC-0006 calls for container and remote-worker execution backends
and backend/OS-enforced resource limits, while the runtime only had in-process
function/local-process backends and service-side post-execution limit checks.
Adding real container runtimes or network transports would introduce external
dependencies and deployment assumptions, so the project needs explicit adapter
boundaries that can enforce quotas/isolation natively while keeping local
backends and the execution ledger compatible.

**Decision:**

- Add `src/execution/execution-core/isolation.lisp` with RFC-0006 isolation levels
  (`:L0`–`:L5`), standard backend capability descriptors
  (`backend-declared-isolation-level`, `backend-declared-resource-enforcement`,
  `backend-enforces-resource-p`, `backend-isolation-descriptor`,
  `backend-supports-isolation-level-p`), and `execution-isolation-plan`.
  `prepare-execution-isolation` is a generic backend hook; the default method
  splits effective profile/request limits into backend-enforced and
  service-enforced groups. `validate-execution-isolation` fails closed with
  `execution-isolation-unsupported` when a profile/metadata requiring `:L2`+
  (or explicit) isolation targets a weaker backend and with
  `execution-quota-unsupported` when backend-native quota enforcement is
  required but unsupported. `execute-with-service` attaches the plan to the
  backend request via `copy-execution-request`, emits isolation metadata on
  results, and retains post-execution limit checks as defense-in-depth.
- Add `src/execution/execution-core/container.lisp`: `container-profile` with RFC
  security defaults (non-root, read-only root, restricted read-only mounts,
  network allowlist, CPU/memory/PID/FD/disk/timeout limits, safe capabilities,
  seccomp/AppArmor, digest pinning) and `validate-container-profile` signaling
  `container-security-violation`. `container-driver` is the runtime adapter
  boundary with function/unavailable implementations. `container-execution-backend`
  declares `:L3` isolation and native quota resources, rejects request overrides
  of security-sensitive fields, maps limits into the driver profile, enforces
  reported resource limits, tracks active containers, and guarantees stop/remove
  cleanup. Add `make-container-sandbox-execution-profile`.
- Add `src/execution/execution-core/remote.lisp`: authenticated `remote-worker`
  identities and `worker-registry` (`register-worker` rejects unauthenticated
  or fingerprint-less workers, `discover-workers` filters operation/profile/health,
  capacity checks), versioned `remote-execution-message` envelopes with auth
  context/sequence/timestamp validation/replay protection, deterministic
  canonical payload integrity digests (`remote-execution-payload-digest`),
  abstract `remote-execution-channel` with function adapters, and
  `remote-worker-execution-backend` declaring `:L5` remote isolation/native
  quotas. The backend selects capable healthy workers, dispatches trust-bounded
  payloads, validates worker/execution/protocol/auth/replay/integrity/artifact/
  status/deadline/idempotency fields, rejects duplicate execution ids, routes
  cancel/terminate/status/cleanup over the channel, and reports usage to the
  ledger. Add `make-remote-worker-execution-profile`.
- Add focused M32 tests (`t/m32-isolation-tests.lisp`) covering plan
  partition/validation, service integration/compatibility, container profile
  rejection/cleanup/native limits, worker registry/protocol validation, and
  remote backend success/failure/selection/cancel/duplicate paths.

**Consequences:**

- Backends can declare and enforce native isolation/quota capabilities, and the
  service can require that enforcement fail-closed, without breaking legacy
  backends (all limits remain service-enforced when no declarations exist).
  Container/remote adapters are injectable boundaries with no new ASDF
  dependencies and preserve ledger/selection feedback through result usage.
- Actual Docker/Podman/OCI invocation, network transport/mTLS handshakes, image
  signature/vulnerability scanning, artifact transfer transport, and remote
  signing keys are not bundled; container/remote enforcement guarantees depend
  on the configured driver/channel. The remote payload digest is an integrity
  check (FNV-1a), not a cryptographic signature, and transport auth context must
  be supplied by deployment.

## ADR-0093: Rename agent-runtime/execution-protocol and align execution adapters

**Status:** Accepted (module naming refactor)

**Context:** `ailh-agent` already held the core agent loop while the legacy
`agent-runtime` module held definitions/instances/runs/manager/recovery,
overlapping with both `agent` and the top-level `ailh-runtime`. The legacy
`execution-protocol` module had grown to include profiles, event/service
models, ledger, isolation plans, container/remote adapters, and execution
service, while the legacy `execution` module was actually a higher-level set of
terminal/run_code/browser/worktree adapters. The names obscured dependency
direction.

**Decision:**

- Hard-rename the modules, ASDF systems, packages, directories, and package
  context keys using the new canonical names:
  - `agent-runtime` → `agent-lifecycle` (`src/agent-lifecycle`,
    `ailh-agent-lifecycle`, `ailh-agent-lifecycle`).
  - `execution-protocol` → `execution-core` (`src/execution-core`,
    `ailh-execution-core`, `ailh-execution-core`).
  - `execution` → `execution-adapters` (`src/execution-adapters`,
    `ailh-execution-adapters`, `ailh-execution-adapters`).
- Rename the base conditions and lifecycle helper symbols:
  `agent-lifecycle-error`, `agent-lifecycle-recovery-error`,
  `agent-lifecycle-recovery-error-reason`, `agent-lifecycle-messages-data/from-data`,
  `agent-lifecycle-build-agent/build-resume-log`, `execution-core-error`, and
  `execution-core-error-reason`. Update the execution service context key to
  `:ailh-execution-core/service` and the M25 execution suite to
  `:ailh-execution-adapters-m25`.
- Do not retain package nicknames or ASDF alias systems: callers, tests, build
  scripts, coverage scripts, and documentation are migrated to the canonical
  names in the same change. Unrelated `subagent-runtime*` symbols and RFC design
  documents remain untouched.

**Consequences:**

- Dependency direction is explicit: `execution-core` is the shared execution
  foundation, `execution-adapters` is an upper adapter layer, `agent` is the
  core loop, `agent-lifecycle` is the upper definition/run lifecycle module, and
  top-level `runtime` remains the assembly layer.
- No behavioral changes are intended; the full quality gate validates the
  rename. External code importing the old systems/packages must migrate to the
  new canonical names.

## ADR-0094: Standardize ASDF systems and packages on RFC-aligned naming

**Status:** Accepted (naming standardization; prefix updated by ADR-0095)

**Context:** The implementation previously used slash-subsystem ASDF names and
packages with hyphenated segments, while RFC-0001/0004/0005/0006/0010 and
RFC-0011/0014/0015/0018 describe hyphenated multi-system ASDF definitions and
dot-separated package hierarchies such as `ailh.<domain>.<subdomain>`. Slash
system names and hyphenated package segments were inconsistent with ASDF
multi-system best practice and made long-term system discovery/package
organization less clear.

**Decision:**

- Name every component system `ailh-<component>` and define it in a matching
  root-level `ailh-<component>.asd` file. Keep `ailh` as the primary kernel
  system and `ailh-tests` as the test system; `ailh.asd` loads the sibling
  system definitions at load time so existing entry points that load the
  primary file continue to work.
- Rename component packages to dot-separated hierarchy without hyphen
  segments: `ailh-event-registry`, `ailh-execution-core`,
  `ailh-execution-adapters`, `ailh-agent-lifecycle`, and
  `ailh-llm-providers`. One package remains mapped to one system; future
  RFC-level subpackages can be introduced incrementally behind these stable
  package families.
- Apply a hard switch without aliases/nicknames, update all imports, ASDF
  dependencies, scripts, tests, plugin manifests, and documentation, and add
  architecture tests that reject slash system names, legacy package names, and
  hyphenated package segments.

**Consequences:**

- System and package names now match the RFC namespace convention and are
  predictable for users, packaging tools, and future modules. Each component
  can be loaded independently through its `.asd` file when the project
  directory is in the ASDF source registry, while the primary file keeps local
  development entry points convenient.
- The change has no runtime behavioral impact; callers using the old
  slash-subsystem names or hyphenated package names must migrate to the new
  canonical names.

## ADR-0095: Adopt `ailh` as the canonical system and package prefix

**Status:** Accepted (naming standardization; CLI and non-CLI identifiers later
updated by ADR-0096/ADR-0097)

**Context:** ADR-0094 established hyphenated per-component ASDF systems and
dot-separated package hierarchies, but repeated the product's long prefix in
every system and package. Common Lisp ecosystem practice favors short, stable,
unambiguous prefixes for ASDF systems and package nicknames; repeating the full
product name makes dependencies noisy and harder to distinguish from
product/CLI identifiers. The project's abbreviated identity is `ailh` (AILisp
Harness).

**Decision:**

- Rename the primary kernel system to `ailh`, the test system to `ailh-tests`,
  and every component system to `ailh-<component>`, along with matching root
  `.asd` files. `ailh.asd` retains the sibling-definition loader.
- Rename packages to `ailh.*`, preserving the dot hierarchy and
  one-package-per-system mapping (for example `ailh-kernel`,
  `ailh-event-registry`, `ailh-execution-core`, `ailh-agent-lifecycle`,
  `ailh-llm-providers`, and `ailh-plugin-hello`). Script/helper packages use
  dot-separated `ailh.*` names: `ailh-benchmark`, `ailh-docs-check`,
  `ailh-live-acceptance`, `ailh-market-mcp-health`, and `ailh-tests-mock`.
- Rename FiveAM suite keywords to `:ailh*`, package context keys, and plugin
  manifest `:system`/factory strings.
- Apply a hard switch without ASDF alias systems or package nicknames: update
  systems, dependencies, scripts, tests, manifests, and active documentation,
  and extend the architecture convention test to reject legacy
  system/package names and verify each system has a matching `.asd` filename.
- Non-system/package identifiers were left unchanged at this step and were
  standardized to `ailisp-harness` by ADR-0097: Emacs package/commands, config
  directories, session/control wire tags, JSON/transcript/OTLP schemas and
  names, MCP/LSP/ACP/SDK and OTLP names, User-Agent, telemetry fallback session
  id, runtime helper symbols, and RFC design documents.

**Consequences:**

- System and package names are shorter and uniform; every `ailh-*` system is
  defined in its own `ailh-*.asd` file and maps to one package under `ailh.*`.
- External callers using legacy long-form system/package names must migrate to
  the `ailh` names. Runtime/CLI/Emacs/session-format compatibility is
  unaffected.
- Historical release notes and RFC design documents may mention the previous
  names; the current implementation, scripts, plugin manifest, and active
  documentation use `ailh`.

## ADR-0096: Rename the CLI command and wrapper to `ailisp-harness`

**Status:** Accepted (CLI naming standardization; non-CLI identifiers later
updated by ADR-0097)

**Context:** Documentation uses the product name AILisp Harness, while the
command-line interface and wrapper script still used the previous
product-like command name. Keeping the legacy command name in scripts and
guides made the user-facing brand and executable name inconsistent.

**Decision:**

- Rename the CLI wrapper script to `scripts/ailisp-harness` and update all
  build, test, coverage, live-acceptance, and release scripts to call the new
  path.
- Change the CLI usage/help header, command examples in help, version output,
  error prefixes, and control-socket notice to `ailisp-harness`.
- Change the default built executable path to `build/ailisp-harness` and release
  archive/manifest names to `ailisp-harness-*`; update `check-release.sh` and
  CLI tests accordingly.
- Apply a hard switch with no legacy wrapper alias. Non-CLI identifiers were
  left unchanged at this step and were standardized to `ailisp-harness` by
  ADR-0097.

**Consequences:**

- Users invoke `./scripts/ailisp-harness ...` or `ailisp-harness ...`, and
  version/help/error output matches the AILisp Harness brand.
- External scripts and documentation using the legacy command name must
  migrate; existing session/config data and Emacs integration continue to work
  unchanged.

## ADR-0097: Standardize non-CLI identifiers and source documentation naming

**Status:** Accepted (naming standardization)

**Context:** After the CLI rename (ADR-0096), remaining references to the old
name survived in non-CLI identifiers: Emacs package/files/commands, config
directories and workspace paths, session/control/JSON/transcript/OTLP wire
identifiers, HTTP User-Agent, protocol client/server names, runtime helper
symbols, temporary path prefixes, documentation paths, and RFC filenames. Source
docstrings, Emacs UI text, protocol `title` fields, plugin metadata, and test
fixtures also still used the short product name.

**Decision:**

- Standardize the product name written in source docstrings, Emacs UI copy,
  protocol `title` fields, plugin descriptions, benchmark comments, and test
  fixtures on `AILisp Harness`.
- Rename non-CLI identifiers from the previous `lisp-harness` form to
  `ailisp-harness`, including:
  - Emacs interface files `emacs/ailisp-harness.el`/`emacs/ailisp-harness-test.el`,
    feature/group/mode/command/buffer names;
  - config/worktree/skill/plugin directories (`~/.ailisp-harness`,
    `~/.config/ailisp-harness`, `.ailisp-harness`, `.ailisp-harness/worktrees`)
    and temporary path prefixes;
  - session/control wire tags (`:ailisp-harness-session`,
    `:ailisp-harness-session-log`, `:ailisp-harness-session-fixture`,
    `:ailisp-harness-control`), JSON/transcript/OTLP schema and scope names,
    HTTP User-Agent, MCP/LSP/ACP/SDK names, and telemetry fallback session id;
  - kernel symbols `+ailisp-harness-version+`, `+ailisp-harness-release+`,
    `ailisp-harness-version-string`, and `ailisp-harness-runtime-info`;
  - documentation paths, links, and RFC-0001 filenames under `docs/rfcs/`.
- Update all source, tests, fixtures, Emacs ERT tests, scripts, and documents in
  the same change. Retain legacy names only in architecture tests that assert
  their absence and in historical decision/release notes describing earlier
  renames.

**Consequences:**

- Source documentation, Emacs integration, protocol/data formats, runtime
  helpers, paths, and tests consistently use `AILisp Harness`/`ailisp-harness`.
- External users with old config directories, session fixtures, Emacs
  configuration, or wire payloads must migrate to the new identifiers; the
  change is a hard switch with no aliases.

## ADR-0098: Confine SBCL extensions to platform and transport adapters

**Status:** Accepted (RFC-0000 Phase 3)

**Context:** Production modules called `sb-ext`, `sb-sys`, `sb-posix`,
`sb-thread`, and `sb-bsd-sockets` directly, spread across JSON conversion,
integrations, tool process boundaries, transport framing, control sockets, CLI
signals, and platform primitives. Those direct references made host behavior
hard to mock and prevented a single compatibility boundary.

**Decision:**

- Add the CLOS `runtime-adapter` protocol and `native-runtime-adapter` in
  `src/kernel/platform/`; `native-runtime.lisp` is the only platform source
  file allowed to reference `sb-ext`, `sb-sys`, `sb-posix`, `sb-thread`, and
  `sb-unix`.
- Add a recording `fake-runtime-adapter` with per-operation overrides, the
  dynamic `*runtime-adapter*`, and public `ailh-platform` facade functions for
  UTF-8 conversion, finite-number checks, environment/command-line/path
  helpers, timeouts, process control, file descriptors, interrupts, and image
  saving.
- Make native platform methods delegate to the active runtime adapter instead
  of containing implementation-specific branches.
- Add the `socket-adapter` protocol in `ailh-transport` with native
  `sb-bsd-sockets` implementation in `native-socket.lisp` and a recording
  `fake-socket-adapter` with fake TCP endpoints and injected streams; refactor
  control socket server/client to use the TCP facade.
- Keep `#+sbcl`/`#-sbcl` and the host extension packages confined to the two
  adapter implementation files, and enforce the boundary with an architecture
  test. Add native compatibility and mock implementation tests in the platform
  and transport suites.

**Consequences:**

- Host/OS behavior is injectable and testable without real processes, sockets,
  or filesystem effects; porting to another implementation only requires new
  adapter methods.
- Core modules depend on portable facade symbols and conditions, while SBCL
  compatibility details remain localized and explicit.
- Test-only fixtures, native compatibility tests, and coverage/build tooling may
  still use implementation-specific helpers (for example `sb-bsd-sockets`,
  `sb-thread`, and `sb-cover`); runtime code stays within the adapter boundary.

## ADR-0099: Audit exports, centralize error policy and restarts, and split oversized modules

**Status:** Accepted (RFC-0000 Phase 4)

**Context:** RFC-0000 requires a smaller exported API surface, explicit error
handling, bounded package files, and reviewable modules. `ailh-orchestration`
exported 946 symbols even though many were internal helpers; production code
used 139 `ignore-errors` forms; test and benchmark packages relied on broad
`:use` lists; several core files exceeded 1000 lines; and raw event-registry and
telemetry dynamic special variables were exported along with the injection
hooks.

**Decision:**

- Audit `ailh-orchestration` exports against actual use by source, tests,
  scripts, documentation, and dynamic symbol lookup, and remove 274 unused
  exports (946 to 672). Internal protocol helpers remain available inside the
  package but are no longer public.
- Add `ailh-kernel:with-cleanup-errors-ignored` and
  `ailh-kernel:with-best-effort-value` in `src/kernel/error-policy.lisp`, each
  establishing an explicit restart (`:ignore-cleanup-error` and
  `:use-best-effort-value`). Replace all production `ignore-errors` forms with
  these macros or explicit `handler-case` handling; production source has zero
  `ignore-errors` forms.
- Add the `:continue-without-timeout` restart to
  `ailh-platform:call-with-runtime-timeout` so callers can rerun an operation
  without the timeout.
- Replace project `:use` lists in `t/package.lisp` and
  `scripts/benchmark.lisp` with `(:use #:cl)` and explicit `:import-from`
  declarations for the symbols actually used.
- Split oversized same-package source files into ASDF-registered companions:
  `config-normalize.lisp`/`config.lisp`, `runtime.lisp`/`runtime-report.lisp`,
  `event.lisp`/`event-governance.lisp`, and
  `gateway.lisp`/`gateway-stream.lisp`/`gateway-api.lisp`. Compact the
  orchestration package export list into grouped lines. Keep source files at or
  below 1000 lines and package definitions at or below 600 lines.
- Unexport raw `*event-registry*`, `*telemetry-context*`, and
  `*telemetry-collector*`; keep only the reviewed dynamic special allowlist
  (`*control-host*`, `*control-plane*`, `*current-platform*`,
  `*runtime-adapter*`, `*socket-adapter*`). Use `with-event-registry`,
  `with-telemetry-context`, and `with-telemetry-collector` instead.
- Enforce these rules with tests: error-policy macro/restart behavior, the
  runtime-timeout restart, zero production `ignore-errors`, the dynamic-special
  allowlist, explicit test/benchmark imports, orchestration internalization,
  and source/package size bounds.

**Consequences:**

- The public API is smaller and explicit; callers outside `ailh-orchestration`
  that used removed symbols must use the public workflows/tasks/subagents API.
- Cleanup and best-effort error handling is uniform and restartable instead of
  silently swallowing errors; timeout callers have a documented recovery path.
- Large modules are split along responsibility boundaries without changing
  package names or ASDF system dependencies, and compliance tests prevent
  regression.
- External code binding raw event/telemetry special variables must migrate to
  the public `with-...` macros or accessors.

## ADR-0100: Organize tests by module, add property/portability/stress suites, and publish CI reports

**Status:** Accepted (RFC-0000 Phase 5)

**Context:** RFC-0000 requires tests to be organized by logical module and to
cover property, stress, and implementation-portability categories. The flat
`t/` directory mixed module tests, milestone-named files, and shared helpers;
several test files defined helpers used by later files, creating hidden test
load-order coupling. CI ran the quality gate and uploaded release artifacts but
did not publish test or coverage reports.

**Decision:**

- Reorganize `t/` into module directories matching the source systems
  (`kernel/`, `foundation/`, `llm/`, `execution/`, `tools/`, `agent/`,
  `session/`, `agent-lifecycle/`, `orchestration/`, `integrations/`,
  `control/`, `cli/`, `plugins/`, `acceptance/`, `architecture/`) plus
  `support/` and `fixtures/`; keep `package.lisp` and `suite.lisp` at the test
  root. Update `ailh-tests.asd` to declare the support and module components in
  dependency order.
- Extract cross-file test helpers into `t/support/` files (`test-plugin`,
  `llm-test-helpers`, `mock-server-helpers`, `session-test-helpers`,
  `agent-test-helpers`, `tools-test-helpers`, `runtime-test-helpers`,
  `hardening-test-helpers`, `cli-test-helpers`, `control-test-helpers`) and
  update the mock integration server path/root detection so tests stay
  independent and order-free.
- Add deterministic suites: `:ailh-property` (JSON encode/decode round-trip,
  session-log serialization round-trip, version comparison total order),
  `:ailh-portability` (runtime/socket adapter binding and feature flags, UTF-8
  and Unicode JSON/session serialization), and `:ailh-stress` (large JSON
  payload, large session log, concurrent workers/locks/atomics/scheduler).
  Include all three under `:ailh`; `AILH_STRESS_SCALE` scales stress workloads
  with default `1`.
- Make `run-tests` write `build/reports/fiveam-junit.xml` and
  `build/reports/fiveam-summary.txt` (override with `AILH_TEST_REPORT_DIR`),
  and make `scripts/check-coverage.sh` write `coverage/lcov.info` plus
  `coverage/summary.txt`. GitHub Actions uploads `test-reports` and
  `coverage-report` artifacts even when the gate fails.
- Extend compliance tests to enforce the module test layout and CI report
  upload configuration.

**Consequences:**

- Tests are discoverable by module and can no longer rely on another test
  file's definitions; helpers have one documented home under `t/support/`.
- Property, portability, and stress checks run in the default suite with
  bounded default workloads; larger stress runs can be selected explicitly.
- CI exposes machine-readable JUnit test results and LCOV/summary coverage
  reports; missing expected reports fail the upload step. Generated reports
  remain untracked (ignored build/coverage directories).

## ADR-0101: Establish target module ownership and dependency direction for the refactoring

**Status:** Accepted (R0-01)

**Context:** The RFC series describes a modular monolith with explicit ports and
adapters, but the current implementation still groups unrelated
responsibilities in a few large systems: `src/control` owns builtins, runtime,
management, services, protocols, and observability; `src/orchestration` owns
coordination, workflow execution, skills, and product glue; `src/session` owns
session models, persistence/recovery, and attachments; and `persistence`,
`context`, `tools`, and `execution` have legacy upward or concrete
dependencies. Refactoring tasks need one agreed target ownership map before
code moves, otherwise new modules can recreate the same coupling.

**Decision:**

- Adopt the five logical layers from the [Refactoring Roadmap (R0–R6)](refactoring-roadmap.md):
  L0 platform/kernel, L1 shared contracts, L2 capability domains, L3
  application/control plane, and L4 experience/operations.
- Record the ownership of every existing source directory:

  | Layer | Target modules | Current source ownership |
  | --- | --- | --- |
  | L0 | `kernel` | `src/kernel/`, `src/kernel/platform/` |
  | L1 | `foundation` | `src/foundation/config/`, `event-registry/`, `ir/`, `json/`, `telemetry/`, `transport/` |
  | L2 | `llm` | `src/llm/`, `src/llm/providers/` |
  | L2 | `security` | `src/execution/security/` (extract to `src/security/` in R3) |
  | L2 | `execution` | `src/execution/execution-core/` (target `src/execution/` in R3; absorbs `src/tools/execution-adapters/`) |
  | L2 | `tools` | `src/tools/` (definitions/guarded pipeline; execution adapters leave in R3) |
  | L2 | `builtins` | `src/control/builtins/` (extract to `src/builtins/` in R3) |
  | L2 | `persistence` | `src/session/persistence/` (extract to `src/persistence/` in R2) |
  | L2 | `session` | `src/session/` (remove persistence and attachments in R2) |
  | L2 | `content` | `src/session/attachments/` (shared content/artifact contract in R2) |
  | L2 | `agent` | `src/agent/`, `src/agent/context/` (decouple context in R1) |
  | L2 | `agent-lifecycle` | `src/agent-lifecycle/` |
  | L2 | `orchestration` | `src/orchestration/` (slim to coordination/tasks in R4) |
  | L2 | `workflow` / `skills` | Currently inside `src/orchestration/`; extract in R4 |
  | L2 | `integrations` | `src/integrations/` |
  | L2 | `observability` | `src/observability/` (extracted from `src/control/observability/` in R5-01) |
  | L2 | future `memory` / `governance` / `dsl` | No current directory; add only through M36/M39/M37 after gates |
  | L3 | `runtime` / `management` / `services` / `protocols` | `src/runtime/` (extracted R5-02), `src/management/` (extracted R5-03), `src/services/` and `src/protocols/` (extracted R5-04) |
  | L3 | `control` | `src/control/` (host/plane/client/transport/inspect/human commands and `host-*.lisp` service files) |
  | L4 | `cli` / workbench / tests / operations | `src/cli/`, `emacs/`, `t/`, `scripts/`; future `src/devtools/` |
  | Umbrella | `product` / reference plugin | `ailh.asd`, `ailh-product`, `examples/plugins/hello/` |

- Allow imports only in the downward direction:
  - `kernel`/platform depend on nothing outside kernel/platform; `foundation`
    depends on kernel/foundation only.
  - Capability domains depend on kernel/foundation plus their explicitly
    declared lower capability protocols; they never import `control`, `runtime`,
    `services`, `protocols`, `cli`, `product`, or UI, and core code does not
    import concrete provider/storage/execution/exporter implementations.
  - Target capability edges stay within the boundaries listed in
    [Architecture](architecture.md): `security` -> kernel/foundation;
    `execution` -> kernel/foundation/security; `tools` -> kernel/foundation/
    `ir`/security/execution protocol; `builtins` -> tools/execution/security/
    context/content/config protocols; `persistence` -> kernel/foundation plus
    event/definition/snapshot protocols and never agent/session
    implementations; `session` -> kernel/foundation plus agent/persistence/
    content protocols; `agent`/`agent-lifecycle` -> llm/tools/security/
    execution/persistence/context protocols; `orchestration`/`workflow`/
    `skills` -> capability protocols only; `observability` -> foundation
    telemetry plus event/persistence protocols; future `memory`/`governance`
    -> foundation/security/persistence and declared domain protocols.
  - `runtime` is the composition root and may depend on capability modules, but
    no capability module may depend on `runtime`. `management`, `services`,
    `control`, and `protocols` depend on `runtime` and public lower-layer
    services/protocols only; `cli`, Emacs, and future workbench use application
    services or public protocol clients only. `product` is an umbrella with no
    business logic.
- Require the following ASDF extraction rule:
  - Keep existing coarse systems and enforce package/directory/protocol
    boundaries first.
  - Promote code to a new ASDF system only for an independent dependency
    direction, optional loading/distribution requirement, or replaceable
    implementation seam; otherwise keep a package/module boundary.
  - Do not copy the micro-system proposals from individual RFCs into the
    product. Every new system uses lowercase kebab-case `ailh-` naming, shares
    `VERSION`, declares `AGPL-3.0-only`, delegates `test-op` to `ailh-tests`,
    aligns its source directory with its package, and must pass package-cycle
    and layer guard tests.
  - Planned modules remain logical targets until their roadmap task gate; no
    placeholder ASDF system is created early.

**Consequences:**

- Every current directory has a named target owner and a planned extraction or
  retention action; `docs/architecture.md` and this ADR are the review baseline
  for R0-02/R0-03 and later milestone gates.
- Existing legacy edges are treated as temporary exceptions to be recorded and
  removed by the roadmap tasks rather than as precedent for new code.
- R0-01 changes documentation only; no runtime behavior or compatibility
  surface changes.

## ADR-0102: Shared event envelope and version-conflict conditions in the foundation protocol

**Status:** Accepted (R1-01)

**Context:** RFC-0009 requires event payload versioning and upcasting, and the
R0-04 contract inventory identified the split between foundation descriptors,
session event classes/codecs, and persistence event records. M30's
`ailh-event-registry` already provided descriptor/upcaster/handler storage,
but it had no domain-neutral event envelope and used generic registry errors
for duplicate registration and version conflicts. R1-01 must expose the shared
protocol without importing agent or session classes.

**Decision:**

- Add `src/foundation/event-registry/envelope.lisp` with the domain-neutral
  `event-envelope` value object (`id`, `type`, `version`, `payload`, `metadata`,
  `correlation-id`, `causation-id`, `occurred-at`), validation, and
  `make-event-envelope`. It knows no agent, session, provider, or tool classes.
- Keep descriptors, upcasters, handlers, and codecs in the existing
  `ailh-event-registry` foundation module. Add public
  `upcast-event-payload`, `encode-event-envelope`, and `decode-event-envelope`
  APIs while preserving `encode-event-payload`/`decode-event-payload` behavior.
- Add specific conditions `duplicate-event-type`, `duplicate-event-upcaster`,
  `event-version-conflict`, and `invalid-event-envelope` (under the existing
  registry error hierarchy) with reader accessors. Duplicate registration,
  descriptor downgrade on `:replace t`, and duplicate/out-of-range upcasters
  signal these conditions; existing `invalid-event-registry-entry` handlers
  remain compatible because the new conditions inherit from it.
- Keep `ailh-event-registry` dependent only on `ailh-kernel` (for
  `harness-error`); tests exercise envelopes and codecs with plain data, and
  architecture/system dependency tests reject agent/session dependencies.
  Existing session serializers continue to register their descriptors; R1-02
  migrates their callers and downstream persistence/control consumers.

**Consequences:**

- A domain-neutral envelope/version/upcasting protocol is available for R1-02
  session/agent/workflow event codec migration and R2 persistence extraction.
- Duplicate/version failures are structured and inspectable instead of
  ambiguous generic registry errors; existing callers catching the base
  condition continue to work.
- No session event format, CLI/profile behavior, or public session/protocol
  compatibility surface changes in this task.

## ADR-0103: Owner-domain event codecs with a thin session compatibility boundary

**Status:** Accepted (R1-02)

**Context:** R1-01 introduced the domain-neutral `event-envelope`, descriptor,
version/upcaster, and registry API. Session event classes already lived in
`ailh-agent`, but their serializers and 23 built-in descriptors lived in
`ailh-session`, and `src/session/persistence/` directly referenced concrete
agent event classes such as `extension-event`. This split forced the session
serializer to own agent event knowledge and made persistence depend on
concrete event classes in addition to the public event protocol.

**Decision:**

- Add the `ailh-agent-codec` package under `src/agent/codec/` as a module of
  the existing `ailh-agent` ASDF system. It owns shared payload codecs
  (messages, content blocks, tool calls/definitions, completion payloads,
  stream events, conditions) and all built-in session event encoders/decoders.
- Register the 23 built-in session event descriptors through
  `ailh-event-registry` with `:category :session-event` and `:owner :agent`
  metadata. `register-session-event-codecs` accepts an explicit registry for
  conformance tests and replacement/upcaster scenarios. Existing payload forms,
  key order, omitted `:version 1` marker, trace/span/correlation fields, and
  session-log envelope remain byte-structurally compatible.
- Keep the public `encode-session-event`/`decode-session-event` and
  `encode-session-log`/`decode-session-log` symbols exported from
  `ailh-session` as a thin error boundary converting `event-codec-error` and
  decode failures into the existing `invalid-session-data` contract.
  `ailh-session` re-exports the `session-replayed-condition` class from
  `ailh-agent` while retaining its public constructor and copy behavior.
- Move shared message/tool/condition codec helpers out of
  `src/session/serialization.lisp` so session snapshots and event codecs use
  one implementation. Session snapshot/legacy migration formats do not change.
- Remove concrete agent event class imports from
  `src/session/persistence/package.lisp`; persistence uses the public
  `extension-event-p` predicate plus accessor/constructor protocol functions.
  Full persistence/domain inversion remains R2-02.
- Workflow and orchestration durable events continue to use the registered
  generic `:extension` compatibility transport; owning domains register typed
  versioned descriptors in R4/R5.

**Consequences:**

- Event codecs are owned and registered by the agent domain through the shared
  event protocol; serializers and persistence paths no longer branch on
  concrete agent event classes.
- Session wire/JSON-compatible data shapes and public session error behavior
  remain unchanged; old v1 forms decode through the registry and current
  descriptor versions/upcasters are covered by tests.
- The production package graph gains `ailh-agent-codec` (31 packages, 164
  edges, zero cycles); R2-02 removes the remaining persistence-to-agent
  implementation imports and session projection/migration concrete class
  references.

## ADR-0104: Explicit agent runtime protocol with a concrete agent adapter

**Status:** Accepted (R1-03)

**Context:** Agent runtime concepts were spread across the concrete agent loop,
`agent-run-state`, `context-controller`, event query helpers, tool dispatch
helpers, and lifecycle callback code. `context` and other consumers had to
import concrete `ailh-agent` implementation packages, and there was no
implementation-neutral contract that a fake runtime could satisfy in tests.

**Decision:**

- Add the `ailh-agent-protocol` package under `src/agent/protocol/` as a module
  of the existing `ailh-agent` ASDF system, loaded before `ailh-agent/package.lisp`.
  The protocol package imports only `ailh-kernel` and has no concrete provider,
  session, control, tool-registry, or agent-implementation dependency.
- The protocol owns `agent-run-state` (phases, accessors, predicates, allowed
  transition table, and `agent-runtime-transition-state`), protocol conditions
  (`agent-runtime-error`, `invalid-agent-runtime-transition`),
  `context-controller` and its `agent-context-*` hook generic functions,
  runtime event query/accessors/filtering, tool definition lookup and guarded
  dispatch generic functions, lifecycle observation, and runtime run entry.
- Default protocol methods provide deterministic state-transition validation and
  pass-through/empty context and event behavior. Implementations specialize the
  generic functions; invalid phase transitions signal structured protocol
  conditions.
- Keep existing public `agent-run-state`/accessors and
  `context-controller`/`agent-context-*` symbols importable from `ailh-agent`
  through re-export, reducing consumer churn. Remove the old
  `src/agent/context-controller.lisp`; `src/agent/state.lisp` keeps the concrete
  run-state constructor and adapts protocol transition errors to the existing
  `invalid-agent-configuration` contract.
- The agent loop consumes protocol generic functions for context hooks,
  lifecycle observations, and tool lookup/dispatch. Concrete methods on `agent`
  and `session-event` live in `src/agent/runtime-protocol.lisp`; `run-agent`
  implements `agent-runtime-run`.
- Fake runtime conformance tests live in `t/agent/agent-protocol-tests.lisp`.
  An architecture guard requires `ailh-agent-protocol` to declare only the
  kernel import, and the package graph classifies it in the agent capability
  layer.

**Consequences:**

- The agent runtime loop can be implemented and tested against a small protocol
  without importing provider, session, or control implementations.
- Existing state/context symbols and behavior remain compatible for current
  consumers; R1-05 can move context specializations onto the protocol, and
  later control/persistence tasks can consume it without importing the concrete
  agent implementation.
- Transition validation is centralized and structured, with terminal/active
  phase rules covered by protocol tests and existing agent-loop tests.
- The production package graph gains `ailh-agent-protocol` (32 packages, 166
  edges, zero cycles). The public JSON/session wire and CLI/profile compatibility
  surfaces are unchanged.

## ADR-0105: Shared definition descriptor and versioned registry contract

**Status:** Accepted (R1-04)

**Context:** Agent lifecycle definitions, orchestration agent descriptors,
tool definitions, legacy/versioned workflows, security policies, and skills
each maintained separate identity/version fields, canonicalized data, digest
helpers, duplicate checks, and registry lookup behavior. There was no common
definition contract for identity, version, schema, source, owner, status,
lifecycle, or content hashing, and cross-domain definition consumers had to
know which concrete model or registry they were using.

**Decision:**

- Add the foundation package `ailh-definition-registry` under
  `src/foundation/definition-registry/` as a module of `ailh-foundation`. It
  imports only `ailh-kernel` (conditions and version comparison) and
  `ailh-platform` (locks); it has no concrete domain dependency.
- Define `definition-descriptor` with the shared contract fields: `id`,
  `kind`, `version`, `schema`, `source`, `owner`, `status`, `lifecycle`,
  `metadata`, `content`, and deterministic `content-hash`. `content-hash` is a
  64-bit FNV-1a hex digest over canonical data (`id`, `kind`, `version`,
  `schema`, `source`, `owner`, `metadata`, `content`); `status`, `lifecycle`,
  and the cached hash are excluded so lifecycle changes preserve definition
  identity. `definition-descriptor-data`/`from-data` provide a portable
  round-trip for later snapshot migration.
- Versioning uses three-part numeric SemVer-style strings (`MAJOR.MINOR.PATCH`)
  with default `0.1.0` for definitions without a native version. Existing
  domain versions and hashes remain unchanged; the shared descriptor exposes one
  canonical contract for new cross-domain consumers and future migration.
- Lifecycle statuses and transitions cover the RFC-0008 lifecycle (`:draft`,
  `:expanded`, `:validated`, `:compiled`, `:registered`, `:active`,
  `:deprecated`, `:disabled`, `:retired`, plus explicit failure states).
  `definition-descriptor-with-status` validates transitions, appends history,
  and preserves content hash; invalid transitions signal
  `invalid-definition-transition`.
- Add the generic adaptation protocol `definition-descriptor-of`. Domain
  packages specialize it for `agent-definition` and `agent-descriptor`
  (`:agent`, schema `:agent-definition-v1`/`:agent-descriptor-v1`, owners
  `:agent-lifecycle`/`:orchestration`), `tool-definition` (`:tool`,
  `:tool-definition-v1`, `:tools`), legacy `workflow` and `workflow-version`
  (`:workflow`, `:workflow-definition-v1`/`:workflow-version-v1`,
  `:orchestration`), `security-policy` (`:policy`, `:security-policy-v1`,
  `:security`; enabled/disabled maps to `:active`/`:disabled`), and `skill`
  (`:skill`, `:skill-v1`, `:orchestration`).
- Add thread-safe `definition-registry` keyed by `(kind id version)`. Identical
  id/version/content-hash registration is idempotent; different content for an
  existing key signals `duplicate-definition`. Multiple versions coexist and
  lookup without a version returns the latest using `compare-versions`.
  Registration never replaces an existing version; content changes require a
  new version. Lifecycle status updates are explicit registry operations.
- Map existing domain registry semantics in the contract inventory rather than
  replacing them in this task: agent/tool/workflow/skill/security registries
  remain compatibility facades, with consolidation assigned to R3-01, R3-03,
  R4-03, R4-04, and R4-05. Architecture tests classify the new package in the
  foundation layer and guard that it imports no concrete domain package.

**Consequences:**

- All five required definition families expose one inspectable descriptor
  contract without introducing a foundation-to-domain dependency.
- Versioning, duplicate handling, canonical content hashing, and lifecycle
  transitions are documented and covered by focused tests.
- `ailh-security` and `ailh-orchestration` now declare their direct
  `ailh-foundation` ASDF dependency, and `ailh-ir` adapts the shared tool
  definition in foundation. The production package graph becomes 33 packages,
  172 edges, and zero cycles.
- Existing CLI, profile, session, event wire, and domain registry behavior is
  unchanged; persistence snapshot migration to descriptor data remains R2-02.

## ADR-0106: Decouple pure context logic from the concrete agent via a protocol bridge

**Status:** Accepted (R1-05)

**Context:** `ailh-context` imported concrete `ailh-agent` classes, log
operations, event constructors, and agent accessors, so prompt/instruction,
token-budget, compaction, and artifact logic could not be used or tested
against protocol implementations. Agent-specific governance and event
integration were mixed into the same package as pure context primitives.

**Decision:**

- Extend `ailh-agent-protocol` with a small context log/event protocol. The
  marker class `agent-runtime-log` plus log generics
  (`agent-runtime-log-events`, `agent-runtime-log-model-messages`,
  `agent-runtime-log-length`, `agent-runtime-log-frozen-p`,
  `agent-runtime-log-append`), event payload accessors, and factory/append
  generics (`agent-runtime-append-compaction-event`,
  `agent-runtime-append-instruction-event`,
  `agent-runtime-make-artifact-event`) keep protocol package dependencies
  limited to `ailh-kernel`.
- Make pure `ailh-context` depend on `ailh-agent-protocol` plus shared
  `ailh-ir`/`ailh-llm` contracts only. Remove all `ailh-agent` imports;
  instruction sync, compaction, and artifact-to-event use protocol generics.
  Move overflow classification into `src/agent/context/overflow.lisp`.
- Add the agent-side `ailh-context-bridge` package under
  `src/agent/context-bridge/` (a module of the `ailh-agent` ASDF system after
  `context`). Its `events.lisp` specializes log/event generics for concrete
  `session-log` and agent events; `governor.lisp` owns `context-governor` and
  specializes the context-controller hooks, importing concrete agent state.
  `session-log` subclasses `agent-runtime-log`.
- Move `context-governor` exports from `ailh-context` to
  `ailh-context-bridge`; runtime and tests import the bridge package directly.
  Manual compaction passes NIL turn/step so log-only compaction events remain
  valid outside a turn boundary.
- Add an architecture test that permits `ailh-context` to depend only on
  kernel/platform/shared foundation contracts, shared IR, LLM, and
  `ailh-agent-protocol`, and forbids concrete agent/runtime/application
  packages.

**Consequences:**

- Pure context behavior is protocol-based and testable without the concrete
  agent runtime; existing context behavior, event wire formats, and CLI/profile
  compatibility are unchanged.
- The production package graph becomes 34 packages, 177 edges, and zero cycles;
  `ailh-context -> ailh-agent` and `ailh-context -> ailh-tools` are removed,
  and `ailh-agent` system loading order is protocol -> agent -> pure context ->
  context bridge.
- Agent-specific context governance and event/log specializations are isolated
  in one bridge package so later context extraction or alternative runtimes can
  replace them without changing pure context logic.


## ADR-0107: Protocol conformance fixtures and new-module contract registration checklist

**Status:** Accepted (R1-06)

**Context:** R1-01 through R1-05 established shared event, definition, and
agent runtime protocols, but conformance coverage was spread across domain test
files and there was no single sample showing a module using the contracts
end-to-end. New-module guidance also lacked an explicit list of contract
registration points.

**Decision:**

- Add a dedicated offline test module `t/conformance/` and FiveAM suite
  `:ailh-protocol-conformance` covering event codec/envelope/upcaster/handler
  conformance, definition descriptor/registry/lifecycle conformance, and agent
  runtime protocol conformance.
- Add a fixture sample module package `ailh-conformance-sample`
  (`t/support/conformance-sample-module.lisp`) that defines a domain model with
  a `definition-descriptor-of` adapter, a versioned event with encoder,
  decoder, upcaster, and projection handler in `ailh-event-registry`, and a
  runtime implementing the `ailh-agent-protocol` context hook, event query,
  tool dispatch, lifecycle observation, and run entry generics.
  `run-sample-module` exercises all three contracts end-to-end offline; the
  fixture package is test-only and not part of the production package graph.
- Extend `ailh-tests.asd`, `t/suite.lisp`, and the compliance test directory
  allowlist to register the conformance module.
- Add a `New-module checklist and contract registration points` section to
  `docs/developer-guide.md` covering ownership/package boundaries, conditions
  and error policy, event descriptor/codec/handler registration, definition
  adapter/registry registration, agent runtime protocol implementation,
  conformance fixtures/tests, and documentation/baseline updates. A
  conformance test checks that the checklist keeps these registration points
  documented.

**Consequences:**

- Event/definition/runtime contracts have focused offline conformance coverage
  independent of concrete providers, persistence, or control modules.
- New modules have one documented checklist and a working sample fixture to
  copy; production package graph and exported API metrics are unchanged.
- The conformance suite and full `./scripts/check.sh` gate catch contract
  regressions and stale registration guidance.


## ADR-0108: Extract persistence into a pure system with domain-owned adapter protocols

**Status:** Accepted (R2-01)

**Context:** Persistence protocols and stores lived inside the `ailh-session`
ASDF system and package `ailh-persistence` directly imported concrete
`ailh-session` and `ailh-agent` classes/accessors for the session event adapter
and recovery session scanning. This prevented persistence from loading
independently and blurred the boundary between reusable storage primitives and
session/agent integration.

**Decision:**

- Move the persistence source module from `src/session/persistence/` to
  `src/persistence/` and define the standalone `ailh-persistence` ASDF system
  (`ailh-persistence.asd`) depending only on `ailh-kernel` and
  `ailh-foundation`. Its package imports only kernel/platform contracts; it
  imports no agent, session, tool, LLM, control, runtime, or orchestration
  packages.
- Add `src/persistence/protocol.lisp` with the domain-neutral adapter protocol:
  `persistence-session-backend-p`, `persistence-session-backend-ids`,
  `persistence-session-backend-exists-p`, `persistence-session-read-events`,
  `persistence-session-append-extension-event`,
  `persistence-session-recover-backend`, and
  `persistence-session-event-record`. `session-event-store` and recovery
  scanning use only these generics.
- Keep the public `ailh-persistence` package facade and compatibility symbols
  (`session-event-store`, recovery manager session-backend slot/accessors, and
  existing conditions) unchanged for callers and tests. Move only concrete
  session/agent specializations into `src/session/persistence-bridge.lisp`,
  loaded by `ailh-session` after the session backend/handle definitions.
- Wire `ailh-persistence` into `ailh.asd`, `ailh-product`, `ailh-session`,
  `ailh-agent-lifecycle`, and `ailh-control` direct dependencies, plus compile,
  coverage, and architecture-test system/package lists. Preserve M33 session
  log/file formats and recovery behavior through the bridge.
- Add architecture guards requiring `ailh-persistence` package dependencies to
  be limited to kernel/foundation layer packages and requiring
  `ailh-persistence` system dependencies to exclude domain/application
  systems.

**Consequences:**

- Persistence can be loaded and tested independently of agent/session; the
  session bridge is a thin domain-owned adapter over the persistence protocol.
- The production package graph becomes 34 packages, 176 edges, and zero cycles;
  `ailh-persistence -> ailh-agent` and `ailh-persistence -> ailh-session` edges
  are removed, while `ailh-session -> ailh-persistence` is added.
- Session event-store, recovery, checkpoint, and replay behavior remain
  compatible; R2-02 can build codec/snapshot registration on the pure module
  without reverse domain dependencies.

## ADR-0109: Invert persistence-to-domain codecs with domain-owned snapshot/codec registration

**Status:** Accepted (R2-02)

**Context:** After R2-01, `ailh-persistence` no longer imported agent or session
packages, but persistent event payload encoding and definition snapshot content
were still hardcoded to generic copy/plist handling with domain serializers
called manually by agent-lifecycle. Session snapshots, agent definitions, and
orchestration descriptors/workflow versions had no common registration seam, so
new durable contracts would either duplicate serialization in persistence or
force reverse domain imports. The contract inventory still lacked an explicit
owner-domain codec registration point (DUP-EVT-03, DUP-COD-03).

**Decision:**

- Add `src/persistence/codecs.lisp` with a thread-safe
  `persistence-codec-registry` and versioned `persistence-codec` entries keyed
  by kind (`:event` or `:snapshot`), key, and version. Export
  `register-persistence-codec`, `register-persistence-event-codec`,
  `register-persistence-snapshot-codec`, `find-*`, `list-persistence-codecs`,
  `persistence-codec-count`, and encode/decode helpers; add structured
  `persistence-codec-error`, `invalid-persistence-codec`, and
  `duplicate-persistence-codec` conditions.
- Route `persistent-event-data` / `persistent-event-from-data` payloads through
  the registered event codec for the event type and schema version, falling
  back to the generic copied plist for unregistered compatibility event types.
- Add snapshot content helpers in `src/persistence/snapshot.lisp`:
  `encode-definition-snapshot-content`,
  `decode-definition-snapshot-content`, and
  `create-definition-snapshot-for-value`. Persistence stores normalized
  portable data only; it does not import or branch on domain classes.
- Register codecs from the owning domains in dedicated
  `persistence-codecs.lisp` components loaded with each domain:
  - `ailh-session`: `"session-snapshot"` using
    `encode-session-snapshot`/`decode-session-snapshot`;
  - `ailh-agent-lifecycle`: `"agent-definition"` using
    `agent-definition-data`/`agent-definition-from-data`, plus event payload
    codecs for the lifecycle event types emitted by the manager;
  - `ailh-orchestration`: `"orchestration-agent-descriptor"` and
    `"orchestration-workflow-version"` snapshot codecs plus orchestration
    durable event payload codecs (adds the direct
    `ailh-orchestration -> ailh-persistence` registration dependency).
- Update agent-lifecycle manager snapshot creation/restore to use the registered
  snapshot helpers while keeping snapshot ids, normalized content, and hashes
  compatible. Keep default subscriptions on the global registry with
  `with-persistence-codec-registry` for isolated tests.
- Extend architecture tests and the compliance path list to include the new
  persistence/domain files, require registration calls in owner modules, and
  explicitly reject persistence source references to
  agent/agent-lifecycle/session/orchestration/control/runtime packages.

**Consequences:**

- Persistence remains a standalone kernel/foundation-layer system with no
  reverse domain imports; session, agent-lifecycle, and orchestration own their
  payload/snapshot serialization and register it at load time.
- Event/session log, snapshot, checkpoint, and replay formats remain compatible;
  unregistered persistent event types still round-trip through the generic
  plist path, and codec registrations can be versioned or replaced explicitly.
- The production package graph becomes 34 packages, 177 edges, and zero cycles
  (adds `ailh-orchestration -> ailh-persistence`); exports grow to 5402 symbols
  across 334 files / 100492 lines. Existing memory/file and session backends
  remain unchanged for R2-03 store/backend consolidation.

## ADR-0110: Consolidate session stores on durable backends and the shared persistence adapter contract

**Status:** Accepted (R2-03)

**Context:** `ailh-session` carried two overlapping memory/file storage layers:
the M5 snapshot `session-store` implementations (`memory-session-store`,
`file-session-store`, one legacy `<id>.sexp` per session) and the M9 durable
event backends (`memory-session-backend`, `file-session-backend`, immutable
generations plus journals). Behavior and tests diverged per layer, the pure
`persistence-session-*` adapter contract only covered event backends, and
memory/file behavior was not exercised through one reusable contract. File
snapshot stores also owned their own serialization/atomic-write logic even
though `file-session-backend` already supported reading legacy snapshots.

**Decision:**

- Extend `src/persistence/protocol.lisp` with a shared domain-neutral session
  adapter contract: `persistence-session-adapter-p`,
  `persistence-session-adapter-kind`, `persistence-session-adapter-ids`,
  `persistence-session-adapter-exists-p`, and
  `persistence-session-adapter-delete`. Add the whole-snapshot capability
  (`persistence-session-snapshot-p`, `-save`, `-load`) and keep the event
  backend capability (`persistence-session-backend-p`,
  `persistence-session-backend-ids`, `-exists-p`,
  `persistence-session-read-events`, `-append-extension-event`,
  `-recover-backend`, `-event-record`). The default event-backend ids/exists
  methods delegate to the shared adapter contract.
- Specialize the shared adapter contract in
  `src/session/persistence-bridge.lisp` for both `session-backend` and
  `session-store`; snapshot store save/load delegate to
  `session-store-save/load`. Session backends advertise `:event-backend`,
  snapshot stores advertise `:snapshot-store`.
- Replace the independent M5 memory/file store implementations in
  `src/session/store.lisp` with `backend-session-store` compatibility facades
  over `memory-session-backend` and `file-session-backend`. Snapshot save
  imports the session into the backend as an event session and snapshot load
  reconstructs it through the shared log projections; memory stores retain
  insertion-order ids, and file stores delegate directory validation, file
  I/O, listing, deletion, and atomic generation/journal writes to the file
  backend. Move shared canonical-directory/I/O/read helpers into
  `src/session/store-util.lisp` and adjust the serial ASDF load order so
  migration and backends load before the compatibility store layer.
- Preserve the public `session-store` API, constructors, context helpers, and
  `file-session-store-directory`. Document the file-format migration:
  `file-session-store` saves now write the M9 `<id>/genN.sexp` plus
  `journal.sexp` format; legacy `<id>.sexp` version-1 snapshots remain readable
  through `file-session-backend` and `session-store-load`, are migrated by
  `migrate-session-data`, and are replaced by generation storage when saved
  through the compatibility store. Update `docs/persistence-backends.md`,
  architecture, contract inventory, and tests.
- Add `t/session/persistence-adapter-contract-tests.lisp` with one shared
  contract checker invoked for both memory and file snapshot stores and both
  memory and file event backends. Add architecture guards proving the
  compatibility stores delegate storage to the backends and that the bridge
  implements the shared adapter/snapshot contract.

**Consequences:**

- Memory/file session persistence now has one storage implementation per
  medium (`memory-session-backend`/`file-session-backend`); the M5 store API is
  a thin compatibility facade and memory/file tests share one adapter contract.
- Existing snapshot APIs and behavior remain available, with snapshot loads
  returning isolated reconstructed sessions from durable event logs. File
  stores write the v2 generation/journal format; legacy v1 `.sexp` files remain
  readable and migrate on save or write open, covered by compatibility tests.
- Package dependencies and the production package graph are unchanged
  (34 packages, 177 edges, 0 cycles); exports grow to 5410 symbols across 335
  source files / 100571 lines. This prepares shared persistence conformance
  tests in R2-05 without adding a second session storage implementation.

## ADR-0111: Extract shared content contracts, artifacts, spill, and attachments into `ailh-content`

**Status:** Accepted (R2-04)

**Context:** Multimodal attachments lived inside the `ailh-session` system as
the `ailh-attachments` package (`src/session/attachments/`), while artifact
metadata, memory/file content stores, and spill policy lived in the pure
`ailh-context` package (`src/agent/context/artifacts.lisp`). Both areas
duplicated content identity/locator formatting, digest handling, validation,
and corruption behavior, and the attachment code had no shared contract with
artifacts. Session therefore owned a content capability, and control/agent
consumers depended on two different modules for the same concern (DUP-CFG-02
and the R0-04 content/attachment duplication findings).

**Decision:**

- Add a standalone `ailh-content` system (`ailh-content.asd`,
  `src/content/`) depending only on `ailh-kernel`, `ailh-foundation`, and
  `ailh-llm` (package imports: config/kernel, LLM content blocks, and
  platform). It has no dependency on session, agent, persistence, tools, or
  control packages.
- Expose shared contracts in `src/content/contracts.lisp`: safe content ids,
  non-empty media-type tokens, 16-character hexadecimal digests, canonical
  FNV-1a `content-digest`, generic `content-locator-*` helpers, and
  `artifact-*`/`attachment-*` id/media/digest/locator predicates plus
  `make-artifact-locator`/`make-attachment-locator` builders. Locator-id
  resolvers accept the content object, a locator string, or a raw id without
  creating a compile-time dependency on the later-defined classes. Canonical
  digest printing uses standard I/O syntax and normalizes string leaves to
  character arrays so content identity cannot vary with SBCL base-string versus
  character-array representation; verification also accepts the previous
  base-string digest form so persisted artifact locators continue to resolve.
- Move artifact metadata, validation, reference/plist conversion, memory/file
  content stores, and spill policy into `src/content/content-store.lisp`
  under `ailh-content`. Enforce locator/id consistency, media/digest contract
  values, and artifact digest/id agreement for file content; missing entries
  signal `artifact-not-found`, while unreadable or digest-mismatched stored
  content signals the new structured `artifact-corrupt` condition. Invalid
  spill policies signal `invalid-spill-policy`.
- Move attachment base64/media helpers, immutable attachment model, bounded
  memory/file store, and content-block adapters into `src/content/` under the
  same package. `make-attachment` now validates digest format and requires the
  supplied digest to equal `octet-digest` over the bytes. Persisted attachment
  loading reads metadata with `*read-eval*` nil, rejects empty/trailing forms,
  verifies metadata id/filename agreement and byte digest, and fails closed with
  the new `attachment-corrupt` condition instead of silently skipping corrupt
  entries. Writes use temporary-file replacement with cleanup on failure, and
  `attachment-store-clear` removes persisted metadata/bytes files.
- Preserve the original attachment package surface as a compatibility package:
  `src/content/compat/package.lisp` defines `ailh-attachments` by importing and
  re-exporting the original attachment exports from `ailh-content`. New code
  should depend on `ailh-content`; the compatibility package is classified in
  the production package graph and adds one explicit
  `ailh-attachments -> ailh-content` edge.
- Migrate consumers: `ailh-context` now imports content conditions/artifacts,
  re-exports the previous facade for compatibility, removes duplicate
  content/artifact condition definitions, and keeps only the protocol-backed
  `artifact-to-event` bridge in `src/agent/context/artifacts.lisp`.
  `ailh-context-bridge`, `ailh-runtime`, `ailh-builtins`, and `ailh-services`
  import content/attachment symbols from `ailh-content`; `ailh-session` drops
  its `attachments` module; `ailh-agent`, `ailh-control`, `ailh-product`,
  `ailh.asd`, `scripts/check.sh`, `scripts/coverage-run.lisp`, and the coverage
  path filter load/cover the new system explicitly.
- Add `t/content/content-tests.lisp` in the `:ailh-content` suite covering
  shared identity/locator/media/digest contracts, artifact metadata
  validation, memory/file content-store resolution/missing/corrupt/cleanup,
  spill-policy validation, attachment identity/digest/store behavior,
  file-store persistence, corrupt bytes/metadata rejection, and cleanup. Add a
  content package-boundary architecture test and classify `ailh-content` in
  the capability layer; update compliance test-directory lists and test
  package imports.

**Consequences:**

- Artifact/content/attachment contracts are independent of session internals
  and load in a dedicated standalone system; session no longer owns a
  capability domain, and agents/control consume one shared content module.
- Compatibility is preserved for the existing `ailh-attachments` package API,
  the previous `ailh-context` artifact/content facade, and existing persisted
  base-string artifact locators; attachment `.meta`/`.bytes` and content
  `.content` file formats remain unchanged. New artifact ids use the normalized
  character-array digest form.
- Validation is stricter: artifacts require digest-contract values and
  matching locator ids; attachments require digest agreement with bytes;
  corrupt persisted content/attachments now fail closed with
  `artifact-corrupt`/`attachment-corrupt` instead of being ignored.
- The production package graph becomes 35 packages, 179 edges, and zero cycles
  (adds `ailh-content`, keeps `ailh-attachments -> ailh-content`, and adds
  content edges from context/context-bridge/builtins/runtime/services);
  exports are 5528 symbols across 338 source files / 101027 lines. These
  metrics are reflected in `docs/architecture-baseline.md` and
  `docs/package-dependencies.md`.

## ADR-0112: Add file-backed persistence stores and reusable memory/file conformance suite

**Status:** Accepted (R2-05)

**Context:** R2-01–R2-03 moved persistence and session stores behind explicit
protocols, but file durability existed only for state repositories,
checkpoints, definition snapshots, and the session backend/event adapter.
Outbox, inbox, idempotency, reconciliation, and runtime leases were
memory-only, tests were largely monolithic memory tests with scattered file
checks, and file path digests depended on SBCL's internal string
representation (the same logical string could produce different `prin1`-based
digests when passed as a base-string literal versus a formatted character
array). R2-05 requires reusable memory/file backend conformance and recovery
coverage suitable for future PostgreSQL adapters.

**Decision:**

- Add file-backed implementations alongside the existing memory protocols:
  - `file-outbox-store` (`src/persistence/delivery.lisp`);
  - `file-inbox-store` (`src/persistence/delivery.lisp`);
  - `file-idempotency-store` (`src/persistence/idempotency.lisp`);
  - `file-runtime-lease-store` (`src/persistence/model.lisp`);
  - `file-reconciliation-service` (`src/persistence/reconciliation.lisp`).
  Each store validates an absolute directory with `%canonical-directory`, uses
  per-store locks, persists portable S-expression record plists with
  `%atomic-write-sexp`, resolves records by digest-derived filenames, and
  enforces the same validation/status/epoch/decision semantics as its memory
  counterpart. Export constructors, classes, and directory readers from
  `ailh-persistence`.
- Move `inbox-process-once` and `call-with-idempotency` to generic defaults on
  `inbox-store`/`idempotency-store` so memory and file implementations share
  control-flow semantics. `call-with-idempotency` now returns the record
  returned by `idempotency-complete` (the completed persisted record), fixing
  file-backed result status while preserving memory behavior.
- Make file path digests independent of host string representation through
  `%path-digest` (`src/persistence/util.lisp`) using normalized canonical
  printing; `%resolve-digest-file-pathname` checks canonical paths first and
  falls back to legacy digest paths so existing persisted files remain
  discoverable. Public `persistence-digest` semantics for stored payload/content
  hashes remain unchanged for format compatibility.
- Add `t/session/persistence-conformance-tests.lisp` and the
  `:ailh-persistence-conformance` suite with reusable
  `pconf-check-*-contract` functions for state repositories, event stores,
  checkpoints, definition snapshots, outbox, inbox, idempotency, runtime leases,
  reconciliation, and session replay/export/fork. Apply every checker to both
  memory and file backends; file tests reopen stores and clean temporary
  directories with `session-with-temp-dir`. Add memory and file recovery
  scenarios covering definition snapshots, checkpoint selection, incomplete
  session runs/tasks, lease expiry/epoch fencing, unknown side-effect
  reconciliation, outbox/inbox/idempotency persistence, and file-store
  reopening. Reuse the conformance checkers for future PostgreSQL adapters.
- Update architecture, backend, contract inventory, roadmap, developer guide,
  package dependency notes, and baseline metrics. No package graph changes are
  introduced.

**Consequences:**

- Memory and file implementations now cover state repositories, checkpoints,
  definition snapshots, outbox/inbox, idempotency, runtime leases,
  reconciliation, and session replay/export/fork through one reusable contract
  suite; file stores survive reopening with atomic S-expression records.
- Existing memory behavior and stored hash semantics remain compatible; file
  lookups normalize path keys across string representations while retaining a
  legacy digest-path fallback for existing files. File stores use process-local
  locks and directory scanning rather than cross-process database locking.
- The production package graph remains 35 packages, 179 edges, and zero cycles;
  exports grow to 5543 symbols across 338 files / 101807 lines. Relational
  backends remain an optional future implementation that must pass the same
  conformance checkers.

## ADR-0113: Extract security protocols into the standalone `ailh-security` system

**Status:** Accepted (R3-01)

**Context:** M32 implemented principals, security requests, policy decisions
(with audit levels), policy management, and capability lifecycle under
`src/execution/security/`, but the code was compiled as a module inside
`ailh-execution`. That coupled the security protocol to the execution system's
load order and did not make the one-way boundary explicit: execution, tools,
agent, workflow/orchestration, and control/runtime consume security decisions,
while the security module must not depend on any execution backend or domain
implementation. R3-01 requires extracting `src/security/` with principal,
capability, policy, decision, and audit behavior covered independently.

**Decision:**

- Move the existing security sources unchanged to `src/security/`
  (`package.lisp`, `conditions.lisp`, `model.lisp`, `capability.lisp`) and add
  the standalone `ailh-security.asd` system. It depends only on `ailh-kernel`
  and `ailh-foundation` (platform and definition-registry live in those layers)
  and contains no execution backend implementation; principal/request, policy
  decision/audit-level, policy manager, and capability lifecycle contracts keep
  their existing public package and symbol surface.
- Remove the `security` module from `ailh-execution.asd` and make
  `ailh-execution` depend on `ailh-security`. Declare the explicit security
  protocol dependency in consumers that import or consume it: `ailh-tools`,
  `ailh-agent`, `ailh-orchestration`, `ailh-control`, and the `ailh-product`
  umbrella; load `ailh-security` before `ailh-execution` in `ailh.asd`,
  `scripts/check.sh`, and `scripts/coverage-run.lisp`, and include `src/security`
  in the coverage path filter.
- Add `t/security/security-tests.lisp` in the new `:ailh-security` suite
  covering policy-decision audit-level defaults/validation, restrictive
  combination and audit-level propagation, elevated high-risk/approval policy
  evaluation, decision data/explanation audit fields, and capability
  delegation/revocation/ancestor-revocation behavior. Register the module in
  `ailh-tests.asd`, `t/suite.lisp`, and compliance test-directory lists.
- Update architecture guards: add `ailh-security` to the canonical system list,
  assert its ASDF dependency boundary and the absence of the old
  `src/execution/security/` path, require consumer dependencies on security, and
  add a package-graph test that `ailh-security` imports only kernel/foundation
  packages and no execution/tools/agent/workflow/control package.

**Consequences:**

- Security contracts now load and test independently of execution backends;
  execution, tools, agent, workflow/orchestration, and control consume one
  explicit one-way protocol, and reverse imports fail architecture tests.
- Existing security API exports, condition hierarchy, policy evaluation,
  capability behavior, and policy definition descriptor adaptation are
  unchanged; callers continue to use the `ailh-security` package.
- The production package graph remains 35 packages, 179 edges, and zero cycles;
  exports remain 5543 symbols across 338 source files / 101807 lines (the
  security sources moved without line changes). Tests add the independent
  `:ailh-security` suite.

## ADR-0114: Unify authorization, governance, approval, constraints, and audit through one security entry

**Status:** Accepted (R3-02)

**Context:** R3-01 extracted `ailh-security`, but authorization, governance,
approval, constraints, and audit were still split across multiple paths:
`evaluate-policy` was called directly by tool pipeline, tool boundaries, and
execution service; tool pipeline owned one-shot guard/sandbox/approval ordering;
execution service combined decisions and enforced capability tokens separately;
workflow step/versioned approvals had standalone hook/durable logic; and control
approvals had no shared correlation id. Fail-closed timeout/error behavior and
audit correlation were therefore path-specific, and duplicate policy checks
could not be removed safely.

**Decision:**

- Add a domain-neutral security approval/governance protocol in
  `src/security/approval.lisp`: `security-approval-request` (original
  `security-request`, triggering `policy-decision`, context, metadata,
  correlation id), `security-approval-hook`/`request-security-approval` returning
  `(values approved-p reason)`, `function-security-approval-hook`, and
  `security-governance-hook`/`apply-security-governance-hook` (per-hook id,
  NIL/`T`/decision/decision-plist result); add
  `invalid-security-approval-hook` and `invalid-security-pipeline` conditions.
- Add `src/security/pipeline.lisp` with `security-decision-pipeline`,
  `make-security-decision-pipeline` (security manager, approval hook,
  approval policy `:ask`/`:never`/`:defer`, approval timeout, ordered governance
  hooks, audit sink), `authorize-security-request`, `security-decision-result`
  (initial/final decision, governance results, approval required/resolved/
  approved/requested/timed-out/reason, correlation id, constraints, audit
  record), and `security-audit-record` (single correlated audit plist with
  outcome/reason/approval status). The entry validates optional capabilities
  (preserving capability conditions), evaluates/combines policy decisions,
  invokes governance hooks until denial, resolves approval through the hook,
  `:resolved-approval` (durable decisions), `:never`, or `:defer`, merges
  obligations/constraints, derives a deterministic correlation id from request
  identity/metadata (caller override supported), and emits the audit record even
  on governance errors. Approval hook denial, timeout, signaled error, missing
  hook, and `:never` policy fail closed; governance hook errors fail closed
  after audit recording; `after-authorization` supports existing domain audit
  events without a second policy path.
- Route consumers through the entry and remove duplicate direct policy checks:
  - `tools:execute-tool-pipeline` and `authorize-tool-operation` call
    `authorize-security-request`; tool guards and sandbox resolution become
    governance hooks, guards/sandbox/approval order and observer events remain
    unchanged, approval hooks are adapted via `tool-security-approval-hook`, tool
    timeout obligations apply to handler timeouts, and permission/guard/approval/
    side-effect events carry the pipeline correlation id.
  - `execution-core:evaluate-execution-security`/`execute-with-service` call the
    same entry with service-level approval hook/policy/timeout, governance hooks,
    and audit sink; existing decisions are combined centrally, capability
    validation moves into the entry, decision obligations
    (`:timeout`/`:max-output-bytes`/resource-limit keys) merge into request
    timeout/resource limits before isolation planning, and result metadata
    carries `:security-correlation-id`/`:security-audit`.
  - Workflow legacy step and versioned approval activities route through
    `authorize-security-request` action `:workflow-approval` with
    `:force-approval-p`, workflow hook adapters, `:defer` waiting, and durable
    decisions supplied as `:resolved-approval`; workflow APIs accept optional
    `:security-manager`/`:principal`, and approval-decided events/decisions carry
    correlation ids.
  - Control approval remains the human transport/durable adapter; its hook is
    invoked through the central tool approval bridge, and `control-approval`
    records/snapshots carry the propagated `correlation-id`.
- Add focused tests in `t/security/security-tests.lisp` and
  `t/security/decision-pipeline-tests.lisp`: audit/constraint merge and
  correlation across approval/audit/governance; policy/governance denial,
  `:never`/missing hook, hook denial, approval timeout and error, governance
  error fail-closed behavior; `:defer`/resolved approval and capability
  validation; tool pipeline, execution service, versioned/legacy workflow
  approval, and control approval integration including correlation propagation.
  Update architecture guards to require `authorize-security-request` and reject
  direct `evaluate-policy` in tool pipeline/boundaries and execution service;
  fix architecture-test form nesting so the M31–M33 tests actually execute.

**Consequences:**

- There is one centralized authorization/governance/approval/constraint/audit
  path for tools, execution, workflow approvals, and control approval bridges;
  all failures/timeouts fail closed and produce correlated audit facts.
- Existing tool observer event order/types, workflow waiting/durable-resume
  semantics, execution service/profile/ledger behavior, control approval
  roundtrips, and public security/execution/tool hooks remain compatible;
  optional service/run keywords and metadata keys are additive.
- Production package graph remains 35 packages, 179 edges, and zero cycles;
  exports grow to 5602 symbols across 340 source files / 103130 lines. The
  `:ailh-security` suite covers the new pipeline and cross-domain integrations.

## ADR-0115: Move execution adapters and run-code execution into `ailh-execution-adapters`

**Status:** Accepted (R3-03)

**Context:** Terminal, browser/computer-use, worktree, and run-code adapter
configuration lived under `src/tools/execution-adapters/` inside the
`ailh-tools` ASDF system, even though `ailh-tools` owns the guarded tool
pipeline and execution adapters are an upper concrete layer over execution and
tool protocols. `run_code` runtime behavior also remained in
`src/control/builtins/advanced.lisp` beside tool definitions, preventing the
adapter/config tests from moving with an owner module. Keeping adapters in
`ailh-tools` meant the tools system transitively shipped concrete adapters and
could not depend on the execution protocol only.

**Decision:**

- Move the existing terminal, browser/computer-use, worktree, facade,
  configuration, condition, telemetry, and package sources from
  `src/tools/execution-adapters/` to `src/execution/adapters/`.
- Add the standalone `ailh-execution-adapters.asd` system with
  `:pathname "src/execution/adapters"`, depending on `ailh-kernel`,
  `ailh-foundation`, `ailh-security`, `ailh-execution` (execution core
  protocol), and `ailh-tools`. Remove the adapter module from
  `ailh-tools.asd`; `ailh-tools` continues to depend only on `ailh-execution`
  and imports no adapter implementation. Register the new system in
  `ailh.asd`, `ailh-control.asd` (consumer), `ailh-product.asd`, the
  `scripts/check.sh` clean-compilation list, and
  `scripts/coverage-run.lisp`.
- Extract run-code execution from the built-in handler into
  `src/execution/adapters/run-code.lisp`: add `run-code-adapter`,
  `make-run-code-adapter`, `run-code-adapter-config`, and
  `run-code-adapter-execute`, and let `advanced-execution` hold the adapter
  while preserving `advanced-execution-run-code-config`. The adapter owns
  configuration validation, language selection, bounded source checks,
  transient workspace script creation/cleanup, sandboxed `run-tool-process`
  execution, timeout/output constraints, telemetry, and formatted output;
  `code-execution-error` wraps adapter validation failures fail-closed. The
  built-in `run_code` handler resolves the active/relative workspace paths and
  maps `code-execution-error` to `builtin-tool-error`, preserving existing
  tool error conditions and output format.
- Move `t/tools/m25-advanced-tests.lisp` to `t/execution/m25-advanced-tests.lisp`,
  register it in the `execution` test module, and add
  `t/execution/execution-adapter-tests.lisp` covering fail-closed run-code
  adapter validation/configuration. Update architecture tests to require the
  new system, reject the old `src/tools/execution-adapters/` tree and any
  adapter import in `src/tools/`, verify `ailh-execution-adapters` depends on
  execution/tools/security protocols without control/product edges, and keep
  the canonical system naming list current. Update the builtins package imports
  and dependency exception ownership (R3-04 remains).

**Consequences:**

- `ailh-tools` contains only tool contracts, permissions, approvals, sandbox
  boundaries, guarded pipeline, and local-process execution boundary; concrete
  adapters and their configuration live under `src/execution/adapters/` in a
  separate loadable system consumed by control/runtime.
- Existing terminal/browser/worktree/run_code behavior, permissions, approval,
  sandbox, telemetry, and output projection remain compatible; the run-code
  adapter is directly testable and fail-closed on invalid configuration/source.
- Production package graph remains 35 packages, 179 edges, and zero cycles;
  exports grow to 5607 symbols across 341 source files / 103201 lines. The
  `:ailh-execution-adapters-m25` suite covers moved adapter/config tests and
  the new run-code adapter validation.

## ADR-0116: Extract first-party builtins into the standalone `ailh-builtins` system

**Status:** Accepted (R3-04)

**Context:** M20/M25 built-in tool definitions, handlers, web configuration,
and catalog registration still lived under `src/control/builtins/` as a
`ailh-control` module, even though builtins are first-party capability tools
and `make-runtime` only needs their public registration API. Keeping builtins
inside the control system meant the capability code was compiled and loaded as
part of the control plane instead of an independent system with an explicit
one-way dependency boundary.

**Decision:**

- Move all builtin sources (`package`, `conditions`, `util`, `web-config`,
  `filesystem`, `image`, `process`, `advanced`, `web`, `interaction`,
  `catalog`) from `src/control/builtins/` to `src/builtins/` and add the
  standalone `ailh-builtins.asd` system. It depends on `ailh-kernel`,
  `ailh-foundation`, `ailh-security`, `ailh-content`, `ailh-tools`, and
  `ailh-execution-adapters`; it declares no dependency on `ailh-control`,
  `ailh-runtime`, or other application/UI systems.
- Remove the `builtins` module from `ailh-control.asd`; add `ailh-builtins` as
  an explicit control/product dependency and register it in `ailh.asd`,
  `scripts/check.sh`, `scripts/coverage-run.lisp`, and the coverage path
  filter. `make-runtime` remains the composition root that calls
  `register-builtin-tools`, which registers definitions, handlers, and
  permissions only through the public `tool-registry`/`tool-executor` APIs.
- Move `t/tools/builtins-m20-tests.lisp` to
  `t/builtins/builtins-m20-tests.lisp`, add the `builtins` test module to
  `ailh-tests.asd` and compliance test layout, and add a focused test proving
  `register-builtin-tools` populates plain public registry/executor instances.
- Update architecture guards to require the standalone system, reject the
  old `src/control/builtins/` path and any `ailh-control`/`ailh-runtime`
  import in builtins sources, assert control/product dependencies, and check
  package dependencies stay free of application/UI targets. The temporary
  `ailh-builtins -> ailh-execution-adapters` concrete-adapter allowlist entry
  moves to R6-06 closeout ownership while the advanced execution facade is
  still consumed.
- Serialize default `agent-result` ID generation in orchestration with a
  platform lock because the full suite exposed a parallel coordination race in
  thread-unsafe `gensym` counters; explicit IDs and result behavior remain
  unchanged.

**Consequences:**

- Builtins can be loaded, tested, and registered independently of
  `ailh-control`; runtime still owns assembly and calls the public registration
  entry, while control no longer owns builtin definitions or handlers.
- Existing built-in tool ids, permissions, approvals, sandbox enforcement,
  web/search behavior, advanced execution integration, and CLI/acceptance
  behavior remain compatible.
- Production package graph remains 35 packages, 179 edges, and zero cycles;
  exports remain 5607 symbols across 341 source files / 103208 lines (builtin
  sources moved without API changes; result-ID serialization adds lines).

## ADR-0117: Security and execution conformance suite for fail-closed policy, limits, audit, and portability

**Status:** Accepted (R3-05)

**Context:** R3-01 through R3-04 established standalone security protocols,
one unified decision/approval pipeline, separate execution adapters, and
standalone builtins. Conformance assertions for those boundaries were spread
across M25/M32, security, tool, and architecture tests, without one explicit
suite covering the R3 acceptance surface: no policy/approval bypass, uncertain
policy failure, timeout/cancellation, sandbox/quota policy, audit correlation,
external adapter errors, and containment of platform-specific code.

**Decision:**

- Add `t/execution/security-execution-conformance-tests.lisp` with the
  `:ailh-security-execution-conformance` FiveAM suite (registered in
  `t/suite.lisp` and the `execution` module of `ailh-tests.asd`). It runs as
  part of the default `:ailh` suite and uses only deterministic offline
  fixtures: fake platform timeout injection, cancellation tokens, temporary
  workspaces, disabled adapters, and fake sandbox/runtime adapters.
- Cover allowed-with-constraints, denied, invalid/uncertain, policy-error,
  approval-denied, and guard-denied tool paths while proving handlers,
  approvals, and backends are never invoked on failure; execution service
  profile, isolation, quota, ledger-budget, resource-limit, active-capability
  cancellation, and failure-cleanup paths; sandbox path/backend/network
  policy independent of permission declarations; shared audit correlation
  across `authorize-security-request`, tool observer events, and execution
  result metadata; and browser/computer adapter errors both directly and
  through guarded built-in tool execution.
- Add a production-source guard over `src/security/`, `src/execution/`,
  `src/tools/`, and `src/builtins/` rejecting host-specific literals
  (`sb-*`, `#+sbcl`, direct time/sleep calls), plus fake runtime/platform
  checks proving behavior delegates to injectable adapters. This complements
  the existing architecture-level host-extension confinement test.
- No production behavior, package API, ASDF system dependency, or persisted
  format changes are introduced; only test registration, explicit test-package
  imports, and the new suite are added.

**Consequences:**

- Regressions in fail-closed ordering, timeout/cancellation, quota/isolation,
  audit correlation, external adapter failure handling, or host literal
  containment fail the default suite with focused assertions instead of only
  broader integration coverage.
- The suite adds 9 tests and 139 checks; production package graph metrics
  remain 35 packages, 179 edges, 0 cycles, and 5607 exports across 341 source
  files / 103208 lines.
- Future identity/authorization/trust and governance/oversight seams (R3-06)
  can extend this suite with their policy and audit correlation cases without
  adding a new test module.

## ADR-0118: Document RFC-0017/RFC-0018 identity, trust, and governance extension seams without implementing them

**Status:** Accepted (R3-06)

**Context:** RFC-0017 defines an identity/tenant/authentication/authorization/
capability/delegation/trust plane and RFC-0018 defines a governance/risk/
human-oversight/policy-lifecycle/production/emergency plane. R3-01 through
R3-05 established the standalone security protocol, unified decision pipeline,
execution adapter boundary, and conformance suite, but did not record where
future RFC-0017/RFC-0018 work attaches. Implementing those future managers now
would bundle unimplemented scope into R3 and blur the authorization/governance
and execution-adapter boundaries.

**Decision:**

- Add an "extension seams" section to `docs/architecture.md` mapping each
  current contract (`security-principal`/`security-request`, `security-manager`/
  `policy-decision`, `capability`, governance/approval hooks, audit record,
  execution consumers) to future RFC-0017/RFC-0018 attachment points,
  invariants, dependency direction, and explicit current non-goals.
- Add developer guidance and a new-module checklist item to
  `docs/developer-guide.md` covering identity/tenant/trust inputs,
  authorization-versus-governance separation, and the prohibition on policy or
  identity logic inside `src/execution/adapters/`, execution backends, tool
  handlers, or model prompts.
- Expand protocol docstrings/comments in `src/security/package.lisp`,
  `model.lisp`, `capability.lisp`, `approval.lisp`, `pipeline.lisp`,
  `src/execution/execution-core/{package,backend,service}.lisp`,
  `src/execution/adapters/{package,execution}.lisp`, and
  `src/tools/{package,boundaries}.lisp` so the extension seams and
  non-extension boundaries are visible next to the public protocols.
- Add a focused documentation conformance test in
  `t/conformance/protocol-conformance-tests.lisp` checking the extension-seam
  section/guidance and key class/function docstrings identify RFC-0017/RFC-0018
  seams.
- Do not add runtime classes, generic functions, registries, ASDF systems,
  package exports, or feature implementations. Keep authorization
  (`security-manager`/`policy-decision`) and governance (`security-governance-hook`/
  `security-approval-hook`/audit sink) as separate phases of
  `authorize-security-request`; execution adapters consume the final decision
  and constraints only.

**Consequences:**

- Future identity/tenant/trust and governance/oversight modules have explicit
  owner boundaries and public attachment points: they import `ailh-security`,
  feed validated request/principal/capability inputs into the unified pipeline,
  or implement governance/approval hooks and audit sinks. Authorization and
  governance remain separate, fail closed, and outside execution adapters.
- No behavior, interface, system dependency, or serialized format changes;
  only documentation, protocol comments, and a documentation guard are added.
  Production metrics remain 35 packages, 179 edges, 0 cycles, 5607 exports
  across 341 source files / 103329 lines (source line count grows only from
  protocol comments/docstrings; capability.lisp remains below the 1000-line
  limit at 811 lines).
- Future RFC-0017/RFC-0018 schema changes must version/migrate request,
  decision, audit, capability, approval, or policy data and add focused tests
  to the existing security and conformance suites.

## ADR-0119: Audit orchestration exports and approve the R4 split facade and export budgets

**Status:** Accepted (R4-01)

**Context:** `ailh-orchestration` was the largest export surface with 675
`:export` entries (673 unique external symbols after duplicate audit) and
mixed protocol, task/registry, coordination, durable workflow, skills,
subagent, and product-adapter responsibilities in one package. R4-02 through
R4-05 move these responsibilities into separate owners, so R4-01 needs an
exhaustive, reviewable ownership map and an explicit export budget before code
is moved. Without an enforced plan the split could drift, re-export internal
helpers, or silently grow the core facade.

**Decision:**

- Classify all 673 unique external symbols into seven disjoint ownership
  groups: protocol (133), task/registry (123), coordination (135), workflow
  (105), skills (62), subagent (80), and product-adapter (35), and document the
  complete symbol mapping in `docs/orchestration-split-plan.md`.
- Approve exact target facade lists and budgets: protocol 132, task/registry
  117, coordination 134, workflow 102, skills 56, subagent 80, and
  product-adapter 35 (656 exports total). The approved package targets are
  `ailh-orchestration` 463 exports (383 core plus 80 retained subagent),
  `ailh-workflow` 102, `ailh-skills` 56, and the product adapter 35.
- Exclude only implementation helpers or moved product wiring from the target
  facades: `handoff-request-transition`, six task/planning/job tool
  definition/handler builders, `coordination-run-extension-events`, three
  workflow event/payload helpers, and six skill context-key/catalog internal
  helpers. Public value types, constructors, primary operations, extension
  protocols, projections/restores, and structured conditions remain in the
  approved facades.
- Remove the two duplicate `:export` entries in
  `src/orchestration/package.lisp` (`subagent-provider-id` and `task-error`)
  without changing the external symbol set, refreshing the reproducible
  baseline from 675/5607 to 673/5605 orchestration/total exports.
- Record the R4-02 through R4-06 migration sequence and dependency rules in
  the split plan, and add `t/architecture/orchestration-export-budget-tests.lisp`
  to verify the mapping is exhaustive and disjoint, package exports are
  duplicate-free and bounded by the audited ceiling, facade lists are subsets
  of the mapping with exact budgets, package budgets equal facade totals, and
  the plan is linked from the roadmap, architecture, baseline, contract
  inventory, and developer guide.
- Keep current public exports available until the corresponding R4-03/R4-04/
  R4-05 extraction moves the owner; excluded helpers become internal or move
  with the product adapter at that time. Do not change runtime behavior,
  durable event/descriptor schemas, or file formats in R4-01.

**Consequences:**

- R4-02 through R4-05 have an explicit ownership and facade contract: product
  glue moves to the application/control layer, workflow and skills become
  independent systems, and orchestration core is reduced to a 463-export
  package facade without losing reviewed public contracts.
- Architecture tests fail on mapping drift, duplicate exports, a re-exported
  excluded helper, facade symbols outside their audited group, or budget
  mismatches; future extraction tasks must update the plan and tests together.
- No runtime behavior or interface is removed in R4-01; only duplicate export
  declarations are cleaned. Baseline metrics remain 35 packages, 179 edges,
  0 cycles, and 341 source files / 103329 production lines, with total exported
  symbols reduced from 5607 to 5605 and `ailh-orchestration` from 675 to 673.
- The two removed duplicate entries did not change the external symbol set, so
  no consumer or compatibility migration is required. Future facade removals
  remain gated on R4-03/R4-04/R4-05 and on updating affected tests.

## ADR-0120: Move orchestration product integration into an application-layer product adapter (R4-02)

**Status:** Accepted (R4-02)

**Context:** R4-01 approved moving the 35-export `product-adapter` group out
of `ailh-orchestration` in R4-02, along with the six model-facing
task/planning/job tool builders. The product runtime, tool wiring, workflow
descriptor loading, and product projections still lived in orchestration files
and relied on private orchestration helpers. Keeping them there would leave
orchestration core coupled to runtime/control product glue and prevent the
approved facade reduction.

**Decision:**

- Move the product integration implementation into a dedicated application-layer
  package `ailh-product-adapter` under `src/product-adapter/` inside
  `ailh-control.asd`. Load order is package, support, runtime,
  planning/job-task/subagent/workflow tool wrappers, combined tools, and
  projection. The package exports the approved 35-symbol product facade.
- Keep the product adapter dependent only on public capability/protocol APIs:
  `ailh-orchestration`, `ailh-tools`, `ailh-agent`, `ailh-session`,
  `ailh-platform`, and `ailh-kernel`. It must not import `ailh-control`,
  `ailh-runtime`, `ailh-services`, `ailh-cli`, or `ailh-product`.
- Move the task/planning/job model-tool definition and handler builders out of
  `task.lisp`/`planning.lisp` with the product adapter; they are internal to
  `ailh-product-adapter`. The product adapter also owns local task/job
  projection helpers and the lazy skill handler implementation over public
  skill/orchestration contracts.
- Promote 11 reviewed orchestration read accessors needed by the external
  product adapter to the public facade instead of accessing internals:
  `task-title`, `job-kind`, `job-manager-jobs`, `managed-subagent-name`,
  `managed-subagent-provider-id`, `managed-subagent-task`,
  `managed-subagent-forked-p`, `managed-subagent-scope`,
  `managed-subagent-agent`, `subagent-manager-max-active-subagents`, and
  `subagent-manager-max-depth`. Amend the approved split-plan budgets from
  463/656 to 474 orchestration / 667 total target exports (mapping 684).
- Remove product/runtime/control references from orchestration sources and
  update the roadmap, architecture, developer guide, contract inventory,
  baseline, package dependency graph, and split plan accordingly.
- Add architecture boundaries that reject moved product files in orchestration,
  reject product/control references in orchestration sources, assert the
  product adapter exports its 35-symbol facade, and keep the one-way dependency
  direction.

**Consequences:**

- Product runtime, model tools, workflow loading, and product projections now
  live in `ailh-product-adapter`; orchestration core has no product/control
  glue and exports 643 current symbols (approved R4-05 package budget 474).
- `ailh-control`, `ailh-runtime`, and `ailh-services` depend one-way on
  `ailh-product-adapter` and public orchestration facades; no cycle or
  capability-to-application edge is introduced.
- The only public API additions are the 11 read accessors promoted for the
  adapter; they are documented in the split plan and counted in the updated
  budget. No CLI, protocol schema, session format, or durable event format
  changes are introduced.
- Baseline metrics become 36 packages, 188 edges, 0 cycles, 5610 exported
  symbols, 343 source files / 103513 production lines; `ailh-product-adapter`
  exports 35 symbols and `ailh-orchestration` exports 643.

## ADR-0121: Extract workflow into a standalone capability package (R4-03)

**Status:** Accepted (R4-03)

**Context:** R4-01 approved extracting the 105-symbol workflow group from
`ailh-orchestration` with a 102-symbol facade. Workflow definitions, sequential
and versioned DAG execution, durable projections, approvals, timers/signals,
retry/compensation, conditions, and persistence codecs still lived in
orchestration and relied on its private validation/safe-data/event helpers.
Keeping them there prevented independent workflow evolution, mixed workflow
codec ownership into orchestration, and left product/runtime consumers importing
workflow APIs through the orchestration monolith.

**Decision:**

- Add standalone ASDF system `ailh-workflow` under `src/workflow/` with package
  `ailh-workflow`, loading `package`, `conditions`, `support`,
  `workflow-definition`, `workflow-run`, `workflow-version-definition`,
  `persistence-codecs`, `workflow-version-events`,
  `workflow-version-activity`, and `workflow-version-run` serially.
- Export exactly the approved 102-symbol workflow facade; keep
  `workflow-extension-events`, `workflow-version-extension-events`, and
  `workflow-version-signal-payload` internal as approved in R4-01. Move
  workflow conditions into `src/workflow/conditions.lisp` while retaining
  `workflow-error` as an `orchestration-error` subclass for condition-hierarchy
  compatibility.
- Give workflow local support helpers for safe-data copying, metadata/plist
  validation, digests, and extension-event append/projection so workflow source
  imports no orchestration internals. Import only public orchestration budget,
  skill, and base-condition contracts until skills extraction in R4-04.
- Move the workflow definition descriptor adapters and workflow persistence
  codecs with the workflow package. `"orchestration-workflow-version"` remains
  the historical snapshot source reference so existing stored snapshots remain
  readable; snapshot and `:workflow`/`:workflow-version` event codec ownership
  is now `:workflow`. Orchestration codec registration retains only
  orchestration descriptor/event codecs.
- Remove workflow files, exports, conditions, and codec registrations from
  `ailh-orchestration`; add `ailh-workflow` before product/control consumers in
  the ASDF load list, add it to `ailh-control`/`ailh-product` dependencies, and
  update product-adapter/runtime/test package imports to the workflow facade.
- Update architecture/export-budget tests and the split plan: orchestration
  current exports drop from 643 to 538 (target 474), workflow exports 102,
  mapping stays 684 and total approved facade stays 667. Add R4-03 boundary
  checks for file ownership, system dependencies, no orchestration internals,
  facade size, and codec/condition relocation.

**Consequences:**

- Workflow can be loaded and tested independently through `ailh-workflow`
  (`src/workflow/`) while depending only on capability/protocol packages and
  public orchestration budget/skill contracts; orchestration has no workflow
  file, export, codec, or system dependency and no cycle is introduced.
- Product adapter and runtime import workflow APIs from `ailh-workflow`; the
  existing workflow APIs, durable event shapes, projection/resume behavior, and
  snapshot source reference remain compatible. Only codec owner metadata
  changes to `:workflow` for newly registered workflow codecs.
- Baseline metrics become 37 packages, 199 edges, 0 cycles, 5607 exported
  symbols, 347 source files / 103760 production lines; `ailh-orchestration`
  exports 538 and `ailh-workflow` exports 102.

## ADR-0122: Extract skills into a standalone capability package (R4-04)

**Status:** Accepted (R4-04)

**Context:** R4-01 approved extracting the 62-symbol skills group from
`ailh-orchestration` with a 56-symbol facade. Skill definitions, registries,
selection, descriptor loading, layered catalogs, lazy loader tool binding, and
the skill definition adapter still lived in orchestration and relied on its
private validation/log-event helpers and condition hierarchy. That coupling
prevented skills from being loaded and tested independently and kept workflow,
product-adapter, and runtime consumers importing skill APIs through the
orchestration monolith.

**Decision:**

- Add standalone ASDF system `ailh-skills` under `src/skills/` with package
  `ailh-skills`, loading `package`, `conditions`, `support`, `skill`, and
  `skill-catalog` serially. It depends only on kernel/foundation, LLM, tools,
  agent, and session protocols and has no orchestration, workflow, or
  control/runtime dependency.
- Export exactly the approved 56-symbol skills facade; keep the six approved
  context-key/catalog helpers internal:
  `+skill-registry-context-key+`, `skill-catalog-add-layer`,
  `skill-catalog-remove-layer`, `skill-catalog-layer-of`,
  `skill-catalog-injected-p`, and `invalidate-skill-catalog-visibility`.
- Move skill conditions into `src/skills/conditions.lisp` as subclasses of
  `harness-error` so skills is independent of orchestration while condition
  names, readers, reports, and behavior remain unchanged. Move skill-local
  validation, UTF-8, and durable instruction-event helpers into
  `src/skills/support.lisp`; the skill context key retains its historical
  keyword value for context compatibility.
- Move the skill definition descriptor adapter with skills and change its
  owner metadata to `:skills`. Keep `skill.sexp` as a safe property-list
  descriptor format; no durable session/event/schema format changes are
  introduced.
- Remove skill files, exports, conditions, and the definition adapter from
  `ailh-orchestration`; add `ailh-skills` before workflow/control/product
  consumers in the ASDF load list and dependencies; update workflow,
  product-adapter, runtime, and test package imports to the skills facade.
- Update architecture/export-budget tests and the split plan: orchestration
  current exports drop from 538 to 476 (target 474), skills exports 56,
  mapping stays 684 and approved facade total stays 667. Add R4-04 boundary
  checks for file ownership, system dependencies, no orchestration internals,
  facade size, package imports, and condition relocation.

**Consequences:**

- Skills can be loaded and tested independently through `ailh-skills`
  (`src/skills/`) with no orchestration, workflow, or control dependency.
  Workflow, product-adapter, and runtime consume the public skills facade;
  orchestration contains no skill files or exports and does not depend on
  skills.
- Skill behavior, selection, catalog layering, lazy loading, descriptor
  format, condition names/readers, and context helper behavior remain
  compatible. Only codec-like owner metadata for the skill definition
  descriptor changes to `:skills`, and `skill-error` now derives from
  `harness-error` instead of `orchestration-error`.
- Baseline metrics become 38 packages, 208 edges, 0 cycles, 5601 exported
  symbols, 350 source files / 103873 production lines; `ailh-orchestration`
  exports 476 and `ailh-skills` exports 56.

## ADR-0123: Slim orchestration core and split responsibilities (R4-05)

**Status:** Accepted (R4-05)

**Context:** After R4-02/R4-03/R4-04, `ailh-orchestration` contained only the
approved protocol, task/registry, coordination, and retained subagent groups,
but its 476 exported symbols still exceeded the approved 474-symbol facade by
two internal helpers (`handoff-request-transition` and
`coordination-run-extension-events`). Several orchestration files also remained
large multi-responsibility modules (up to 931 lines), making ownership and
modification difficult even though they were within the 1000-line compliance
limit.

**Decision:**

- Remove the final two non-facade exports from `src/orchestration/package.lisp`
  and keep `handoff-request-transition` and
  `coordination-run-extension-events` internal. The M35 durable-run test uses
  module-internal qualified access for the latter; no public API behavior or
  durable event/projection format changes.
- Split orchestration source files by responsibility while keeping one
  `ailh-orchestration` package and serial loading in `ailh-orchestration.asd`:
  - results: `agent-result.lisp`, `result-conflicts.lisp`,
    `result-aggregation.lisp`;
  - tasks: `task.lisp`, `task-projection.lisp`, `task-store.lisp`;
  - shared context: `shared-artifact.lisp`, `blackboard.lisp`,
    `blackboard-projection.lisp`;
  - selection/budget: `selection.lisp`, `budget-feedback.lisp`;
  - strategies: `coordination-strategy.lisp`,
    `coordination-strategy-selection.lisp`,
    `coordination-strategy-dispatch.lisp`, `coordination-strategies.lisp`,
    `coordination-strategies-review.lisp`,
    `coordination-strategies-blackboard.lisp`,
    `coordination-strategies-dynamic.lisp`;
  - groups: `group-member.lisp`, `group.lisp`, `group-registry.lisp`,
    `group-projection.lisp`;
  - subagents: `subagent-provider.lisp`, `subagent-runtime.lisp`,
    `subagent-local-provider.lisp`, `subagent-handles.lisp`.
- Enforce the approved 474-symbol orchestration facade in the existing export
  budget test and add R4-05 architecture guards for split-file presence, the
  600-line module bound, internal-only excluded helpers, and absence of
  orchestration dependencies or references to workflow, skills, product
  adapter, or control/runtime/services packages.
- Update the split plan, roadmap, architecture, developer guide, contract
  inventory, and baseline metrics. No workflow/skills/product code or durable
  formats move in this task.

**Consequences:**

- `ailh-orchestration` matches its approved 474-symbol facade; the module now
  has 40 source files with every file at most 600 lines. Orchestration keeps
  only protocol, task/registry, coordination, and retained subagent
  responsibilities and has no dependency on `ailh-workflow`, `ailh-skills`,
  `ailh-product-adapter`, or control/runtime/services.
- Public behavior, condition hierarchy, projection/restore semantics, durable
  event shapes, and session/codec compatibility remain unchanged. Only the two
  excluded helpers become non-external; tests that need the durable
  coordination-run helper use internal qualified access.
- Baseline metrics become 38 packages, 208 edges, 0 cycles, 5599 exported
  symbols, 368 source files / 103926 production lines; `ailh-orchestration`
  exports 474 symbols.

## ADR-0124: Add orchestration, workflow, and skills conformance suite (R4-06)

**Status:** Accepted (R4-06)

**Context:** R4-02 through R4-05 extracted product integration, workflow, and
skills from orchestration, slimmed the orchestration facade to 474 symbols,
and split large orchestration files by responsibility. The remaining R4
acceptance requirement was an offline, deterministic conformance suite proving
scheduling, DAG validation, durable recovery, approvals, and skill selection
behavior across the extracted modules, plus an explicit cross-module
dependency guard.

**Decision:**

- Add `t/conformance/orchestration-conformance-tests.lisp` with the
  `:ailh-orchestration-conformance` FiveAM suite and register it in
  `ailh-tests.asd` and `t/suite.lisp`.
- Cover:
  - deterministic orchestration scheduler FIFO/priority planning, bounded waves,
    graph completion, repeated-run equivalence, and task DAG validation
    (duplicates, unknown blockers, cycles, CAS conflicts, transition legality);
  - versioned workflow DAG validation, hash/tamper checks, deterministic
    skipped-branch execution order, and projection stability;
  - durable recovery through session-log encode/decode round-trips for task
    projections and waiting timer workflow runs, including resumed execution;
  - workflow approval boundaries (durable wait/approve/deny decisions,
    decision persistence, hook approve/deny, and completed-run resume rejection);
  - deterministic skill selection scoring, registration-order tie breaking,
    limits, prompt rendering, error conditions, and scoped overrides;
  - system dependency, source import, and public facade guards across
    `ailh-orchestration`, `ailh-workflow`, and `ailh-skills`.
- Keep the suite offline and deterministic with local session logs only; do not
  create temporary files, use live providers, or depend on another test file's
  helper definitions.
- Update the roadmap, split plan, architecture, developer guide, contract
  inventory, and this ADR. No production code, public facade, package
  dependency, or durable format changes.

**Consequences:**

- The default `ailh-tests` run and `./scripts/check.sh` gate include the R4-06
  conformance suite, protecting scheduling, DAG, recovery, approval, selection,
  and dependency boundaries against regressions.
- The tests run deterministically offline and leave no global or filesystem
  state; production metrics and facade budgets remain unchanged.

## ADR-0125: Extract observability into a standalone system with provenance/cost hooks and evaluation seams (R5-01)

**Status:** Accepted (R5-01)

**Context:** `ailh-observability` existed only as a package/module inside
`ailh-control` even though architecture documents described it as a separate
system. The observability implementation already stayed independent of provider
and control internals, while provenance and cost contracts from RFC-0011 and
future evaluation/quality attachment points had no explicit owner. Keeping
observability under control forced capability packaging and tests to treat
control as its owner and made boundaries hard to enforce.

**Decision:**

- Extract `src/control/observability/` into the standalone `ailh-observability`
  ASDF system under `src/observability/` with serial components: `package`,
  `conditions`, `support`, `otlp`, `telemetry`, `telemetry-bridge`,
  `provenance`, and `cost`. Dependencies are limited to `ailh-kernel`,
  `ailh-foundation`, and `ailh-session`; `ailh-control` and `ailh-product`
  depend on it instead of hosting its module, and `ailh.asd`, `scripts/check.sh`,
  and `scripts/coverage-run.lisp` register it for loading/coverage.
- Keep generic telemetry context, records, bounded collector, and exporter
  protocol in `ailh-foundation` (`ailh-telemetry`). The observability system owns
  only the session-event span/metric bridge, OTLP/HTTP JSON exporters
  (`otlp-exporter`, `otlp-telemetry-exporter`), provenance/cost records, and
  their hook protocols.
- Add RFC-0011-inspired `provenance-record` and `cost-record` CLOS records with
  strict validation, safe-data metadata copies, portable data roundtrips, and
  deterministic telemetry attributes. Add explicit `provenance-hook`/`cost-hook`
  protocols and `collect-provenance-records`/`collect-cost-records` with
  injected `:hooks` (no global mutable hook registry), plus deterministic
  `aggregate-cost-records` totals/counts. New conditions
  `invalid-provenance-record`, `invalid-cost-record`, and
  `invalid-observability-hook` derive from `observability-error`, and a bounded
  shared validation/support module prevents duplication.
- Document future evaluation and quality seams in architecture and
  `docs/observability.md`: future `future-evaluation`/`future-quality` modules
  consume session/telemetry/provenance/cost records through injected hooks,
  collector listeners, or exporter/persistence boundaries. They stay outside
  execution adapters and observability core; no evaluator engine, datasets,
  scoring, quality judgments, or LLM-as-judge dependencies are added.
- Add `t/observability/observability-tests.lisp` (`:ailh-observability`) with
  offline tests for OTLP log/trace/metric payloads and errors, the
  collector-to-OTLP bridge, provenance/cost validation/roundtrips/hooks,
  deterministic aggregation, and extension-seam documentation. Add architecture
  guards proving the old control module is gone, system dependencies stay
  downward, capability domains do not import `ailh-observability` or OTLP
  exporter implementation, and observability sources do not reference
  out-of-scope packages.

**Consequences:**

- Observability is independently loadable and testable; capability domains keep
  depending on foundation telemetry only, and application services consume the
  public observability system through the existing `ailh-control` dependency.
- Baseline metrics become 38 packages, 209 edges, 0 cycles, 5650 exported
  symbols, 371 source files / 104699 production lines; `ailh-observability`
  exports 89 symbols (38 preserved + 51 provenance/cost/hook/condition exports).
- Existing OTLP log/trace/metric semantics, CLI export behavior, session log
  compatibility, and error condition superclass are preserved; only new
  provenance/cost records, hooks, and conditions are added.
- Evaluation and quality remain intentionally unimplemented seams; future
  modules must add versioned schemas/migrations and offline tests without
  adding evaluator/model dependencies to `ailh-observability`.

## ADR-0126: Extract the runtime composition root and standalone product-adapter system (R5-02)

**Status:** Accepted (R5-02)

**Context:** `ailh-runtime` was a module inside `ailh-control.asd` even though it
already acted as the composition root above capability systems. The runtime
package depends on the application-layer `ailh-product-adapter` package, which
was also hosted inside `ailh-control.asd`. Extracting runtime into its own ASDF
system therefore required making `ailh-product-adapter` independently loadable
to avoid an ASDF cycle between runtime and control. Capability modules must not
depend on the composition root, and existing control/services/CLI callers must
keep working through the same `ailh-runtime` package API.

**Decision:**

- Move the runtime sources from `src/control/runtime/` to `src/runtime/` and
  define the standalone `ailh-runtime` ASDF system with serial components
  `package`, `conditions`, `config-normalize`, `config`, `capabilities`,
  `runtime`, and `runtime-report`.
- Define `ailh-runtime` dependencies explicitly on the capability systems it
  composes plus `ailh-product-adapter`: kernel, foundation, LLM, content,
  security, execution, tools, execution-adapters, builtins, agent, session,
  agent-lifecycle, orchestration, skills, workflow, integrations, and
  product-adapter. It has no dependency on control, services, management,
  protocols, observability, CLI, or product.
- Promote `ailh-product-adapter` to its own `ailh-product-adapter.asd` system
  (source remains `src/product-adapter/`) depending only on kernel,
  tools, agent, session, orchestration, skills, and workflow. Remove both the
  `product-adapter` and `runtime` modules from `ailh-control.asd`; make
  `ailh-control`, `ailh-product`, and the root load list depend on the new
  systems, and include them in clean compilation/coverage load sequences.
- Preserve the `ailh-runtime` package, conditions, config normalization,
  capability protocol/plugins, assembly behavior, context keys, agent factory,
  and runtime report APIs, so existing CLI/control/service callers require no
  source changes.
- Add `t/runtime/runtime-composition-tests.lisp` (`:ailh-runtime`, with
  `:ailh-runtime-m19` nested beneath it) covering composition assembly,
  capability defaults and custom registrations, capability plugin start/stop,
  context wiring, effective config/diagnostics/bundle reports, and
  profile/config normalization/schema/error behavior. Move the existing M19
  runtime tests into `t/runtime/` and register a `runtime` test module.
- Add R5-02 architecture guards verifying `src/runtime/` ownership, removal of
  `src/control/runtime/`, standalone ASDF systems and dependency direction
  (runtime not imported by capability modules; product-adapter not importing
  runtime/control), control/product/root wiring, and documentation tokens.
- Update architecture, developer guide, contract inventory, package dependency
  graph, baseline, roadmap, split plan, and this ADR. No public runtime API,
  CLI, profile, session, event, or durable format changes are introduced.

**Consequences:**

- Runtime is independently loadable as the composition root and cannot be
  imported by capability modules; control, services, and CLI consume it
  one-way, while product-adapter is a standalone application-layer system.
- Existing runtime behavior and callers remain unchanged; package graph edges
  and exports are unchanged, so the production package baseline stays at 38
  packages, 209 edges, 0 cycles, and 5,650 exported symbols.
- `ailh-product-adapter` source remains under `src/product-adapter/`
  until the R5-04 control/services/protocols split revisits application paths;
  only its ASDF ownership changes.

## ADR-0127: Extract management into a standalone system (R5-03)

**Status:** Accepted (R5-03)

**Context:** The management plane—layered profile composition, runtime
bundle/health reports, local plugin store/management, and reload helpers—was a
module inside `ailh-control.asd`. It already depended only on kernel,
foundation, and `ailh-runtime`, but keeping it under control prevented
independent loading and testing and left `management-health-error` unused for
invalid health/reload entry points. R5-03 requires management to depend only on
runtime/service protocols with no control host or capability-internal imports.

**Decision:**

- Move management sources from `src/control/management/` to `src/management/`
  and define the standalone `ailh-management` ASDF system with serial
  components `package`, `conditions`, `profile`, `plugins`, and `health`.
- Give `ailh-management` explicit dependencies only on `ailh-kernel`,
  `ailh-foundation`, and `ailh-runtime`. Remove the management module from
  `ailh-control.asd`, add `ailh-management` to control/product/root load lists,
  clean compilation, and coverage loading, and keep the existing
  `ailh-management` package exports and behavior unchanged.
- Remove a duplicate `runtime-bundle-definitions` import in the management
  package and use `management-health-error` for invalid runtime values passed
  to `runtime-health-report`, `management-health-report`, and
  `runtime-reload-all` (preserving valid behavior and degraded reports for
  closed runtimes or plugin issues).
- Move the existing M24 management tests from `t/control/m24-tests.lisp` to
  `t/management/m24-tests.lisp`, add `t/management/management-extraction-tests.lisp`
  under `:ailh-management` (with `:ailh-management-m24` nested beneath it),
  register the management test module, and cover profile errors, plugin-store
  errors, health-report composition, closed-runtime degraded reports, and
  `management-health-error` validation.
- Add R5-03 architecture guards verifying `src/management/` ownership, removal
  of the old control directory, standalone dependencies, no control/capability
  imports in management sources, control/product/root wiring, and documentation
  tokens. Update architecture, developer guide, contract inventory, baseline,
  package dependency notes, roadmap, historical paths, and this ADR.

**Consequences:**

- Management is independently loadable and testable and cannot reach into
  control host internals or capability internals; control/services/CLI consume
  it one-way through its public package API.
- Existing profile/plugin/bundle/health behavior and CLI surfaces remain
  compatible; invalid health/reload runtime arguments now signal structured
  `management-health-error` instead of a raw type error. Baseline metrics stay
  at 38 packages, 209 edges, 0 cycles, 5650 exports, and 371 source files, with
  104704 production lines (five added health-validation helper lines).
- R5-04 will revisit control/services/protocols split and application-layer
  dependencies; management's kernel/foundation imports remain for plugin store
  and schema validation until R5-05 config consolidation.

## ADR-0128: Split services, control, and protocols into standalone systems (R5-04)

**Status:** Accepted (R5-04)

**Context:** `ailh-control.asd` still hosted its application facade
(`src/control/services/`), external protocol adapters (`src/control/protocols/`),
and the application product adapter (`src/control/product-adapter/`). Protocol
adapters imported both `ailh-services` and a few `ailh-control` internals
(`control-host`, auth-token, protocol-version), so wire clients were coupled to
control host implementation details. R5-04 requires one-way dependencies,
public-service-only protocol adapters, and a `src/control/` directory containing
only host/plane/client/transport/inspect/human-command responsibilities.

**Decision:**

- Move `src/control/services/` to `src/services/` and define standalone
  `ailh-services.asd` with serial components `package`, `profile`,
  `attachments`, and `application`. It depends on kernel/foundation, llm,
  content, agent (context), session, orchestration, persistence,
  product-adapter, runtime, management, observability, and control; it owns
  the public application facade, profile/attachment helpers, and delegates.
- Move `src/control/protocols/` to `src/protocols/` and define standalone
  `ailh-protocols.asd` with serial components `package`, `conditions`, `wire`,
  `json-rpc`, `adapter`, `sdk`, and `acp`. It depends only on kernel,
  foundation, and `ailh-services`; remove its direct `ailh-control` import.
- Add public service helpers `application-service-auth-token` and
  `application-service-control-protocol-version`, backed by the wrapped host
  through `ailh-control`. Refactor the control adapter to validate/use
  `:host` or `:service` through `ensure-application-service`, get its auth token
  from the service, and have SDK initialization obtain the protocol version from
  the service. Preserve `:host` compatibility and custom `:token` overrides.
- Move `src/control/product-adapter/` to `src/product-adapter/` and update
  `ailh-product-adapter.asd`; remove the product-adapter, services, and
  protocols modules from `ailh-control.asd`. Keep control's lower-layer
  capability/runtime/management/observability dependencies for compatibility,
  but control must not depend on `ailh-services` or `ailh-protocols`. Add
  services/protocols to `ailh-product`, `ailh-cli` (services and protocols),
  root ASDF loading, clean compilation, and coverage loading.
- Move M29 tests to `t/services/` and M25 tests to `t/protocols/`; add
  `services-extraction-tests.lisp` (`:ailh-services`) and
  `protocols-extraction-tests.lisp` (`:ailh-protocols`, with M25 nested), and
  register services/protocols test modules and compliance checks.
- Add R5-04 architecture guards verifying standalone systems/source ownership,
  removal of control submodules, dependency directions (protocols -> services
  only; no protocol import of control/capabilities; control no services/
  protocols), control adapter use of public service helpers, CLI/product/root
  wiring, and documentation tokens. Update architecture, developer guide,
  contract inventory, baseline, package dependency graph, roadmap, historical
  paths, and this ADR.

**Consequences:**

- `ailh-services` is the single application facade and `ailh-protocols`
  consumes it one-way; protocol adapters no longer import control internals.
  `src/control/` now contains only host/plane/client/transport/inspect/human
  command and event-handler sources, while product-adapter lives under
  `src/product-adapter/`.
- Existing control host APIs, service facade signatures, protocol `:host`
  compatibility, SDK/ACP wire behavior, and CLI entry points remain compatible;
  SDK protocol version still equals the control protocol version.
- Baseline metrics become 38 packages, 208 edges (one fewer after removing
  protocols -> control), 0 cycles, 5652 exported symbols (two new
  application-service helper exports), 371 source files / 104718 production
  lines; `ailh-services` exports 159 symbols and `ailh-protocols` 79.

## ADR-0129: Unify configuration schema metadata, layering, and effective resolution (R5-05)

**Status:** Accepted (R5-05)

**Context:** The declarative schema already covered profile/runtime/provider/
web/terminal/run-code/worktree/attachment/MCP/LSP domains, but the definitions
all lived in `foundation/config/domains.lisp`, while domain constructors and
profile nodes duplicated defaults, normalization helpers, safe profile readers,
and merge logic. Runtime normalization in `src/runtime/config-normalize.lisp`
reimplemented keyword/boolean/proper-list/pathname helpers, management/profile
implemented its own safe reader and `:context`/`:web` merge, and
`src/services/profile.lisp` duplicated safe parsing and directory resolution.
Profile errors also did not identify the contributing layer, key, and source.
R5-05 requires domain modules to declare schema/defaults/validation while
foundation/runtime handle layering, normalization, and effective values.

**Decision:**

- Keep `ailh-config` capability-free and make it the single configuration
  protocol. Add `src/foundation/config/layers.lisp` with shared normalization
  helpers (`config-field-spec`, `config-plist-key-p`, `config-proper-list-p`,
  `config-proper-plist-p`, `config-normalize-boolean`, `config-resolve-pathname`,
  `config-plist-set`), bounded safe parsing (`config-safe-value-p`,
  `read-safe-config-sexp-file`), `config-layer` objects, schema-driven
  `config-merge-values`, and `resolve-config-layers` (stable priority ordering,
  per-layer validation, merge, effective validation, optional defaults).
  Extend `config-field` with `:merge-policy` metadata (`:replace` default,
  `:deep-merge`).
- Replace the monolithic domain definitions with
  `register-default-config-domain` in `foundation/config/domains.lisp` and a
  cached default registry assembled from module declarations. Domain modules
  register their own schema keys/defaults/normalizers/validators at load time:
  `content` (`:attachment`), `builtins` (`:web`), `execution-adapters`
  (`:terminal`, `:run-code-language`, `:run-code`, `:worktree`), `integrations`
  (`:mcp-authorization`, `:mcp-server`, `:lsp-server`), `llm` (`:provider`,
  `:model-capability`, `:model-route-target`, `:model-route`), `runtime`
  (`:runtime-context`, `:runtime`), and `management`
  (`:profile-management`, `:profile-control`, `:profile`). Domain constructors
  read defaults from schema metadata instead of hardcoding duplicates.
- Extend `invalid-configuration` with `:layer`/`:source` slots and
  `config-current-error-context`; validation messages include
  `[layer ..., key ..., source ...]` when attributed. Add matching
  layer/key/source readers to `invalid-management-profile` and
  `invalid-runtime-config`; management validates layers through
  `resolve-config-layers` and runtime passes `:source` for profile loading.
- Make management `profile-layer` subclass foundation `config-layer` and
  compose profiles through `resolve-config-layers`. Keep `:context`/`:web`
  deep merge by declaring `:merge-policy :deep-merge` on those fields in the
  `:runtime` schema; other fields still replace. Replace management's safe
  reader and path helpers with shared foundation equivalents.
- Remove duplicate services/management/runtime helpers: services delegates
  profile reading/directory resolution to management/foundation; runtime
  delegates generic keyword/boolean/list/path/plist helpers to `ailh-config`
  and uses `%runtime-schema-default` for runtime/context/attachment defaults;
  LLM provider/routing plist checks use foundation helpers. Kernel plugin-local
  configuration (`make-config-spec`) remains separate.
- Add focused R5-05 tests in `t/foundation/config-schema-tests.lisp` (layer
  priority/deep merge/defaults/error attribution, safe reader and generic
  helpers), `t/management/management-extraction-tests.lisp` (profile layer
  precedence/deep merge, attributed patch/unsafe errors), and
  `t/runtime/runtime-composition-tests.lisp` (schema defaults and runtime
  profile error attribution). Add an R5-05 architecture guard verifying module
  schema registration, no hardcoded domain fields in foundation, delegated/
  removed duplicate helpers, and exported attribution symbols. Update
  configuration/architecture/developer-guide/contract-inventory/roadmap/baseline/
  package-dependency docs and this ADR.

**Consequences:**

- One schema/default/validation/layer/effective path serves domain
  constructors, runtime config, profile composition, services, and CLI/profile
  dumps; foundation owns no domain-specific keys, and each owning module
  declares its schema metadata/defaults.
- Existing profile precedence, `:context`/`:web` deep-merge behavior, defaults,
  CLI/schema dumps, and error condition classes remain compatible; profile and
  runtime errors now carry layer/key/source attribution when available, and
  services no longer imports `ailh-config` directly. Metrics become 38 packages,
  207 edges (services -> config edge removed), 0 cycles, 5680 exported symbols
  (new shared config/attribution APIs), 372 source files, and 105100 production
  lines (`src/foundation/config/layers.lisp` added; `schema.lisp` at 974 lines
  remains below the 1000-line split ceiling).

## ADR-0130: Adapt CLI and Emacs to public application services/protocol clients and separate human commands from queries (R5-06)

**Status:** Accepted (R5-06)

**Context:** R5-04 moved the application facade into `ailh-services` and wire
adapters into `ailh-protocols`, but `ailh-cli` still imported `ailh-control`,
kernel/foundation, JSON, event-registry, and platform symbols directly, owned
the protocol JSON/event-envelope logic, and mixed query/report formatting with
slash/human command wiring in `src/cli/commands.lisp`. Emacs inspection
commands still depended on `ailh-control` render forms, and the control
protocol had no explicit query/command classification to guide a future
workbench. R5-06 requires UI integrations to use only public application
services or protocol clients and to keep human commands separate from query
operations.

**Decision:**

- Classify control protocol methods into disjoint query and command sets in
  `src/control/protocol.lisp` (`+control-query-methods+`,
  `+control-command-methods+`, `control-query-methods`,
  `control-command-methods`, predicates). `host.lisp` derives
  `+control-methods+` from both sets and exposes `:methods`, `:query-methods`,
  and `:command-methods` in capability discovery.
- Move host human-command registration/dispatch and extension-event recording
  out of `src/control/host-orchestration.lisp` into
  `src/control/host-human-command.lisp`; keep the registry/parser in
  `src/control/human-command.lisp`.
- Extend the public `ailh-services` facade instead of exposing control
  internals: add `human-commands.lisp` (registry/register/dispatch/names/
  descriptions/find/parse), `control-client.lisp` (serve-stream, socket server,
  client, default control call, error-code reference, query/command method
  classification), and `console.lisp` (`+cli-release+`, new id, sleep,
  interrupt handler); re-export control client/protocol conditions for CLI
  handlers.
- Extend `ailh-protocols` with JSON wire/value/object/array helpers in
  `wire.lisp`, a new `events.lisp` for the default NDJSON event envelope and
  event-registry handler registration, and
  `protocol-control-default-call` in `adapter.lisp` routing through
  `application-service-default-control-call`. Protocols still never import
  `ailh-control`.
- Make `ailh-cli` depend only on `ailh-services` and `ailh-protocols`.
  Remove direct kernel/foundation/control/platform/json/event-registry
  imports; delegate JSON/event envelopes to protocols and transport/socket/
  client/console/id/sleep/cancel helpers to services; remove the CLI cancel
  host slot and pass the public service in on-event context. Split
  `src/cli/commands.lisp` into `src/cli/reports.lisp` (query/report formatters)
  and `src/cli/human-commands.lisp` (command state/registry wiring), preserving
  CLI flags, output, exit codes, and human-command behavior.
- Refactor `emacs/ailisp-harness.el` to use protocol methods in all inspection
  commands and `ailh-protocols:protocol-control-default-call` as the SLY/SLIME
  fallback; remove legacy `ailh-control` render-form helpers and `ailh-control`
  references from Emacs source and tests.
- Enforce the boundary with a fourth package-graph rule family
  (`:ui-public-boundary`: UI packages may import only `ailh-services` and
  `ailh-protocols`), architecture guards that verify the two-system CLI
  dependency set, absence of capability/control/runtime/state references in CLI
  and Emacs sources, human-command/report file separation, and services/
  protocol tests for query/command classification, human-command separation,
  and the public default protocol call. Update architecture, developer guide,
  contract inventory, roadmap, baseline, package dependency graph, and this ADR.

**Consequences:**

- CLI and Emacs now consume only public application services or protocol
  clients; `ailh-cli` has exactly two package edges (`ailh-services`,
  `ailh-protocols`), no mutable runtime/control state, and reports/queries are
  separated from human-command wiring for future workbench reuse.
- Control protocol wire behavior, CLI flags/exit codes, human-command events,
  ACP/SDK adapters, and Emacs command contracts remain compatible; Emacs
  inspection commands now require either the public protocol fallback or an
  injected transport.
- Package metrics become 38 packages, 204 edges (CLI direct control/kernel/
  foundation/json/event-registry/platform edges removed; protocols ->
  event-registry and services -> platform edges added), 0 cycles, 5725 exported
  symbols, 378 source files, and 105347 production lines. New facades keep
  `src/cli/` and `src/services/` files within the 1000-line limit.

## ADR-0131: Add application, control, and observability contract tests (R5-07)

**Status:** Accepted (R5-07)

**Context:** R5-03 through R5-06 extracted management, services, protocols,
control boundaries, CLI/Emacs public facades, and unified configuration. The
remaining R5 exit gate requires offline contract evidence that profile
precedence, the control lifecycle, query/command separation, and
span/event correlation behave consistently across those layers without real
providers or credentials.

**Decision:**

- Add `t/conformance/application-control-observability-contract-tests.lisp`
  registered in the `conformance` module of `ailh-tests.asd` and the FiveAM
  suite `:ailh-application-control-observability-contract` in `t/suite.lisp`.
  The suite runs offline using temporary profile directories, fake providers,
  in-memory session backends/control planes, and an in-memory telemetry
  collector.
- Cover profile precedence through `compose-profile` and layered profiles:
  layer ordering (`:defaults`, `:composition`, `:profile-parent-1`, `:profile`,
  `:patch-overlay-*`), parent/composition/profile/patch precedence, deep merge
  for `:context` fields, patch ordering/dump preservation, and
  layer/key/source attribution for invalid patches and unsafe profile input.
- Cover the control lifecycle through the public `application-service`
  protocol envelopes: capabilities/auth failures, session create/query/get,
  agent create/prompt, event cursor/follow/snapshot, question
  ask/list/answer/duplicate handling, agent removal, session deletion/not-found,
  membership in `:query-methods`/`:command-methods`, and an
  approval-requested/decided/run-finished tool flow with bounded polling.
- Cover query/command separation: disjoint query/command method sets matching
  capability discovery and the protocol control adapter, every classified
  query method executing successfully without advancing the control event
  cursor, command methods advancing the cursor by emitting events, and human
  commands dispatching outside the protocol query/command sets.
- Cover span/event correlation: `telemetry-context` trace/span/correlation/
  session propagation through agent/model/tool spans and session events,
  event encode/decode correlation round-trips, event span-id correlation with
  collected spans, OTLP derived span trace/parent/event-sequence attributes,
  and `session-telemetry-summary` event/token totals.
- Update architecture, developer guide, contract inventory, observability,
  roadmap, baseline, package-dependency notes, and this ADR with links to the
  new suite and its location.

**Consequences:**

- R5-07 adds test coverage and documentation only; existing production code,
  package graph, performance, and compatibility surfaces are unchanged
  (38 packages, 204 edges, 0 cycles, 5725 exported symbols, 378 source files,
  105347 production lines).
- `./scripts/run-tests.sh` and `./scripts/check.sh` include the new suite in
  the default offline gate; no live-provider credentials or network access are
  required.

## ADR-0132: Split persistence recovery and MCP client by responsibility (R6-01)

**Status:** Accepted (R6-01)

**Context:** After the R2/R3 extractions, `src/persistence/recovery.lisp` (990
lines) combined recovery policy/model types, manager state/lease/status, all
candidate scanners, validation/checkpoint selection, per-kind recovery
handlers, external reconciliation, and the startup cycle. Similarly,
`src/integrations/mcp-client.lisp` (962 lines) combined the client
model/lifecycle, JSON-RPC response helpers, notification queueing and
server-initiated handlers, stdio/HTTP/SSE transport, and high-level
request/notification/roots APIs. R6-01 requires splitting these files by
responsibility while preserving public behavior and tests and keeping every
file below the 1000-line limit.

**Decision:**

- Split persistence recovery into three serial components in
  `ailh-persistence.asd`:
  - `recovery.lisp` — recovery policy/candidate/result models,
    `recovery-manager` state and constructor, lease initialization/epoch
    accessors, and `recovery-status`;
  - `recovery-scan.lisp` — unfinished-work scanning over session/event-store/
    state-repository sources, decision classification, candidate validation,
    checkpoint selection, and agent-run restoration;
  - `recovery-handlers.lisp` — recovery application, per-kind
    `recover-agent-run`/`recover-task`/`recover-workflow`/`recover-approval`
    handlers, `reconcile-external-execution`, and `run-recovery-cycle`.
- Split the MCP client into four serial components in `ailh-integrations.asd`
  before `mcp-features.lisp`:
  - `mcp-client.lisp` — `mcp-client` model, constructor/lifecycle
    (`mcp-client-connect`/`mcp-client-close`), shared JSON-RPC response,
    deadline/id/envelope helpers, stdio object read/write primitives, roots
    accessor, and active execution-context binding;
  - `mcp-client-handlers.lisp` — notification queueing and server-initiated
    ping/roots/elicitation/sampling request handlers and dispatch;
  - `mcp-client-transport.lisp` — stdio request loop, HTTP headers/auth, SSE
    parsing, response inspection, HTTP POST/notify, 401 retry, and transport
    error mapping;
  - `mcp-client-requests.lisp` — high-level request/notification orchestration,
    `mcp-client-request`, telemetry span wrapping, and roots updates.
- Move shared helpers (`%mcp-json-object-array`, `mcp-client-roots`) into
  `mcp-client.lisp` so the handler, transport, and request files load in
  dependency order without forward-reference warnings. Preserve public package
  exports and all existing behavior.
- Update the `m31`/`m33` architecture guards to include the new files and add an
  `r601` guard verifying responsibility separation, ASDF ordering, and the
  line-size bound. Update architecture, developer guide, contract inventory,
  roadmap, baseline, package-dependency notes, and this ADR.

**Consequences:**

- Persistence recovery and MCP client code is readable by responsibility and
  each file is well below the 1000-line limit; public package APIs, tests, and
  behavior are unchanged.
- Production metrics become 383 source files and 105352 production lines (five
  new split files with package headers); packages, edges, cycles, and exports
  remain 38 / 204 / 0 / 5725. The `ailh-integrations -> ailh-llm-providers`
  temporary exception remains for the R6 transport-boundary closeout.

## ADR-0133: Split execution remote and orchestration task/coordination files (R6-02)

**Status:** Accepted (R6-02)

**Context:** After the R3/R4 extractions, `src/execution/execution-core/remote.lisp`
(997 lines) combined remote protocol constants, worker identity/registry,
message validation/integrity, the transport channel boundary, and the remote
execution backend. In orchestration, `task.lisp` (407 lines) combined task
lifecycle/classes/validation with result/record codecs, `task-store.lisp`
(313 lines) combined the durable store with lifecycle convenience actions, and
`coordinator.lisp` (521 lines) combined model/constructor/task submission with
descriptor selection and dispatch/cancellation/reporting. R6-02 requires
splitting these files by responsibility while preserving behavior, tests,
module ownership, and dependency direction.

**Decision:**

- Split remote execution into four serial components in `ailh-execution.asd`
  before `service.lisp`:
  - `remote.lisp` — protocol constants, remote-worker identity/health/capacity
    checks, and worker registry/discovery;
  - `remote-message.lisp` — message envelopes, validation, result integrity
    digests, and remote result-payload validation;
  - `remote-channel.lisp` — abstract remote channel protocol and function
    channel adapter;
  - `remote-backend.lisp` — remote worker execution backend selection,
    dispatch, result validation, cancellation/status/cleanup, and lifecycle.
- Split orchestration tasks into five serial components in
  `ailh-orchestration.asd`:
  - `task.lisp` — RFC task statuses, transition table, task classes, and
    validation helpers;
  - `task-result.lisp` — task result construction/accessors/plist codec and
    normalization;
  - `task-record.lisp` — task record construction/accessors/plist codec;
  - `task-store.lisp` — durable store, DAG validation, CAS update, and
    transition primitive;
  - `task-store-actions.lisp` — lifecycle convenience actions
    (`queue`/`assign`/`start`/`wait`/`pause`/`resume`/`block`/`requeue`/
    `complete`/`fail`/`cancel`).
- Split the coordinator into three serial components loaded before the
  coordination strategy modules:
  - `coordinator.lisp` — model/constructor, handoffs, task submission, and
    usage/ledger sync;
  - `coordinator-selection.lisp` — descriptor load/exhaustion checks,
    security/budget authorization, and automatic selection;
  - `coordinator-dispatch.lisp` — task dispatch, broadcast/run waves/graphs,
    cancellation propagation, and reporting.
- Preserve public package exports and all existing behavior; `%validate-task-metadata`
  moves into `task.lisp` so result/record codecs load in dependency order
  without forward references. Update the `m32`/`m35`/`r405` architecture guards
  and add an `r602` guard verifying responsibilities, serial ASDF ordering, and
  the 600-line split bound. Update architecture, developer guide, contract
  inventory, roadmap, baseline, package-dependency notes, and this ADR.

**Consequences:**

- Remote execution, task, task-store, and coordinator code is readable by
  responsibility, and every split file is well below the 600-line orchestration
  bound (largest is `remote-backend.lisp` at 392 lines).
- Production metrics become 391 source files and 105373 production lines (eight
  new split files with package headers); packages, edges, cycles, and exports
  remain 38 / 204 / 0 / 5725, and the package dependency graph is unchanged.

## ADR-0134: Split foundation config schema and application service files (R6-03)

**Status:** Accepted (R6-03)

**Context:** After R5 config/service extraction, `src/foundation/config/schema.lisp`
(974 lines) combined schema field/domain/registry models and dumps with built-in
normalizers and the validation/effective-value pipeline. Likewise,
`src/services/application.lisp` (889 lines) combined application service model
and construction, service profile resolution, control-host facade delegates,
diagnostics/report/export logic, plugin/health management facades, orchestration
helpers, and startup recovery. R6-03 requires splitting these files by
responsibility while preserving public packages and tests, with no
implementation logic remaining in facade files.

**Decision:**

- Split foundation config schema into three serial components in
  `ailh-foundation.asd`:
  - `schema.lisp` — field/domain/registry model, registration/inheritance,
    field-spec normalization, type acceptance, and schema/field dumps;
  - `schema-normalizers.lisp` — built-in keyword/URL/env-var/domain-list/path/
    safe-relative-directory normalizers;
  - `schema-validation.lisp` — validation error context, numeric/type checks,
    normalizer/validator application, plist normalization/validation, key
    validation, and effective values.
- Split the application service into serial components in `ailh-services.asd`:
  - `application.lisp` — `application-service`, component service classes,
    service construction/coercion, and shared host accessor only (no domain
    facade implementation);
  - `application-profile.lisp` — service profile/session-backend resolution,
    runtime override cloning, and owned-runtime cleanup;
  - `application-control.lisp` — control-host delegates for events/transports,
    sessions, agents, approvals/questions, and orchestration;
  - `application-diagnostics.lisp` — diagnostics/runtime reports, config/schema
    dumps, context report, OTLP export, and reload;
  - `application-management.lisp` — plugin store, health report, and attachment
    ingestion facades;
  - `application-orchestration.lisp` — plan-mode/todo/goal/job/skill helpers;
  - `application-recovery.lisp` — startup recovery over the service session
    backend.
- Preserve public package symbols and all existing behavior. Update existing
  architecture guards and add the `r603` guard verifying file responsibilities,
  serial ASDF ordering, and the 600-line split bound. Update architecture,
  developer guide, configuration, contract inventory, roadmap, baseline,
  package-dependency notes, and this ADR.

**Consequences:**

- Config schema and application service code is readable by responsibility; the
  former hotspots shrink from 974/889 lines to 484/111-line core files plus
  focused companions. `application.lisp` contains only service composition/
  model logic rather than domain facade implementations.
- Production metrics become 399 source files and 105390 production lines (eight
  new split files with package headers); packages, edges, cycles, and exports
  remain 38 / 204 / 0 / 5725, and the package dependency graph is unchanged.

## ADR-0135: Add the new-module template and compliance guards (R6-04)

**Status:** Accepted (R6-04)

**Context:** R6-01 through R6-03 stabilized the target module boundaries, but
new contributors still lacked a concrete repository-shaped template and
automated checks that fail when a new module omits its package boundary, layer
assignment, or required documentation. The roadmap requires documenting the
protocol/model/conditions/validation/runtime/adapters/tests/docs structure in
the developer guides and enforcing layer, package, and documentation rules in
architecture tests.

**Decision:**

- Add `templates/new-module/` containing a minimal loadable example fixture
  (`ailh-template-example`) in repository layout: `ailh-template-example.asd`,
  `src/template-example/{package,protocol,model,conditions,validation,runtime,adapters}.lisp`,
  `t/template-example/template-example-tests.lisp`, and
  `docs/template-example.md`, plus a README with copy/checklist guidance.
- Document the required protocol/model/conditions/validation/runtime/adapters/
  tests/docs structure in `docs/developer-guide.md` (new section 4.4),
  `docs/architecture.md` (R6-04 module compliance section), and
  `CONTRIBUTING.md`.
- Extend `t/architecture/compliance-tests.lisp` with:
  - a template test verifying required files, serial ASDF component order,
    readable fixture forms, responsibility placement, module-doc headings, and
    README/guide references;
  - a production-module test requiring every source directory with Lisp files
    to have a `package.lisp` boundary (the temporary `src/control/host-services`
    exception was later removed in ADR-0142 by flattening those files into
    `src/control/host-*.lisp`), every production package to be assigned to a
    layer in `*dependency-layer-packages*`, and every package to be documented
    in `docs/architecture.md`, `docs/developer-guide.md`, and
    `docs/package-dependencies.md`; it also verifies the developer-facing guides
    describe all module-structure tokens and the template path.
- Keep package-graph tests enforcing allowed layer imports, forbidden edges,
  and zero cycles; add no production module, package, export, or dependency.

**Consequences:**

- Copying `templates/new-module/` gives contributors a valid minimal fixture
  demonstrating boundaries and tests; adding a production module without a
  package boundary, layer assignment, or required docs fails the compliance
  suite.
- Production metrics stay 38 packages, 204 edges, 0 cycles, 5725 exports, 399
  source files, and 105390 production lines; template files live outside
  `src/` so they do not enter production metrics. The documented temporary
  dependency exceptions remain for R6-06 closeout.

## ADR-0136: Map future RFC modules M36–M40 to target boundaries (R6-05)

**Status:** Accepted (R6-05)

**Context:** The refactored modules and protocol boundaries were stabilized in
R1–R6.04, but roadmap milestones M36–M40 (memory, DSL, evaluation/workbench/
testing, identity/governance, and image/deployment/HA) still needed explicit
ownership, protocol, and dependency assignments so future work does not
reintroduce cross-cutting changes into the old monoliths.

**Decision:**

- Add [Future RFC Module Map](future-module-map.md) with a master mapping table
  assigning each M36–M40 RFC domain to owner modules, protocol/registration
  ownership, allowed dependencies, integration points, and forbidden imports,
  plus layer/dependency summary and existing security/observability/registry
  seams.
- Assign ownership:
  - M36/RFC-0007 → future `ailh-memory` (`src/memory/`, L2 capability);
  - M37/RFC-0008 → existing `ailh-definition-registry`/`ailh-config` plus
    future `ailh-dsl` (`src/dsl/`, L3 authoring);
  - M38/RFC-0011, RFC-0013, RFC-0014 → future `ailh-evaluation`
    (`src/evaluation/`, L3 quality), `ailh-devtools` (`src/devtools/`, L4
    workbench), and `ailh-testing` (`src/testing/`, L4 testing/simulation);
  - M39/RFC-0017, RFC-0018 → existing `ailh-security` authorization pipeline
    plus future `ailh-identity` (`src/identity/`, L2) and `ailh-governance`
    (`src/governance/`, L2);
  - M40/RFC-0010, RFC-0012 → future `ailh-image` (`src/image/`, L3) and
    `ailh-operations` (`src/operations/`, L3), reusing existing runtime,
    persistence/compliance, platform, execution, and orchestration protocols.
- Reference the mapping from the architecture ownership matrix and R6-05
  section, `docs/roadmap.md` M36–M40 sections, developer guide, contract
  inventory, refactoring roadmap, baseline, and package-dependency notes. Add no
  feature code, packages, exports, schemas, or runtime dependencies.

**Consequences:**

- Future M36–M40 implementation has explicit owner modules, protocols,
  dependency direction, and forbidden imports; capability/runtime/security
  invariants remain centralized (runtime composition, authorization in
  `ailh-security`, separate governance, execution adapters never policy,
  single-node default).
- Production metrics remain 38 packages, 204 edges, 0 cycles, 5725 exports, 399
  source files, and 105390 production lines; documentation-only change.

## ADR-0137: Close out dependency allowlist and final verification (R6-06)

**Status:** Accepted (R6-06)

**Context:** After R6-01 through R6-05, the architecture still retained two
explicit temporary dependency exceptions: `ailh-builtins -> ailh-execution-adapters` (builtins called the concrete advanced execution
facade directly) and `ailh-integrations -> ailh-llm-providers` (MCP/LSP
integrations imported HTTP transport and secret redaction symbols through the
provider package). R6-06 requires removing the temporary allowlist, passing the
complete quality gate with zero warnings, and recording final metrics and
residual waivers.

**Decision:**

- Define the advanced execution adapter port in
  `src/execution/execution-core/advanced.lisp` (`ailh-execution-core`): generic
  operations for terminal shell/discovery, code executables, worktree git
  executable, active workspace resolution, terminal sessions, run_code,
  browser/computer actions, and worktree lifecycle, plus the
  `advanced-execution-error` base condition and per-adapter subclasses.
- Implement those generics for `advanced-execution` in
  `src/execution/adapters/advanced-protocol.lisp`; make the existing adapter
  conditions inherit the corresponding port conditions so caller catches and
  reports remain compatible. Builtins depend on `ailh-execution`, import only
  execution-core port symbols, and remove the `make-advanced-execution`
  fallback; runtime keeps injecting the concrete execution facade.
- Move `redact-secret`/`redact-secrets` from provider credentials into shared
  `src/foundation/transport/http.lisp` (`ailh-transport`), re-export them from
  `ailh-llm-providers` for compatibility, and import HTTP transport/redaction
  symbols in `ailh-integrations` directly from `ailh-transport`; remove the
  `ailh-integrations -> ailh-llm-providers` import edge.
- Set `*dependency-rule-exceptions*` in
  `t/architecture/package-graph-tests.lisp` to `NIL` and strengthen guards:
  package-graph tests assert no temporary exceptions and builtins imports the
  execution core rather than concrete adapters; architecture tests update the
  R3-04 builtins dependency expectation and the model/execution protocol file
  checks. Update architecture, package-dependency, baseline, roadmap,
  developer-guide, contract-inventory, and ADR documentation.

**Consequences:**

- No temporary architecture allowlist or residual architecture waivers remain.
  The final package graph is 38 packages, 202 edges, 0 cycles, and 5751 exported
  symbols across 401 production source files and 105593 production lines.
- Existing built-in advanced tool IDs, permissions, approvals, sandbox
  routing, JSON result shapes, and condition catch/report behavior are
  preserved; the direct `ailh-execution-adapters` public API and tests remain
  compatible.
- The full `./scripts/check.sh` quality gate passes with zero compiler warnings,
  18746 FiveAM checks (18744 pass, 2 opt-in live-provider skips, 0 failures),
  Emacs checks, CLI smoke checks, documentation consistency, benchmark,
  coverage, and release checks. Known limitations remain those documented in
  the user guide; no unresolved R6 closeout TODOs remain.

## ADR-0138: Remove post-refactoring compatibility shims

**Status:** Accepted (post-R6 cleanup)

**Context:** The R0–R6 refactoring preserved package-level compatibility
re-exports, the `ailh-attachments` alias package, the M5 `session-store`
facade, and CLI-named attachment helpers so callers could migrate incrementally
while the architecture series was in progress. With all roadmap tasks
complete, those shims no longer need to be maintained and would obscure the
final ownership model.

**Decision:**

- Delete the `ailh-attachments` package (`src/content/compat/package.lisp`),
  remove its module from `ailh-content.asd`, and use `ailh-content` directly.
- Remove compatibility re-exports from `ailh-tools`, `ailh-context`,
  `ailh-agent`, `ailh-llm-providers`, `ailh-protocols`, `ailh-cli`, and
  `ailh-session`. Update production and test package definitions to import
  from canonical owners (`ailh-ir`, `ailh-content`, `ailh-agent-protocol`,
  `ailh-platform`, `ailh-llm`, `ailh-json`, `ailh-transport`, `ailh-services`,
  and `ailh-agent`).
- Delete the M5 `session-store` compatibility facade (`src/session/store.lisp`),
  remove the `persistence-session-snapshot-*` snapshot capability generics and
  `session-store-missing`, and migrate tests/control inspection to
  `session-backend` APIs. Control inspection still registers backends under
  the existing `:session-store` registry kind to preserve the control wire
  surface, and reconstructs session snapshots through backend handles/log
  projections.
- Rename services attachment helpers from `cli-*` compatibility names to
  `service-*`/`%service-*`; `ailh-cli` imports the public service helpers
  without re-exporting them. Remove the `session-replayed-condition*` re-export
  and factory from `ailh-session`; the canonical factory remains in
  `ailh-agent`.
- Preserve runtime, data, and protocol compatibility: CLI flags, profile
  formats, control/ACP/SDK schemas, legacy session snapshot files and
  migrations, legacy task statuses, event schemas/upcasters, control
  `:inspect/*` methods, and durable storage formats are not compatibility shims.
- Update architecture guards and tests to assert the removed alias package,
  symbols, file, and snapshot protocol are absent, and refresh architecture,
  baseline, package-dependency, persistence, contract-inventory, developer, and
  user documentation.

**Consequences:**

- Final production metrics are 37 packages, 211 package edges, 0 cycles, 5392
  exported symbols, 399 production Lisp source files, and 104943 production
  lines. The `ailh-attachments` package is gone; alias packages no longer
  export moved symbols; `session-store`/snapshot-store code is gone; total
  exports dropped by 359 and package edges increased by 9 because canonical
  modules are imported explicitly instead of through compatibility re-exports.
- Callers must import from canonical owner packages and use
  `session-backend` APIs for durable session storage. The 12 symbols originally
  exported by `ailh-services` from lower layers (control conditions, report
  formatters, `read-safe-profile-file`, `harness-error`, `unknown-session`)
  were later replaced by service-owned APIs in ADR-0141; the re-export facade
  no longer exists.
- The full quality gate passes with zero compiler warnings and 18697 FiveAM
  checks (18695 pass, 2 opt-in live-provider skips, 0 failures); targeted
  architecture, compliance, services, content, JSON, session, control, and CLI
  suites pass after the removal.

## ADR-0139: Unify application/profile configuration ownership

**Status:** Accepted (post-R6 architecture hardening)

**Context:** After the R0–R6 refactoring and ADR-0138 cleanup, the kernel still
owned a second layered configuration implementation (`src/kernel/layered-config.lisp`)
with `config-layer`, `layered-config`, schema validation, `effective-config`,
dumps, renderers, and a parallel condition hierarchy. Foundation `ailh-config`
already owned the declarative schema registry, layer resolution, safe reader,
and effective-value semantics used by management profiles and runtime config.
This duplicated schema/layer behavior and made the kernel's configuration
responsibility ambiguous.

**Decision:**

- Make `ailh-config` (`src/foundation/config/`) the sole owner of
  application/profile configuration schema metadata, layers, merging, and
  effective-value resolution.
- Delete `src/kernel/layered-config.lisp` and remove the old kernel exports and
  conditions (`config-layer`, `make-config-layer`, `layered-config`,
  `make-layered-config`, `effective-config`, `layered-config-dump`,
  `render-effective-config`, `render-config-schema`, `layered-config-error`,
  `invalid-config-layer`, `invalid-config-schema`, `config-validation-error`,
  `unknown-config-key`, `missing-config-key`, `invalid-config-value`).
- Keep plugin-local configuration (`make-config-spec`, `plugin-config-spec`,
  plugin instantiation validation) in `src/kernel/config.lisp`, and add a
  minimal opaque kernel configuration protocol in
  `src/kernel/config-protocol.lisp`: `kernel-configuration-p` and
  `kernel-configuration-dump` return `:layers`/`:effective`/`:schema` views;
  `nil` is the valid empty config. `make-kernel` rejects non-protocol objects
  with `invalid-kernel-configuration`. Kernel startup validates the protocol
  view for diagnostics; `kernel-effective-config` reads the protocol effective
  values.
- Implement the protocol on `profile-composition` in `ailh-management/profile.lisp`
  using the foundation-resolved profile layers/effective values and
  `profile-config-schema`; `load-headless-profile` passes the composition to
  `make-kernel`. Control inspection consumes the protocol dump for
  `kernel-config-data`, `kernel-config-schema-data`, and renderers while
  preserving the existing control wire method names and result keys.
- Migrate precedence/required/type/effective tests to
  `t/foundation/config-schema-tests.lisp`; replace kernel tests with minimal
  protocol, startup diagnostics, and control introspection tests; add an
  architecture ownership test asserting the removed kernel symbols/file and
  the single `ailh-config` owner. Update configuration, architecture, contract
  inventory, developer guide, roadmap, baseline, and ADR documentation.

**Consequences:**

- Application/profile configuration has one schema/layer/effective
  implementation (`ailh-config`); the kernel keeps only plugin-local config and
  an opaque protocol for diagnostics/control.
- Kernel exports drop from 392 to 365; total exports are 5365 across 37
  packages, 211 package edges, 0 cycles, 399 production source files, and
  104631 production lines. `ailh-config` remains at 89 exports; management
  remains at 56.
- `profile-composition` now supplies real profile layers/effective/schema to
  kernel control introspection; programmatic kernels without a configured
  protocol object expose empty `:layers`/`:effective`/`:schema` data while
  preserving the control response shape.
- Old kernel layered-config APIs are intentionally removed; consumers must use
  `ailh-config` directly for application/profile resolution and
  `profile-composition` for kernel/control integration. Plugin-local config and
  the control `:inspect/kernel-config*` wire methods remain compatible.
- The full `./scripts/check.sh` quality gate passes with zero compiler warnings,
  18720 FiveAM checks (18718 pass, 2 opt-in live-provider skips, 0 failures),
  Emacs 7/7, CLI smoke, documentation consistency, benchmark, coverage
  (66.1%; minimum 40%), and reproducible release checks.

## ADR-0140: Align ASDF system granularity with package boundaries

**Status:** Accepted (post-R6 architecture hardening)

**Context:** ADR-0094 established one package per module and aligned source
directories and names, but several production packages remained bundled as
modules inside coarser ASDF systems: `ailh-platform` lived in `ailh-kernel.asd`,
`ailh-llm-providers` lived in `ailh-llm.asd`, and `ailh-agent-protocol`,
`ailh-agent-codec`, `ailh-context`, and `ailh-context-bridge` lived in
`ailh-agent.asd`. Loading a system therefore built/loaded packages that were not
part of its declared dependency surface, and some `.asd` files retained broad
convenience dependencies (for example `ailh-control` listed runtime, management,
observability, and capability systems whose packages it never imported), while
`ailh-llm` and `ailh-product-adapter` were missing direct owning-system
dependencies. The package graph was already acyclic and enforced separately, but
there was no automated contract between package dependencies and ASDF
`:depends-on` declarations.

**Decision:**

- Promote every production package boundary outside the intentional
  `ailh-foundation` shared-contract bundle (seven packages) to its own ASDF
  system in a root `ailh-<system>.asd` file:
  - `ailh-platform` (`src/kernel/platform/`, no ASDF dependencies);
  - `ailh-llm-providers` (`src/llm/providers/`, depends on `ailh-llm`,
    `ailh-foundation`, `ailh-kernel`, `ailh-platform`);
  - `ailh-agent-protocol` (`src/agent/protocol/`, depends only on
    `ailh-kernel`);
  - `ailh-agent-codec` (`src/agent/codec/`, depends on `ailh-agent`,
    `ailh-foundation`, `ailh-kernel`, `ailh-llm`);
  - `ailh-context` (`src/agent/context/`, depends on `ailh-agent-protocol`,
    `ailh-content`, `ailh-foundation`, `ailh-kernel`, `ailh-llm`,
    `ailh-platform`);
  - `ailh-context-bridge` (`src/agent/context-bridge/`, depends on
    `ailh-agent`, `ailh-agent-protocol`, `ailh-content`, `ailh-context`,
    `ailh-llm`).
- Remove the moved modules from `ailh-kernel.asd`, `ailh-llm.asd`, and
  `ailh-agent.asd`; `ailh-kernel` now depends only on `ailh-platform`,
  `ailh-llm` no longer depends on providers, and `ailh-agent` no longer hosts
  protocol/codec/context/context-bridge or depends on those concrete systems.
- Set every production module system's direct `:depends-on` to the exact set
  of owning systems for its packages' `defpackage` `:use`/`:import-from`
  dependencies plus qualified `package:` references in its source files. This
  also fixes missing direct edges (`ailh-llm` to kernel/platform,
  `ailh-product-adapter` to foundation, `ailh-execution-adapters` to kernel,
  and `ailh-context` to platform) and removes broad convenience edges from
  `ailh-control`, `ailh-builtins`, `ailh-persistence`, `ailh-agent`, etc.
- Make `ailh-product` depend on all 31 production module systems exactly, and
  register the six new `.asd` files in `ailh.asd`, the check/coverage scripts,
  and the architecture system list. Update test scripts/mocks that loaded
  `ailh-llm` or `ailh-control` expecting provider/observability/runtime packages
  as side effects to load the systems they actually import (`ailh-llm-providers`,
  `ailh-runtime`, `ailh-observability`, `ailh-management`, `ailh-integrations`)
  and import canonical `ailh-json` in the mock integration server.
- Add `t/architecture/system-boundary-tests.lisp`
  (`system-vs-package-dependency-boundaries`) which walks ASDF `:components`
  (not filesystem directories, so stale removed submodule folders cannot leak
  into ownership), parses package definitions, scans qualified package
  references, and enforces: one package per production module system (with
  documented exceptions: `ailh-foundation` owns seven shared packages;
  `ailh-execution` owns `ailh-execution-core`), exact direct dependency parity
  in both directions, an acyclic system graph, `ailh-platform` dependency-free,
  `ailh-kernel` -> `ailh-platform`, `ailh-foundation` -> kernel/platform,
  protocol/codec/context/bridge isolation, gateway/provider isolation, and an
  umbrella `ailh-product` equal to all production module systems. Update
  existing architecture assertions that encoded old broad dependencies to assert
  the new one-way boundaries.

**Consequences:**

- The production model is 31 single-purpose module systems plus the
  `ailh-foundation` seven-package contract bundle; canonical ASDF systems total
  35 including `ailh`, `ailh-product`, `ailh-plugin-hello`, and `ailh-tests`.
  Source layout, directories, packages, and systems now align for every module:
  `src/kernel/platform/`, `src/llm/providers/`, and the four `src/agent/`
  subpackages load independently with minimal dependency closure.
- No package or public API changed: the package graph remains 37 packages, 211
  edges, 0 cycles, 5365 exports, 399 production source files, and 104631
  production lines. Runtime/profile/control/session/event compatibility
  surfaces are unchanged.
- New dependency edges must be reflected in the owning `.asd` exactly; adding a
  broad convenience dependency or hiding a package under another system's
  `:components` fails `system-vs-package-dependency-boundaries`. Future RFC
  modules added via the R6-04 template must declare their own system/package
  boundary and pass this check.
- Targeted architecture, integration, CLI, and full FiveAM suites pass after
  updating scripts and mocks; the full `./scripts/check.sh` gate passes with zero
  compiler warnings and 18944 FiveAM checks (18942 pass, 2 opt-in live-provider
  skips, 0 failures), Emacs 7/7, documentation consistency, benchmark, coverage
  (minimum 40%), and reproducible release checks.

## ADR-0141: Replace the services re-export facade with service-owned APIs

**Status:** Accepted (post-R6 architecture hardening)

**Context:** ADR-0138 left 12 lower-layer symbols exported by `ailh-services`
as an intentional UI-facing facade because `ailh-cli` may depend only on
`ailh-services` and `ailh-protocols`: `harness-error`, `unknown-session`, seven
control conditions (`control-protocol-error`, `control-protocol-error-code`,
`control-protocol-error-reason`, `control-client-error`,
`control-client-transport-error`, `control-remote-error`,
`control-resync-required`), `read-safe-profile-file`, and
`format-health-report`/`format-plugin-report`. Those symbols were interned in
lower packages, so `ailh-services` still leaked lower-layer implementation
types and helpers through its public package surface. The services `:export`
list also contained duplicate `application-service-orchestration` and
`application-service-diagnostics` entries.

**Decision:**

- Define a service-owned condition hierarchy in `src/services/conditions.lisp`:
  internal `service-error` (derived from the lower `harness-error` internally
  imported but not exported), `cli-error`/`invalid-cli-arguments`/
  `invalid-headless-profile` derived from it, `service-unknown-session`, and
  the exported control conditions `service-control-error`,
  `service-control-error-code`, `service-control-error-reason`,
  `service-control-client-error`, `service-control-client-transport-error`,
  `service-control-remote-error`, and `service-control-resync-required`.
- Export `service-error-kind` as the UI classification API (`:not-found` for
  service or lower `unknown-session`, `:error` for harness/service errors,
  `:unexpected` otherwise); `ailh-cli` catches `cli-error` explicitly and uses
  `service-error-kind` for its generic handler instead of importing
  `harness-error` or `unknown-session`.
- Translate escaped lower `control-protocol-error` conditions at the service
  boundary (`%with-service-control-errors`) for the control-host follow/
  subscribe/poll/request/dispatch/result operations and public control client/
  server/connect/default-call operations, preserving code/reason/details/cause
  and resync cursor/earliest or remote response fields. `application-service-context-report` signals the service-owned unknown-session condition.
- Add service-owned wrappers `service-read-profile-file`,
  `service-format-health-report`, and `service-format-plugin-report` in
  `src/services/profile.lisp` and `application-management.lisp`, delegating
  internally to management helpers without exporting those helpers. Update
  `ailh-cli` to import and call only these service-owned names and the new
  service control conditions/accessors.
- Remove the 12 old symbols from the `ailh-services` export list and replace
  them with the 12 service-owned APIs; remove the two duplicate service export
  entries. Add `services-export-surface-is-service-owned` in
  `t/architecture/system-boundary-tests.lisp` (all external services symbols
  must be interned in `ailh-services`, old re-export names absent, new APIs
  present, source `:export` duplicate-free) and behavioral tests in
  `t/services/services-extraction-tests.lisp` (UI classification and
  control resync/transport error translation).
- Update architecture, developer, baseline, package-dependency, contract
  inventory, roadmap, and refactoring-roadmap documentation.

**Consequences:**

- `ailh-services` has no lower-layer re-exports: all of its 183 external
  symbols are service-owned. The 12 UI-facing names are replaced one-for-one by
  service-owned APIs, CLI/UI behavior (exit codes, error envelopes/messages,
  profile reading, report formatting) is preserved, and the duplicate export
  entries are gone.
- Reported production export entries drop from 5365 to 5363 solely because the
  two duplicate `:export` entries were removed (the package graph remains 37
  packages, 211 edges, 0 cycles). Adding `src/services/conditions.lisp` changes
  production source files from 399 to 400 and lines from 104631 to 104794.
- Lower-layer control/management/kernel/session conditions still exist and are
  used internally by the service layer; UI clients must use the service-owned
  conditions/accessors and `service-error-kind` instead of importing lower
  layers or relying on re-exports. Future UI-facing helpers belong in
  `ailh-services` as owned APIs or in protocol adapters rather than as
  re-exports.
- The full `./scripts/check.sh` gate passes with zero compiler warnings and
  18995 FiveAM checks (18993 pass, 2 opt-in live-provider skips, 0 failures),
  Emacs 7/7, CLI smoke, documentation consistency, benchmark, coverage 66.1%
  (minimum 40%), and reproducible release checks.

## ADR-0142: Prune stale package imports and freeze kernel/services export budgets

**Status:** Accepted (post-R6 architecture hardening)

**Context:** ADR-0140 aligned every ASDF system dependency with its package
imports, but many `package.lisp` import lists still contained symbols with no
remaining source references. That made the system graph look minimal while
still carrying dead package edges and broad dependency lists. The package
definitions also accumulated duplicate imports, a duplicate
`execution-usage-ledger` export, malformed import blocks with standalone
closing parens, and a package-less `src/control/host-services/` directory that
needed an explicit compliance exception. Finally, `ailh-kernel` (365 exports)
and `ailh-services` (183 exports) had no reviewed growth ceiling.

**Decision:**

- Prune every production package's `:import-from` lists to symbols actually
  referenced by its owned source files (excluding strings/comments,
  package-qualified or keyword references, and exported re-exports). Remove
  duplicate imports and duplicate exports; normalize each `:import-from` block
  to one symbol per line with the closing paren attached to the final symbol.
  Add `production-package-definitions-are-duplicate-free-and-well-formed` in
  `t/architecture/compliance-tests.lisp` to reject duplicate imports/exports,
  standalone closing parens, and malformed import option lines.
- Remove the resulting stale whole-package edges and overbroad system
  dependencies:
  - route `control-host-cancel-subagent` through existing
    `ailh-product-adapter` helpers (`orchestration-cancel-subagent`,
    `orchestration-interrupt-subagent`, `orchestration-runtime-subagent-list`)
    instead of importing `ailh-orchestration`, so `ailh-control.asd` drops
    `ailh-orchestration`; condition behavior for missing managers, unknown
    identifiers, cancellation, and interruption is preserved;
  - drop `ailh-agent-protocol` from `ailh-agent-lifecycle.asd` (its three
    imports were unused); and
  - drop the unused `ailh-telemetry` package import from `ailh-builtins`
    (its system dependency on `ailh-foundation` remains for other foundation
    packages).
- Flatten `src/control/host-services/*.lisp` into
  `src/control/host-session.lisp`, `host-approval.lisp`, `host-agent.lisp`,
  `host-human-command.lisp`, `host-orchestration.lisp`, `host-management.lisp`,
  `host-diagnostics.lisp`, and `host-protocol.lisp` under the existing
  `ailh-control` package; preserve serial load order in `ailh-control.asd`.
  Remove the `src/control/host-services` exception from
  `%compliance-source-directories-without-package` so every production source
  directory with Lisp files must own a `package.lisp`.
- Freeze the reviewed public export surfaces of `ailh-kernel` at 365 symbols
  and `ailh-services` at 183 symbols. Add `kernel-and-services-export-budgets`
  in `t/architecture/system-boundary-tests.lisp` to enforce the ceilings,
  duplicate-free `:export` lists, external-symbol parity, and no foreign
  re-exports. Update package-graph/system-boundary tests to guard the removed
  stale edges and document the budgets in the architecture baseline and
  developer guide.
- Add a focused `:ailh-control-m16` test covering subagent cancellation through
  the product-adapter path (no-manager, unknown identifier, cancel result, and
  settled subagent status).

**Consequences:**

- The package graph loses three edges (`ailh-control -> ailh-orchestration`,
  `ailh-agent-lifecycle -> ailh-agent-protocol`, `ailh-builtins -> ailh-telemetry`) and becomes 37 packages, 208 edges, 0 cycles, with 5362
  export entries, 400 production source files, and 103930 production lines.
  `ailh-control.asd` drops to nine direct system dependencies and
  `ailh-agent-lifecycle.asd` to six.
- No runtime API is removed or renamed; the duplicate `execution-usage-ledger`
  export entry is removed without changing the external symbol set, and all
  public control/services/kernel behavior is preserved. Flattening the control
  host files removes a directory-level package exception without introducing a
  new package or system.
- `ailh-kernel` and `ailh-services` can no longer grow exports silently:
  future additions require an explicit budget review in
  `*reviewed-export-budgets*`; reductions remain allowed.
- The full `./scripts/check.sh` gate passes with zero compiler warnings,
  19178 FiveAM checks (19176 pass, 2 opt-in live-provider skips, 0 failures),
  Emacs 7/7, CLI smoke, documentation consistency, benchmark, coverage 66.8%
  (minimum 40%), and reproducible release checks.

## ADR-0143: Organize examples and templates by purpose

**Status:** Accepted (repository layout hardening)

**Context:** Example and template assets were spread across four locations:
`profiles/*.sexp.example`, `examples/market-data-mcp/`, `plugins/hello/`, and
`templates/new-module/`. The first three are user-facing examples or safe
configuration templates; `templates/new-module/` is contributor scaffolding
that is copied into `src/`, `t/`, and `docs/` and checked by compliance tests.
Treating them as one flat directory would mix copy-only scaffolding with
runnable/copyable user examples and obscure their different ownership and
validation rules.

**Decision:**

- Consolidate user-facing examples under top-level `examples/`, grouped by
  purpose:
  - `examples/profiles/` — safe `.sexp.example` profile templates, including
    the generic `profile.sexp.example`, equity research, live acceptance, and
    the market-data MCP health check;
  - `examples/skills/` — copyable `skill.sexp` skill directories (for example
    `equity-research`);
  - `examples/plugins/hello/` — the loadable `ailh-plugin-hello` ASDF
    system (`ailh-plugin-hello.asd` points to this path);
  - `examples/market-data-mcp/` — local credential wrapper example;
  - `examples/README.md` — index explaining each group and copy/secret rules.
- Keep `templates/new-module/` as the only contributor source-scaffolding
  template, separate from `examples/`, because it is copied into a module and
  validated as a structural fixture rather than executed as an example.
- Update scripts, tests, profile comments, user/developer documentation, and
  README layout references to the new paths. Add a compliance guard
  (`example-and-template-assets-are-organized-by-purpose`) that rejects
  top-level `profiles/` or `plugins/` directories and verifies the expected
  example/template assets and the `ailh-plugin-hello.asd` pathname.

**Consequences:**

- Root layout now has one conventional user-facing `examples/` tree plus
  `templates/` for scaffolding; no top-level `profiles/` or `plugins/`
  directories. User commands copy from `examples/profiles/...` and load
  `./examples/plugins/hello`; all behavior and file formats are unchanged.
- The reference plugin remains a loadable ASDF system; its identity was later
  standardized as `:hello` / `ailh-plugin-hello`.
- The compliance suite verifies the layout so new examples/templates do not
  drift into ad-hoc top-level directories.

## ADR-0144: Follow the XDG Base Directory Specification for user-scoped paths

**Status:** Accepted (runtime path compliance)

**Context:** Application defaults previously mixed user-scoped state into a
single legacy `~/.ailisp-harness/` tree (`plugins/`, `skills/`, `workflows/`).
That ignores the XDG Base Directory environment variables, makes user files
harder to separate into configuration/data/cache/state categories, and bypasses
the injectable runtime environment used by the platform layer. Profiles and CLI
options already allow explicit paths, so the defaults only apply when callers
do not supply a directory.

**Decision:**

- Add an XDG Base Directory resolver to the dependency-free `ailh-platform`
  system (`src/kernel/platform/xdg.lisp`), reading environment variables through
  the existing injectable `environment-variable`/`runtime-adapter` boundary.
  Export `xdg-config-home`, `xdg-data-home`, `xdg-state-home`,
  `xdg-cache-home`, `xdg-runtime-directory`, and application-directory helpers
  `xdg-config-directory`, `xdg-data-directory`, `xdg-state-directory`, and
  `xdg-cache-directory`.
- Accept only non-empty absolute paths from `XDG_CONFIG_HOME`, `XDG_DATA_HOME`,
  `XDG_STATE_HOME`, `XDG_CACHE_HOME`, and `XDG_RUNTIME_DIR`. Empty, relative, or
  malformed values are ignored and use the specification fallback:
  `XDG_CONFIG_HOME` -> `$HOME/.config`, `XDG_DATA_HOME` -> `$HOME/.local/share`,
  `XDG_STATE_HOME` -> `$HOME/.local/state`, `XDG_CACHE_HOME` -> `$HOME/.cache`;
  `XDG_RUNTIME_DIR` has no default fallback and returns `NIL`.
  Application directory names must be a single safe path segment.
- Map current application-owned defaults by XDG category:
  - config: user skills under `$XDG_CONFIG_HOME/ailisp-harness/skills/` and
    user workflows under `$XDG_CONFIG_HOME/ailisp-harness/workflows/`
    (`ailh-runtime`);
  - data: local plugin store under `$XDG_DATA_HOME/ailisp-harness/plugins/`
    (`ailh-management`, which now declares a direct `ailh-platform` system
    dependency);
  - state/cache: helpers are available for future persistent state/cache
    ownership, while existing explicit session/attachment/artifact directory
    configuration and the memory-backend default are preserved unchanged.
- Keep explicit CLI/profile paths highest priority (`--profile`,
  `--session-dir`, `--plugin-dir`, `:plugin-directory`,
  `:skill-directories`, `:workflow-directories`, `:session-directory`,
  `:attachment-directory`, `:artifact-directory`,
  `:subagent-session-directory`). Remove the legacy `~/.ailisp-harness/...`
  defaults and document migration to the XDG locations.
- Add platform unit tests for environment precedence, defaults, invalid
  (empty/relative) values, runtime-directory fallback, and invalid application
  names; add management/runtime tests proving the default plugin/skill/workflow
  paths honor XDG configuration, and add an architecture compliance guard that
  confines direct `user-homedir-pathname` use to the platform XDG resolver.

**Consequences:**

- Default user paths now honor XDG environment variables and standard fallback
  directories across supported platforms; the package graph gains the
  `ailh-management -> ailh-platform` edge and `ailh-platform` gains nine
  exported XDG symbols. Metrics become 37 packages, 209 edges, 0 cycles, 5371
  exported symbol entries, 401 production source files, and 104046 production
  lines.
- Existing explicit profile/CLI directory behavior, session/attachment/artifact
  memory defaults, and workspace-scoped `.ailisp-harness/worktrees` and
  `.ailisp-harness-run-code-*` paths are unchanged. Users who relied on the old
  `~/.ailisp-harness/` default locations must move those files to the XDG
  directories documented in the README/user guide.
- XDG resolution is testable through the existing fake runtime environment
  without touching the host filesystem or environment.

## ADR-0145: Opt-in XDG default profile discovery

**Status:** Accepted (CLI/profile usability)

**Context:** After XDG Base Directory compliance, a user's profile still had to
be passed explicitly with `--profile` for every command, even when a standard
per-user config location was available. Automatically loading a profile would
change existing no-profile CLI semantics (memory session backend and default
composition) and could surprise scripts, so discovery must be opt-in while
keeping explicit `--profile` authoritative.

**Decision:**

- Add `ailh-management:default-profile-path`, returning
  `$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` (fallback
  `$HOME/.config/ailisp-harness/profile.sexp`) through
  `xdg-config-directory`. This is the canonical default profile file location.
- Extend `resolve-service-profile` to discover that path only when no supplied
  profile or explicit `:profile` option is present and discovery is opted in
  with CLI `--discover-profile` or `AILISP_HARNESS_DISCOVER_PROFILE=1` (trimmed
  value exactly `1`). If the file exists, load it as if it were passed via
  `--profile` (including `:extends`, `:patches`, and composition selection); if
  missing, preserve the existing no-profile path without error; if present but
  invalid, fail closed with `invalid-headless-profile` (CLI exit code 4).
- Explicit `--profile` and programmatic supplied profiles remain highest
  priority and never consult discovery. No-profile behavior without opt-in is
  unchanged.
- Document the CLI flag, environment opt-in, path, precedence, fallback, and
  invalid-file behavior in README, configuration, user guide, architecture, and
  developer guide; provide `examples/profiles/profile.sexp.example` as a
  generic secret-free starting point; add management/CLI tests for path
  resolution, opt-in flag/environment, explicit-profile precedence,
  missing/invalid target, and no-profile preservation.

**Consequences:**

- Users can opt into a persistent default profile under XDG config while
  existing scripts and no-profile invocations behave identically.
  `ailh-management` gains one exported API (`default-profile-path`), and
  `ailh-services` imports `environment-variable` from `ailh-platform` (the
  system edge already exists); the package graph remains 37 packages, 209
  edges, and 0 cycles.
- Metrics become 37 packages, 209 edges, 0 cycles, 5372 export entries, 401
  production source files, and 104091 production lines.

## ADR-0146: Report build commit metadata instead of milestone releases

**Status:** Accepted (versioning and build metadata)

**Context:** The kernel exposed a hardcoded milestone identifier
(`+ailisp-harness-release+` / `M35`) that leaked into CLI version output,
runtime diagnostics, SDK initialize metadata, and release manifests. Those
development-task milestones are not product version identifiers, and
script-built executables did not embed the source Git commit ID, making it
hard to correlate a binary or diagnostics report with its source revision.
The release manifest already recorded the full Git SHA and dirty state but not
a `git describe`-style identifier, and the source-run CLI had no commit
metadata at all.

**Decision:**

- Bump the product version to `0.3.0` in `VERSION` and replace the milestone
  metadata (`+ailisp-harness-release+`, `+cli-release+`) with
  `+ailisp-harness-commit+` / `+cli-commit+`. The kernel and services export
  budgets remain unchanged, and no new package or system edges are added.
- Resolve the commit ID at load/build time from `AILISP_HARNESS_GIT_COMMIT`,
  falling back to `"unknown"` when no ID is injected.
  `scripts/build-executable.sh` and `scripts/ailisp-harness` derive it from
  `git describe --tags --always --dirty`; extracted release archives without
  `.git` fall back to `BUILD-MANIFEST.sexp`, and callers can override it with
  `AILISP_HARNESS_GIT_COMMIT`.
- Print `ailisp-harness <version> (commit <id>)` from both CLI version output
  and `ailisp-harness-version-string`, expose `:commit` in runtime diagnostics,
  and include `"commit"` in SDK `serverInfo` and ACP `agentInfo` while removing
  their milestone release fields.
- Record `:git-describe` in `BUILD-MANIFEST.sexp` alongside the existing
  `:git-commit` and `:git-dirty` fields, remove the milestone `:release` field,
  and make `scripts/check-release.sh` verify the manifest and executable commit
  metadata and reject milestone release output.
- Update README, user guide, developer guide, architecture, roadmap, release
  notes, changelog, tests, and compliance checks for the version and commit
  metadata.

**Consequences:**

- Product version output and artifact metadata now contain the product version
  and Git commit ID without development milestone tags (`Mxxx`), so users and
  diagnostics can correlate executables and protocol metadata with source
  revisions.
- This is an intentional metadata compatibility change: `+ailisp-harness-release+`,
  `+cli-release+`, runtime `:release`, SDK `serverInfo.release`, and manifest
  `:release` are removed in favor of `commit`/`:git-describe`. Control, SDK, and
  ACP protocol versions and wire method shapes remain unchanged.
- Metrics become 37 packages, 209 edges, 0 cycles, 5372 export entries, 401
  production source files, and 104091 production lines.

## ADR-0147: Unify product-specific prefixes on AILisp Harness naming

**Status:** Accepted (naming consistency)

**Context:** Product and alias prefixes were already standardized on
`ailisp-harness`, but remaining environment variables, telemetry attributes
and metrics, and some RFC examples still used older prefixes with the `lisp`
form. Those names leak an outdated product prefix into user-facing
configuration, scripts, tests, examples, documentation, and observability
backends.

**Decision:**

- Rename every environment variable from the old `LISP_HARNESS_*` prefix to
  `AILISP_HARNESS_*` across source, scripts, tests, examples, and
  documentation, including `AILISP_HARNESS_DISCOVER_PROFILE`,
  `AILISP_HARNESS_CONTROL_TOKEN`, `AILISP_HARNESS_GIT_COMMIT`,
  `AILISP_HARNESS_BUILD_OUTPUT`, `AILISP_HARNESS_COVERAGE_MIN`,
  `AILISP_HARNESS_LIVE_*`, and `AILISP_HARNESS_MARKET_MCP_*`.
- Rename telemetry attributes and metric names from `lisp_harness.*` and
  `lisp_harness_*` to `ailisp_harness.*` and `ailisp_harness_*`, including
  model-gateway component labels, provenance/cost attributes, session/token
  metrics, OTLP event attributes, tests, and RFC-0011 examples.
- Update remaining generic/RFC examples using the standalone `lisp-harness`
  prefix to `ailisp-harness` (RFC-0000). Preserve prior names only in
  historical decision/release notes describing earlier renames and in
  architecture tests that assert legacy system/package names remain absent,
  consistent with ADR-0097.
- Apply a hard switch without old-name aliases; update tests to exercise the
  new environment variables and telemetry keys and document the breaking
  configuration/observability rename in release notes and the changelog.

**Consequences:**

- Users must rename environment variables to the `AILISP_HARNESS_*` prefix;
  old variable names are no longer read. Observability consumers must update
  metric and attribute prefixes from `lisp_harness` to `ailisp_harness`.
- No package, export, or system dependency graph changes occur, and production
  metrics remain 37 packages, 209 edges, 0 cycles, 5372 export entries, 401
  production source files, and 104091 production lines.

## ADR-0148: Support the legacy `$HOME/.ailisp-harness/` user directory alongside XDG

**Status:** Accepted (user-directory compatibility)

**Context:** ADR-0144 routed all default user paths to the XDG Base Directory
Specification and removed the legacy `~/.ailisp-harness/` defaults. Users and
existing installations still keep skills, workflows, plugins, and profiles under
the single legacy `~/.ailisp-harness/` tree, and environments without XDG
variables should be able to use either location. Keeping XDG support while also
supporting the legacy default avoids breaking those installations without
reintroducing direct `user-homedir-pathname` use in capability modules.

**Decision:**

- Add per-user application-directory helpers to `ailh-platform`
  (`src/kernel/platform/xdg.lisp`): `user-config-directory`,
  `user-data-directory`, `user-state-directory`, `user-cache-directory`, and
  the candidate-list helpers `user-config-directories` and
  `user-data-directories`. Resolution order is: a valid absolute
  `XDG_*_HOME` value selects `$XDG_*_HOME/ailisp-harness/`; otherwise an
  existing legacy `$HOME/.ailisp-harness/` directory is used; otherwise the XDG
  specification fallback (`$HOME/.config/ailisp-harness/`,
  `$HOME/.local/share/ailisp-harness/`, etc.) applies.
- Candidate-list helpers include both existing XDG and legacy locations with
  the preferred directory first, and return only the preferred path when
  neither exists. Runtime user skills/workflows scan the candidate config
  directories (`skills/` and `workflows/` layers, preferred first); plugin
  discovery and profile discovery scan candidate data/config directories
  (`default-plugin-directories`, `default-profile-paths`) without overriding
  explicit CLI/profile paths.
- Update `ailh-management:default-profile-path` and `default-plugin-directory`
  to use the new preferred-directory helpers, and add
  `default-profile-paths`/`default-plugin-directories` for discovery.
  `resolve-service-profile` selects the first existing candidate profile when
  opt-in discovery is enabled. Explicit `--profile`, `--plugin-dir`, and
  profile directory settings keep priority.
- Extend platform, management, runtime, and CLI tests for legacy-only,
  XDG-only, explicit-XDG-over-legacy, and coexistence cases, and document the
  dual-location resolution order in README, configuration, user guide,
  architecture, developer guide, examples, and release notes.

**Consequences:**

- Existing `~/.ailisp-harness/{skills,workflows,plugins,profile.sexp}` files
  continue to work without migration, while XDG locations remain supported and
  explicit XDG environment variables take precedence. Both existing locations
  are discovered together, with the preferred directory winning for duplicate
  names.
- `ailh-platform` gains six exports and `ailh-management` gains two exports;
  package edges are unchanged. Metrics become 37 packages, 209 edges, 0 cycles,
  5380 export entries, 401 production source files, and 104221 production
  lines.

## ADR-0149: Use state/cache user directories for runtime storage defaults

**Status:** Accepted (user-directory defaults)

**Context:** ADR-0148 added `user-state-directory` and `user-cache-directory`
resolution for XDG and legacy `$HOME/.ailisp-harness/` locations, but runtime
defaults still treated omitted session, subagent-session, attachment, and
artifact directories as memory-only (`NIL`). Users had to configure each
directory explicitly even though the platform already knew the appropriate
state/cache locations, and the legacy tree already contains `sessions/` and
similar directories.

**Decision:**

- Wire the resolved user directories into runtime defaults:
  - profile/CLI session backend and profile loading use state `sessions/`;
  - `:subagent-session-directory` defaults to state `subagent-sessions/`;
  - `:attachment-directory` defaults to state `attachments/`;
  - `:context :artifact-directory` defaults to cache `artifacts/`.
- Keep explicit paths highest priority and preserve a memory-only override:
  explicit `nil` for `:session-directory`, `:subagent-session-directory`,
  `:attachment-directory`, or `:context :artifact-directory` selects the
  existing memory backends/stores. If no user state/cache directory can be
  resolved, runtime defaults fall back to memory instead of failing.
- Update `make-runtime-config` with an omitted-vs-explicit-`nil` sentinel so
  programmatic callers can distinguish the default directory from an explicit
  memory choice; `runtime-config-from-profile-plist` forwards only supplied
  profile keys (including explicit `nil`).
- Update `load-headless-profile`/`resolve-service-session-backend` to resolve
  omitted session directories through the state sessions directory while
  preserving explicit profile/CLI paths and explicit profile `nil` memory
  selection.
- Isolate XDG config/data/state directories and the application cache directory
  in test, coverage, acceptance, and benchmark scripts so default persistence
  never touches host user directories during validation.
- Extend runtime, management, and CLI tests for XDG/legacy state/cache
  defaults, file-backed store/session creation, and explicit memory overrides;
  update README, configuration, user guide, architecture, developer guide,
  examples, release notes, and changelog.

**Consequences:**

- Sessions, subagent sessions, attachments, and artifacts are durable by
  default under the resolved user state/cache directories, while explicit
  configuration remains authoritative and `nil` still selects memory-only
  behavior. Fresh environments without a home directory continue to use memory.
- No package edges or export counts change. Metrics become 37 packages, 209
  edges, 0 cycles, 5380 export entries, 401 production source files, and 104277
  production lines.

## ADR-0150: Expose provider model listing through the CLI

**Status:** Accepted (provider diagnostics/CLI visibility)

**Context:** The model capability catalog already contained configured model
metadata, but CLI users could only inspect the configured `model` report or
full `context` report. There was no way to query a provider's supported model
list. Provider HTTP adapters already owned credentials, headers, transport, and
redacted error mapping, so remote discovery belongs there rather than in CLI or
runtime code.

**Decision:**

- Add `provider-list-models` to `ailh-llm` with a base `llm-provider` method
  returning the configured capability catalog, and an HTTP provider override
  that queries a single GET `/models` endpoint when `:refresh t`. DeepSeek
  derives `https://api.deepseek.com/models` from an `/anthropic` base and uses
  Bearer authorization; OpenAI-compatible providers use `<base-url>/models`.
  Remote parsing accepts arrays/`data`/`models`, deduplicates in order, rejects
  malformed identifiers, bounds results to 512 models and 256-character IDs,
  merges local model capability metadata by model ID, and maps HTTP/transport
  failures through existing provider error handling with secret redaction.
- Extend `runtime-model-report` with `:refresh-models` and model-list fields
  (`:models`, `:model-list-source`, `:model-list-remote-p`,
  `:model-list-count`), and pass `:refresh-models` through the services
  diagnostics facade without adding services exports.
- Add CLI `models [PROVIDER-ID] [--refresh|--offline] [--json]`: resolve the
  provider from positional/`--provider-id`/profile defaults, show catalog data
  by default, auto-query the remote endpoint when the provider is found, its
  credential is available, and `--offline` is absent, fall back to the catalog
  with a `remote-error` diagnostic on automatic failure, propagate errors for
  explicit `--refresh`, and use catalog-only output for `--offline`. Unknown
  providers use exit code 3.
- Add focused provider and CLI tests (catalog, mock-transport/mock-server
  remote listing, fallback/refresh/offline/JSON), and update README, user
  guide, architecture, release notes, and changelog.

**Consequences:**

- Users can inspect provider-supported models from the CLI without writing Lisp
  or inspecting provider configuration directly. Model discovery remains
  provider-owned, bounded, credential-aware, and redacted; automatic refresh
  failures degrade to the configured catalog while explicit refresh fails
  visibly.
- `ailh-llm` gains one export (`provider-list-models`); package edges and the
  services export budget are unchanged. Metrics become 37 packages, 209 edges,
  0 cycles, 5381 export entries, 401 production source files, and 104588
  production lines.
- Remote model listing supports single-request `/models` endpoints without
  pagination and depends on a working credential.

## ADR-0151: Co-locate agent-lifecycle under src/agent/lifecycle

**Status:** Accepted (source-layout alignment)

**Context:** The agent capability family already keeps its independent ASDF
systems under `src/agent/` (`protocol/`, `codec/`, `context/`, and
`context-bridge/`), while `ailh-agent-lifecycle` remained at the top-level
`src/agent-lifecycle/`. It is a distinct upper lifecycle/management system
depending on `ailh-agent`, so merging it into `ailh-agent` would introduce
persistence/definition-registry dependencies into the core loop, but leaving
its source outside the agent-family directory made the physical layout
inconsistent with the documented module relationship.

**Decision:**

- Move the source directory from `src/agent-lifecycle/` to
  `src/agent/lifecycle/` and update `ailh-agent-lifecycle.asd` `:pathname`.
- Keep the ASDF system name `ailh-agent-lifecycle`, package name
  `ailh-agent-lifecycle`, exported symbols, package dependencies, and public
  API unchanged; keep the existing `t/agent-lifecycle/` test module path
  unchanged to avoid unnecessary test-surface churn.
- Update hard-coded source-path assertions and active architecture/developer/
  contract documentation. Historical ADRs and release notes retain the path
  as recorded at the time of those decisions; this ADR supersedes that source
  location for current development.

**Consequences:**

- The source tree now groups all agent-family systems under `src/agent/` while
  preserving the one-way `ailh-agent-lifecycle -> ailh-agent` dependency and
  independent system/package boundaries.
- No package edges, exports, source file/line counts, or runtime behavior
  change. Metrics remain 37 packages, 209 edges, 0 cycles, 5381 export entries,
  401 production source files, and 104588 production lines. Historical ADR
  references to `src/agent-lifecycle/` remain as historical record.

## ADR-0152: Co-locate execution core under src/execution/core

**Status:** Accepted (source-layout alignment)

**Context:** The execution capability family keeps its protocol core and
concrete adapters as separate ASDF systems under `src/execution/`, but the core
directory repeated the parent name as `src/execution/execution-core/`. Sibling
capability families use concise role directories under their family root
(`src/agent/lifecycle/`, `src/agent/protocol/`, `src/llm/providers/`, and
`src/execution/adapters/`). The repeated path reduced consistency without
clarifying package or system ownership.

**Decision:**

- Move the source directory from `src/execution/execution-core/` to
  `src/execution/core/` and update the `ailh-execution.asd` module pathname.
- Keep the ASDF system name `ailh-execution`, package name
  `ailh-execution-core`, exported symbols, package dependencies, and public
  API unchanged; this is a directory-only change, not a public system/package
  rename. The documented system-boundary exception remains in place.
- Update hard-coded source-path assertions and active architecture/developer/
  contract/baseline/roadmap documentation. Historical ADR, history, and release
  notes retain the path as recorded at the time of those decisions; this ADR
  supersedes that source location for current development.

**Consequences:**

- The source tree now uses the consistent `src/execution/{core,adapters}/`
  layout while preserving the one-way execution-core/adapters dependency and
  independent system/package boundaries.
- No package edges, exports, source file/line counts, or runtime behavior
  change. Metrics remain 37 packages, 209 edges, 0 cycles, 5381 export entries,
  401 production source files, and 104588 production lines. Historical path
  references to `src/execution/execution-core/` remain as historical record.

## ADR-0153: Rename the execution core ASDF system to ailh-execution-core

**Status:** Accepted (system/package naming alignment)

**Context:** After the directory move to `src/execution/core/`, the retained
ASDF system `ailh-execution` still differed from its package
`ailh-execution-core` and its source directory role. The system-boundary gate
carried a single production exception for this mismatch. With the execution
adapters in a separate `ailh-execution-adapters` system, the shorter
`ailh-execution` name was also ambiguous about whether it included adapters;
only the core protocol belongs to this system.

**Decision:**

- Rename the ASDF system and definition file from `ailh-execution` /
  `ailh-execution.asd` to `ailh-execution-core` / `ailh-execution-core.asd`.
- Keep the package name `ailh-execution-core`, source directory
  `src/execution/core/`, exported symbols, package dependencies, and runtime
  behavior unchanged.
- Update every `:depends-on`, loader list, compile/coverage script,
  architecture/package-graph test, and active documentation reference to the
  new system name. Remove the now-empty `("ailh-execution" . "ailh-execution-core")` exception from the system-boundary test so every
  production system except the intentional `ailh-foundation` bundle owns a
  same-named package.
- Historical ADRs, architecture history, and older release-note entries retain
  the previous system name as historical record.

**Consequences:**

- ASDF system, package, source directory, and ownership naming now align for
  the execution core; the system-boundary test no longer needs a production
  exception for it.
- This is a hard switch for external ASDF consumers: `(:depends-on "ailh-execution")` must become `(:depends-on "ailh-execution-core")`. No
  package or runtime API changes; package edges, exports, source counts, and
  line counts remain 37 packages, 209 edges, 0 cycles, 5381 exports, 401
  production files, and 104588 production lines.

## ADR-0154: Resume persistent CLI sessions with `--continue`

**Status:** Accepted (MVP CLI continuation)

**Context:** Differential TUI work is deferred, but ordinary CLI users still
need repeated chats whose user, assistant, and tool context survives process
boundaries. The CLI already persists every `run`/`chat` turn into a durable
session and can resume an explicit `--session`/`--session-id`, yet without a
known id there was no direct way to continue the most recently active session.
Session summaries had no activity timestamp, so callers could not distinguish
recently used sessions from lexical backend ordering.

**Decision:**

- Add a backend-internal session activity timestamp
  (`%session-backend-updated-at`) and include `:updated-at` in
  `session-backend-query` summaries. The memory backend tracks it on record
  creation/append/materialization; the file backend derives it from the latest
  generation, journal, or legacy file write date. Public session exports,
  package edges, and dependencies are unchanged.
- Add CLI `--continue` for `run` and `chat`; it resolves the session summary
  with the newest activity time (deterministic id-descending tie-break when
  timestamps are equal) and resumes that session through the existing control
  host/agent log path. `--continue` is mutually exclusive with `--session`,
  `--session-id`, and `--pick-session`, and fails with the not-found exit code
  when no durable session exists.
- Keep default `run`/`chat` behavior (new generated session id) and explicit
  `--session` resume unchanged. CLI handlers pass the resolved session id into
  the existing agent factory, which derives prior model messages from the
  durable event log.
- Cover within-process multi-turn chat, fresh-profile `chat --continue`,
  `run --continue`, latest-session selection/isolation, memory-backend
  continuation, usage conflicts, and the no-session error path with focused
  CLI tests.

**Consequences:**

- Users can run `chat` repeatedly, then `chat --continue` or `run --continue`
  from a new process without losing prior model context and without manually
  copying a generated session id.
- Session summaries gain an additive `:updated-at` field; historical sessions
  without file metadata still get activity times from backend storage. No
  package, dependency, or export changes occur; metrics become 37 packages,
  209 edges, 0 cycles, 5381 exports, 401 production source files, and 104656
  production lines.

## ADR-0155: Adopt All-Plugin Architecture target boundaries

**Status:** Accepted (AP0-01; target architecture, staged migration)

**Context:** RFC-0004 describes a unified Plugin Runtime for all core
subsystems, including Agent Runtime, Tool Runtime, Model Gateway, Memory, and
Execution, while the current implementation follows RFC-0001 and ADR-0001/
ADR-0002's layered modular monolith with optional plugins. In the current code,
only the runtime capability adapter implements the kernel `plugin` protocol in
production; `runtime` and `services` act as a fixed composition root and load
plugins after `make-runtime` has already resolved default capabilities.
`agent`, `tools`, `session`, `persistence`, `security`, `execution`, and
`workflow` are ordinary ASDF modules whose services are assembled directly.
This leaves the architecture target ambiguous: it is unclear which parts are
intended to become plugins, which parts must remain non-plugin infrastructure,
and what security, replay, and compatibility constraints apply during the
transition.

**Decision:**

1. Adopt All-Plugin Architecture as the target runtime composition model:
   except for the bootstrap host, kernel/platform/foundation code, and
   protocol/service-definition libraries, every product capability is provided
   by a plugin in a kernel-managed plugin tree. The plan and gates are tracked
   by [All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md).
2. Define four explicit roles:
   - **Bootstrap host** — creates the kernel/context/catalog, resolves
     profiles, bundles, and patches, boots and shuts down the plugin tree, and
     launches CLI/TUI/control/ACP/Emacs modes. The host contains no capability
     business logic and is intentionally not a plugin.
   - **Kernel, platform, foundation, and protocol/service-definition
     libraries** — provide the plugin runtime, OS/runtime adaptation, shared
     contracts, CLOS generic functions, conditions, and versioned interfaces.
     These remain ordinary ASDF systems and are not plugins.
   - **Built-in core plugins** — package product capabilities such as
     security, execution, model gateway, tools, session/persistence, context,
     agent, workflow, observability, and control. They provide services and
     scoped contributions through kernel lifecycle, effects, config, health,
     and replacement semantics.
   - **Extension plugins** — providers, MCP/LSP integrations, skills, and
     third-party plugins that extend or replace capability contracts through
     the same kernel plugin lifecycle.
3. A plugin is a runtime composition and lifecycle unit, not every ASDF
   system, function, or macro. A protocol/interface library may remain
   non-plugin while one or more provider plugins implement its service
   contract. A module may be wrapped by a core plugin without rewriting its
   internal algorithms.
4. Consumers resolve capabilities through kernel services and scoped context,
   not by importing or constructing concrete implementations. Core plugins
   register resources through reversible effects/scopes, validate
   configuration, expose health, and clean up on stop/unload. Per-agent
   context/scope resolution must support local overrides and deterministic
   disposal.
5. Security constraints are mandatory for the target architecture:
   - Security, execution, approval, policy, and session-persistence service
     contracts are protected/trusted contracts.
   - Untrusted or external plugins must not silently provide or replace a
     protected contract; replacement requires explicit profile/policy
     authorization and fails closed otherwise.
   - Plugin manifests declare permissions and contracts; plugin loading keeps
     safe parsing (`*read-eval*` disabled where data is read as S-expression),
     size bounds, secret redaction, and trust-boundary checks.
   - No plugin, including a built-in core plugin, may bypass the centralized
     guarded tool pipeline, approval hooks, sandbox policy, capability-token
     validation, or audit requirements.
6. Replay and determinism constraints are mandatory:
   - Durable session/control metadata must identify the effective plugin
     composition (plugin IDs, versions, service providers, and contract
     versions) that produced a session.
   - Replay, fork, export, and import must validate compatibility with the
     recorded composition or apply a documented migration; incompatible
     compositions fail clearly instead of silently changing behavior.
   - Durable event and schema ownership stays with the domain contract, and
     model-visible inputs remain logged/reconstructable; plugin lifecycle side
     effects do not become hidden model-visible state.
7. Compatibility during migration:
   - CLI flags, profile formats and layered precedence, control/ACP JSON-RPC
     schemas, session/event formats, MCP/LSP contracts, plugin manifests, and
     example plugins remain compatibility surfaces.
   - Keep S-expression configuration and ASDF; do not introduce Node.js/YAML/
     pnpm as runtime requirements. Code-level hot module replacement is not an
     initial AP0–AP6 goal; first deliver composition-time plugin trees with
     explicit reload/restart.
   - The existing R0–R6 module boundaries and dependency guards remain valid
     while core modules are wrapped by plugins. New work must not add new
     direct capability construction in `runtime`, `services`, or consumers;
     use service/context contracts or an explicitly documented compatibility
     adapter.
   - Breaking a compatibility surface requires an ADR, schema/version
     migration, and documented rationale.

**Consequences:**

- RFC-0004's unified Plugin Runtime and RFC-0001/ADR-0002's layered modular
  monolith are reconciled: the layered view is the current transitional
  implementation, while the All-Plugin plugin tree is the target; a plugin is
  the runtime composition unit rather than every ASDF library.
- Existing core modules remain valid implementation libraries behind future
  plugin wrappers; migration proceeds through AP0–AP6 rather than a big-bang
  rewrite.
- Protected-service policy and plugin-composition recording become acceptance
  requirements for later AP2/AP5/AP6 tasks.
- This ADR adds no runtime code and causes no package, dependency, export,
  source-count, or behavior changes. AP0-01 is complete when the ADR and the
  architecture/RFC-0004 wording are reconciled; implementation begins with
  AP0-02.

## ADR-0156: Validate scoped plugin contributions through open capability hooks

**Status:** Accepted (AP1-05)

**Context:** `plugin-contribute` stores arbitrary values in scoped contribution
namespaces, while the kernel must remain capability-free and cannot know the
tool, prompt, provider, or skill value types. Registry consumers also need
consistent conflict, replacement, and disposal behavior, and a plugin may need
to contribute to a shared ancestor scope without leaking contributions after
stop, unload, or failed start.

**Decision:**

1. The kernel exposes the open generic
   `plugin-contribution-validation-error (namespace id value)`, whose default
   method accepts custom namespaces by returning NIL. Capability packages add
   methods for their own namespaces and return a reason string for invalid
   type/id combinations; `plugin-contribute` signals
   `invalid-plugin-contribution` before registering invalid values.
2. `plugin-contribute` supports an optional target `:scope`. It defaults to the
   active plugin scope; a different target scope also attaches a wrapper effect
   to the plugin scope that disposes the target contribution. If wrapper
   attachment fails, the target contribution is rolled back immediately.
3. Scoped contribution conflicts keep signaling `duplicate-scope-contribution`
   unless `:replace t` is supplied. Replacement keeps the existing order
   position and turns the previous effect into a no-op; effect disposal removes
   only the current contribution.
4. Tool, prompt, provider, and skill registries accept `:scope`/`:replace` on
   registration, resolve live attached-scope effective contributions over local
   definitions, and skip disposed attached scopes so post-stop reads fall back
   to local definitions instead of signaling `scope-disposed`.

**Consequences:**

- The kernel remains capability-free while namespace-specific validation lives
  with the owning capability module.
- Plugins can share contributions (for example on the kernel root scope) while
  retaining lifecycle-owned cleanup and rollback semantics.
- Existing contribution and registry calls remain valid; the new arguments,
  condition, and generic function are additive under the AP1 compatibility
  matrix.

## ADR-0157: Introduce a capability-free bootstrap host system

**Status:** Accepted (AP2-01)

**Context:** AP1 added service injection, scoped contributions, diagnostics,
and service-driven plugin activation, but profile resolution, kernel/context/
plugin-catalog creation, plugin-tree lifecycle, and host-mode launch were still
split between `ailh-management` and `ailh-services`. Both layers mixed generic
bootstrap duties with capability-specific runtime/control setup, so host modes
could not share one inspectable bootstrap path and capability modules risked
becoming coupled to whichever layer happened to assemble the kernel.

**Decision:**

1. Introduce the `ailh-boot` ASDF system and `ailh-boot` package under
   `src/boot/` as the capability-free bootstrap host. Its direct dependencies
   are exactly `ailh-kernel`, `ailh-platform`, and `ailh-foundation`
   (`ailh-config`); it contains no agent, provider, tool, session, workflow,
   control, or CLI logic.
2. `ailh-boot` owns layered profile/composition/patch resolution and the safe
   profile reader via the shared foundation config contracts
   (`compose-bootstrap-profile`, `bootstrap-profile`), kernel/context/plugin
   catalog creation (`bootstrap-host`, `make-bootstrap-host`), idempotent
   plugin discovery/load, plugin-tree start, reverse-order shutdown
   (`bootstrap-load-plugins`, `bootstrap-start`, `bootstrap-shutdown`),
   inspectable tree/health output, and host-mode registration/launch with mode
   history and rollback on launcher failure.
3. `ailh-management` keeps its public `profile-layer`/`profile-composition`
   classes, schema domains, accessors, dump/plugin-directory APIs, and
   `invalid-management-profile` condition as compatibility wrappers that
   delegate profile composition/reading to `ailh-boot` and translate
   `invalid-bootstrap-profile` errors with layer/key/source attribution.
4. `ailh-services` headless profiles own a `bootstrap-host`.
   `application-service-bootstrap-host` and
   `application-service-launch-mode` route CLI/headless/TUI/control/socket/
   ACP/SDK mode entry points through the host without exposing `ailh-boot` to
   CLI packages. Capability modules must never depend on `ailh-boot`; the
   all-plugin boundary guard classifies it as a host/application package and
   architecture tests enforce the exact dependency set and delegation points.

**Consequences:**

- Bootstrap responsibilities move out of `services/profile` while preserving
  CLI flags, profile syntax and layering, management conditions, and all
  existing mode entry points.
- Host modes share one lifecycle/mode-launch path that later AP2 tasks can
  extend with a built-in core plugin catalog, plugin rows, and fail-fast
  diagnostics.
- The production package graph grows to 38 packages/213 edges with no cycles;
  `ailh-services` exports grow to 186 with the two new bootstrap-host service
  helpers, and `ailh-product` depends on 32 production module systems.
- `ailh-boot` remains intentionally small and capability-free; domain
  assembly stays in runtime/control/application layers until later AP tasks
  move capabilities behind plugin service contracts.

## ADR-0158: Add a built-in core plugin catalog with explicit source types

**Status:** Accepted (AP2-02)

**Context:** AP2-01 gave the bootstrap host a plugin catalog populated from
external `plugin.sexp` manifests, but built-in core plugins must be
discoverable without user plugin directories and must be distinguishable from
installed external plugins. Without a distinct source type and catalog
diagnostics, an external plugin could silently collide with a built-in plugin
id or an incompatible built-in manifest could fail only at load time.

**Decision:**

1. Add `plugin-descriptor-source-type` to `ailh-kernel` descriptors with
   `:built-in` and `:external` values. External `load-plugin-descriptor`
   manifests always produce `:external` descriptors and cannot declare a
   built-in source type; built-in catalog manifests produce `:built-in`
   descriptors. Both sources share compatibility checks and
   `plugin-bundle-report`, with built-in descriptors reporting an implicit
   manifest.
2. Add the built-in core plugin catalog under `ailh-boot`
   (`src/boot/core-catalog.lisp`): compiled-in built-in manifests/descriptors,
   core bundles (`:core-base`, `:core-context`, `:core-tools`, `:core-execution`,
   `:core-model`), duplicate validation, dependency-ordered bundle assembly, and
   structured duplicate/conflict/incompatibility diagnostics
   (`core-plugin-catalog-report`, `core-plugin-bundle-assembly`,
   `assemble-core-plugin-bundles`).
3. Seed the catalog with ten built-in core capability descriptors backed by
   transitional `ailh-runtime` capability plugin factories (`make-core-*`).
   These descriptors are discoverable and diagnostic-clean now; AP3/AP4 replace
   the runtime bridge factories with domain core plugins without changing the
   catalog composition surface.
4. `bootstrap-host` owns a built-in catalog (`bootstrap-host-core-catalog`) and
   `bootstrap-load-core-plugin-bundles` loads selected built-ins into the host
   catalog/kernel without auto-starting them. An external descriptor with the
   same id is rejected rather than silently shadowing a built-in descriptor.
5. Management `plugin-why`/`plugin-doctor` accept an optional
   `:builtin-catalog`; services `plugin list/why/doctor` and health reports
   merge the host/default catalog with the external plugin store. Outputs are
   additive (`:source-type`, `:built-in-p`, `:bundles`, `:builtin-plugin-ids`,
   conflict/compatibility issues), so existing external store commands remain
   compatible.

**Consequences:**

- Built-in plugins are discoverable from an empty user plugin directory and
  `plugin list/why/doctor` surface source type, bundle membership, duplicate
  conflicts, and incompatibility diagnostics without breaking existing fields.
- External manifests remain compatible manifest-version 1 files and cannot
  forge built-in provenance.
- The production package graph becomes 38 packages/214 edges with the
  `ailh-management -> ailh-boot` import edge; `ailh-kernel` exports grow from
  408 to 411 (source-type constants and reader) and `ailh-runtime` exports grow
  from 144 to 154 (built-in core capability plugin factories). Total exports
  are 5530 across 415 source files.


## ADR-0159: Add layered plugin rows and an effective plugin tree

**Status:** Accepted (AP2-03)

**Context:** AP2-01/AP2-02 gave the host layered profile composition and a
built-in core plugin catalog, but profiles could only select runtime bundles and
plugin directories. The M24 profile/bundle/patch model could not express which
plugins should be enabled, disabled, configured, replaced, or bound to a
service, and activation still followed legacy discovery/load order. To make
profile composition the single source of truth for the plugin tree without
breaking existing profiles, plugin selection needs additive layered keys,
traceable effective rows, fail-closed conflict diagnostics, and activation
driven by kernel dependencies/services rather than row order.

**Decision:**

1. Add additive profile keys `:plugins`, `:plugin-bundles`, and
   `:disabled-plugin-bundles`. `:plugins` is an ordered list of plugin rows
   with `:id`, `:plugin`, `:config`, `:disabled`, `:replace`, and
   `:service-binding`; `:plugin-bundles`/`:disabled-plugin-bundles` select
   built-in core bundles (default `:core-base`). Existing profiles without
   these keys keep their legacy plugin-directory behavior.
2. Compose the effective plugin tree in `ailh-boot`
   (`src/boot/plugin-tree.lisp`, `compose-bootstrap-plugin-tree`). Core bundle
   rows seed defaults; profile/extends/patch layers merge rows by row id.
   `:config` recursively merges (explicit NIL clears), boolean flags replace,
   plugin identity changes require `:replace t` (otherwise fail closed with
   layer/key/source attribution), and every row retains bundle/layer
   provenance, status, active flag, and replaced-plugin metadata. Duplicate
   active plugin ids and duplicate active service bindings fail closed;
   service bindings normalize to
   `(:service ID :contract-version VERSION :required BOOL)` with `"1.0"` and
   `T` defaults.
3. Expose the effective tree with rows, active ids, active plugin ids, service
   bindings, and issues through bootstrap/management profiles, sanitize
   effective `:plugins` to canonical row keys, and include `:plugin-tree` in
   profile/composition dumps and CLI `--dump-config`.
4. Add `bootstrap-activate-plugin-tree` to load active rows by plugin id
   (ignoring row order), discover external descriptors from configured plugin
   directories, pass row `:config` as factory initargs, exclude disabled rows,
   and delegate start ordering/waiting/degraded handling to the kernel's
   service/dependency activation. The report exposes active rows, loaded ids,
   start order, waiting/degraded plugins, and the tree; failures mark the host
   failed. When a profile explicitly configures a plugin tree, it is
   authoritative over plugin-directory auto-loading; legacy profiles keep the
   previous discovery/load path.

**Consequences:**

- Profile patches can disable, replace, configure, or rebind built-in/core
  rows without editing Lisp, and dumps remain traceable back to bundle and layer
  sources. Older profiles parse unchanged; no versioned breaking change is
  required under the AP0 compatibility matrix.
- Activation no longer depends on row ordering; kernel service/dependency
  resolution owns start order, waiting/degraded state, and rollback.
- Core built-in capability factories are zero-argument until AP3/AP4 domain
  plugins gain real config specs; supplying non-empty row `:config` for a
  factory that cannot accept initargs fails closed at activation rather than
  being silently ignored.
- The production package graph remains 38 packages/214 edges/0 cycles; total
  exports grow to 5547 (91 `ailh-boot` exports) across 416 source files and
  112400 production lines.


## ADR-0160: Route host modes through bootstrap host service resolution

**Status:** Accepted (AP2-04)

**Context:** AP2-01 introduced the capability-free bootstrap host and host mode
registry, and AP2-03 made the effective plugin tree profile-driven. However,
host modes still assembled control planes, session backends, runtimes, and
control hosts directly in service entrypoints, CLI fallback profiles bypassed
layered profile composition, host modes had no declared service requirements
or host-service resolution path, and CLI cleanup closed runtimes without
shutting down CLI-owned bootstrap hosts/plugin trees. To complete AP2 host
composition, modes need to resolve their host capabilities through a stable
service contract while entrypoints stop constructing capability components
directly.

**Decision:**

1. Add generic host service APIs to `ailh-boot`
   (`bootstrap-register-service`, `bootstrap-unregister-service`,
   `bootstrap-resolve-service`, `bootstrap-resolve-services`,
   `bootstrap-service-bound-p`, `bootstrap-host-service-ids`) that register
   services in the kernel service registry with contract-version validation,
   structured `bootstrap-service-error` diagnostics, duplicate/plugin-ownership
   rejection, and host-tracked effects. `bootstrap-shutdown` disposes host
   service effects in reverse registration order after stopping the kernel
   plugin tree.
2. Extend host mode registration/launch with service requirements
   (`bootstrap-register-mode :services`, `bootstrap-mode-required-services`,
   `bootstrap-host-mode-services`). `bootstrap-launch-mode` resolves declared
   or overridden service specifications through the host before calling the
   launcher, exposes the resolved service plist for the active launch, and
   restores previous mode/history/services on resolution or launcher failure.
   The boot layer stays capability-free and knows only service ids/contract
   versions.
3. Add `src/services/host-composition.lisp` as the single host capability
   composition module before `services/profile`: it owns control-plane,
   session-backend, runtime, control-host construction, and idempotent
   registration of the standard services (`:host/control-plane`,
   `:host/session-backend`, `:host/runtime`, `:host/control-host-factory`).
   `make-headless-profile`/`load-headless-profile` compose through these
   helpers and register host services before plugin-tree activation;
   `services/application` resolves the control-host factory service instead of
   calling `make-control-host`, and `application-service-launch-mode` resolves
   mode requirements through `application-mode-required-services`.
   `application-service-mode-services`/`application-service-resolve-host-service`
   expose the resolved services; `close-service-hosts` performs host cleanup.
4. Route the CLI no-profile fallback through
   `load-headless-profile nil :composition :headless`, track CLI-owned
   bootstrap hosts separately from caller-supplied profiles, and shut down
   owned hosts (reverse-order plugin-tree stop plus host service disposal)
   before closing owned runtimes. CLI flags, mode names, and exit codes remain
   unchanged; supplied profile ownership/reuse remains unchanged.

**Consequences:**

- All shipped host modes (headless, TUI, serve, control, socket, ACP, SDK, and
  Emacs/control clients connected to those control transports) launch through
  bootstrap host composition and resolved host services.
- Capability assembly is centralized in `services/host-composition`; CLI and
  service entrypoints no longer directly construct control hosts, control
  planes, runtimes, or session backends. `ailh-boot` remains capability-free
  and depends only on kernel/platform/foundation contracts.
- Host service effects and the plugin tree are disposed deterministically on
  shutdown; duplicate service registration or replacing plugin-owned services
  fails closed.
- Production package graph remains 38 packages/214 edges/0 cycles;
  `ailh-boot` exports grow from 91 to 104, `ailh-services` exports grow from
  186 to 190 (budget updated), total exports are 5564 across 417 source files
  and 112865 production lines.

## ADR-0161: Protect security, execution, approval, policy, and session-persistence service contracts

**Status:** Accepted (AP2-05)

**Context:** AP2-01 through AP2-04 moved host assembly and plugin activation
onto the bootstrap host, built-in catalog, effective plugin tree, and host
service resolution. However, an external plugin could still declare and
provide core security, execution, approval, policy, or session-persistence
services without an explicit trust boundary. Profiles also had no way to
express that an external implementation is intentionally trusted to replace a
protected capability, and kernel provisioning only checked duplicate services,
not trust, permission, or protected contract compatibility.

**Decision:**

1. Add additive plugin permissions and trust metadata to the kernel. Plugin
   manifests/descriptors accept `:permissions` (normalized keyword list with
   duplicate/invalid entry rejection); plugin instances carry permission,
   source-type, and trusted metadata populated by `catalog-load-plugin`.
   External plugins are never trusted implicitly; `:built-in` source plugins
   are trusted by construction, and callers may pass `:trusted-p` only after
   profile authorization.
2. Define protected service contracts in `src/boot/service-protection.lisp` for
   security, execution, approval, policy, and session persistence, including
   service IDs, contract versions, categories, and required permissions. The
   bootstrap host registers these contracts on the host kernel through
   `kernel-register-protected-service`.
3. Enforce protection fail-closed in the kernel at both
   `plugin-provide-service` and scoped `scope-provide-service`: a protected
   service requires a trusted provider plugin, a declared compatible
   permission, and a compatible contract version, otherwise
   `protected-service-violation` is signaled with stable diagnostics.
   Registration/runtime provision cannot bypass the check.
4. Add additive profile `:trusted-plugins` authorization. Layered composition,
   activation, and legacy loading validate protected services declared by
   descriptors or bound by active rows: built-in descriptors must declare the
   required permission; external providers must be listed in `:trusted-plugins`
   and declare the permission. Violations signal
   `bootstrap-protected-service-error` (with row/plugin/service/category/
   required-permission/trusted context). Effective plugin trees and profiles
   expose `:trusted-plugins`, and service bindings report `:protected-p` and
   `:required-permission`.
5. Built-in core catalog manifests declare their service contracts and
   protected permissions. Management profile schema and plugin diagnostics
   expose `:trusted-plugins`, `:permissions`, and `:protected-services`, with
   actionable `:missing-protected-service-permission` and
   `:protected-service-authorization-required` issues.

**Consequences:**

- An untrusted external plugin cannot silently provide or replace a protected
  service; profile composition, activation, legacy loading, and kernel
  provisioning all fail closed with structured diagnostics. Explicit
  `:trusted-plugins` authorization plus a declared permission is required.
- Built-in core plugins remain trusted and keep working without profile
  changes. Existing external plugins that do not touch protected contracts are
  unaffected; legacy profiles and manifests without `:permissions` or
  `:trusted-plugins` remain accepted.
- Protection applies to registered protected service IDs at kernel
  provision/scope provision boundaries. In-process Lisp plugin code and local
  manifests remain trusted code once loaded/authorized; this is not an OS
  sandbox or a marketplace signature scheme.
- Production package graph remains 38 packages/214 edges/0 cycles. `ailh-boot`
  exports grow from 104 to 121, `ailh-kernel` grows from 411 to 420 (reviewed
  budget updated to 420), `ailh-services` remains 190, total exports are 5590
  across 419 source files and 113445 production lines.

## ADR-0162: Fail fast with deterministic bootstrap diagnostics

**Status:** Accepted (AP2-06)

**Context:** AP2-01 through AP2-05 made bootstrap composition, plugin trees,
host services, and protected contracts explicit, but boot failures could still
surface as heterogeneous loader/kernel errors or leave a host running in a
partial or waiting state. Profile bundle errors, disabled required plugins,
missing or incompatible service providers, runtime waiting states, and partial
kernel startup needed one deterministic diagnostic model that health, doctor,
and config dumps could report with stable codes and that cleans up resources on
failure.

**Decision:**

1. Extract the `bootstrap-host` class into `src/boot/host.lisp` and add
   `src/boot/diagnostics.lisp` with `bootstrap-host-diagnostics`,
   `bootstrap-diagnostic-code-p`, and
   `+bootstrap-diagnostic-codes+`. Stable codes are
   `:bootstrap/missing-service`, `:bootstrap/disabled-required-plugin`,
   `:bootstrap/provider-incompatible`, `:bootstrap/bundle-error`,
   `:bootstrap/partial-startup`, and `:bootstrap/missing-required-plugin`.
   Reports contain `:ok`, `:stage`, `:state`, `:code`, normalized `:issues`, and
   `:summary` counts; issues carry structured plugin, service, bundle, row,
   dependency, provider, contract-version, reason, and stage context.
2. Add fail-fast checks to `bootstrap-activate-plugin-tree` and
   `bootstrap-start` (preflight and post-start runtime checks), and make
   `bootstrap-load-core-plugin-bundles` classify bundle assembly failures.
   Static checks inspect active/disabled plugin rows, descriptor/runtime and
   dependency-version compatibility, required service providers declared by
   active or disabled descriptors, bound kernel services, and core bundle
   assembly; runtime checks integrate kernel waiting reasons and partial
   startup. `bootstrap-fail-fast-error` reports code, stage, issues, and stable
   context readers; `bootstrap-error` carries `:code`/`:issues` for related
   conditions, including `bootstrap-service-error` resolution failures and
   `core-plugin-bundle-error`.
3. On failure, stop a running kernel in reverse dependency order (disposing
   plugin scopes), dispose host service effects, mark the host failed, and
   retain failure diagnostics so no processes, threads, or scopes leak and
   health/doctor/config dumps still explain the failure.
4. Surface diagnostics through `bootstrap-plugin-tree` and
   `bootstrap-host-health` (`:diagnostics`/`:issues`), management health
   reports (`:bootstrap` and top-level `:kind :bootstrap` issues),
   service `plugin doctor` (`:bootstrap-diagnostics` and merged issues), and
   CLI `--dump-config` (`:diagnostics`). Text formatters print stable lowercase
   diagnostic codes; condition reports include codes and issues.

**Consequences:**

- Missing services, disabled required plugins/providers, provider and runtime
  incompatibility, bundle errors, and partial startup fail fast with
  deterministic codes/messages and rollback cleanup instead of ambiguous
  loader/kernel errors or partially started hosts.
- Existing successful boot flows, deferred waiting/degraded kernel states
  outside bootstrap, CLI outputs, and command exit codes remain compatible;
  health/doctor/config dump fields are additive.
- Diagnostics cover process/service/scope cleanup and structured failure
  reporting; they do not replace kernel activation reconciliation or plugin
  manifest compatibility validation.
- Production package graph remains 38 packages/214 edges/0 cycles;
  `ailh-boot` exports grow from 121 to 137, `ailh-kernel` remains 420,
  `ailh-services` remains 190; total exports are 5606 across 421 source files
  and 114338 production lines.

## ADR-0163: Finalize canonical service contracts and implementation boundaries

**Status:** Accepted (AP3-01)

**Context:** AP0-02 inventoried runtime capabilities and provisional
service/context contracts, while AP1 and AP2 added service-driven plugin
activation, scoped contributions, host services, protected contracts, and
fail-fast bootstrap diagnostics. Service IDs, contract versions, event names,
provider/implementation systems, and consumer dependencies were spread across
runtime capabilities, core descriptors, host composition, protected contracts,
and reference plugins, with no single canonical inventory or guard preventing
capability consumers from depending on concrete provider packages.

**Decision:**

1. Publish `docs/service-contracts.sexp` as the machine-readable canonical
   service contract inventory and `docs/service-contract-inventory.md` as its
   audited human-readable contract. The initial inventory covers 28 contracts:
   10 runtime capabilities, 8 reserved protected-only contracts, 4 host
   services, 5 planned pilot/domain contracts, and the `:hello/greeting`
   reference service. Every entry records ID, contract version, status, kind,
   category/protection/permissions, owner/interface systems, provider plugin,
   implementation systems, context key, required/optional service
   dependencies, consumer/composition systems, and event names.
2. Define interface ownership rules: each contract has one owner and one
   interface system; declared consumers must directly depend on the interface
   and must not depend on concrete implementation systems. Protocol-role and
   core-role packages must not import implementation systems. Transitional
   host composition packages (`ailh-runtime`, `ailh-services`) are recorded
   explicitly as composition systems and must be host-role systems; they are
   removed with the AP5 runtime/services split.
3. Extend `scripts/all-plugin-boundary-check.lisp` to validate the inventory
   against the production package graph. It fails closed on invalid, duplicate,
   missing, or unknown fields; unknown systems or dependencies; self/duplicate/
   required-optional conflicting dependencies; service dependency cycles;
   protected metadata mismatches; missing consumer-interface edges; consumer or
   protocol/core edges to implementation systems; and non-host composition
   systems. Existing package, plugin-manifest, and cycle checks remain.
4. Add `t/architecture/service-contract-tests.lisp` to cross-check the
   inventory against default runtime capabilities, built-in core descriptors,
   protected service contracts, host mode service resolution, and the
   reference hello plugin, plus seeded boundary-guard fixtures.

**Consequences:**

- Service IDs, contract versions, events, required/optional dependencies, and
  interface ownership have one canonical source validated by the architecture
  guard and quality gate. `ailh-execution-adapters`, `ailh-llm-providers`, and
  `ailh-context-bridge` are declared implementation systems whose imports are
  forbidden for capability consumers and protocol/core packages.
- Existing service IDs, contract versions, context keys, runtime/host behavior,
  and protected-service trust semantics are preserved; the inventory and guard
  are additive. Planned/reserved contracts document target ownership without
  pretending the provider cutover is complete.
- Inventory maintenance becomes part of AP3/AP4/AP5 changes: adding or
  changing a service contract, provider plugin, implementation system, or
  consumer edge requires updating both docs/sexp and guard fixtures.
- No production source, packages, exports, or package edges change:
  production metrics remain 38 packages, 214 edges, 0 cycles, 5606 exports,
  421 source files, 114338 lines; service contract and boundary violations
  remain 0.

## ADR-0164: Pilot core plugins and reusable core plugin template

**Status:** Accepted (AP3-02)

**Context:** AP3-01 finalized the canonical service contract inventory, but the
`:observability-hooks`, `:skill-registry`, and `:provider-registry` contracts
still had no built-in core plugin providers. The default `:core-base` bundle
used transitional `ailh-runtime` capability factories for all core rows, so
there was no reusable example of a domain-owned core plugin with shared config
specs, scope effects, health, diagnostics, or profile disable/replace semantics.

**Decision:**

1. Implement pilot built-in core plugins in their domain systems:
   `:core/observability` (`ailh-observability`), `:core/skills`
   (`ailh-skills`), `:core/model-gateway` (`ailh-llm`, providing both
   `:model-gateway` and `:provider-registry`), and provider plugins
   `:provider/deepseek` and `:provider/openai-compatible`
   (`ailh-llm-providers`) with required `:provider-registry` service injection.
   The skills factory/class remain internal symbols to preserve the module's
   existing strict export budget.
2. Standardize the core plugin template: kernel lifecycle generic imports in
   the domain package, declarative `make-config-spec` validation, a built-in
   catalog descriptor/service contract, `plugin-provide-service` publication,
   `plugin-register-effect` cleanup/restoration for context bindings and
   provider registrations, `plugin-health`, and structured start/stop
   diagnostics with service or provider identity. Document it in
   [Core Plugin Template](core-plugin-template.md).
3. Keep `:core-base` unchanged at its original ten rows and add opt-in bundles
   `:core-observability`, `:core-skills`, and `:core-providers` (which includes
   the model gateway plus both provider plugins). Profiles can select these
   bundles, disable rows, or replace rows with `:replace t`; replacement of a
   row does not require consumer changes.
4. Preserve legacy behavior through explicit compatibility seams:
   `:core/model-gateway` installs/restores context bindings and bridges the
   legacy runtime `:model-gateway` capability through an optional
   `:ailh-plugin/capability-bridge` context hook installed by
   `install-runtime-capability-registry`, avoiding a reverse dependency from
   `ailh-llm` to `ailh-runtime`. Provider plugins construct providers from
   shared config specs and credential environment references only (never raw
   secrets), register into the resolved `:provider-registry` service, and
   remove or restore previous providers on stop/rollback.
5. Add `t/plugins/pilot-core-plugin-tests.lisp` covering catalog/config
   validation, service/context/health/diagnostics publication, shutdown cleanup,
   profile disabled rows, and external row replacement, and update service
   contract statuses/docs, bootstrap/M24 expectations, architecture guides, and
   baseline metrics.

**Consequences:**

- Three pilot capabilities are now provided by built-in core plugins and can be
  selected, disabled, or replaced through the normal profile plugin tree while
  existing profiles that use `:core-base` keep their original ten rows and
  behavior.
- Domain packages gain small, explicit plugin classes/factories and shared
  config specs; consumers continue to resolve services without importing
  concrete provider systems. New core plugins should follow
  [Core Plugin Template](core-plugin-template.md).
- The model gateway service is published through both the kernel service
  registry and the legacy context/runtime capability compatibility bridge until
  the AP4/AP5 cutover removes transitional runtime composition. Provider
  plugins are discoverable in built-in diagnostics and expose only
  credential-reference configuration.
- Documentation and compatibility surfaces are updated additively: existing
  service IDs, contract versions, context keys, CLI/profile behavior, and
  plugin manifest schema remain valid; the new bundles, descriptors, and config
  keys are additive.
- Production metrics become 38 packages, 214 edges, 0 cycles, 5636 exports,
  425 production source files, and 115417 production lines; service contracts
  remain 28 with 18 active, 8 reserved, and 2 planned; boundary and service
  contract violations remain 0.

## ADR-0165: Resolve scoped plugin contributions through runtime agent scopes

**Status:** Accepted (AP3-03)

**Context:** AP1-05 wired `plugin-contribute` namespaces into scoped
`:tool`, `:prompt`, `:provider`, and `:skill` registries, but runtime agents
only consumed a shared unscoped tool registry and shared prompt/skill/provider
registries. Plugins contributing to a scope therefore required callers to
manually install or mirror registries into context, and agents could not
dynamically observe contributions appearing/disappearing across plugin
start/stop. AP4-07 (ADR-0172) later extended this seam with full per-agent
scope/context ownership, preset overrides, and cleanup.

**Decision:**

1. Add optional `:scope` support to `make-runtime` (stored as the runtime's
   default agent scope) and to `runtime-create-agent` (per-agent override).
   Host profile composition supplies the kernel root scope to the runtime, so
   agents resolve root-scoped plugin contributions without additional caller
   wiring. Existing unscoped runtime/agent callers keep their current behavior.
2. When a scope is effective, `runtime-create-agent` creates an agent-local
   child context inheriting the runtime context and installs scoped overlays
   for tools, prompt sections, skills, providers, and a cloned model gateway
   whose provider registry is scope-aware. This isolates sibling agent scopes
   while preserving base runtime registries as fallback.
3. Add a runtime prepare-request hook that refreshes scoped prompt sections and
   skill catalog instructions when plugin lifecycle changes occur; keep tool
   schemas and provider lookups live through the scoped registries. The lazy
   `:skill` tool handler resolves the execution context's scoped skill registry
   before falling back to the runtime catalog.
4. Verify end to end with `t/plugins/contribution-e2e-tests.lisp`: plugin
   start/stop/restart updates all four contribution namespaces for an existing
   agent, direct skill loading succeeds, provider calls use contributed
   providers, and sibling agent scopes receive only their local contributions
   plus inherited root contributions.

**Consequences:**

- Runtime agents automatically consume scoped plugin contributions across
  tools, prompts, skills, and providers; callers no longer inject duplicate
  registries into context. Host profile runtimes inherit the kernel root scope,
  while explicit agent scopes remain isolated.
- Plugin start/stop disposal remains governed by plugin-scope effects; the
  runtime overlays read live scope state and refresh model-visible prompt/skill
  state before requests.
- This ADR introduced the runtime-level resolution seam; AP4-07 (ADR-0172)
  subsequently made every runtime agent own child scopes/contexts, added preset
  overrides, agent/lifecycle disposal, runtime-close/control cleanup, and
  concurrent-agent lifecycle tests.
- No production packages, package edges, or exports change: the production
  graph remains 38 packages, 214 edges, 0 cycles, 5636 exports, 426 source
  files, and 115679 lines; service-contract and boundary violations remain 0.

## ADR-0166: Wrap storage capabilities as core plugins with replaceable backend providers

**Status:** Accepted (AP4-01)

**Context:** Session, persistence, projection, replay, export, and
content/attachment stores were implemented in domain packages but not yet
provided as core plugin services. Host and runtime code still constructed
memory/file session backends, persistence services, and content/attachment
stores directly, so storage backends could not be selected, disabled, replaced,
or rolled back through the profile plugin tree, and consumers had no protected
storage service contracts to resolve. AP4-01 must preserve session formats,
replay/fork/export behavior, persistence record formats, existing memory
defaults, and current profile compatibility while making backends replaceable
provider plugins.

**Decision:**

1. Add domain core plugins in `ailh-content`, `ailh-session`, and
   `ailh-persistence` that publish the existing public service IDs and
   compatibility context keys: `:core/content-store` (`:content-store`,
   `:ailh-content/content-store`), `:core/attachment-store`
   (`:attachment-store`, `:ailh-content/attachment-store`), `:core/session`
   (`:session-persistence`, `:session-backend`, `:ailh-session/service`,
   `:ailh-session/backend`), and `:core/persistence` (`:persistence-service`,
   `:ailh-persistence/service`). Core plugins install/restore context keys and
   runtime capability bridges through scope effects, report health, and emit
   structured diagnostics with service identity.
2. Separate public storage services from backend providers through shared
   backend service contracts: `:content-store-backend`,
   `:attachment-store-backend`, `:session-backend-provider`, and
   `:persistence-backend-provider`. Each core plugin declares a required service
   injection for its backend contract and publishes the resolved backend
   object/value directly; exactly one active provider plugin per backend
   contract is selected by the plugin tree, and missing/disabled providers fail
   fast during bootstrap activation and roll back cleanly.
3. Register built-in memory and file provider plugins for every backend
   contract. File providers validate config specs requiring an absolute
   `:directory` (session file provider also accepts `:checksum-p`), create
   required directories on start, and expose persistence across restarts.
   Profiles swap providers through normal rows with `:replace t`; dynamic
   replacement stops consumers, swaps providers, and restarts/rebinds them.
4. Protect `:session-backend-provider` and `:persistence-backend-provider`
   under the `:session-persistence` category/permission (protected contracts
   11 -> 13). Core and provider descriptors declare the required permission and
   built-in factories are trusted; external implementations require explicit
   profile `:trusted-plugins` authorization.
5. Preserve session and persistence compatibility by wrapping existing APIs and
   formats rather than changing them: `session-service` exposes import, query,
   projection, replay, fork, and export operations over existing session
   handles/backends, keyed by `:ailh-session/backend`; `:session-persistence`
   publishes the session service. The persistence file provider composes the
   existing file implementation for state repository, checkpoint, definition,
   outbox, inbox, idempotency, and reconciliation stores; the event store
   remains memory-backed until a file event store is introduced (documented
   limitation).
6. Expand `:core-base` from ten to sixteen rows by replacing the transitional
   content/attachment descriptors with domain plugins and adding session/
   persistence core plugins plus memory provider plugins; add the opt-in
   `:core-storage` bundle. Runtime/host direct storage composition remains as a
   compatibility fallback until AP5-01; existing runtime `:content-store` and
   `:attachment-store` capability resolution continues through the runtime
   bridge.
7. Extend the service-contract inventory and boundary guard with an additive
   `:provider-plugins` list for replaceable-provider contracts (32 contracts:
   25 active, 5 reserved, 2 planned). Update bootstrap, pilot, manager, and
   architecture fixtures, and add `t/plugins/storage-core-plugin-tests.lisp`
   (suite `:ailh-storage-plugins`) covering catalog/config validation, memory
   services and session format/projection/replay/fork/export operations, file
   provider swaps with persistence across host restarts, clean shutdown
   disposal, and disabled-provider fail-fast cleanup.

**Consequences:**

- Storage capabilities are now selected, disabled, replaced, and rolled back
  through the same built-in core plugin tree and protected-service rules as the
  AP3 pilot plugins, while existing profile keys, session files, replay/fork/
  export, persistence formats, context keys, and memory defaults remain
  compatible.
- Profiles that previously relied on implicit defaults now receive the expanded
  `:core-base` storage rows; disabling or replacing provider rows produces
  actionable bootstrap diagnostics (`:bootstrap/disabled-required-plugin` or
  `:bootstrap/missing-service`) and cleans up already-started services.
- Session and persistence backend providers cannot be replaced by untrusted
  external plugins without explicit `:trusted-plugins` authorization and the
  `:session-persistence` permission.
- Known limitations: the file persistence provider's event store remains
  memory-backed; runtime/host direct storage construction and legacy capability
  factories remain transitional until AP5-01; content/attachment provider
  contracts are replaceable but not protected because content stores are not
  part of the protected persistence contract category.
- Production metrics become 38 packages, 214 edges, 0 cycles, 5683 exports, 429
  production source files, and 117083 production lines (matching
  `ailh-content` 130, `ailh-session` 167, `ailh-persistence` 390 exports);
  service contracts become 32 (25 active, 5 reserved, 2 planned) with 13
  protected contracts and 0 boundary/service-contract violations.

## ADR-0167: Wrap security and execution as protected core plugins with backend providers

**Status:** Accepted (AP4-02)

**Context:** AP2-05 established protected service contracts for security,
execution, approval, and policy, and AP3-01 finalized their inventory entries
(including reserved policy/approval contracts). However the built-in core
catalog still used transitional `ailh-runtime` capability wrapper factories for
`:core/security-manager`, `:core/execution-service`, and `:core/execution`.
Policy, approval, capability-token, and audit operations were not published as
core services; the execution usage ledger was constructed implicitly inside
`execution-service`; and terminal/browser/computer/worktree/local-process
backends were auto-registered by `make-advanced-execution`, so disabling a
backend could not fail closed. AP4-02 must preserve existing security,
approval, capability, audit, execution, ledger, and sandbox behavior while
making these components protected core plugins with replaceable backend
providers.

**Decision:**

1. Move the security capability to the protected `:core/security-manager`
   domain plugin in `ailh-security`. It creates or reuses a
   `SECURITY-MANAGER`, builds a bounded in-memory `SECURITY-AUDIT-SERVICE`,
   creates a `SECURITY-DECISION-PIPELINE` with configured approval policy/
   timeout, context approval/governance hooks, and the audit service sink,
   installs the manager in `:ailh-security/manager`, bridges the legacy runtime
   `:security-manager` capability, and publishes all protected security
   contracts: `:security-manager`, `:security-policy`, `:policy-service`,
   `:policy`, `:capability-service`, `:capability-token`, `:approval-service`,
   `:approval`, `:audit-service`, and `:security-audit`. Policy evaluation,
   capability lifecycle, approval pipeline, and audit record behavior remain
   the existing fail-closed implementations.
2. Add protected execution core plugins in `ailh-execution-core`:
   `:core/execution-usage-ledger` publishes `:execution-usage-ledger` with
   `:ailh-execution-core/usage-ledger`; `:core/execution-service` requires the
   protected `:security-manager` and `:execution-usage-ledger`, wires the
   optional `:security-audit` sink and approval settings, publishes
   `:execution-service` under the existing context key, and bridges the legacy
   runtime `:execution-service` capability. `:core/execution`
   (`ailh-execution-adapters`) resolves `:execution-service` and
   `:security-manager`, constructs the advanced execution facade with backend
   auto-registration disabled and shared-service closure disabled, bridges
   `:execution`, and owns facade cleanup.
3. Add five protected execution backend provider plugins in
   `ailh-execution-adapters`: local-process, terminal, browser, computer-use,
   and worktree. Each declares its own protected `:execution-backend-*`
   service contract (because multiple backends are active simultaneously),
   requires `:execution-service`, validates and registers/replaces its backend
   in the service, publishes its backend service, and restores the previous
   backend or unregisters its own backend on stop/rollback. `make-advanced-
   execution` gains `:register-backends` and `:close-execution-service-p`
   controls so direct runtime callers preserve legacy auto-registration while
   core-plugin composition relies solely on providers.
4. Extend the protected contract catalog by ten entries to 23: capability/
   audit services under `:security` permission, execution usage ledger and
   five execution backend providers under `:execution` permission. Built-in
   protected descriptors declare the required permissions; external providers
   must declare matching permissions and explicit profile `:trusted-plugins`
   authorization. The service-contract inventory grows to 42 contracts (40
   active, 0 reserved, 2 planned) with the five previously reserved security
   policy/approval contracts now active.
5. Expand the built-in core catalog to 30 descriptors and `:core-base` to 22
   rows; `:core-tools` and `:core-execution` include the ledger, execution
   service, backend providers, and execution facade so those bundles start
   without missing required services. Disabling a backend provider removes its
   backend and yields `execution-backend-unavailable` fail-closed behavior
   rather than falling back. Runtime capability bridges preserve legacy
   resolution until AP5-01 removes direct host/runtime composition.
6. Add `t/plugins/security-execution-plugin-tests.lisp` (suite
   `:ailh-security-execution-plugins`) covering catalog/config/protection
   validation, untrusted external backend rejection, audit/policy/approval/
   capability fail-closed enforcement, execution service + usage ledger +
   runtime capability integration, provider stop/restart restoration,
   disabled-provider fail-closed behavior, and clean shutdown. Update bootstrap,
   pilot, storage, M24, and architecture service-contract expectations.

**Consequences:**

- Security and execution capabilities now resolve through protected core
  plugin services with explicit service contracts, permissions, health,
  diagnostics, scope-owned cleanup, and rollback semantics. Multiple execution
  backend providers coexist through distinct protected backend contracts and
  can be disabled or replaced without consumer changes.
- Policy denials, missing approval hooks, invalid/revoked capability tokens,
  missing execution services/backends, and untrusted protected provider
  replacements all fail closed. The execution service uses the plugin-provided
  security manager and audit sink and records usage in the protected ledger.
- Existing context keys, runtime capability IDs, security/execution APIs,
  decision-pipeline semantics, execution profiles, sandbox enforcement, and
  session/persistence behavior remain compatible. Runtime/host direct
  construction and legacy capability factories remain transitional until
  AP5-01.
- Known limitations: `:core/execution` bridges a plugin-owned advanced facade
  that runtime `runtime-close` still closes (shared execution service is kept
  alive); AP5-01 owns full runtime ownership and removal of direct fallback
  construction.
- Production metrics become 38 packages, 215 edges, 0 cycles, 5725 exports,
  432 production source files, and 118533 production lines; service contracts
  become 42 (40 active, 0 reserved, 2 planned) with 23 protected contracts and
  0 boundary/service-contract violations.

## ADR-0168: Wrap context and system-prompt assembly as core plugins

**Status:** Accepted (AP4-03)

**Context:** AP3-01 finalized `:prompt-registry` and reserved
`:context-controller`, and AP3-03 wired scoped `:prompt` contributions into
prompt assembly. However the prompt registry descriptor still used the
transitional `ailh-runtime` capability wrapper, workspace instructions, token
budgets, compaction/spill policies, and artifact bridging were constructed
directly by `make-runtime`/`runtime-create-agent`, and the context governor was
not published as a service. AP4-03 must keep prompt assembly, workspace
instruction sync, token metering, compaction, artifact events, effective prompt
diagnostics, and agent-scoped prompt contribution apply/unwind behavior
compatible while moving these capabilities behind core plugin services.

**Decision:**

1. Move `:core/prompt-registry` to the `ailh-context` domain plugin
   (`src/agent/context/plugin.lisp`). The plugin reuses or creates a
   `prompt-section-registry`, attaches the kernel root scope when available so
   root-scoped `:prompt` contributions resolve dynamically, installs/restores the
   `:prompt-registry` context binding with a plugin scope effect, publishes
   `:prompt-registry`, and bridges the runtime `:prompt-registry` capability.
   `prompt-registry-sections` gains an additive `:include-scoped-p` option;
   runtime agent-scoped registries copy only local sections so root and agent
   scoped contributions apply and unwind instead of being snapshotted into
   local sections.
2. Add context core plugins in `ailh-context`: `:core/workspace-instructions`
   (`:workspace-instructions` loader with root/directory/filenames/byte
   bounds/role config), `:core/context-budgets` (`:context-budgets` registry
   with window/reserve/threshold config), `:core/context-compaction`
   (`:context-compaction` and `:context-spill` policies with compaction/summary
   and spill config), and `:core/context-artifacts` (`:context-artifacts`
   service wrapping required `:content-store` and `:context-spill` services with
   `context-artifact-service` spill-content/tool-output and artifact-event
   operations). Each plugin publishes context bindings, health, diagnostics, and
   scope-owned cleanup.
3. Activate `:context-controller` through the `:core/context` plugin in
   `ailh-context-bridge` (`src/agent/context-bridge/plugin.lisp`). It requires
   `:context-budgets`, `:context-compaction`, `:context-spill`, and
   `:content-store`, composes a `context-governor` with a token meter for the
   configured `:model`, publishes the controller service, installs the
   `:ailh-context/context-controller` binding, and reports health/diagnostics.
   `ailh-context-bridge.asd` and its package add an explicit `ailh-kernel`
   dependency for plugin lifecycle APIs.
4. Update runtime composition to prefer matching context plugin services:
   prompt registry via the runtime bridge value, workspace loader when its
   configuration matches runtime config, the budget registry when its default
   budget matches, and compaction/spill policies when matching. If plugin
   configuration differs from explicit runtime configuration, runtime retains
   direct construction fallback so existing profile/runtime precedence and
   diagnostics remain compatible. Runtime `runtime-create-agent` keeps building
   per-model governors from the resolved policies/content store and existing
   prompt reports/diagnostics fields remain unchanged.
5. Expand the built-in catalog to 35 descriptors, `:core-base` to 27 rows, and
   `:core-context` to 10 rows. Add five active service contracts
   (`:workspace-instructions`, `:context-budgets`, `:context-compaction`,
   `:context-spill`, `:context-artifacts`) and activate `:context-controller`,
   bringing the inventory to 47 contracts (46 active, 0 reserved, 1 planned)
   with 23 protected contracts unchanged. Add
   `t/plugins/context-core-plugin-tests.lisp` (suite
   `:ailh-context-plugins`) covering catalog/config validation,
   service/context/runtime publication, workspace sync, artifact spill/event
   conversion, root and agent prompt contribution isolation/unwind, runtime
   diagnostics and service preference, plugin stop/restart, disabled-plugin
   runtime fallback, and clean shutdown. Update bootstrap, pilot, storage,
   security/execution, M24, and architecture count/contract expectations.

**Consequences:**

- Context and system-prompt assembly now resolve through built-in core plugin
  services with explicit contracts, config specs, context bindings, health,
  structured diagnostics, stop/restart restoration, and scope-owned cleanup.
  Context services are replaceable core services rather than protected
  services.
- Prompt registries remain scope-aware: root-scoped and per-agent `:prompt`
  contributions apply dynamically, sibling agent scopes remain isolated, and
  stopping a contributor unwinds prompt sections. Existing prompt snapshot
  digests, notices, effective config/diagnostics fields, workspace instruction
  chains, token budgets, compaction/spill behavior, and artifact-event
  semantics remain compatible.
- Runtime still owns per-model token meters and agent governors and retains
  direct workspace/budget/policy construction as a compatibility fallback when
  plugin services are absent or differ from explicit runtime configuration;
  AP5-01 owns final runtime composition cutover. Because runtime reuses the
  plugin prompt registry, runtime-local `time-context`/MCP sections are still
  installed into that shared registry until runtime ownership is removed;
  existing single-runtime composition paths remain compatible.
- Production metrics become 38 packages, 216 edges, 0 cycles, 5758 exports, 434
  production source files, and 119768 production lines (`ailh-context` 125 to
  155 exports, `ailh-context-bridge` 6 to 9); service contracts become 47 (46
  active, 0 reserved, 1 planned) with 23 protected contracts and 0
  boundary/service-contract violations.

## ADR-0169: Wrap tools, guarded executor, built-ins, and MCP/LSP as core/integration plugins

**Status:** Accepted (AP4-04)

**Context:** AP3-01 inventoried `:tool-registry` and `:tool-executor` with the
transitional runtime capability wrapper descriptors, while built-in tool
registration, MCP/LSP manager construction, and reload remained hardwired in
`make-runtime`/`runtime-report`. AP4-04 must move tools, the guarded execution
pipeline, built-in tools, and MCP/LSP integration behind core/integration
plugin services while preserving bundle gating (`:builtin-tools`, `:mcp`,
`:lsp`), permissions/approval/sandbox behavior, scoped `:TOOL` contributions
and cleanup, per-server failure isolation, and existing CLI/profile/runtime
diagnostics.

**Decision:**

1. Add tool core plugins in `ailh-tools` (`src/tools/plugin.lisp`):
   `:core/tool-registry` reuses or creates a `tool-registry`, attaches the
   kernel root scope so `:TOOL` contributions apply/unwind, installs and
   restores the compatibility context key (`:ailh-runtime/tool-registry`),
   publishes `:tool-registry`, and bridges the runtime capability.
   `:core/tool-executor` requires `:tool-registry`, `:security-manager`, and
   `:execution-service`, validates `:approval-policy`, `:sandbox-mode`,
   `:workspace-root`, `:additional-roots`, `:allow-network-p`, `:timeout`, and
   `:max-attempts` with shared config specs, reuses a host-installed executor
   or constructs the guarded pipeline, installs `:ailh-runtime/tool-executor`,
   publishes `:tool-executor`, and bridges the runtime capability.
   `tool-registry-definitions` gains additive `:include-scoped-p`; agent-scoped
   runtime tool registries copy only local definitions so root and agent
   `:TOOL` contributions remain dynamic.
2. Add `:core/builtin-tools` in `ailh-builtins` (`src/builtins/plugin.lisp`,
   service `:builtin-tools`, context key `:ailh-builtins/builtin-tools`). The
   plugin requires `:tool-registry`/`:tool-executor`, configures workspace,
   additional roots, shell executable, and auto-registration, contributes
   missing built-in definitions as root-scoped `:TOOL` entries, registers
   handlers and permissions through the guarded executor, preserves existing
   runtime registrations to make profile/runtime boot order idempotent, and
   records only owned registrations for cleanup. Runtime skips direct built-in
   registration when all built-in tools already exist and still honors the
   `:builtin-tools` runtime bundle gate.
3. Add integration plugins in `ailh-integrations` (`src/integrations/plugin.lisp`):
   `:core/mcp` publishes `:mcp-manager` (context key
   `:ailh-integrations/mcp-manager`) and `:core/lsp` publishes `:lsp-manager`
   (context key `:ailh-integrations/lsp-manager`). Both require tool
   registry/executor services, accept `:servers`/`:start-p` config, start
   configured servers with root-scoped tool contributions (and MCP prompt
   instructions for MCP), install health/diagnostics, and close managers on
   stop/rollback. MCP/LSP manager close now removes installed tools, handlers,
   permissions, and prompt instruction sections; MCP startup continues to
   isolate per-server failures in diagnostics.
4. Update runtime composition: root capability bridges supply plugin tool
   services; matching plugin MCP/LSP managers are reused when the runtime
   `:mcp`/`:lsp` bundles are enabled and configured servers match, while direct
   manager construction/reload remains a compatibility fallback. Runtime
   installs manager context keys for plugin reuse; bundle-disabled managers
   stay absent. `install-runtime-capability-registry`/runtime bridges remain
   compatible for existing profiles until AP5-01.
5. Expand the built-in catalog to 38 descriptors: keep `:core-base` at 27 rows,
   add `:core/builtin-tools` to `:core-tools` (11 rows), and add the opt-in
   `:core-integrations` bundle (`:core/mcp`, `:core/lsp`, 2 rows). Add active
   service contracts `:builtin-tools`, `:mcp-manager`, and `:lsp-manager`,
   growing the inventory to 50 contracts (49 active, 0 reserved, 1 planned)
   with 23 protected contracts unchanged. Add
   `t/plugins/tools-integration-plugin-tests.lisp` (suite
   `:ailh-tools-integration-plugins`) covering catalog/config validation,
   service/context/runtime bridge publication, scoped tool contribution
   execution and unwind, built-in plugin stop/restart/disable and runtime
   bundle gating, MCP filters/instructions/execution and failed-server
   isolation, LSP tools/guards/execution, runtime manager reuse, and clean
   shutdown. Update bootstrap, pilot, storage, security/execution, M24,
   context, and architecture expectations.

**Consequences:**

- Tool registry/executor, built-in tools, and MCP/LSP managers now resolve
  through built-in core/integration plugin services with contracts, config
  specs, context bindings, health, structured diagnostics, restart/rollback
  cleanup, and scope-owned contributions. Scoped `:TOOL` contributions from
  plugin contributors and built-ins apply and unwind without snapshotting into
  agent registries.
- Runtime bundle gating remains intact: disabled `:builtin-tools` does not
  register built-ins from runtime fallback, disabled plugin rows do not provide
  built-in services/entries, and `:mcp`/`:lsp` disabled bundles do not attach
  managers. Failed MCP servers remain isolated while healthy servers expose
  tools; manager close releases clients, scoped tools, handlers, permissions,
  and instructions.
- Runtime direct tool/built-in/MCP/LSP construction, reload manager creation,
  and legacy runtime capability factories remain transitional compatibility
  fallbacks until AP5-01/AP5-05. Runtime `runtime-close` still closes
  referenced MCP/LSP managers (including plugin-owned managers), and reload
  creates a direct replacement manager; these ownership boundaries are
  documented for the runtime cutover.
- Production metrics become 38 packages, 216 edges, 0 cycles, 5794 exports,
  437 production source files, and 121257 production lines (`ailh-tools` 218
  to 227, `ailh-integrations` 175 to 187, `ailh-builtins` 44 to 59); service
  contracts become 50 (49 active, 0 reserved, 1 planned) with 23 protected
  contracts and 0 boundary/service-contract violations.

## ADR-0170: Wrap agent registry, loop, and lifecycle as core plugins

**Status:** Accepted (AP4-05)

**Context:** The agent runtime protocol (`ailh-agent-protocol`) is the stable
consumer contract for run state/transitions, context hooks, event query, tool
dispatch, lifecycle observations, and run entry. However the agent loop,
registry, and lifecycle manager were still constructed directly: `:core/agent-manager`
was a transitional runtime capability wrapper, `make-agent`/`run-agent` were
called directly by lifecycle/runtime paths, `agent-manager` always created its
own registry, and pause/resume, checkpoints, and recovery were not exposed
through core plugin services. AP4-05 must move these capabilities behind core
plugins while keeping `ailh-agent-protocol` unchanged and preserving all
existing lifecycle/recovery semantics and compatibility keys.

**Decision:**

1. Add the core agent loop service and plugin in `ailh-agent`
   (`src/agent/plugin.lisp`): `:core/agent-loop` (`:agent-loop`, context key
   `:ailh-agent/agent-loop`) publishes an `agent-loop` protocol object with
   `default-agent-loop`, `agent-loop-build-runtime`, and `agent-loop-run`.
   The default build applies `make-agent`; default run calls the stable
   `ailh-agent-protocol` generic `agent-runtime-run`. Plugin config validates
   `:default-max-turns`, health verifies live loop/service/context binding, and
   stop/dispose remove the binding with scope-owned cleanup.
2. Add core registry and lifecycle manager plugins in `ailh-agent-lifecycle`
   (`src/agent/lifecycle/plugin.lisp`):
   - `:core/agent-registry` (`:agent-registry`, context key
     `:ailh-agent-lifecycle/agent-registry`) reuses or creates an
     `agent-registry`, publishes the service, and reports registry counts.
   - `:core/agent-manager` requires `:agent-registry`, `:agent-loop`, and
     `:model-gateway`, optionally resolves `:persistence-service`, constructs
     or reuses an `agent-manager` with injected registry/loop and configured
     `:runtime-id`/`:persist-p`, publishes `:agent-manager`, installs the
     `:ailh-runtime/agent-manager` compatibility binding, and bridges the
     runtime `:agent-manager` capability. Lifecycle functions
     (`run-agent-run`, `pause-agent-run`, `resume-agent-run`,
     `checkpoint-agent-run`, `recover-managed-agent-run`) continue to operate
     through the service manager without changing their public contracts.
   - `make-agent-manager` gains additive `:registry` and `:agent-loop` keyword
     arguments; existing defaults (`make-agent-registry`, in-memory stores,
     direct `make-agent`/`run-agent` fallbacks) remain when not supplied.
3. Keep `ailh-agent-protocol` stable and extend lifecycle/runtime consumers
   through service resolution:
   - `run.lisp` builds through `agent-loop-build-runtime` when the manager has
     a loop service and runs through `agent-loop-run`; the default loop
     delegates to `agent-runtime-run`. Alternate loop plugins may return any
     protocol-only runtime; checkpoint message/event-position helpers safely
     handle non-concrete runtimes, and concrete `make-agent`/`run-agent`
     fallbacks remain only when no loop is injected. `run.lisp` also passes
     `:agent-loop` in custom builder info and skips concrete
     `agent-set-pause-check` for protocol-only runtimes.
   - Runtime capability fallback (`src/runtime/capabilities.lisp`) prefers a
     plugin context manager and plugin registry/loop context keys;
     `runtime-create-agent` builds through the active `:agent-loop` service when
     present and falls back to `make-agent` otherwise.
4. Expand the built-in catalog to 40 descriptors and `:core-base` to 29 rows
   by adding `:core/agent-registry` and `:core/agent-loop` before
   `:core/agent-manager`; update the agent-manager manifest to the
   `ailh-agent-lifecycle` system/factory with required service injections.
   Add active service contracts `:agent-registry` and `:agent-loop` and update
   `:agent-manager` required services to include both, growing the inventory to
   52 contracts (51 active, 0 reserved, 1 planned) with 23 protected contracts
   unchanged.
5. Add `t/plugins/agent-core-plugin-tests.lisp` (suite `:ailh-agent-plugins`)
   covering catalog/config validation, service/context/runtime bridge
   publication, managed lifecycle runs, pause/resume/checkpoint/recovery through
   plugins, disabled-manager runtime fallback with plugin registry/loop reuse,
   stable protocol delegation, alternate loop mount with a protocol-only
   runtime, stop/restart cleanup, and shutdown. Update bootstrap, plugin,
   M24, and architecture expectations.

**Consequences:**

- Agent loop construction/execution, registry management, and lifecycle manager
  operations now resolve through built-in core plugin services with explicit
  contracts, config specs, context bindings, health, diagnostics, scope-owned
  cleanup, and a legacy runtime manager bridge. `ailh-agent-protocol` exports
  and generic semantics remain unchanged.
- An alternate loop plugin can mount a mock/specialized loop through
  `:core/agent-loop`/`:agent-loop` and return a protocol-only runtime; managed
  runs, pause/resume, checkpoints, and recovery still complete via the
  lifecycle service. Default plugin paths use the loop service, while concrete
  `make-agent`/`run-agent` remain compatibility fallbacks for non-plugin
  callers (including orchestration/control paths owned by AP4-06/AP5-03) until
  AP5-01.
- Disabling `:core/agent-manager` leaves the runtime fallback factory able to
  reuse the plugin registry/loop context bindings; runtime direct construction
  and runtime capability factories remain transitional compatibility paths
  until AP5-01.
- Production metrics become 38 packages, 216 edges, 0 cycles, 5816 exports, 439
  production source files, and 121945 production lines (`ailh-agent` 266 to
  277, `ailh-agent-lifecycle` 158 to 169); service contracts become 52 (51
  active, 0 reserved, 1 planned) with 23 protected contracts and 0
  boundary/service-contract violations.

## ADR-0171: Wrap workflow, orchestration, skills, scheduler, and subagent/coordination services as core plugins

**Status:** Accepted (AP4-06)

**Context:** Workflow definitions/runs, orchestration runtime/product tools,
skills, task scheduling, and managed subagents still relied on runtime/product
direct construction after AP4-05. Durable workflow/task/orchestration events
and projections are compatibility surfaces, and M15/M23/M35 behavior must be
preserved while optional orchestration capabilities become plugin-tree
disableable.

**Decision:**

1. Extend the existing `:core/skills` plugin in `ailh-skills`
   (`src/skills/plugin.lisp`) to install both the skill registry
   (`:ailh-orchestration/skill-registry`, preserved compatibility key) and the
   layered skill catalog (`:ailh-skills/catalog`) in context with scope-owned
   cleanup. Export `+skill-catalog-context-key+` and `context-skill-catalog`.
2. Add `:core/workflow` in `ailh-workflow` (`src/workflow/plugin.lisp`):
   publish `:workflow-registry` (context `:ailh-workflow/registry`), validate
   `:workflow-directories` through a shared config spec, safely load
   `workflow.sexp` descriptors under `*read-eval* nil` with bounded size and
   trailing-data rejection, and reuse supplied/context registries. The plugin
   builds definitions and projections through existing workflow classes so
   durable workflow event schemas remain unchanged.
3. Add scheduler and managed-subagent core plugins in `ailh-orchestration`
   (`src/orchestration/plugin.lisp`):
   - `:core/orchestration-scheduler` publishes `:orchestration-scheduler`
     (context `:ailh-orchestration/scheduler`) with validated
     `:max-concurrent`/`:policy` config and reuses supplied/context schedulers.
   - `:core/subagent-manager` publishes `:subagent-manager` (context
     `:ailh-orchestration/subagent-manager`) with validated
     `:max-active-subagents`/`:max-depth`, optional `:session-persistence`
     service backend reuse, provider registration, active-child quiescing on
     stop, and scope-owned cleanup.
4. Add `:core/orchestration` in `ailh-product-adapter`
   (`src/product-adapter/plugin.lisp`): require `:tool-registry`,
   `:tool-executor`, `:skill-registry`, `:workflow-registry`, and
   `:subagent-manager` (optional `:session-persistence`), assemble or reuse an
   `orchestration-runtime`, publish `:orchestration-runtime` (context
   `:ailh-orchestration/runtime`), and contribute missing orchestration product
   tools/definitions/handlers/permissions with owned-entry cleanup. Config
   `:register-tools-p` controls tool contribution. Runtime product tools and
   durable projections continue to use existing `project-*`/codec functions.
5. Runtime consumption (`src/runtime/runtime.lisp`) prefers the plugin skill
   catalog, workflow registry, subagent manager, and orchestration runtime when
   present, reconciling runtime report components to the plugin objects; when
   `:core/orchestration` is disabled but the component plugins are active, the
   runtime assembles its compatibility fallback orchestration runtime from
   those plugin services. Direct runtime construction remains until AP5-01.
6. Extend the built-in catalog to 44 descriptors and add the opt-in
   `:core-orchestration` bundle containing security/execution/tool dependencies
   plus `:core/skills`, `:core/workflow`, `:core/orchestration-scheduler`,
   `:core/subagent-manager`, and `:core/orchestration`. Add active service
   contracts `:workflow-registry`, `:orchestration-scheduler`, and
   `:subagent-manager`; activate `:orchestration-runtime` with its required
   services; the inventory grows to 55 contracts (55 active, 0 reserved, 0
   planned) with 23 protected contracts unchanged.
7. Add `t/plugins/orchestration-core-plugin-tests.lisp` (suite
   `:ailh-orchestration-plugins`) covering catalog/config validation, services
   and context bindings, workflow/skill directory loading, scheduler/task and
   workflow durable projections, runtime service reuse and fallback,
   plugin-synchronized orchestration tool registration/removal, optional
   plugin/bundle disable, stop/restart, and clean shutdown. Update export
   budgets (`ailh-orchestration` 474 to 482, `ailh-workflow` 102 to 106,
   `ailh-skills` 56 to 58, `ailh-product-adapter` 35 to 38), bootstrap/plugin
   tests, and documentation.

**Consequences:**

- Workflow, scheduler, managed-subagent, skills catalog, and orchestration
  runtime capabilities are provided through built-in core plugin services with
  config specs, health, diagnostics, context bindings, and scope cleanup.
  Durable workflow/task/orchestration event schemas, projections, codecs, and
  M15/M23/M35 behavior remain unchanged.
- The `:core-orchestration` bundle is opt-in, and its independent component
  plugins (scheduler, workflow, subagent manager, skills, orchestration
  runtime) can be disabled or replaced via profile rows. Disabling
  `:core/orchestration` while component plugins remain active still allows
  runtime compatibility fallback to consume plugin services.
- Runtime orchestration/component direct construction and product tool
  registration remain compatibility fallbacks until AP5-01 removes fixed
  composition roots.
- Production metrics become 38 packages, 216 edges, 0 cycles, 5833 exports,
  442 production source files, and 123082 production lines
  (`ailh-orchestration` 474 to 482, `ailh-workflow` 102 to 106,
  `ailh-skills` 56 to 58, `ailh-product-adapter` 35 to 38); service contracts
  become 55 (55 active, 0 reserved, 0 planned) with 23 protected contracts and
  0 boundary/service-contract violations.

## ADR-0172: Isolate per-agent scopes/contexts with presets and disposal

**Status:** Accepted (AP4-07)

**Context:** AP3-03/ADR-0165 introduced agent-local scoped tool, prompt, skill,
provider, and gateway overlays, but `runtime-create-agent` reused the explicit
or runtime scope when present, lifecycle instances shared their parent runtime
context, and there was no public agent or lifecycle-instance disposal path.
Concurrent agents could observe each other's local contributions, and
preset/override configuration had to be wired by callers. AP4-07 owns
per-agent context/scope ownership, preset overrides, and concurrent-agent
lifecycle cleanup.

**Decision:**

1. Make `runtime-create-agent` always create an owned child context and child
   scope per agent. The parent scope is the explicit `:scope`, runtime scope,
   or the scope attached to the runtime prompt/tool registries; agents without
   a parent still receive an isolated standalone scope. Scoped registries are
   built against the child scope so parent contributions remain dynamically
   visible while local overrides cannot leak to siblings.
2. Add `agent-preset`/`make-agent-preset`/`agent-preset-from-data` in
   `ailh-runtime` (`src/runtime/agent-preset.lisp`) with optional id, system
   prompt, provider/model/max-turns/temperature/max-tokens/streaming defaults,
   and scoped `:tool-definitions`, `:prompt-sections`, `:skills`, and
   `:providers` contributions. `make-runtime` accepts a default
   `:agent-preset`; `runtime-create-agent` accepts `:preset` and
   `:preset-overrides` (object or plist), layering runtime preset, per-agent
   preset, overrides, then explicit keyword arguments. Preset contributions are
   registered with `:replace t` in the agent child scope so same-id overrides
   are per-agent.
3. Add `dispose-agent`, `agent-disposed-p`, `agent-owns-scope-p`, and
   `agent-owns-context-p` to `ailh-agent`. `dispose-agent` is an idempotent
   generic that cancels the token, disposes only agent-owned child scope/context
   resources, preserves event-log/session history, and makes further runs
   signal `agent-disposed`. `runtime-create-agent` passes ownership flags and
   tracks created agents; `runtime-close` disposes tracked agents, and
   `runtime-diagnostics` adds an `:agents` summary. Control-host agent removal
   disposes the unregistered agent after cancellation and handle close.
4. Give lifecycle `agent-instance` objects per-instance child scopes/contexts
   through `ensure-agent-instance-scope`, expose `agent-instance-scope`, allow
   direct disposal transitions from created/ready/paused plus stopped/failed,
   and add `dispose-agent-instance` to transition to `:disposed`, dispose the
   owned scope/context, persist state, and emit an `:agent-instance-disposed`
   event without deleting runs/checkpoints. The default lifecycle agent builder
   passes the instance scope/context to `make-agent`/`agent-loop-build-runtime`.
5. Add `t/plugins/agent-scope-isolation-tests.lisp` (suite
   `:ailh-agent-scope-isolation`) covering concurrent runtime agents, child
   context/scope isolation, root inheritance, preset layering/overrides,
   validation/data roundtrip, scoped tools/prompts/skills/providers, disposal
   idempotence/history retention/sibling survival, runtime-close cleanup, and
   lifecycle-instance scope isolation/disposal. Update AP3-03 contribution
   tests to assert child scope parentage.

**Consequences:**

- Sibling agents no longer share mutable child contexts or local scope
  overrides; parent/kernel contributions still apply dynamically and unwind on
  plugin stop/restart. Direct `make-agent` callers keep supplied scope/context
  identity and default behavior unless they opt into ownership flags.
- Agent and lifecycle-instance disposal release owned scopes/contexts
  deterministically while preserving durable session/history artifacts. Runtime
  close and control-host unregister are safe cleanup boundaries for assembled
  agents.
- No new packages, package edges, core descriptors, or service contracts are
  added. Production metrics become 38 packages, 216 edges, 0 cycles, 5860
  exports, 443 production source files, and 123720 production lines
  (`ailh-agent` 277 to 282, `ailh-agent-lifecycle` 169 to 172, `ailh-runtime`
  154 to 173); service contracts remain 55 (55 active, 0 reserved, 0 planned)
  with 23 protected contracts and 0 boundary/service-contract violations.

## ADR-0173: Keep runtime as host assembly coordinator with contract-based core service resolution

**Status:** Accepted (AP5-01)

**Context:** ADR-0157/0160 introduced the bootstrap host and host-mode service
resolution, and ADR-0164–0172 moved core capabilities into built-in plugins with
kernel service contracts. However, `load-headless-profile` still created the
runtime before loading/starting the profile plugin tree, and `make-runtime`
directly constructed replaceable components (or used the capability registry as
the primary resolution path) when plugins were not started. AP5-01 required an
explicit architectural decision about runtime's role, removal of hardwired
component construction from production boot, and restricting
`runtime-capability-registry` to a compatibility bridge.

**Decision:**

1. `ailh-runtime` remains a **host assembly coordinator**, not a core runtime
   plugin: it spans domain and product layers, owns per-agent factory/scope
   composition and legacy profile configuration compatibility, and must remain
   usable by embedders/tests without requiring a plugin tree. No
   `:core/runtime` plugin or service contract is added.
2. Production profile boot (`load-headless-profile`) builds the runtime
   configuration, installs the compatibility capability registry bridge,
   translates runtime/profile configuration into an effective plugin-row tree
   (`compose-runtime-profile-plugin-tree` in `src/services/host-composition.lisp`),
   adopts that tree on the bootstrap host (`bootstrap-adopt-plugin-tree`), and
   activates/starts the plugin tree before creating the runtime. The translated
   rows configure workspace instructions, context budgets/compaction/spill,
   security/execution approval policy and execution configs, tool executor
   policy/sandbox, model gateway, agent manager, built-in tools/web config,
   skill layers, workflow directories, subagent limits/backend, and MCP/LSP
   servers/sampling. Explicit row config overrides generated values; default
   non-explicit trees receive runtime-enabled builtin/orchestration/MCP/LSP
   rows, while explicit profile trees (including explicit empty trees and
   `:start-plugins` semantics) remain authoritative.
3. `make-runtime` accepts an optional `:service-registry` and resolves
   replaceable core components through kernel service contracts first
   (`%runtime-service-component`), validating contract version and component
   type. `runtime-capability-registry` and compatibility context bindings are
   mirrors/fallbacks only; direct construction fallback remains for legacy
   standalone callers and explicit trees whose services were not started.
   `compose-host-runtime`/`compose-host-runtime-for-overrides` pass the host
   kernel service registry in production paths.
4. Plugin injection surfaces were extended without changing service IDs,
   contract versions, or package edges: built-in tools accept runtime web
   config/transport/search injection; execution core accepts terminal/run-code/
   worktree runtime configs; skills accepts precomputed runtime layers;
   attachment memory/file providers accept bounded-store limits; storage
   providers switch to file providers when artifact/attachment directories are
   configured while preserving explicit row replacement.
5. Add `t/plugins/runtime-host-composition-tests.lisp` (suite
   `:ailh-runtime-host-composition`) covering production profile boot and
   plugin service identity, translated config values, explicit row precedence,
   explicit-empty-tree compatibility fallback, capability bridge parity, and
   service type/fallback validation.

**Consequences:**

- Default production profile boot no longer directly constructs replaceable
  core services: the bootstrap host plugin tree starts core plugins first and
  runtime components resolve to the same plugin service objects. Diagnostics
  and health inspect the adopted effective tree.
- Explicit plugin trees, legacy direct `make-runtime`/`make-headless-profile`
  callers, `runtime-capability-plugin`, `runtime-capability-registry` mirror
  values, and plugin-directory discovery remain compatible. Hardwired
  constructor paths remain only as compatibility fallbacks for callers that do
  not supply a service registry or whose explicit tree does not start the
  relevant plugin.
- Adds one `ailh-boot` export (`bootstrap-adopt-plugin-tree`, 137 to 138) and
  four `ailh-runtime` exports (177 total: skill layers, workflow directories,
  subagent session backend, MCP sampling helper). Production metrics become 38
  packages, 216 edges, 0 cycles, 5865 exports, 443 production source files, and
  124253 production lines; service contracts remain 55 (55 active, 0 reserved,
  0 planned) with 23 protected contracts and 0 boundary/service-contract
  violations.

## ADR-0174: Split application service facade from concrete capability adapters

**Status:** Accepted (AP5-02)

**Context:** AP5-01 moved production runtime/profile composition onto the
bootstrap host and plugin service contracts, but `ailh-services` still imported
nine concrete capability/provider packages directly (`ailh-llm`,
`ailh-llm-providers`, `ailh-session`, `ailh-context`, `ailh-content`,
`ailh-observability`, `ailh-orchestration`, `ailh-product-adapter`, and
`ailh-persistence`). That mixed host-facing presentation/condition/translation
responsibilities with concrete capability wiring and blocked replacement of
providers/services behind the application facade.

**Decision:**

1. Keep `ailh-services` as the host-facing public application facade with its
   frozen 190-symbol export surface, service-owned conditions, UI error
   classification, control error translation, profile/control/runtime
   coordination, and human-command/control-client/console helpers. CLI and
   protocol consumers continue to use this facade and resolve host control/
   runtime/session services through `bootstrap-host` contracts.
2. Add the host/application `ailh-application` package/system under
   `src/application/` for concrete capability/provider adapter operations:
   profile provider/routing installation (`providers.lisp`), session backend
   factories, handle/projection metrics and OTLP session export (`sessions.lisp`),
   multimodal attachment ingestion (`attachments.lisp`), orchestration plan/
   todo/goal/job adapters (`orchestration.lisp`), and persistence recovery setup
   (`recovery.lisp`). It depends only on the nine capability/provider systems,
   never on services/control/runtime/CLI/product, and signals internal
   `application-error` conditions for failures that need service translation.
3. Move only concrete capability wiring out of `ailh-services`; public
   functions remain in `src/services/` as thin wrappers (`host-composition`,
   `profile`, `application-profile`, `attachments`, `application-diagnostics`,
   `application-orchestration`, `application-recovery`) preserving signatures,
   return values, and public condition classes (for example media attachment
   rejection still surfaces `invalid-cli-arguments` with the same reason text).
   `ailh-services` now depends on `ailh-application` plus its host/protocol
   dependency set and has no concrete capability/provider package imports.
4. Update package-role guards and service-contract consumer inventories: add
   `ailh-application` to host/application roles and dependency layers, update
   capability forbidden targets and package/edge metrics, and attribute
   core-capability contract consumption to `ailh-application` where the direct
   interface dependency now lives. Host services resolved through the bootstrap
   host remain owned/consumed by `ailh-services`.
5. Add `t/services/services-extraction-tests.lisp` coverage for host
   `:host/control-host-factory` resolution and adapter error compatibility, and
   `t/architecture/architecture-tests.lisp` coverage
   (`ap5-application-services-capability-adapter-split`) enforcing package
   boundaries, adapter calls, and absence of concrete imports in services.

**Consequences:**

- `ailh-services` public behavior, exports, and error contracts remain
  compatible while concrete capability/provider coupling is isolated in
  `ailh-application`; future provider/service replacement can evolve adapter
  wiring without widening the host-facing facade.
- Production metrics become 39 packages, 217 edges, 0 cycles, 5888 exports,
  450 production source files, and 124452 production lines; host/application
  role count becomes 9 and service contracts remain 55 (55 active, 23
  protected) with zero boundary/service-contract violations.

## ADR-0175: Route protocol/CLI/Emacs entrypoints through bootstrap hosts and expose bootstrap inspect data

**Status:** Accepted (AP5-03)

**Context:** AP5-01/AP5-02 moved runtime assembly and application capability
adapters behind bootstrap-host services, and CLI `run`/`chat`/`serve` already
launched host modes. However, control/ACP/SDK adapters and the Emacs/SLY
default bridge did not accept a bootstrap host directly, diagnostics exposed
only kernel-level plugin/service state, `--dump-config` printed the pre-adoption
profile tree, and there was no public command/inspect surface for the adopted
plugin tree, service providers, waiting reasons, effective config, or combined
health.

**Decision:**

1. Allow `application-service` construction from a bootstrap host directly:
   `make-application-service :bootstrap-host` and `ensure-application-service`
   resolve `:host/control-host-factory` and `:host/runtime` through the host's
   service registry and retain the bootstrap host on the service. Public
   profile/control-host construction remains compatible and the
   `ailh-services` export budget stays at 190 symbols.
2. Keep the bootstrap host capability-free by injecting a host environment
   inspection callback from `src/services/host-composition.lisp` into
   `control-host` (`:environment-provider`). The callback returns wire-safe,
   detached plugin tree, service-provider rows, waiting/degraded reasons,
   effective profile/runtime/tree config, bootstrap health, and diagnostics;
   sanitization replaces opaque objects with stable type markers so output
   never leaks memory addresses and repeated inspect calls compare equal.
   `ailh-control` adds public helpers and additive query methods
   `:inspect/plugin-tree`, `:inspect/service-providers`,
   `:inspect/waiting-reasons`, `:inspect/effective-config`, and
   `:inspect/health`, and merges the same fields into `:diagnostics`,
   `:diagnostics/report`, service health reports, and bootstrap health.
3. CLI entrypoints keep launching `run`, `chat`, and `serve`
   (`control`/`socket`/`acp`/`sdk`) through `application-service-launch-mode`
   and bootstrap host mode requirements. Add `inspect
   <plugin-tree|service-providers|waiting-reasons|effective-config|health>`;
   `--dump-config` now prints the adopted bootstrap-host effective plugin tree
   (with sanitized runtime-translated config) plus an `:effective-config`
   summary while preserving existing dump keys.
4. Protocol entrypoints accept `:bootstrap-host` for control adapters, SDK,
   and ACP servers (exclusive with `:host`/`:service`/`:adapter`), and add
   `protocol-install-bootstrap-host` / `protocol-clear-bootstrap-host` so the
   Emacs/SLY `protocol-control-default-call` bridge resolves through a stable
   host-backed application service while preserving fallback to
   `application-service-default-control-call`.
5. Add focused tests in `t/services`, `t/control`, `t/protocols`, `t/cli`, and
   `t/architecture` covering bootstrap-host service resolution, inspect method
   and diagnostics fields, provider/waiting data, effective-tree dump,
   run/chat/serve mode routing, protocol host entrypoints, and the default
   bridge, plus an architecture guard
   (`ap5-bootstrap-host-entrypoints-and-inspect-boundaries`).

**Consequences:**

- Control/ACP/SDK/Emacs/CLI callers can resolve through the bootstrap host
  without importing control internals; existing wire schemas stay compatible
  because changes are additive query methods and diagnostics fields.
- `--dump-config` shows the effective adopted tree while profile dump keys
  remain stable and safe to print/read.
- No package, package-edge, or service-contract changes: 39 packages, 217
  edges, 0 cycles, 55 contracts (23 protected). Exports grow by 7 (control
  224 to 229; protocols 45 to 47; total 5895) across 450 source files and
  124782 production lines, with 0 boundary/service-contract violations.


## ADR-0176: Compatibility adapters emit deprecation diagnostics with a defined migration window

**Status:** Accepted (AP5-04)

**Context:** The All-Plugin migration keeps legacy profiles, plugin-directory
auto-loading, and the runtime capability bridge compatible through AP5, but
operators and plugin authors need actionable warnings, stable diagnostic codes,
and explicit removal criteria instead of silent legacy behavior or surprise
breakage. The compatibility matrix already classifies these surfaces as
Adapted and allows warning-only deprecation diagnostics without failing boot.

**Decision:**

1. Add capability-free deprecation support in `ailh-boot`
   (`src/boot/deprecation.lisp`) with stable warning codes
   `:deprecation/profile-field`, `:deprecation/plugin-directory`, and
   `:deprecation/runtime-capability-plugin`, per-field replacement/migration
   guidance (`+bootstrap-legacy-profile-field-migrations+`), and an exported
   `bootstrap-deprecation-policy` (status `:deprecated`, starts at AP5-04,
   earliest removal at AP6-06, migration window through AP6-06 plus one minor
   release, removal conditions, documentation link).
2. Profile composition records warnings from non-default explicit layers only
   (so default `:bundles` does not produce false positives) on
   `bootstrap-profile` and management `profile-composition`; dumps include
   `:deprecations`. Host construction carries profile deprecations, detects
   host plugin-directory compatibility use, and includes plugin-supplied
   deprecation diagnostics from the new kernel extension point
   `plugin-deprecation-diagnostics`. `bootstrap-host-diagnostics` adds
   `:warnings`/`:deprecations`, `:warning-summary`, and `:deprecation-policy`
   while keeping `:ok`, `:code`, `:issues`, `:summary`, and fail-fast behavior
   driven only by fatal issues. Health reports, plugin doctor reports, CLI
   `diagnostics summary`, and `--dump-config` surface the same warning
   guidance; legacy inputs continue to boot and translate through the existing
   compatibility adapters.
3. Mark `runtime-capability-plugin`/`make-runtime-capability-plugin` deprecated
   in place: construction signals the structured warning condition
   `runtime-capability-plugin-deprecated` (with `muffle-warning` recovery) and
   the plugin implements `plugin-deprecation-diagnostics` with service-contract
   migration guidance. Kernel export budget increases by one (420 to 421) for
   the generic function; services budget remains 190.
4. Add `examples/profiles/plugin-tree.sexp.example` as the new-composition
   template and preserve shipped examples during the migration window; AP5-05
   migrates the remaining examples/docs. Tests cover legacy profile guidance,
   policy/removal conditions, host/health/CLI surfaces, zero warnings for
   `:plugins` profiles, shipped-example diagnostics, and runtime capability
   plugin warnings.
5. Removal requires all policy conditions: examples/docs migrated, every
   legacy field has a tested replacement, service-contract replacement for the
   capability bridge, zero warnings for shipped examples, no dependence on
   legacy plugin-directory loading, and recorded ADR/matrix/release/migration
   plus a versioned breaking change.

**Consequences:**

- Existing profiles and plugins still boot; deprecation guidance is visible and
  machine-readable without changing existing fatal diagnostics or exit codes.
- Metadata is additive: new profile/host diagnostics fields, one kernel
  generic export, and runtime condition accessors; no package edges or service
  contracts change. Metrics become 39 packages, 217 edges, 0 cycles, 5908
  exports (`ailh-boot` 146, `ailh-kernel` 421, `ailh-runtime` 180,
  `ailh-management` 62), 451 source files, and 125210 lines; service contracts
  remain 55 (55 active, 23 protected).
- Users get a concrete migration template and replacement snippets; future
  removal is gated on explicit criteria rather than ad hoc deletion.
## ADR-0177: Migrate examples and docs to plugin-row composition with row-native web/provider configuration

**Status:** Accepted (AP5-05)

**Context:** AP5-01–AP5-04 moved production profile boot onto the bootstrap-host
plugin tree and added warning-only compatibility adapters/deprecation
diagnostics for legacy composition fields. The shipped examples still taught a
mix of legacy flat fields, so users and plugin authors could not see the new
composition model end to end, and two values previously carried only by legacy
profile fields needed row-native equivalents: web policy in
`:core/builtin-tools` and model capabilities in provider rows. Explicit plugin
trees also needed installed external manifests (for example the `hello`
reference plugin) discoverable without re-enabling legacy plugin-directory
auto-loading.

**Decision:**

1. Migrate every shipped profile template in `examples/profiles/` to
   `:plugin-bundles` plus `:plugins` rows (`:core/builtin-tools`,
   `:core/mcp`, context budget/compaction rows, provider rows) while keeping
   runtime selection/safety keys (`:provider-id`, `:model`, `:max-turns`,
   `:workspace-*`, `:sandbox-mode`, `:approval-policy`, `:allow-network-p`)
   at profile top level. Examples compose with zero deprecation warnings.
2. Add safe-plist `:web-config` support to `:core/builtin-tools` row config:
   builtins coerces/validates it, exposes the effective value through
   `:builtin-tools` (`builtin-tools-service-web-config`), and runtime uses it via
   `runtime-web-config` for readiness, diagnostics, effective-config reporting,
   and compatibility fallback tool registration. Provider plugin-row config
   also accepts `:model-capabilities` to preserve previous profile semantics.
3. Keep old composition fields accepted through existing compatibility adapters
   and deprecation diagnostics (AP5-04 migration window through AP6-06 remains
   unchanged). Scripts that read profile fields (market-MCP health and live
   acceptance preflight) accept both legacy values and active plugin-row
   config while retaining legacy error/usage contracts.
4. Extend explicit plugin-tree boot with capability-free
   `bootstrap-discover-plugins` in `ailh-boot`: services call it to register
   external descriptors from explicit profile plugin directories plus the
   default per-user plugin store while loading only active `:plugins` rows.
   This preserves the host boundary (services do not construct catalogs
   directly) and avoids legacy auto-loading warnings.
5. Update user/configuration/developer/architecture/core-plugin-template docs,
   README/examples, and the hello plugin guide with the new composition model
   and a core/extension plugin authoring path: implement a core plugin with a
   shared config spec, versioned kernel service contracts, scoped contributions,
   health/cleanup, catalog/bundle/service-contract registration and tests, or an
   extension plugin with a `plugin.sexp`, default-store install, profile row,
   and `:trusted-plugins` for protected services. Prefer versioned kernel
   service contracts over the deprecated `runtime-capability-plugin` bridge.

**Consequences:**

- Users can copy any shipped profile and run with zero deprecation warnings;
  old profiles still load and receive actionable migration guidance until the
  documented removal window.
- Composite research profiles configure provider/model capabilities, web
  policy, MCP servers, and context budgets entirely through plugin rows, while
  script health/preflight workflows remain compatible with both old and new
  profiles.
- Installed extension plugins work in explicit plugin-tree profiles without a
  new legacy loading path; host/service/adapter boundaries remain intact.
- Metrics become 39 packages, 217 edges, 0 cycles, 5911 exports
  (`ailh-boot` 147, `ailh-builtins` 60, `ailh-runtime` 181, `ailh-services`
  190), 451 source files, and 125327 lines; service contracts remain 55 (55
  active, 23 protected) with zero boundary/service-contract violations.

## ADR-0178: Record effective plugin composition in session metadata and validate/migrate on replay/fork/export/import

**Status:** Accepted (AP6-01)

**Context:** AP5 moved production boot and sessions onto the bootstrap-host
plugin tree, but durable sessions did not record which plugin versions and
service-provider contracts produced their history. Replay, fork, export, and
snapshot import therefore could not explain a session's effective composition
or fail clearly when a current host removed a plugin/service or changed a
contract incompatibly. Legacy sessions also have no recorded composition and
must remain readable.

**Decision:**

1. Define session plugin-composition metadata schema version 1 in
   `ailh-session` (`src/session/composition.lisp`) under the
   `:plugin-composition` metadata key. A record contains `:schema-version`,
   `:status` (`:recorded` or `:legacy-unrecorded`), `:plugins` entries
   (`:plugin-id`, `:version`, `:status`, declared `:service-contracts` with
   service ids/contract versions), and `:service-providers` entries
   (`:service-id`, `:plugin-id`, `:contract-version`, optional scope/protected
   flag). Validation rejects malformed/unsupported/unknown/duplicate entries;
   normalization sorts deterministically by id.
2. Add capability-free `bootstrap-host-plugin-composition` in `ailh-boot` to
   snapshot active kernel plugins and registered service-provider contract
   versions/protection. Services host composition exposes it through the
   bootstrap-host environment (`:plugin-composition`, inspect/diagnostics/dump
   config); control adds `control-host-plugin-composition` and
   `:inspect/plugin-composition` (additive control query method/capability).
3. Record current composition when control hosts create sessions or
   agent-bound sessions. Add optional `:plugin-composition` keywords to
   session import/fork/export APIs and keep direct session-layer usage
   compatible.
4. Define migration/compatibility semantics:
   - Missing legacy metadata migrates to a version-1 `:legacy-unrecorded`
     record (or current composition when supplied on fork/import/legacy-file
     write open).
   - `session-plugin-composition-report` validates/migrates recorded
     composition and optionally compares with current composition: missing
     recorded plugins/services or incompatible major/older contract versions
     are fatal `:incompatible` mismatches; plugin-version changes,
     provider replacements with compatible contracts, and extra current
     plugins/services are non-fatal.
   - Replay/fork/import signal `session-plugin-composition-incompatible` with
     recorded/current/mismatch details when incompatible (control error
     `:composition-incompatible`); malformed metadata signals
     `invalid-session-plugin-composition`.
   - Export validates/migrates recorded metadata, includes
     `:plugin-composition` + `:plugin-composition-report`, and still allows
     exporting historical sessions when the current composition differs.
   - Session snapshots retain format version 1; the new metadata key is
     optional/additive, so old sessions remain readable without a storage
     format bump.
5. Add focused session/control/services/CLI tests and an architecture guard;
   document the schema, migration/error codes, and inspection surfaces in user,
   architecture, error-code, roadmap, inventory, compatibility, and release
   docs.

**Consequences:**

- Sessions can explain their effective plugin composition and replay/fork/
  import failures are explicit and structured rather than opaque.
- Old sessions remain compatible and migrate explicitly; existing session
  storage formats and core event schemas are unchanged.
- No package edges or service contracts change. Metrics become 39 packages,
  217 edges, 0 cycles, 5930 exports (`ailh-session` 184, `ailh-boot` 148,
  `ailh-control` 230, `ailh-services` 190), 453 source files, and 126056 lines;
  service contracts remain 55 (55 active, 23 protected) with zero boundary/
  service-contract violations.

## ADR-0179: Lifecycle fault-injection hardening and causal failed-plugin health reporting

**Status:** Accepted (AP6-02)

**Context:** AP1–AP5 established service-driven plugin activation, scoped
effects/services, transactional replace/unload, and bootstrap-host shutdown,
but lifecycle failure paths were mostly verified for status/effects and not for
real worker threads, child processes, child scopes, or failed-plugin health.
Failed plugin initialize/start could leave context mutations behind, bulk
shutdown or startup rollback could leave a failed-stop plugin's scope and
resources allocated, and health/doctor reports treated `:failed` plugins as
healthy or omitted them after a stopped kernel, hiding the actual cause.

**Decision:**

1. Treat failed lifecycle methods as rollback boundaries at the plugin scope:
   `plugin-initialize` and `plugin-start` capture the context snapshot before
   invocation and restore it after disposing the plugin scope on failure; a
   failed `kernel-start` also restores the start-wide context snapshot after
   best-effort rollback. `plugin-stop` still retains the old plugin scope on
   failure so transactional unload/replace can restore the previous plugin.
2. For non-transactional shutdown/rollback paths (`kernel-stop` bulk stop and
   startup rollback), best-effort dispose the plugin scope after a stop method
   failure so threads, child processes, service registrations, event listeners,
   and child scopes do not leak. Preserve the existing failure condition and
   `kernel-stop-error` aggregation semantics.
3. Record the last lifecycle failure condition on the plugin internally.
   `kernel-health-check` reports `:failed` plugins as `:unhealthy` with `:error`
   and a `:plugin-failed` issue without invoking `plugin-health`; management
   `plugin-why`/`plugin-doctor`/health summaries report `:plugin-failed` with
   the failure text even when the kernel is stopped after failed startup.
   Control diagnostics inherit the issue through health merge logic.
4. Add deterministic fault-injection fixtures/tests in
   `t/kernel/lifecycle-fault-injection-tests.lisp` (suite
   `:ailh-lifecycle-faults`) covering initialize/start failure, startup
   rollback with failing stop, bulk shutdown stop failure, transactional
   unload/replace failure and rollback-failed, service disappearance and
   waiting/degraded recovery, provider stop-failure consumer
   restore/restart failure, and bootstrap-host startup/shutdown failure. The
   test plugins own real worker threads and `/bin/sleep` child processes (when
   the platform supports them) plus child scopes/effects, and assert exact-once
   cleanup, terminated threads/processes, disposed scopes, and cleaned context.
5. Keep all public statuses, lifecycle error types, session/storage formats,
   service contracts, package edges, and export surfaces compatible. No new
   dependencies or exported symbols are introduced.

**Consequences:**

- Failure paths either restore the prior transaction state or reach a safe
  stopped state without leaked threads, processes, services, listeners, or
  scopes; health/doctor output explains failed plugins and the failure cause.
- Plugin authors must still register cleanup effects for resources they create
  during lifecycle methods; the kernel disposes those effects on failed
  initialize/start and best-effort after failed bulk stop/rollback.
- Metrics remain 39 packages, 217 edges, 0 cycles, 5930 exports, 453 production
  source files, and 126147 production lines; service contracts remain 55 (55
  active, 23 protected) with zero boundary/service-contract violations.

## ADR-0180: Security review, bounded manifest parsing, registry-wide protected-service enforcement, and secret-redacted dumps

**Status:** Accepted (AP6-03)

**Context:** AP1–AP5 established protected service contracts, profile/plugin
trust validation, centralized guarded tool execution, and execution-provider
fail-closed behavior, but the AP6-03 security review found concrete gaps:
manifest parsing had no file-size/depth/node/cycle bounds; `scope-provide-
service` only enforced protected contracts when `*current-kernel*` was bound,
so out-of-lifecycle scope overrides and direct `service-registry-register`
calls could bypass protection; and profile/composition/application/control
inspect dumps exposed raw schema-marked secrets (for example `:auth-token`) and
literal MCP/LSP header/environment values.

**Decision:**

1. Add `docs/security-review.md` as the canonical AP6-03 threat model covering
   assets, trusted/untrusted inputs, boundaries, mitigations, verification
   matrix, residual risks (notably in-process Lisp plugin code is trusted code),
   and a change checklist.
2. Bound `load-plugin-descriptor` with a default 1 MiB file limit (optional
   `:max-bytes`), 32 nesting depth, 16384 node limit, 1 MiB string/symbol-name
   limit, and cyclic/shared-structure rejection while preserving `*read-eval*
   nil`, standard readtable, UTF-8, single form/trailing-data rejection, and
   allowlisted/duplicate-checked descriptor keys.
3. Propagate the owning kernel onto service registries (including scope
   overlays) and enforce protected service contracts in
   `service-registry-register` using the kernel lifecycle `*current-plugin-id*`
   binding. Out-of-lifecycle scope overrides and direct registry calls for
   protected contracts fail closed with `protected-service-violation`, and
   caller-supplied `:owner` metadata cannot spoof a trusted plugin identity.
4. Add capability-free `bootstrap-redact-profile-values` in `ailh-boot`
   (export budget +1, boot 148 to 149) and apply it at output boundaries:
   `bootstrap-profile-dump`, `profile-composition-dump`,
   `application-service-dump-config-data`, and `%host-environment-inspect-data`.
   Redact schema `:secret-p` fields, secret-like keys (preserving credential
   env/name/ref/path references), and literal `:headers`/`:environment`
   collection values to `"[REDACTED]"` while leaving runtime/effective
   accessors unchanged for real provider/MCP/LSP startup.
5. Add `t/plugins/security-review-tests.lisp` (suite `:ailh-security-review`)
   covering adversarial manifests, protected-service direct/scope bypasses,
   profile trust/override failures, secret redaction across dump/inspect/CLI
   surfaces with real effective values preserved, and plugin-contributed tool
   execution through handler/permission/approval guarded pipeline. Update
   architecture/developer/user/configuration/compatibility/inventory/roadmap/
   release/baseline/package documentation; no session/storage/event schema or
   service-contract changes.

**Consequences:**

- Manifest/profile input is bounded and non-evaluating; cyclic or oversized
  hostile manifests fail closed before descriptor validation.
- Untrusted or misconfigured plugins cannot bypass protected contracts through
  scope overlays, direct registry registration, or lifecycle timing using
  supported APIs; spoofed owner metadata is ineffective.
- Dump/inspect/CLI/control surfaces no longer leak known secret fields or
  literal MCP/LSP header/environment values, while runtime configuration
  behavior is unchanged. Operators must still protect trusted profile/patch
  files and remember that in-process plugin code and arbitrary custom config
  secret keys outside schema/known patterns require their own controls.
- Metrics become 39 packages, 217 edges, 0 cycles, 5931 exports (`ailh-boot`
  149), 453 production source files, and 126371 production lines; service
  contracts remain 55 (55 active, 23 protected) with zero boundary/service-
  contract violations.

## ADR-0181: Performance baselines and scoped service lookup caching

**Status:** Accepted (AP6-04)

**Context:** AP1–AP5 introduced bootstrap-host plugin trees, scoped registries,
and per-agent scoped contexts, but the benchmark covered projection, agent
loop, runtime assembly, persistence, and telemetry only. There was no baseline
for startup, plugin-tree resolution, scoped service lookup, or prompt assembly,
and child service-registry lookups traversed ancestor chains on every scoped
lookup while prompt registry/snapshot assembly used repeated list appends
(quadratic in section/contribution count).

**Decision:**

1. Extend `scripts/benchmark.lisp` / `./scripts/bench.sh` with deterministic,
   offline workloads for plugin-tree composition/resolution, warmed
   bootstrap-host startup (one untimed warm-up to exclude ASDF loading), scoped
   service lookup with override/singleton/restoration/replacement invariants,
   prompt snapshot rendering, and split `:agent-create` / `:agent-run` timing
   inside the agent-loop workload. Commit a reference run in
   `docs/performance-baseline.sexp` and document fields, invariants, baseline
   values, and regression policy in `docs/performance.md`.
2. Cache effective service definitions in child service registries with a
   per-registry cache generation. `%service-registry-clear-cache` clears
   effective-definition and singleton caches and increments generations for the
   mutated registry and descendant registries; register/unregister/dispose and
   scope disposal invalidate caches; root registries keep direct local-table
   lookup; detached overlays bypass lookup caching and revalidate parent
   definitions so disposal/replacement cannot leave stale entries.
3. Make `prompt-registry-sections` and `render-prompt-snapshot` use linear list
   construction while preserving ordering, text, metadata, digest, and dynamic
   section re-resolution (no cross-request/global prompt snapshot cache).
4. Do not globally cache profile compositions, effective plugin trees, core
   catalogs, or agent/provider calls; keep per-kernel/scope ownership and
   per-agent isolation, with benchmark structural/digest gates as the
   correctness gate and same-machine timing comparison as the regression
   policy.
5. Add `t/kernel/performance-caching-tests.lisp` (suite
   `:ailh-performance-caching`) covering cache hits, missing-entry
   invalidation, child overlay shadow/restore, parent replacement, explicit
   `reset-cache`, scope disposal, detached-overlay parent replacement, and
   linear prompt ordering/rendering. Update architecture/developer/
   performance/baseline/package/inventory/compatibility/release docs.

**Consequences:**

- Startup, plugin-tree resolution, scoped service lookup, prompt assembly, and
  agent create/run have documented deterministic baselines and invariants;
  child-overlay lookups avoid repeated ancestor traversal while replacement/
  disposal/detached semantics stay correct.
- Prompt assembly is linear in section/contribution count without stale
  dynamic content; no global composition/provider caches are introduced.
- No packages, edges, exports, or service contracts change; metrics become 39
  packages, 217 edges, 0 cycles, 5931 exports (`ailh-boot` 149), 453 production
  source files, and 126420 production lines; service contracts remain 55 (55
  active, 23 protected) with zero boundary/service-contract violations.

## ADR-0182: Consolidated All-Plugin architecture compliance gates

**Status:** Accepted (AP6-05)

**Context:** AP0–AP5 added dependency and boundary guards, host/application
role allowlists, direct-constructor checks, service contract validation, core
plugin tests, and bootstrap/profile tests in separate suites. AP6-05 requires
one enforceable compliance surface for dependency guards, the host allowlist,
no-direct-constructor rules, plugin/service contract compliance, and a tree
boot matrix where violations fail automatically in `./scripts/check.sh` and
every core plugin has contract tests.

**Decision:**

1. Add `t/architecture/all-plugin-compliance-tests.lisp` (suite
   `:ailh-all-plugin-compliance`) as the consolidated AP6-05 architecture
   compliance gate, registered in `ailh-tests.asd` and nested under `:ailh` so
   the existing full FiveAM run and `./scripts/check.sh` execute it.
2. Enforce dependency and host allowlist compliance by comparing the boundary
   guard's role allowlists with the reviewed host/package-graph layers,
   requiring disjoint role lists that exactly cover production packages,
   running the repository boundary check (including the host allowlist output),
   and exercising temporary fixtures that fail on unclassified packages and
   capability-to-host imports. Extend `scripts/all-plugin-boundary-check.lisp`
   with duplicate-role-allowlist rejection and explicit host allowlist output.
3. Replace loose source text assertions with an AST-based no-direct-constructor
   scanner over `src/**/*.lisp` and a reviewed allowlist of 33 replaceable core
   constructors and 111 canonical/plugin/compatibility-fallback sites. Any new
   direct constructor site fails until intentionally added; stale allowlist
   entries fail as well; seeded scanner tests cover definitions, quoted symbols,
   function designators, strings, nested bindings, and real calls.
4. Enforce plugin/service contract compliance with a review matrix mapping every
   built-in core plugin system to its contract test file, checking test-file
   registration and descriptor references, service contract inventory/status/
   version/provider alignment, protected-service parity (23), and factory
   instantiation/service-contract parity for every built-in descriptor (44
   descriptors across 20 systems).
5. Add a tree boot matrix that boots every catalog core bundle together with
   `:core-base`, every shipped profile composition, every shipped profile
   example with offline-sanitized placeholders and disabled MCP startup, and an
   alternate file-storage-provider tree; each boot asserts active row/loaded
   plugin parity, started status, no waiting/degraded plugins, healthy host
   state, and complete stop/shutdown/service disposal cleanup.
6. Keep production source, packages, edges, exports, service contracts,
   profiles, and runtime behavior unchanged. Future core plugins, bundles,
   shim profiles, or direct-constructor sites must update the review matrix,
   allowlist, and docs in the same change.

**Consequences:**

- Architecture violations in dependency direction, host/package role
  classification, direct construction, core plugin contract coverage, or core
  bundle/profile tree booting fail in the normal `./scripts/check.sh` run (full
  FiveAM suite plus `./scripts/check-all-plugin-boundaries.sh`).
- Adding a core plugin or bundle intentionally requires a contract-test mapping
  and tree boot coverage; adding a compatibility direct-constructor fallback
  requires explicit allowlist review.
- Metrics remain unchanged: 39 packages, 217 edges, 0 cycles, 5931 exports
  (`ailh-boot` 149), 453 production source files, and 126420 production lines;
  service contracts remain 55 (55 active, 23 protected) with zero boundary/
  service-contract violations.

## ADR-0183: AP6-06 architecture closeout, dead-factory removal, and RFC status refresh

**Status:** Accepted (AP6-06); compatibility-adapter retention superseded by ADR-0184

**Context:** After AP0–AP5, the built-in core plugin catalog replaced the
transitional runtime capability factories, but the dead `make-core-*` exports
and legacy plugin-factory aliases remained in package surfaces with no runtime
callers. The RFC-0001–RFC-0006 implementation-status document was an incomplete
stub, several user/developer/architecture docs still described AP migration as
in progress, and the changelog/release notes lacked the All-Plugin closeout
record. AP6-06 requires dead legacy-path cleanup, documentation/roadmap/RFC
status updates, and the final quality gate.

**Decision:**

1. Remove dead transitional compatibility factories with no production callers:
   ten `make-core-*-plugin` exports and their helper from
   `src/runtime/capabilities.lisp`, `make-builtins-core-plugin` from
   `src/builtins/plugin.lisp`, and `make-mcp-integration-core-plugin` /
   `make-lsp-integration-core-plugin` from `src/integrations/plugin.lisp`.
   Extend architecture compatibility guards to assert the removed symbols stay
   absent and update plugin tests accordingly. Keep `runtime-capability-plugin`
   and legacy profile/plugin-directory compatibility adapters because the AP5-04
   removal conditions (versioned breaking change, ADR, compatibility-matrix
   update, migration guide, and elapsed migration window) still apply.
2. Complete the RFC-0001–RFC-0006 implementation audit in
   `docs/rfc-0001-0006-core-status.md` with status, code locations, verification
   suites, deferred areas, and All-Plugin completion; add implementation status
   to the RFC index/headers (RFC-0001 accepted/core implemented, RFC-0002–0006
   core implemented with documented partial/deferred areas, RFC-0004 AP0–AP6
   complete, future RFCs mapped to M36–M40).
3. Refresh README status/limitations/baseline, user guide status/table/baseline,
   developer guide runtime/AP notes, architecture target/deprecation notes,
   configuration migration note, All-Plugin roadmap status/deliverable,
   inventory checklist, compatibility matrix, architecture baseline,
   package-dependencies metrics, release notes, and changelog. Confirm no
   unresolved TODO/FIXME markers remain in production scripts/tests
   (`:TODO_WRITE` is a planning tool identifier).
4. Keep runtime/profile/CLI/control/session/protocol/session-format/service
   contract behavior unchanged; only dead public factory exports are removed
   (5918 total exports across 39 packages, 217 edges, 0 cycles, 453 source files,
   126319 source lines, 55 active/23 protected contracts) and documentation/test
   coverage is refreshed.

**Consequences:**

- Package surfaces no longer expose dead transitional capability-factory
  helpers; built-in plugin composition uses domain core plugin factories and
  the bootstrap host/plugin tree exclusively.
- Compatibility adapters remain supported with warning-only deprecation
  diagnostics until their documented migration-window/removal conditions are
  satisfied in a future versioned breaking change.
- RFC implementation status, roadmap, release notes, changelog, user/developer
  docs, and baseline metrics accurately describe the delivered All-Plugin
  architecture and current limitations.
- `./scripts/check.sh` passes with zero compiler warnings, 32734 FiveAM checks (32732 pass, 2 opt-in live-provider skips, 0 fail), 7 Emacs ERT tests, documentation consistency,
  benchmark, coverage, and reproducible release gates.

## ADR-0184: Remove internal-prototype compatibility adapters

**Status:** Accepted (post-AP6 internal prototype cleanup)

**Supersedes:** the compatibility-adapter retention clause in ADR-0183 and the
AP5-04 migration-window policy.

**Context:** All AP0–AP6 tasks are complete, but AILisp Harness has not been
publicly released and remains an internal prototype. AP5-04 compatibility
adapters (legacy profile fields, profile `plugin-directory` discovery,
`runtime-capability-registry`/`runtime-capability-plugin`, deprecation
diagnostics, and application-level provider/model-route adapters) continued to
duplicate the plugin-tree path and complicate profiles, runtime assembly,
examples, and diagnostics. There is no external compatibility obligation while
the project is pre-release.

**Decision:**

1. Delete the compatibility adapter implementation:
   `src/boot/deprecation.lisp`, `src/runtime/capabilities.lisp`, and
   `src/application/providers.lisp`, plus all runtime-capability bridge
   exports, condition/accessor APIs, host/profile deprecation surfaces, and
   plugin capability-bridge context hooks. Remove `plugin-deprecation-diagnostics`
   from the kernel plugin protocol.
2. Split profile schema validation: `:profile` inherits `:profile-runtime`
   instead of the full programmatic `:runtime` domain, so legacy flat
   composition fields (`:providers`, `:model-routes`, `:mcp-servers`,
   `:lsp-servers`, `:skill-directories`, `:workflow-directories`, `:context`,
   `:web`, `:bundles`, `:disabled-bundles`, `:plugin-directory`, and
   `:plugin-directories`) are rejected with structured schema errors. Profiles
   select capabilities only through `:plugin-bundles`, `:disabled-plugin-bundles`,
   `:trusted-plugins`, and `:plugins` rows.
3. Remove profile/host plugin-directory discovery state,
   `bootstrap-load-plugins`, automatic literal-bundle row injection, and
   `%runtime-optional-plugin-ids` translation; explicit-tree discovery scans
   only the default per-user plugin store for descriptors referenced by active
   rows. `compose-runtime-profile-plugin-tree` applies runtime-derived defaults
   only to existing rows.
4. Make profile-composed runtime assembly service-driven: when a profile kernel
   service registry contains core services, `make-runtime` resolves
   prompt/context/content/attachment/security/execution/tools/model/agent
   manager components from kernel service contracts and fails closed when a
   required service is missing. `load-headless-profile` validates the required
   core service set after plugin activation. Programmatic `make-runtime` calls
   without a plugin service registry keep direct default constructors in
   `src/runtime/defaults.lisp` for embedding and tests; these are not
   compatibility adapters.
5. Migrate all tests, fixtures, examples, and documentation to plugin rows and
   service contracts; replace AP5-04 deprecation tests with removal guards
   asserting the adapter files, exports, diagnostics, legacy profile fields,
   and compatibility documentation stay absent. This ADR records the decision
   and migration boundary; because the project is an internal prototype, no
   shipped compatibility window or versioned profile migration is retained.

**Consequences:**

- One composition path exists: bootstrap host + profile plugin tree + kernel
  service contracts. Legacy flat profile files fail validation with clear key
  attribution instead of silently booting through adapters.
- Runtime capability registries, capability plugins, deprecation warnings, and
  profile `plugin-directory` fields are gone from package exports, source,
  tests, examples, and docs.
- Direct programmatic `make-runtime` without a service registry remains
  available for tests/embedding and is explicitly separated from profile
  composition.
- Architecture tests and `./scripts/check.sh` guard against reintroducing
  compatibility adapter files, exports, diagnostics, or examples.
