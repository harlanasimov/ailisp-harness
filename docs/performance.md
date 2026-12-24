# Performance and Stability Baseline

This document describes the deterministic synthetic benchmark, its structural invariants and digests, the coverage gate used alongside it, and how to interpret timing values. It is aligned with the current implementation (Harness `0.3.1`).

The benchmark primarily gates structural invariants and deterministic output; wall-clock timing is not an SLA. Compare results on the same machine, with the same commands and similar load, and distinguish behavioral changes from environmental noise.

## 1. Running the benchmark

```sh
./scripts/bench.sh
```

`scripts/bench.sh` prepares isolated XDG directories under the system temp directory, removes the local `build/xdg-cache/ailisp-harness` cache directory, and runs `sbcl --script scripts/benchmark.lisp "$@"`. The script accepts two optional numeric arguments:

| Argument | Default | Meaning |
| --- | --- | --- |
| `TURNS` | `40` | Number of synthetic session turns (13 events per turn -> `TURNS * 13` events). |
| `ITERATIONS` | `2` | Repetition count for projection/search/usage/fixture operations. |

`WORKLOAD_CYCLES` is `max(10, ITERATIONS)`, so the extended workloads always run at least 10 cycles. `./scripts/check.sh` runs `./scripts/bench.sh >/dev/null` as a required gate; it fails if the script exits non-zero because an invariant or digest check failed.

The benchmark prints one Lisp plist (readable with `read`/`with-standard-io-syntax`) to stdout. It makes no external network or model calls and cleans up its temporary workspace/session directories with `unwind-protect`.

## 2. Output fields

| Key | Meaning |
| --- | --- |
| `:benchmark`, `:version` | Fixed tag `:ailh` and Harness version (`0.3.1`). |
| `:turns` | Synthetic `TURNS` value. |
| `:events` | Event count in the generated synthetic session log (`turns * 13`). |
| `:iterations` | Requested `ITERATIONS` value. |
| `:projection-iterations` | Sum of message counts returned by `project-session-log` across repeated projections. |
| `:search-matches` | Sum of `session-log-search` matches across repeated searches for `"synthetic turn"`. |
| `:fixture-encoded-bytes` | Canonical printed size of one encoded session fixture. |
| `:digest` | FNV-1a-64 digest of the synthetic projection invariants (see below). |
| `:workload-cycles` | `max(10, ITERATIONS)` cycles used by extended workloads. |
| `:agent-loop-cycles`, `:agent-loop-turns`, `:agent-loop-messages`, `:agent-loop-digest` | Agent-loop workload cycle count, first-run turn/message counts, and digest over ordered run summaries. |
| `:runtime-assembly-cycles`, `:runtime-tool-count` | Runtime assembly cycle count and constant registered built-in tool count observed in every cycle. |
| `:persistence-cycles`, `:persistence-messages`, `:persistence-digest` | File-backed session persistence/reopen cycle count, total reopened message count, and deterministic digest. |
| `:telemetry-trace-bytes`, `:telemetry-metric-bytes`, `:telemetry-digest` | Sizes of the last encoded OTLP trace/metric payloads and deterministic digest over both. |
| `:timings-ms` | Plist of informational millisecond timings: `:projection`, `:tool-usage`, `:token-usage`, `:search`, `:fixture`, `:agent-loop`, `:runtime-assembly`, `:persistence`, `:telemetry`. |

Timing values are derived from `get-internal-real-time` and are not used by any pass/fail assertion.

## 3. Core synthetic session workload

`build-synthetic-log` creates a deterministic session log with 13 events per turn:

1. `turn-start`
2. user `message`
3. model `step-start`
4. `assistant-attempt-start`
5. `assistant-attempt-end` (deterministic empty assistant response, model `"benchmark-model"`, token usage prompt `16`, completion `4 + (turn mod 7)`)
6. assistant `message` with one tool call `benchmark-echo`
7. model `step-end`
8. tool `step-start`
9. `tool-call`
10. `tool-intent`
11. `tool-result` with observation `echo:<prompt>`
12. tool `step-end`
13. `turn-end`

`run-core-benchmark` measures repeated `project-session-log`, `session-log-tool-usage`, `session-log-token-usage`, and `session-log-search` operations, encodes one session fixture, and decodes it repeatedly. The projection digest is FNV-1a-64 over canonical printed data containing log length, tool usage, token usage, compaction count, and search match count. To catch deterministic drift, the benchmark constructs a second synthetic log of the same size and verifies its projection digest equals the first; a mismatch prints `Deterministic benchmark digest mismatch for N turns.` and exits with code `1`.

## 4. Extended stability workloads

Each workload runs `max(10, ITERATIONS)` cycles in a private temporary directory:

- **Agent loop:** a deterministic in-process `benchmark-provider` alternates a `:read` tool call on `bench.txt` with a final `"benchmark complete"` response. Each cycle creates a runtime with `:bundles '(:builtin-tools)`, `:sandbox-mode :workspace-write`, `:approval-policy :never`, `:context-window 8192`, creates an agent (`:max-turns 4`), runs it, projects the session log, and asserts `:stop-reason :completed`, final message `"benchmark complete"`, positive turns, and positive projected message count. The digest is FNV-1a-64 over the ordered run summaries.
- **Runtime assembly and teardown:** each cycle creates a runtime from the same config, records `(length (tool-registry-ids ...))`, closes it twice (idempotent close), and asserts `runtime-closed-p`. The invariant requires a positive, identical tool count across all cycles; the current built-in catalog registers 25 tools.
- **Session persistence and reopen:** uses a file-backed session backend. Each cycle writes a session with four events (`turn-start`, user message, assistant message, `turn-end`), flushes and closes it, reopens it read-only, projects messages (without trace), and asserts log length `4` and projected message count `2`. The digest covers session count and reopened message counts.
- **OTLP telemetry derivation:** builds an OTLP exporter with endpoint `http://127.0.0.1:1/v1/logs` and a deterministic timestamp function, repeatedly encodes trace and metric JSON payloads, and verifies payload sizes are positive and the final repeated payload matches the last loop payload byte-for-byte. This workload only derives JSON payloads; it does not perform a network export.

## 5. Invariants and determinism

Pass/fail gates assert:

- synthetic log rebuild produces the same projection digest;
- agent-loop runs complete with expected final message, stop reason, and positive turn/message counts;
- runtime close is idempotent and tool count is constant and positive;
- reopened file sessions preserve event/message counts;
- repeated OTLP payload derivation is byte-identical and non-empty.

The digest algorithm is FNV-1a-64 over canonical `prin1` output using `*print-readably* t`, `*print-pretty* nil`, `*print-circle* nil`, and the `:keyword` package. It is intended for regression detection within this codebase, not as a cryptographic hash or cross-language protocol.

## 6. Example reference baseline

Reference run in the development environment used for this revision (macOS arm64, SBCL `2.6.11`, Harness `0.3.1`, default `TURNS=40`, `ITERATIONS=2`):

| Field | Value |
| --- | --- |
| `:turns` / `:events` | `40` / `520` |
| `:iterations` / `:workload-cycles` | `2` / `10` |
| `:projection-iterations` / `:search-matches` | `240` / `480` |
| `:fixture-encoded-bytes` | `110400` |
| `:digest` | `"0DB73A04F5C2BD82"` |
| `:agent-loop-cycles` / `:agent-loop-turns` / `:agent-loop-messages` | `10` / `2` / `5` |
| `:agent-loop-digest` | `"A515C1E4444D7444"` |
| `:runtime-assembly-cycles` / `:runtime-tool-count` | `10` / `25` |
| `:persistence-cycles` / `:persistence-messages` / `:persistence-digest` | `10` / `20` / `"1443A6B0261F2B9D"` |
| `:telemetry-trace-bytes` / `:telemetry-metric-bytes` / `:telemetry-digest` | `78437` / `2976` / `"ED9CFC4C384B6FB7"` |

Example informational timings from the same run (milliseconds): projection `4.56`, tool-usage `0.11`, token-usage `0.11`, search `5.44`, fixture `3.22`, agent-loop `119.38`, runtime-assembly `14.32`, persistence `25.24`, telemetry `26.37`. Expect these values to vary with machine load, CPU architecture, SBCL version, GC activity, filesystem latency, and debug/compilation settings.

## 7. Coverage and release gates

- `./scripts/check-coverage.sh` runs the FiveAM suite under SBCL `sb-cover`, writes `coverage/lcov.info` and `coverage/summary.txt`, and enforces a configurable minimum (`AILISP_HARNESS_COVERAGE_MIN`, default `40%`). It counts only project source files under the instrumented `src/` subsystems, excluding dependencies and tests. The latest full gate recorded `66.9%` line coverage (threshold floor `40%`); treat coverage as a regression floor rather than a target.
- `./scripts/check-release.sh` builds the reproducible source archive twice, compares its digest, and runs packaged/executable smoke checks; it is separate from performance timing and does not assert wall-clock limits.
- `./scripts/check.sh` runs clean compilation, the FiveAM suite, Emacs checks, CLI smoke checks, documentation consistency, the benchmark, coverage, and release checks in sequence.

## 8. Interpretation and limits

- The provider and tools are deterministic in-process fakes/synthetic workloads; results do **not** measure real LLM latency, token throughput, network latency, market-data MCP performance, or real PDF/HTML processing costs.
- Timings are single-sample wall-clock values (`get-internal-real-time`), not distributions or percentiles; they include JIT/compilation warm-up differences depending on cache state and are not safe for absolute SLO claims.
- Structural/digest gates can pass while performance regresses; use repeated runs on the same machine to detect trends, and add targeted microbenchmarks or profiling when a regression is suspected.
- The telemetry workload derives payloads only; it does not exercise the HTTP transport or an OTLP collector.
- Workload sizes are intentionally bounded so `./scripts/bench.sh` stays fast in the default quality gate. Use explicit arguments (for example `./scripts/bench.sh 100 5`) for a larger synthetic run, then compare digests and timings against a same-machine baseline.

Related gates and docs: [architecture.md](./architecture.md), [acceptance.md](./acceptance.md), and [error-codes.md](./error-codes.md).
