#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(let ((*standard-output* *error-output*)) (asdf:load-system "ailh-tests"))' \
  --eval '(ailh.tests:run-tests :ailh.acceptance)'
