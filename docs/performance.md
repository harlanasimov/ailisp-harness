# Performance and Stability Baseline

This document describes the deterministic synthetic benchmark, its structural invariants and digests, the coverage gate used alongside it, and how to interpret timing values. It is aligned with the current implementation (Harness `0.6.0`).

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

`WORKLOAD_CYCLES` is `max(10, ITERATIONS)`, so the extended workloads always run at least 10 cycles. Startup timing performs one untimed warm-up host activation/shutdown before measuring steady-state cycles so ASDF system loading is not mixed into the startup baseline. `./scripts/check.sh` runs `./scripts/bench.sh >/dev/null` as a required gate; it fails if the script exits non-zero because an invariant or digest check failed.

The benchmark prints one Lisp plist (readable with `read`/`with-standard-io-syntax`) to stdout. It makes no external network or model calls and cleans up its temporary workspace/session directories with `unwind-protect`. A committed sample output from the reference environment is in [performance-baseline.sexp](./performance-baseline.sexp).

## 2. Output fields

| Key | Meaning |
| --- | --- |
| `:benchmark`, `:version` | Fixed tag `:ailh` and Harness version (`0.6.0`). |
| `:turns` | Synthetic `TURNS` value. |
| `:events` | Event count in the generated synthetic session log (`turns * 13`). |
| `:iterations` | Requested `ITERATIONS` value. |
| `:projection-iterations` | Sum of message counts returned by `project-session-log` across repeated projections. |
| `:search-matches` | Sum of `session-log-search` matches across repeated searches for `"synthetic turn"`. |
| `:fixture-encoded-bytes` | Canonical printed size of one encoded session fixture. |
| `:digest` | FNV-1a-64 digest of the synthetic projection invariants (see below). |
| `:workload-cycles` | `max(10, ITERATIONS)` cycles used by extended workloads. |
| `:plugin-tree-cycles`, `:plugin-tree-rows`, `:plugin-tree-active-rows`, `:plugin-tree-lookups`, `:plugin-tree-digest` | Profile/plugin-tree composition cycle count, effective row counts, row lookup count, and digest over row ids, plugins, and service bindings. |
| `:startup-cycles`, `:startup-plugins`, `:startup-services`, `:startup-digest` | Steady-state bootstrap-host activation/shutdown cycle count, active plugin count, resolved service provider count, and digest over sorted plugin/service ids. |
| `:service-lookup-cycles`, `:service-lookup-count`, `:service-lookup-digest` | Scoped service lookup workload cycle count, total resolve calls, and digest over lookup/factory/restore/replacement invariants. |
| `:prompt-assembly-iterations`, `:prompt-assembly-text-bytes`, `:prompt-assembly-digest` | Prompt snapshot rendering iteration count, rendered text size, and deterministic snapshot digest. |
| `:agent-loop-cycles`, `:agent-loop-turns`, `:agent-loop-messages`, `:agent-loop-digest` | Agent-loop workload cycle count, first-run turn/message counts, and digest over ordered run summaries. |
| `:runtime-assembly-cycles`, `:runtime-tool-count` | Profile-composed runtime assembly cycle count and constant registered built-in tool count observed in every cycle. |
| `:persistence-cycles`, `:persistence-messages`, `:persistence-digest` | File-backed session persistence/reopen cycle count, total reopened message count, and deterministic digest. |
| `:telemetry-trace-bytes`, `:telemetry-metric-bytes`, `:telemetry-digest` | Sizes of the last encoded OTLP trace/metric payloads and deterministic digest over both. |
| `:timings-ms` | Plist of informational millisecond timings: `:projection`, `:tool-usage`, `:token-usage`, `:search`, `:fixture`, `:plugin-tree`, `:startup`, `:service-lookup`, `:prompt-assembly`, `:agent-loop` (total create+run), `:agent-create`, `:agent-run`, `:runtime-assembly`, `:persistence`, `:telemetry`. |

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

- **Agent loop:** a deterministic in-process `benchmark-provider` alternates a `:read` tool call on `bench.txt` with a final `"benchmark complete"` response. It loads one profile-composed runtime from a `:core-base` profile with `:core/builtin-tools` (`:auto-register-p t`), `:sandbox-mode :workspace-write`, `:approval-policy :never`, and an 8192-token `:core/context-budgets` row; each cycle creates an agent (`:max-turns 4`), runs it, projects the session log, and asserts `:stop-reason :completed`, final message `"benchmark complete"`, positive turns, and positive projected message count. Creation time (`:agent-create`) is measured separately from run time (`:agent-run`) inside the total `:agent-loop` timing. The digest is FNV-1a-64 over the ordered run summaries.
- **Runtime assembly and teardown:** each cycle composes and loads the same profile-composed plugin runtime (starting its plugin tree), records `(length (tool-registry-ids ...))`, closes it twice (idempotent close), asserts `runtime-closed-p`, and shuts down the bootstrap host. The invariant requires a positive, identical tool count across all cycles; the current built-in catalog registers 25 tools.
- **Session persistence and reopen:** uses a file-backed session backend. Each cycle writes a session with four events (`turn-start`, user message, assistant message, `turn-end`), flushes and closes it, reopens it read-only, projects messages (without trace), and asserts log length `4` and projected message count `2`. The digest covers session count and reopened message counts.
- **Plugin-tree resolution:** composes the shipped `:headless` bootstrap profile and effective core plugin tree each cycle, checks `rows`/`effective` parity, resolves every row via `bootstrap-plugin-tree-find-row`, and hashes effective row ids, plugin ids, and service bindings.
- **Startup:** after one warm-up activation, creates a bootstrap host from the effective plugin tree, activates and starts all active rows, verifies `bootstrap-host-health` and plugin/service-provider composition invariants, and shuts down in reverse dependency order each cycle. The digest covers sorted plugin/service ids; plugin and provider counts must match the warm-up.
- **Scoped service lookup:** builds a root scoped service registry with 32 value services plus a singleton factory, adds a scoped override on a child scope, repeatedly resolves the effective services through the child overlay, and checks singleton factory reuse. After timing, it disposes the child scope to verify parent restoration and parent replacement visibility through the detached overlay (no stale effective-definition cache).
- **Prompt assembly hot path:** renders a 25-section prompt snapshot (24 static sections plus one dynamic context resolver) repeatedly, verifies deterministic digest/order/text size, and exercises linear-time section merging/rendering introduced for agent request preparation.
- **OTLP telemetry derivation:** builds an OTLP exporter with endpoint `http://127.0.0.1:1/v1/logs` and a deterministic timestamp function, repeatedly encodes trace and metric JSON payloads, and verifies payload sizes are positive and the final repeated payload matches the last loop payload byte-for-byte. This workload only derives JSON payloads; it does not perform a network export.

## 5. Invariants and determinism

Pass/fail gates assert:

- synthetic log rebuild produces the same projection digest;
- agent-loop runs complete with expected final message, stop reason, and positive turn/message counts;
- runtime close is idempotent and tool count is constant and positive;
- reopened file sessions preserve event/message counts;
- plugin-tree composition resolves a positive constant row/active-row count with row/plugin/binding digests stable across cycles;
- bootstrap host startup completes healthy with constant positive plugin/service-provider counts across all cycles;
- scoped service lookup returns expected overrides/parent values, reuses the singleton factory cache, restores parent lookup on scope disposal, and observes parent replacement through detached overlays;
- prompt snapshot rendering produces a deterministic digest and positive text size across iterations;
- repeated OTLP payload derivation is byte-identical and non-empty.

The digest algorithm is FNV-1a-64 over canonical `prin1` output using `*print-readably* t`, `*print-pretty* nil`, `*print-circle* nil`, and the `:keyword` package. It is intended for regression detection within this codebase, not as a cryptographic hash or cross-language protocol.

## 6. Example reference baseline

Reference run in the development environment used for this revision (macOS arm64, SBCL `2.6.11`, Harness `0.6.0`, default `TURNS=40`, `ITERATIONS=2`):

| Field | Value |
| --- | --- |
| `:turns` / `:events` | `40` / `520` |
| `:iterations` / `:workload-cycles` | `2` / `10` |
| `:projection-iterations` / `:search-matches` | `240` / `480` |
| `:fixture-encoded-bytes` | `110400` |
| `:digest` | `"0DB73A04F5C2BD82"` |
| `:plugin-tree-cycles` / `:plugin-tree-rows` / `:plugin-tree-active-rows` / `:plugin-tree-lookups` | `10` / `36` / `36` / `360` |
| `:plugin-tree-digest` | `"AF126A13F3166ABB"` |
| `:startup-cycles` / `:startup-plugins` / `:startup-services` | `10` / `36` / `49` |
| `:startup-digest` | `"D6449460F4D85506"` |
| `:service-lookup-cycles` / `:service-lookup-count` / `:service-lookup-digest` | `10` / `3200` / `"50CB624417EC1B25"` |
| `:prompt-assembly-iterations` / `:prompt-assembly-text-bytes` / `:prompt-assembly-digest` | `200` / `674` / `"FD368D6039BEA6B4"` |
| `:agent-loop-cycles` / `:agent-loop-turns` / `:agent-loop-messages` | `10` / `2` / `5` |
| `:agent-loop-digest` | `"A515C1E4444D7444"` |
| `:runtime-assembly-cycles` / `:runtime-tool-count` | `10` / `25` |
| `:persistence-cycles` / `:persistence-messages` / `:persistence-digest` | `10` / `20` / `"1443A6B0261F2B9D"` |
| `:telemetry-trace-bytes` / `:telemetry-metric-bytes` / `:telemetry-digest` | `78437` / `2976` / `"33995E77EBB713D7"` |

Example informational timings from the reference run (milliseconds; values vary with load, CPU, SBCL version, GC, and filesystem): projection `6.51`, tool-usage `0.16`, token-usage `0.14`, search `7.19`, fixture `5.06`, plugin-tree `159.28`, startup `466.42`, service-lookup `2.39`, prompt-assembly `26.12`, agent-loop `200.84` (agent-create `29.02`, agent-run `171.82`), runtime-assembly `564.56`, persistence `39.99`, telemetry `43.67`. The committed sample plist is [performance-baseline.sexp](./performance-baseline.sexp).

## 7. Coverage and release gates

- `./scripts/check-coverage.sh` runs the FiveAM suite under SBCL `sb-cover`, writes `coverage/lcov.info` and `coverage/summary.txt`, and enforces a configurable minimum (`AILISP_HARNESS_COVERAGE_MIN`, default `40%`). It counts only project source files under the instrumented `src/` subsystems, excluding dependencies and tests. The latest full gate recorded `66.7%` line coverage (threshold floor `40%`); treat coverage as a regression floor rather than a target.
- `./scripts/check-release.sh` builds the reproducible source archive twice, compares its digest, and runs packaged/executable smoke checks; it is separate from performance timing and does not assert wall-clock limits.
- `./scripts/check.sh` runs clean compilation, the FiveAM suite, Emacs checks, CLI smoke checks, documentation consistency, the benchmark, coverage, and release checks in sequence.

## 8. Caching strategy and regression policy

The benchmark covers four hot paths: startup, plugin-tree resolution, scoped service lookup, and agent hot paths (agent creation/run and prompt assembly).

- **Startup and plugin-tree resolution:** profile composition and effective plugin trees are fresh, immutable-by-construction values per composition/host; there is no cross-profile or global process cache, avoiding stale rows/service bindings after profile/patch changes. Startup reuses per-kernel service/definition caches owned by the kernel/scope and disposed with it. Core catalog and tree lookups remain bounded linear operations; the benchmark asserts row counts, row lookups, plugin/service-provider counts, and digests across cycles.
- **Scoped service lookup:** root registries read their local definition table directly. Child overlay registries (including scope overlays) cache effective definitions with a mutation generation: register/unregister/dispose/reset invalidations clear both singleton value caches and effective-definition caches for the registry and descendant registries, while detached overlays bypass the lookup cache and revalidate parent definitions. `:singleton` factory values are cached per definition and resolving registry; `:transient` services are not cached. Replacement/disposal/detached/override invalidation is covered by `t/kernel/performance-caching-tests.lisp` (suite `:ailh-performance-caching`).
- **Agent hot paths:** prompt section merging and snapshot rendering use linear list building; immutable prompt snapshots carry text/digest/notices, while dynamic sections (for example time-context, `cacheable-p nil`) are re-resolved per request rather than cached stale. Per-agent scoped registries/contexts copy only the base definitions needed for isolation; tool definitions and prompt sections are not shared mutable state, and provider/model calls, tool results, and agent runs are never cached. `:agent-create` and `:agent-run` timings separate assembly from loop execution, and prompt assembly is benchmarked independently.
- **Regression policy:** `./scripts/bench.sh` is the structural/digest gate (zero tolerance for invariant or digest drift within a code revision). Wall-clock timings are informational because single-sample times depend on machine/load; compare same-machine runs and the committed [performance-baseline.sexp](./performance-baseline.sexp) before/after changes, and add focused microbenchmarks/profiling if a workload shows a material regression. Startup warm-up excludes ASDF loading, and FiveAM coverage remains a separate floor (`>=40%`).

## 9. Interpretation and limits

- The provider and tools are deterministic in-process fakes/synthetic workloads; results do **not** measure real LLM latency, token throughput, network latency, market-data MCP performance, or real PDF/HTML processing costs.
- Timings are single-sample wall-clock values (`get-internal-real-time`), not distributions or percentiles; they include JIT/compilation warm-up differences depending on cache state and are not safe for absolute SLO claims.
- Structural/digest gates can pass while performance regresses; use repeated runs on the same machine to detect trends, and add targeted microbenchmarks or profiling when a regression is suspected.
- The telemetry workload derives payloads only; it does not exercise the HTTP transport or an OTLP collector.
- Workload sizes are intentionally bounded so `./scripts/bench.sh` stays fast in the default quality gate. Use explicit arguments (for example `./scripts/bench.sh 100 5`) for a larger synthetic run, then compare digests and timings against a same-machine baseline.

Related gates and docs: [architecture.md](./architecture.md), [acceptance.md](./acceptance.md), and [error-codes.md](./error-codes.md).
