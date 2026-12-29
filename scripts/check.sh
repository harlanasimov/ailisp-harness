#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Compile third-party qlot dependencies outside the zero-warning project gate.
qlot exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(progn (asdf:load-system "clingon") (asdf:load-system "fiveam"))' \
  >/dev/null 2>&1 || true

output="$(qlot exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(asdf:compile-system "ailh-platform" :force t)' \
  --eval '(asdf:compile-system "ailh-kernel" :force t)' \
  --eval '(asdf:compile-system "ailh-foundation" :force t)' \
  --eval '(asdf:compile-system "ailh-example" :force t)' \
  --eval '(asdf:compile-system "ailh-llm" :force t)' \
  --eval '(asdf:compile-system "ailh-llm-providers" :force t)' \
  --eval '(asdf:compile-system "ailh-content" :force t)' \
  --eval '(asdf:compile-system "ailh-security" :force t)' \
  --eval '(asdf:compile-system "ailh-identity" :force t)' \
  --eval '(asdf:compile-system "ailh-execution-core" :force t)' \
  --eval '(asdf:compile-system "ailh-tools" :force t)' \
  --eval '(asdf:compile-system "ailh-execution-adapters" :force t)' \
  --eval '(asdf:compile-system "ailh-builtins" :force t)' \
  --eval '(asdf:compile-system "ailh-agent-protocol" :force t)' \
  --eval '(asdf:compile-system "ailh-agent-codec" :force t)' \
  --eval '(asdf:compile-system "ailh-context" :force t)' \
  --eval '(asdf:compile-system "ailh-context-bridge" :force t)' \
  --eval '(asdf:compile-system "ailh-persistence" :force t)' \
  --eval '(asdf:compile-system "ailh-persistence-sql" :force t)' \
  --eval '(asdf:compile-system "ailh-persistence-sqlite" :force t)' \
  --eval '(asdf:compile-system "ailh-persistence-postgres" :force t)' \
  --eval '(asdf:compile-system "ailh-recovery" :force t)' \
  --eval '(asdf:compile-system "ailh-session" :force t)' \
  --eval '(asdf:compile-system "ailh-workspace" :force t)' \
  --eval '(asdf:compile-system "ailh-task" :force t)' \
  --eval '(asdf:compile-system "ailh-memory" :force t)' \
  --eval '(asdf:compile-system "ailh-dsl" :force t)' \
  --eval '(asdf:compile-system "ailh-agent-runtime" :force t)' \
  --eval '(asdf:compile-system "ailh-orchestration" :force t)' \
  --eval '(asdf:compile-system "ailh-orchestration-runtime-protocol" :force t)' \
  --eval '(asdf:compile-system "ailh-orchestration-runtime" :force t)' \
  --eval '(asdf:compile-system "ailh-skills" :force t)' \
  --eval '(asdf:compile-system "ailh-workflow" :force t)' \
  --eval '(asdf:compile-system "ailh-integrations" :force t)' \
  --eval '(asdf:compile-system "ailh-observability" :force t)' \
  --eval '(asdf:compile-system "ailh-services" :force t)' \
  --eval '(asdf:compile-system "ailh-management" :force t)' \
  --eval '(asdf:compile-system "ailh-control" :force t)' \
  --eval '(asdf:compile-system "ailh-application" :force t)' \
  --eval '(asdf:compile-system "ailh-services" :force t)' \
  --eval '(asdf:compile-system "ailh-protocols" :force t)' \
  --eval '(asdf:compile-system "ailh-cli" :force t)' \
  --eval '(asdf:compile-system "ailh-product" :force t)' \
  --eval '(asdf:compile-system "ailh-plugin-hello" :force t)' \
  --eval '(asdf:compile-system "ailh-tests" :force t)' 2>&1)"

if grep -Eqi 'warning' <<<"$output"; then
  echo "$output"
  echo "ERROR: compiler warnings detected." >&2
  exit 1
fi

echo "Clean compilation: no warnings."
./scripts/run-tests.sh

if command -v emacs >/dev/null 2>&1; then
  ./scripts/check-emacs.sh
else
  echo "Emacs not found; skipping Emacs interface checks."
fi

./scripts/ailisp-harness version >/dev/null
./scripts/ailisp-harness help >/dev/null
echo "CLI smoke checks passed."

./scripts/check-docs.sh
./scripts/contract-matrix.sh --check

./scripts/check-all-plugin-boundaries.sh
echo "All-Plugin boundary check passed."

./scripts/bench.sh >/dev/null
echo "Benchmark/stability gate passed."

./scripts/check-coverage.sh
./scripts/check-release.sh
