(in-package #:ailh-tests)

(in-suite :ailh-runtime-host-composition)

(defun host-composition-shutdown-profile (loaded)
  (when loaded
    (ailh-kernel:with-cleanup-errors-ignored
      (runtime-close (headless-profile-runtime loaded)))
    (ailh-kernel:with-cleanup-errors-ignored
      (ailh-boot:bootstrap-shutdown
       (headless-profile-bootstrap-host loaded)))))

(defun host-composition-service (services id)
  (ailh-kernel:service-registry-resolve services id))

(test composed-control-host-resolves-orchestration-runtime-service-without-context-binding
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "control-orchestration-service.sexp" directory))
           (loaded nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"control-orchestration-service\" :configuration (:workspace-root ~S :workspace-directory ~S :session-directory nil :start-plugins t) :bundles (:core-base :core-orchestration))~%"
               (namestring workspace) (namestring workspace)))
      (unwind-protect
           (progn
             (setf loaded (load-headless-profile profile))
             (let* ((bootstrap-host (headless-profile-bootstrap-host loaded))
                    (context (headless-profile-context loaded))
                    (kernel (headless-profile-kernel loaded))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (factory (ailh-boot:bootstrap-resolve-service
                              bootstrap-host :host/control-host-factory
                              :contract-version "1.0"))
                    (host (funcall factory :auth-token "secret")))
               (is (eq (ailh-kernel:service-registry-resolve
                        services :orchestration-runtime)
                       (runtime-orchestration (headless-profile-runtime loaded))))
               (is (context-service-present-p context :orchestration-runtime))
               (let ((orchestration (control-host-orchestration host))
                     (snapshot (control-host-snapshot host)))
                 (is (not (null (getf orchestration :runtime))))
                 (is (not (null (getf snapshot :orchestration))))
                 (is (= 4 (getf (getf (getf orchestration :runtime) :subagents)
                                :max-active)))
                 (is (= 4 (getf (getf (getf snapshot :orchestration) :subagents)
                                :max-active))))))
        (host-composition-shutdown-profile loaded)))))

(test production-profile-activates-core-plugin-tree-and-resolves-services
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (artifacts (merge-pathnames "artifacts/" directory))
           (attachments (merge-pathnames "attachments/" directory))
           (profile (merge-pathnames "research.sexp" directory))
           (loaded nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       (merge-pathnames "skills/demo/skill.sexp" workspace)
       "(:id :demo :name \"Demo\" :description \"Demo skill\" :instructions \"Use demo.\")")
      (m24-write-file
       (merge-pathnames "workflows/demo/workflow.sexp" workspace)
       "(:id :demo-workflow :description \"Demo workflow\" :steps ((:id :first :description \"First\" :prompt \"Do {{input}}\")))")
      (m24-write-file
       profile
       (format nil "(:id \"host-composition-prod\" :configuration (:workspace-root ~S :workspace-directory ~S :session-directory nil :allow-network-p t :approval-policy :never :sandbox-mode :workspace-write :start-plugins t :artifact-directory ~S :attachment-directory ~S) :bundles (:core-base :core-orchestration) :plugins ((:id :core/builtin-tools :plugin :core/builtin-tools :config (:web-config (:enabled t :search-backend :none))) (:id :core/context-budgets :plugin :core/context-budgets :config (:context-window 4096 :output-reserve 128 :pressure-threshold 0.6 :critical-threshold 0.85)) (:id :core/context-compaction :plugin :core/context-compaction :config (:keep-recent-turns 2 :keep-recent-events 3 :prune-tool-results-p nil :keep-recent-tool-results 1 :max-summary-chars 512 :spill-max-inline-bytes 128 :spill-preview-bytes 32 :spill-enabled-p nil))))~%"
               (namestring workspace) (namestring workspace)
               (namestring artifacts) (namestring attachments)))
      (unwind-protect
           (progn
             (setf loaded (load-headless-profile profile))
             (let* ((runtime (headless-profile-runtime loaded))
                    (kernel (headless-profile-kernel loaded))
                    (host (headless-profile-bootstrap-host loaded))
                    (context (headless-profile-context loaded))
                    (services (ailh-kernel:kernel-service-registry kernel)))
               (is (ailh-kernel:kernel-running-p kernel))
               (is (getf (ailh-boot:bootstrap-host-diagnostics host :stage :health)
                         :ok))
               (dolist (plugin-id '(:core/prompt-registry
                                    :core/workspace-instructions
                                    :core/context-budgets
                                    :core/context-compaction
                                    :core/content-store
                                    :provider/content-file
                                    :core/attachment-store
                                    :provider/attachment-file
                                    :core/security-manager
                                    :core/execution-usage-ledger
                                    :core/execution-service
                                    :core/execution
                                    :core/tool-registry
                                    :core/tool-executor
                                    :core/model-gateway
                                    :core/agent-registry
                                    :core/agent-loop
                                    :core/agent-manager
                                    :core/run-manager
                                    :core/builtin-tools
                                    :core/skills
                                    :core/workflow
                                    :core/orchestration-scheduler
                                    :core/subagent-manager
                                    :core/orchestration))
                 (let ((plugin (ailh-kernel:kernel-find-plugin kernel plugin-id)))
                   (is (not (null plugin)) "Missing started plugin ~S." plugin-id)
                   (when plugin
                     (is (eq :activated (ailh-kernel:plugin-state plugin))))))
               (is (eq (runtime-prompt-registry runtime)
                       (host-composition-service services :prompt-registry)))
               (is (eq (runtime-workspace-instruction-loader runtime)
                       (host-composition-service services :workspace-instructions)))
               (is (eq (runtime-budget-registry runtime)
                       (host-composition-service services :context-budgets)))
               (is (eq (runtime-compaction-policy runtime)
                       (host-composition-service services :context-compaction)))
               (is (eq (runtime-spill-policy runtime)
                       (host-composition-service services :context-spill)))
               (is (eq (runtime-content-store runtime)
                       (host-composition-service services :content-store)))
               (is (eq (runtime-attachment-store runtime)
                       (host-composition-service services :attachment-store)))
               (is (eq (runtime-security-manager runtime)
                       (host-composition-service services :security-manager)))
               (is (eq (runtime-execution-service runtime)
                       (host-composition-service services :execution-service)))
               (is (eq (runtime-execution runtime)
                       (host-composition-service services :execution)))
               (is (eq (runtime-tool-registry runtime)
                       (host-composition-service services :tool-registry)))
               (is (eq (runtime-tool-executor runtime)
                       (host-composition-service services :tool-executor)))
               (is (eq (runtime-model-gateway runtime)
                       (host-composition-service services :model-gateway)))
               (is (eq (runtime-agent-manager runtime)
                       (host-composition-service services :agent-manager)))
               (is (eq (ailh-services:runtime-skill-registry runtime)
                       (host-composition-service services :skill-registry)))
               (is (eq (ailh-services:runtime-workflow-registry runtime)
                       (host-composition-service services :workflow-registry)))
               (is (eq (runtime-subagent-manager runtime)
                       (host-composition-service services :subagent-manager)))
               (let ((backend (ailh-orchestration:subagent-manager-backend
                               (runtime-subagent-manager runtime))))
                 (is (typep backend 'ailh-session:file-session-backend))
                 (is (search "subagent-sessions/"
                             (namestring
                              (ailh-session:file-session-backend-directory
                               backend)))))
               (is (eq (runtime-orchestration runtime)
                       (host-composition-service services :orchestration-runtime)))
               (is (eq (ailh-orchestration-runtime-protocol:context-orchestration-runtime context)
                       (host-composition-service services :orchestration-runtime)))
               (let* ((budget (ailh-context:context-budget-registry-default
                               (runtime-budget-registry runtime)))
                      (compaction (runtime-compaction-policy runtime))
                      (spill (runtime-spill-policy runtime))
                      (content (runtime-content-store runtime))
                      (stored-attachments (runtime-attachment-store runtime))
                      (executor (runtime-tool-executor runtime)))
                 (is (= 4096
                        (ailh-context:context-budget-context-window budget)))
                 (is (= 128
                        (ailh-context:context-budget-output-reserve budget)))
                 (is (= 2
                        (ailh-context:compaction-policy-keep-recent-turns
                         compaction)))
                 (is (not (ailh-content:spill-policy-enabled-p spill)))
                 (is (typep content 'ailh-content:file-content-store))
                 (is (string=
                      (namestring (truename artifacts))
                      (namestring
                       (truename
                        (ailh-content:file-content-store-directory content)))))
                 (is (string=
                      (namestring (truename attachments))
                      (namestring
                       (truename
                        (ailh-content:attachment-store-directory
                         stored-attachments)))))
                 (is (eq :never
                         (ailh-tools:tool-executor-approval-policy executor)))
                 (is (eq :workspace-write
                         (ailh-tools:sandbox-policy-mode
                          (ailh-tools:tool-executor-sandbox-policy executor))))
                 (is (eq :never
                         (ailh-execution-core:execution-service-approval-policy
                          (runtime-execution-service runtime)))))
               (let ((tools (ailh-tools:tool-registry-ids
                             (runtime-tool-registry runtime))))
                 (dolist (tool-id (ailh-builtins:builtin-tool-ids))
                   (is (member tool-id tools :test #'eq)))
                 (is (member :demo
                             (ailh-skills:skill-registry-ids
                              (ailh-services:runtime-skill-registry runtime))
                             :test #'eq))
                 (is (member :demo-workflow
                             (ailh-workflow:workflow-registry-ids
                              (ailh-services:runtime-workflow-registry runtime))
                             :test #'eq)))
               (let* ((host-tree (test-bootstrap-host-profile-plugin-tree host))
                      (rows (ailh-boot:bootstrap-plugin-tree-rows host-tree))
                      (content-row (find :provider/content-memory rows
                                         :key (lambda (row) (getf row :id))
                                         :test #'eq)))
                 (is (find :core/builtin-tools rows
                           :key (lambda (row) (getf row :plugin))
                           :test #'eq))
                 (is (not (null content-row)))
                 (is (eq :provider/content-file
                         (getf content-row :plugin))))))
        (host-composition-shutdown-profile loaded)))))

(test external-plugin-metadata-composes-profile-row-defaults
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (home (merge-pathnames "home/" directory))
           (xdg-data (merge-pathnames "data/" directory))
           (xdg-config (merge-pathnames "config/" directory))
           (xdg-state (merge-pathnames "state/" directory))
           (xdg-cache (merge-pathnames "cache/" directory))
           (plugin-dir (merge-pathnames
                        "ailisp-harness/plugins/hello/" xdg-data))
           (manifest (merge-pathnames "plugin.sexp" plugin-dir))
           (profile (merge-pathnames "external-metadata.sexp" directory))
           (adapter
             (make-fake-runtime-adapter
              :environment
              (list (cons "HOME" (namestring home))
                    (cons "XDG_DATA_HOME" (namestring xdg-data))
                    (cons "XDG_CONFIG_HOME" (namestring xdg-config))
                    (cons "XDG_STATE_HOME" (namestring xdg-state))
                    (cons "XDG_CACHE_HOME" (namestring xdg-cache)))))
           (loaded nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       manifest
       (format nil "(:id :hello :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :description \"External metadata probe.\" :version \"1.0.0\" :kernel-compatibility (:min-version \"0.3.1\") :manifest-version 2 :dependencies (:required nil :optional nil) :provides (:services ((:id :hello/greeting :version \"1.0\")) :events nil) :consumes (:services nil :events nil) :configuration nil :capabilities nil :permissions nil :metadata (:runtime-config (:bindings ((:config-key :greeting :source :runtime-id) (:config-key :punctuation :constant \"?\")))))~%"))
      (m24-write-file
       profile
       (format nil "(:id \"external-meta-profile\" :configuration (:workspace-root ~S :workspace-directory ~S :session-directory nil :start-plugins t) :bundles (:core-base) :plugins ((:id :hello-row :plugin :hello)))~%"
               (namestring workspace) (namestring workspace)))
      (with-runtime-adapter (adapter)
        (unwind-protect
             (progn
               (setf loaded (load-headless-profile profile))
               (let* ((kernel (headless-profile-kernel loaded))
                      (hello (ailh-kernel:kernel-find-plugin kernel :hello)))
                 (is (not (null hello)))
                 (is (eq :activated (ailh-kernel:plugin-state hello)))
                 (is (string= "external-meta-profile, AILisp Harness?"
                              (hello-plugin-greeting hello)))))
          (host-composition-shutdown-profile loaded))))))

(test explicit-plugin-row-config-overrides-runtime-translation
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "explicit.sexp" directory))
           (loaded nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"host-composition-explicit\" :configuration (:workspace-root ~S :workspace-directory ~S :session-directory nil :start-plugins t) :bundles (:core-base) :plugins ((:id :core/context-budgets :plugin :core/context-budgets :config (:context-window 2048 :output-reserve 64 :pressure-threshold 0.5 :critical-threshold 0.8))))~%"
               (namestring workspace) (namestring workspace)))
      (unwind-protect
           (progn
             (setf loaded (load-headless-profile profile))
             (let* ((runtime (headless-profile-runtime loaded))
                    (kernel (headless-profile-kernel loaded))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (budget (ailh-context:context-budget-registry-default
                             (runtime-budget-registry runtime))))
               (is (ailh-kernel:kernel-running-p kernel))
               (is (eq (runtime-budget-registry runtime)
                       (host-composition-service services :context-budgets)))
               (is (= 2048
                      (ailh-context:context-budget-context-window budget)))
               (is (null (ailh-kernel:kernel-find-plugin
                          kernel :core/builtin-tools)))
               (is (null (ailh-tools:tool-registry-ids
                          (runtime-tool-registry runtime))))))
        (host-composition-shutdown-profile loaded)))))

(test explicit-empty-plugin-tree-requires-declared-core-services
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "empty-tree.sexp" directory))
           (loaded nil)
           (caught nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"host-composition-empty-tree\" :configuration (:workspace-root ~S :workspace-directory ~S :session-directory nil :start-plugins t) :bundles nil :plugins nil)~%"
               (namestring workspace) (namestring workspace)))
      (unwind-protect
           (progn
             (handler-case
                 (setf loaded (load-headless-profile profile))
               (condition (condition)
                 (setf caught condition)))
             (is (not (null caught)))
             (is (null loaded))
             (is (search "PROMPT-REGISTRY" (princ-to-string caught))))
        (host-composition-shutdown-profile loaded)))))

(test runtime-service-registry-validates-types-and-fails-closed-when-empty
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (wrong-registry (ailh-kernel:make-service-registry))
           (empty-registry (ailh-kernel:make-service-registry))
           (config nil)
           (condition nil))
      (ensure-directories-exist workspace)
      (setf config
            (make-runtime-config
             :id "host-composition-service-contract"
             :workspace-root (namestring workspace)
             :workspace-directory (namestring workspace)
             :artifact-directory nil
             :attachment-directory nil))
      (ailh-kernel:service-registry-register
       wrong-registry :prompt-registry
       :value :not-a-prompt-registry
       :contract-version "1.0")
      (handler-case
          (ailh-services:make-runtime
           :context (make-context)
           :config config
           :service-registry wrong-registry)
        (ailh-services:invalid-runtime-config (caught)
          (setf condition caught)))
      (is (not (null condition)))
      (is (search ":PROMPT-REGISTRY"
                  (string-upcase
                   (ailh-services:runtime-error-reason condition))))
      (handler-case
          (progn
            (ailh-services:make-runtime
             :context (make-context)
             :config config
             :service-registry empty-registry)
            (is nil "Expected missing core services to fail closed."))
        (ailh-services:invalid-runtime-config (caught)
          (is (search ":PROMPT-REGISTRY"
                      (string-upcase
                       (ailh-services:runtime-error-reason caught)))))))))

(test runtime-assembly-requires-service-registry
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (config nil))
      (ensure-directories-exist workspace)
      (setf config
            (make-runtime-config
             :id "host-composition-required-registry"
             :workspace-root (namestring workspace)
             :workspace-directory (namestring workspace)
             :artifact-directory nil
             :attachment-directory nil))
      (handler-case
          (progn
            (ailh-services:make-runtime
             :context (make-context)
             :config config)
            (is nil "Expected MAKE-RUNTIME without :service-registry to fail closed."))
        (ailh-services:invalid-runtime-config (caught)
          (is (search "SERVICE-REGISTRY"
                      (string-upcase
                       (ailh-services:runtime-error-reason caught)))))))))
