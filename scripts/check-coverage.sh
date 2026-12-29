#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
runtime_tmp="${TMPDIR:-/tmp}/ailisp-harness-test-runtime-$$"
cache_root="$(pwd)/build/xdg-cache"
mkdir -p "$runtime_tmp" "$cache_root"
rm -rf "$cache_root/ailisp-harness"
trap 'rm -rf "$runtime_tmp" "$cache_root/ailisp-harness"' EXIT
export XDG_CONFIG_HOME="$runtime_tmp/config"
export XDG_DATA_HOME="$runtime_tmp/data"
export XDG_STATE_HOME="$runtime_tmp/state"
export XDG_CACHE_HOME="$cache_root"
minimum="${AILISP_HARNESS_COVERAGE_MIN:-40}"
rm -f coverage/lcov.info coverage/summary.txt
qlot exec sbcl --noinform --non-interactive --load scripts/coverage-run.lisp >/tmp/ailisp-harness-coverage-tests.out 2>/tmp/ailisp-harness-coverage-tests.err || {
  cat /tmp/ailisp-harness-coverage-tests.out >&2
  cat /tmp/ailisp-harness-coverage-tests.err >&2
  exit 1
}
tail -8 /tmp/ailisp-harness-coverage-tests.out
[ -s coverage/lcov.info ] || { echo "ERROR: coverage/lcov.info was not generated." >&2; exit 1; }
# Only count project source files (skip dependencies and tests).
awk -v minimum="$minimum" '
  /^SF:/ {
    file = substr($0, 4)
    active = (file ~ /\/src\/(kernel|tools|llm|content|security|execution|builtins|agent|persistence|session|workspace|task|context|orchestration|control|providers|integrations|observability|cli)\//)
  }
  active && /^LF:/ { lf += substr($0, 4) }
  active && /^LH:/ { lh += substr($0, 4) }
  END {
    if (lf == 0) { print "ERROR: no instrumented source lines found." > "/dev/stderr"; exit 2 }
    pct = 100.0 * lh / lf
    printf "Coverage gate: %d/%d lines covered (%.1f%%; minimum %.1f%%)\n", lh, lf, pct, minimum
    if (pct + 0.000001 < minimum) {
      printf "ERROR: coverage %.1f%% is below minimum %.1f%%\n", pct, minimum > "/dev/stderr"
      exit 1
    }
  }
' coverage/lcov.info | tee coverage/summary.txt
