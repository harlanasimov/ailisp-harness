#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output="${1:-$root/build/ailisp-harness}"
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
export LISP_HARNESS_BUILD_OUTPUT="$output"
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval "(asdf:load-asd (truename \"$root/ailh.asd\"))" \
  --eval '(let ((*standard-output* *error-output*)) (asdf:load-system "ailh-cli"))' \
  --eval '(let ((output (uiop:getenv "LISP_HARNESS_BUILD_OUTPUT"))) (ailh-platform:save-runtime-image output :toplevel (function ailh-cli:cli-main) :executable t :purify t))'
chmod +x "$output"
printf '%s\n' "$output"
