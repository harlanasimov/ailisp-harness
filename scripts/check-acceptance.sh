#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "lisp-harness.asd"))' \
  --eval '(asdf:load-asd (truename "lisp-harness-tests.asd"))' \
  --eval '(let ((*standard-output* *error-output*)) (asdf:load-system "lisp-harness-tests"))' \
  --eval '(lisp-harness.tests:run-tests :lisp-harness.acceptance)'
