(in-package #:ailh-tests)

(in-suite :ailh-architecture)

(defun %all-plugin-boundary-script ()
  (namestring
   (merge-pathnames "scripts/check-all-plugin-boundaries.sh"
                    (asdf:system-source-directory "ailh"))))

(defun %run-all-plugin-boundary-check (arguments)
  (sb-ext:with-timeout 30
    (multiple-value-bind (output error-output code)
        (uiop:run-program (cons (%all-plugin-boundary-script) arguments)
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (values code output error-output))))

(defmacro %all-plugin-boundary-with-temp-dir ((directory) &body body)
  (let ((raw (gensym "RAW"))
        (base (gensym "BASE")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "ailisp-harness-all-plugin-boundary-~D-~D/"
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

(defun %all-plugin-boundary-write-file (directory relative content)
  (let ((pathname (merge-pathnames relative directory)))
    (ensure-directories-exist pathname)
    (with-open-file (stream pathname
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (write-string content stream))
    pathname))

(defun %all-plugin-boundary-write-package (directory relative name &rest options)
  (%all-plugin-boundary-write-file
   directory relative
   (format nil "(defpackage #:~A~%  (:use #:cl)~%~{  ~A~%~})~%"
           name options)))

(defun %all-plugin-boundary-contract-form
    (id &key owner interface implementations consumers required)
  (list :id id
        :contract-version "1.0"
        :status :active
        :kind :core-service
        :category nil
        :owner-system owner
        :interface-system interface
        :implementation-systems implementations
        :provider-plugin nil
        :required-services required
        :optional-services nil
        :consumer-systems consumers
        :composition-systems nil
        :events '(:kernel/service-available)
        :protected nil
        :permissions nil
        :notes nil))

(defun %all-plugin-boundary-write-contracts (directory contracts)
  (%all-plugin-boundary-write-file
   directory "docs/service-contracts.sexp"
   (format nil "(:schema :ailh-service-contract-inventory-v1~% :schema-version 1~% :contracts ~S)~%"
           contracts)))

(test all-plugin-boundary-guard-passes-repository
  (multiple-value-bind (code output error-output)
      (%run-all-plugin-boundary-check nil)
    (is (= 0 code))
    (is (search "All-Plugin boundary check: 48 production packages, 1 plugin packages, 1 plugin manifests" output))
    (is (search "Roles: protocol=11 host/application=8 core=25 protocol/provider=4 plugin=1" output))
    (is (search "Host allowlist: 8 reviewed packages" output))
    (is (search "ailh-application, ailh-boot, ailh-cli, ailh-control, ailh-dsl, ailh-management, ailh-protocols, ailh-services" output))
    (is (search "Host core plugin exceptions: none" output))
    (is (search "Package cycles: none" output))
    (is (search "Plugin manifest cycles: none" output))
    (is (search "Service contracts: 69 (active=69, reserved=0, planned=0)" output))
    (is (search "Service contract dependency cycles: none" output))
    (is (search "Violations: none" output))
    (is (string= "" error-output))))

(test all-plugin-boundary-guard-audits-host-core-plugin-exceptions
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform")
    (%all-plugin-boundary-write-package directory "src/ailh-services/package.lisp"
                                        "ailh-services")
    (%all-plugin-boundary-write-package directory "src/ailh-orchestration-runtime/package.lisp"
                                        "ailh-orchestration-runtime")
    (%all-plugin-boundary-write-file
     directory "src/boot/core-catalog.lisp"
     "(in-package #:ailh-boot)
(defun builtin-core-plugin-manifests ()
  (flet ((manifest (id factory description) (list :id id :factory factory :description description)))
    (list (manifest :core/orchestration \"AILH-ORCHESTRATION-RUNTIME:MAKE-ORCHESTRATION-RUNTIME-CORE-PLUGIN\" \"Orchestration\"))))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 0 code))
      (is (search "Host core plugin exceptions: none" output))
      (is (search "Violations: none" output))
      (is (string= "" error-output)))
    (%all-plugin-boundary-write-file
     directory "src/boot/core-catalog.lisp"
     "(in-package #:ailh-boot)
(defun builtin-core-plugin-manifests ()
  (flet ((manifest (id factory description) (list :id id :factory factory :description description)))
    (list (manifest :core/orchestration \"AILH-ORCHESTRATION-RUNTIME:MAKE-ORCHESTRATION-RUNTIME-CORE-PLUGIN\" \"Orchestration\")
          (manifest :core/unreviewed \"AILH-SERVICES:MAKE-UNREVIEWED-CORE-PLUGIN\" \"Unreviewed\"))))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "unreviewed-host-core-plugin" output))
      (is (search "ailh-services -> core/unreviewed" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-service-contract-context-key-fields
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform")
    (%all-plugin-boundary-write-package directory "src/ailh-llm/package.lisp"
                                        "ailh-llm")
    (%all-plugin-boundary-write-package directory "src/ailh-services/package.lisp"
                                        "ailh-services")
    ;; Reintroduced context-key fields are rejected as unknown contract fields.
    (%all-plugin-boundary-write-contracts
     directory
     (list (append (%all-plugin-boundary-contract-form
                    :model-gateway
                    :owner "ailh-llm"
                    :interface "ailh-llm")
                   (list :context-key :ailh-llm/model-gateway))))
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "unknown-service-contract-field" output))
      (is (search "CONTEXT-KEY" output))
      (is (search "model-gateway" output))
      (is (string= "" error-output)))
    (%all-plugin-boundary-write-contracts
     directory
     (list (%all-plugin-boundary-contract-form
            :model-gateway
            :owner "ailh-llm"
            :interface "ailh-llm")))
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/consumer.lisp"
     "(in-package #:ailh-services)
(defun bad-context-read (context)
  (ailh-kernel:context-get context :ailh-llm/model-gateway nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (search "src/ailh-services/consumer.lisp" output))
      (is (search "ailh-llm/model-gateway" output))
      (is (string= "" error-output)))
    ;; Constants that alias a service context key are still rejected.
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/consumer.lisp"
     "(in-package #:ailh-services)
(defparameter +runtime-gateway-key+ :ailh-llm/model-gateway)
(defun bad-indirect-context-read (context)
  (ailh-kernel:context-get context +runtime-gateway-key+ nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (string= "" error-output)))
    ;; Plugin lifecycle files are not exempt either.
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/plugin.lisp"
     "(in-package #:ailh-services)
(defun compatibility-binding-read (context)
  (ailh-kernel:context-get context :ailh-llm/model-gateway nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (search "src/ailh-services/plugin.lisp" output))
      (is (string= "" error-output)))
    ;; Dynamic context keys are rejected outside kernel/context.lisp.
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/plugin.lisp"
     "(in-package #:ailh-services)
(defun dynamic-context-read (context key)
  (ailh-kernel:context-get context key nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (search "dynamic context key" output))
      (is (string= "" error-output)))
    ;; The removed runtime pointer key is rejected as a service-like read.
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/consumer.lisp"
     "(in-package #:ailh-services)
(defun legacy-runtime-read (context)
  (ailh-kernel:context-get context :ailh-services/runtime nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (search "ailh-services/runtime" output))
      (is (string= "" error-output)))
    ;; The removed credential-provider context key is rejected as service-like.
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/consumer.lisp"
     "(in-package #:ailh-services)
(defun legacy-credential-read (context)
  (ailh-kernel:context-get context :ailh-llm-providers/credential-provider nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (search "ailh-llm-providers/credential-provider" output))
      (is (string= "" error-output)))
    ;; Removed hook and adapter context keys are rejected as service-like.
    (dolist (key '(:approval-hook
                   :question-hook
                   :security-governance-hooks
                   :browser-adapter
                   :computer-use-adapter))
      (%all-plugin-boundary-write-file
       directory "src/ailh-services/consumer.lisp"
       "(in-package #:ailh-services)
(defun ok () t)
")
      (%all-plugin-boundary-write-file
       directory "src/ailh-services/plugin.lisp"
       (format nil "(in-package #:ailh-services)
(defun legacy-injection-read (context)
  (ailh-kernel:context-get context ~S nil))
" key))
      (multiple-value-bind (code output error-output)
          (%run-all-plugin-boundary-check (list (namestring directory)))
        (is (= 1 code))
        (is (search "context-key-bypasses-service-registry" output))
        (is (search (string-downcase (symbol-name key)) output))
        (is (string= "" error-output))))
    ;; Arbitrary non-infrastructure injection keys are rejected.
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/consumer.lisp"
     "(in-package #:ailh-services)
(defun ok () t)
")
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/plugin.lisp"
     "(in-package #:ailh-services)
(defun arbitrary-injection-read (context)
  (ailh-kernel:context-get context :custom-injection nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (search "custom-injection" output))
      (is (string= "" error-output)))
    ;; The diagnostics infrastructure key is restricted to kernel diagnostics.
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/consumer.lisp"
     "(in-package #:ailh-services)
(defun ok () t)
")
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/plugin.lisp"
     "(in-package #:ailh-services)
(defun diagnostics-read (context)
  (ailh-kernel:context-get context :ailh-kernel/diagnostics nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (search "ailh-kernel/diagnostics" output))
      (is (string= "" error-output)))
    ;; Legacy context key access is rejected even inside kernel source files.
    (%all-plugin-boundary-write-file
     directory "src/ailh-services/plugin.lisp"
     "(in-package #:ailh-services)
(defun ok () t)
")
    (%all-plugin-boundary-write-file
     directory "src/kernel/diagnostics.lisp"
     "(in-package #:ailh-kernel)
(defun diagnostics-sink (context)
  (ailh-kernel:context-get context :ailh-kernel/diagnostics nil))
")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "context-key-bypasses-service-registry" output))
      (is (search "src/kernel/diagnostics.lisp" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-service-contract-implementation-edge
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform")
    (%all-plugin-boundary-write-package directory "src/ailh-llm/package.lisp"
                                        "ailh-llm"
                                        "(:import-from #:ailh-platform #:x)")
    (%all-plugin-boundary-write-package directory "src/ailh-llm-providers/package.lisp"
                                        "ailh-llm-providers"
                                        "(:import-from #:ailh-llm #:x)")
    (%all-plugin-boundary-write-package directory "src/ailh-services/package.lisp"
                                        "ailh-services"
                                        "(:import-from #:ailh-llm #:x)"
                                        "(:import-from #:ailh-llm-providers #:x)")
    (%all-plugin-boundary-write-contracts
     directory
     (list (%all-plugin-boundary-contract-form
            :model-gateway
            :owner "ailh-llm"
            :interface "ailh-llm"
            :implementations '("ailh-llm-providers")
            :consumers '("ailh-services"))))
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "service-contract-consumer-implementation-boundary" output))
      (is (search "ailh-services -> ailh-llm-providers" output))
      (is (search "[contract model-gateway]" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-service-contract-interface-edge
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform")
    (%all-plugin-boundary-write-package directory "src/ailh-llm/package.lisp"
                                        "ailh-llm")
    (%all-plugin-boundary-write-package directory "src/ailh-services/package.lisp"
                                        "ailh-services"
                                        "(:import-from #:ailh-platform #:x)")
    (%all-plugin-boundary-write-contracts
     directory
     (list (%all-plugin-boundary-contract-form
            :model-gateway
            :owner "ailh-llm"
            :interface "ailh-llm"
            :consumers '("ailh-services"))))
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "service-contract-consumer-interface-boundary" output))
      (is (search "ailh-services -> ailh-llm" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-service-contract-cycle
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform")
    (%all-plugin-boundary-write-contracts
     directory
     (list (%all-plugin-boundary-contract-form
            :a
            :owner "ailh-platform"
            :interface "ailh-platform"
            :required '(:b))
           (%all-plugin-boundary-contract-form
            :b
            :owner "ailh-platform"
            :interface "ailh-platform"
            :required '(:a))))
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "Service contract dependency cycles: 1" output))
      (is (search "a -> b -> a" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-unclassified-package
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
      (is (search "Violations: 1" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-capability-host-import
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
      (is (search "Violations: 1" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-plugin-host-import
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform")
    (%all-plugin-boundary-write-package directory "src/ailh-kernel/package.lisp"
                                        "ailh-kernel"
                                        "(:import-from #:ailh-platform #:x)")
    (%all-plugin-boundary-write-package directory "src/ailh-services/package.lisp"
                                        "ailh-services"
                                        "(:import-from #:ailh-kernel #:x)")
    (%all-plugin-boundary-write-package directory "examples/plugins/demo/package.lisp"
                                        "demo-plugin"
                                        "(:import-from #:ailh-services #:x)")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "plugin-host-boundary" output))
      (is (search "demo-plugin -> ailh-services" output))
      (is (search "Violations: 1" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-protocol-capability-import
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform")
    (%all-plugin-boundary-write-package directory "src/ailh-tools/package.lisp"
                                        "ailh-tools"
                                        "(:import-from #:ailh-platform #:x)")
    (%all-plugin-boundary-write-package directory "src/ailh-kernel/package.lisp"
                                        "ailh-kernel"
                                        "(:import-from #:ailh-tools #:x)")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "protocol-boundary" output))
      (is (search "ailh-kernel -> ailh-tools" output))
      (is (search "Violations: 1" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-package-cycle
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform"
                                        "(:import-from #:ailh-kernel #:x)")
    (%all-plugin-boundary-write-package directory "src/ailh-kernel/package.lisp"
                                        "ailh-kernel"
                                        "(:import-from #:ailh-platform #:x)")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "Package cycles: 1" output))
      (is (search "ailh-kernel -> ailh-platform -> ailh-kernel" output))
      (is (string= "" error-output)))))

(test all-plugin-boundary-guard-rejects-plugin-manifest-cycle
  (%all-plugin-boundary-with-temp-dir (directory)
    (%all-plugin-boundary-write-package directory "src/ailh-platform/package.lisp"
                                        "ailh-platform")
    (%all-plugin-boundary-write-file
     directory "examples/plugins/a/plugin.sexp"
     "(:id :a :system \"a\" :factory \"A\" :version \"1.0.0\" :manifest-version 2 :dependencies (:required (:b) :optional nil))\n")
    (%all-plugin-boundary-write-file
     directory "examples/plugins/b/plugin.sexp"
     "(:id :b :system \"b\" :factory \"B\" :version \"1.0.0\" :manifest-version 2 :dependencies (:required (:a) :optional nil))\n")
    (multiple-value-bind (code output error-output)
        (%run-all-plugin-boundary-check (list (namestring directory)))
      (is (= 1 code))
      (is (search "Plugin manifest cycles: 1" output))
      (is (search "a -> b -> a" output))
      (is (string= "" error-output)))))

(test all-plugin-compatibility-matrix-is-linked-and-current
  (let* ((root (asdf:system-source-directory "ailh"))
         (matrix-path (merge-pathnames "docs/all-plugin-compatibility-matrix.md" root))
         (architecture-path (merge-pathnames "docs/architecture.md" root))
         (developer-path (merge-pathnames "docs/developer-guide.md" root)))
    (is (probe-file matrix-path) "All-Plugin compatibility matrix must exist")
    (let ((matrix (uiop:read-file-string matrix-path))
          (architecture (uiop:read-file-string architecture-path))
          (developer (uiop:read-file-string developer-path)))
      (is (search "**Preserved**" matrix))
      (is (search "**Current composition**" matrix))
      (is (search "**Versioned breaking change**" matrix))
      (is (search "all-plugin-compatibility-matrix.md" architecture))
      (is (search "all-plugin-compatibility-matrix.md" developer)))))

(test all-plugin-boundary-guard-usage
  (multiple-value-bind (code output error-output)
      (%run-all-plugin-boundary-check '("--help"))
    (is (= 0 code))
    (is (search "Usage: scripts/check-all-plugin-boundaries.sh" output))
    (is (string= "" error-output)))
  (multiple-value-bind (code output error-output)
      (%run-all-plugin-boundary-check '("--bogus"))
    (declare (ignore output))
    (is (= 2 code))
    (is (search "unknown argument" error-output)))
  (multiple-value-bind (code output error-output)
      (%run-all-plugin-boundary-check '("one" "two"))
    (declare (ignore output))
    (is (= 2 code))
    (is (search "at most one PROJECT_ROOT" error-output))))
