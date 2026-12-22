#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v emacs >/dev/null 2>&1; then
  echo "Emacs not found; skipping Emacs interface checks."
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp emacs/ailisp-harness.el emacs/ailisp-harness-test.el "$tmp/"

EMACS_TEST_DIR="$tmp" emacs --batch -Q --eval '
(progn
  (setq load-prefer-newer t)
  (setq byte-compile-error-on-warn t)
  (let ((dir (getenv "EMACS_TEST_DIR")))
    (add-to-list (quote load-path) dir)
    (byte-compile-file (expand-file-name "ailisp-harness.el" dir))
    (byte-compile-file (expand-file-name "ailisp-harness-test.el" dir))
    (load (expand-file-name "ailisp-harness-test.el" dir))
    (ert-run-tests-batch-and-exit)))'
