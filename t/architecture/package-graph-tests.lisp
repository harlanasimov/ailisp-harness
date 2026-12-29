(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defun %package-graph-script ()
  (namestring
   (merge-pathnames "scripts/check-package-dependencies.sh"
                    (asdf:system-source-directory "ailh"))))

(defun %run-package-graph-check (arguments)
  (sb-ext:with-timeout 30
    (multiple-value-bind (output error-output code)
        (uiop:run-program (cons (%package-graph-script) arguments)
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (values code output error-output))))

(defmacro %package-graph-with-temp-dir ((directory) &body body)
  (let ((raw (gensym "RAW"))
        (base (gensym "BASE")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "ailisp-harness-package-graph-~D-~D/"
                           (get-universal-time) (random 1000000))
                   (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,raw)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,raw))))
              ,@body)
         (when (probe-file ,raw)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,raw))
            :validate t :if-does-not-exist :ignore))))))

(defun %write-package-fixture (directory relative name &rest options)
  (let ((pathname (merge-pathnames relative directory)))
    (ensure-directories-exist pathname)
    (with-open-file (stream pathname
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (format stream "(defpackage #:~A~%  (:use #:cl)~%~{  ~A~%~})~%"
              name options))
    pathname))

(test production-package-dependency-graph-has-no-cycles
  (multiple-value-bind (code output error-output)
      (%run-package-graph-check (list (namestring (asdf:system-source-directory "ailh"))))
    (is (= 0 code))
    (is (search "Package dependency graph:" output))
    (is (search " ailh-persistence -> " output))
    (is (search "Cycles: none" output))
    (is (string= "" error-output))))

(test package-dependency-graph-detects-seeded-cycle
  (%package-graph-with-temp-dir (directory)
    (%write-package-fixture directory "src/cycle-a/package.lisp" "cycle-a"
                            "(:import-from #:cycle-b #:x)")
    (%write-package-fixture directory "src/cycle-b/package.lisp" "cycle-b"
                            "(:use #:cycle-c)")
    (%write-package-fixture directory "src/cycle-c/package.lisp" "cycle-c"
                            "(:import-from #:cycle-a #:x)")
    (multiple-value-bind (code output error-output)
        (%run-package-graph-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "Cycles: 1" output))
      (is (search "cycle-a -> cycle-b -> cycle-c -> cycle-a" output))
      (is (string= "" error-output)))))

(defparameter *dependency-layer-packages*
  '((:kernel "ailh-kernel" "ailh-platform")
    (:foundation "ailh-config" "ailh-definition-registry" "ailh-event-catalog"
                 "ailh-ir" "ailh-json" "ailh-telemetry" "ailh-transport")
    (:capability "ailh-agent-codec" "ailh-agent-protocol" "ailh-agent-runtime"
                 "ailh-builtins" "ailh-content" "ailh-context" "ailh-context-bridge" "ailh-execution-adapters"
                 "ailh-example" "ailh-execution-core" "ailh-identity" "ailh-integrations" "ailh-llm"
                 "ailh-llm-providers" "ailh-observability"
                 "ailh-orchestration" "ailh-orchestration-runtime"
                 "ailh-orchestration-runtime-protocol" "ailh-persistence"
                 "ailh-persistence-postgres" "ailh-persistence-sqlite"
                 "ailh-persistence-sql"
                 "ailh-recovery" "ailh-security"
                 "ailh-session" "ailh-skills" "ailh-tools" "ailh-task" "ailh-memory" "ailh-workspace"
                 "ailh-workflow")
    (:application "ailh-application" "ailh-boot" "ailh-control"
                  "ailh-dsl" "ailh-management"
                  "ailh-protocols" "ailh-services")
    (:ui "ailh-cli")
    (:product "ailh-product")))

(defparameter *capability-forbidden-targets*
  '("ailh-application" "ailh-boot" "ailh-control" "ailh-services"
    "ailh-protocols" "ailh-management" "ailh-cli" "ailh-dsl"
    "ailh-product"))

(defparameter *concrete-adapter-packages*
  '("ailh-llm-providers" "ailh-execution-adapters"
    "ailh-persistence-postgres" "ailh-persistence-sqlite"))

(defparameter *dependency-rule-exceptions* nil)

(defun %dependency-layer-packages (layer)
  (cdr (assoc layer *dependency-layer-packages*)))

(defun %dependency-package-member-p (name layer)
  (member name (%dependency-layer-packages layer) :test #'string=))

(defun %core-package-p (name)
  (and (or (%dependency-package-member-p name :kernel)
           (%dependency-package-member-p name :foundation)
           (%dependency-package-member-p name :capability))
       (not (member name *concrete-adapter-packages* :test #'string=))))

(defun %ui-internal-state-packages ()
  (append (%dependency-layer-packages :capability)
          (list "ailh-management")))

(defun %ui-public-facade-packages ()
  '("ailh-services" "ailh-protocols"))

(defun %ui-public-boundary-packages ()
  (remove-if (lambda (name)
               (or (member name (%ui-public-facade-packages) :test #'string=)
                   (member name (%ui-internal-state-packages) :test #'string=)
                   (%dependency-package-member-p name :ui)))
             (remove-duplicates
              (append (%dependency-layer-packages :kernel)
                      (%dependency-layer-packages :foundation)
                      (%dependency-layer-packages :capability)
                      (%dependency-layer-packages :application)
                      (%dependency-layer-packages :product))
              :test #'string=)))

(defun %dependency-violation-key (violation)
  (list (getf violation :rule)
        (getf violation :from)
        (getf violation :to)))

(defun %dependency-exception-key (exception)
  (list (getf exception :rule)
        (getf exception :from)
        (getf exception :to)))

(defun %dependency-violations (graph)
  (let ((violations '()))
    (dolist (entry graph)
      (let ((from (car entry)))
        (dolist (to (cdr entry))
          (cond
            ((and (%dependency-package-member-p from :capability)
                  (member to *capability-forbidden-targets* :test #'string=))
             (push (list :rule :capability-application-boundary
                         :from from :to to)
                   violations))
            ((and (%core-package-p from)
                  (member to *concrete-adapter-packages* :test #'string=))
             (push (list :rule :core-concrete-adapter
                         :from from :to to)
                   violations))
            ((and (%dependency-package-member-p from :ui)
                  (member to (%ui-internal-state-packages) :test #'string=))
             (push (list :rule :ui-internal-state
                         :from from :to to)
                   violations))
            ((and (%dependency-package-member-p from :ui)
                  (member to (%ui-public-boundary-packages) :test #'string=))
             (push (list :rule :ui-public-boundary
                         :from from :to to)
                   violations))))))
    (sort violations
          #'string<
          :key (lambda (violation)
                 (format nil "~A/~A/~A"
                         (getf violation :rule)
                         (getf violation :from)
                         (getf violation :to))))))

(defun %unlisted-dependency-violations (graph)
  (let ((allowed (mapcar #'%dependency-exception-key
                         *dependency-rule-exceptions*)))
    (remove-if (lambda (violation)
                 (member (%dependency-violation-key violation)
                         allowed
                         :test #'equal))
               (%dependency-violations graph))))

(defun %stale-dependency-exceptions (graph)
  (let ((actual (mapcar #'%dependency-violation-key
                        (%dependency-violations graph))))
    (remove-if (lambda (exception)
                 (member (%dependency-exception-key exception)
                         actual
                         :test #'equal))
               *dependency-rule-exceptions*)))

(defun %package-graph-from-root (root)
  (multiple-value-bind (code output error-output)
      (%run-package-graph-check
       (list "--format" "sexp" (namestring root)))
    (is (= 0 code) "package graph check failed: ~A" error-output)
    (is (string= "" error-output))
    (let* ((*read-eval* nil)
           (data (read-from-string output)))
      (mapcar (lambda (edge)
                (cons (first edge) (rest edge)))
              (getf data :edges)))))

(test production-package-dependencies-respect-forbidden-rules
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (unlisted (%unlisted-dependency-violations graph))
         (stale (%stale-dependency-exceptions graph)))
    (is (null unlisted)
        "unlisted forbidden package dependencies: ~S" unlisted)
    (is (null stale)
        "temporary dependency exceptions are stale: ~S" stale)))

(test production-package-classification-covers-all-packages
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (packages (mapcar #'car graph))
         (classified (remove-duplicates
                      (apply #'append
                             (mapcar #'cdr *dependency-layer-packages*))
                      :test #'string=))
         (unclassified (set-difference packages classified :test #'string=)))
    (is (null unclassified)
        "production packages must be assigned to a target layer: ~S"
        unclassified)))

(test dependency-rule-rejects-capability-application-edges
  (dolist (target *capability-forbidden-targets*)
    (let ((violations
            (%dependency-violations (list (cons "ailh-tools" (list target))))))
      (is (= 1 (length violations)))
      (is (eq :capability-application-boundary
              (getf (first violations) :rule))))))

(test dependency-rule-rejects-core-concrete-adapter-edges
  (dolist (from '("ailh-json" "ailh-tools"))
    (dolist (to *concrete-adapter-packages*)
      (let ((violations
              (%dependency-violations (list (cons from (list to))))))
        (is (= 1 (length violations)))
        (is (eq :core-concrete-adapter
                (getf (first violations) :rule)))))))

(test dependency-rule-rejects-ui-internal-state-edges
  (dolist (target (%ui-internal-state-packages))
    (let ((violations
            (%dependency-violations (list (cons "ailh-cli" (list target))))))
      (is (= 1 (length violations)))
      (is (eq :ui-internal-state
              (getf (first violations) :rule)))))
  (is (null (%dependency-violations
             '(("ailh-cli" "ailh-services" "ailh-protocols"))))))

(test dependency-rule-rejects-ui-non-public-boundary-edges
  (dolist (target (%ui-public-boundary-packages))
    (let ((violations
            (%dependency-violations (list (cons "ailh-cli" (list target))))))
      (is (= 1 (length violations)))
      (is (eq :ui-public-boundary
              (getf (first violations) :rule)))))
  (is (null (%dependency-violations
             '(("ailh-cli" "ailh-services" "ailh-protocols"))))))

(test dependency-rule-exceptions-are-explicit-and-current
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (actual (mapcar #'%dependency-violation-key
                         (%dependency-violations graph))))
    (is (null *dependency-rule-exceptions*)
        "final architecture closeout must not retain temporary dependency exceptions")
    (dolist (exception *dependency-rule-exceptions*)
      (is (not (null (getf exception :owner)))
          "exception must name an owner: ~S" exception)
      (is (not (null (getf exception :removal-milestone)))
          "exception must name a removal milestone: ~S" exception)
      (is (member (%dependency-exception-key exception)
                  actual
                  :test #'equal)
          "exception must match a current violation: ~S" exception))))

(test agent-runtime-protocol-has-no-concrete-runtime-dependencies
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (dependencies (cdr (assoc "ailh-agent-protocol" graph :test #'string=)))
         (allowed '("ailh-kernel" "ailh-platform" "ailh-foundation"
                    "ailh-llm" "ailh-tools")))
    (is (not (null dependencies)))
    (is (member "ailh-kernel" dependencies :test #'string=))
    (dolist (dependency dependencies)
      (is (member dependency allowed :test #'string=)
          "agent runtime protocol must not depend on ~A" dependency))
    (dolist (forbidden '("ailh-agent-runtime" "ailh-llm-providers" "ailh-session"
                         "ailh-persistence" "ailh-control" "ailh-services"
                         "ailh-cli" "ailh-orchestration"))
      (is (not (member forbidden dependencies :test #'string=))
          "agent runtime protocol imports concrete runtime dependency ~A"
          forbidden))))

(test definition-registry-foundation-boundary
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (dependencies (cdr (assoc "ailh-definition-registry" graph :test #'string=)))
         (allowed '("ailh-kernel" "ailh-platform")))
    (is (not (null dependencies)))
    (is (member "ailh-kernel" dependencies :test #'string=))
    (dolist (dependency dependencies)
      (is (member dependency allowed :test #'string=)
          "definition registry must not depend on ~A" dependency))
    (dolist (forbidden '("ailh-agent-runtime" "ailh-tools" "ailh-orchestration"
                         "ailh-security" "ailh-session" "ailh-control"))
      (is (not (member forbidden dependencies :test #'string=))
          "definition registry imports concrete domain package ~A"
          forbidden))))

(test context-capability-has-no-concrete-agent-dependency
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (dependencies (cdr (assoc "ailh-context" graph :test #'string=)))
         (allowed '("ailh-kernel" "ailh-platform" "ailh-ir" "ailh-llm"
                    "ailh-agent-protocol" "ailh-content")))
    (is (not (null dependencies)))
    (is (member "ailh-agent-protocol" dependencies :test #'string=))
    (dolist (dependency dependencies)
      (is (member dependency allowed :test #'string=)
          "context must depend only on protocols and shared layers, found ~A"
          dependency))
    (dolist (forbidden '("ailh-agent" "ailh-tools" "ailh-llm-providers"
                         "ailh-session" "ailh-persistence" "ailh-control"
                         "ailh-orchestration" "ailh-cli"))
      (is (not (member forbidden dependencies :test #'string=))
          "context imports concrete implementation package ~A" forbidden))))

(test content-capability-is-independent-of-session-and-agent
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (dependencies (cdr (assoc "ailh-content" graph :test #'string=)))
         (allowed '("ailh-kernel" "ailh-platform" "ailh-config"
                    "ailh-llm" "ailh-persistence")))
    (is (not (null dependencies)))
    (is (member "ailh-kernel" dependencies :test #'string=))
    (is (member "ailh-llm" dependencies :test #'string=))
    (dolist (dependency dependencies)
      (is (member dependency allowed :test #'string=)
          "content must depend only on shared layers, found ~A" dependency))
    (dolist (forbidden '("ailh-agent-runtime" "ailh-agent-protocol" "ailh-session"
                         "ailh-tools" "ailh-context"
                         "ailh-control" "ailh-services" "ailh-orchestration"
                         "ailh-cli" "ailh-product"))
      (is (not (member forbidden dependencies :test #'string=))
          "content imports concrete domain/application package ~A" forbidden))))

(test builtins-capability-has-no-control-or-runtime-dependency
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (dependencies (cdr (assoc "ailh-builtins" graph :test #'string=))))
    (is (not (null dependencies)))
    (is (member "ailh-tools" dependencies :test #'string=))
    (is (member "ailh-execution-core" dependencies :test #'string=))
    (is (not (member "ailh-execution-adapters" dependencies :test #'string=)))
    (is (not (member "ailh-telemetry" dependencies :test #'string=)))
    (dolist (forbidden '("ailh-control" "ailh-services" "ailh-management"
                         "ailh-services" "ailh-protocols" "ailh-cli"
                         "ailh-product"))
      (is (not (member forbidden dependencies :test #'string=))
          "builtins imports application/UI dependency ~A" forbidden))))

(test integrations-capability-consumes-shared-transport
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (dependencies (cdr (assoc "ailh-integrations" graph :test #'string=))))
    (is (not (null dependencies)))
    (is (member "ailh-transport" dependencies :test #'string=))
    (is (not (member "ailh-llm-providers" dependencies :test #'string=)))
    (is (not (member "ailh-control" dependencies :test #'string=)))))

(test persistence-capability-depends-only-on-kernel-and-foundation
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (dependencies (cdr (assoc "ailh-persistence" graph :test #'string=)))
         (allowed (append (%dependency-layer-packages :kernel)
                          (%dependency-layer-packages :foundation))))
    (is (not (null dependencies)))
    (is (member "ailh-kernel" dependencies :test #'string=))
    (dolist (dependency dependencies)
      (is (member dependency allowed :test #'string=)
          "persistence must depend only on kernel/foundation layers, found ~A"
          dependency))
    (dolist (forbidden '("ailh-agent-runtime" "ailh-session" "ailh-tools" "ailh-llm"
                         "ailh-control" "ailh-orchestration" "ailh-cli"))
      (is (not (member forbidden dependencies :test #'string=))
          "persistence imports concrete domain/application package ~A"
          forbidden))))

(test security-capability-depends-only-on-kernel-and-foundation
  (let* ((graph (%package-graph-from-root
                 (asdf:system-source-directory "ailh")))
         (dependencies (cdr (assoc "ailh-security" graph :test #'string=)))
         (allowed (append (%dependency-layer-packages :kernel)
                          (%dependency-layer-packages :foundation)
                          (list "ailh-persistence"))))
    (is (not (null dependencies)))
    (is (member "ailh-kernel" dependencies :test #'string=))
    (dolist (dependency dependencies)
      (is (member dependency allowed :test #'string=)
          "security must depend only on kernel/foundation layers and persistence protocols, found ~A"
          dependency))
    (dolist (forbidden '("ailh-execution-core"
                         "ailh-execution-adapters" "ailh-tools" "ailh-agent-runtime"
                         "ailh-session" "ailh-orchestration"
                         "ailh-control" "ailh-services" "ailh-cli" "ailh-product"))
      (is (not (member forbidden dependencies :test #'string=))
          "security imports concrete domain/application package ~A"
          forbidden))))

(defparameter *r0-foundation-packages*
  '("ailh-config" "ailh-definition-registry" "ailh-event-catalog"
    "ailh-ir" "ailh-json" "ailh-telemetry" "ailh-transport"))

(test r0-target-module-map-covers-active-production-packages
  (let* ((root (asdf:system-source-directory "ailh"))
         (graph (%package-graph-from-root root))
         (packages (mapcar #'car graph))
         (architecture (uiop:read-file-string
                        (merge-pathnames "docs/architecture.md" root))))
    (dolist (package packages)
      (is (or (search (format nil "| `~A` |" package) architecture)
              (and (member package *r0-foundation-packages* :test #'string=)
                   (search "| `ailh-foundation` | L1 | Retain |"
                           architecture)))
          "active production package ~A has no frozen R0 disposition" package))
    (dolist (retired '("ailh-services" "ailh-agent" "ailh-agent-lifecycle"))
      (is (search (format nil "`~A`" retired) architecture)
          "retired/renamed package ~A must remain documented in R0 map"
          retired))))

(defun %package-graph-source-files (relative)
  (labels ((walk (directory)
             (append
              (uiop:directory-files directory "*.lisp")
              (mapcan (lambda (subdirectory)
                        (walk subdirectory))
                      (uiop:subdirectories directory)))))
    (walk (merge-pathnames relative
                           (asdf:system-source-directory "ailh")))))

(test persistence-database-drivers-are-confined-to-provider-packages
  (let ((driver-needles '("sb-alien" "sqlite3" "libsqlite3" "libpq"
                          "pqconnectdb" "pqexec" "dbd-sqlite" "dbd-postgres"
                          "cl-dbi" "postmodern")))
    (dolist (pathname (%package-graph-source-files "src/"))
      (let ((name (namestring pathname)))
        (unless (or (search "/src/persistence-sqlite/" name)
                    (search "/src/persistence-postgres/" name))
          (let ((source (string-downcase (uiop:read-file-string pathname))))
            (dolist (needle driver-needles)
              (is (not (search needle source))
                  "capability/substrate source ~A must not reference database driver ~A"
                  name needle)))))))
  (dolist (relative '("src/persistence-sqlite/driver.lisp"
                      "src/persistence-postgres/driver.lisp"))
    (let ((source (string-downcase
                   (uiop:read-file-string
                    (merge-pathnames relative
                                     (asdf:system-source-directory "ailh"))))))
      (is (search "sb-alien:load-shared-object" source)
          "~A must own the native library connector" relative))
    (is (not (search "ailh-persistence-postgres"
                     (uiop:read-file-string
                      (merge-pathnames "src/persistence-sql/package.lisp"
                                       (asdf:system-source-directory "ailh")))))
        "shared SQL substrate must not reference database provider packages"))
  (dolist (consumer '("ailh-persistence-sql" "ailh-persistence"))
    (let ((deps (%direct-system-dependencies consumer)))
      (dolist (provider '("ailh-persistence-postgres" "ailh-persistence-sqlite"))
        (is (not (member provider deps :test #'string=))
            "capability system ~A must not depend on provider ~A"
            consumer provider)))))
