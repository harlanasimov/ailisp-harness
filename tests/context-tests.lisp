(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.context)

(test context-set-and-get
  (let ((context (make-context)))
    (is (eq :value (context-set context :service :value)))
    (is (eq :value (context-get context :service)))
    (is (context-has-p context :service))))

(test context-get-returns-supplied-default
  (let ((context (make-context)))
    (is (eq :fallback (context-get context :missing :fallback)))
    (is (null (context-get context :missing nil)))))

(test context-get-signals-when-missing
  (let ((context (make-context)))
    (signals missing-context-entry (context-get context :missing))
    (handler-case
        (progn
          (context-get context :missing)
          (fail "Expected MISSING-CONTEXT-ENTRY to be signaled."))
      (missing-context-entry (condition)
        (is (eq :missing (missing-context-entry-key condition)))))))

(test context-remove
  (let ((context (make-context)))
    (context-set context :service 42)
    (is (context-remove context :service))
    (is (not (context-remove context :service)))
    (is (not (context-has-p context :service)))))

(test context-keys
  (let ((context (make-context)))
    (context-set context :a 1)
    (context-set context :b 2)
    (is (same-elements-p '(:a :b) (context-keys context)))))

(test context-rejects-invalid-keys
  (let ((context (make-context)))
    (signals type-error (context-set context nil :value))
    (signals type-error (context-get context "not-a-symbol"))))
