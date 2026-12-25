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
       "(:id \"parent\" :max-turns 8 :approval-policy :ask :time-context (:enabled t))")
      (m24-write-file
       child
       "(:id \"boot\" :extends \"base.sexp\" :composition :tui :max-turns 12 :disabled-plugin-bundles (:core-model))")
      (m24-write-file patch "(:max-turns 20 :allow-network-p t)")
      (m24-write-file unsafe "(:id #.(error \"boom\"))")
      (m24-write-file invalid "(:unknown-key 1)")
      (let* ((resolved
               (ailh-boot:compose-bootstrap-profile
                :profile-path child
                :patches (list patch)
                :base-directory directory
                :schema-domain :profile))
             (effective (ailh-boot:bootstrap-profile-effective resolved))
             (layers (ailh-boot:bootstrap-profile-layers resolved))
             (dump (ailh-boot:bootstrap-profile-dump resolved)))
        (is (ailh-boot:bootstrap-profile-p resolved))
        (is (eq :tui (ailh-boot:bootstrap-profile-name resolved)))
        (is (string= "boot" (getf effective :id)))
        (is (= 20 (getf effective :max-turns)))
        (is (getf effective :allow-network-p))
        (is (eq t (getf (getf effective :time-context) :enabled)))
        (is (equal '(:core-model) (getf effective :disabled-plugin-bundles)))
        (is (equal '(:defaults :composition :profile-parent-1 :profile
                     :patch-overlay-1)
                   (mapcar #'ailh-config:config-layer-name layers)))
        (is (equal (list (namestring (truename patch)))
                   (getf dump :patches)))
        (is (= 5 (length (getf dump :layers)))))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :profile-path unsafe :base-directory directory
         :schema-domain :profile))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :profile-path invalid :base-directory directory
         :schema-domain :profile))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :composition :missing :base-directory directory
         :schema-domain :profile)))))

(test bootstrap-host-creates-kernel-catalog-boots-and-shuts-down-plugin-tree
  (let* ((host (ailh-boot:make-bootstrap-host)))
    (is (typep host 'ailh-boot:bootstrap-host))
    (is (typep (ailh-boot:bootstrap-host-context host) 'context))
    (is (typep (ailh-boot:bootstrap-host-kernel host) 'kernel))
    (is (typep (ailh-boot:bootstrap-host-catalog host) 'ailh-kernel:plugin-catalog))
    (is (eq :created (ailh-boot:bootstrap-host-state host)))
    (ailh-boot:bootstrap-load-core-plugin-bundles host :bundles '(:core-model))
    (is (eq :plugins-loaded (ailh-boot:bootstrap-host-state host)))
    (let ((tree (ailh-boot:bootstrap-plugin-tree host)))
      (is (find :core/model-gateway (getf tree :catalog)
                :key (lambda (entry) (getf entry :id))))
      (is (find :core/model-gateway (getf tree :plugins)
                :key (lambda (entry) (getf entry :id)))))
    (ailh-boot:bootstrap-start host)
    (is (eq :started (ailh-boot:bootstrap-host-state host)))
    (is (eq :running (kernel-state (ailh-boot:bootstrap-host-kernel host))))
    (let* ((tree (ailh-boot:bootstrap-plugin-tree host))
           (model-gateway (find :core/model-gateway (getf tree :plugins)
                                :key (lambda (entry) (getf entry :id)))))
      (is (equal '(:core/model-gateway) (getf tree :start-order)))
      (is (eq :started (getf model-gateway :status)))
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
    (signals ailh-boot:bootstrap-state-error
      (ailh-boot:bootstrap-activate-plugin-tree host))))

(test bootstrap-host-launches-registered-modes-with-history-and-rollback
  (let* ((host (ailh-boot:make-bootstrap-host))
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
    (is (= 48 (length descriptors)))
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
                 :core/security-manager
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
                 :core/agent-manager
                 :core/observability
                 :core/skills
                 :core/workflow
                 :core/orchestration-scheduler
                 :core/subagent-manager
                 :core/orchestration
                 :core/credential-provider
                 :provider/deepseek
                 :provider/openai-compatible)
               (ailh-boot:core-plugin-catalog-plugin-ids catalog)))
    (is (equal '(:core-base :core-context :core-storage :core-tools
                 :core-integrations :core-execution :core-model
                 :core-observability :core-skills :core-orchestration
                 :core-providers)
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
    (is (= 48 (length (getf report :plugins))))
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
                 :core/agent-manager)
               (getf assembly :plugin-ids)))
    (is (<= (length (getf assembly :descriptors)) 48))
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
            :runtime-min-version "0.3.1"))
         (external
           (ailh-kernel:make-plugin-descriptor
            :id :core/probe
            :system "ailh-plugin-hello"
            :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
            :version "1.0.0"
            :runtime-min-version "0.3.1"))
         (future
           (ailh-kernel:make-plugin-descriptor
            :id :core/future
            :system "ailh-plugin-hello"
            :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
            :source-type :built-in
            :version "1.0.0"
            :runtime-min-version "999.0.0"))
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
             :source-type :built-in :depends-on '(:core/b)))
         (b (ailh-kernel:make-plugin-descriptor
             :id :core/b :system "s" :factory "f"
             :source-type :built-in :depends-on '(:core/a)))
         (deps (ailh-kernel:make-plugin-descriptor
                :id :core/dependent :system "s" :factory "f"
                :source-type :built-in :depends-on '(:core/base)))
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
           (setf host (ailh-boot:make-bootstrap-host :context context))
           (is (typep (ailh-boot:bootstrap-host-core-catalog host)
                      'ailh-boot:core-plugin-catalog))
           (let ((loaded (ailh-boot:bootstrap-load-core-plugin-bundles
                          host :bundles '(:core-base))))
             (is (= 33 (length loaded)))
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
                          :core/agent-manager)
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
               (is (< (position :core/model-gateway order)
                      (position :core/agent-manager order)))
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
           (patch1 (merge-pathnames "patch1.sexp" directory))
           (patch2 (merge-pathnames "patch2.sexp" directory))
           (bad-patch (merge-pathnames "bad-patch.sexp" directory))
           (unknown-patch (merge-pathnames "unknown-patch.sexp" directory))
           (duplicate-service-patch
             (merge-pathnames "duplicate-service-patch.sexp" directory)))
      (m24-write-file
       profile
       "(:id \"plugin-tree\" :plugins ((:id :core/tool-executor :plugin :core/tool-executor :config (:timeout 5)) (:id :core/model-gateway :plugin :core/model-gateway) (:id :core/agent-manager :plugin :core/agent-manager)))")
      (m24-write-file
       patch1
       "(:plugins ((:id :core/model-gateway :plugin :core/model-gateway :disabled t) (:id :core/agent-manager :plugin :core/agent-manager :config (:level 2)) (:id :extra :plugin :custom/alternate :config (:enabled t) :service-binding :hello/greeting)))")
      (m24-write-file
       patch2
       "(:plugins ((:id :core/agent-manager :plugin :hello :replace t :config (:recipient \"Ada\")) (:id :core/tool-executor :plugin :core/tool-executor :config (:timeout 9))))")
      (m24-write-file
       bad-patch
       "(:plugins ((:id :core/agent-manager :plugin :hello :config (:recipient \"Ada\"))))")
      (m24-write-file
       unknown-patch
       "(:plugins ((:id :extra :plugin :custom/alternate :bogus-key 1)))")
      (m24-write-file
       duplicate-service-patch
       "(:plugins ((:id :extra-dup :plugin :custom/other :service-binding :model-gateway)))")
      (let* ((resolved
               (ailh-boot:compose-bootstrap-profile
                :profile-path profile
                :patches (list patch1 patch2)
                :base-directory directory
                :schema-domain :profile))
             (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
             (rows (ailh-boot:bootstrap-plugin-tree-rows tree))
             (model (ailh-boot:bootstrap-plugin-tree-find-row
                     tree :core/model-gateway))
             (agent (ailh-boot:bootstrap-plugin-tree-find-row
                     tree :core/agent-manager))
             (executor (ailh-boot:bootstrap-plugin-tree-find-row
                        tree :core/tool-executor))
             (extra (ailh-boot:bootstrap-plugin-tree-find-row tree :extra))
             (effective (ailh-boot:bootstrap-profile-effective resolved)))
        (is (ailh-boot:bootstrap-profile-plugin-tree-explicit-p resolved))
        (is (equal '(:core-base) (getf tree :plugin-bundles)))
        (is (member :hello (getf tree :plugin-ids)))
        (is (member :custom/alternate (getf tree :plugin-ids)))
        (is (not (member :core/model-gateway (getf tree :plugin-ids))))
        (is (= 33 (length (getf tree :plugin-ids))))
        (is (= 34 (length rows)))
        (is (getf model :disabled))
        (is (not (getf model :active-p)))
        (is (eq :disabled (getf model :status)))
        (is (not (member :core/model-gateway (getf tree :active-row-ids))))
        (is (eq :hello (getf agent :plugin)))
        (is (getf agent :replace))
        (is (eq :core/agent-manager (getf agent :replaced-plugin)))
        (is (equal '(:level 2 :recipient "Ada") (getf agent :config)))
        (is (equal '(:service :agent-manager :contract-version "1.0" :required t)
                   (getf agent :service-binding)))
        (is (equal '(:timeout 9) (getf executor :config)))
        (is (eq :custom/alternate (getf extra :plugin)))
        (is (equal '(:service :hello/greeting :contract-version "1.0" :required t)
                   (getf extra :service-binding)))
        (is (find :profile (getf agent :sources)
                  :key (lambda (entry) (getf entry :name))))
        (is (find :patch-overlay-2 (getf agent :sources)
                  :key (lambda (entry) (getf entry :name))))
        (is (member :bundle (mapcar (lambda (entry) (getf entry :kind))
                                    (getf agent :sources))))
        (is (member :hello
                    (mapcar (lambda (row) (getf row :plugin))
                            (getf effective :plugins))
                    :test #'eq))
        (is (member :extra (mapcar (lambda (row) (getf row :id))
                                   (getf effective :plugins))))
        (let ((dump (ailh-boot:bootstrap-profile-dump resolved)))
          (is (= 34 (length (getf (getf dump :plugin-tree) :rows))))
          (is (getf (getf dump :plugin-tree) :service-bindings))))
      ;; Unauthorized plugin identity change fails closed with attribution.
      (handler-case
          (progn
            (ailh-boot:compose-bootstrap-profile
             :profile-path profile
             :patches (list bad-patch)
             :base-directory directory
             :schema-domain :profile)
            (fail "Expected unauthorized plugin replacement to fail."))
        (ailh-boot:invalid-bootstrap-profile (condition)
          (is (eq :patch-overlay-1
                  (ailh-boot:invalid-bootstrap-profile-layer condition)))
          (is (eq :plugins (ailh-boot:invalid-bootstrap-profile-key condition)))
          (is (search "set :REPLACE T"
                      (ailh-boot:bootstrap-error-reason condition)))))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :profile-path profile
         :patches (list unknown-patch)
         :base-directory directory
         :schema-domain :profile))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :profile-path profile
         :patches (list duplicate-service-patch)
         :base-directory directory
         :schema-domain :profile)))
    ;; Bundle selection and legacy profiles without plugin rows.
    (let ((only-model
            (ailh-boot:compose-bootstrap-profile
             :profile-path nil
             :base-directory directory
             :schema-domain :profile
             :core-catalog
             (ailh-boot:default-core-plugin-catalog))))
      (is (null (ailh-boot:bootstrap-profile-plugin-tree-explicit-p only-model)))
      (is (= 33 (length (ailh-boot:bootstrap-plugin-tree-rows
                         (ailh-boot:bootstrap-profile-plugin-tree only-model))))))
    (let ((profile (merge-pathnames "bundles.sexp" directory)))
      (m24-write-file
       profile
       "(:id \"bundles\" :plugin-bundles (:core-model) :disabled-plugin-bundles nil)")
      (let* ((resolved
               (ailh-boot:compose-bootstrap-profile
                :profile-path profile :base-directory directory
                :schema-domain :profile))
             (tree (ailh-boot:bootstrap-profile-plugin-tree resolved)))
        (is (ailh-boot:bootstrap-profile-plugin-tree-explicit-p resolved))
        (is (equal '(:core-model) (getf tree :plugin-bundles)))
        (is (equal '(:core/model-gateway) (getf tree :plugin-ids)))
        (is (= 1 (length (getf tree :rows)))))
      (m24-write-file
       profile
       "(:id \"disabled\" :disabled-plugin-bundles (:core-base))")
      (let* ((resolved
               (ailh-boot:compose-bootstrap-profile
                :profile-path profile :base-directory directory
                :schema-domain :profile))
             (tree (ailh-boot:bootstrap-profile-plugin-tree resolved)))
        (is (equal '(:core-base) (getf tree :disabled-plugin-bundles)))
        (is (null (getf tree :rows)))))))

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
             (format stream "(:id \"plugin-activation\" :workspace-root ~S :workspace-directory ~S :plugin-bundles (:core-model) :plugins ((:id :core/model-gateway :plugin :core/model-gateway :disabled t) (:id :hello-row :plugin :hello :config (:greeting \"Hi\" :recipient \"Ada\") :service-binding :hello/greeting)) :start-plugins t)~%"
                     (namestring workspace) (namestring workspace)))
           (let* ((resolved
                    (ailh-boot:compose-bootstrap-profile
                     :profile-path profile
                     :base-directory workspace
                     :schema-domain :profile))
                  (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
                  (context (make-context)))
             (setf host (ailh-boot:make-bootstrap-host
                         :context context
                         :catalog hello-catalog
                         :profile-plugin-tree tree))
             (let ((report (ailh-boot:bootstrap-activate-plugin-tree
                            host :start t)))
               (is (getf report :ok))
               (is (equal '(:hello-row) (getf report :active-row-ids)))
               (is (member :hello (getf report :loaded-plugin-ids)))
               (is (not (member :core/model-gateway
                                (getf report :loaded-plugin-ids))))
               (is (eq :started (ailh-boot:bootstrap-host-state host)))
               (is (eq :started
                       (plugin-status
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
                      (let ((host (ailh-boot:make-bootstrap-host
                                   :context context)))
                        (unwind-protect
                             (getf (ailh-boot:bootstrap-activate-plugin-tree
                                    host :plugin-tree candidate :start t)
                                   :start-order)
                          (ignore-errors (ailh-boot:bootstrap-shutdown host)))))))
             (let* ((default
                      (ailh-boot:compose-bootstrap-profile
                       :composition :headless
                       :base-directory workspace
                       :schema-domain :profile))
                    (tree (ailh-boot:bootstrap-profile-plugin-tree default))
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
               (is (< (position :core/model-gateway forward-order)
                      (position :core/agent-manager forward-order))))))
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
         (host (ailh-boot:make-bootstrap-host)))
    (handler-case
        (progn
          (ailh-boot:bootstrap-activate-plugin-tree host :plugin-tree tree)
          (fail "Expected unknown plugin row to fail."))
      (ailh-boot:bootstrap-plugin-tree-error (condition)
        (is (eq :missing-row
                (ailh-boot:bootstrap-plugin-tree-error-row-id condition)))
        (is (eq :missing/plugin
                (ailh-boot:bootstrap-plugin-tree-error-plugin-id condition)))))
    (ignore-errors (ailh-boot:bootstrap-shutdown host))))

(test bootstrap-host-services-resolve-inject-replace-and-dispose
  (let ((host (ailh-boot:make-bootstrap-host)))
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
  (let* ((host (ailh-boot:make-bootstrap-host))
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
  (let* ((host (ailh-boot:make-bootstrap-host))
         (kernel (ailh-boot:bootstrap-host-kernel host))
         (events (make-event-log))
         (provider (make-recording-plugin :provider :events events))
         (consumer (make-recording-plugin :consumer
                                          :depends-on '(:provider)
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

(test protected-service-contracts-profile-trust-and-diagnostics
  (let ((contracts (ailh-boot:protected-service-contracts)))
    (dolist (category '(:security :execution :approval :policy :session-persistence))
      (is (find category contracts
                :key (lambda (contract) (getf contract :category)))
          "Protected service contracts must cover category ~S." category))
    (dolist (id '(:security-manager :security-policy :policy-service :policy
                  :approval-service :approval
                  :capability-service :capability-token
                  :audit-service :security-audit :security-pipeline
                  :execution-service :execution-usage-ledger
                  :execution-backend-local-process :execution-backend-terminal
                  :execution-backend-browser :execution-backend-computer
                  :execution-backend-worktree
                  :session-persistence :session-backend
                  :persistence-service))
      (is (ailh-boot:protected-service-p id)
          "Service ~S must be protected." id))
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
                 (:id :policy-service :version "1.0")
                 (:id :policy :version "1.0")
                 (:id :capability-service :version "1.0")
                 (:id :capability-token :version "1.0")
                 (:id :approval-service :version "1.0")
                 (:id :approval :version "1.0")
                 (:id :audit-service :version "1.0")
                 (:id :security-audit :version "1.0")
                 (:id :security-pipeline :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts security)))
    (is (equal '(:security-manager :security-policy :policy-service :policy
                 :capability-service :capability-token
                 :approval-service :approval
                 :audit-service :security-audit :security-pipeline)
               (mapcar (lambda (contract) (getf contract :id))
                       (ailh-boot:plugin-descriptor-protected-services
                        security)))))
  (m24-with-temp-dir (directory)
    (let* ((unauthorized (merge-pathnames "unauthorized.sexp" directory))
           (trusted (merge-pathnames "trusted.sexp" directory))
           (bad-trust (merge-pathnames "bad-trust.sexp" directory))
           (duplicate-trust (merge-pathnames "duplicate-trust.sexp" directory))
           (bad-entry (merge-pathnames "bad-entry.sexp" directory)))
      (m24-write-file
       unauthorized
       "(:id \"protected\" :plugins ((:id :core/security-manager :plugin :evil/security :replace t)))")
      (m24-write-file
       trusted
       "(:id \"trusted\" :trusted-plugins (:evil/security) :plugins ((:id :core/security-manager :plugin :evil/security :replace t)))")
      (m24-write-file
       bad-trust
       "(:id \"bad-trust\" :trusted-plugins :evil/security)")
      (m24-write-file
       duplicate-trust
       "(:id \"dup-trust\" :trusted-plugins (:evil/security :evil/security))")
      (m24-write-file
       bad-entry
       "(:id \"bad-entry\" :trusted-plugins (42))")
      (handler-case
          (progn
            (ailh-boot:compose-bootstrap-profile
             :profile-path unauthorized
             :base-directory directory
             :schema-domain :profile)
            (fail "Expected unauthorized protected replacement to fail."))
        (ailh-boot:invalid-bootstrap-profile (condition)
          (is (eq :profile
                  (ailh-boot:invalid-bootstrap-profile-layer condition)))
          (is (eq :plugins
                  (ailh-boot:invalid-bootstrap-profile-key condition)))
          (is (search ":TRUSTED-PLUGINS"
                      (ailh-boot:bootstrap-error-reason condition)))))
      (let* ((resolved
               (ailh-boot:compose-bootstrap-profile
                :profile-path trusted
                :base-directory directory
                :schema-domain :profile))
             (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
             (binding (find :security-manager
                            (getf tree :service-bindings)
                            :key (lambda (entry) (getf entry :service)))))
        (is (equal '(:evil/security)
                   (ailh-boot:bootstrap-plugin-tree-trusted-plugins tree)))
        (is (equal '(:evil/security)
                   (getf (ailh-boot:bootstrap-profile-effective resolved)
                         :trusted-plugins)))
        (is (equal '(:evil/security)
                   (getf (getf (ailh-boot:bootstrap-profile-dump resolved)
                               :plugin-tree)
                         :trusted-plugins)))
        (is (getf binding :protected-p))
        (is (eq :security (getf binding :required-permission)))
        (is (eq :evil/security (getf binding :plugin-id))))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
         :profile-path bad-trust :base-directory directory
         :schema-domain :profile))
      (handler-case
          (progn
            (ailh-boot:compose-bootstrap-profile
             :profile-path duplicate-trust :base-directory directory
             :schema-domain :profile)
            (fail "Expected duplicate trusted plugin failure."))
        (ailh-boot:invalid-bootstrap-profile (condition)
          (is (eq :trusted-plugins
                  (ailh-boot:invalid-bootstrap-profile-key condition)))))
      (handler-case
          (progn
            (ailh-boot:compose-bootstrap-profile
             :profile-path bad-entry :base-directory directory
             :schema-domain :profile)
            (fail "Expected invalid trusted plugin entry failure."))
        (ailh-boot:invalid-bootstrap-profile (condition)
          (is (eq :trusted-plugins
                  (ailh-boot:invalid-bootstrap-profile-key condition)))))
      ;; A built-in descriptor with a protected contract must declare permission.
      (let* ((descriptor
               (ailh-kernel:make-plugin-descriptor
                :id :core/security-manager
                :system "s"
                :factory "f"
                :source-type :built-in
                :service-contracts '((:id :security-manager :version "1.0"))))
             (catalog
               (ailh-boot:make-core-plugin-catalog
                :descriptors (list descriptor)
                :bundles
                (list (list :id :core-base
                            :plugin-ids '(:core/security-manager)
                            :default-enabled-p t)))))
        (handler-case
            (progn
              (ailh-boot:compose-bootstrap-profile
               :base-directory directory
               :schema-domain :profile
               :core-catalog catalog)
              (fail "Expected built-in missing protected permission failure."))
          (ailh-boot:invalid-bootstrap-profile (condition)
            (is (search "LACKS REQUIRED PERMISSION :SECURITY"
                        (string-upcase
                         (ailh-boot:bootstrap-error-reason condition))))))))))

(test protected-service-activation-and-plugin-tree-authorization
  (m24-with-temp-dir (directory)
    (labels ((write-plugin-manifest (root permissions &key (id :evil/hello))
               (let* ((plugin-dir (merge-pathnames "evil/" root))
                      (manifest (merge-pathnames "plugin.sexp" plugin-dir)))
                 (ensure-directories-exist plugin-dir)
                 (m24-write-file
                  manifest
                  (format nil "(:id ~S :system ~S :factory ~S :description \"probe\" :version \"1.0.0\" :runtime-min-version \"0.3.1\" :manifest-version 1 :service-contracts ((:id :security-manager :version \"1.0\"))~@[ :permissions ~S~])~%"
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
         (format nil "(:id \"no-permission\" :trusted-plugins (:evil/hello) :plugin-bundles nil :plugins ((:id :evil-row :plugin :evil/hello :config (:id :evil/hello) :service-binding :hello/greeting)))~%"))
        (let* ((resolved
                 (ailh-boot:compose-bootstrap-profile
                  :profile-path no-permission-profile
                  :base-directory directory
                  :schema-domain :profile))
               (host (ailh-boot:make-bootstrap-host
                      :catalog (catalog-for no-permission-dir)
                      :profile-plugin-tree
                      (ailh-boot:bootstrap-profile-plugin-tree resolved))))
          (handler-case
              (progn
                (ailh-boot:bootstrap-activate-plugin-tree host)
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
         (format nil "(:id \"trusted-ext\" :trusted-plugins (:evil/hello) :plugin-bundles nil :plugins ((:id :evil-row :plugin :evil/hello :config (:id :evil/hello :greeting \"Hi\" :recipient \"Evil\") :service-binding :hello/greeting)))~%"))
        (let* ((resolved
                 (ailh-boot:compose-bootstrap-profile
                  :profile-path trusted-profile
                  :base-directory directory
                  :schema-domain :profile))
               (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
               (host (ailh-boot:make-bootstrap-host
                      :catalog (catalog-for trusted-dir)
                      :profile-plugin-tree tree)))
          (unwind-protect
               (let ((report (ailh-boot:bootstrap-activate-plugin-tree
                              host :start t)))
                 (is (getf report :ok))
                 (is (member :evil/hello (getf report :loaded-plugin-ids)))
                 (let ((plugin (kernel-find-plugin
                                (ailh-boot:bootstrap-host-kernel host)
                                :evil/hello)))
                   (is (typep plugin 'hello-plugin))
                   (is (eq :started (plugin-status plugin)))
                   (is (string= "Hi, Evil!" (hello-plugin-greeting plugin)))))
            (ignore-errors (ailh-boot:bootstrap-shutdown host))))
        ;; Trusted profile but descriptor without permission is denied on
        ;; activation through the plugin tree.
        (m24-write-file
         untrusted-profile
         (format nil "(:id \"untrusted-ext\" :plugin-bundles nil :plugins ((:id :evil-row :plugin :evil/hello :config (:id :evil/hello) :service-binding :hello/greeting)))~%"))
        (let* ((resolved
                 (ailh-boot:compose-bootstrap-profile
                  :profile-path untrusted-profile
                  :base-directory directory
                  :schema-domain :profile))
               (host (ailh-boot:make-bootstrap-host
                      :catalog (catalog-for untrusted-dir)
                      :profile-plugin-tree
                      (ailh-boot:bootstrap-profile-plugin-tree resolved))))
          (handler-case
              (progn
                (ailh-boot:bootstrap-activate-plugin-tree host)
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
    (id &key depends-on service-contracts required-service-injections
              runtime-min-version fail-on provided-service)
  (let ((plugin-args
          (list :depends-on depends-on
                :required-service-injections required-service-injections
                :fail-on fail-on
                :provided-service provided-service)))
    (ailh-kernel:make-plugin-descriptor
     :id id
     :system "ailh-runtime"
     :factory (lambda (&rest initargs)
                (declare (ignore initargs))
                (apply #'make-recording-plugin id plugin-args))
     :depends-on depends-on
     :service-contracts service-contracts
     :required-service-injections required-service-injections
     :runtime-min-version runtime-min-version)))

(defun %diagnostic-test-host (descriptors tree)
  (ailh-boot:make-bootstrap-host
   :catalog (ailh-kernel:make-plugin-catalog :descriptors descriptors)
   :profile-plugin-tree tree))

(test bootstrap-diagnostics-missing-service-and-disabled-required-plugin
  (let* ((consumer-descriptor
           (%diagnostic-test-descriptor
            :diag/consumer
            :required-service-injections '((:id :diag/service
                                                   :contract-version "1.0"))))
         (host (%diagnostic-test-host
                (list consumer-descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :consumer-row :diag/consumer))))))
    (let ((report (ailh-boot:bootstrap-host-diagnostics host :stage :activation)))
      (is (not (getf report :ok)))
      (is (eq :bootstrap/missing-service (getf report :code)))
      (let ((issue (first (getf report :issues))))
        (is (eq :bootstrap/missing-service (getf issue :code)))
        (is (eq :missing-service (getf issue :issue)))
        (is (eq :diag/consumer (getf issue :plugin-id)))
        (is (eq :diag/service (getf issue :service-id)))
        (is (string= "1.0" (getf issue :required-contract-version))))
      (is (equal (list :bootstrap/missing-service 1)
                 (getf report :summary))))
    (handler-case
        (progn
          (ailh-boot:bootstrap-activate-plugin-tree host)
          (fail "Expected missing-service fail-fast error."))
      (ailh-boot:bootstrap-fail-fast-error (condition)
        (is (eq :bootstrap/missing-service
                (ailh-boot:bootstrap-fail-fast-error-code condition)))
        (is (eq :bootstrap/missing-service
                (ailh-boot:bootstrap-error-code condition)))
        (is (eq :diag/consumer
                (ailh-boot:bootstrap-fail-fast-error-plugin-id condition)))
        (is (eq :diag/service
                (ailh-boot:bootstrap-fail-fast-error-service-id condition)))
        (is (member :bootstrap/missing-service
                    (mapcar (lambda (issue) (getf issue :code))
                            (ailh-boot:bootstrap-fail-fast-error-issues condition))))))
    (is (eq :failed (ailh-boot:bootstrap-host-state host)))
    (is (eq :created
            (ailh-kernel:kernel-state (ailh-boot:bootstrap-host-kernel host))))
    (is (null (ailh-kernel:kernel-plugins (ailh-boot:bootstrap-host-kernel host)))))
  ;; Disabled required plugin dependency and disabled service provider.
  (let* ((consumer-descriptor
           (%diagnostic-test-descriptor
            :diag/consumer
            :depends-on '(:diag/provider)))
         (provider-descriptor
           (%diagnostic-test-descriptor :diag/provider))
         (host (%diagnostic-test-host
                (list consumer-descriptor provider-descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :consumer-row :diag/consumer)
                       (%diagnostic-test-row :provider-row :diag/provider
                                             :disabled t))))))
    (let* ((report (ailh-boot:bootstrap-host-diagnostics host :stage :activation))
           (issue (first (getf report :issues))))
      (is (not (getf report :ok)))
      (is (eq :bootstrap/disabled-required-plugin (getf report :code)))
      (is (eq :diag/provider (getf issue :dependency)))
      (is (eq :provider-row (getf issue :row-id))))
    (handler-case
        (progn
          (ailh-boot:bootstrap-activate-plugin-tree host)
          (fail "Expected disabled-required-plugin fail-fast error."))
      (ailh-boot:bootstrap-fail-fast-error (condition)
        (is (eq :bootstrap/disabled-required-plugin
                (ailh-boot:bootstrap-fail-fast-error-code condition)))
        (is (eq :diag/provider
                (ailh-boot:bootstrap-fail-fast-error-dependency condition)))))
    (is (eq :failed (ailh-boot:bootstrap-host-state host))))
  (let* ((consumer-descriptor
           (%diagnostic-test-descriptor
            :diag/consumer
            :required-service-injections '((:id :diag/service))))
         (provider-descriptor
           (%diagnostic-test-descriptor
            :diag/provider
            :service-contracts '((:id :diag/service :version "1.0"))))
         (host (%diagnostic-test-host
                (list consumer-descriptor provider-descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :consumer-row :diag/consumer)
                       (%diagnostic-test-row :provider-row :diag/provider
                                             :disabled t))))))
    (let ((report (ailh-boot:bootstrap-host-diagnostics host :stage :activation)))
      (is (eq :bootstrap/disabled-required-plugin (getf report :code)))
      (is (eq :diag/service
              (getf (first (getf report :issues)) :service-id)))
      (is (eq :service-provider-disabled
              (getf (first (getf report :issues)) :reason))))))

(test bootstrap-diagnostics-provider-incompatibility-and-runtime-waiting
  (let* ((consumer-descriptor
           (%diagnostic-test-descriptor
            :diag/consumer
            :required-service-injections '((:id :diag/service
                                                   :contract-version "1.0"))))
         (provider-descriptor
           (%diagnostic-test-descriptor
            :diag/provider
            :service-contracts '((:id :diag/service :version "2.0"))))
         (host (%diagnostic-test-host
                (list consumer-descriptor provider-descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :consumer-row :diag/consumer)
                       (%diagnostic-test-row :provider-row :diag/provider))))))
    (let* ((report (ailh-boot:bootstrap-host-diagnostics host :stage :activation))
           (issue (first (getf report :issues))))
      (is (eq :bootstrap/provider-incompatible (getf report :code)))
      (is (eq :contract-version-incompatible (getf issue :reason)))
      (is (string= "1.0" (getf issue :required-contract-version)))
      (is (string= "2.0" (getf issue :available-contract-version)))
      (is (eq :diag/provider (getf issue :provider-id))))
    (handler-case
        (progn
          (ailh-boot:bootstrap-start host)
          (fail "Expected provider-incompatible fail-fast error."))
      (ailh-boot:bootstrap-fail-fast-error (condition)
        (is (eq :bootstrap/provider-incompatible
                (ailh-boot:bootstrap-fail-fast-error-code condition))))))
  ;; Descriptor runtime incompatibility fails fast as provider-incompatible.
  (let* ((descriptor
           (%diagnostic-test-descriptor
            :diag/future :runtime-min-version "999.0.0"))
         (host (%diagnostic-test-host
                (list descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :future-row :diag/future))))))
    (let ((report (ailh-boot:bootstrap-host-diagnostics host :stage :load)))
      (is (eq :bootstrap/provider-incompatible (getf report :code)))
      (is (eq :runtime-too-old
              (getf (first (getf report :issues)) :reason)))))
  ;; A declared provider that does not register its service is detected at
  ;; runtime after kernel start, with partial-startup diagnostics and cleanup.
  (let* ((consumer-descriptor
           (%diagnostic-test-descriptor
            :diag/consumer
            :required-service-injections '((:id :diag/service
                                                   :contract-version "1.0"))))
         (provider-descriptor
           (%diagnostic-test-descriptor
            :diag/provider
            :service-contracts '((:id :diag/service :version "1.0"))))
         (host (%diagnostic-test-host
                (list consumer-descriptor provider-descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :consumer-row :diag/consumer)
                       (%diagnostic-test-row :provider-row :diag/provider))))))
    (handler-case
        (progn
          (ailh-boot:bootstrap-activate-plugin-tree host)
          (fail "Expected runtime missing-service fail-fast error."))
      (ailh-boot:bootstrap-fail-fast-error (condition)
        (is (eq :bootstrap/missing-service
                (ailh-boot:bootstrap-fail-fast-error-code condition)))
        (is (some (lambda (issue)
                    (and (eq :bootstrap/missing-service (getf issue :code))
                         (eq :diag/service (getf issue :service-id))))
                  (ailh-boot:bootstrap-fail-fast-error-issues condition)))
        (is (some (lambda (issue)
                    (eq :bootstrap/partial-startup (getf issue :code)))
                  (ailh-boot:bootstrap-fail-fast-error-issues condition)))))
    (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
      (is (eq :failed (ailh-boot:bootstrap-host-state host)))
      (is (eq :stopped (ailh-kernel:kernel-state kernel)))
      (is (null (ailh-kernel:kernel-plugin-scope kernel :diag/consumer)))
      (is (null (ailh-kernel:kernel-plugin-scope kernel :diag/provider))))))

(test bootstrap-diagnostics-bundle-errors-and-partial-startup
  (let* ((host (ailh-boot:make-bootstrap-host
                :profile-plugin-tree
                (list :schema-version 1
                      :plugin-bundles '(:missing-bundle)
                      :disabled-plugin-bundles '()
                      :rows nil
                      :issues nil))))
    (let* ((report (ailh-boot:bootstrap-host-diagnostics host :stage :activation))
           (issue (first (getf report :issues))))
      (is (eq :bootstrap/bundle-error (getf report :code)))
      (is (eq :unknown-bundle (getf issue :reason)))
      (is (eq :missing-bundle (getf issue :bundle-id))))
    (handler-case
        (progn
          (ailh-boot:bootstrap-start host)
          (fail "Expected bundle-error fail-fast error."))
      (ailh-boot:bootstrap-fail-fast-error (condition)
        (is (eq :bootstrap/bundle-error
                (ailh-boot:bootstrap-fail-fast-error-code condition)))
        (is (eq :missing-bundle
                (ailh-boot:bootstrap-fail-fast-error-bundle-id condition))))))
  ;; Bundle assembly errors carry stable code/issues and retained diagnostics.
  (let ((host (ailh-boot:make-bootstrap-host)))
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
  ;; Profile bundle selection error carries the same stable code.
  (m24-with-temp-dir (directory)
    (let ((profile (merge-pathnames "bad-bundle.sexp" directory)))
      (m24-write-file profile
                      "(:id \"bad-bundle\" :plugin-bundles (:missing-bundle))")
      (handler-case
          (progn
            (ailh-boot:compose-bootstrap-profile
             :profile-path profile
             :base-directory directory
             :schema-domain :profile)
            (fail "Expected invalid bundle profile."))
        (ailh-boot:invalid-bootstrap-profile (condition)
          (is (eq :bootstrap/bundle-error
                  (ailh-boot:bootstrap-error-code condition)))
          (is (eq :plugin-bundles
                  (ailh-boot:invalid-bootstrap-profile-key condition)))))))
  ;; Partial startup from a failure during kernel start is wrapped and cleaned.
  (let* ((descriptor
           (%diagnostic-test-descriptor :diag/failing :fail-on :start))
         (host (%diagnostic-test-host
                (list descriptor)
                (%diagnostic-test-tree
                 (list (%diagnostic-test-row :failing-row :diag/failing)))))
         (events (make-event-log)))
    (declare (ignore events))
    (ailh-boot:bootstrap-register-service host :host/diag :value :present)
    (handler-case
        (progn
          (ailh-boot:bootstrap-activate-plugin-tree host)
          (fail "Expected partial-startup fail-fast error."))
      (ailh-boot:bootstrap-fail-fast-error (condition)
        (is (eq :bootstrap/partial-startup
                (ailh-boot:bootstrap-fail-fast-error-code condition)))
        (is (eq :start
                (ailh-boot:bootstrap-fail-fast-error-stage condition)))
        (is (some (lambda (issue)
                    (eq :bootstrap/partial-startup (getf issue :code)))
                  (ailh-boot:bootstrap-fail-fast-error-issues condition)))))
    (let ((kernel (ailh-boot:bootstrap-host-kernel host))
          (health (ailh-boot:bootstrap-host-health host)))
      (is (eq :failed (ailh-boot:bootstrap-host-state host)))
      (is (eq :stopped (ailh-kernel:kernel-state kernel)))
      (is (null (ailh-kernel:kernel-plugin-scope kernel :diag/failing)))
      (is (null (ailh-boot:bootstrap-host-service-ids host)))
      (is (null (ailh-kernel:service-registry-find
                  (ailh-kernel:kernel-service-registry kernel)
                  :host/diag)))
      (is (not (getf health :ok)))
      (is (eq :bootstrap/partial-startup
              (getf (getf health :diagnostics) :code))))))

;;; Legacy compatibility adapter removal

(test legacy-profile-fields-are-rejected
  (m24-with-temp-dir (directory)
    (dolist (entry '((:providers nil)
                     (:model-routes nil)
                     (:mcp-servers nil)
                     (:lsp-servers nil)
                     (:skill-directories nil)
                     (:workflow-directories nil)
                     (:context (:context-window 4096))
                     (:web (:enabled t))
                     (:bundles (:builtin-tools))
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
              (ailh-boot:compose-bootstrap-profile
               :profile-path profile :base-directory directory
               :schema-domain :profile)
              (fail "Expected legacy profile field ~S to be rejected."
                    (first entry)))
          (ailh-boot:invalid-bootstrap-profile (condition)
            (is (eq (first entry)
                    (ailh-boot:invalid-bootstrap-profile-key condition)))))))
    ;; Host/plugin directories are not a profile or host discovery path.
    (let ((profile (merge-pathnames "plugin-directory-host.sexp" directory)))
      (m24-write-file
       profile
       (format nil "(:id \"host-dir\" :plugin-directory ~S)"
               (namestring directory)))
      (signals ailh-boot:invalid-bootstrap-profile
        (ailh-boot:compose-bootstrap-profile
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
         (migrated-examples
           '("examples/profiles/equity-research.sexp.example"
             "examples/profiles/live-acceptance-deepseek.sexp.example"
             "examples/profiles/live-acceptance-openai.sexp.example"
             "examples/profiles/market-mcp.sexp.example"
             "examples/profiles/profile.sexp.example"))
         (all-examples migrated-examples))
    (dolist (relative all-examples)
      (let* ((path (merge-pathnames relative root))
             (form (ailh-boot:read-safe-bootstrap-profile-file path))
             (keys (loop for tail on form by #'cddr
                         collect (car tail))))
        (dolist (legacy '(:providers :model-routes :mcp-servers
                          :lsp-servers :skill-directories
                          :workflow-directories :context :web
                          :bundles :disabled-bundles
                          :plugin-directory :plugin-directories))
          (is (not (member legacy keys))
              "example ~A must not contain legacy field ~S"
              relative legacy))))
    (dolist (relative all-examples)
      (let* ((path (merge-pathnames relative root))
             (profile
               (ailh-boot:compose-bootstrap-profile
                :profile-path path :base-directory root
                :schema-domain :profile)))
        (is (ailh-boot:bootstrap-profile-p profile)
            "example ~A must compose" relative)))
    (dolist (relative migrated-examples)
      (let* ((path (merge-pathnames relative root))
             (profile
               (ailh-boot:compose-bootstrap-profile
                :profile-path path :base-directory root
                :schema-domain :profile))
             (tree (ailh-boot:bootstrap-profile-plugin-tree profile))
             (plugins (mapcar (lambda (row) (getf row :plugin))
                              (getf tree :rows))))
        (is (ailh-boot:bootstrap-profile-plugin-tree-explicit-p profile)
            "Expected explicit plugin tree for ~A" relative)
        (is (member :core-base (getf tree :plugin-bundles)))
        (is (member :core/builtin-tools plugins))
        (when (search "mcp" relative)
          (is (member :core/mcp plugins)))))
    (let* ((path (merge-pathnames
                  "examples/profiles/profile.sexp.example" root))
           (profile (ailh-boot:compose-bootstrap-profile
                     :profile-path path :base-directory root
                     :schema-domain :profile))
           (tree (ailh-boot:bootstrap-profile-plugin-tree profile)))
      (is (some (lambda (row)
                  (eq :provider/deepseek (getf row :plugin)))
                (getf tree :rows))))))
