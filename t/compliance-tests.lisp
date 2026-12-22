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

(defun %compliance-kebab-core-p (name)
  (and (plusp (length name))
       (every (lambda (char)
                (or (char<= #\A char #\Z)
                    (char<= #\0 char #\9)
                    (char= char #\-)))
              name)))

(defun %compliance-symbol-name-p (name)
  (let ((length (length name)))
    (or (%compliance-kebab-core-p name)
        (and (> length 1)
             (char= (char name 0) #\%)
             (%compliance-kebab-core-p (subseq name 1)))
        (and (> length 2)
             (or (and (char= (char name 0) #\*)
                      (char= (char name (1- length)) #\*))
                 (and (char= (char name 0) #\+)
                      (char= (char name (1- length)) #\+)))
             (%compliance-kebab-core-p (subseq name 1 (1- length)))))))

(test exported-symbol-names-follow-rfc-0000
  (let ((offenders '()))
    (dolist (package (list-all-packages))
      (let ((name (package-name package)))
        (when (and (>= (length name) 5)
                   (string= "AILH-" (subseq name 0 5))
                   (not (string= name "AILH-TESTS")))
          (do-external-symbols (symbol package)
            (unless (%compliance-symbol-name-p (symbol-name symbol))
              (push (format nil "~A::~A" name (symbol-name symbol)) offenders))))))
    (is (null (sort offenders #'string<))
        "non-kebab exported symbols: ~{~A~^, ~}" offenders)))
