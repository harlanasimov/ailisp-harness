(in-package #:ailh-tests)

(in-suite :ailh-all-plugin-compliance)

(defun %all-plugin-compliance-root ()
  (asdf:system-source-directory "ailh"))

(defun %all-plugin-compliance-read-string (relative)
  (uiop:read-file-string (merge-pathnames relative (%all-plugin-compliance-root))))

(defun %all-plugin-compliance-sort-strings (strings)
  (sort (copy-list strings) #'string<))

(defun %all-plugin-compliance-same-string-set-p (left right)
  (equal (%all-plugin-compliance-sort-strings (remove-duplicates left :test #'string=))
         (%all-plugin-compliance-sort-strings (remove-duplicates right :test #'string=))))

(defun %all-plugin-compliance-files-under (directory &optional (suffix ".lisp"))
  (labels ((walk (current)
             (append
              (remove-if-not (lambda (pathname)
                               (uiop:string-suffix-p (file-namestring pathname) suffix))
                             (uiop:directory-files current))
              (mapcan #'walk (uiop:subdirectories current)))))
    (walk (uiop:ensure-directory-pathname directory))))

(defun %all-plugin-compliance-read-file-forms (pathname)
  (let ((package (make-package (symbol-name (gensym "ALL-PLUGIN-COMPLIANCE-SCAN-")) :use '(:cl)))
        (eof (gensym "EOF")))
    (unwind-protect
         (with-open-file (stream pathname
                                 :direction :input
                                 :external-format :utf-8)
           (let ((*read-eval* nil)
                 (*package* package)
                 (forms '()))
             (loop for form = (read stream nil eof)
                   until (eq form eof)
                   do (push form forms))
             (nreverse forms)))
      (delete-package package))))

(defun %all-plugin-compliance-script-forms ()
  (%all-plugin-compliance-read-file-forms
   (merge-pathnames "scripts/all-plugin-boundary-check.lisp" (%all-plugin-compliance-root))))

(defun %all-plugin-compliance-script-defparameter (name)
  (loop for form in (%all-plugin-compliance-script-forms)
        when (and (consp form)
                  (symbolp (first form))
                  (string= (symbol-name (first form)) "DEFPARAMETER")
                  (symbolp (second form))
                  (string= (symbol-name (second form)) name))
          return (let ((value (third form)))
                   (if (and (consp value) (eq (first value) 'quote))
                       (second value)
                       value))))

(defmacro %all-plugin-compliance-with-temp-dir ((directory) &body body)
  (let ((raw (gensym "RAW"))
        (base (gensym "BASE")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "ailisp-harness-all-plugin-compliance-~D-~D/"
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

(defun %all-plugin-compliance-write-text (pathname content)
  (ensure-directories-exist pathname)
  (with-open-file (stream pathname
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string content stream))
  pathname)

(defparameter *all-plugin-compliance-reviewed-host-allowlist*
  '("ailh-application"
    "ailh-boot"
    "ailh-cli"
    "ailh-control"
    "ailh-dsl"
    "ailh-management"
    "ailh-protocols"
    "ailh-services")
  "Reviewed host/application package allowlist.")

(test all-plugin-compliance-dependency-and-host-allowlist-guards
  (let* ((root (%all-plugin-compliance-root))
         (protocol (%all-plugin-compliance-script-defparameter "*PROTOCOL-PACKAGES*"))
         (host (%all-plugin-compliance-script-defparameter "*HOST-APPLICATION-PACKAGES*"))
         (core (%all-plugin-compliance-script-defparameter "*CORE-PACKAGES*"))
         (providers (%all-plugin-compliance-script-defparameter "*PROVIDER-PACKAGES*"))
         (all-allowlisted (append protocol host core providers)))
    (is (equal *all-plugin-compliance-reviewed-host-allowlist* (%all-plugin-compliance-sort-strings host))
        "host/application role allowlist must match the reviewed allowlist")
    (is (equal *all-plugin-compliance-reviewed-host-allowlist*
               (%all-plugin-compliance-sort-strings
                (append (%dependency-layer-packages :application)
                        (%dependency-layer-packages :ui))))
        "host allowlist must match the package-graph application/UI layer allowlist")
    (is (= (length all-allowlisted)
           (length (remove-duplicates all-allowlisted :test #'string=)))
        "role allowlists must be disjoint")
    (let* ((graph (%package-graph-from-root root))
           (production (mapcar #'car graph)))
      (is (null (set-difference production all-allowlisted :test #'string=))
          "every production package must appear in a reviewed role allowlist")
      (is (null (set-difference all-allowlisted production :test #'string=))
          "reviewed role allowlists must only name production packages")
      (is (null *dependency-rule-exceptions*)
          "dependency guard must not retain temporary exceptions")
      (is (null (%dependency-violations graph))
          "package dependency graph must have no forbidden edges"))
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check nil)
      (is (= 0 code))
      (is (string= "" error-output))
      (is (search "Roles: protocol=11 host/application=8 core=25 protocol/provider=4 plugin=1"
                  output))
      (is (search "Host allowlist: 8 reviewed packages" output))
      (is (search "Host core plugin exceptions: none" output))
      (is (search "Package cycles: none" output))
      (is (search "Plugin manifest cycles: none" output))
      (is (search "Service contracts: 69 (active=69, reserved=0, planned=0)"
                  output))
      (is (search "Service contract dependency cycles: none" output))
      (is (search "Violations: none" output)))
    ;; Default-deny host allowlist: unclassified packages and capability ->
    ;; host imports must fail through the boundary guard.
    (%all-plugin-boundary-with-temp-dir (directory)
      (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                          "ailh-platform")
      (%all-plugin-boundary-write-package directory "src/ailh-mystery/package.lisp"
                                          "ailh-mystery")
      (multiple-value-bind (code output error-output)
          (%run-all-plugin-boundary-check (list (namestring directory)))
        (is (= 1 code))
        (is (search "unclassified-package" output))
        (is (search "ailh-mystery" output))
        (is (string= "" error-output))))
    (%all-plugin-boundary-with-temp-dir (directory)
      (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                          "ailh-platform")
      (%all-plugin-boundary-write-package directory "src/ailh-kernel/package.lisp"
                                          "ailh-kernel"
                                          "(:import-from #:ailh-platform #:x)")
      (%all-plugin-boundary-write-package directory "src/ailh-services/package.lisp"
                                          "ailh-services"
                                          "(:import-from #:ailh-kernel #:x)")
      (%all-plugin-boundary-write-package directory "src/ailh-tools/package.lisp"
                                          "ailh-tools"
                                          "(:import-from #:ailh-platform #:x)"
                                          "(:import-from #:ailh-services #:x)")
      (multiple-value-bind (code output error-output)
          (%run-all-plugin-boundary-check (list (namestring directory)))
        (is (= 1 code))
        (is (search "capability-host-boundary" output))
        (is (search "ailh-tools -> ailh-services" output))
        (is (string= "" error-output))))))

(defparameter *all-plugin-compliance-replaceable-core-constructors*
  '("DEFAULT-SECURITY-MANAGER"
    "MAKE-ADVANCED-EXECUTION"
    "MAKE-AGENT"
    "MAKE-AGENT-REGISTRY"
    "MAKE-ATTACHMENT-STORE"
    "MAKE-COMPACTION-POLICY"
    "MAKE-CONTEXT"
    "MAKE-CONTEXT-GOVERNOR"
    "MAKE-CONTROL-HOST"
    "MAKE-CONTROL-PLANE"
    "MAKE-EXECUTION-SERVICE"
    "MAKE-FILE-CONTENT-STORE"
    "MAKE-FILE-SESSION-BACKEND"
    "MAKE-KERNEL"
    "MAKE-LSP-MANAGER"
    "MAKE-MCP-MANAGER"
    "MAKE-MEMORY-CONTENT-STORE"
    "MAKE-MEMORY-SESSION-BACKEND"
    "MAKE-MODEL-GATEWAY"
    "MAKE-ORCHESTRATION-RUNTIME"
    "MAKE-PLUGIN-CATALOG"
    "MAKE-PROFILE-APPLICATION-SERVICE"
    "MAKE-PROFILE-CONTROL-HOST"
    "MAKE-PROMPT-SECTION-REGISTRY"
    "MAKE-PROVIDER-REGISTRY"
    "MAKE-RUNTIME-CONFIG"
    "MAKE-SECURITY-DECISION-PIPELINE"
    "MAKE-SECURITY-MANAGER"
    "MAKE-SKILL-CATALOG"
    "MAKE-SPILL-POLICY"
    "MAKE-SUBAGENT-MANAGER"
    "MAKE-TOOL-EXECUTOR"
    "MAKE-TOOL-REGISTRY")
  "Replaceable core component constructors checked by the compliance suite.")

(defparameter *all-plugin-compliance-direct-constructor-allowlist*
  '(
    ("DEFAULT-SECURITY-MANAGER"
      "src/security/model.lisp")
    ("MAKE-ADVANCED-EXECUTION"
      "src/execution/adapters/plugin.lisp")
    ("MAKE-AGENT-REGISTRY"
      "src/agent/agent-registry-plugin.lisp")
    ("MAKE-COMPACTION-POLICY"
      "src/agent/context/compaction.lisp"
      "src/agent/context/plugin.lisp")
    ("MAKE-CONTEXT"
      "src/agent/run-manager.lisp"
      "src/boot/bootstrap.lisp"
      "src/kernel/fiber.lisp"
      "src/kernel/effect-pipeline.lisp"
      "src/kernel/isolation.lisp"
      "src/kernel/kernel.lisp"
      "src/kernel/scopes.lisp"
      "src/orchestration/managed-execution.lisp"
      "src/orchestration/subagent-runtime.lisp"
      "src/services/profile.lisp"
      "src/tools/effect-integration.lisp"
      "src/workflow/support.lisp")
    ("MAKE-CONTEXT-GOVERNOR"
      "src/agent/context-bridge/governor.lisp"
      "src/agent/context-bridge/plugin.lisp")
    ("MAKE-CONTROL-HOST"
      "src/services/host-composition.lisp")
    ("MAKE-CONTROL-PLANE"
      "src/services/host-composition.lisp")
    ("MAKE-EXECUTION-SERVICE"
      "src/execution/adapters/execution.lisp"
      "src/execution/core/plugin.lisp"
      "src/tools/boundaries.lisp")
    ("MAKE-FILE-CONTENT-STORE"
      "src/content/plugin.lisp")
    ("MAKE-FILE-SESSION-BACKEND"
      "src/session/file-backend.lisp"
      "src/session/plugin.lisp")
    ("MAKE-KERNEL"
      "src/boot/bootstrap.lisp")
    ("MAKE-LSP-MANAGER"
      "src/integrations/plugin.lisp")
    ("MAKE-MCP-MANAGER"
      "src/integrations/plugin.lisp")
    ("MAKE-MEMORY-CONTENT-STORE"
      "src/content/plugin.lisp")
    ("MAKE-MEMORY-SESSION-BACKEND"
      "src/orchestration/subagent-runtime.lisp"
      "src/session/domain.lisp"
      "src/session/file-backend.lisp"
      "src/session/plugin.lisp")
    ("MAKE-MODEL-GATEWAY"
      "src/llm/gateway-api.lisp"
      "src/llm/gateway-middleware.lisp"
      "src/llm/plugin.lisp")
    ("MAKE-ORCHESTRATION-RUNTIME"
      "src/orchestration-runtime/plugin.lisp")
    ("MAKE-PLUGIN-CATALOG"
      "src/boot/bootstrap.lisp"
      "src/boot/composition-model.lisp"
      "src/management/plugins.lisp"
      "src/services/profile-file.lisp")
    ("MAKE-PROFILE-APPLICATION-SERVICE"
      "src/cli/context.lisp"
      "src/services/application.lisp")
    ("MAKE-PROFILE-CONTROL-HOST"
      "src/services/application.lisp")
    ("MAKE-PROMPT-SECTION-REGISTRY"
      "src/agent/context/plugin.lisp"
      "src/agent/context/prompt.lisp")
    ("MAKE-PROVIDER-REGISTRY"
      "src/llm/plugin.lisp"
      "src/llm/provider.lisp"
      "src/llm/providers/config.lisp"
      "src/llm/routing.lisp")
    ("MAKE-RUNTIME-CONFIG"
      "src/services/runtime.lisp"
      "src/services/host-composition.lisp")
    ("MAKE-SECURITY-DECISION-PIPELINE"
      "src/security/pipeline.lisp")
    ("MAKE-SECURITY-MANAGER"
      "src/security/model.lisp"
      "src/security/plugin.lisp")
    ("MAKE-SKILL-CATALOG"
      "src/skills/plugin.lisp"
      "src/skills/skill-catalog.lisp")
    ("MAKE-SPILL-POLICY"
      "src/agent/context/plugin.lisp"
      "src/content/content-store.lisp")
    ("MAKE-SUBAGENT-MANAGER"
      "src/orchestration/plugin.lisp")
    ("MAKE-TOOL-EXECUTOR"
      "src/tools/plugin.lisp")
    ("MAKE-TOOL-REGISTRY"
      "src/tools/plugin.lisp"
      "src/tools/registry.lisp"))
  "Replaceable core component constructors mapped to reviewed source sites.")

(defun %all-plugin-compliance-walk-constructor-calls (form relative constructors acc)
  (if (atom form)
      acc
      (let ((head (and (symbolp (car form)) (symbol-name (car form)))))
        (if (member head '("QUOTE" "FUNCTION" "QUASIQUOTE" "DECLARE" "DECLAIM")
                    :test #'string=)
            acc
            (let ((acc (if (member head constructors :test #'string=)
                           (cons (format nil "~A|~A" head relative) acc)
                           acc)))
              (when (consp (car form))
                (setf acc (%all-plugin-compliance-walk-constructor-calls
                           (car form) relative constructors acc)))
              (loop for tail = (cdr form) then (cdr tail)
                    while (consp tail)
                    do (setf acc (%all-plugin-compliance-walk-constructor-calls
                                  (car tail) relative constructors acc))
                    finally (return
                              (if (consp tail)
                                  (%all-plugin-compliance-walk-constructor-calls
                                   tail relative constructors acc)
                                  acc))))))))

(defun %all-plugin-compliance-direct-constructor-sites (root constructors)
  (let ((sites '()))
    (dolist (pathname (%all-plugin-compliance-files-under (merge-pathnames "src/" root) ".lisp"))
      (let ((relative (enough-namestring pathname root)))
        (dolist (form (%all-plugin-compliance-read-file-forms pathname))
          (setf sites (%all-plugin-compliance-walk-constructor-calls
                       form relative constructors sites)))))
    (%all-plugin-compliance-sort-strings (remove-duplicates sites :test #'string=))))

(defun %all-plugin-compliance-allowlisted-constructor-sites ()
  (loop for entry in *all-plugin-compliance-direct-constructor-allowlist*
        for constructor = (first entry)
        append (mapcar (lambda (file)
                         (format nil "~A|~A" constructor file))
                       (rest entry))))

(test all-plugin-compliance-no-direct-constructor-allowlist
  (let* ((actual (%all-plugin-compliance-direct-constructor-sites
                  (%all-plugin-compliance-root) *all-plugin-compliance-replaceable-core-constructors*))
         (allowed (%all-plugin-compliance-sort-strings (%all-plugin-compliance-allowlisted-constructor-sites)))
         (unexpected (set-difference actual allowed :test #'string=))
         (stale (set-difference allowed actual :test #'string=)))
    (is (equal allowed actual)
        "direct constructor sites must match the reviewed allowlist; unexpected=~S stale=~S"
        unexpected stale)
    (is (= 65 (length actual)))
    ;; Seeded scan sanity: a new direct constructor call is detected, while
    ;; definitions, quoted symbols, function designators, strings, and nested
    ;; bindings are handled without false positives/negatives.
    (is (equal '("MAKE-TOOL-EXECUTOR|fixture.lisp")
               (%all-plugin-compliance-sort-strings
                (remove-duplicates
                 (%all-plugin-compliance-walk-constructor-calls
                  '(progn
                     (defun make-tool-executor () nil)
                     (defun demo ()
                       (list 'make-tool-executor
                             "make-tool-executor"
                             #'make-tool-executor
                             (make-tool-executor :a 1))))
                  "fixture.lisp" *all-plugin-compliance-replaceable-core-constructors* '())
                 :test #'string=))))
    (is (equal '("MAKE-TOOL-REGISTRY|fixture.lisp")
               (%all-plugin-compliance-sort-strings
                (remove-duplicates
                 (%all-plugin-compliance-walk-constructor-calls
                  '(let ((registry (make-tool-registry)))
                     registry)
                  "fixture.lisp" *all-plugin-compliance-replaceable-core-constructors* '())
                 :test #'string=))))))

(defparameter *all-plugin-compliance-standalone-only-tool-executor-hook-mutators*
  '("TOOL-EXECUTOR-SET-APPROVAL-HOOK"
    "TOOL-EXECUTOR-SET-QUESTION-HOOK")
  "Shared-executor hook mutators reserved for standalone/embedding helpers.

Runtime, plugin, and control-host paths must publish scoped
:TOOL-APPROVAL-PROVIDER/:QUESTION-PROVIDER services or context provider
overrides instead of mutating shared executor hooks.")

(test all-plugin-compliance-no-runtime-tool-executor-hook-mutation
  (let ((actual
          (%all-plugin-compliance-direct-constructor-sites
           (%all-plugin-compliance-root)
           *all-plugin-compliance-standalone-only-tool-executor-hook-mutators*)))
    (is (null actual)
        "runtime paths must use scoped interaction provider services instead of executor hook mutation; unexpected=~S"
        actual)
    (is (equal '("TOOL-EXECUTOR-SET-APPROVAL-HOOK|fixture.lisp")
               (%all-plugin-compliance-sort-strings
                (remove-duplicates
                 (%all-plugin-compliance-walk-constructor-calls
                  '(progn
                     (defun tool-executor-set-approval-hook () nil)
                     (defun demo ()
                       (list 'tool-executor-set-approval-hook
                             #'tool-executor-set-approval-hook
                             (tool-executor-set-approval-hook nil nil))))
                  "fixture.lisp"
                  *all-plugin-compliance-standalone-only-tool-executor-hook-mutators*
                  '())
                 :test #'string=))))))

(defun %all-plugin-compliance-service-contract-entries ()
  (let* ((pathname (merge-pathnames "docs/service-contracts.sexp" (%all-plugin-compliance-root)))
         (form (with-open-file (stream pathname
                                       :direction :input
                                       :external-format :utf-8)
                 (let ((*read-eval* nil))
                   (read stream)))))
    (getf form :contracts)))

(defun %all-plugin-compliance-contract-provider-plugins (entry)
  (or (getf entry :provider-plugins)
      (let ((provider (getf entry :provider-plugin)))
        (and provider (list provider)))))

(defun %all-plugin-compliance-descriptor-contract-key (contract)
  (format nil "~A/~A" (getf contract :id) (getf contract :version)))

(defun %all-plugin-compliance-factory-symbol (descriptor)
  (let* ((name (let ((factory (ailh-kernel:plugin-descriptor-factory descriptor)))
                 (etypecase factory
                   (string factory)
                   (symbol (symbol-name factory)))))
         (colon (search ":" name)))
    (when colon
      (let* ((package-name (string-upcase (subseq name 0 colon)))
             (symbol-name (string-upcase (string-left-trim ":" (subseq name colon))))
             (package (find-package package-name)))
        (when package
          (find-symbol symbol-name package))))))

(defparameter *all-plugin-compliance-core-plugin-contract-test-matrix*
  '(("ailh-agent-runtime" . "t/plugins/agent-core-plugin-tests.lisp")
    ("ailh-builtins" . "t/plugins/tools-integration-plugin-tests.lisp")
    ("ailh-content" . "t/plugins/storage-core-plugin-tests.lisp")
    ("ailh-context" . "t/plugins/context-core-plugin-tests.lisp")
    ("ailh-context-bridge" . "t/plugins/context-core-plugin-tests.lisp")
    ("ailh-example" . "t/plugins/example-core-plugin-tests.lisp")
    ("ailh-execution-adapters" . "t/plugins/security-execution-plugin-tests.lisp")
    ("ailh-execution-core" . "t/plugins/security-execution-plugin-tests.lisp")
    ("ailh-integrations" . "t/plugins/tools-integration-plugin-tests.lisp")
    ("ailh-llm" . "t/plugins/pilot-core-plugin-tests.lisp")
    ("ailh-llm-providers" . "t/plugins/pilot-core-plugin-tests.lisp")
    ("ailh-observability" . "t/plugins/pilot-core-plugin-tests.lisp")
    ("ailh-orchestration" . "t/plugins/orchestration-core-plugin-tests.lisp")
    ("ailh-persistence" . "t/plugins/storage-core-plugin-tests.lisp")
    ("ailh-persistence-postgres" . "t/session/persistence-relational-provider-tests.lisp")
    ("ailh-persistence-sqlite" . "t/session/persistence-relational-provider-tests.lisp")
    ("ailh-orchestration-runtime" . "t/plugins/orchestration-core-plugin-tests.lisp")
    ("ailh-identity" . "t/identity/identity-tests.lisp")
    ("ailh-security" . "t/plugins/security-execution-plugin-tests.lisp")
    ("ailh-session" . "t/plugins/storage-core-plugin-tests.lisp")
    ("ailh-task" . "t/task/domain-tests.lisp")
    ("ailh-memory" . "t/memory/memory-core-plugin-tests.lisp")
    ("ailh-workspace" . "t/workspace/domain-tests.lisp")
    ("ailh-skills" . "t/plugins/pilot-core-plugin-tests.lisp")
    ("ailh-tools" . "t/plugins/tools-integration-plugin-tests.lisp")
    ("ailh-workflow" . "t/plugins/orchestration-core-plugin-tests.lisp"))
  "Review matrix mapping each built-in core plugin system to its contract tests.")

(test all-plugin-compliance-core-plugin-contract-matrix
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptors (ailh-boot:core-plugin-catalog-descriptors catalog))
         (contracts (%all-plugin-compliance-service-contract-entries))
         (asd-text (%all-plugin-compliance-read-string "ailh-tests.asd"))
         (systems (remove-duplicates
                   (mapcar #'ailh-kernel:plugin-descriptor-system descriptors)
                   :test #'string=)))
    (is (>= (length descriptors) 40))
    (is (equal (%all-plugin-compliance-sort-strings systems)
               (%all-plugin-compliance-sort-strings (mapcar #'car *all-plugin-compliance-core-plugin-contract-test-matrix*)))
        "every built-in core plugin system must have a contract test mapping")
    (dolist (descriptor descriptors)
      (let* ((id (ailh-kernel:plugin-descriptor-id descriptor))
             (system (ailh-kernel:plugin-descriptor-system descriptor))
             (file (cdr (assoc system *all-plugin-compliance-core-plugin-contract-test-matrix*
                               :test #'string=)))
             (factory (ailh-kernel:plugin-descriptor-factory descriptor)))
        (is (symbolp id))
        (is (plusp (length (ailh-kernel:plugin-descriptor-description descriptor))))
        (is (eq :built-in (ailh-kernel:plugin-descriptor-source-type descriptor)))
        (is (and (stringp factory) (plusp (length factory))))
        (is (not (null file))
            "core plugin ~S system ~A has no contract test file" id system)
        (when file
          (let ((pathname (merge-pathnames file (%all-plugin-compliance-root))))
            (is (probe-file pathname)
                "contract test file ~A for ~S must exist" file id)
            (when (probe-file pathname)
              (is (search (format nil "(:file \"~A\")" (pathname-name pathname))
                          asd-text)
                  "contract test file ~A must be registered in ailh-tests.asd"
                  file)
              (let ((token (format nil ":~(~A~)" id)))
                (is (search token
                            (string-downcase (uiop:read-file-string pathname)))
                    "contract tests for ~S must reference ~A in ~A"
                    id token file)))))
        (dolist (declared (ailh-kernel:plugin-descriptor-provided-services descriptor))
          (let* ((contract-id (getf declared :id))
                 (entry (find contract-id contracts
                              :key (lambda (contract) (getf contract :id))
                              :test #'eq)))
            (is (not (null entry))
                "core plugin ~S service contract ~S must be inventoried"
                id contract-id)
            (when entry
              (is (eq :active (getf entry :status)))
              (is (equal (getf declared :version)
                         (getf entry :contract-version)))
              (is (member id (%all-plugin-compliance-contract-provider-plugins entry)
                          :test #'eq)
                  "contract ~S must list provider plugin ~S"
                  contract-id id))))
        (multiple-value-bind (factory-symbol status)
            (%all-plugin-compliance-factory-symbol descriptor)
          (declare (ignore status))
          (is (not (null factory-symbol))
              "factory ~A for ~S must resolve to a loaded symbol" factory id)
          (when factory-symbol
            (let ((plugin (funcall factory-symbol)))
              (is (eq id (ailh-kernel:plugin-id plugin)))
              (is (equal (%all-plugin-compliance-sort-strings
                          (mapcar #'%all-plugin-compliance-descriptor-contract-key
                                  (ailh-kernel:plugin-provided-services plugin)))
                         (%all-plugin-compliance-sort-strings
                          (mapcar #'%all-plugin-compliance-descriptor-contract-key
                                  (ailh-kernel:plugin-descriptor-provided-services
                                   descriptor))))
                  "plugin ~S factory service contracts must match descriptor ~S"
                  id id))))))
    (let ((protected-contracts (ailh-boot:protected-service-contracts)))
      (is (= 28 (length protected-contracts)))
      (dolist (protected protected-contracts)
        (let ((entry (find (getf protected :id) contracts
                           :key (lambda (contract) (getf contract :id))
                           :test #'eq)))
          (is (not (null entry)))
          (when entry
            (is (eq t (getf entry :protected)))
            (is (equal (getf protected :contract-version)
                       (getf entry :contract-version)))))))))

(defun %all-plugin-compliance-boot-profile-and-verify (profile label)
  (let ((host nil)
        (report nil))
    (unwind-protect
         (let* ((tree (test-bootstrap-profile-plugin-tree profile))
                (expected (%all-plugin-compliance-sort-strings
                           (mapcar #'symbol-name (getf tree :plugin-ids)))))
           (setf host (test-make-bootstrap-host
                       :profile profile
                       :profile-plugin-tree tree))
           (setf report (test-activate-plugin-tree
                         host :start t))
           (is (getf report :ok) "~A should boot through the plugin tree" label)
           (is (getf report :started-p) "~A should start plugins" label)
           (is (equal expected
                      (%all-plugin-compliance-sort-strings
                       (mapcar #'symbol-name
                               (getf report :loaded-plugin-ids))))
               "~A loaded plugin ids must match active tree rows" label)
           (is (null (getf report :waiting-plugin-ids))
               "~A must have no waiting plugins" label)
           (is (null (getf report :degraded-plugin-ids))
               "~A must have no degraded plugins" label)
           (is (eq :started (ailh-boot:bootstrap-host-state host))
               "~A host must be started" label)
           (is (getf (ailh-boot:bootstrap-host-health host) :ok)
               "~A health must be ok" label)
           (dolist (plugin (ailh-kernel:kernel-plugins
                            (ailh-boot:bootstrap-host-kernel host)))
             (is (eq :activated (ailh-kernel:plugin-state plugin))
                 "~A plugin ~S must be started" label
                 (ailh-kernel:plugin-id plugin)))
           report)
      (when host
        (ailh-boot:bootstrap-shutdown host)
        (is (ailh-boot:bootstrap-shutdown-p host)
            "~A host must shut down" label)
        (is (eq :shutdown (ailh-boot:bootstrap-host-state host))
            "~A host state must be shutdown" label)
        (is (eq :stopped (ailh-kernel:kernel-state
                          (ailh-boot:bootstrap-host-kernel host)))
            "~A kernel must be stopped" label)
        (is (null (ailh-boot:bootstrap-host-service-ids host))
            "~A host services must be disposed" label)
        (dolist (plugin (ailh-kernel:kernel-plugins
                         (ailh-boot:bootstrap-host-kernel host)))
          (is (not (eq :activated (ailh-kernel:plugin-state plugin)))
              "~A plugin ~S must stop on shutdown" label
              (ailh-kernel:plugin-id plugin)))))))

(test all-plugin-compliance-tree-boot-matrix-core-bundles
  (%all-plugin-compliance-with-temp-dir (directory)
    (let ((catalog (ailh-boot:default-core-plugin-catalog)))
      (dolist (bundle (ailh-boot:core-plugin-catalog-bundle-ids catalog))
        (let* ((selection (if (eq bundle :core-base)
                              '(:core-base)
                              (list :core-base bundle)))
               (pathname (merge-pathnames
                          (format nil "bundle-~(~A~).sexp" bundle)
                          directory)))
          (%all-plugin-compliance-write-text
           pathname
           (format nil "(:id \"compliance-bundle-~(~A~)\" :configuration (:workspace-root ~S :workspace-directory ~S :session-directory nil :start-plugins t) :bundles ~S)~%"
                   bundle (namestring directory) (namestring directory)
                   selection))
          (let ((profile (test-compose-bootstrap-profile
                          :profile-path pathname
                          :base-directory directory
                          :schema-domain :profile)))
            (%all-plugin-compliance-boot-profile-and-verify
             profile (format nil "core bundle ~S" bundle))))))))

(test all-plugin-compliance-tree-boot-matrix-shipped-compositions
  (%all-plugin-compliance-with-temp-dir (directory)
    (dolist (composition (test-bootstrap-profile-names))
      (let ((profile (test-compose-bootstrap-profile
                      :composition composition
                      :base-directory directory
                      :schema-domain :profile)))
        (%all-plugin-compliance-boot-profile-and-verify
         profile (format nil "profile composition ~S" composition))))))

(defun %all-plugin-compliance-proper-list-p (value)
  (and (listp value)
       (handler-case (not (null (list-length value)))
         (error () nil))))

(defun %all-plugin-compliance-keyword-plist-p (form)
  (and (%all-plugin-compliance-proper-list-p form)
       (evenp (length form))
       (loop for (key nil) on form by #'cddr always (keywordp key))))

(defun %all-plugin-compliance-placeholder-path-p (value)
  (and (stringp value)
       (>= (length value) 9)
       (string= "/path/to/" (subseq value 0 9))))

(defun %all-plugin-compliance-sanitize-profile-form (form workspace)
  (cond
    ((stringp form)
     (if (%all-plugin-compliance-placeholder-path-p form)
         (namestring workspace)
         form))
    ((and (consp form) (%all-plugin-compliance-keyword-plist-p form))
     (loop for (key value) on form by #'cddr
           append (cond
                    ((eq key :start-p) (list key nil))
                    ((and (eq key :command)
                          (%all-plugin-compliance-placeholder-path-p value))
                     (list key "/bin/sh"))
                    (t (list key
                             (%all-plugin-compliance-sanitize-profile-form value workspace))))))
    ((consp form)
     (cons (%all-plugin-compliance-sanitize-profile-form (car form) workspace)
           (%all-plugin-compliance-sanitize-profile-form (cdr form) workspace)))
    (t form)))

(defun %all-plugin-compliance-profile-example-files ()
  (sort (remove-if-not
         (lambda (pathname)
           (uiop:string-suffix-p (file-namestring pathname) ".sexp.example"))
         (uiop:directory-files
          (merge-pathnames "examples/profiles/" (%all-plugin-compliance-root))))
        #'string<
        :key #'file-namestring))

(test all-plugin-compliance-tree-boot-matrix-shipped-profiles
  (%all-plugin-compliance-with-temp-dir (directory)
    (let ((examples (%all-plugin-compliance-profile-example-files)))
      (is (= 11 (length examples)))
      (dolist (example examples)
        (let* ((form (test-read-safe-bootstrap-profile-file example))
               (sanitized (%all-plugin-compliance-sanitize-profile-form form directory))
               (pathname (merge-pathnames
                          (format nil "~A.sexp" (pathname-name example))
                          directory))
               (profile nil))
          (with-open-file (stream pathname
                                  :direction :output
                                  :if-exists :supersede
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
            (write sanitized :stream stream)
            (terpri stream))
          (setf profile (test-compose-bootstrap-profile
                         :profile-path pathname
                         :base-directory directory
                         :schema-domain :profile))
          (%all-plugin-compliance-boot-profile-and-verify
           profile (format nil "example profile ~A" (file-namestring example))))))))

(test all-plugin-compliance-tree-boot-matrix-alternate-providers
  (let ((catalog (ailh-boot:default-core-plugin-catalog)))
    (let* ((all-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog))
           (bundle-union
             (remove-duplicates
              (loop for bundle in (ailh-boot:core-plugin-catalog-bundles catalog)
                    append (copy-list (getf bundle :plugin-ids)))
              :test #'eq))
           (missing (%all-plugin-compliance-sort-strings
                     (mapcar #'symbol-name
                             (set-difference all-ids bundle-union :test #'eq)))))
      (is (equal '("PROVIDER/ATTACHMENT-FILE"
                   "PROVIDER/CONTENT-FILE"
                   "PROVIDER/PERSISTENCE-FILE"
                   "PROVIDER/PERSISTENCE-POSTGRES"
                   "PROVIDER/PERSISTENCE-SQLITE"
                   "PROVIDER/SESSION-FILE")
                 missing))
      (%all-plugin-compliance-with-temp-dir (directory)
        (let* ((selection (ailh-boot:core-plugin-catalog-bundle-ids catalog))
               (pathname (merge-pathnames "alternate-providers.sexp" directory)))
          (%all-plugin-compliance-write-text
           pathname
           (format nil "(:id \"compliance-alternate-providers\" :configuration (:workspace-root ~S :workspace-directory ~S :session-directory nil :start-plugins t) :bundles ~S :plugins ((:id :provider/content-memory :plugin :provider/content-file :replace t :config (:directory ~S)) (:id :provider/attachment-memory :plugin :provider/attachment-file :replace t :config (:directory ~S)) (:id :provider/session-memory :plugin :provider/session-file :replace t :config (:directory ~S)) (:id :provider/persistence-memory :plugin :provider/persistence-file :replace t :config (:directory ~S))))~%"
                   (namestring directory) (namestring directory) selection
                   (namestring directory) (namestring directory)
                   (namestring directory) (namestring directory)))
          (let* ((profile (test-compose-bootstrap-profile
                           :profile-path pathname
                           :base-directory directory
                           :schema-domain :profile))
                 (tree (test-bootstrap-profile-plugin-tree profile)))
            (dolist (provider '(:provider/content-file
                                :provider/attachment-file
                                :provider/session-file
                                :provider/persistence-file))
              (is (member provider (getf tree :plugin-ids) :test #'eq)))
            (dolist (provider '(:provider/content-memory
                                :provider/attachment-memory
                                :provider/session-memory
                                :provider/persistence-memory))
              (is (not (member provider (getf tree :plugin-ids) :test #'eq))))
            (%all-plugin-compliance-boot-profile-and-verify
             profile "alternate storage provider tree")))))))
