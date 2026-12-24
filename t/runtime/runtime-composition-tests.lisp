(in-package #:ailh-tests)

(in-suite :ailh-runtime)

;;; R5-02 runtime composition root extraction

(defun r502-runtime-config (workspace directory &key (id "r502-runtime"))
  (runtime-config-from-profile-plist
   (list :id id
         :workspace-root (namestring workspace)
         :workspace-directory (namestring directory)
         :bundles '(:builtin-tools :workspace-instructions :orchestration)
         :disabled-bundles '(:mcp :lsp))
   :base-directory directory
   :id id))

(test r502-runtime-composition-capabilities-and-reports
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((config (r502-runtime-config workspace workspace))
                  (registry (make-runtime-capability-registry))
                  (context (make-context)))
             (runtime-capability-register registry :r502-provider
                                          :value :ready
                                          :owner :r502)
             (setf runtime (make-runtime :context context
                                         :config config
                                         :start-managers nil
                                         :capability-registry registry))
             (let ((effective (runtime-effective-config runtime))
                   (diagnostics (runtime-diagnostics runtime))
                   (bundle-report (runtime-bundle-report runtime))
                   (capability-ids (runtime-capability-ids registry)))
               (is (eq runtime (context-runtime context)))
               (is (eq registry (runtime-capability-registry-of runtime)))
               (is (eq (runtime-tool-registry runtime)
                       (context-runtime-tool-registry context)))
               (is (eq (runtime-tool-executor runtime)
                       (context-runtime-tool-executor context)))
               (is (member :prompt-registry capability-ids))
               (is (member :content-store capability-ids))
               (is (member :tool-registry capability-ids))
               (is (member :r502-provider capability-ids))
               (is (eq :ready
                       (runtime-capability-resolve registry :r502-provider)))
               (is (string= "r502-runtime" (getf effective :id)))
               (is (not (getf effective :closed-p)))
               (is (member :r502-provider (getf effective :capabilities)))
               (is (getf effective :registered-tools))
               (is (getf diagnostics :ok))
               (is (not (getf diagnostics :closed-p)))
               (is (null (getf diagnostics :issues)))
               (is (string= (namestring (truename workspace))
                            (getf diagnostics :workspace-root)))
               (is (member :builtin-tools (getf bundle-report :enabled)))
               (is (member :orchestration (getf bundle-report :enabled)))
               (is (runtime-closed-p (runtime-close runtime)))
               (is (runtime-closed-p (runtime-close runtime)))
               (is (getf (runtime-diagnostics runtime) :closed-p))
               (is (getf (runtime-effective-config runtime) :closed-p))))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test r502-runtime-capability-plugin-registration
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((config (r502-runtime-config workspace workspace
                                               :id "r502-plugin"))
                  (context (make-context))
                  (plugin (handler-bind
                              ((ailh-runtime:runtime-capability-plugin-deprecated
                                 #'muffle-warning))
                            (make-runtime-capability-plugin
                             :id :r502-capability-plugin
                             :name "R5-02 capability plugin"
                             :capability-id :r502-plugin-capability
                             :factory (lambda (plugin-context)
                                        (declare (ignore plugin-context))
                                        :plugin-ready)))))
             (setf runtime (make-runtime :context context
                                         :config config
                                         :start-managers nil))
             (let ((registry (context-runtime-capability-registry context)))
               (is (not (null registry)))
               (is (eq plugin (plugin-start plugin context)))
               (is (not (null (runtime-capability-find
                               registry :r502-plugin-capability))))
               (is (eq :plugin-ready
                       (runtime-capability-resolve
                        registry :r502-plugin-capability)))
               (is (eq :healthy (plugin-health plugin context)))
               (is (eq plugin (plugin-stop plugin context)))
               (is (null (runtime-capability-find
                          registry :r502-plugin-capability)))
               (signals invalid-runtime-config
                 (runtime-capability-resolve registry :r502-plugin-capability)))
             (is (runtime-closed-p (runtime-close runtime))))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test r502-runtime-config-normalization-and-schema
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (artifact-dir (merge-pathnames "artifacts/" directory)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist artifact-dir)
      (let* ((config (runtime-config-from-profile-plist
                      (list :id "r502-config"
                            :workspace-root (namestring workspace)
                            :workspace-directory (namestring workspace)
                            :sandbox-mode :read-only
                            :approval-policy :never
                            :context (list :context-window 4096
                                           :artifact-directory
                                           (namestring artifact-dir)))
                      :base-directory directory
                      :id "r502-config"))
             (effective (runtime-config-effective-plist config))
             (schema (runtime-config-schema)))
        (is (string= "r502-config" (runtime-config-id config)))
        (is (eq :read-only (runtime-config-sandbox-mode config)))
        (is (eq :never (runtime-config-approval-policy config)))
        (is (= 4096 (getf (getf effective :context) :context-window)))
        (is (string= (namestring
                      (uiop:ensure-directory-pathname
                       (truename artifact-dir)))
                     (getf (getf effective :context) :artifact-directory)))
        (is (getf schema :top-level))
        (is (getf schema :context)))
      (signals invalid-runtime-config
        (runtime-config-from-profile-plist
         (list :workspace-root (namestring workspace)
               :context (list :context-window 0))
         :base-directory directory)))))

(test r505-runtime-schema-defaults-and-profile-error-attribution
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (registry (default-config-schema-registry)))
      (ensure-directories-exist workspace)
      (let ((config (make-runtime-config
                     :id "r505"
                     :workspace-root (namestring workspace)
                     :workspace-directory (namestring workspace))))
        (is (= (config-default-value registry :runtime-context :context-window)
               (runtime-config-context-window config)))
        (is (eq (config-default-value registry :runtime :sandbox-mode)
                (runtime-config-sandbox-mode config)))
        (is (equal (config-default-value registry :runtime :bundles)
                   (runtime-config-bundles config)))
        (is (= (config-default-value registry :attachment :attachment-max-files)
               (ailh-runtime:runtime-config-attachment-max-files config))))
      (handler-case
          (progn
            (runtime-config-from-profile-plist
             (list :workspace-root (namestring workspace)
                   :context '(:context-window 0))
             :base-directory directory
             :source "profile.sexp")
            (is nil "Expected invalid context value to fail."))
        (invalid-runtime-config (condition)
          (is (eq :runtime-context
                  (ailh-runtime:invalid-runtime-config-layer condition)))
          (is (eq :context-window
                  (ailh-runtime:invalid-runtime-config-key condition)))
          (is (search ":CONTEXT-WINDOW" (ailh-runtime:runtime-error-reason condition)))
          (is (search "layer :RUNTIME-CONTEXT" (ailh-runtime:runtime-error-reason condition)))
          (is (search "source profile.sexp" (ailh-runtime:runtime-error-reason condition)))
          (is (string= "profile.sexp"
                       (ailh-runtime:invalid-runtime-config-source condition)))))
      (handler-case
          (progn
            (runtime-config-from-profile-plist
             (list :workspace-root (namestring workspace) :unknown 1)
             :base-directory directory
             :source "profile.sexp")
            (is nil "Expected unknown profile key to fail."))
        (invalid-runtime-config (condition)
          (is (eq :profile (ailh-runtime:invalid-runtime-config-layer condition)))
          (is (eq :unknown (ailh-runtime:invalid-runtime-config-key condition)))
          (is (string= "profile.sexp"
                       (ailh-runtime:invalid-runtime-config-source condition)))
          (is (search "layer :PROFILE" (ailh-runtime:runtime-error-reason condition)))
          (is (search "source profile.sexp" (ailh-runtime:runtime-error-reason condition))))))))

(test r502-user-state-and-cache-directory-defaults
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (home (merge-pathnames "home/" directory))
           (legacy (merge-pathnames ".ailisp-harness/" home))
           (xdg-state (merge-pathnames "xdg-state/" directory))
           (xdg-cache (merge-pathnames "xdg-cache/" directory)))
      (flet ((trim (pathname)
               (string-right-trim "/" (namestring pathname)))
             (make-config (&rest arguments)
               (apply #'make-runtime-config
                      :workspace-root (namestring workspace)
                      :workspace-directory (namestring workspace)
                      arguments)))
        (ensure-directories-exist workspace)
        (let ((adapter (ailh-platform:make-fake-runtime-adapter
                        :environment
                        (list (cons "HOME" (namestring home))))))
          (ailh-platform:with-runtime-adapter (adapter)
            (let ((config (make-config)))
              (is (string= (trim (merge-pathnames
                                  ".local/state/ailisp-harness/attachments/" home))
                           (trim (ailh-runtime:runtime-config-attachment-directory config))))
              (is (string= (trim (merge-pathnames
                                  ".local/state/ailisp-harness/subagent-sessions/" home))
                           (trim (ailh-runtime:runtime-config-subagent-session-directory config))))
              (is (string= (trim (merge-pathnames
                                  ".cache/ailisp-harness/artifacts/" home))
                           (trim (runtime-config-artifact-directory config)))))
            (let ((config (make-config :attachment-directory nil
                                       :subagent-session-directory nil
                                       :artifact-directory nil)))
              (is (null (ailh-runtime:runtime-config-attachment-directory config)))
              (is (null (ailh-runtime:runtime-config-subagent-session-directory config)))
              (is (null (runtime-config-artifact-directory config))))))
        (ensure-directories-exist legacy)
        (let ((adapter (ailh-platform:make-fake-runtime-adapter
                        :environment
                        (list (cons "HOME" (namestring home))))))
          (ailh-platform:with-runtime-adapter (adapter)
            (let ((config (make-config)))
              (is (string= (trim (merge-pathnames "attachments/" legacy))
                           (trim (ailh-runtime:runtime-config-attachment-directory config))))
              (is (string= (trim (merge-pathnames "subagent-sessions/" legacy))
                           (trim (ailh-runtime:runtime-config-subagent-session-directory config))))
              (is (string= (trim (merge-pathnames "artifacts/" legacy))
                           (trim (runtime-config-artifact-directory config)))))))
        (let ((adapter (ailh-platform:make-fake-runtime-adapter
                        :environment
                        (list (cons "HOME" (namestring home))
                              (cons "XDG_STATE_HOME" (namestring xdg-state))
                              (cons "XDG_CACHE_HOME" (namestring xdg-cache))))))
          (ailh-platform:with-runtime-adapter (adapter)
            (let* ((config (make-config))
                   (runtime nil))
              (is (string= (trim (merge-pathnames
                                  "ailisp-harness/attachments/" xdg-state))
                           (trim (ailh-runtime:runtime-config-attachment-directory config))))
              (is (string= (trim (merge-pathnames
                                  "ailisp-harness/subagent-sessions/" xdg-state))
                           (trim (ailh-runtime:runtime-config-subagent-session-directory config))))
              (is (string= (trim (merge-pathnames
                                  "ailisp-harness/artifacts/" xdg-cache))
                           (trim (runtime-config-artifact-directory config))))
              (unwind-protect
                   (progn
                     (setf runtime (make-runtime :context (make-context)
                                                 :config config
                                                 :start-managers nil))
                     (is (string= (trim (merge-pathnames
                                         "ailisp-harness/attachments/" xdg-state))
                                  (trim (uiop:ensure-directory-pathname
                                         (getf (ailh-content:attachment-store-summary
                                                (runtime-attachment-store runtime))
                                               :directory)))))
                     (is (string= (trim (merge-pathnames
                                         "ailisp-harness/artifacts/" xdg-cache))
                                  (trim (file-content-store-directory
                                         (runtime-content-store runtime))))))
                (when runtime
                  (ailh-kernel:with-cleanup-errors-ignored
                    (runtime-close runtime)))))))))))

(test runtime-time-context-prompt-section-and-formatting
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (runtime nil)
           (winter-ut (encode-universal-time 18 28 0 24 12 2026 0))
           (summer-ut (encode-universal-time 0 0 14 1 7 2026 0))
           (weekend-ut (encode-universal-time 0 0 15 26 12 2026 0))
           (platform (make-fake-platform :universal-time winter-ut)))
      (ensure-directories-exist workspace)
      (with-platform (platform)
        (unwind-protect
             (let* ((config (runtime-config-from-profile-plist
                             (list :id "time-context-test"
                                   :workspace-root (namestring workspace)
                                   :workspace-directory (namestring workspace)
                                   :time-context '(:enabled t
                                                   :timezones (:utc :us-eastern)
                                                   :market-session-p t)
                                   :bundles '(:builtin-tools :workspace-instructions :orchestration)
                                   :disabled-bundles '(:mcp :lsp))
                             :base-directory directory
                             :id "time-context-test"))
                    (runtime (setf runtime
                                   (make-runtime :context (make-context)
                                                 :config config
                                                 :start-managers nil)))
                    (snapshot (assemble-prompt (runtime-prompt-registry runtime)
                                               (runtime-context runtime)))
                    (text (prompt-snapshot-text snapshot))
                    (time-context (runtime-config-time-context config))
                    (log (make-session-log))
                    (agent (runtime-create-agent
                            runtime
                            :provider-id :fake
                            :model "test-model"
                            :event-log log
                            :system-prompt "Base system prompt."
                            :max-turns 1))
                    (system (find-if (lambda (message)
                                       (eq (message-role message) :system))
                                     (conversation-messages
                                      (agent-conversation agent)))))
               (is (member :TIME-CONTEXT
                           (mapcar #'prompt-section-name
                                   (prompt-registry-sections
                                    (runtime-prompt-registry runtime)))))
               (is (search "Current date/time context" text))
               (is (search "2026-12-24 00:28:18 UTC" text))
               (is (search "Thursday" text))
               (is (search "2026-12-23 19:28:18 EST" text))
               (is (search "UTC-05:00" text))
               (is (search "after-hours" text))
               (is (search "exchange holidays are not evaluated" text))
               (is (search "Current date/time context" (message-content system)))
               (is (search "Base system prompt." (message-content system)))
               (is (equal '(:enabled t :timezones (:utc :us-eastern)
                            :market-session-p t)
                          (getf (runtime-config-effective-plist config)
                                :time-context)))
               (let ((summer (time-context-prompt-text time-context summer-ut))
                     (weekend (time-context-prompt-text time-context weekend-ut)))
                 (is (search "2026-07-01 10:00:00 EDT" summer))
                 (is (search "UTC-04:00" summer))
                 (is (search "regular session" summer))
                 (is (search "weekend Saturday" weekend))
                 (is (search "closed (weekend)" weekend))))
          (when runtime
            (ailh-kernel:with-cleanup-errors-ignored
              (runtime-close runtime))))))))

(test runtime-time-context-configuration-validation-and-disable
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (base (list :id "time-context-config"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)
                       :bundles '(:builtin-tools :workspace-instructions :orchestration)
                       :disabled-bundles '(:mcp :lsp)))
           (runtime nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (progn
             (let* ((config (runtime-config-from-profile-plist
                             base :base-directory directory
                             :id "time-context-default"))
                    (defaults (time-context-config-effective-plist
                               (runtime-config-time-context config))))
               (is (equal '(:enabled t :timezones (:utc :us-eastern)
                            :market-session-p t)
                          defaults))
               (setf runtime
                     (make-runtime :context (make-context)
                                   :config config
                                   :start-managers nil))
               (is (member :TIME-CONTEXT
                           (mapcar #'prompt-section-name
                                   (prompt-registry-sections
                                    (runtime-prompt-registry runtime)))))
               (ailh-kernel:with-cleanup-errors-ignored
                (runtime-close runtime))
               (setf runtime nil))
             (let* ((config (runtime-config-from-profile-plist
                             (append base (list :time-context '(:enabled nil)))
                             :base-directory directory
                             :id "time-context-off")))
               (setf runtime
                     (make-runtime :context (make-context)
                                   :config config
                                   :start-managers nil))
               (is (not (member :TIME-CONTEXT
                                (mapcar #'prompt-section-name
                                        (prompt-registry-sections
                                         (runtime-prompt-registry runtime))))))
               (is (string= ""
                            (prompt-snapshot-text
                             (assemble-prompt
                              (runtime-prompt-registry runtime)
                              (runtime-context runtime)))))
               (ailh-kernel:with-cleanup-errors-ignored
                (runtime-close runtime))
               (setf runtime nil))
             (let ((config (runtime-config-from-profile-plist
                            (append base (list :time-context '(:timezones (:local))))
                            :base-directory directory
                            :id "time-context-local")))
               (is (equal '(:local)
                          (getf (time-context-config-effective-plist
                                 (runtime-config-time-context config))
                                :timezones))))
             (signals invalid-runtime-config
               (runtime-config-from-profile-plist
                (append base (list :time-context '(:timezones (:mars))))
                :base-directory directory
                :id "time-context-bad-zone"))
             (signals invalid-runtime-config
               (runtime-config-from-profile-plist
                (append base (list :time-context '(:unknown t)))
                :base-directory directory
                :id "time-context-unknown-key")))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test runtime-context-budget-follows-model-capability
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (provider (make-provider-from-config
                      (list :kind :openai-compatible
                            :id :cap
                            :model "auto-model"
                            :credential-env "R505_MISSING_KEY"
                            :model-capabilities
                            (list (list :model "auto-model"
                                        :context-window 64000
                                        :supports-tools-p t)))))
           (runtime nil))
      (ensure-directories-exist workspace)
      (install-provider-registry
       context (make-provider-registry :providers (list provider)))
      (flet ((profile-config (&rest context-plist)
               (runtime-config-from-profile-plist
                (list :id "r505-budget"
                      :workspace-root (namestring workspace)
                      :workspace-directory (namestring workspace)
                      :bundles '(:builtin-tools :workspace-instructions :orchestration)
                      :disabled-bundles '(:mcp :lsp)
                      :context context-plist)
                :base-directory directory
                :id "r505-budget"))
             (agent-budget (runtime model)
               (let* ((agent (runtime-create-agent
                              runtime
                              :provider-id :cap
                              :model model
                              :max-turns 1))
                      (meter (context-governor-token-meter
                              (agent-context-controller agent))))
                 (token-meter-budget meter))))
        (unwind-protect
             (progn
               (let* ((config (profile-config :output-reserve 2048))
                      (agent-budget-value nil))
                 (setf runtime (make-runtime :context context :config config
                                             :start-managers nil))
                 (setf agent-budget-value (agent-budget runtime "auto-model"))
                 (is (not (runtime-config-context-window-explicit-p config)))
                 (is (= 32768 (runtime-config-context-window config)))
                 (is (= 64000 (context-budget-context-window
                               (context-budget-for-model
                                (runtime-budget-registry runtime) "auto-model"))))
                 (is (= 64000 (context-budget-context-window agent-budget-value)))
                 (is (= 2048 (context-budget-output-reserve agent-budget-value)))
                 (is (= 32768 (context-budget-context-window
                               (agent-budget runtime "unknown-model"))))
                 (is (not (getf (getf (runtime-effective-config runtime) :context)
                                :context-window-explicit-p)))
                 (let ((report (runtime-model-report runtime :provider-id :cap
                                                     :model "auto-model")))
                   (is (= 64000 (getf (getf report :context) :effective-window)))
                   (is (eq :model-capability
                           (getf (getf report :context) :budget-source))))
                 (runtime-close runtime)
                 (setf runtime nil))
               (let* ((config (profile-config :context-window 6000
                                              :output-reserve 1024)))
                 (setf runtime (make-runtime :context context :config config
                                             :start-managers nil))
                 (let ((budget (agent-budget runtime "auto-model")))
                   (is (runtime-config-context-window-explicit-p config))
                   (is (= 6000 (context-budget-context-window budget)))
                   (is (= 1024 (context-budget-output-reserve budget))))
                 (let ((report (runtime-model-report runtime :provider-id :cap
                                                     :model "auto-model")))
                   (is (= 6000 (getf (getf report :context) :effective-window)))
                   (is (eq :profile (getf (getf report :context) :budget-source)))
                   (is (not (getf (getf report :context) :capped-p))))
                 (runtime-close runtime)
                 (setf runtime nil))
               (let* ((config (profile-config :context-window 100000
                                              :output-reserve 4096)))
                 (setf runtime (make-runtime :context context :config config
                                             :start-managers nil))
                 (let ((budget (agent-budget runtime "auto-model")))
                   (is (= 64000 (context-budget-context-window budget))))
                 (let ((report (runtime-model-report runtime :provider-id :cap
                                                     :model "auto-model")))
                   (is (= 64000 (getf (getf report :context) :effective-window)))
                   (is (eq :model-capability-capped
                           (getf (getf report :context) :budget-source)))
                   (is (getf (getf report :context) :capped-p)))))
          (when runtime
            (ailh-kernel:with-cleanup-errors-ignored
              (runtime-close runtime))))))))

(test runtime-web-readiness-diagnostics
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (home (merge-pathnames "home/" directory))
           (base-env (list (cons "HOME" (namestring home))
                           (cons "XDG_CONFIG_HOME" (namestring (merge-pathnames "config/" home)))
                           (cons "XDG_DATA_HOME" (namestring (merge-pathnames "data/" home)))
                           (cons "XDG_STATE_HOME" (namestring (merge-pathnames "state/" home)))
                           (cons "XDG_CACHE_HOME" (namestring (merge-pathnames "cache/" home)))))
           (adapter-missing (make-fake-runtime-adapter :environment base-env))
           (adapter-ready
             (make-fake-runtime-adapter
              :environment (append base-env
                                   (list (cons "AILH_TEST_WEB_KEY" "super-secret"))))))
      (ensure-directories-exist workspace)
      (ensure-directories-exist home)
      (flet ((config (&key (allow-network-p t)
                           (web '(:enabled t
                                  :search-backend :tavily
                                  :search-endpoint "https://api.tavily.com/search"
                                  :search-api-key-env "AILH_TEST_WEB_KEY")))
               (runtime-config-from-profile-plist
                (list :id "web-readiness"
                      :workspace-root (namestring workspace)
                      :workspace-directory (namestring workspace)
                      :allow-network-p allow-network-p
                      :web web
                      :attachment-directory nil
                      :context '(:artifact-directory nil))
                :base-directory directory :id "web-readiness")))
        (flet ((diagnostics-for (runtime-config &optional search-function)
                 (let ((runtime (make-runtime
                                 :context (make-context)
                                 :config runtime-config
                                 :start-managers nil
                                 :web-search-function search-function)))
                   (unwind-protect (runtime-diagnostics runtime)
                     (runtime-close runtime)))))
          (with-runtime-adapter (adapter-missing)
            (let* ((diagnostics (diagnostics-for (config)))
                   (readiness (getf diagnostics :readiness))
                   (web (getf readiness :web))
                   (fetch (getf web :fetch))
                   (search (getf web :search))
                   (issue (find :web-search (getf diagnostics :issues)
                                :key (lambda (entry) (getf entry :kind)))))
              (is (not (getf diagnostics :ok)))
              (is (not (getf readiness :ok)))
              (is (getf fetch :ready-p))
              (is (eq :degraded (getf search :status)))
              (is (not (getf search :ready-p)))
              (is (getf search :degraded-p))
              (is (eq :credential-missing (getf search :reason)))
              (is (eq :tavily (getf search :backend)))
              (is (string= "AILH_TEST_WEB_KEY" (getf search :credential-env)))
              (is (not (getf search :credential-available-p)))
              (is (getf search :network-allowed-p))
              (is (not (null issue)))
              (is (eq :credential-missing (getf issue :issue)))
              (is (search "AILH_TEST_WEB_KEY" (getf issue :message)))))
          (with-runtime-adapter (adapter-missing)
            (let* ((diagnostics (diagnostics-for
                                 (config :allow-network-p nil :web nil)))
                   (readiness (getf diagnostics :readiness))
                   (web (getf readiness :web)))
              (is (getf diagnostics :ok))
              (is (null (getf diagnostics :issues)))
              (is (getf readiness :ok))
              (is (eq :network-disabled (getf (getf web :fetch) :status)))
              (is (eq :unconfigured (getf (getf web :search) :status)))
              (is (not (getf (getf web :search) :degraded-p)))))
          (with-runtime-adapter (adapter-ready)
            (let* ((diagnostics (diagnostics-for (config)))
                   (readiness (getf diagnostics :readiness))
                   (web (getf readiness :web))
                   (search (getf web :search))
                   (printed
                     (with-standard-io-syntax
                       (let ((*print-readably* t)
                             (*package* (find-package '#:keyword)))
                         (prin1-to-string diagnostics)))))
              (is (getf diagnostics :ok))
              (is (null (getf diagnostics :issues)))
              (is (eq :ready (getf search :status)))
              (is (getf search :ready-p))
              (is (getf search :credential-available-p))
              (is (not (search "super-secret" printed)))))
          (with-runtime-adapter (adapter-missing)
            (let* ((diagnostics
                     (diagnostics-for
                      (config :web '(:enabled t :search-backend :none))
                      (lambda (query limit)
                        (declare (ignore query limit))
                        nil)))
                   (web (getf (getf diagnostics :readiness) :web))
                   (search (getf web :search)))
              (is (getf diagnostics :ok))
              (is (eq :ready (getf search :status)))
              (is (getf search :ready-p))
              (is (eq :injected-function (getf search :reason))))))))))
