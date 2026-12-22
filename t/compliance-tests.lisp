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

(defun %compliance-source-files ()
  (labels ((walk (directory)
             (append
              (uiop:directory-files directory "*.lisp")
              (mapcan (lambda (subdirectory)
                        (walk subdirectory))
                      (uiop:subdirectories directory)))))
    (walk (merge-pathnames "src/" (%compliance-root)))))

(defun %compliance-normalized-use-form (relative)
  (let* ((text (uiop:read-file-string (%compliance-file relative)))
         (position (search "(:use" text))
         (end (and position (position #\) text :start position))))
    (when end
      (remove-if (lambda (character)
                   (member character '(#\Space #\Tab #\Newline #\Return)))
                 (string-downcase (subseq text position (1+ end)))))))

(test production-source-has-no-ignore-errors
  (let ((offenders '()))
    (dolist (pathname (%compliance-source-files))
      (when (search "ignore-errors"
                    (string-downcase (uiop:read-file-string pathname)))
        (push (file-namestring pathname) offenders)))
    (is (null (sort offenders #'string<))
        "production source must use explicit error policies/restarts: ~{~A~^, ~}"
        offenders)))

(test test-and-script-packages-use-explicit-imports
  (dolist (relative '("t/package.lisp" "scripts/benchmark.lisp"))
    (is (string= "(:use#:cl)" (%compliance-normalized-use-form relative))
        "~A must use only CL and declare explicit imports" relative)))

(test exported-dynamic-specials-are-deliberate
  (let ((specials '()))
    (dolist (package (list-all-packages))
      (let ((name (package-name package)))
        (when (and (>= (length name) 5)
                   (string= "AILH-" (subseq name 0 5)))
          (do-external-symbols (symbol package)
            (let ((symbol-name (symbol-name symbol)))
              (when (and (> (length symbol-name) 2)
                         (char= (char symbol-name 0) #\*)
                         (char= (char symbol-name (1- (length symbol-name))) #\*))
                (push (format nil "~A::~A" name symbol-name) specials)))))))
    (is (equal '("AILH-CONTROL::*CONTROL-HOST*"
                 "AILH-CONTROL::*CONTROL-PLANE*"
                 "AILH-PLATFORM::*CURRENT-PLATFORM*"
                 "AILH-PLATFORM::*RUNTIME-ADAPTER*"
                 "AILH-TRANSPORT::*SOCKET-ADAPTER*")
               (sort specials #'string<))
        "exported dynamic specials must remain on the reviewed allowlist")))

(test orchestration-export-surface-excludes-internal-helpers
  (dolist (name '("COORDINATOR-BUDGET-FEEDBACK"
                  "AGENT-DESCRIPTOR-REGISTRY"
                  "DISCOVER-WORKFLOW-FILES"))
    (multiple-value-bind (symbol status) (find-symbol name :ailh-orchestration)
      (declare (ignore symbol))
      (is (or (null status) (eq status :internal))
          "~A must not be exported from ailh-orchestration" name))))

(test source-files-stay-within-size-bounds
  (dolist (pathname (%compliance-source-files))
    (let ((lines (count #\Newline (uiop:read-file-string pathname))))
      (is (<= lines 1000)
          "~A has ~D lines; split modules before exceeding 1000 lines"
          (file-namestring pathname) lines)))
  (dolist (pathname (%compliance-source-files))
    (when (string= (file-namestring pathname) "package.lisp")
      (let ((lines (count #\Newline (uiop:read-file-string pathname))))
        (is (<= lines 600)
            "~A has ~D lines; keep package definitions compact"
            (namestring pathname) lines)))))
