(in-package #:lisp-harness.tests)

(def-suite :lisp-harness
  :description "Root test suite for lisp-harness.")

(def-suite :lisp-harness.context
  :in :lisp-harness
  :description "Context dependency-injection container tests.")

(def-suite :lisp-harness.kernel
  :in :lisp-harness
  :description "Plugin kernel registry and lifecycle tests.")

(def-suite :lisp-harness.example-plugin
  :in :lisp-harness
  :description "Example plugin tests.")

(defun same-elements-p (expected actual)
  "Return true when EXPECTED and ACTUAL contain the same elements."
  (and (null (set-difference expected actual))
       (null (set-difference actual expected))))

(defun run-tests (&optional (suite :lisp-harness))
  "Run SUITE, explain failures, and signal an error if any test fails.

Return true when all tests pass."
  (let ((result-list (fiveam:run suite)))
    (unless (fiveam:explain! result-list)
      (error "FiveAM suite ~S failed." suite))
    t))
