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
                      "LICENSE"
                      "CHANGELOG.md"
                      "CONTRIBUTING.md"
                      "CODE_OF_CONDUCT.md"
                      ".editorconfig"
                      "docs/architecture.md"
                      "docs/developer-guide.md"
                      "docs/future-module-map.md"
                      "docs/user-guide.md"))
    (is (probe-file (%compliance-file relative))
        "required repository file ~A is missing" relative))
  (is (probe-file (%compliance-file "t/package.lisp")))
  (is (probe-file (%compliance-file "t/suite.lisp")))
  (is (not (probe-file (%compliance-file "tests/package.lisp")))))

(test example-and-template-assets-are-organized-by-purpose
  (let ((root (%compliance-root)))
    (is (not (uiop:directory-exists-p (merge-pathnames "profiles/" root)))
        "safe profile templates belong under examples/profiles/")
    (is (not (uiop:directory-exists-p (merge-pathnames "plugins/" root)))
        "example plugins belong under examples/plugins/")
    (dolist (relative '("examples/README.md"
                        "examples/market-data-mcp/market-data-mcp-wrapper.sh.example"
                        "examples/plugins/hello/README.md"
                        "examples/plugins/hello/package.lisp"
                        "examples/plugins/hello/hello.lisp"
                        "examples/plugins/hello/plugin.sexp"
                        "examples/profiles/agent-runtime.sexp.example"
                        "examples/profiles/coding-agent.sexp.example"
                        "examples/profiles/development.sexp.example"
                        "examples/profiles/equity-research.sexp.example"
                        "examples/profiles/live-acceptance-deepseek.sexp.example"
                        "examples/profiles/live-acceptance-openai.sexp.example"
                        "examples/profiles/market-mcp.sexp.example"
                        "examples/profiles/minimal.sexp.example"
                        "examples/profiles/profile.sexp.example"
                        "examples/profiles/production.sexp.example"
                        "examples/profiles/research-agent.sexp.example"
                        "examples/skills/equity-research/instructions.md"
                        "examples/skills/equity-research/skill.sexp"
                        "templates/new-module/README.md"))
      (is (probe-file (%compliance-file relative))
          "example/template asset ~A is missing" relative))
    (let ((asd (uiop:read-file-string
                (%compliance-file "ailh-plugin-hello.asd"))))
      (is (search ":pathname \"examples/plugins/hello\"" asd)
          "example plugin ASDF pathname must live under examples/plugins/"))))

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
    (is (search "## [0.3.1]" changelog))))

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

(defparameter *compliance-test-modules*
  '(("support" . "support")
    ("kernel" . "kernel")
    ("foundation" . "foundation")
    ("llm" . "llm")
    ("content" . "content")
    ("security" . "security")
    ("execution" . "execution")
    ("tools" . "tools")
    ("builtins" . "builtins")
    ("agent" . "agent")
    ("agent/lifecycle" . "lifecycle")
    ("session" . "session")
    ("orchestration" . "orchestration")
    ("integrations" . "integrations")
    ("observability" . "observability")
    ("runtime" . "runtime")
    ("management" . "management")
    ("services" . "services")
    ("protocols" . "protocols")
    ("control" . "control")
    ("cli" . "cli")
    ("plugins" . "plugins")
    ("acceptance" . "acceptance")
    ("property" . "property")
    ("portability" . "portability")
    ("stress" . "stress")
    ("conformance" . "conformance")
    ("architecture" . "architecture")))

(test tests-are-organized-by-module
  (let ((test-root (merge-pathnames "t/" (%compliance-root))))
    (dolist (pathname (directory (merge-pathnames "*.lisp" test-root)))
      (is (member (file-namestring pathname)
                  '("package.lisp" "suite.lisp")
                  :test #'string=)
          "~A must live in a module directory" (file-namestring pathname)))
    (dolist (entry *compliance-test-modules*)
      (let ((directory (car entry)))
        (is (uiop:directory-exists-p
             (merge-pathnames (format nil "~A/" directory) test-root))
            "missing test module directory t/~A/" directory)))
    (let ((asdf-text (uiop:read-file-string
                      (%compliance-file "ailh-tests.asd"))))
      (dolist (entry *compliance-test-modules*)
        (let ((module (cdr entry)))
          (is (search (format nil "(:module \"~A\"" module) asdf-text)
              "ailh-tests.asd must register module ~A" module))))))

(test ci-uploads-test-and-coverage-reports
  (let ((workflow (uiop:read-file-string
                   (%compliance-file ".github/workflows/check.yml")))
        (coverage-script (uiop:read-file-string
                          (%compliance-file "scripts/check-coverage.sh"))))
    (is (search "name: test-reports" workflow))
    (is (search "build/reports/fiveam-junit.xml" workflow))
    (is (search "build/reports/fiveam-summary.txt" workflow))
    (is (search "name: coverage-report" workflow))
    (is (search "coverage/lcov.info" workflow))
    (is (search "coverage/summary.txt" workflow))
    (is (search "coverage/summary.txt" coverage-script))))

(defun %compliance-template-root ()
  (merge-pathnames "templates/new-module/" (%compliance-root)))

(defun %compliance-read-file-forms (pathname)
  (with-open-file (stream pathname :direction :input :external-format :utf-8)
    (let ((*read-eval* nil)
          (eof (gensym "EOF"))
          (forms '()))
      (loop for form = (read stream nil eof)
            until (eq form eof)
            do (push form forms))
      (nreverse forms))))

(test new-module-template-contains-required-boundaries-and-fixture
  (let* ((root (%compliance-template-root))
         (required-files
           '("README.md"
             "ailh-template-example.asd"
             "src/template-example/package.lisp"
             "src/template-example/protocol.lisp"
             "src/template-example/model.lisp"
             "src/template-example/conditions.lisp"
             "src/template-example/validation.lisp"
             "src/template-example/runtime.lisp"
             "src/template-example/adapters.lisp"
             "t/template-example/template-example-tests.lisp"
             "docs/template-example.md")))
    (dolist (relative required-files)
      (let ((pathname (merge-pathnames relative root)))
        (is (probe-file pathname)
            "new-module template is missing ~A" relative)
        (is (> (length (uiop:read-file-string pathname)) 0)
            "new-module template file ~A is empty" relative)))
    (let* ((asd (uiop:read-file-string
                 (merge-pathnames "ailh-template-example.asd" root)))
           (indexes (mapcar (lambda (name)
                              (search (format nil "(:file \"~A\")" name) asd))
                            '("package" "conditions" "model" "validation"
                              "protocol" "runtime" "adapters"))))
      (is (search ":license \"AGPL-3.0-only\"" asd))
      (is (search "(test-op (test-op \"ailh-tests\"))" asd))
      (is (every #'identity indexes)
          "template ASDF must register all responsibility components")
      (loop for (left right) on indexes
            while right
            do (is (< left right)
                   "template ASDF components must be in dependency order")))
    (dolist (relative '("src/template-example/package.lisp"
                        "src/template-example/protocol.lisp"
                        "src/template-example/model.lisp"
                        "src/template-example/conditions.lisp"
                        "src/template-example/validation.lisp"
                        "src/template-example/runtime.lisp"
                        "src/template-example/adapters.lisp"
                        "t/template-example/template-example-tests.lisp"))
      (let ((forms (%compliance-read-file-forms
                    (merge-pathnames relative root))))
        (is (not (null forms))
            "template source ~A must contain readable Lisp forms"
            relative)))
    (let ((package-source
            (uiop:read-file-string
             (merge-pathnames "src/template-example/package.lisp" root)))
          (conditions
            (uiop:read-file-string
             (merge-pathnames "src/template-example/conditions.lisp" root)))
          (model
            (uiop:read-file-string
             (merge-pathnames "src/template-example/model.lisp" root)))
          (validation
            (uiop:read-file-string
             (merge-pathnames "src/template-example/validation.lisp" root)))
          (protocol
            (uiop:read-file-string
             (merge-pathnames "src/template-example/protocol.lisp" root)))
          (runtime
            (uiop:read-file-string
             (merge-pathnames "src/template-example/runtime.lisp" root)))
          (adapters
            (uiop:read-file-string
             (merge-pathnames "src/template-example/adapters.lisp" root)))
          (tests
            (uiop:read-file-string
             (merge-pathnames
              "t/template-example/template-example-tests.lisp" root)))
          (module-doc
            (uiop:read-file-string
             (merge-pathnames "docs/template-example.md" root)))
          (readme (uiop:read-file-string (merge-pathnames "README.md" root))))
      (is (search "(defpackage #:ailh-template-example" package-source))
      (is (search "#:template-item-execute" package-source))
      (is (search "(define-condition template-error" conditions))
      (is (search "(define-condition invalid-template-item" conditions))
      (is (search "(defclass template-item" model))
      (is (search "(defun validate-template-item" validation))
      (is (search "(defun make-template-item" validation))
      (is (search "(defclass template-adapter" protocol))
      (is (search "(defgeneric template-adapter-id" protocol))
      (is (search "(defgeneric template-item-execute" protocol))
      (is (search "(defclass template-runtime" runtime))
      (is (search "(defun make-template-runtime" runtime))
      (is (search "(defclass function-template-adapter" adapters))
      (is (search "(defmethod template-item-execute" adapters))
      (is (search "(in-suite :ailh-template-example" tests))
      (is (search "(test template-item-validation-and-adapter-execution"
                  tests))
      (dolist (token '("protocol.lisp" "model.lisp" "conditions.lisp"
                       "validation.lisp" "runtime.lisp" "adapters.lisp"
                       "t/template-example/" "docs/template-example.md"
                       "docs/developer-guide.md" "docs/architecture.md"))
        (is (search token readme)
            "template README must document ~A" token))
      (dolist (token '("Ownership and layer"
                       "Package and dependency boundaries"
                       "Protocol"
                       "Model"
                       "Conditions and validation"
                       "Runtime composition"
                       "Adapters"
                       "Tests"
                       "Documentation"
                       "Limitations"))
        (is (search token module-doc)
            "template module docs must document ~A" token)))))

(defun %compliance-production-package-names ()
  (let ((names '()))
    (dolist (pathname (%compliance-source-files))
      (when (string= (file-namestring pathname) "package.lisp")
        (let* ((text (uiop:read-file-string pathname))
               (marker "defpackage #:")
               (start (search marker text)))
          (when start
            (let* ((name-start (+ start (length marker)))
                   (name-end
                     (position-if
                      (lambda (character)
                        (member character
                                (list #\Space #\Tab #\Newline #\Return #\()
                                :test #'char=))
                      text :start name-start)))
              (when name-end
                (push (subseq text name-start name-end) names)))))))
    (sort (remove-duplicates names :test #'string=) #'string<)))

(defun %compliance-source-directories-without-package (root)
  (labels ((walk (directory)
             (let* ((relative
                      (enough-namestring
                       (uiop:ensure-directory-pathname directory) root))
                    (trimmed (string-right-trim "/" relative))
                    (offender
                      (and (not (string= trimmed "src"))
                           (uiop:directory-files directory "*.lisp")
                           (not (probe-file
                                 (merge-pathnames "package.lisp" directory)))
                           (list trimmed))))
               (append offender
                       (mapcan (lambda (subdirectory)
                                 (walk subdirectory))
                               (uiop:subdirectories directory))))))
    (walk (merge-pathnames "src/" root))))

(test production-modules-declare-layer-package-and-doc-boundaries
  (let* ((root (%compliance-root))
         (architecture
           (uiop:read-file-string (%compliance-file "docs/architecture.md")))
         (developer-guide
           (uiop:read-file-string
            (%compliance-file "docs/developer-guide.md")))
         (contributing
           (uiop:read-file-string (%compliance-file "CONTRIBUTING.md")))
         (package-dependencies
           (uiop:read-file-string
            (%compliance-file "docs/package-dependencies.md")))
         (packages (%compliance-production-package-names))
         (classified
           (remove-duplicates
            (apply #'append (mapcar #'cdr *dependency-layer-packages*))
            :test #'string=))
         (unbound-directories
           (%compliance-source-directories-without-package root)))
    (is (> (length packages) 30))
    (is (null unbound-directories)
        "source directories without a package.lisp boundary: ~S"
        unbound-directories)
    (dolist (package packages)
      (is (member package classified :test #'string=)
          "new module package ~A must be assigned to a layer in *dependency-layer-packages*"
          package)
      (is (search package architecture)
          "new module package ~A must be documented in docs/architecture.md"
          package)
      (is (search package developer-guide)
          "new module package ~A must be documented in docs/developer-guide.md"
          package)
      (is (search package package-dependencies)
          "new module package ~A must be documented in docs/package-dependencies.md"
          package))
    (dolist (guide (list architecture developer-guide contributing))
      (dolist (token '("protocol.lisp" "model.lisp" "conditions.lisp"
                       "validation.lisp" "runtime.lisp" "adapters.lisp"
                       "tests/" "docs/" "templates/new-module"))
        (is (search token guide)
            "developer documentation must describe new-module structure token ~A"
            token)))))

(defun %compliance-designator-name (designator)
  (etypecase designator
    (symbol (string-downcase (symbol-name designator)))
    (string (string-downcase designator))))

(defun %compliance-package-defpackage-form (pathname)
  (find-if (lambda (form)
             (and (consp form)
                  (symbolp (first form))
                  (string= "DEFPACKAGE" (symbol-name (first form)))))
           (%compliance-read-file-forms pathname)))

(defun %compliance-package-import-names (form)
  (loop for option in (cddr form)
        when (and (consp option)
                  (member (%compliance-designator-name (first option))
                          '("import-from" "shadowing-import-from")
                          :test #'string=))
        append (mapcar #'%compliance-designator-name (cddr option))))

(defun %compliance-package-export-names (form)
  (loop for option in (cddr form)
        when (and (consp option)
                  (string= "export" (%compliance-designator-name (first option))))
        append (mapcar #'%compliance-designator-name (rest option))))

(test production-package-definitions-are-duplicate-free-and-well-formed
  (dolist (pathname (%compliance-source-files))
    (when (string= (file-namestring pathname) "package.lisp")
      (let* ((text (uiop:read-file-string pathname))
             (lines (uiop:split-string text :separator '(#\Newline)))
             (form (%compliance-package-defpackage-form pathname))
             (imports (and form (%compliance-package-import-names form)))
             (exports (and form (%compliance-package-export-names form)))
             (format-issues
               (loop for line in lines
                     for trimmed = (string-trim '(#\Space #\Tab #\Return) line)
                     when (string= trimmed ")")
                       collect (list :standalone-closing-paren trimmed)
                     when (and (search "(:import-from" trimmed)
                               (not (uiop:string-prefix-p
                                     "(:import-from #:" trimmed)))
                       collect (list :malformed-import-option trimmed))))
        (is (not (null form))
            "~A must contain a defpackage form" pathname)
        (when form
          (is (= (length imports)
                 (length (remove-duplicates imports :test #'string=)))
              "~A must not import the same symbol more than once" pathname)
          (is (= (length exports)
                 (length (remove-duplicates exports :test #'string=)))
              "~A :export list must not contain duplicate symbols" pathname))
        (is (null format-issues)
            "~A must keep import options well-formed: ~S"
            pathname format-issues)))))

(defun %compliance-count-occurrences (needle haystack)
  (loop with start = 0
        for position = (search needle haystack :start2 start)
        while position
        count position
        do (setf start (+ position (length needle)))))

(test future-rfc-module-map-is-linked-and-complete
  (let* ((future-map
           (uiop:read-file-string
            (%compliance-file "docs/future-module-map.md")))
         (architecture
           (uiop:read-file-string (%compliance-file "docs/architecture.md")))
         (roadmap (uiop:read-file-string (%compliance-file "docs/roadmap.md")))
         (developer-guide
           (uiop:read-file-string
            (%compliance-file "docs/developer-guide.md"))))
    (is (search "## 2. Master mapping table" future-map))
    (dolist (token '("M36" "M37" "M38" "M39" "M40" "M41" "M42" "M43"
                     "M44" "M45" "M46" "M47" "M48"
                     "RFC-0013" "RFC-0014" "RFC-0017" "RFC-0019"
                     "RFC-0020" "RFC-0022" "RFC-0023" "RFC-0024" "RFC-0016"
                     "RFC-0018" "RFC-0002" "RFC-0003" "RFC-0004"
                     "RFC-0005" "RFC-0007" "RFC-0010" "RFC-0025"
                     "RFC-0026" "RFC-0027" "RFC-0028" "RFC-0029"
                     "RFC-0030" "ailh-memory" "ailh-dsl" "ailh-evaluation"
                     "ailh-testing" "ailh-devtools" "ailh-identity"
                     "ailh-governance" "ailh-image" "ailh-operations"
                     "ailh-capability" "ailh-workspace" "ailh-inference"
                     "ailh-recovery" "ailh-change" "ailh-isolation"))
      (is (search token future-map)
          "future RFC module map must assign token ~A" token))
    (is (search "future-module-map.md" architecture))
    (is (search "future-module-map.md" roadmap))
    (is (search "future-module-map.md" developer-guide))
    (is (search "Runtime architecture contracts and seams (RFC-0002–RFC-0005, RFC-0007–RFC-0010, RFC-0025–RFC-0030)"
                architecture))
    (is (search "RFC-0002–RFC-0005" developer-guide))
    (is (>= (%compliance-count-occurrences "future-module-map.md" roadmap) 5)
        "each M36–M48 roadmap section must reference the future module map")
    (dolist (heading '("### M36" "### M37" "### M38" "### M39" "### M40"
                       "### M41" "### M42" "### M43" "### M44"
                       "### M45" "### M46" "### M47" "### M48"))
      (is (search heading roadmap)))))

(test production-user-directories-use-xdg-platform-resolution
  (let ((offenders '()))
    (labels ((contains-p (needle text)
               (not (null (search needle text :test #'char-equal)))))
      (dolist (pathname (%compliance-source-files))
        (let ((relative (enough-namestring pathname (%compliance-root)))
              (text (uiop:read-file-string pathname)))
          (when (and (not (string= relative "src/kernel/platform/xdg.lisp"))
                     (or (contains-p "user-homedir-pathname" text)
                         (contains-p ".ailisp-harness/plugins" text)
                         (contains-p ".ailisp-harness/skills" text)
                         (contains-p ".ailisp-harness/workflows" text)
                         (contains-p "~/.ailisp-harness" text)))
            (push relative offenders)))))
    (is (null (sort offenders #'string<))
        "user-scoped default paths must use the platform XDG resolver; offenders: ~{~A~^, ~}" offenders)))
