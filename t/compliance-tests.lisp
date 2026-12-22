(in-package #:ailh-tests)

(in-suite :ailh-compliance)

(defun %compliance-root ()
  (asdf:system-source-directory "ailh"))

(defun %compliance-file (relative)
  (merge-pathnames relative (%compliance-root)))

(defun %compliance-asd-files ()
  (sort (directory (merge-pathnames "ailh-*.asd" (%compliance-root)))
        #'string<
        :key #'file-namestring))

(test required-repository-documents-and-layout
  (dolist (relative '("README.md"
                      "README.zh.md"
                      "LICENSE"
                      "CHANGELOG.md"
                      "CONTRIBUTING.md"
                      "CODE_OF_CONDUCT.md"
                      ".editorconfig"
                      "docs/architecture.md"
                      "docs/developer-guide.md"
                      "docs/user-guide.md"))
    (is (probe-file (%compliance-file relative))
        "required repository file ~A is missing" relative))
  (is (probe-file (%compliance-file "t/package.lisp")))
  (is (probe-file (%compliance-file "t/suite.lisp")))
  (is (not (probe-file (%compliance-file "tests/package.lisp")))))

(test asdf-systems-declare-license-and-test-operation
  (let ((files (%compliance-asd-files)))
    (is (> (length files) 10))
    (dolist (path files)
      (let ((name (file-namestring path))
            (text (uiop:read-file-string path)))
        (is (search ":license \"AGPL-3.0-only\"" text)
            "~A must declare the AGPL-3.0-only license" name)
        (is (search "test-op" text)
            "~A must provide an ASDF test operation" name)
        (if (string= name "ailh-tests.asd")
            (progn
              (is (search ":pathname \"t\"" text)
                  "ailh-tests.asd must use the t/ test directory")
              (is (search "(test-op (operation component)" text)))
            (is (search "(test-op (test-op \"ailh-tests\"))" text)
                "~A must delegate test-op to ailh-tests" name))))))

(test license-and-changelog-content
  (let ((license (uiop:read-file-string (%compliance-file "LICENSE")))
        (changelog (uiop:read-file-string (%compliance-file "CHANGELOG.md"))))
    (is (search "GNU AFFERO GENERAL PUBLIC LICENSE" license))
    (is (search "Version 3, 19 November 2007" license))
    (is (search "AGPL-3.0-only" changelog))
    (is (search "## [0.2.0]" changelog))))
