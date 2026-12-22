#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output="${1:-$root/build/lisp-harness}"
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
export LISP_HARNESS_BUILD_OUTPUT="$output"
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval "(asdf:load-asd (truename \"$root/lisp-harness.asd\"))" \
  --eval '(let ((*standard-output* *error-output*)) (asdf:load-system "lisp-harness-cli"))' \
  --eval '(let ((output (uiop:getenv "LISP_HARNESS_BUILD_OUTPUT"))) (sb-ext:save-lisp-and-die output :toplevel (function lisp-harness.cli:cli-main) :executable t :purify t))'
chmod +x "$output"
printf '%s\n' "$output"
