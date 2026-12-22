(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defun %architecture-metrics-script ()
  (namestring
   (merge-pathnames "scripts/architecture-metrics.sh"
                    (asdf:system-source-directory "ailh"))))

(defun %run-architecture-metrics (arguments)
  (sb-ext:with-timeout 30
    (multiple-value-bind (output error-output code)
        (uiop:run-program (cons (%architecture-metrics-script) arguments)
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (values code output error-output))))

(test architecture-metrics-report-is-reproducible
  (multiple-value-bind (code output error-output)
      (%run-architecture-metrics nil)
    (is (= 0 code))
    (is (search "Architecture metrics" output))
    (is (search "Packages:" output))
    (is (search "Package edges:" output))
    (is (search "Cycles: none" output))
    (is (search "Total exported symbols:" output))
    (is (search "Exports by package" output))
    (is (search "Large-file hotspots" output))
    (is (string= "" error-output))
    (multiple-value-bind (repeat-code repeat-output repeat-error)
        (%run-architecture-metrics nil)
      (is (= 0 repeat-code))
      (is (string= output repeat-output))
      (is (string= "" repeat-error)))))

(test architecture-metrics-script-usage
  (multiple-value-bind (code output error-output)
      (%run-architecture-metrics '("--help"))
    (is (= 0 code))
    (is (search "Usage: scripts/architecture-metrics.sh" output))
    (is (string= "" error-output)))
  (multiple-value-bind (code output error-output)
      (%run-architecture-metrics '("--bogus"))
    (declare (ignore output))
    (is (= 2 code))
    (is (search "unknown argument" error-output))))
