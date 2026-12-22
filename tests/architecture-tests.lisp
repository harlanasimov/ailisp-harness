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

(test shared-config-schema-system-boundaries
  (let ((config-deps (%direct-system-dependencies "lisp-harness/config"))
        (runtime-deps (%direct-system-dependencies "lisp-harness/runtime"))
        (provider-deps (%direct-system-dependencies "lisp-harness/providers"))
        (builtins-deps (%direct-system-dependencies "lisp-harness/builtins"))
        (execution-deps (%direct-system-dependencies "lisp-harness/execution"))
        (integrations-deps (%direct-system-dependencies "lisp-harness/integrations"))
        (management-deps (%direct-system-dependencies "lisp-harness/management"))
        (cli-deps (%direct-system-dependencies "lisp-harness/cli"))
        (attachment-deps (%direct-system-dependencies "lisp-harness/attachments")))
    (is (member "lisp-harness" config-deps :test #'string=))
    (dolist (forbidden '("lisp-harness/json" "lisp-harness/transport"
                         "lisp-harness/providers" "lisp-harness/runtime"
                         "lisp-harness/integrations" "lisp-harness/builtins"
                         "lisp-harness/execution" "lisp-harness/management"
                         "lisp-harness/cli"))
      (is (not (member forbidden config-deps :test #'string=))))
    (dolist (dependent (list runtime-deps provider-deps builtins-deps
                             execution-deps integrations-deps management-deps
                             cli-deps attachment-deps))
      (is (member "lisp-harness/config" dependent :test #'string=)))))
