(in-package #:ailh-tests)

(in-suite :ailh-boot)

(test bootstrap-profile-resolves-layers-bundles-patches-and-errors
  (m24-with-temp-dir (directory)
    (let* ((parent (merge-pathnames "base.sexp" directory))
           (child (merge-pathnames "profile.sexp" directory))
           (patch (merge-pathnames "patch.sexp" directory))
           (unsafe (merge-pathnames "unsafe.sexp" directory))
           (invalid (merge-pathnames "invalid.sexp" directory)))
      (m24-write-file
       parent
       "(:id \"parent\" :version \"1.0.0\" :configuration (:max-turns 8 :approval-policy :ask :time-context (:enabled t)))")
      (m24-write-file
       child
       "(:id \"boot\" :version \"1.0.0\" :extends \"base.sexp\" :configuration (:max-turns 12) :bundles (:core-model))")
      (m24-write-file patch "(:configuration (:max-turns 20 :allow-network-p t))")
      (m24-write-file unsafe "(:id #.(error \"boom\"))")
      (m24-write-file invalid "(:unknown-key 1)")
      (let* ((resolved
               (test-compose-bootstrap-profile
                :profile-path child
                :patches (list patch)
                :base-directory directory
                :schema-domain :profile))
             (effective (test-bootstrap-profile-effective resolved))
             (layers (test-bootstrap-profile-layers resolved))
             (dump (test-bootstrap-profile-dump resolved))
             (tree (test-bootstrap-profile-plugin-tree resolved)))
        (is (test-bootstrap-profile-p resolved))
        (is (eq :boot (ailh-boot:composition-id resolved)))
        (is (= 20 (getf effective :max-turns)))
        (is (getf effective :allow-network-p))
        (is (eq t (getf (getf effective :time-context) :enabled)))
        (is (null (getf effective :disabled-plugin-bundles)))
        (is (member :core/model-gateway
                    (mapcar (lambda (row) (getf row :plugin))
                            (getf tree :rows))))
        (is (plusp (length layers)))
        (is (plusp (length (getf dump :layers))))
        (is (getf dump :lock-manifest)))
      (signals ailh-boot:invalid-bootstrap-profile
        (test-compose-bootstrap-profile
         :profile-path unsafe :base-directory directory
         :schema-domain :profile))
      (signals ailh-boot:invalid-bootstrap-profile
        (test-compose-bootstrap-profile
         :profile-path invalid :base-directory directory
         :schema-domain :profile))
      (signals ailh-boot:invalid-bootstrap-profile
        (test-compose-bootstrap-profile
         :composition :missing :base-directory directory
         :schema-domain :profile)))))


(test bootstrap-host-creates-kernel-catalog-boots-and-shuts-down-plugin-tree
  (let* ((profile (test-compose-bootstrap-profile
                   :composition :headless
                   :schema-domain :profile))
         (host (test-make-bootstrap-host :profile profile)))
    (is (typep host 'ailh-boot:bootstrap-host))
    (is (typep (ailh-boot:bootstrap-host-context host) 'context))
    (is (typep (ailh-boot:bootstrap-host-kernel host) 'kernel))
    (is (typep (ailh-boot:bootstrap-host-catalog host) 'ailh-kernel:plugin-catalog))
    (is (eq :created (ailh-boot:bootstrap-host-state host)))
    (test-activate-plugin-tree host :start t)
    (is (eq :started (ailh-boot:bootstrap-host-state host)))
    (is (eq :running (kernel-state (ailh-boot:bootstrap-host-kernel host))))
    (let* ((tree (ailh-boot:bootstrap-plugin-tree host))
           (model-gateway (find :core/model-gateway (getf tree :plugins)
                                :key (lambda (entry) (getf entry :id)))))
      (is (member :core/model-gateway (getf tree :start-order)))
      (is (eq :activated (getf model-gateway :status)))
      (let ((health (ailh-boot:bootstrap-host-health host)))
        (is (eq :started (getf health :bootstrap-state)))
        (is (getf (getf health :kernel-health) :ok))))
    (ailh-boot:bootstrap-shutdown host)
    (is (ailh-boot:bootstrap-shutdown-p host))
    (is (eq :shutdown (ailh-boot:bootstrap-host-state host)))
    (is (eq :stopped (kernel-state (ailh-boot:bootstrap-host-kernel host))))
    (is (eq host (ailh-boot:bootstrap-shutdown host)))
    (signals ailh-boot:bootstrap-state-error
      (ailh-boot:bootstrap-start host))
    (signals error
      (test-activate-plugin-tree host))))


(test bootstrap-host-launches-registered-modes-with-history-and-rollback
  (let* ((host (test-make-bootstrap-host))
         (calls '()))
    (ailh-boot:bootstrap-register-mode
     host :tui
     (lambda (host arguments)
       (push (list :tui host arguments) calls)
       :tui-result))
    (is (ailh-boot:bootstrap-mode-registered-p host :tui))
    (is (eq :tui-result
            (ailh-boot:bootstrap-launch-mode host :tui
                                            :arguments '(:width 80))))
    (is (eq :tui (ailh-boot:bootstrap-host-mode host)))
    (is (equal '(:tui) (ailh-boot:bootstrap-host-mode-history host)))
    (is (eq host (second (first calls))))
    (signals ailh-boot:bootstrap-mode-error
      (ailh-boot:bootstrap-launch-mode host :missing))
    (signals ailh-boot:bootstrap-mode-error
      (ailh-boot:bootstrap-register-mode
       host :tui (lambda (host arguments)
                   (declare (ignore host arguments)))))
    (ailh-boot:bootstrap-register-mode
     host :tui
     (lambda (host arguments)
       (declare (ignore host arguments))
       :replacement)
     :replace t)
    (is (eq :replacement
            (ailh-boot:bootstrap-launch-mode host :tui)))
    (let ((previous (ailh-boot:bootstrap-host-mode host)))
      (signals error
        (ailh-boot:bootstrap-launch-mode
         host :failing
         :launcher (lambda (host arguments)
                     (declare (ignore host arguments))
                     (error "mode failed"))))
      (is (eq previous (ailh-boot:bootstrap-host-mode host))))
    (is (ailh-boot:bootstrap-unregister-mode host :tui))
    (is (not (ailh-boot:bootstrap-mode-registered-p host :tui)))
    (ailh-boot:bootstrap-shutdown host)
    (signals ailh-boot:bootstrap-state-error
      (ailh-boot:bootstrap-launch-mode
       host :tui
       :launcher (lambda (host arguments)
                   (declare (ignore host arguments))
                   :never)))))

(test bootstrap-profile-integration-and-service-mode-launch
  (let* ((context (make-context))
         (config (make-runtime-config
                  :workspace-root (uiop:getcwd)
                  :workspace-directory (uiop:getcwd)))
         (runtime (make-runtime
                   :context context
                   :config config
                   :service-registry
                   (make-test-runtime-services context config)))
         (profile (make-headless-profile
                   :id "boot-integration"
                   :context context
                   :runtime runtime))
         (host (ailh-services:headless-profile-bootstrap-host profile))
         (service (ailh-services:make-profile-application-service profile)))
    (is (typep host 'ailh-boot:bootstrap-host))
    (is (eq (headless-profile-context profile)
            (ailh-boot:bootstrap-host-context host)))
    (is (eq (headless-profile-kernel profile)
            (ailh-boot:bootstrap-host-kernel host)))
    (is (eq host (ailh-services:application-service-bootstrap-host service)))
    (is (eq :headless-result
            (ailh-services:application-service-launch-mode
             service :headless
             :launcher (lambda (boot-host arguments)
                         (declare (ignore boot-host arguments))
                         :headless-result))))
    (is (eq :headless (ailh-boot:bootstrap-host-mode host)))
    (is (equal '(:headless)
               (ailh-boot:bootstrap-host-mode-history host)))
    (ignore-errors (runtime-close (headless-profile-runtime profile)))))

(test core-plugin-catalog-defaults-bundles-and-report
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptors (ailh-boot:core-plugin-catalog-descriptors catalog))
         (report (ailh-boot:core-plugin-catalog-report catalog))
         (assembly (ailh-boot:core-plugin-bundle-assembly catalog)))
    (is (= 57 (length descriptors)))
    (is (every (lambda (descriptor)
                 (eq :built-in
                     (ailh-kernel:plugin-descriptor-source-type descriptor)))
               descriptors))
    (is (equal '(:core/prompt-registry
                 :core/workspace-instructions
                 :core/context-budgets
                 :core/context-compaction
                 :core/context
                 :core/content-store
                 :provider/content-memory
                 :provider/content-file
                 :core/attachment-store
                 :provider/attachment-memory
                 :provider/attachment-file
                 :core/session
                 :provider/session-memory
                 :provider/session-file
                 :core/persistence
                 :provider/persistence-memory
                 :provider/persistence-file
                 :provider/persistence-postgres
                 :provider/persistence-sqlite
                 :core/security-manager
                 :core/identity
                 :core/execution-usage-ledger
                 :core/execution-service
                 :core/execution
                 :provider/execution-local-process
                 :provider/execution-terminal
                 :provider/execution-browser
                 :provider/execution-computer
                 :provider/execution-worktree
                 :provider/browser-adapter
                 :provider/computer-use-adapter
                 :core/tool-registry
                 :provider/tool-approval-provider
                 :provider/question-provider
                 :core/tool-executor
                 :core/builtin-tools
                 :core/mcp
                 :core/lsp
                 :core/model-gateway
                 :core/agent-registry
                 :core/agent-loop
                 :core/run-manager
                 :core/workspace
                 :core/task
                 :core/memory
                 :core/observability
                 :core/skills
                 :core/workflow
                 :core/orchestration-scheduler
                 :core/subagent-manager
                 :core/orchestration
                 :core/credential-provider
                 :provider/deepseek
                 :provider/openai-compatible
                 :provider/anthropic
                 :provider/gemini
                 :core/example)
               (ailh-boot:core-plugin-catalog-plugin-ids catalog)))
    (is (equal '(:core-base :core-context :core-storage :core-tools
                 :core-integrations :core-execution :core-model
                 :core-observability :core-skills :core-orchestration
                 :core-providers :core-memory :core-example)
               (ailh-boot:core-plugin-catalog-bundle-ids catalog)))
    (is (equal '(:core-base)
               (getf (ailh-boot:core-plugin-bundle-assembly catalog
                                                            :disabled-bundles
                                                            '(:core-context :core-tools
                                                              :core-execution :core-model))
                     :bundles)))
    (is (getf report :ok))
    (is (null (getf report :issues)))
    (is (eq :built-in (getf report :source-type)))
    (is (= 57 (length (getf report :plugins))))
    (is (equal '(:core-base :core-model :core-providers)
               (ailh-boot:core-plugin-descriptor-bundle-ids
                catalog :core/model-gateway)))
    (is (getf assembly :ok))
    (is (equal '(:core/prompt-registry
                 :core/workspace-instructions
                 :core/context-budgets
                 :core/context-compaction
                 :core/content-store
                 :provider/content-memory
                 :core/attachment-store
                 :provider/attachment-memory
                 :core/context
                 :core/session
                 :provider/session-memory
                 :core/persistence
                 :provider/persistence-memory
                 :core/security-manager
                 :core/identity
                 :core/execution-usage-ledger
                 :core/execution-service
                 :provider/execution-local-process
                 :provider/execution-terminal
                 :provider/execution-browser
                 :provider/execution-computer
                 :provider/execution-worktree
                 :provider/browser-adapter
                 :provider/computer-use-adapter
                 :core/execution
                 :core/tool-registry
                 :provider/tool-approval-provider
                 :provider/question-provider
                 :core/tool-executor
                 :core/credential-provider
                 :core/model-gateway
                 :core/agent-registry
                 :core/agent-loop
                 :core/run-manager
                 :core/workspace
                 :core/task)
               (getf assembly :plugin-ids)))
    (is (<= (length (getf assembly :descriptors)) 57))
    (signals ailh-boot:core-plugin-bundle-error
      (ailh-boot:assemble-core-plugin-bundles catalog :bundles '(:missing-bundle)))))

(test core-plugin-catalog-detects-duplicates-conflicts-and-incompatibility
  (let* ((descriptor
           (ailh-kernel:make-plugin-descriptor
            :id :core/probe
            :system "ailh-plugin-hello"
            :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
            :source-type :built-in
            :version "1.0.0"
            :kernel-min-version "0.3.1"))
         (external
           (ailh-kernel:make-plugin-descriptor
            :id :core/probe
            :system "ailh-plugin-hello"
            :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
            :version "1.0.0"
            :kernel-min-version "0.3.1"))
         (future
           (ailh-kernel:make-plugin-descriptor
            :id :core/future
            :system "ailh-plugin-hello"
            :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
            :source-type :built-in
            :version "1.0.0"
            :kernel-min-version "999.0.0"))
         (bundle (list :id :core-probe :plugin-ids '(:core/probe)
                       :default-enabled-p t))
         (catalog (ailh-boot:make-core-plugin-catalog
                   :descriptors (list descriptor) :bundles (list bundle)))
         (report (ailh-boot:core-plugin-catalog-report
                  catalog :external-descriptors (list external)))
         (incompatible (ailh-boot:core-plugin-catalog-report
                        (ailh-boot:make-core-plugin-catalog
                         :descriptors (list future)
                         :bundles (list (list :id :core-future
                                              :plugin-ids '(:core/future)
                                              :default-enabled-p t))))))
    (is (eq :external
            (ailh-kernel:plugin-descriptor-source-type external)))
    (is (not (getf report :ok)))
    (is (some (lambda (issue)
                (and (eq :duplicate-plugin-id (getf issue :issue))
                     (eq :core/probe (getf issue :plugin-id))))
              (getf report :issues)))
    (is (not (getf incompatible :ok)))
    (is (some (lambda (issue)
                (eq :runtime-too-old (getf issue :issue)))
              (getf incompatible :issues)))
    (signals ailh-boot:invalid-core-plugin-catalog
      (ailh-boot:make-core-plugin-catalog
       :descriptors (list descriptor descriptor)))
    (signals ailh-boot:invalid-core-plugin-catalog
      (ailh-boot:make-core-plugin-catalog :descriptors (list external)))))

(test core-plugin-bundle-assembly-orders-and-reports-drain-issues
  (let* ((a (ailh-kernel:make-plugin-descriptor
             :id :core/a :system "s" :factory "f"
             :source-type :built-in :required-dependencies '(:core/b)))
         (b (ailh-kernel:make-plugin-descriptor
             :id :core/b :system "s" :factory "f"
             :source-type :built-in :required-dependencies '(:core/a)))
         (deps (ailh-kernel:make-plugin-descriptor
                :id :core/dependent :system "s" :factory "f"
                :source-type :built-in :required-dependencies '(:core/base)))
         (base (ailh-kernel:make-plugin-descriptor
                :id :core/base :system "s" :factory "f"
                :source-type :built-in))
         (cycle-catalog
           (ailh-boot:make-core-plugin-catalog
            :descriptors (list a b)
            :bundles (list (list :id :core-cycle
                                 :plugin-ids '(:core/a :core/b)
                                 :default-enabled-p t))))
         (order-catalog
           (ailh-boot:make-core-plugin-catalog
            :descriptors (list deps base)
            :bundles (list (list :id :core-order
                                 :plugin-ids '(:core/dependent :core/base)
                                 :default-enabled-p t))))
         (missing-catalog
           (ailh-boot:make-core-plugin-catalog
            :descriptors (list deps)
            :bundles (list (list :id :core-missing
                                 :plugin-ids '(:core/dependent)
                                 :default-enabled-p t)))))
    (is (some (lambda (issue)
                (eq :dependency-cycle (getf issue :issue)))
              (getf (ailh-boot:core-plugin-bundle-assembly cycle-catalog)
                    :issues)))
    (let ((ordered (ailh-boot:assemble-core-plugin-bundles order-catalog)))
      (is (equal '(:core/base :core/dependent)
                 (mapcar #'ailh-kernel:plugin-descriptor-id ordered))))
    (is (some (lambda (issue)
                (and (eq :missing-dependency (getf issue :issue))
                     (eq :core/base (getf issue :dependency))))
              (getf (ailh-boot:core-plugin-bundle-assembly missing-catalog)
                    :issues)))
    (is (getf (ailh-boot:core-plugin-bundle-assembly
               cycle-catalog :disabled-bundles '(:core-cycle))
              :ok))))

(test bootstrap-host-loads-built-in-core-plugin-bundles
  (let* ((context (ailh-kernel:make-context))
         (host nil))
    (unwind-protect
         (progn
           (setf host (test-make-bootstrap-host :context context))
           (is (typep (ailh-boot:bootstrap-host-core-catalog host)
                      'ailh-boot:core-plugin-catalog))
           (let ((loaded (ailh-boot:bootstrap-load-core-plugin-bundles
                          host :bundles '(:core-base))))
             (is (= 36 (length loaded)))
             (is (equal '(:core/prompt-registry
                          :core/workspace-instructions
                          :core/context-budgets
                          :core/context-compaction
                          :core/content-store
                          :provider/content-memory
                          :core/attachment-store
                          :provider/attachment-memory
                          :core/context
                          :core/session
                          :provider/session-memory
                          :core/persistence
                          :provider/persistence-memory
                          :core/security-manager
                          :core/identity
                          :core/execution-usage-ledger
                          :core/execution-service
                          :provider/execution-local-process
                          :provider/execution-terminal
                          :provider/execution-browser
                          :provider/execution-computer
                          :provider/execution-worktree
                          :provider/browser-adapter
                          :provider/computer-use-adapter
                          :core/execution
                          :core/tool-registry
                          :provider/tool-approval-provider
                          :provider/question-provider
                          :core/tool-executor
                          :core/credential-provider
                          :core/model-gateway
                          :core/agent-registry
                          :core/agent-loop
                                   :core/run-manager
                          :core/workspace
                          :core/task)
                        (mapcar #'ailh-kernel:plugin-descriptor-id loaded)))
             (let ((tree (ailh-boot:bootstrap-plugin-tree host)))
               (is (find :core/model-gateway (getf tree :catalog)
                         :key (lambda (entry) (getf entry :id))))
               (is (find :core/model-gateway (getf tree :plugins)
                         :key (lambda (entry) (getf entry :id))))
               (is (member :core/model-gateway
                           (getf tree :core-plugin-ids))))
             (is (eq :plugins-loaded (ailh-boot:bootstrap-host-state host)))
             (ailh-boot:bootstrap-start host)
             (is (eq :started (ailh-boot:bootstrap-host-state host)))
             (is (not (null (ailh-kernel:service-registry-find
                             (ailh-kernel:kernel-service-registry
                              (ailh-boot:bootstrap-host-kernel host))
                             :model-gateway))))
             (let* ((tree (ailh-boot:bootstrap-plugin-tree host))
                    (order (getf tree :start-order)))
               (is (< (position :core/agent-loop order)
                      (position :core/run-manager order)))
               (is (< (position :core/tool-registry order)
                      (position :core/tool-executor order))))
             (ailh-boot:bootstrap-shutdown host)
             (is (null (ailh-kernel:service-registry-find
                        (ailh-kernel:kernel-service-registry
                         (ailh-boot:bootstrap-host-kernel host))
                        :model-gateway)))))
      (when host
        (ignore-errors (ailh-boot:bootstrap-shutdown host))))))

(test bootstrap-profile-plugin-tree-defaults-patches-replace-and-diagnostics
  (m24-with-temp-dir (directory)
    (let* ((profile (merge-pathnames "profile.sexp" directory))
           (patch (merge-pathnames "patch.sexp" directory))
           (unknown-patch (merge-pathnames "unknown-patch.sexp" directory)))
      (m24-write-file
       profile
       "(:id \"plugin-tree\" :version \"1.0.0\" :configuration (:max-turns 4) :bundles (:core-base) :plugins ((:id :core/builtin-tools :plugin :core/builtin-tools :disabled t) (:id :core/tool-executor :plugin :core/tool-executor :configuration (:timeout 5))))")
      (m24-write-file
       patch
       "(:plugins ((:id :core/tool-executor :plugin :core/tool-executor :configuration (:timeout 9))))")
      (m24-write-file
       unknown-patch
       "(:plugins ((:id :missing :plugin :missing/plugin)))")
      (let* ((resolved
               (test-compose-bootstrap-profile
                :profile-path profile
                :patches (list patch)
                :base-directory directory
                :schema-domain :profile))
             (tree (test-bootstrap-profile-plugin-tree resolved))
             (disabled-row (ailh-boot:bootstrap-plugin-tree-find-row
                            tree :core/builtin-tools))
             (executor (ailh-boot:bootstrap-plugin-tree-find-row
                        tree :core/tool-executor))
             (effective (test-bootstrap-profile-effective resolved)))
        (is (test-bootstrap-profile-plugin-tree-explicit-p resolved))
        (is (= 4 (getf effective :max-turns)))
        (is (getf disabled-row :disabled))
        (is (not (getf disabled-row :active-p)))
        (is (not (member :core/builtin-tools (getf tree :active-row-ids))))
        (is (member :core/tool-executor (getf tree :active-row-ids)))
        (is (equal '(:timeout 9) (getf executor :config)))
        (let ((dump (test-bootstrap-profile-dump resolved)))
          (is (getf dump :plugin-tree))
          (is (getf dump :lock-manifest))))
      (signals ailh-boot:invalid-bootstrap-profile
        (test-compose-bootstrap-profile
         :profile-path profile
         :patches (list unknown-patch)
         :base-directory directory
         :schema-domain :profile))))
  (let ((only-model
          (test-compose-bootstrap-profile
           :profile-path nil
           :base-directory (uiop:getcwd)
           :schema-domain :profile
           :core-catalog (ailh-boot:default-core-plugin-catalog))))
    (is (null (test-bootstrap-profile-plugin-tree-explicit-p only-model)))
    (is (plusp (length (ailh-boot:bootstrap-plugin-tree-rows
                        (test-bootstrap-profile-plugin-tree only-model)))))))


(test bootstrap-host-activates-profile-plugin-tree-service-driven
  (let* ((workspace (uiop:temporary-directory))
         (hello-directory
           (asdf:system-relative-pathname "ailh" "examples/plugins/"))
         (hello-catalog
           (ailh-kernel:make-plugin-catalog
            :descriptors (ailh-kernel:discover-plugin-descriptors hello-directory)))
         (profile (merge-pathnames
                   (format nil "ailisp-harness-plugin-tree-profile-~D.sexp"
                           (random 1000000))
                   (uiop:temporary-directory)))
         (host nil))
    (unwind-protect
         (progn
           (with-open-file (stream profile
                                   :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
             (format stream "(:id \"plugin-activation\" :configuration (:workspace-root ~S :workspace-directory ~S :start-plugins t) :bundles (:core-model) :plugins ((:id :core/model-gateway :plugin :core/model-gateway :disabled t) (:id :hello-row :plugin :hello :config (:greeting \"Hi\" :recipient \"Ada\") :service-binding :hello/greeting)))~%"
                     (namestring workspace) (namestring workspace)))
           (let* ((resolved
                    (test-compose-bootstrap-profile
                     :profile-path profile
                     :base-directory workspace
                     :catalog hello-catalog
                     :schema-domain :profile))
                  (tree (test-bootstrap-profile-plugin-tree resolved))
                  (context (make-context)))
             (setf host (test-make-bootstrap-host
                         :context context
                         :catalog hello-catalog
                         :profile-plugin-tree tree))
             (let ((report (test-activate-plugin-tree
                            host :start t)))
               (is (getf report :ok))
               (is (equal '(:hello-row) (getf report :active-row-ids)))
               (is (member :hello (getf report :loaded-plugin-ids)))
               (is (not (member :core/model-gateway
                                (getf report :loaded-plugin-ids))))
               (is (eq :started (ailh-boot:bootstrap-host-state host)))
               (is (eq :activated
                       (plugin-state
                        (kernel-find-plugin
                         (ailh-boot:bootstrap-host-kernel host) :hello))))
               (is (string= "Hi, Ada!"
                            (hello-plugin-greeting
                             (kernel-find-plugin
                              (ailh-boot:bootstrap-host-kernel host) :hello))))
               (is (member :hello (getf report :start-order)))))
           (ignore-errors (ailh-boot:bootstrap-shutdown host))
           (setf host nil)
           ;; Activation order follows kernel dependencies, not row order.
           (flet ((start-order-for (candidate)
                    (let ((context (make-context)))
                      (let ((host (test-make-bootstrap-host
                                   :context context)))
                        (unwind-protect
                             (getf (test-activate-plugin-tree
                                    host :plugin-tree candidate :start t)
                                   :start-order)
                          (ignore-errors (ailh-boot:bootstrap-shutdown host)))))))
             (let* ((default
                      (test-compose-bootstrap-profile
                       :composition :headless
                       :base-directory workspace
                       :schema-domain :profile))
                    (tree (test-bootstrap-profile-plugin-tree default))
                    (reversed (copy-tree tree))
                    (forward-order (start-order-for tree))
                    (reverse-order
                      (start-order-for
                       (progn
                         (setf (getf reversed :rows)
                               (reverse (getf reversed :rows)))
                         reversed))))
               (is (equal forward-order reverse-order))
               (is (< (position :core/security-manager forward-order)
                      (position :core/tool-executor forward-order)))
               (is (< (position :core/agent-loop forward-order)
                      (position :core/run-manager forward-order))))))
      (when host
        (ignore-errors (ailh-boot:bootstrap-shutdown host)))
      (when (probe-file profile)
        (delete-file profile)))))

(test bootstrap-host-plugin-tree-rejects-unknown-plugin-row
  (let* ((tree (list :schema-version 1
                     :rows (list (list :id :missing-row
                                       :plugin :missing/plugin
                                       :config nil
                                       :disabled nil
                                       :active-p t))))
         (host (test-make-bootstrap-host)))
    (handler-case
        (progn
          (test-activate-plugin-tree host :plugin-tree tree)
          (fail "Expected unknown plugin row to fail."))
      (ailh-boot:composition-missing-plugin (condition)
        (is (eq :missing/plugin
                (ailh-boot:composition-error-plugin-id condition)))))
    (ignore-errors (ailh-boot:bootstrap-shutdown host))))


(test bootstrap-host-services-resolve-inject-replace-and-dispose
  (let ((host (test-make-bootstrap-host)))
    (ailh-boot:bootstrap-register-service
     host :host/alpha :value 41 :contract-version "1.2")
    (ailh-boot:bootstrap-register-service
     host :host/beta
     :dependencies '(:host/alpha)
     :inject '(:answer :host/alpha)
     :factory (lambda (dependencies context)
                (declare (ignore context))
                (1+ (getf dependencies :answer)))
     :scope :transient)
    (is (equal '(:host/alpha :host/beta)
               (ailh-boot:bootstrap-host-service-ids host)))
    (is (ailh-boot:bootstrap-service-bound-p host :host/alpha))
    (is (= 41 (ailh-boot:bootstrap-resolve-service
               host :host/alpha :contract-version "1.2")))
    (is (= 42 (ailh-boot:bootstrap-resolve-service
               host :host/beta :contract-version "1.0")))
    (is (equal '(:host/alpha 41 :host/beta 42)
               (ailh-boot:bootstrap-resolve-services
                host '(:host/alpha :host/beta))))
    (is (equal '(:host/alpha 41)
               (ailh-boot:bootstrap-resolve-services
                host '(:host/alpha "1.2"))))
    (signals ailh-boot:bootstrap-service-error
      (ailh-boot:bootstrap-register-service
       host :host/alpha :value 99))
    (handler-case
        (progn
          (ailh-boot:bootstrap-resolve-service
           host :host/alpha :contract-version "2.0")
          (fail "Expected contract mismatch."))
      (ailh-boot:bootstrap-service-error (condition)
        (is (eq :host/alpha
                (ailh-boot:bootstrap-service-error-service-id condition)))
        (is (string= "2.0"
                     (ailh-boot:bootstrap-service-error-required-contract-version
                      condition)))
        (is (string= "1.2"
                     (ailh-boot:bootstrap-service-error-available-contract-version
                      condition)))
        (is (eq :bootstrap/provider-incompatible
                (ailh-boot:bootstrap-error-code condition)))))
    (handler-case
        (progn
          (ailh-boot:bootstrap-resolve-service host :host/missing)
          (fail "Expected missing service error."))
      (ailh-boot:bootstrap-service-error (condition)
        (is (eq :host/missing
                (ailh-boot:bootstrap-service-error-service-id condition)))
        (is (eq :bootstrap/missing-service
                (ailh-boot:bootstrap-error-code condition)))))
    (ailh-boot:bootstrap-register-service
     host :host/alpha :value 50 :contract-version "1.2" :replace t)
    (is (= 50 (ailh-boot:bootstrap-resolve-service host :host/alpha)))
    (is (ailh-boot:bootstrap-unregister-service host :host/beta))
    (is (not (ailh-boot:bootstrap-service-bound-p host :host/beta)))
    (is (null (ailh-boot:bootstrap-unregister-service host :host/beta)))
    (ailh-boot:bootstrap-shutdown host)
    (is (null (ailh-boot:bootstrap-host-service-ids host)))
    (is (null (service-registry-find
               (kernel-service-registry (ailh-boot:bootstrap-host-kernel host))
               :host/alpha)))))

(test bootstrap-host-modes-resolve-services-and-roll-back
  (let* ((host (test-make-bootstrap-host))
         (observed nil))
    (ailh-boot:bootstrap-register-service
     host :host/alpha :value :alpha-value :contract-version "1.2")
    (ailh-boot:bootstrap-register-service
     host :host/beta :value :beta-value :contract-version "1.0")
    (ailh-boot:bootstrap-register-mode
     host :serve
     (lambda (boot-host arguments)
       (declare (ignore boot-host arguments))
       (setf observed (ailh-boot:bootstrap-host-mode-services host))
       :served)
     :services '(:host/alpha "1.2" :host/beta))
    (is (equal '((:id :host/alpha :contract-version "1.2")
                 (:id :host/beta :contract-version nil))
               (ailh-boot:bootstrap-mode-required-services host :serve)))
    (is (eq :served (ailh-boot:bootstrap-launch-mode host :serve)))
    (is (equal '(:host/alpha :alpha-value :host/beta :beta-value) observed))
    (is (equal observed (ailh-boot:bootstrap-host-mode-services host)))
    ;; Explicit :SERVICES overrides the registered requirements.
    (setf observed nil)
    (ailh-boot:bootstrap-launch-mode
     host :serve
     :services '(:host/beta)
     :launcher (lambda (boot-host arguments)
                 (declare (ignore boot-host arguments))
                 (setf observed (ailh-boot:bootstrap-host-mode-services host))
                 :override))
    (is (equal '(:host/beta :beta-value) observed))
    ;; Missing service resolution fails before changing the current mode.
    (let ((history (ailh-boot:bootstrap-host-mode-history host)))
      (handler-case
          (progn
            (ailh-boot:bootstrap-launch-mode
             host :serve :services '(:host/missing))
            (fail "Expected missing mode service."))
        (ailh-boot:bootstrap-service-error (condition)
          (is (eq :host/missing
                  (ailh-boot:bootstrap-service-error-service-id condition)))
          (is (eq :serve (ailh-boot:bootstrap-service-error-mode condition)))
          (is (eq :bootstrap/missing-service
                  (ailh-boot:bootstrap-error-code condition)))))
      (is (equal history (ailh-boot:bootstrap-host-mode-history host)))
      (is (eq :serve (ailh-boot:bootstrap-host-mode host))))
    ;; A failing launcher restores mode, history, and resolved mode services.
    (let ((history (ailh-boot:bootstrap-host-mode-history host))
          (services (ailh-boot:bootstrap-host-mode-services host)))
      (signals error
        (ailh-boot:bootstrap-launch-mode
         host :broken
         :services '(:host/alpha)
         :launcher (lambda (boot-host arguments)
                     (declare (ignore boot-host arguments))
                     (error "synthetic mode failure"))))
      (is (eq :serve (ailh-boot:bootstrap-host-mode host)))
      (is (equal history (ailh-boot:bootstrap-host-mode-history host)))
      (is (equal services (ailh-boot:bootstrap-host-mode-services host))))
    (ailh-boot:bootstrap-shutdown host)))

(test bootstrap-host-shutdown-disposes-plugin-tree-in-reverse-dependency-order
  (let* ((host (test-make-bootstrap-host))
         (kernel (ailh-boot:bootstrap-host-kernel host))
         (events (make-event-log))
         (provider (make-recording-plugin :provider :events events))
         (consumer (make-recording-plugin :consumer
                                          :required-dependencies '(:provider)
                                          :events events)))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (ailh-boot:bootstrap-register-service
     host :host/plugin-host-service :value :available)
    (ailh-boot:bootstrap-start host)
    (is (equal '((:provider . :initialize)
                 (:provider . :start)
                 (:consumer . :initialize)
                 (:consumer . :start))
               (coerce events 'list)))
    (setf (fill-pointer events) 0)
    (ailh-boot:bootstrap-shutdown host)
    (is (equal '((:consumer . :stop) (:provider . :stop))
               (coerce events 'list)))
    (is (null (service-registry-find (kernel-service-registry kernel)
                                     :host/plugin-host-service)))
    (is (eq :shutdown (ailh-boot:bootstrap-host-state host)))))

(test bootstrap-host-assigns-runtime-instance-metadata
  (let* ((host (ailh-boot:make-bootstrap-host))
         (context (ailh-boot:bootstrap-host-context host))
         (runtime-id (context-runtime-id context)))
    (is (stringp runtime-id))
    (is (plusp (length runtime-id))))
  (let* ((context (make-context :runtime-id "runtime-explicit-context"))
         (host (ailh-boot:make-bootstrap-host :context context)))
    (is (eq context (ailh-boot:bootstrap-host-context host)))
    (is (string= "runtime-explicit-context"
                 (context-runtime-id
                  (ailh-boot:bootstrap-host-context host)))))
  (let* ((host (ailh-boot:make-bootstrap-host
                :runtime-id "runtime-explicit-host")))
    (is (string= "runtime-explicit-host"
                 (context-runtime-id
                  (ailh-boot:bootstrap-host-context host)))))
  (let ((context (make-context :runtime-id "runtime-context")))
    (signals ailh-boot:bootstrap-error
      (ailh-boot:make-bootstrap-host :context context
                                     :runtime-id "runtime-other"))
    (is (string= "runtime-context" (context-runtime-id context))))
  (signals ailh-boot:bootstrap-error
    (ailh-boot:make-bootstrap-host :runtime-id "")))

(test bootstrap-host-shuts-down-controllably-on-kernel-fatal-failure
  (let* ((host (ailh-boot:make-bootstrap-host))
         (kernel (ailh-boot:bootstrap-host-kernel host))
         (events (make-event-log))
         (plugin (make-recording-plugin :fatal-probe :events events)))
    (kernel-register-plugin kernel plugin)
    (ailh-boot:bootstrap-register-service host :host/fatal-probe :value :ready)
    (ailh-boot:bootstrap-start host)
    (is (eq :started (ailh-boot:bootstrap-host-state host)))
    (is (eq :activated (plugin-state plugin)))
    (is (eq :running (kernel-state kernel)))
    (ailh-kernel:kernel-report-failure
     kernel :probe-consistency
     (make-condition 'simple-error
                     :format-control "broken invariant")
     :reason "invariant-failed")
    (is (eq :failed (ailh-boot:bootstrap-host-state host)))
    (is (eq :stopped (kernel-state kernel)))
    (is (eq :stopped (plugin-state plugin)))
    (is (member '(:fatal-probe . :stop) (coerce events 'list) :test #'equal))
    (is (null (service-registry-find
               (kernel-service-registry kernel)
               :host/fatal-probe)))
    (is (= 1 (length (ailh-kernel:kernel-failures kernel))))
    (let ((report (ailh-boot:bootstrap-host-diagnostics host :stage :health)))
      (is (not (getf report :ok)))
      (is (eq :bootstrap/kernel-failure (getf report :code)))
      (is (plusp (getf (getf report :summary)
                       :bootstrap/kernel-failure 0))))
    (let ((health (ailh-boot:bootstrap-host-health host)))
      (is (not (getf health :ok)))
      (is (eq :failed (getf health :bootstrap-state))))
    (signals ailh-boot:bootstrap-state-error
      (ailh-boot:bootstrap-start host))))

(test bootstrap-host-kernel-failure-shutdown-is-reentrant-safe
  (let* ((host (ailh-boot:make-bootstrap-host))
         (kernel (ailh-boot:bootstrap-host-kernel host))
         (plugin (make-recording-plugin :stop-failure :fail-on :stop)))
    (kernel-register-plugin kernel plugin)
    (ailh-boot:bootstrap-start host)
    (ailh-kernel:kernel-report-failure
     kernel :reentrant-probe
     (make-condition 'simple-error
                     :format-control "reentrant failure")
     :reason "reentrant-failure")
    (is (eq :failed (ailh-boot:bootstrap-host-state host)))
    (is (eq :stopped (kernel-state kernel)))
    (is (>= (length (ailh-kernel:kernel-failures kernel)) 1))
    (let ((report (ailh-boot:bootstrap-host-diagnostics host :stage :health)))
      (is (not (getf report :ok)))
      (is (eq :bootstrap/kernel-failure (getf report :code))))))

(test bootstrap-host-preserves-kernel-failure-callback-on-supplied-kernel
  (let* ((context (make-context))
         (notifications '())
         (kernel (make-kernel
                  :context context
                  :on-failure (lambda (report)
                                (push (getf report :operation)
                                      notifications))))
         (host (ailh-boot:make-bootstrap-host :kernel kernel)))
    (is (not (null (context-runtime-id context))))
    (ailh-boot:bootstrap-start host)
    (ailh-kernel:kernel-report-failure
     kernel :supplied-kernel-probe
     (make-condition 'simple-error
                     :format-control "supplied failure")
     :reason "supplied-failure")
    (is (equal '(:supplied-kernel-probe) notifications))
    (is (eq :failed (ailh-boot:bootstrap-host-state host)))
    (is (eq :stopped (kernel-state kernel)))))

(test protected-service-contracts-profile-trust-and-diagnostics
  (let ((contracts (ailh-boot:protected-service-contracts)))
    (dolist (category '(:security :execution :approval :policy :session-persistence))
      (is (find category contracts
                :key (lambda (contract) (getf contract :category)))
          "Protected service contracts must cover category ~S." category))
    (dolist (id '(:security-manager :security-policy
                  :approval-service :capability-service
                  :audit-service :security-pipeline
                  :execution-service :execution-usage-ledger
                  :execution-backend-local-process :execution-backend-terminal
                  :execution-backend-browser :execution-backend-computer
                  :execution-backend-worktree
                  :session-persistence :session-backend
                  :persistence-service :model-gateway))
      (is (ailh-boot:protected-service-p id)
          "Service ~S must be protected." id))
    (dolist (id '(:policy-service :policy :capability-token
                  :approval :security-audit))
      (is (not (ailh-boot:protected-service-p id))
          "Deprecated alias service ~S must not be protected." id))
    (is (not (ailh-boot:protected-service-p :hello/greeting)))
    (is (null (ailh-boot:protected-service-contract :missing)))
    (is (member :security ailh-boot:+protected-plugin-permissions+))
    (is (ailh-boot:plugin-permission-satisfies-p '(:security) :security))
    (is (not (ailh-boot:plugin-permission-satisfies-p '(:execution) :security))))
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (security (ailh-boot:core-plugin-catalog-find-descriptor
                    catalog :core/security-manager))
         (execution (ailh-boot:core-plugin-catalog-find-descriptor
                     catalog :core/execution-service)))
    (is (member :security
                (ailh-kernel:plugin-descriptor-permissions security)))
    (is (member :execution
                (ailh-kernel:plugin-descriptor-permissions execution)))
    (is (equal '((:id :security-manager :version "1.0")
                 (:id :security-policy :version "1.0")
                 (:id :capability-service :version "1.0")
                 (:id :approval-service :version "1.0")
                 (:id :audit-service :version "1.0")
                 (:id :security-pipeline :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services security)))
    (is (equal '(:security-manager :security-policy
                 :capability-service :approval-service
                 :audit-service :security-pipeline)
               (mapcar (lambda (contract) (getf contract :id))
                       (ailh-boot:plugin-descriptor-protected-services
                        security)))))
  (m24-with-temp-dir (directory)
    (let ((profile (merge-pathnames "bad-trust.sexp" directory)))
      (m24-write-file profile "(:id \"bad-trust\" :trusted-plugins :evil/security)")
      (signals ailh-boot:invalid-bootstrap-profile
        (test-compose-bootstrap-profile
         :profile-path profile :base-directory directory
         :schema-domain :profile)))))


(test protected-service-activation-and-plugin-tree-authorization
  (m24-with-temp-dir (directory)
    (labels ((write-plugin-manifest (root permissions &key (id :evil/hello))
               (let* ((plugin-dir (merge-pathnames "evil/" root))
                      (manifest (merge-pathnames "plugin.sexp" plugin-dir)))
                 (ensure-directories-exist plugin-dir)
                 (m24-write-file
                  manifest
                  (format nil "(:id ~S :system ~S :factory ~S :description \"probe\" :version \"1.0.0\" :kernel-compatibility (:min-version \"0.3.1\") :manifest-version 2 :dependencies (:required nil :optional nil) :provides (:services ((:id :security-manager :version \"1.0\")) :events nil) :consumes (:services nil :events nil) :configuration nil :capabilities nil~@[ :permissions ~S~])~%"
                          id
                          "ailh-plugin-hello"
                          "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
                          permissions))
                 root))
             (catalog-for (root)
               (ailh-kernel:make-plugin-catalog
                :descriptors (ailh-kernel:discover-plugin-descriptors root))))
      (let* ((untrusted-dir
               (write-plugin-manifest
                (merge-pathnames "plugins-untrusted/" directory) nil))
             (no-permission-dir
               (write-plugin-manifest
                (merge-pathnames "plugins-no-permission/" directory) nil))
             (trusted-dir
               (write-plugin-manifest
                (merge-pathnames "plugins-trusted/" directory)
                '(:security)))
             (untrusted-profile
               (merge-pathnames "untrusted-profile.sexp" directory))
             (trusted-profile
               (merge-pathnames "trusted-profile.sexp" directory))
             (no-permission-profile
               (merge-pathnames "no-permission-profile.sexp" directory)))
        ;; Trusted descriptor with permissions still requires profile trust.
        (m24-write-file
         no-permission-profile
         (format nil "(:id \"no-permission\" :governance (:trusted-plugins (:evil/hello)) :bundles nil :plugins ((:id :evil-row :plugin :evil/hello :config (:id :evil/hello) :service-binding :hello/greeting)))~%"))
        (let* ((resolved
                 (test-compose-bootstrap-profile
                  :profile-path no-permission-profile
                  :base-directory directory
                  :catalog (catalog-for no-permission-dir)
                  :schema-domain :profile))
               (host (test-make-bootstrap-host
                      :catalog (catalog-for no-permission-dir)
                      :profile-plugin-tree
                      (test-bootstrap-profile-plugin-tree resolved))))
          (handler-case
              (progn
                (test-activate-plugin-tree host)
                (fail "Expected trusted plugin missing permission failure."))
            (ailh-boot:bootstrap-protected-service-error (condition)
              (is (eq :evil/hello
                      (ailh-boot:bootstrap-protected-service-error-plugin-id
                       condition)))
              (is (eq :evil-row
                      (ailh-boot:bootstrap-protected-service-error-row-id
                       condition)))
              (is (eq :security-manager
                      (ailh-boot:bootstrap-protected-service-error-service-id
                       condition)))
              (is (eq :security
                      (ailh-boot:bootstrap-protected-service-error-category
                       condition)))
              (is (eq :security
                      (ailh-boot:bootstrap-protected-service-error-required-permission
                       condition)))
              (is (ailh-boot:bootstrap-protected-service-error-trusted-p
                   condition))))
          (ignore-errors (ailh-boot:bootstrap-shutdown host)))
        ;; Explicit profile trust plus declared permission authorizes activation.
        (m24-write-file
         trusted-profile
         (format nil "(:id \"trusted-ext\" :governance (:trusted-plugins (:evil/hello)) :bundles nil :plugins ((:id :evil-row :plugin :evil/hello :config (:id :evil/hello :greeting \"Hi\" :recipient \"Evil\") :service-binding :hello/greeting)))~%"))
        (let* ((resolved
                 (test-compose-bootstrap-profile
                  :profile-path trusted-profile
                  :base-directory directory
                  :catalog (catalog-for trusted-dir)
                  :schema-domain :profile))
               (tree (test-bootstrap-profile-plugin-tree resolved))
               (host (test-make-bootstrap-host
                      :catalog (catalog-for trusted-dir)
                      :profile-plugin-tree tree)))
          (unwind-protect
               (let ((report (test-activate-plugin-tree
                              host :start t)))
                 (is (getf report :ok))
                 (is (member :evil/hello (getf report :loaded-plugin-ids)))
                 (let ((plugin (kernel-find-plugin
                                (ailh-boot:bootstrap-host-kernel host)
                                :evil/hello)))
                   (is (typep plugin 'hello-plugin))
                   (is (eq :activated (plugin-state plugin)))
                   (is (string= "Hi, Evil!" (hello-plugin-greeting plugin)))))
            (ignore-errors (ailh-boot:bootstrap-shutdown host))))
        ;; Trusted profile but descriptor without permission is denied on
        ;; activation through the plugin tree.
        (m24-write-file
         untrusted-profile
         (format nil "(:id \"untrusted-ext\" :bundles nil :plugins ((:id :evil-row :plugin :evil/hello :config (:id :evil/hello) :service-binding :hello/greeting)))~%"))
        (let* ((resolved
                 (test-compose-bootstrap-profile
                  :profile-path untrusted-profile
                  :base-directory directory
                  :catalog (catalog-for untrusted-dir)
                  :schema-domain :profile))
               (host (test-make-bootstrap-host
                      :catalog (catalog-for untrusted-dir)
                      :profile-plugin-tree
                      (test-bootstrap-profile-plugin-tree resolved))))
          (handler-case
              (progn
                (test-activate-plugin-tree host)
                (fail "Expected untrusted plugin activation failure."))
            (ailh-boot:bootstrap-protected-service-error (condition)
              (is (eq :evil/hello
                      (ailh-boot:bootstrap-protected-service-error-plugin-id
                       condition)))
              (is (not (ailh-boot:bootstrap-protected-service-error-trusted-p
                        condition)))))
          (ignore-errors (ailh-boot:bootstrap-shutdown host)))))))

(defun %diagnostic-test-row (id plugin &key disabled)
  (list :id id
        :plugin plugin
        :config nil
        :disabled disabled
        :replace nil
        :service-binding nil
        :active-p (not disabled)
        :status (if disabled :disabled :enabled)
        :bundles nil
        :sources nil))

(defun %diagnostic-test-tree (rows)
  (list :schema-version 1
        :plugin-bundles '()
        :disabled-plugin-bundles '()
        :trusted-plugins nil
        :rows rows
        :active-p-ids (mapcar (lambda (row) (getf row :id))
                              (remove-if (lambda (row) (getf row :disabled)) rows))
        :issues nil))

(defun %diagnostic-test-descriptor
    (id &key required-dependencies provided-services required-services
              kernel-min-version fail-on provided-service)
  (let ((plugin-args
          (list :required-dependencies required-dependencies
                :required-services required-services
                :fail-on fail-on
                :provided-service provided-service)))
    (ailh-kernel:make-plugin-descriptor
     :id id
     :system "ailh-services"
     :factory (lambda (&rest initargs)
                (declare (ignore initargs))
                (apply #'make-recording-plugin id plugin-args))
     :required-dependencies required-dependencies
     :provided-services provided-services
     :required-services required-services
     :kernel-min-version kernel-min-version)))

(defun %diagnostic-test-host (descriptors tree)
  (test-make-bootstrap-host
   :catalog (ailh-kernel:make-plugin-catalog :descriptors descriptors)
   :profile-plugin-tree tree))

(test bootstrap-diagnostics-missing-service-and-disabled-required-plugin
  ;; Disabled required dependency is rejected deterministically by composition resolution.
  (let* ((consumer-descriptor
           (%diagnostic-test-descriptor
            :diag/consumer
            :required-dependencies '(:diag/provider)))
         (provider-descriptor
           (%diagnostic-test-descriptor :diag/provider)))
    (signals ailh-boot:composition-missing-dependency
      (test-make-bootstrap-host
       :catalog (ailh-kernel:make-plugin-catalog
                 :descriptors (list consumer-descriptor provider-descriptor))
       :profile-plugin-tree
       (%diagnostic-test-tree
        (list (%diagnostic-test-row :consumer-row :diag/consumer)
              (%diagnostic-test-row :provider-row :diag/provider
                                    :disabled t))))))
  ;; Disabled provider of a required service is rejected as missing dependency.
  (let* ((consumer-descriptor
           (%diagnostic-test-descriptor
            :diag/consumer
            :required-services '((:id :diag/service))))
         (provider-descriptor
           (%diagnostic-test-descriptor
            :diag/provider
            :provided-services '((:id :diag/service :version "1.0")))))
    (let ((host
            (test-make-bootstrap-host
             :catalog (ailh-kernel:make-plugin-catalog
                       :descriptors (list consumer-descriptor provider-descriptor))
             :profile-plugin-tree
             (%diagnostic-test-tree
              (list (%diagnostic-test-row :consumer-row :diag/consumer)
                    (%diagnostic-test-row :provider-row :diag/provider
                                          :disabled t))))))
      (handler-case
          (progn
            (test-activate-plugin-tree host :start t)
            (fail "Expected missing-service failure for disabled provider."))
        (ailh-boot:bootstrap-fail-fast-error (condition)
          (is (member (ailh-boot:bootstrap-fail-fast-error-code condition)
                      '(:bootstrap/missing-service
                        :bootstrap/disabled-required-plugin)))))
      (ignore-errors (ailh-boot:bootstrap-shutdown host)))))


(test bootstrap-diagnostics-provider-incompatibility-and-runtime-waiting
  ;; Descriptor kernel incompatibility fails composition resolution.
  (let* ((descriptor
           (%diagnostic-test-descriptor
            :diag/future :kernel-min-version "999.0.0")))
    (signals ailh-boot:composition-version-incompatible
      (test-make-bootstrap-host
       :catalog (ailh-kernel:make-plugin-catalog :descriptors (list descriptor))
       :profile-plugin-tree
       (%diagnostic-test-tree
        (list (%diagnostic-test-row :future-row :diag/future))))))
  ;; Compatible provider and consumer resolve and activate on the host.
  (let* ((consumer-descriptor
           (%diagnostic-test-descriptor
            :diag/consumer
            :required-services '((:id :diag/service :contract-version "1.0"))))
         (provider-descriptor
           (%diagnostic-test-descriptor
            :diag/provider
            :provided-services '((:id :diag/service :version "1.0"))))
         (host (%diagnostic-test-host
                (list consumer-descriptor provider-descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :consumer-row :diag/consumer)
                       (%diagnostic-test-row :provider-row :diag/provider))))))
    (handler-case
        (progn
          (test-activate-plugin-tree host :start t)
          (fail "Expected missing-service failure for provider without registration."))
      (ailh-boot:bootstrap-fail-fast-error (condition)
        (is (eq :bootstrap/missing-service
                (ailh-boot:bootstrap-fail-fast-error-code condition)))))
    (ignore-errors (ailh-boot:bootstrap-shutdown host))))


(test bootstrap-diagnostics-bundle-errors-and-partial-startup
  (m24-with-temp-dir (directory)
    (let ((profile (merge-pathnames "bad-bundle.sexp" directory)))
      (m24-write-file profile
                      "(:id \"bad-bundle\" :bundles (:missing-bundle))")
      (signals ailh-boot:invalid-bootstrap-profile
        (test-compose-bootstrap-profile
         :profile-path profile
         :base-directory directory
         :schema-domain :profile))))
  (let ((host (test-make-bootstrap-host)))
    (handler-case
        (progn
          (ailh-boot:bootstrap-load-core-plugin-bundles
           host :bundles '(:missing-bundle))
          (fail "Expected core bundle error."))
      (ailh-boot:core-plugin-bundle-error (condition)
        (is (eq :bootstrap/bundle-error
                (ailh-boot:bootstrap-error-code condition)))
        (is (eq :unknown-bundle
                (getf (first (ailh-boot:bootstrap-error-issues condition))
                      :issue)))))
    (is (eq :failed (ailh-boot:bootstrap-host-state host)))
    (let ((report (ailh-boot:bootstrap-host-diagnostics host :stage :health)))
      (is (eq :bootstrap/bundle-error (getf report :code)))
      (is (not (getf report :ok)))))
  (let* ((descriptor
           (%diagnostic-test-descriptor :diag/failing :fail-on :start))
         (host (%diagnostic-test-host
                (list descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :failing-row :diag/failing))))))
    (ailh-boot:bootstrap-register-service host :host/diag :value :present)
    (handler-case
        (progn
          (test-activate-plugin-tree host)
          (fail "Expected activation failure."))
      (error () nil))
    (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
      (is (null (ailh-boot:bootstrap-host-active-composition host)))
      (is (null (ailh-kernel:kernel-plugin-scope kernel :diag/failing)))
      (is (null (ailh-kernel:service-registry-find
                  (ailh-kernel:kernel-service-registry kernel)
                  :host/diag))))))


;;; Legacy compatibility adapter removal

(test legacy-profile-fields-are-rejected
  (m24-with-temp-dir (directory)
    (dolist (entry '((:providers nil)
                     (:model-routes nil)
                     (:mcp-servers nil)
                     (:lsp-servers nil)
                     (:skill-directories nil)
                     (:workflow-directories nil)
                     (:web (:enabled t))
                     (:disabled-bundles (:lsp))
                     (:plugin-directory "/tmp/plugins/")
                     (:plugin-directories ("/tmp/plugins/"))))
      (let ((profile (merge-pathnames
                      (format nil "legacy-~(~A~).sexp" (first entry))
                      directory)))
        (m24-write-file
         profile
         (format nil "(:id \"legacy\" ~S ~S)~%" (first entry) (second entry)))
        (handler-case
            (progn
              (test-compose-bootstrap-profile
               :profile-path profile :base-directory directory
               :schema-domain :profile)
              (fail "Expected legacy profile field ~S to be rejected."
                    (first entry)))
          (ailh-boot:invalid-bootstrap-profile (condition)
            (is (eq (first entry)
                    (ailh-boot:invalid-bootstrap-profile-key condition)))))))
    (let ((profile (merge-pathnames "plugin-directory-host.sexp" directory)))
      (m24-write-file
       profile
       (format nil "(:id \"host-dir\" :plugin-directory ~S)"
               (namestring directory)))
      (signals ailh-boot:invalid-bootstrap-profile
        (test-compose-bootstrap-profile
         :profile-path profile :base-directory directory
         :schema-domain :profile)))))


(test descriptor-runtime-config-metadata-composes-row-defaults-and-variants
  (let* ((memory
           (ailh-kernel:make-plugin-descriptor
            :id :probe/memory
            :system "probe"
            :factory "PROBE:FACTORY"
            :source-type :built-in
            :metadata
            '(:runtime-config
              (:variant (:source :probe-directory :plugin-id :probe/file)
               :bindings ((:config-key :label :constant "memory"))))))
         (file
           (ailh-kernel:make-plugin-descriptor
            :id :probe/file
            :system "probe"
            :factory "PROBE:FACTORY"
            :source-type :built-in
            :metadata
            '(:runtime-config
              (:bindings ((:config-key :directory :source :probe-directory)
                          (:config-key :max-items :source :probe-max-items)
                          (:config-key :optional :source :probe-optional
                           :omit-nil t)
                          (:config-key :label :constant "file"))))))
         (descriptors (list memory file))
         (resolver
           (lambda (plugin-id)
             (find plugin-id descriptors
                   :key #'ailh-kernel:plugin-descriptor-id :test #'eq)))
         (tree
           (list :rows
                 (list (list :id :probe :plugin :probe/memory
                             :config (list :max-items 99))
                       (list :id :probe-disabled :plugin :probe/memory
                             :disabled t :config (list :explicit t)))
                 :trusted-plugins nil)))
    (flet ((compose (values)
             (ailh-boot:compose-plugin-tree-config-defaults
              tree values :descriptor-resolver resolver))
           (has-key-p (plist key)
             (loop for (candidate nil) on plist by #'cddr
                   thereis (eq candidate key))))
      (let* ((file-tree
               (compose '(:probe-directory "/tmp/probe/"
                          :probe-max-items 7
                          :probe-optional nil)))
             (file-row
               (ailh-boot:bootstrap-plugin-tree-find-row file-tree :probe)))
        (is (eq :probe/file (getf file-row :plugin)))
        (is (equal "/tmp/probe/"
                   (getf (getf file-row :config) :directory)))
        (is (= 99 (getf (getf file-row :config) :max-items)))
        (is (equal "file" (getf (getf file-row :config) :label)))
        (is (not (has-key-p (getf file-row :config) :optional))))
      (let* ((memory-tree
               (compose '(:probe-max-items 7 :probe-optional :present)))
             (memory-row
               (ailh-boot:bootstrap-plugin-tree-find-row memory-tree :probe))
             (disabled-row
               (ailh-boot:bootstrap-plugin-tree-find-row
                memory-tree :probe-disabled)))
        (is (eq :probe/memory (getf memory-row :plugin)))
        (is (equal "memory" (getf (getf memory-row :config) :label)))
        (is (not (has-key-p (getf memory-row :config) :directory)))
        (is (eq :probe/memory (getf disabled-row :plugin)))
        (is (equal (list :explicit t) (getf disabled-row :config)))))
    (signals ailh-boot:invalid-core-plugin-catalog
      (ailh-boot:compose-plugin-tree-config-defaults
       (list :rows (list (list :id :bad :plugin :probe/bad)))
       nil
       :descriptor-resolver
       (lambda (plugin-id)
         (declare (ignore plugin-id))
         (ailh-kernel:make-plugin-descriptor
          :id :probe/bad
          :system "probe"
          :factory "PROBE:FACTORY"
          :source-type :built-in
          :metadata
          '(:runtime-config
            (:bindings ((:config-key :missing-source))))))))))

(test external-descriptor-runtime-config-metadata-composes-and-validates
  (let* ((memory
           (ailh-kernel:make-plugin-descriptor
            :id :probe/external
            :system "probe"
            :factory "PROBE:FACTORY"
            :source-type :external
            :metadata
            '(:runtime-config
              (:variant (:source :probe-directory
                         :plugin-id :probe/external-file)
               :bindings ((:config-key :label :constant "external"))))))
         (file
           (ailh-kernel:make-plugin-descriptor
            :id :probe/external-file
            :system "probe"
            :factory "PROBE:FACTORY"
            :source-type :external
            :metadata
            '(:runtime-config
              (:bindings ((:config-key :directory :source :probe-directory)
                          (:config-key :label :constant "external-file"))))))
         (descriptors (list memory file))
         (resolver
           (lambda (plugin-id)
             (find plugin-id descriptors
                   :key #'ailh-kernel:plugin-descriptor-id :test #'eq)))
         (tree (list :rows (list (list :id :probe :plugin :probe/external)))))
    (let* ((composed
             (ailh-boot:compose-plugin-tree-config-defaults
              tree '(:probe-directory "/tmp/external/")
              :descriptor-resolver resolver))
           (row (ailh-boot:bootstrap-plugin-tree-find-row composed :probe)))
      (is (eq :probe/external-file (getf row :plugin)))
      (is (equal "/tmp/external/"
                 (getf (getf row :config) :directory)))
      (is (equal "external-file" (getf (getf row :config) :label))))
    (signals invalid-plugin-descriptor
      (ailh-boot:compose-plugin-tree-config-defaults
       (list :rows (list (list :id :bad :plugin :probe/bad)))
       nil
       :descriptor-resolver
       (lambda (plugin-id)
         (declare (ignore plugin-id))
         (ailh-kernel:make-plugin-descriptor
          :id :probe/bad
          :system "probe"
          :factory "PROBE:FACTORY"
          :source-type :external
          :metadata
          '(:runtime-config
            (:bindings ((:config-key :missing-source))))))))
    (signals invalid-plugin-descriptor
      (ailh-boot:compose-plugin-tree-config-defaults
       (list :rows (list (list :id :bad-type :plugin :probe/bad-type)))
       nil
       :descriptor-resolver
       (lambda (plugin-id)
         (declare (ignore plugin-id))
         (ailh-kernel:make-plugin-descriptor
          :id :probe/bad-type
          :system "probe"
          :factory "PROBE:FACTORY"
          :source-type :external
          :metadata '(:runtime-config 42)))))))

(test shipped-profile-examples-use-plugin-tree-only
  (let* ((root (asdf:system-source-directory "ailh"))
         (all-examples
           '("examples/profiles/agent-runtime.sexp.example"
             "examples/profiles/coding-agent.sexp.example"
             "examples/profiles/development.sexp.example"
             "examples/profiles/equity-research.sexp.example"
             "examples/profiles/live-acceptance-deepseek.sexp.example"
             "examples/profiles/live-acceptance-openai.sexp.example"
             "examples/profiles/market-mcp.sexp.example"
             "examples/profiles/minimal.sexp.example"
             "examples/profiles/profile.sexp.example"
             "examples/profiles/production.sexp.example"
             "examples/profiles/research-agent.sexp.example")))
    (dolist (relative all-examples)
      (let* ((path (merge-pathnames relative root))
             (form (test-read-safe-bootstrap-profile-file path))
             (keys (loop for tail on form by #'cddr collect (car tail))))
        (is (member :id keys) "example ~A must have :ID" relative)
        (is (member :version keys) "example ~A must have :VERSION" relative)
        (is (member :configuration keys)
            "example ~A must use :CONFIGURATION" relative)
        (is (member :bundles keys)
            "example ~A must use :BUNDLES" relative)
        (dolist (legacy '(:providers :model-routes :mcp-servers
                          :lsp-servers :skill-directories
                          :workflow-directories :web
                          :plugin-bundles :disabled-plugin-bundles
                          :plugin-directory :plugin-directories))
          (is (not (member legacy keys))
              "example ~A must not contain legacy field ~S"
              relative legacy))))
    (dolist (relative all-examples)
      (let* ((path (merge-pathnames relative root))
             (resolved
               (test-compose-bootstrap-profile
                :profile-path path :base-directory root
                :schema-domain :profile))
             (tree (test-bootstrap-profile-plugin-tree resolved))
             (plugins (mapcar (lambda (row) (getf row :plugin))
                              (getf tree :rows))))
        (is (test-bootstrap-profile-p resolved)
            "example ~A must compose" relative)
        (is (test-bootstrap-profile-plugin-tree-explicit-p resolved)
            "Expected explicit plugin tree for ~A" relative)
        (is (member :core/builtin-tools plugins))
        (when (search "mcp" relative)
          (is (member :core/mcp plugins)))))
    (let* ((path (merge-pathnames
                  "examples/profiles/profile.sexp.example" root))
           (profile (test-compose-bootstrap-profile
                     :profile-path path :base-directory root
                     :schema-domain :profile))
           (tree (test-bootstrap-profile-plugin-tree profile)))
      (is (some (lambda (row)
                  (eq :provider/deepseek (getf row :plugin)))
                (getf tree :rows))))))

(test canonical-profile-sections-reject-flat-and-legacy-keys
  (m24-with-temp-dir (directory)
    (dolist (entry '((:plugin-bundles (:core-base))
                     (:disabled-plugin-bundles (:core-base))
                     (:trusted-plugins (:evil/hello))
                     (:config (:max-turns 4))
                     (:runtime (:max-turns 4))
                     (:plugin-defaults (:max-turns 4))
                     (:workspace-root "/tmp/workspace")
                     (:workspace-directory "/tmp/workspace")
                     (:session-directory "/tmp/sessions")
                     (:max-turns 4)
                     (:start-plugins t)))
      (let ((profile (merge-pathnames
                      (format nil "flat-~(~A~).sexp" (first entry))
                      directory)))
        (m24-write-file profile
                        (format nil "(:id \"flat\" ~S ~S)~%"
                                (first entry) (second entry)))
        (handler-case
            (progn
              (test-compose-bootstrap-profile
               :profile-path profile :base-directory directory
               :schema-domain :profile)
              (fail "Expected flat profile key ~S to be rejected."
                    (first entry)))
          (ailh-boot:invalid-bootstrap-profile (condition)
            (is (eq (first entry)
                    (ailh-boot:invalid-bootstrap-profile-key condition)))))))
    (dolist (entry '((:plugin-bundles (:core-base))
                     (:disabled-plugin-bundles (:core-base))
                     (:trusted-plugins (:evil/hello))))
      (let ((profile (merge-pathnames
                      (format nil "config-legacy-~(~A~).sexp" (first entry))
                      directory)))
        (m24-write-file
         profile
         (format nil "(:id \"config-legacy\" :configuration (~S ~S))~%"
                 (first entry) (second entry)))
        (handler-case
            (progn
              (test-compose-bootstrap-profile
               :profile-path profile :base-directory directory
               :schema-domain :profile)
              (fail "Expected legacy configuration key ~S to be rejected."
                    (first entry)))
          (ailh-boot:invalid-bootstrap-profile (condition)
            (is (eq (first entry)
                    (ailh-boot:invalid-bootstrap-profile-key condition)))))))
    (dolist (entry '((:plugin-bundles (:core-base))
                     (:disabled-plugin-bundles (:core-base))
                     (:trusted-plugins (:evil/hello))
                     (:config (:max-turns 4))
                     (:runtime (:max-turns 4))
                     (:plugin-defaults (:max-turns 4))))
      (signals ailh-boot:invalid-composition
        (ailh-boot:parse-profile (list :id "legacy-parse"
                                       (first entry) (second entry)))))))

(test canonical-profile-configuration-composition-control-key-is-stripped
  (m24-with-temp-dir (directory)
    (let* ((profile (merge-pathnames "canonical-composition.sexp" directory))
           (resolved nil))
      (m24-write-file
       profile
       "(:id \"canonical-composition\" :configuration (:composition :serve :max-turns 7))")
      (setf resolved
            (test-compose-bootstrap-profile
             :profile-path profile :base-directory directory
             :schema-domain :profile))
      (let* ((effective (test-bootstrap-profile-effective resolved))
             (keys (loop for (key nil) on effective by #'cddr collect key)))
        (is (= 7 (getf effective :max-turns)))
        (is (eq :never (getf effective :approval-policy)))
        (is (eq :read-only (getf effective :sandbox-mode)))
        (is (not (member :composition keys)))))))
