# Release Notes

## 0.1.0 — M18: Observability, quality gates, and distribution hardening

### Highlights

- Runtime version/release metadata (`lisp-harness-version-string`,
  `lisp-harness-runtime-info`) plus root `VERSION` (`0.1.0`) and CLI version
  release suffix.
- Control-host and CLI session inspection: `:session/projection`,
  `:session/search`, `:errors`, `:inspect/error-codes`, `:diagnostics/report`;
  CLI `sessions projection`, `sessions search`, `errors`, `diagnostics report`.
- Structured error-code reference and documentation ([error-codes.md](error-codes.md)).
- Optional OTLP/HTTP JSON log exporter in a separate `lisp-harness/observability`
  system and CLI `export otlp` ([observability.md](observability.md)).
- Deterministic session/recorded-provider fixture and `:lisp-harness.hardening`
  FiveAM suite (163 checks): byte-identical fixture refresh, recorded provider
  replay/rewind/partial faults, mock provider fault matrix, projections/search/
  diagnostics, OTLP payload/batching/headers/errors, CLI observability commands.
- Quality gates: deterministic benchmark (`scripts/bench.sh`, digest-verified
  synthetic workload), SBCL `sb-cover` LCOV coverage gate
  (`scripts/check-coverage.sh`), clean-compile warning gate, and full
  `scripts/check.sh` orchestration.
- Distribution: `scripts/build-executable.sh` (standalone SBCL executable with
  `cli-main` toplevel), `scripts/build-release.sh` (reproducible Git-visible
  source tarball + `BUILD-MANIFEST.sexp` + `.sha256`), and
  `scripts/check-release.sh` (two-build digest equality + packaged CLI and
  executable smoke tests).

### Verification

`./scripts/check.sh` passes with zero compiler warnings, 4288 FiveAM checks
(4286 passed, 2 opt-in live-provider skips), 6 Emacs ERT tests, CLI smoke checks,
deterministic benchmark, coverage gate (22695/35720 lines, 63.5% at release
time), and reproducible release/executable smoke tests.

### Runtime and build requirements

- SBCL (tested 2.6.11) with bundled ASDF (tested 3.3.1) and `sb-cover`.
- Quicklisp/FiveAM for the test suite only (not required by the standalone
  executable).
- `curl` (default `/usr/bin/curl`) for concrete LLM providers, MCP HTTP, and the
  default OTLP HTTP transport.
- `git`, `shasum`/`sha256sum`, `gzip`, and preferably GNU `tar` (`gtar`) for
  reproducible release archives; `bsdtar` fallback is best-effort.
- Emacs optional for interface checks; `bash` for scripts.

### Building and packaging

```sh
./scripts/build-executable.sh /tmp/lisp-harness
/tmp/lisp-harness version
./scripts/build-release.sh dist
./scripts/check-release.sh
```

The standalone executable is platform/architecture-specific and unsigned.
Release archives contain source plus `VERSION`, `BUILD-MANIFEST.sexp`, scripts,
and ASDF systems; they exclude ignored build/coverage outputs.

### Known limitations (M18-specific)

- OTLP export is synchronous log-only JSON over HTTP (no spans, metrics,
  protobuf/gRPC, retries, or queue); session projections/search are unindexed
  linear views requiring a configured session backend/control host.
- Coverage is aggregate SBCL `sb-cover` line coverage of `src/`, not per-file/
  branch thresholds; benchmark timings are informational.
- Release archive reproducibility depends on GNU `tar`; no CI workflow is
  checked in, and quality gates run via `scripts/check.sh`.
- See `README.md` ("Current limitations") and `docs/architecture.md` for the
  full runtime limitations carried from M0–M17.
