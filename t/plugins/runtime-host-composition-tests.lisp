(in-package #:ailh-tests)

(in-suite :ailh-runtime-host-composition)

(defun ap501-shutdown-profile (loaded)
  (when loaded
    (ailh-kernel:with-cleanup-errors-ignored
      (runtime-close (headless-profile-runtime loaded)))
    (ailh-kernel:with-cleanup-errors-ignored
      (ailh-boot:bootstrap-shutdown
       (headless-profile-bootstrap-host loaded)))))

(defun ap501-service (services id)
  (ailh-kernel:service-registry-resolve services id))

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
       (format nil "(:id \"ap501-prod\" :workspace-root ~S :workspace-directory ~S :session-directory nil :allow-network-p t :approval-policy :never :sandbox-mode :workspace-write :web (:enabled t :search-backend :none) :context (:context-window 4096 :output-reserve 128 :pressure-threshold 0.6 :critical-threshold 0.85 :keep-recent-turns 2 :keep-recent-events 3 :prune-tool-results nil :keep-recent-tool-results 1 :max-summary-chars 512 :spill-max-inline-bytes 128 :spill-preview-bytes 32 :spill-enabled nil :artifact-directory ~S) :attachment-directory ~S)~%"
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
                                    :core/builtin-tools
                                    :core/skills
                                    :core/workflow
                                    :core/orchestration-scheduler
                                    :core/subagent-manager
                                    :core/orchestration))
                 (let ((plugin (ailh-kernel:kernel-find-plugin kernel plugin-id)))
                   (is (not (null plugin)) "Missing started plugin ~S." plugin-id)
                   (when plugin
                     (is (eq :started (ailh-kernel:plugin-status plugin))))))
               (is (eq (runtime-prompt-registry runtime)
                       (ap501-service services :prompt-registry)))
               (is (eq (runtime-workspace-instruction-loader runtime)
                       (ap501-service services :workspace-instructions)))
               (is (eq (runtime-budget-registry runtime)
                       (ap501-service services :context-budgets)))
               (is (eq (runtime-compaction-policy runtime)
                       (ap501-service services :context-compaction)))
               (is (eq (runtime-spill-policy runtime)
                       (ap501-service services :context-spill)))
               (is (eq (runtime-content-store runtime)
                       (ap501-service services :content-store)))
               (is (eq (runtime-attachment-store runtime)
                       (ap501-service services :attachment-store)))
               (is (eq (runtime-security-manager runtime)
                       (ap501-service services :security-manager)))
               (is (eq (runtime-execution-service runtime)
                       (ap501-service services :execution-service)))
               (is (eq (runtime-execution runtime)
                       (ap501-service services :execution)))
               (is (eq (runtime-tool-registry runtime)
                       (ap501-service services :tool-registry)))
               (is (eq (runtime-tool-executor runtime)
                       (ap501-service services :tool-executor)))
               (is (eq (runtime-model-gateway runtime)
                       (ap501-service services :model-gateway)))
               (is (eq (runtime-agent-manager runtime)
                       (ap501-service services :agent-manager)))
               (is (eq (ailh-runtime:runtime-skill-registry runtime)
                       (ap501-service services :skill-registry)))
               (is (eq (ailh-runtime:runtime-workflow-registry runtime)
                       (ap501-service services :workflow-registry)))
               (is (eq (runtime-subagent-manager runtime)
                       (ap501-service services :subagent-manager)))
               (is (eq (runtime-orchestration runtime)
                       (ap501-service services :orchestration-runtime)))
               (is (eq (ailh-product-adapter:context-orchestration-runtime context)
                       (ap501-service services :orchestration-runtime)))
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
                             (runtime-tool-registry runtime)))
                     (cap-registry (runtime-capability-registry-of runtime)))
                 (dolist (tool-id (ailh-builtins:builtin-tool-ids))
                   (is (member tool-id tools :test #'eq)))
                 (is (member :demo
                             (ailh-skills:skill-registry-ids
                              (ailh-runtime:runtime-skill-registry runtime))
                             :test #'eq))
                 (is (member :demo-workflow
                             (ailh-workflow:workflow-registry-ids
                              (ailh-runtime:runtime-workflow-registry runtime))
                             :test #'eq))
                 (dolist (id '(:prompt-registry :content-store
                               :attachment-store :security-manager
                               :execution-service :execution
                               :tool-registry :tool-executor
                               :model-gateway :agent-manager))
                   (is (eq (ailh-runtime:runtime-capability-resolve
                            cap-registry id)
                           (ap501-service services id)))))
               (let* ((host-tree (ailh-boot:bootstrap-host-profile-plugin-tree host))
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
        (ap501-shutdown-profile loaded)))))

(test explicit-plugin-row-config-overrides-runtime-translation
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "explicit.sexp" directory))
           (loaded nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"ap501-explicit\" :workspace-root ~S :workspace-directory ~S :session-directory nil :plugin-bundles (:core-base) :plugins ((:id :core/context-budgets :plugin :core/context-budgets :config (:context-window 2048 :output-reserve 64 :pressure-threshold 0.5 :critical-threshold 0.8))) :start-plugins t :context (:context-window 4096))~%"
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
                       (ap501-service services :context-budgets)))
               (is (= 2048
                      (ailh-context:context-budget-context-window budget)))
               ;; Explicit trees are authoritative, so optional bundle rows are
               ;; not injected; runtime compatibility fallback still supplies
               ;; built-in tools when the runtime bundle is enabled.
               (is (null (ailh-kernel:kernel-find-plugin
                          kernel :core/builtin-tools)))
               (is (every (lambda (tool-id)
                            (member tool-id
                                    (ailh-tools:tool-registry-ids
                                     (runtime-tool-registry runtime))
                                    :test #'eq))
                          (ailh-builtins:builtin-tool-ids)))))
        (ap501-shutdown-profile loaded)))))

(test explicit-empty-plugin-tree-keeps-runtime-fallback-compatible
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "empty-tree.sexp" directory))
           (loaded nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"ap501-empty-tree\" :workspace-root ~S :workspace-directory ~S :session-directory nil :plugin-bundles nil :plugins nil)~%"
               (namestring workspace) (namestring workspace)))
      (unwind-protect
           (progn
             (setf loaded (load-headless-profile profile))
             (let* ((runtime (headless-profile-runtime loaded))
                    (kernel (headless-profile-kernel loaded))
                    (cap-registry (runtime-capability-registry-of runtime)))
               (is (not (ailh-kernel:kernel-running-p kernel)))
               (is (null (ailh-kernel:kernel-find-plugin
                          kernel :core/prompt-registry)))
               (is (typep runtime 'ailh-runtime:runtime))
               (is (not (null (runtime-prompt-registry runtime))))
               (is (not (null (runtime-tool-registry runtime))))
               (is (not (null (runtime-model-gateway runtime))))
               (is (= 10 (length (ailh-runtime:runtime-capability-ids
                                  cap-registry))))
               (is (every (lambda (id)
                            (not (null (ailh-runtime:runtime-capability-find
                                        cap-registry id))))
                          '(:prompt-registry :content-store
                            :attachment-store :security-manager
                            :execution-service :execution
                            :tool-registry :tool-executor
                            :model-gateway :agent-manager)))))
        (ap501-shutdown-profile loaded)))))

(test runtime-service-registry-validates-types-and-falls-back-when-empty
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (wrong-registry (ailh-kernel:make-service-registry))
           (empty-registry (ailh-kernel:make-service-registry))
           (config nil)
           (condition nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (setf config
            (make-runtime-config
             :id "ap501-service-contract"
             :workspace-root (namestring workspace)
             :workspace-directory (namestring workspace)
             :artifact-directory nil
             :attachment-directory nil
             :bundles '(:workspace-instructions)
             :disabled-bundles '(:builtin-tools :orchestration :mcp :lsp)))
      (ailh-kernel:service-registry-register
       wrong-registry :prompt-registry
       :value :not-a-prompt-registry
       :contract-version "1.0")
      (handler-case
          (ailh-runtime:make-runtime
           :context (make-context)
           :config config
           :service-registry wrong-registry
           :start-managers nil)
        (ailh-runtime:invalid-runtime-config (caught)
          (setf condition caught)))
      (is (not (null condition)))
      (is (search ":PROMPT-REGISTRY"
                  (string-upcase
                   (ailh-runtime:runtime-error-reason condition))))
      (unwind-protect
           (progn
             (setf runtime
                   (ailh-runtime:make-runtime
                    :context (make-context)
                    :config config
                    :service-registry empty-registry
                    :start-managers nil))
             (is (typep runtime 'ailh-runtime:runtime))
             (is (not (null (runtime-prompt-registry runtime))))
             (is (not (null (runtime-content-store runtime))))
             (is (not (null (runtime-tool-registry runtime))))
             (is (= 10 (length (ailh-runtime:runtime-capability-ids
                                (runtime-capability-registry-of runtime))))))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

;;; AP5-04 runtime-capability-plugin deprecation diagnostics

(test ap5-runtime-capability-plugin-warning-and-host-diagnostics
  (let ((condition nil)
        (plugin nil))
    (handler-bind
        ((ailh-runtime:runtime-capability-plugin-deprecated
           (lambda (warning)
             (setf condition warning)
             (muffle-warning warning))))
      (setf plugin
            (ailh-runtime:make-runtime-capability-plugin
             :id :ap504/legacy-capability
             :capability-id :ap504/legacy
             :factory (lambda (context)
                        (declare (ignore context))
                        :ready))))
    (is (typep condition
               'ailh-runtime:runtime-capability-plugin-deprecated))
    (is (eq :ap504/legacy-capability
            (ailh-runtime:runtime-capability-plugin-deprecated-plugin-id
             condition)))
    (is (eq :ap504/legacy
            (ailh-runtime:runtime-capability-plugin-deprecated-capability-id
             condition)))
    (let* ((warnings (ailh-kernel:plugin-deprecation-diagnostics plugin))
           (warning (first warnings)))
      (is (= 1 (length warnings)))
      (is (eq :deprecation/runtime-capability-plugin (getf warning :code)))
      (is (eq :deprecated-runtime-capability-plugin (getf warning :issue)))
      (is (eq :warning (getf warning :severity)))
      (is (eq :ap6-06 (getf warning :removal-task)))
      (is (eq :ap504/legacy-capability (getf warning :plugin-id)))
      (is (eq :ap504/legacy (getf warning :capability-id)))
      (is (search "kernel service contract" (getf warning :replacement)))
      (is (search "AP5-04 through AP6-06"
                  (getf warning :migration-window))))
    (let* ((descriptor
             (ailh-kernel:make-plugin-descriptor
              :id :ap504/legacy-capability
              :system "ailh-runtime"
              :factory
              (lambda (&rest initargs)
                (declare (ignore initargs))
                (handler-bind
                    ((ailh-runtime:runtime-capability-plugin-deprecated
                       #'muffle-warning))
                  (ailh-runtime:make-runtime-capability-plugin
                   :id :ap504/legacy-capability
                   :capability-id :ap504/legacy
                   :factory (lambda (context)
                              (declare (ignore context))
                              :ready))))))
           (tree
             (list :schema-version 1
                   :plugin-bundles '()
                   :disabled-plugin-bundles '()
                   :trusted-plugins '()
                   :rows
                   (list (list :id :ap504/legacy-row
                               :plugin :ap504/legacy-capability
                               :config nil
                               :disabled nil
                               :replace nil
                               :active-p t
                               :bundles '()
                               :sources '()))
                   :issues nil))
           (host
             (ailh-boot:make-bootstrap-host
              :catalog (ailh-kernel:make-plugin-catalog
                        :descriptors (list descriptor))
              :profile-plugin-tree tree)))
      (unwind-protect
           (progn
             (ailh-boot:bootstrap-activate-plugin-tree host :start nil)
             (let* ((report
                      (ailh-boot:bootstrap-host-diagnostics
                       host :stage :inspect))
                    (warnings (getf report :warnings))
                    (warning
                      (find :deprecation/runtime-capability-plugin warnings
                            :key (lambda (entry) (getf entry :code))
                            :test #'eq)))
               (is (getf report :ok))
               (is (null (getf report :issues)))
               (is (not (null warning)))
               (is (eq :ap504/legacy-capability (getf warning :plugin-id)))
               (is (member :deprecation/runtime-capability-plugin
                           (getf report :warning-summary)))
               (is (equal warnings (getf report :deprecations)))))
        (ailh-boot:bootstrap-shutdown host)))))
