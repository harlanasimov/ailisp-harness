#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec qlot exec "${SBCL:-sbcl}" --noinform --script scripts/contract-matrix.lisp "$@"
