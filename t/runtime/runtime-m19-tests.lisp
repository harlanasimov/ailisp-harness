(in-package #:ailh-tests)

(in-suite :ailh-runtime-m19)

;;; Helpers

(defun m19-load-profile-object (directory plist)
  (let ((path (merge-pathnames "m19-profile.sexp" directory)))
    (m19-write-profile path plist)
    (load-headless-profile path)))

(defun m19-close-loaded-profile (loaded)
  (when loaded
    (ailh-kernel:with-cleanup-errors-ignored
      (runtime-close (headless-profile-runtime loaded)))
    (ailh-kernel:with-cleanup-errors-ignored
      (ailh-boot:bootstrap-shutdown
       (headless-profile-bootstrap-host loaded)))))

;;; Runtime config and profile v2 validation

(test m19-runtime-config-validation-schema-and-redaction
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (workspace-sub (merge-pathnames "sub/" workspace))
           (outside (merge-pathnames "outside/" directory))
           (artifact-dir (merge-pathnames "artifacts/" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist workspace-sub)
      (ensure-directories-exist outside)
      (ensure-directories-exist artifact-dir)
      (m19-write-text (merge-pathnames "AGENTS.md" workspace) "workspace rules")
      (let* ((config
               (runtime-config-from-profile-plist
                (list :id "m19"
                      :workspace-root (namestring workspace)
                      :workspace-directory (namestring workspace-sub)
                      :additional-roots (list (namestring outside))
                      :sandbox-mode :read-only
                      :approval-policy :never
                      :allow-network-p t
                      :instruction-files '("AGENTS.md" "AGENTS.txt")
                      :instruction-max-file-bytes 1024
                      :instruction-max-total-bytes 2048
                      :enabled-tools '("MCP__MOCK__ECHO" "plugin_echo")
                      :disabled-tools '(:MCP__MOCK__ADD)
                      :artifact-directory (namestring artifact-dir))
                :base-directory directory
                :id "m19"))
             (effective (runtime-config-effective-plist config))
             (printed (with-standard-io-syntax
                        (let ((*print-readably* t)
                              (*package* (find-package '#:keyword)))
                          (prin1-to-string effective)))))
        (is (string= "m19" (runtime-config-id config)))
        (is (string= (namestring (truename workspace))
                     (namestring (runtime-config-workspace-root config))))
        (is (string= (namestring (truename workspace-sub))
                     (namestring (runtime-config-workspace-directory config))))
        (is (equal '("AGENTS.md" "AGENTS.txt")
                   (runtime-config-instruction-filenames config)))
        (is (eq :read-only (runtime-config-sandbox-mode config)))
        (is (eq :never (runtime-config-approval-policy config)))
        (is (eq t (runtime-config-allow-network-p config)))
        (is (equal '("MCP__MOCK__ECHO" "PLUGIN_ECHO")
                   (runtime-config-enabled-tools config)))
        (is (equal '("MCP__MOCK__ADD") (runtime-config-disabled-tools config)))
        (is (string= (namestring (uiop:ensure-directory-pathname
                                  (truename artifact-dir)))
                     (namestring (runtime-config-artifact-directory config))))
        (is (search ":ARTIFACT-DIRECTORY" printed))
        (is (not (search ":MCP-SERVERS" printed)))
        (is (not (search ":LSP-SERVERS" printed)))
        (let ((schema (runtime-config-schema)))
          (is (find :workspace-root (getf schema :top-level)
                    :key (lambda (entry) (getf entry :key))))
          (is (find :enabled (getf schema :time-context)
                    :key (lambda (entry) (getf entry :key))))
          (is (null (getf schema :context)))
          (is (not (find :mcp-servers (getf schema :top-level)
                         :key (lambda (entry) (getf entry :key)))))))
      (flet ((invalid (plist)
               (signals invalid-runtime-config
                 (ailh-runtime:runtime-config-from-profile-plist
                  plist :base-directory directory))))
        (invalid (list :workspace-root (namestring workspace)
                       :sandbox-mode :bogus))
        (invalid (list :workspace-root (namestring workspace)
                       :approval-policy :sometimes))
        (invalid (list :workspace-root (namestring workspace)
                       :allow-network-p :yes))
        (invalid (list :workspace-root (namestring workspace)
                       :workspace-directory (namestring outside)))
        (invalid (list :workspace-root (namestring workspace)
                       :instruction-files '("../AGENTS.md")))
        (invalid (list :workspace-root (namestring workspace)
                       :context '(:unknown 1)))
        (invalid (list :workspace-root (namestring workspace)
                       :mcp-servers (list (list :id "bad" :transport :stdio))))
        (invalid (list :workspace-root (namestring workspace)
                       :lsp-servers (list (list :id "bad"
                                                :command "/definitely/missing/lsp"))))))))

;;; Runtime assembly: MCP tool loop, plugin contribution, context governance

(test m19-runtime-assembly-mcp-tools-context-and-agent-factory
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (workspace-sub (merge-pathnames "sub/" workspace))
           (artifact-dir (merge-pathnames "artifacts/" directory))
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list (m19-tool-call-response
                     (list (list :id "call-mcp"
                                 :name :MCP__MOCK__ECHO
                                 :arguments (list :text "AAPL"))
                           (list :id "call-plugin"
                                 :name :plugin_echo
                                 :arguments (list :text "market data"))))
                    "AAPL analysis complete")))
           (loaded nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist workspace-sub)
      (ensure-directories-exist artifact-dir)
      (m19-write-text (merge-pathnames "AGENTS.md" workspace)
                      "Always cite tool facts.")
      (m19-write-text (merge-pathnames "sub/AGENTS.md" workspace)
                      "Use concise quant language.")
      (unwind-protect
           (let* ((loaded
                    (setf loaded
                          (m19-load-profile-object
                           directory
                           (list :id "assemble"
                                 :workspace-root (namestring workspace)
                                 :workspace-directory (namestring workspace-sub)
                                 :session-directory nil
                                 :artifact-directory (namestring artifact-dir)
                                 :instruction-files '("AGENTS.md")
                                 :instruction-max-file-bytes 1024
                                 :instruction-max-total-bytes 2048
                                 :sandbox-mode :workspace-write
                                 :approval-policy :ask
                                 :disabled-tools '("MCP__MOCK__ADD"
                                                   "web_fetch" "web_search")
                                 :time-context '(:enabled nil)
                                 :plugin-bundles '(:core-base :core-orchestration)
                                 :start-plugins t
                                 :plugins
                                 (list
                                  (list :id :core/builtin-tools
                                        :plugin :core/builtin-tools
                                        :config '(:auto-register-p t
                                                  :web-config (:enabled t
                                                               :search-backend :none)))
                                  (list :id :core/context-budgets
                                        :plugin :core/context-budgets
                                        :config '(:context-window 6144
                                                  :output-reserve 128
                                                  :pressure-threshold 0.6
                                                  :critical-threshold 0.85))
                                  (list :id :core/context-compaction
                                        :plugin :core/context-compaction
                                        :config '(:keep-recent-turns 2
                                                  :keep-recent-events 3
                                                  :prune-tool-results-p nil
                                                  :keep-recent-tool-results 1
                                                  :max-summary-chars 512
                                                  :spill-max-inline-bytes 128
                                                  :spill-preview-bytes 32
                                                  :spill-enabled-p nil))
                                  (list :id :core/mcp
                                        :plugin :core/mcp
                                        :config
                                        (list :start-p t
                                              :servers
                                              (list (m19-mcp-config-plist
                                                     :id "mock"
                                                     :allow-tools '("echo" "add")
                                                     :deny-tools '("write"))))))))))
                  (runtime (headless-profile-runtime loaded))
                  (context (headless-profile-context loaded))
                  (registry (context-runtime-tool-registry context))
                  (executor (context-runtime-tool-executor context))
                  (diagnostics (runtime-diagnostics runtime)))
             (install-provider-registry
              context (make-provider-registry :providers (list provider)))
             (is (eq runtime (context-runtime context)))
             (is (eq registry (runtime-tool-registry runtime)))
             (is (eq executor (runtime-tool-executor runtime)))
             (is (member :MCP__MOCK__ECHO (tool-registry-ids registry)))
             (is (not (member :MCP__MOCK__ADD (tool-registry-ids registry))))
             (is (not (member :MCP__MOCK__WRITE (tool-registry-ids registry))))
             (is (getf diagnostics :ok))
             (let* ((mcp-entry (first (getf diagnostics :mcp)))
                    (prompt-names (getf diagnostics :prompt-sections)))
               (is (string= "mock" (getf mcp-entry :id)))
               (is (eq :ready (getf mcp-entry :status)))
               (is (getf mcp-entry :ready-p))
               (is (member :MCP-INSTRUCTIONS-MOCK prompt-names)))
             (is (search "Use mock MCP tools carefully."
                         (prompt-snapshot-text
                          (assemble-prompt (runtime-prompt-registry runtime) context))))
             ;; Simulate a plugin contribution through the runtime context keys.
             (tool-registry-register
              registry
              (make-tool-definition
               :id :plugin_echo
               :description "Plugin echo."
               :parameters (list (make-tool-parameter :name :text
                                                      :type 'string
                                                      :required-p t))))
             (tool-executor-register
              executor :plugin_echo
              (lambda (arguments execution-context)
                (declare (ignore execution-context))
                (format nil "plugin: ~A" (getf arguments :text))))
             (tool-executor-register-permission
              executor
              (make-tool-permission :tool-id :plugin_echo
                                    :risk-level :low
                                    :requires-approval-p nil))
             (let* ((log (make-session-log))
                    (agent (runtime-create-agent
                            runtime
                            :context context
                            :provider-id :fake
                            :model "test-model"
                            :event-log log
                            :system-prompt "Base system prompt."
                            :max-turns 4))
                    (result (run-agent agent :max-turns 4))
                    (messages (conversation-messages (agent-conversation agent)))
                    (system (find-if (lambda (message)
                                       (eq (message-role message) :system))
                                     messages))
                    (tool-messages
                      (remove-if-not (lambda (message)
                                       (eq (message-role message) :tool))
                                     messages))
                    (instruction-events
                      (remove-if-not (lambda (event)
                                       (typep event 'instruction-event))
                                     (session-log-events log)))
                    (controller (agent-context-controller agent))
                    (meter (context-governor-token-meter controller))
                    (budget (token-meter-budget meter)))
               (is (eq :completed (agent-run-result-stop-reason result)))
               (is (string= "AAPL analysis complete"
                            (message-content
                             (agent-run-result-final-message result))))
               (is (search "Base system prompt." (message-content system)))
               (is (search "Use mock MCP tools carefully."
                           (message-content system)))
               (is (some (lambda (message)
                           (search "echo: AAPL" (message-content message)))
                         tool-messages))
               (is (some (lambda (message)
                           (search "plugin: market data"
                                   (message-content message)))
                         tool-messages))
               (is (some (lambda (event)
                           (search "Always cite tool facts."
                                   (message-content
                                    (instruction-event-message event))))
                         instruction-events))
               (is (some (lambda (event)
                           (search "Use concise quant language."
                                   (message-content
                                    (instruction-event-message event))))
                         instruction-events))
               (is (typep controller 'context-governor))
               (is (= 6144 (context-budget-context-window budget)))
               (is (= 128 (context-budget-output-reserve budget)))
               (is (null (compaction-policy-prune-tool-results-p
                          (context-governor-compaction-policy controller))))
               (is (not (spill-policy-enabled-p
                         (context-governor-spill-policy controller))))
               (is (string= (namestring
                             (uiop:ensure-directory-pathname
                              (truename artifact-dir)))
                            (namestring
                             (file-content-store-directory
                              (runtime-content-store runtime))))))
             (is (runtime-closed-p (runtime-close runtime))))
        (m19-close-loaded-profile loaded)))))

;;; Startup isolation, LSP tools, disabled tools, and profile file CLI path

(test m19-runtime-startup-isolation-lsp-and-tool-filters
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (loaded nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((loaded
                    (setf loaded
                          (m19-load-profile-object
                           directory
                           (list :id "isolation"
                                 :workspace-root (namestring workspace)
                                 :workspace-directory (namestring workspace)
                                 :session-directory nil
                                 :disabled-tools '("MCP__GOOD__ADD")
                                 :plugin-bundles '(:core-base :core-orchestration)
                                 :start-plugins t
                                 :plugins
                                 (list
                                  (list :id :core/mcp
                                        :plugin :core/mcp
                                        :config
                                        (list :start-p t
                                              :servers
                                              (list
                                               (m19-mcp-config-plist :id "good")
                                               (m19-mcp-config-plist
                                                :id "bad"
                                                :behavior "malformed_init"))))
                                  (list :id :core/lsp
                                        :plugin :core/lsp
                                        :config
                                        (list :start-p t
                                              :servers
                                              (list (m19-lsp-config-plist
                                                     :id "mocklsp"
                                                     :workspace workspace))))
                                  (list :id :core/context-budgets
                                        :plugin :core/context-budgets
                                        :config '(:context-window 2048)))))))
                  (runtime (headless-profile-runtime loaded))
                  (diagnostics (runtime-diagnostics runtime))
                  (tools (tool-registry-ids (runtime-tool-registry runtime)))
                  (mcp-entries (getf diagnostics :mcp))
                  (lsp-entries (getf diagnostics :lsp))
                  (good (find "good" mcp-entries :key (lambda (entry)
                                                        (getf entry :id))
                              :test #'string=))
                  (bad (find "bad" mcp-entries :key (lambda (entry)
                                                      (getf entry :id))
                             :test #'string=))
                  (lsp (first lsp-entries)))
             (is (not (getf diagnostics :ok)))
             (is (eq :ready (getf good :status)))
             (is (getf good :ready-p))
             (is (eq :error (getf bad :status)))
             (is (search "mcp server bad"
                         (string-downcase (or (getf bad :last-error) ""))))
             (is (find "bad" (getf diagnostics :issues)
                       :key (lambda (issue) (getf issue :id))
                       :test #'string=))
             (let* ((readiness (getf diagnostics :readiness))
                    (mcp-readiness (getf readiness :mcp))
                    (good-ready (find "good" mcp-readiness
                                      :key (lambda (entry) (getf entry :id))
                                      :test #'string=))
                    (bad-ready (find "bad" mcp-readiness
                                     :key (lambda (entry) (getf entry :id))
                                     :test #'string=)))
               (is (not (getf readiness :ok)))
               (is (eq :ready (getf good-ready :status)))
               (is (getf good-ready :usable-p))
               (is (eq :error (getf bad-ready :status)))
               (is (eq :startup-error (getf bad-ready :reason)))
               (is (search "mcp server bad"
                           (string-downcase (or (getf bad-ready :message) "")))))
             (is (member :MCP__GOOD__ECHO tools))
             (is (not (member :MCP__GOOD__ADD tools)))
             (is (eq :ready (getf lsp :status)))
             (is (getf lsp :ready-p))
             (dolist (tool-id '(:lsp_definition :lsp_references
                                :lsp_document_symbols :lsp_workspace_symbols
                                :lsp_diagnostics))
               (is (member tool-id tools))))
        (m19-close-loaded-profile loaded)))))

(test m19-profile-file-cli-run-mcp-context-and-diagnostics
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (session-dir (merge-pathnames "sessions/" directory))
           (artifact-dir (merge-pathnames "artifacts/" directory))
           (profile-file (merge-pathnames "profile.sexp" directory))
           (loaded nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (m19-write-text (merge-pathnames "AGENTS.md" workspace)
                      "Profile workspace rule.")
      (m19-write-profile
       profile-file
       (list :id "m19-profile"
             :session-directory (namestring session-dir)
             :workspace-root (namestring workspace)
             :workspace-directory (namestring workspace)
             :instruction-files '("AGENTS.md")
             :sandbox-mode :workspace-write
             :approval-policy :ask
             :disabled-tools '("MCP__MOCK__ADD")
             :artifact-directory (namestring artifact-dir)
             :plugin-bundles '(:core-base)
             :start-plugins t
             :plugins
             (list
              (list :id :core/mcp
                    :plugin :core/mcp
                    :config
                    (list :start-p t
                          :servers
                          (list (m19-mcp-config-plist :id "mock"
                                                      :allow-tools '("echo")
                                                      :deny-tools '("write")))))
              (list :id :core/context-budgets
                    :plugin :core/context-budgets
                    :config
                    (list :context-window 4096
                          :output-reserve 128
                          :pressure-threshold 0.6
                          :critical-threshold 0.85))
              (list :id :core/context-compaction
                    :plugin :core/context-compaction
                    :config
                    (list :keep-recent-turns 2
                          :keep-recent-events 3
                          :prune-tool-results-p nil
                          :keep-recent-tool-results 1
                          :max-summary-chars 512
                          :spill-max-inline-bytes 128
                          :spill-preview-bytes 32
                          :spill-enabled-p nil)))))
      (unwind-protect
           (progn
             (setf loaded (load-headless-profile profile-file))
             (setf runtime (headless-profile-runtime loaded))
             (is (typep runtime 'ailh-runtime:runtime))
             (is (string= "m19-profile" (runtime-config-id (runtime-config runtime))))
             (is (eq (runtime-tool-registry runtime)
                     (context-runtime-tool-registry
                      (headless-profile-context loaded))))
             ;; Invalid runtime config in a profile file is a config (exit 4) error.
             (let ((invalid-file (merge-pathnames "invalid.sexp" directory)))
               (m19-write-profile
                invalid-file
                (list :id "bad" :workspace-root (namestring workspace)
                      :context '(:unknown 1)))
               (multiple-value-bind (code output error)
                   (m19-cli-run (list "--profile" (namestring invalid-file)
                                      "snapshot"))
                 (declare (ignore output))
                 (is (= ailh-cli:+exit-config+ code))
                 (is (search "Unknown profile key :CONTEXT" error))))
             ;; config/schema/diagnostics expose the effective runtime assembly.
             (multiple-value-bind (code output error)
                 (m19-cli-run (list "--profile" (namestring profile-file)
                                    "config" "dump"))
               (is (zerop code) "config dump failed: ~A" error)
               (is (search ":KERNEL-ID" output))
               (is (search ":RUNTIME" output))
               (is (search ":MCP" output)))
             (multiple-value-bind (code output error)
                 (m19-cli-run (list "--profile" (namestring profile-file)
                                    "schema" "dump"))
               (is (zerop code) "schema dump failed: ~A" error)
               (is (search ":RUNTIME-SCHEMA" output)))
             (multiple-value-bind (code output error)
                 (m19-cli-run (list "--profile" (namestring profile-file)
                                    "diagnostics"))
               (is (zerop code) "diagnostics failed: ~A" error)
               (is (search ":RUNTIME" output))
               (is (search ":MCP" output)))
             ;; End-to-end CLI run through the assembled agent factory.
             (let* ((context (headless-profile-context loaded))
                    (provider
                      (make-fake-provider
                       :id :fake
                       :responses
                       (list (m19-tool-call-response
                              (list (list :id "call-1"
                                          :name :MCP__MOCK__ECHO
                                          :arguments (list :text "hi"))))
                             "profile analysis done")))
                    (profile
                      (progn
                        (install-provider-registry
                         context
                         (make-provider-registry :providers (list provider)))
                        (make-headless-profile
                         :id "m19-profile"
                         :context context
                         :kernel (headless-profile-kernel loaded)
                         :plane (headless-profile-plane loaded)
                         :session-backend (headless-profile-session-backend loaded)
                         :runtime runtime
                         :provider-id :fake
                         :model "test-model"
                         :max-turns 4))))
               (multiple-value-bind (code output error)
                   (m19-cli-run '("run" "analyze") :profile profile)
                 (is (zerop code) "run failed: ~A" error)
                 (is (string= "profile analysis done"
                              (string-trim '(#\Newline) output))))
               (let* ((backend (headless-profile-session-backend loaded))
                      (ids (session-backend-ids backend))
                      (id (first ids))
                      (handle (open-session-handle backend id :mode :read)))
                 (is (= 1 (length ids)))
                 (unwind-protect
                      (let* ((events (session-log-events (session-handle-log handle)))
                             (tool-result
                               (find-if (lambda (event)
                                          (typep event 'tool-result-event))
                                        events))
                             (instruction
                               (find-if (lambda (event)
                                          (typep event 'instruction-event))
                                        events)))
                        (is (typep tool-result 'tool-result-event))
                        (is (search "echo: hi"
                                    (tool-result-event-observation tool-result)))
                        (is (typep instruction 'instruction-event))
                        (is (search "Profile workspace rule."
                                    (message-content
                                     (instruction-event-message instruction)))))
                   (session-handle-close handle)))))
        (when runtime (ignore-errors (runtime-close runtime)))))))

(test m19-default-user-skills-and-workflows-use-xdg-config-home
  (session-with-temp-dir (directory)
    (let* ((home (merge-pathnames "home/" directory))
           (xdg-config (merge-pathnames "xdg-config/" directory))
           (workspace (merge-pathnames "workspace/" directory))
           (skill-dir (merge-pathnames "ailisp-harness/skills/xdg-default/"
                                       xdg-config))
           (workflow-dir (merge-pathnames "ailisp-harness/workflows/xdg-default/"
                                          xdg-config))
           (adapter (ailh-platform:make-fake-runtime-adapter
                     :environment
                     (list (cons "HOME" (namestring home))
                           (cons "XDG_CONFIG_HOME" (namestring xdg-config)))))
           (runtime nil))
      (ensure-directories-exist workspace)
      (m19-write-text
       (merge-pathnames "skill.sexp" skill-dir)
       (format nil "(:id :xdg-default :name \"XDG Default\" :description \"XDG skill\" :instructions \"FROM_XDG\")~%"))
      (m19-write-text
       (merge-pathnames "workflow.sexp" workflow-dir)
       (format nil "(:id :xdg-default :description \"XDG workflow\" :steps ((:id :first :description \"First\" :prompt \"XDG {{input}}\")))~%"))
      (ailh-platform:with-runtime-adapter (adapter)
        (unwind-protect
             (let* ((config
                      (make-runtime-config
                       :id "m19-xdg"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)))
                    (context (make-context))
                    (runtime (setf runtime
                                   (make-runtime
                                    :context context
                                    :config config
                                    :service-registry
                                    (make-test-runtime-services
                                     context config
                                     :services '(:orchestration)
                                     :start-managers nil))))
                    (catalog (runtime-skill-catalog runtime))
                    (registry (ailh-runtime:runtime-workflow-registry runtime)))
               (is (not (null catalog)))
               (is (eq :user (ailh-skills::skill-catalog-layer-of catalog :xdg-default)))
               (is (string= "FROM_XDG"
                            (skill-instructions
                             (skill-catalog-find catalog :xdg-default))))
               (is (member :xdg-default
                           (workflow-registry-ids registry) :test #'eq)))
          (when runtime
            (ailh-kernel:with-cleanup-errors-ignored
              (runtime-close runtime))))))))

(test m19-default-user-skills-and-workflows-support-legacy-home-directory
  (session-with-temp-dir (directory)
    (let* ((home (merge-pathnames "home/" directory))
           (legacy (merge-pathnames ".ailisp-harness/" home))
           (workspace (merge-pathnames "workspace/" directory))
           (skill-dir (merge-pathnames "skills/legacy-default/" legacy))
           (workflow-dir (merge-pathnames "workflows/legacy-default/" legacy))
           (adapter (ailh-platform:make-fake-runtime-adapter
                     :environment
                     (list (cons "HOME" (namestring home)))))
           (runtime nil))
      (ensure-directories-exist workspace)
      (m19-write-text
       (merge-pathnames "skill.sexp" skill-dir)
       (format nil "(:id :legacy-default :name \"Legacy Default\" :description \"Legacy skill\" :instructions \"FROM_LEGACY\")~%"))
      (m19-write-text
       (merge-pathnames "workflow.sexp" workflow-dir)
       (format nil "(:id :legacy-default :description \"Legacy workflow\" :steps ((:id :first :description \"First\" :prompt \"Legacy {{input}}\")))~%"))
      (ailh-platform:with-runtime-adapter (adapter)
        (unwind-protect
             (let* ((config
                      (make-runtime-config
                       :id "m19-legacy"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)))
                    (context (make-context))
                    (runtime (setf runtime
                                   (make-runtime
                                    :context context
                                    :config config
                                    :service-registry
                                    (make-test-runtime-services
                                     context config
                                     :services '(:orchestration)
                                     :start-managers nil))))
                    (catalog (runtime-skill-catalog runtime))
                    (registry (ailh-runtime:runtime-workflow-registry runtime)))
               (is (not (null catalog)))
               (is (eq :user
                       (ailh-skills::skill-catalog-layer-of
                        catalog :legacy-default)))
               (is (string= "FROM_LEGACY"
                            (skill-instructions
                             (skill-catalog-find catalog :legacy-default))))
               (is (member :legacy-default
                           (workflow-registry-ids registry) :test #'eq)))
          (when runtime
            (ailh-kernel:with-cleanup-errors-ignored
              (runtime-close runtime))))))))

(test m19-user-skills-scan-existing-xdg-and-legacy-locations
  (session-with-temp-dir (directory)
    (let* ((home (merge-pathnames "home/" directory))
           (legacy (merge-pathnames ".ailisp-harness/" home))
           (xdg-fallback (merge-pathnames ".config/ailisp-harness/" home))
           (workspace (merge-pathnames "workspace/" directory))
           (adapter (ailh-platform:make-fake-runtime-adapter
                     :environment
                     (list (cons "HOME" (namestring home)))))
           (runtime nil))
      (ensure-directories-exist workspace)
      (flet ((write-skill (root id instructions)
               (m19-write-text
                (merge-pathnames (format nil "skills/~A/skill.sexp" id) root)
                (format nil "(:id :~A :name \"~A\" :description \"Skill\" :instructions \"~A\")~%"
                        id id instructions))))
        (write-skill legacy "shared" "FROM_LEGACY")
        (write-skill legacy "legacy-only" "LEGACY_ONLY")
        (write-skill xdg-fallback "shared" "FROM_XDG")
        (write-skill xdg-fallback "xdg-only" "XDG_ONLY"))
      (ailh-platform:with-runtime-adapter (adapter)
        (unwind-protect
             (let* ((config
                      (make-runtime-config
                       :id "m19-user-locations"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)))
                    (context (make-context))
                    (runtime (setf runtime
                                   (make-runtime
                                    :context context
                                    :config config
                                    :service-registry
                                    (make-test-runtime-services
                                     context config
                                     :services '(:orchestration)
                                     :start-managers nil))))
                    (catalog (runtime-skill-catalog runtime)))
               (is (string= "FROM_LEGACY"
                            (skill-instructions
                             (skill-catalog-find catalog :shared))))
               (is (eq :user
                       (ailh-skills::skill-catalog-layer-of catalog :shared)))
               (is (eq :user
                       (ailh-skills::skill-catalog-layer-of catalog :legacy-only)))
               (is (eq :user-2
                       (ailh-skills::skill-catalog-layer-of catalog :xdg-only))))
          (when runtime
            (ailh-kernel:with-cleanup-errors-ignored
              (runtime-close runtime))))))))
