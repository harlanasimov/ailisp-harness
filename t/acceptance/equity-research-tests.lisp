(in-package #:ailh-tests)

(in-suite :ailh-acceptance)

(defun er-replace-all (text old new)
  (let ((position 0)
        (output (make-string-output-stream)))
    (loop for found = (search old text :start2 position) do
      (if found
          (progn
            (write-string (subseq text position found) output)
            (write-string new output)
            (setf position (+ found (length old))))
          (progn
            (write-string (subseq text position) output)
            (return (get-output-stream-string output)))))))

(defun er-plugin-row (plist plugin-id)
  (find plugin-id (getf plist :plugins)
        :key (lambda (row) (getf row :plugin))
        :test #'eq))

(defun er-provider-config-from-row (row)
  (let* ((plugin (getf row :plugin))
         (config (getf row :config))
         (kind (cond
                 ((eq plugin :provider/deepseek) :deepseek)
                 ((eq plugin :provider/openai-compatible) :openai-compatible)
                 (t (error "Unexpected provider plugin ~S." plugin))))
         (provider-id (or (getf config :provider-id)
                          (if (eq kind :deepseek) :deepseek :openai-compatible)))
         (rest (loop for (key value) on config by #'cddr
                     unless (member key '(:provider-id :kind :id) :test #'eq)
                       append (list key value))))
    (append (list :kind kind :id provider-id) rest)))

(test equity-research-profile-template-and-skill-load
  (let* ((root (pa-repo-root))
         (template (merge-pathnames "examples/profiles/equity-research.sexp.example" root))
         (text (pa-read-text template))
         (plist (read-safe-profile-file template))
         (config (getf plist :configuration)))
    (validate-profile-plist plist :allow-control-keys nil :source (namestring template))
    (is (string= "equity-research" (getf plist :id)))
    (is (eq t (getf config :allow-network-p)))
    (is (eq :never (getf config :approval-policy)))
    (is (<= 20 (getf config :max-turns) 30))
    (is (search "DEEPSEEK_API_KEY" text))
    (is (search "TAVILY_API_KEY" text))
    (is (search "cp -R examples/skills/equity-research" text))
    (is (search "equity-research" (getf config :system-prompt)))
    (is (search "skill" (getf config :system-prompt)))
    (is (not (search "sk-" text)))
    (is (member :core-base (getf plist :bundles)))
    (is (member :core-orchestration (getf plist :bundles)))
    (is (eq t (getf config :start-plugins)))
    (is (null (getf config :providers)))
    (is (null (getf config :mcp-servers)))
    (is (null (getf config :context)))
    (is (null (getf config :web)))
    (let* ((provider-row (er-plugin-row plist :provider/deepseek))
           (provider-config (er-provider-config-from-row provider-row))
           (capabilities (getf provider-config :model-capabilities)))
      (is (not (null provider-row)))
      (is (eq :deepseek (getf provider-config :kind)))
      (is (>= (getf provider-config :default-max-tokens) 2048))
      (is (eq t (getf (first capabilities) :supports-tools-p)))
      (let ((constructed (make-provider-from-config provider-config)))
        (is (not (null constructed)))
        (is (eq t (model-capability-supports-tools-p
                   (provider-model-capability constructed "deepseek-chat"))))))
    (let* ((builtin-row (er-plugin-row plist :core/builtin-tools))
           (web (getf (getf builtin-row :config) :web-config)))
      (is (not (null builtin-row)))
      (is (eq t (getf web :enabled)))
      (is (eq :tavily (getf web :search-backend)))
      (is (string= "TAVILY_API_KEY" (getf web :search-api-key-env)))
      (is (stringp (getf web :search-endpoint)))
      (is (= 2097152 (getf web :max-bytes))))
    (let* ((mcp-row (er-plugin-row plist :core/mcp))
           (mcp-config (getf mcp-row :config))
           (servers (getf mcp-config :servers))
           (server (first servers)))
      (is (not (null mcp-row)))
      (is (eq t (getf mcp-config :start-p)))
      (is (= 1 (length servers)))
      (is (string= "market-data" (getf server :id)))
      (is (eq t (getf server :auto-approve-read-only-p)))
      (is (eq t (getf server :require-approval-for-writes-p)))
      (dolist (name '("quote" "fundamentals" "news"))
        (is (member name (getf server :allow-tools) :test #'string=)))
      (dolist (pattern '("write*" "trade*" "order*" "buy" "sell"))
        (is (member pattern (getf server :deny-tools) :test #'string=))))
    (let* ((budget-row (er-plugin-row plist :core/context-budgets))
           (compaction-row (er-plugin-row plist :core/context-compaction))
           (budgets (getf budget-row :config))
           (compaction (getf compaction-row :config))
           (time-context (getf config :time-context)))
      (is (<= 32768 (getf budgets :context-window) 131072))
      (is (= 4096 (getf budgets :output-reserve)))
      (is (= 2 (getf compaction :keep-recent-turns)))
      (is (eq t (getf compaction :prune-tool-results-p)))
      (is (eq t (getf compaction :spill-enabled-p)))
      (is (eq t (getf time-context :enabled)))
      (is (equal '(:utc :us-eastern) (getf time-context :timezones)))
      (is (eq t (getf time-context :market-session-p))))
    (pa-with-temp-dir (directory)
      (let* ((workspace (merge-pathnames "workspace/" directory))
             (sessions (merge-pathnames "sessions/" directory))
             (home (merge-pathnames "home/" directory))
             (profile (merge-pathnames "profile.sexp" directory)))
        (ensure-directories-exist workspace)
        (ensure-directories-exist sessions)
        (ensure-directories-exist home)
        (let ((replaced text))
          (setf replaced (er-replace-all replaced "/path/to/workspace"
                                         (namestring workspace)))
          (setf replaced (er-replace-all replaced "/path/to/sessions/"
                                         (namestring sessions)))
          (setf replaced (er-replace-all replaced "/path/to/home"
                                         (namestring home)))
          (setf replaced (er-replace-all replaced
                                         "/path/to/market-data-mcp-wrapper.sh"
                                         "/usr/bin/false"))
          (pa-write-text profile replaced))
        (let* ((composition (compose-profile :profile-path profile
                                             :base-directory directory))
               (effective (profile-composition-effective composition))
               (config (runtime-config-from-profile-plist
                        effective :base-directory directory
                        :id "equity-research" :source "profile")))

          (is (eq t (runtime-config-allow-network-p config)))
          (is (eq :never (runtime-config-approval-policy config)))
          (is (member "WRITE" (runtime-config-disabled-tools config)
                      :test #'string=)))
        (let ((loaded nil))
          (unwind-protect
               (progn
                 (setf loaded (load-headless-profile profile))
                 (let* ((runtime (headless-profile-runtime loaded))
                        (host (headless-profile-bootstrap-host loaded))
                        (context (headless-profile-context loaded))
                        (kernel (headless-profile-kernel loaded))
                        (services (ailh-kernel:kernel-service-registry kernel))
                        (diagnostics (ailh-services:runtime-diagnostics runtime))
                        (budget
                          (ailh-context:context-budget-registry-default
                           (ailh-services:runtime-budget-registry runtime)))
                        (web-config (ailh-services:runtime-web-config runtime))
                        (tree (test-bootstrap-host-profile-plugin-tree host)))
                   (is (getf (ailh-boot:bootstrap-host-diagnostics host :stage :inspect)
                             :ok))
                   (is (null (getf (ailh-boot:bootstrap-host-diagnostics
                                    host :stage :inspect) :warnings)))
                   (is (eq :activated
                           (plugin-state
                            (ailh-kernel:kernel-find-plugin
                             kernel :core/builtin-tools))))
                   (is (eq :activated
                           (plugin-state
                            (ailh-kernel:kernel-find-plugin kernel :core/mcp))))
                   (is (not (null (service-registry-find services :mcp-manager))))
                   (is (not (null (service-registry-find services :builtin-tools))))
                   (is (member :provider/deepseek (getf tree :plugin-ids)))
                   (is (member :deepseek
                               (ailh-llm:provider-registry-ids
                                (ailh-llm:context-provider-registry context))))
                   (is (= 65536
                          (ailh-context:context-budget-context-window budget)))
                   (is (eq :tavily
                           (ailh-builtins:web-config-search-backend web-config)))
                   (is (eq t (ailh-builtins:web-config-enabled-p web-config)))
                   (is (some (lambda (entry)
                               (string= "market-data" (getf entry :id)))
                             (getf (getf diagnostics :readiness) :mcp)))))
            (when loaded
              (ignore-errors
                (ailh-services:runtime-close
                 (headless-profile-runtime loaded)))
              (ignore-errors
                (ailh-boot:bootstrap-shutdown
                 (headless-profile-bootstrap-host loaded)))))))))
  (let* ((root (pa-repo-root))
         (skill-dir (merge-pathnames "examples/skills/equity-research/" root))
         (skill (load-skill-file (merge-pathnames "skill.sexp" skill-dir)))
         (instructions (skill-instructions skill)))
    (is (eq :equity-research (skill-id skill)))
    (is (string= "Equity Research" (skill-name skill)))
    (dolist (needle '("Confirm scope and instrument"
                      "facts"
                      "inferences"
                      "risks"
                      "source"
                      "date"
                      "not investment advice"
                      "不构成投资建议"
                      "untrusted"))
      (is (search needle instructions) "skill instructions missing ~S" needle))
    (let ((registry (load-skill-registry
                     (merge-pathnames "examples/skills/" root))))
      (is (member :equity-research (skill-registry-ids registry) :test #'eq)))))

(test equity-research-skill-is-discovered-from-xdg-user-skills
  (pa-with-temp-dir (directory)
    (let* ((root (pa-repo-root))
           (home (merge-pathnames "home/" directory))
           (xdg-config (merge-pathnames "xdg-config/" directory))
           (workspace (merge-pathnames "workspace/" directory))
           (source-dir (merge-pathnames "examples/skills/equity-research/" root))
           (target-dir (merge-pathnames "ailisp-harness/skills/equity-research/"
                                        xdg-config))
           (adapter (ailh-platform:make-fake-runtime-adapter
                     :environment
                     (list (cons "HOME" (namestring home))
                           (cons "XDG_CONFIG_HOME" (namestring xdg-config)))))
           (runtime nil))
      (ensure-directories-exist workspace)
      (pa-write-text (merge-pathnames "skill.sexp" target-dir)
                     (pa-read-text (merge-pathnames "skill.sexp" source-dir)))
      (pa-write-text (merge-pathnames "instructions.md" target-dir)
                     (pa-read-text (merge-pathnames "instructions.md" source-dir)))
      (ailh-platform:with-runtime-adapter (adapter)
        (unwind-protect
             (let* ((context (make-context))
                    (config (make-runtime-config
                             :id "equity-skill-test"
                             :workspace-root (namestring workspace)
                             :workspace-directory (namestring workspace)))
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
               (is (not (null catalog)))
               (let ((skill (skill-catalog-find catalog :equity-research)))
                 (is (not (null skill)))
                 (is (string= "Equity Research" (skill-name skill)))
                 (is (search "not investment advice"
                             (string-downcase (skill-instructions skill))))
                 (is (eq :user
                         (ailh-skills::skill-catalog-layer-of
                          catalog :equity-research)))))
          (when runtime
            (ailh-kernel:with-cleanup-errors-ignored
              (runtime-close runtime))))))))
