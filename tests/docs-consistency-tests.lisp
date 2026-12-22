(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.docs)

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

(defun dc-document (language-switch heading code architecture-link)
  (format nil "# Title~%~%~A~%~%See [Architecture](~A) and [site](https://example.com).~%~%~A~%~%```sh~%~A~%~%```~%"
          language-switch architecture-link heading code))

(defun dc-write-docs (directory english chinese)
  (pa-write-text (merge-pathnames "README.md" directory) english)
  (pa-write-text (merge-pathnames "README.zh.md" directory) chinese))

(defun dc-prepare-valid (directory)
  (pa-write-text (merge-pathnames "docs/architecture.md" directory)
                 "# Architecture~%")
  (dc-write-docs
   directory
   (dc-document "[Chinese](README.zh.md)" "## Section" "echo ok"
                "docs/architecture.md")
   (dc-document "[English](README.md)" "## Section" "echo ok"
                "docs/architecture.md")))

(test docs-consistency-script-passes-repository
  (multiple-value-bind (code output error-output)
      (dc-run nil)
    (is (= 0 code))
    (is (search "Documentation consistency check OK" output))
    (is (search "README.md <-> README.zh.md" output))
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

(test docs-consistency-script-passes-matching-minimal-pair
  (pa-with-temp-dir (directory)
    (dc-prepare-valid directory)
    (multiple-value-bind (code output error-output)
        (dc-run (list (namestring directory)))
      (is (= 0 code))
      (is (search "Documentation consistency check OK" output))
      (is (search "2 headings, 1 code blocks, 4 relative links checked"
                  output))
      (is (string= "" error-output)))))

(test docs-consistency-script-detects-structure-mismatch
  (pa-with-temp-dir (directory)
    (dc-prepare-valid directory)
    (dc-write-docs
     directory
     (dc-document "[Chinese](README.zh.md)" "## Section" "echo ok"
                  "docs/architecture.md")
     (dc-document "[English](README.md)" "### Section" "echo ok"
                  "docs/architecture.md"))
    (multiple-value-bind (code output error-output)
        (dc-run (list (namestring directory)))
      (declare (ignore output))
      (is (= 1 code))
      (is (search "heading #2 level mismatch" error-output))))
  (pa-with-temp-dir (directory)
    (dc-prepare-valid directory)
    (dc-write-docs
     directory
     (dc-document "[Chinese](README.zh.md)" "## Section" "echo ok"
                  "docs/architecture.md")
     (dc-document "[English](README.md)" "## Section" "echo other"
                  "docs/architecture.md"))
    (multiple-value-bind (code output error-output)
        (dc-run (list (namestring directory)))
      (declare (ignore output))
      (is (= 1 code))
      (is (search "code block #1 differs" error-output)))))

(test docs-consistency-script-detects-link-problems
  (pa-with-temp-dir (directory)
    (dc-prepare-valid directory)
    (dc-write-docs
     directory
     (dc-document "[Chinese](README.zh.md)" "## Section" "echo ok"
                  "docs/missing.md")
     (dc-document "[English](README.md)" "## Section" "echo ok"
                  "docs/missing.md"))
    (multiple-value-bind (code output error-output)
        (dc-run (list (namestring directory)))
      (declare (ignore output))
      (is (= 1 code))
      (is (search "broken relative link" error-output))))
  (pa-with-temp-dir (directory)
    (dc-prepare-valid directory)
    (pa-write-text (merge-pathnames "docs/other.md" directory)
                   "# Other~%")
    (dc-write-docs
     directory
     (dc-document "[Chinese](README.zh.md)" "## Section" "echo ok"
                  "docs/architecture.md")
     (dc-document "[English](README.md)" "## Section" "echo ok"
                  "docs/other.md"))
    (multiple-value-bind (code output error-output)
        (dc-run (list (namestring directory)))
      (declare (ignore output))
      (is (= 1 code))
      (is (search "link #2 target mismatch" error-output)))))
