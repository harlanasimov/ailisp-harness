(in-package #:ailh-tests)

(in-suite :ailh-docs)

(defun dc-script ()
  (namestring (merge-pathnames "scripts/check-docs.sh" (pa-repo-root))))

(defun dc-run (arguments)
  (sb-ext:with-timeout 30
    (multiple-value-bind (output error-output code)
        (uiop:run-program (cons (dc-script) arguments)
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (values code output error-output))))

(defun dc-document (heading code architecture-link)
  (format nil "# Title~%~%~%See [Architecture](~A) and [site](https://example.com).~%~%~A~%~%```sh~%~A~%~%```~%"
          architecture-link heading code))

(defun dc-write-readme (directory content)
  (pa-write-text (merge-pathnames "README.md" directory) content))

(defun dc-prepare-valid (directory)
  (pa-write-text (merge-pathnames "docs/architecture.md" directory)
                 "# Architecture~%")
  (dc-write-readme directory
                   (dc-document "## Section" "echo ok" "docs/architecture.md")))

(test docs-consistency-script-passes-repository
  (multiple-value-bind (code output error-output)
      (dc-run nil)
    (is (= 0 code))
    (is (search "Documentation consistency check OK: README.md" output))
    (is (string= "" error-output))))

(test docs-consistency-script-usage
  (multiple-value-bind (code output error-output)
      (dc-run '("--help"))
    (is (= 0 code))
    (is (search "Usage: scripts/check-docs.sh" output))
    (is (string= "" error-output)))
  (multiple-value-bind (code output error-output)
      (dc-run '("--bogus"))
    (declare (ignore output))
    (is (= 2 code))
    (is (search "unknown argument" error-output)))
  (multiple-value-bind (code output error-output)
      (dc-run '("one" "two"))
    (declare (ignore output))
    (is (= 2 code))
    (is (search "at most one PROJECT_ROOT" error-output))))

(test docs-consistency-script-passes-minimal-readme
  (pa-with-temp-dir (directory)
    (dc-prepare-valid directory)
    (multiple-value-bind (code output error-output)
        (dc-run (list (namestring directory)))
      (is (= 0 code))
      (is (search "Documentation consistency check OK: README.md" output))
      (is (search "2 headings, 1 code blocks, 1 relative links checked"
                  output))
      (is (string= "" error-output)))))

(test docs-consistency-script-detects-unclosed-code-block
  (pa-with-temp-dir (directory)
    (dc-write-readme directory (format nil "# Title~%~%```sh~%echo ok~%"))
    (multiple-value-bind (code output error-output)
        (dc-run (list (namestring directory)))
      (declare (ignore output))
      (is (= 1 code))
      (is (search "unclosed fenced code block" error-output)))))

(test docs-consistency-script-detects-link-problems
  (pa-with-temp-dir (directory)
    (dc-prepare-valid directory)
    (dc-write-readme
     directory
     (dc-document "## Section" "echo ok" "docs/missing.md"))
    (multiple-value-bind (code output error-output)
        (dc-run (list (namestring directory)))
      (declare (ignore output))
      (is (= 1 code))
      (is (search "broken relative link" error-output)))))
