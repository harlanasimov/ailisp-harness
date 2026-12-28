# Kernel Conformance Matrix

This matrix records how RFC-0002 (Kernel), RFC-0003 (Context/Scope/Effects),
and RFC-0004 (Service Registry/Events) hardening tasks K1–K12 map to
implementation sources, tests, and compatibility constraints. The tasks were
implemented in dependency order, with K1–K9 hardening the Kernel proper and
K10–K12 validating and migrating upper runtime layers without enlarging the
Kernel capability surface.

## Scope and principles

- Kernel remains capability-free: no agent, LLM, tool, session, or workflow
  semantics are added to `ailh-kernel`.
- Upper layers opt in through public Kernel contracts (`context-kernel`,
  `fiber`, `context`, `scope`, `effect-pipeline`) and keep existing defaults.
- New Kernel public mechanisms satisfy ADR D51: at least two consumers,
  explicit compatibility, and a migration path into existing APIs.
- All new behavior has deterministic, offline tests in the module suites.

## Task matrix

| Task | Problem addressed | Implementation | Primary tests |
| --- | --- | --- | --- |
| K1 | Unbounded asynchronous execution and orphaned callbacks | `src/kernel/fiber.lisp` managed `fiber`, `fiber-supervisor`, child tracking, cancellation, and `kernel-fiber-supervisor`; event async contexts tracked in `src/kernel/typed-events.lisp` | `t/kernel/r1-execution-model-tests.lisp` (fiber/supervisor/cancellation), `t/kernel/service-event-r3-tests.lisp` (async event tracking) |
| K2 | Effects without clear ownership or lifecycle ownership | `src/kernel/effect-pipeline.lisp` effect context/scope ownership (including pipeline-owned fallback Context disposal), active-effect tracking, per-plugin/scope queries, `effect-pipeline-cancel`, `effect-pipeline-drain` | `r1-effect-pipeline-outcomes-policy-auth-missing-handler-and-failures`, cancellation/drain cases |
| K3 | Effects bypassing plugin lifecycle | `src/kernel/effect-pipeline.lisp` active plugin ownership gates, plugin deactivation/stop and kernel stop drain/cancel, disposed Context/Scope rejection; `src/kernel/plugin-manager.lisp` deactivation cleanup, service-unavailable marking, owned event-handler fiber cancellation, scope disposal, dependent guard, and stop integration; `src/kernel/services.lisp`/`typed-events.lisp` owner-lifecycle service/event gating | `t/kernel/r1-execution-model-tests.lisp` K3 section; `t/kernel/service-event-r3-tests.lisp` RFC-0004 deactivation cases; `t/kernel/lifecycle-fault-injection-tests.lisp` |
| K4 | Unbounded shutdown and hung cleanup | Bounded shutdown timeout across `kernel-stop`, plugin stop, scope disposal, and fiber drain in `src/kernel/kernel.lisp`, `src/kernel/plugin-manager.lisp`, `src/kernel/scopes.lisp`, `src/kernel/fiber.lisp` | `t/kernel/r1-execution-model-tests.lisp`, `t/kernel/plugin-manager-tests.lisp`, `t/kernel/lifecycle-fault-injection-tests.lisp` |
| K5 | Inconsistent governance entry points | Single optional `make-kernel :authorize` hook evaluated by `kernel-authorize` in `src/kernel/governance.lisp`, wired through plugin, scope, service, event, effect (`:effect/execute`), and catalog paths | `t/kernel/plugin-manager-tests.lisp` K5 section; `t/kernel/loader-tests.lisp` governance cases; `t/kernel/r1-execution-model-tests.lisp` effect governance case |
| K6 | Concurrent lifecycle mutation and silent fatal failures | Reentrant lifecycle serialization in `src/kernel/kernel.lisp`/`plugin-manager.lisp`; structured `kernel-failure` escalation and host `:on-failure` callback; `ailh-boot` wires the callback to controlled host shutdown with `:bootstrap/kernel-failure` diagnostics | `t/kernel/plugin-manager-tests.lisp` K6 section; `t/kernel/lifecycle-fault-injection-tests.lisp` fatal failure cases; `t/boot/bootstrap-tests.lisp` controlled-shutdown cases |
| K7 | Incomplete SHOULD-level Effect contracts | `src/kernel/effect-pipeline.lisp`, `effect-audit.lisp`, `effect-composition.lisp`: side-effect classification, validated retry policy, `effect-retry-eligible-p`, ordered sequential/parallel composition, bounded audit history/sink error retention | `t/kernel/r1-execution-model-tests.lisp` K7 section |
| K8 | Event/service edge-case semantics | `src/kernel/typed-events.lisp`: per-listener timeout (`event-handler-timeout`), lock-safe dispatch bookkeeping, pending async contexts; `src/kernel/services.lisp`: unregister impact report, `:check-dependents`/`:force`; `src/kernel/kernel-history.lisp` + `src/boot/event-contracts.lisp`: lifecycle runtime event publication and payload contracts | `t/kernel/service-event-r3-tests.lisp` K8 section; `t/kernel/events-tests.lisp` lifecycle dispatch/contracts |
| K9 | Insufficient bounded introspection | `src/kernel/kernel-history.lisp`, `introspection.lisp`: bounded kernel/supervisor history, cleanup failures, snapshot, and `describe-kernel` | `t/kernel/introspection-tests.lisp` K9 section |
| K10 | Tool execution outside the Kernel Effect pipeline | `src/tools/effect-integration.lisp`, `pipeline.lisp`, `executor.lisp`, `execution-context.lisp`, `plugin.lisp`: `:tool/execute` Effect handler, guarded pipeline before Effect submission, status-to-condition mapping, audit metadata, cancellation/timeout/denial mapping | `t/tools/tools-pipeline-tests.lisp` `tool-execution-routes-through-effect-pipeline-and-propagates-cancellation`; existing guarded-pipeline/security tests |
| K11 | Agent/LLM/orchestration/workflow/control execution bypassing Kernel Fibers/Context | `src/kernel/service-context.lisp` `context-kernel`; `src/agent/managed-execution.lisp`, `loop-steps.lisp`, `runtime-protocol.lisp`; `src/llm/gateway-context.lisp`, `client-support.lisp`, `client.lisp`, `gateway.lisp`, `gateway-api.lisp`; `src/orchestration/managed-execution.lisp`, `scheduler.lisp`, `coordination-*.lisp`, `subagent-*.lisp`; `src/workflow/support.lisp`, `workflow-version-run.lisp`; `src/control/host*.lisp`, `event-handlers.lisp` | `t/tools/tools-pipeline-tests.lisp` `agent-parallel-tool-calls-run-in-managed-fibers`; `t/llm/llm-retry-tests.lisp` `k11-model-request-bridges-kernel-context-and-managed-fiber`; existing agent/orchestration/workflow/control acceptance tests |
| K12 | Architectural drift and untracked compatibility decisions | This conformance matrix, ADR D55, and synchronized architecture/developer/roadmap/acceptance documentation; export budget update in `t/architecture/system-boundary-tests.lisp` and constructor allowlist update in `t/architecture/all-plugin-compliance-tests.lisp` | `./scripts/check-docs.sh`, documentation/compliance tests |

## Upper-layer adoption details

### Tool execution effect pilot (K10)

`make-tool-executor :effect-pipeline` (and the core tools plugin activation)
registers one `:tool/execute` handler owned by the active plugin/scope. The
existing guarded tool pipeline still runs argument validation, guards,
permissions, approvals, sandbox policy, and event emission before the handler
is invoked. The handler submission carries tool-id/tool-call-id/definition/
permission/execution-context metadata and a Scope derived from the execution
context so the Effect pipeline can audit, cancel, and drain invocations.

Outcome mapping preserves existing tool error contracts:

- `:succeeded` returns the handler value;
- `:failed` re-signals the captured condition;
- `:cancelled` signals `tool-execution-cancelled`;
- `:timed-out` signals `tool-timeout-error`;
- `:denied`/`:unauthorized` signal `tool-guard-denied` with guard
  `:effect-pipeline`;
- missing handlers or unexpected outcomes signal `invalid-tool-pipeline`.

Tool definitions marked side-effect-free map to `:pure` Effects; others map to
`:external`. Tool execution handlers disable automatic retry so existing tool
retry/approval policy remains authoritative. Standalone executors built without
`:effect-pipeline` keep their previous direct-call behavior.

### Model execution effect boundary

Model Effects are registered by `:core/model-gateway` during plugin
activation and unregistered on stop/unload. Handlers execute through the
Kernel Effect pipeline's policy, authorization, cancellation, deadline, and
Effect budget checks, enforce provider access policy, propagate the executing
Context/deadline/cancellation token into gateway calls, and record audit
metadata. Submission helpers map Effect statuses to structured LLM conditions
(`effect-denied`, `effect-unauthorized`, `unknown-effect-handler`,
`model-request-cancelled`, `provider-timeout-error`) and never bypass the
pipeline.

### Managed Fiber/Context migration (K11)

`context-kernel` resolves the Kernel associated with a Context through the
Context service registry. It gives tools, agents, LLM requests, orchestration,
workflow, and control a single public bridge to `kernel-fiber-supervisor`
without adding a dependency from the Kernel to those layers.

- **Agent:** model calls and parallel tool batches run in managed Fibers that
  inherit Context, Scope, cancellation tokens, and telemetry; `agent-cancelled`
  maps Fiber cancellation while preserving multi-value results.
- **LLM:** `model-request-context` carries an optional `kernel-context`;
  `call-with-model-request-fiber` executes gateway requests in a managed Fiber
  when threading is available and otherwise preserves the direct path.
  Explicit telemetry/current telemetry takes precedence over the Kernel
  fallback so span correlation is unchanged.
- **Orchestration:** scheduler waves, coordination/debate callbacks, and
  managed subagents run in managed Fibers with explicit Scope/Context and
  cancellation propagation. Subagent child contexts and scoped registries
  explicitly escape the transient Fiber resource owner (`*current-resource-owner*`
  bound to `nil`) because they outlive the spawning Fiber.
- **Workflow:** parallel workflow activities use managed Fibers with ordered
  result collection.
- **Control host:** agent runs use managed Fibers; event handlers resolve the
  active run from the current dynamic binding or the host's active-run table
  because dynamic bindings do not cross Fiber threads.

Cancellation compatibility is intentional: platform `cancellation-token`
instances establish parent/child links, while existing function-based
cancellation tokens retain their original semantics. Gateway pre-cancellation
checks apply to `:complete` calls; streaming keeps the established
`llm-stream-cancelled` behavior raised when the stream is consumed.

## Validation gates

Run the focused suites and quality gates applicable to the change:

```sh
./scripts/run-tests.sh
./scripts/check-docs.sh
./scripts/contract-matrix.sh --check
./scripts/check-all-plugin-boundaries.sh
./scripts/check-package-dependencies.sh
./scripts/check-acceptance.sh
```

`./scripts/check.sh` remains the full gate and must complete with zero compiler
warnings. The earlier unused-variable style warning in
`t/architecture/r0-baseline-tests.lisp` was fixed; keep the compilation gate
clean.

## Known limitations

- Managed Fiber execution requires platform threading support. On platforms
  without threading, agent/orchestration/workflow/control paths fall back to
  direct or sequential execution while preserving results and error contracts.
- K10 routes tool execution through the Effect pipeline as a pilot; legacy
  standalone executors without an Effect pipeline remain supported for
  embedding and compatibility tests. Model calls follow the same pattern:
  `:core/model-gateway` registers `:model/complete` and `:model/stream-open`
  handlers and Agent Runtime/MCP sampling submit model Effects (no direct
  gateway/provider calls).
- K11 migrates the main model/tool/orchestration/workflow/control execution
  seams. RFC-0007/0009 Run Manager, Agent Runtime/Context and RFC-0010
  domain modules are implemented separately in M37; remaining RFC-0006 model
  lifecycle event/usage persistence and RFC-0011 orchestration domain scope
  (concrete provider features, complete orchestration domain, etc.) remain
  tracked in the roadmap.
