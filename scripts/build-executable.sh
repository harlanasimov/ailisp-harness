#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output="${1:-$root/build/ailisp-harness}"
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
commit_id="${AILISP_HARNESS_GIT_COMMIT:-}"
if [ -z "$commit_id" ] && command -v git >/dev/null 2>&1; then
  commit_id="$(git -C "$root" describe --tags --always --dirty 2>/dev/null || true)"
fi
if [ -z "$commit_id" ] && [ -f "$root/BUILD-MANIFEST.sexp" ]; then
  commit_id="$(sed -n 's/.*:git-describe "\([^"]*\)".*/\1/p' "$root/BUILD-MANIFEST.sexp")"
  if [ -z "$commit_id" ]; then
    commit_id="$(sed -n 's/.*:git-commit "\([^"]*\)".*/\1/p' "$root/BUILD-MANIFEST.sexp")"
  fi
fi
if [ -z "$commit_id" ]; then
  commit_id="unknown"
fi
export AILISP_HARNESS_GIT_COMMIT="$commit_id"
export AILISP_HARNESS_BUILD_OUTPUT="$output"
qlot exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval "(asdf:load-asd (truename \"$root/ailh.asd\"))" \
  --eval '(let ((*standard-output* *error-output*)) (asdf:load-system "ailh-cli"))' \
  --eval '(let ((output (uiop:getenv "AILISP_HARNESS_BUILD_OUTPUT"))) (ailh-platform:save-runtime-image output :toplevel (function ailh-cli:cli-main) :executable t :purify t))'
chmod +x "$output"
printf '%s\n' "$output"
