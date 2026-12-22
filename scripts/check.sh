#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

output="$(sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "lisp-harness.asd"))' \
  --eval '(asdf:load-asd (truename "lisp-harness-tests.asd"))' \
  --eval '(asdf:compile-system "lisp-harness-platform" :force t)' \
  --eval '(asdf:compile-system "lisp-harness" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-config" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-event-registry" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-json" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-transport" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-ir" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-security" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-execution-core" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-tools" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-llm" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-attachments" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-execution-adapters" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-agent" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-session" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-persistence" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-agent-lifecycle" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-orchestration" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-control" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-cli" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-providers" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-integrations" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-protocols" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-observability" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-builtins" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-runtime" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-management" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-plugin-example" :force t)' \
  --eval '(asdf:compile-system "lisp-harness-tests" :force t)' 2>&1)"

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

./scripts/lisp-harness version >/dev/null
./scripts/lisp-harness help >/dev/null
echo "CLI smoke checks passed."

./scripts/check-docs.sh

./scripts/bench.sh >/dev/null
echo "Benchmark/stability gate passed."

./scripts/check-coverage.sh
./scripts/check-release.sh
