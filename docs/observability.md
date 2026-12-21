# Observability

Lisp Harness keeps its durable session event log as the runtime source of
truth. M18 adds read-only inspection surfaces, a structured diagnostics report,
and an optional outbound OTLP/HTTP JSON log exporter.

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

Limitations: log-only JSON over HTTP, synchronous with no retry/queue daemon,
no metrics/trace spans, no protobuf/gRPC, and no cross-session batching. Export
is outbound; failures never alter the durable session log.

## Deterministic replay and benchmark fixtures

- `tests/fixtures/m18-session.sexp` — committed deterministic session snapshot
  plus a recorded provider response, used by `:lisp-harness.hardening` to verify
  fixture load/replay/refresh byte identity and recorded-provider replay/rewind/
  exhaustion.
- `scripts/benchmark.lisp` — deterministic synthetic event worklog (turns × 13
  events) with projection/search/tool-usage/token-usage timings and an encoded
  digest; the digest of a second independently generated log is asserted equal.
  Run `./scripts/bench.sh [--turns N] [--iterations N] [--projection-iterations N]`.

## Coverage and release gates

- `./scripts/check-coverage.sh` instruments systems with SBCL `sb-cover`, runs
  the full FiveAM suite, writes `coverage/lcov.info`, and enforces aggregate
  `src/` line coverage (default minimum 40%; override with
  `LISP_HARNESS_COVERAGE_MIN`).
- `./scripts/check-release.sh` checks reproducible source-archive digests and
  smoke-tests both the extracted CLI and the standalone executable built by
  `./scripts/build-executable.sh`.
- `./scripts/check.sh` runs all gates (clean compile, tests, Emacs, CLI smoke,
  benchmark, coverage, release).
