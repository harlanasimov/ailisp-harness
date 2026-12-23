(in-package #:ailh-tests)

(in-suite :ailh-execution-adapters-m25)

(defun r303-test-workspace ()
  (uiop:ensure-directory-pathname (uiop:getcwd)))

(test r303-run-code-adapter-validation-is-fail-closed
  (let* ((disabled-config (make-run-code-config :enabled-p nil))
         (disabled-adapter (make-run-code-adapter :config disabled-config))
         (enabled-adapter (make-run-code-adapter :config (make-run-code-config)))
         (limited-adapter
           (make-run-code-adapter
            :config (make-run-code-config :max-source-bytes 8)))
         (context (make-tool-execution-context))
         (workspace (r303-test-workspace)))
    (is (typep disabled-adapter 'run-code-adapter))
    (is (eq disabled-config (run-code-adapter-config disabled-adapter)))
    (signals code-execution-error
      (run-code-adapter-execute disabled-adapter context workspace workspace
                                '(:code "true" :language "shell")))
    (signals code-execution-error
      (run-code-adapter-execute enabled-adapter context workspace workspace
                                '(:code "true" :language "missing")))
    (signals code-execution-error
      (run-code-adapter-execute limited-adapter context workspace workspace
                                '(:code "0123456789" :language "shell")))
    (signals code-execution-error
      (run-code-adapter-execute enabled-adapter context workspace workspace
                                '(:code 42 :language "shell")))
    (is (typep (make-instance 'run-code-adapter :config disabled-config)
               'run-code-adapter))))
