# Observability

Lisp Harness keeps its durable session event log as the runtime source of
truth. M18 adds read-only inspection surfaces, a structured diagnostics report,
and an optional outbound OTLP/HTTP JSON exporter; M25.5 extends it with OTLP
traces and metrics derived from the same session event log; M31 adds an
in-process telemetry collector model with correlation context, spans, metrics,
logs, and an optional OTLP bridge for collected telemetry.

## Session projections and search

The control host exposes:

- `:session/projection` — durable session metadata, generation, event/message/
  trace counts, tool/token usage, compaction state, and optional projected
  `:messages`/`:trace` payloads. Message and trace keys are included only when
  `include-messages`/`include-trace` are true.
- `:session/search` — linear event scan returning matches of
  `(:sequence N :type TYPE :event ENCODED-EVENT)`, case-insensitive by default
  with an optional case-sensitive mode and bounded `:limit`.

CLI equivalents:

```sh
lisp-harness --profile profile.sexp sessions projection SESSION-ID
lisp-harness --profile profile.sexp sessions projection SESSION-ID --with-messages --with-trace
lisp-harness --profile profile.sexp sessions search SESSION-ID TEXT [--case-sensitive] [--limit N]
```

Projection and search require a profile/session backend that can open the
session; they do not mutate the log. Search is a linear scan with no index and
only covers one session at a time.

## Diagnostics report and error codes

`:diagnostics/report` (CLI `diagnostics report`) composes:

- runtime metadata (`lisp-harness-runtime-info`: implementation/version/release);
- the control protocol version;
- health `:ok` (no diagnostics/config issues);
- control host capabilities;
- diagnostics summary;
- the structured error-code reference (see [error-codes.md](error-codes.md)).

`:errors`/`:inspect/error-codes` and CLI `errors` return the same reference
without needing a control host roundtrip. The reference is immutable-on-read
(`control-error-code-reference` returns a fresh copy).

## OTLP/HTTP JSON export

`lisp-harness/observability` provides `<otlp-exporter>` and:

- `otlp-log-payload` — builds an OTLP `resourceLogs` JSON structure with
  resource attributes (service name/version), scope metadata, and log records
  whose body is the canonical event S-expression string and whose attributes
  include event type, sequence, and session/turn/step ids when present. Optional
  timestamps (`timeUnixNano`) can be supplied via `:timestamp-function`.
- `otlp-export-events` — batches event records up to the configured maximum and
  returns export summary data.
- `otlp-export-session-log` / `otlp-export-session-handle` — reads a durable
  session log/handle and exports it in bounded batches.

Configuration validates an absolute `http(s)` endpoint, explicit header alist,
positive timeout and maximum records, service/scope metadata, and a transport.
By default an injected `<http-transport>` is used; otherwise the exporter shells
out to curl. HTTP 2xx is required; transport/HTTP failures signal
`otlp-export-error` (with status and exported-record count where available).

CLI:

```sh
lisp-harness --profile profile.sexp export otlp SESSION-ID \
  --endpoint http://127.0.0.1:4318/v1/logs \
  --header "Authorization=Bearer $TOKEN" \
  --max-records 100
```

### OTLP traces, metrics, and telemetry summary (M25.5)

- `otlp-trace-payload` derives deterministic `resourceSpans` from session events:
  turn spans plus child model/tool step spans with trace/span/parent IDs, status,
  start/end timestamps (via `:timestamp-function` or sequence fallback), and
  token attributes from assistant-attempt responses.
- `otlp-metrics-payload` emits cumulative `resourceMetrics` sums for session
  events, completed turns/model steps, tool calls/errors, and prompt/completion/
  total tokens (aggregation temporality 2, monotonic).
- `session-telemetry-summary` returns counts/token totals without exporting.
- `otlp-export-traces`/`otlp-export-metrics` and session-handle helpers POST one
  JSON payload to `otlp-exporter-traces-endpoint`/`metrics-endpoint`; endpoints
  derive from the logs endpoint when it ends in `/v1/logs` (`/v1/traces`,
  `/v1/metrics`) or default to appended `/v1/<signal>`, and can be explicitly
  configured/validated.

```sh
lisp-harness --profile profile.sexp export otlp SESSION-ID \
  --signal traces --endpoint http://127.0.0.1:4318/v1/logs
lisp-harness --profile profile.sexp export otlp SESSION-ID \
  --signal metrics --endpoint http://127.0.0.1:4318/v1/logs
```

Limitations: JSON over HTTP, synchronous with no retry/queue daemon, no
protobuf/gRPC, and no cross-session batching. Session-derived trace spans cover
turns and model/tool steps only; M31 generic collector spans capture agent/
model/tool/MCP/LSP/execution operations in-process and propagate trace/span/
correlation context (see below). Session-derived metric values summarize the
exported event list and use sequence-derived timestamps when no timestamp
function is supplied. Export is outbound; failures never alter the durable
session log.

## Generic telemetry collector and optional OTLP bridge (M31)

`lisp-harness/telemetry` provides the internal instrumentation model:

- `<telemetry-context>` carries trace, span, parent span, correlation, session,
  agent, run, task, runtime, and request IDs; `telemetry-context-child` creates
  child contexts preserving identity and linking parent spans, with optional
  overrides. `with-telemetry-context` binds the active context dynamically.
- `<telemetry-span>`, `<telemetry-metric>`, and `<telemetry-log>` are validated
  records with safe data plists. `call-with-telemetry-span`/`with-telemetry-span`
  record duration/status/errors and preserve multiple return values.
- `<telemetry-collector>` has bounded thread-safe span/metric/log buffers,
  drop counters, health, clear/flush/shutdown, and generic exporter methods
  (`initialize-telemetry-exporter`, `export-telemetry-spans/metrics/logs`,
  `telemetry-exporter-health`, `dispose-telemetry-exporter`). Collector flush is
  synchronous and exports current buffers without clearing them; callers can
  clear explicitly or shut down.
- Gateway request/attempt spans and token/cost/stream metrics are recorded via
  gateway middleware/accounting; agent run/turn/model-step/tool-step, tool
  execution, MCP/LSP request, and execution facade operations record spans and
  metrics. Parallel tool workers inherit the captured context/collector.

`lisp-harness/observability` keeps the existing session-log OTLP APIs and adds
an optional bridge:

- `<otlp-telemetry-exporter>` (`make-otlp-telemetry-exporter`) implements the
  generic exporter protocol over the shared HTTP transport.
- `otlp-telemetry-span-payload`, `otlp-telemetry-metrics-payload`, and
  `otlp-telemetry-logs-payload` convert collected span/metric/log data (or
  collector records) to OTLP/HTTP JSON; `otlp-export-collected-spans/metrics/
  logs` export via a configured `<otlp-exporter>`.
- Spans/metrics derive endpoints from the OTLP traces/metrics settings and logs
  derive `/v1/logs` from the base/logs endpoint; export failures surface as
  typed errors and are counted by the collector health/export summary.
- OTLP remains optional: no OTLP/protobuf/gRPC/background exporter dependency is
  added to `lisp-harness/telemetry`, model gateway, agents, tools, or providers.

## Deterministic replay and benchmark fixtures

- `tests/fixtures/m18-session.sexp` — committed deterministic session snapshot
  plus a recorded provider response, used by `:lisp-harness.hardening` to verify
  fixture load/replay/refresh byte identity and recorded-provider replay/rewind/
  exhaustion.
- `scripts/benchmark.lisp` — deterministic synthetic event worklog (turns × 13
  events) with projection/search/tool-usage/token-usage/fixture timings and an
  encoded digest; the digest of a second independently generated log is asserted
  equal. It also runs max(10, ITERATIONS) workload cycles each of agent loop
  (real built-in `read` tool), runtime assembly/idempotent close, file-backed
  session persistence/reopen, and deterministic OTLP trace/metric derivation,
  gating on structural invariants and deterministic digests rather than
  wall-clock thresholds. Run `./scripts/bench.sh [TURNS [ITERATIONS]]`
  (defaults 40 and 2); see [performance.md](./performance.md) for workload
  details and the recorded baseline.
- `tests/product-acceptance-tests.lisp` (`:lisp-harness.acceptance`, 66 checks)
  — offline E2E acceptance using a real CLI subprocess, local HTTP
  OpenAI-compatible SSE provider, built-in tools, durable session
  resume/export/projection/diagnostics, interactive approval/`bash`, MCP stdio
  profile loop, and OTLP HTTP traces/metrics. Run
  `./scripts/check-acceptance.sh` or the full suite; see
  [acceptance.md](./acceptance.md).
- Optional live acceptance (`./scripts/check-live-acceptance.sh` with
  `profiles/live-acceptance-*.sexp.example` and `scripts/live-acceptance-verify.lisp`)
  is never part of `check.sh`; it validates profiles and prints a token/cost
  warning, requires `LISP_HARNESS_LIVE_E2E=1` plus provider key/profile, skips
  cleanly otherwise, and verifies successful MCP tool results and persisted
  session events. Optional user-configured token prices produce a local
  `ESTIMATED_COST` summary from session token usage (not a provider invoice).
  Deterministic tests live in `:lisp-harness.live-acceptance` (95 checks).
- Optional market-data MCP health (`./scripts/check-market-mcp.sh` with
  `profiles/market-mcp.sexp.example`) starts only configured MCP servers, needs
  no provider key/LLM call, reports MCP readiness/tool filtering, and optionally
  probes one tool through the guarded pipeline. Deterministic tests live in
  `:lisp-harness.market-mcp` (88 checks).

## Coverage and release gates

- `./scripts/check-coverage.sh` instruments systems with SBCL `sb-cover`, runs
  the full FiveAM suite, writes `coverage/lcov.info`, and enforces aggregate
  `src/` line coverage (default minimum 40%; override with
  `LISP_HARNESS_COVERAGE_MIN`).
- `./scripts/check-release.sh` checks reproducible source-archive digests and
  smoke-tests both the extracted CLI and the standalone executable built by
  `./scripts/build-executable.sh`.
- `./scripts/check-acceptance.sh` runs the focused product acceptance suite
  (`:lisp-harness.acceptance`, included in the full FiveAM suite as well).
- `./scripts/check.sh` runs all gates (clean compile, tests including
  acceptance, Emacs, CLI smoke, benchmark/stability, coverage, release).
