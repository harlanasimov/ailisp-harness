#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec "${SBCL:-sbcl}" --noinform --script scripts/all-plugin-boundary-check.lisp "$@"
