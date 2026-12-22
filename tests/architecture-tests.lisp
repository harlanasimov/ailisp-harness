(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.architecture)

(defun %direct-system-dependencies (name)
  (mapcar (lambda (dependency)
            (cond
              ((stringp dependency) dependency)
              ((typep dependency 'asdf:system)
               (asdf:component-name dependency))
              (t (princ-to-string dependency))))
          (asdf:system-depends-on (asdf:find-system name))))

(test shared-ir-system-dependency-boundaries
  (let ((ir-deps (%direct-system-dependencies "lisp-harness/ir"))
        (tools-deps (%direct-system-dependencies "lisp-harness/tools"))
        (llm-deps (%direct-system-dependencies "lisp-harness/llm"))
        (provider-deps (%direct-system-dependencies "lisp-harness/providers")))
    (is (member "lisp-harness" ir-deps :test #'string=))
    (is (not (member "lisp-harness/tools" ir-deps :test #'string=)))
    (is (not (member "lisp-harness/llm" ir-deps :test #'string=)))
    (is (member "lisp-harness/ir" tools-deps :test #'string=))
    (is (member "lisp-harness/ir" llm-deps :test #'string=))
    (is (not (member "lisp-harness/tools" llm-deps :test #'string=)))
    (is (member "lisp-harness/ir" provider-deps :test #'string=))
    (is (not (member "lisp-harness/tools" provider-deps :test #'string=)))))

(test shared-ir-symbols-remain-compatible
  (dolist (name '("<TOOL-CALL>" "MAKE-TOOL-CALL" "TOOL-CALL-ID"
                  "<TOOL-PARAMETER>" "MAKE-TOOL-PARAMETER"
                  "<TOOL-DEFINITION>" "MAKE-TOOL-DEFINITION"
                  "TOOL-ERROR" "INVALID-TOOL-CALL" "INVALID-TOOL-PARAMETER"
                  "INVALID-TOOL-DEFINITION"))
    (let ((ir-symbol (find-symbol name :lisp-harness.ir))
          (tools-symbol (find-symbol name :lisp-harness.tools)))
      (is (symbolp ir-symbol))
      (is (eq ir-symbol tools-symbol)))))
