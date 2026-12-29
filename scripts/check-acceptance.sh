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
qlot exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(let ((*standard-output* *error-output*)) (asdf:load-system "ailh-tests"))' \
  --eval '(ailh-tests:run-tests :ailh-acceptance)'
