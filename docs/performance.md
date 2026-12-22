# Performance and Stability Baseline

English | [中文概览](performance.zh.md)

This document defines the reproducible performance/stability baseline for the
first productization wrap-up. The benchmark is deterministic and records
informational timings while gating on structural invariants and digests, not
wall-clock thresholds.

## Command

```sh
./scripts/bench.sh                  # defaults: TURNS=40 ITERATIONS=2
./scripts/bench.sh 80 3             # larger synthetic log and repeat counts
```

`scripts/check.sh` runs the default benchmark as a mandatory gate. The workload
cycle count is `max(10, ITERATIONS)`; the synthetic log size is `TURNS` turns
(13 events per synthetic turn). The benchmark prints one plist with counts,
digests, and `:timings-ms`.

## Workloads

1. **Synthetic session log** — builds `TURNS` turns of user message, model
   step/attempt/response, tool call/intent/result, and turn boundaries (520
   events at 40 turns). Measures:
   - `projection`: full `project-session-log` repeated `ITERATIONS` times;
   - `tool-usage` / `token-usage`: usage aggregation;
   - `search`: linear `session-log-search` over the log;
   - `fixture`: session fixture encode/decode round trip.
2. **Agent loop** — assembles a runtime with the built-in tool bundle and a
   deterministic provider, then runs 10 independent agent runs (fresh session
   log per run) where the model calls the real `read` tool and finishes with a
   final answer. Asserts each run completes with a final message and a turn and
   message count.
3. **Runtime assembly** — creates and tears down 10 runtimes (built-in tools
   bundle) on fresh contexts, calls `runtime-close` twice to verify idempotent
   cleanup, and asserts the registered tool count stays constant and positive.
4. **Durable persistence** — creates 10 file-backed sessions, appends a valid
   four-event turn, flushes/closes, reopens each session read-only, checks event
   count and message projection, and computes a deterministic digest.
5. **Telemetry payloads** — derives deterministic OTLP traces and metrics from
   the synthetic log 10 times with a fixed timestamp function, verifies repeated
   encoding is byte-identical, and records payload sizes/digest.

## Stability invariants (gate)

The benchmark exits non-zero if any of these fail; they are independent of
machine speed:

- synthetic projection digest matches a second independently built log;
- agent loop: every run has `:completed`, the expected final message, positive
  turns/messages, and a deterministic summary digest;
- runtime assembly: constant positive tool count, closed runtime after teardown,
  double-close is safe;
- persistence: each session reopens with 4 events and 2 projected messages, and
  the combined digest is deterministic;
- telemetry: trace/metric payloads are deterministic and non-empty across
  repeated generation.

There is no wall-clock assertion, so slow CI machines do not create flaky
failures. Timings are for trend/baseline comparison only.

## Recorded baseline

Environment for the reference run:

- macOS arm64, SBCL 2.6.11, ASDF 3.3.1, repository at M25.5 productization plus
  M26–M35 architecture modernization.
- Command: `./scripts/bench.sh 40 2` (default), 10 workload cycles.

Deterministic values (identical across repeated runs):

| Field | Value |
| --- | --- |
| `:turns` / `:events` | 40 / 520 |
| `:digest` | `0DB73A04F5C2BD82` |
| `:fixture-encoded-bytes` | 110398 |
| `:agent-loop-cycles` / `:agent-loop-turns` / `:agent-loop-messages` | 10 / 2 / 5 |
| `:agent-loop-digest` | `A515C1E4444D7444` |
| `:runtime-tool-count` | 25 |
| `:persistence-cycles` / `:persistence-messages` | 10 / 20 |
| `:persistence-digest` | `1443A6B0261F2B9D` |
| `:telemetry-trace-bytes` / `:telemetry-metric-bytes` | 76831 / 2938 |
| `:telemetry-digest` | `61946E7DB21CE17D` |

Representative timings from repeated default runs (informational; first-run
JIT/load effects can raise the agent-loop time):

| Workload | Typical observed ms | Notes |
| --- | --- | --- |
| `projection` | ~3.6–4.4 | 240 projected messages across repeats |
| `tool-usage` | ~0.03 | aggregation only |
| `token-usage` | ~0.02 | aggregation only |
| `search` | ~5.2–5.4 | linear scan, 480 matches |
| `fixture` | ~3.2–3.4 | encode/decode of 110 KB fixture |
| `agent-loop` | ~28–30 steady state (~85 first run) | 10 full tool-calling agent runs |
| `runtime-assembly` | ~8.2–8.8 | 10 create/close cycles, 25 tools |
| `persistence` | ~47–52 | 10 file sessions append/flush/reopen |
| `telemetry` | ~21–22 | 10 trace+metric derivations/encodes |

These numbers are a local reference point, not an SLA. To compare a change,
run the same command on the same machine under similar load and inspect both
the deterministic fields (must be unchanged unless behavior intentionally
changed) and timings.

## Relationship to acceptance

The acceptance suite (`./scripts/check-acceptance.sh`, 66 checks) covers real
CLI subprocess, HTTP provider/SSE streaming, built-in tools, interactive
approval, durable session resume/export/projection/diagnostics, MCP stdio tool
loop, and OTLP HTTP traces/metrics. See [acceptance.md](./acceptance.md).

## Known limits

- No memory profiling or allocation metrics; no per-function CPU profile.
- No history database or automated timing-regression threshold; timings are
  informational.
- The benchmark uses an in-process deterministic fake provider for the agent
  loop, so it measures harness overhead rather than provider/network latency.
- Coverage remains the SBCL `sb-cover` aggregate gate described in
  [observability.md](./observability.md).
