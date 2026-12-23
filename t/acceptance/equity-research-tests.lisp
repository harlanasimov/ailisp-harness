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

(test equity-research-profile-template-and-skill-load
  (let* ((root (pa-repo-root))
         (template (merge-pathnames "examples/profiles/equity-research.sexp.example" root))
         (text (pa-read-text template))
         (plist (read-safe-profile-file template)))
    (validate-profile-plist plist :allow-control-keys nil :source (namestring template))
    (is (string= "equity-research" (getf plist :id)))
    (is (eq t (getf plist :allow-network-p)))
    (is (eq :never (getf plist :approval-policy)))
    (is (<= 20 (getf plist :max-turns) 30))
    (is (search "DEEPSEEK_API_KEY" text))
    (is (search "TAVILY_API_KEY" text))
    (is (search "cp -R examples/skills/equity-research" text))
    (is (search "equity-research" (getf plist :system-prompt)))
    (is (search "skill" (getf plist :system-prompt)))
    (is (not (search "sk-" text)))
    (let* ((providers (getf plist :providers))
           (provider (first providers))
           (capabilities (getf provider :model-capabilities)))
      (is (= 1 (length providers)))
      (is (eq :deepseek (getf provider :kind)))
      (is (>= (getf provider :default-max-tokens) 2048))
      (is (eq t (getf (first capabilities) :supports-tools-p)))
      (let ((constructed (make-provider-from-config provider)))
        (is (not (null constructed)))
        (is (eq t (model-capability-supports-tools-p
                   (provider-model-capability constructed "deepseek-chat"))))))
    (let ((web (getf plist :web)))
      (is (eq t (getf web :enabled)))
      (is (eq :tavily (getf web :search-backend)))
      (is (string= "TAVILY_API_KEY" (getf web :search-api-key-env)))
      (is (stringp (getf web :search-endpoint))))
    (let* ((servers (getf plist :mcp-servers))
           (server (first servers)))
      (is (= 1 (length servers)))
      (is (string= "market-data" (getf server :id)))
      (is (eq t (getf server :auto-approve-read-only-p)))
      (is (eq t (getf server :require-approval-for-writes-p)))
      (dolist (name '("quote" "fundamentals" "news"))
        (is (member name (getf server :allow-tools) :test #'string=)))
      (dolist (pattern '("write*" "trade*" "order*" "buy" "sell"))
        (is (member pattern (getf server :deny-tools) :test #'string=))))
    (let ((context (getf plist :context))
          (time-context (getf plist :time-context)))
      (is (<= 32768 (getf context :context-window) 131072))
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
                                         (pa-sbcl-command)))
          (pa-write-text profile replaced))
        (let* ((composition (compose-profile :profile-path profile
                                             :base-directory directory))
               (effective (profile-composition-effective composition))
               (config (runtime-config-from-profile-plist
                        effective :base-directory directory
                        :id "equity-research" :source "profile")))
          (is (eq t (runtime-config-allow-network-p config)))
          (is (eq :never (runtime-config-approval-policy config)))
          (is (= 1 (length (runtime-config-mcp-servers config))))
          (is (eq :tavily (web-config-search-backend (runtime-config-web config))))
          (is (= 65536 (runtime-config-context-window config)))
          (is (member "WRITE" (runtime-config-disabled-tools config) :test #'string=))))))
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
             (let* ((config (make-runtime-config
                             :id "equity-skill-test"
                             :workspace-root (namestring workspace)
                             :workspace-directory (namestring workspace)
                             :disabled-bundles '(:builtin-tools
                                                 :workspace-instructions
                                                 :mcp :lsp)))
                    (runtime (setf runtime
                                   (make-runtime :context (make-context)
                                                 :config config
                                                 :start-managers nil)))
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
