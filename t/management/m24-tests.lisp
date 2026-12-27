(in-package #:ailh-tests)

(in-suite :ailh-management-m24)

(test m24-layered-profile-composition-patches-compositions-and-cli-dumps
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (parent (merge-pathnames "base.sexp" directory))
           (child (merge-pathnames "profile.sexp" directory))
           (patch1 (merge-pathnames "patch1.sexp" directory))
           (patch2 (merge-pathnames "patch2.sexp" directory)))
      (ensure-directories-exist workspace)
      (m24-write-file
       parent
       (format nil "(:id \"parent\" :configuration (:workspace-root ~S :workspace-directory ~S :sandbox-mode :workspace-write :time-context (:enabled t :timezones (:utc))))~%"
               (namestring workspace) (namestring workspace)))
      (m24-write-file
       child
       "(:id \"m24\" :extends \"base.sexp\" :composition :tui :configuration (:time-context (:market-session-p nil) :max-turns 10))")
      (m24-write-file
       patch1
       "(:configuration (:approval-policy :never :max-turns 20 :time-context (:enabled nil)))")
      (m24-write-file
       patch2
       "(:bundles (:core-base :core-orchestration) :configuration (:allow-network-p t :start-plugins t) :plugins ((:id :core/context-budgets :plugin :core/context-budgets :config (:context-window 8192 :pressure-threshold 0.8))))")
      (let* ((composition (compose-profile :profile-path child
                                          :patches (list patch1 patch2)
                                          :base-directory directory))
             (layers (profile-composition-layers composition))
             (effective (profile-composition-effective composition)))
        (is (eq :tui (profile-composition-name composition)))
        (is (equal '(:plugin-defaults :profile-configuration)
                   (mapcar #'profile-layer-name layers)))
        (is (string= "m24"
                     (string-downcase
                      (symbol-name (ailh-boot:composition-id composition)))))
        (is (= 20 (getf effective :max-turns)))
        (is (eq :never (getf effective :approval-policy)))
        (is (eq :workspace-write (getf effective :sandbox-mode)))
        (is (getf effective :allow-network-p))
        (is (eq nil (getf (getf effective :time-context) :enabled)))
        (is (equal '(:utc) (getf (getf effective :time-context) :timezones)))
        (is (eq nil (getf (getf effective :time-context) :market-session-p)))
        (let* ((tree (profile-composition-plugin-tree composition))
               (budget-row (ailh-boot:bootstrap-plugin-tree-find-row
                            tree :core/context-budgets)))
          (is (= 8192 (getf (getf budget-row :config) :context-window)))
          (is (eql 0.8 (getf (getf budget-row :config) :pressure-threshold))))
        (is (not (getf effective :composition)))
        (is (not (getf effective :extends)))
        (is (not (getf effective :patches)))
        (let ((dump (profile-composition-dump composition)))
          (is (= (length layers) (length (getf dump :layers))))
          (is (string= "m24" (getf (getf dump :effective) :id)))
          (is (equal (list (namestring (truename patch1))
                           (namestring (truename patch2)))
                     (getf dump :patches))))
        (let ((serve (default-profile-config-dump :composition :serve))
              (headless (default-profile-config-dump :composition :headless)))
          (is (equal '(:headless :tui :serve) (profile-composition-names)))
          (is (eq :read-only (getf (getf serve :effective) :sandbox-mode)))
          (is (eq :never (getf (getf serve :effective) :approval-policy)))
          (is (eq :workspace-write (getf (getf headless :effective) :sandbox-mode)))
          (is (find :core-base (getf headless :bundles)
                    :key (lambda (bundle) (getf bundle :id)))))
        (let ((schema (profile-config-schema)))
          (is (member :profile (getf schema :domains)))
          (is (member :runtime (getf schema :domains)))
          (is (= 3 (length (getf schema :compositions)))))
        (let* ((loaded (load-headless-profile child :patches (list patch1 patch2)))
               (config (runtime-config (headless-profile-runtime loaded))))
          (unwind-protect
               (progn
                 (is (string= "m24" (headless-profile-id loaded)))
                 (is (not (null (headless-profile-composition loaded))))
                 (is (= 20 (headless-profile-max-turns loaded)))
                 (is (= 8192
                        (ailh-context:context-budget-context-window
                         (ailh-context:context-budget-registry-default
                          (runtime-budget-registry
                           (headless-profile-runtime loaded))))))
                 (is (eq nil
                         (ailh-services:time-context-config-enabled-p
                          (ailh-services:runtime-config-time-context config))))
                 (let ((loaded-effective
                         (headless-profile-effective-plist loaded)))
                   (is (= 20 (getf loaded-effective :max-turns)))
                   (is (eq nil
                           (getf (getf loaded-effective :time-context)
                                 :enabled)))
                   (is (equal (getf effective :workspace-root)
                              (getf loaded-effective :workspace-root)))))
            (ignore-errors (runtime-close (headless-profile-runtime loaded)))))
        ;; CLI dump flags.
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--profile" (namestring child)
                               "--patch" (namestring patch1)
                               "--patch" (namestring patch2)
                               "--dump-config")
                         :interactive-p nil)
          (is (= 0 code) "CLI dump-config failed: ~A" error)
          (let ((data (m24-read-data output)))
            (is (eq :m24 (getf data :composition)))
            (is (= 2 (length (getf data :layers))))
            (is (= 20 (getf (getf data :effective) :max-turns)))
            (is (not (null (getf data :runtime))))
            (let* ((rows (getf (getf data :plugin-tree) :rows))
                   (budget-row (find "CORE/CONTEXT-BUDGETS" rows
                                     :key (lambda (row)
                                            (string-upcase
                                             (princ-to-string (getf row :id))))
                                     :test #'string=)))
              (is (= 8192 (getf (getf budget-row :config) :context-window))))
            (is (not (null (getf data :diagnostics))))
            (is (getf (getf data :diagnostics) :ok))))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--composition" "serve" "--dump-default-config")
                         :interactive-p nil)
          (declare (ignore error))
          (is (= 0 code))
          (let ((data (m24-read-data output)))
            (is (eq :serve (getf data :composition)))
            (is (eq :read-only (getf (getf data :effective) :sandbox-mode)))))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--dump-config-schema") :interactive-p nil)
          (declare (ignore error))
          (is (= 0 code))
          (let ((data (m24-read-data output)))
            (is (not (null (getf data :domains))))
            (is (member :profile (getf data :domains)))
            (is (not (null (getf data :profile-bundles))))))
        ;; Composition applies when the profile does not override it.
        (let ((plain (merge-pathnames "plain.sexp" directory)))
          (m24-write-file
           plain
           (format nil "(:id \"plain\" :configuration (:workspace-root ~S :workspace-directory ~S))~%"
                   (namestring workspace) (namestring workspace)))
          (let* ((served (load-headless-profile plain :composition :serve))
                 (config (runtime-config (headless-profile-runtime served))))
            (unwind-protect
                 (progn
                   (is (eq :read-only (runtime-config-sandbox-mode config)))
                   (is (eq :never (runtime-config-approval-policy config))))
              (ignore-errors (runtime-close (headless-profile-runtime served)))))))))
  ;; Invalid composition, cycle, and unsafe reader cases.
  (m24-with-temp-dir (directory)
    (let ((cycle-a (merge-pathnames "a.sexp" directory))
          (cycle-b (merge-pathnames "b.sexp" directory))
          (unsafe (merge-pathnames "unsafe.sexp" directory)))
      (m24-write-file cycle-a "(:id \"a\" :extends \"b.sexp\")")
      (m24-write-file cycle-b "(:id \"b\" :extends \"a.sexp\")")
      (signals invalid-management-profile
        (ailh-services:load-profile cycle-a :base-directory directory))
      (m24-write-file unsafe "(:id #.(error \"boom\"))")
      (signals invalid-management-profile
        (ailh-services:load-profile unsafe :base-directory directory))
      (signals invalid-management-profile
        (ailh-services:load-profile (list :id "missing") :composition :missing
                                    :base-directory directory))
      (signals invalid-management-profile
        (ailh-services:load-profile (merge-pathnames "missing.sexp" directory)
                                    :base-directory directory)))))

(test m24-runtime-bundles-gating-and-reporting
  (m24-with-temp-dir (directory)
    (let ((workspace (merge-pathnames "workspace/" directory)))
      (ensure-directories-exist workspace)
      (m24-write-file (merge-pathnames "AGENTS.md" workspace) "workspace rule")
      ;; Legacy flat bundle selection is rejected by the All-Plugin config parser.
      (signals invalid-runtime-config
        (ailh-services:runtime-config-from-profile-plist
         (list :workspace-root (namestring workspace)
               :workspace-directory (namestring workspace)
               :bundles '(:builtin-tools)
               :disabled-bundles '(:mcp))
         :base-directory directory))
      (signals invalid-runtime-config
        (ailh-services:make-runtime
         :context (make-context)
         :config (make-runtime-config
                  :workspace-root (namestring workspace)
                  :workspace-directory (namestring workspace))
         :service-registry (make-service-registry)))
      ;; Plugin tree composition drives available services: :core-base alone
      ;; omits orchestration, MCP/LSP, and builtin tools.
      (let* ((profile-file (merge-pathnames "core-base.sexp" directory))
             (loaded nil))
        (m19-write-profile
         profile-file
         (list :id "m24-core-base"
               :workspace-root (namestring workspace)
               :workspace-directory (namestring workspace)
               :session-directory nil
               :plugin-bundles '(:core-base)
               :plugins nil
               :start-plugins t))
        (unwind-protect
             (progn
               (setf loaded (load-headless-profile profile-file))
               (let* ((runtime (headless-profile-runtime loaded))
                      (tools (tool-registry-ids (runtime-tool-registry runtime)))
                      (diagnostics (runtime-diagnostics runtime)))
                 (is (not (null (runtime-workspace-instruction-loader runtime))))
                 (is (null (runtime-orchestration runtime)))
                 (is (null (runtime-mcp-manager runtime)))
                 (is (null (runtime-lsp-manager runtime)))
                 (is (not (member :read tools)))
                 (is (not (member :skill tools)))
                 (is (getf diagnostics :ok))
                 (is (null (getf diagnostics :orchestration)))
                 (is (null (getf diagnostics :mcp)))
                 (is (null (getf diagnostics :lsp)))))
          (when loaded
            (ignore-errors (runtime-close (headless-profile-runtime loaded)))
            (ignore-errors
             (ailh-boot:bootstrap-shutdown
              (headless-profile-bootstrap-host loaded))))))
      ;; Adding orchestration and builtin-tools plugin rows enables those
      ;; services without changing runtime configuration keys.
      (let* ((profile-file (merge-pathnames "with-orchestration.sexp" directory))
             (loaded nil))
        (m19-write-profile
         profile-file
         (list :id "m24-orchestration"
               :workspace-root (namestring workspace)
               :workspace-directory (namestring workspace)
               :session-directory nil
               :plugin-bundles '(:core-base :core-orchestration)
               :plugins
               (list (list :id :core/builtin-tools
                           :plugin :core/builtin-tools
                           :config '(:auto-register-p t
                                     :web-config (:enabled t
                                                  :search-backend :none))))
               :start-plugins t))
        (unwind-protect
             (progn
               (setf loaded (load-headless-profile profile-file))
               (let* ((runtime (headless-profile-runtime loaded))
                      (tools (tool-registry-ids
                              (runtime-tool-registry runtime)))
                      (diagnostics (runtime-diagnostics runtime)))
                 (is (not (null (runtime-orchestration runtime))))
                 (is (member :skill tools))
                 (is (member :todo_write tools))
                 (is (member :read tools))
                 (is (getf diagnostics :ok))
                 (is (not (null (getf diagnostics :orchestration))))
                 (is (null (getf diagnostics :mcp)))
                 (is (null (getf diagnostics :lsp)))))
          (when loaded
            (ignore-errors (runtime-close (headless-profile-runtime loaded)))
            (ignore-errors
             (ailh-boot:bootstrap-shutdown
              (headless-profile-bootstrap-host loaded)))))))))

(test m24-plugin-store-install-list-remove-why-doctor-reload-and-cli
  (m24-with-temp-dir (directory)
    (let* ((data-home (merge-pathnames "data/" directory))
           (store-dir (merge-pathnames "ailisp-harness/plugins/" data-home))
           (store (make-plugin-store :directory store-dir))
           (hello-dir (m24-hello-plugin-directory)))
      (is (null (plugin-store-descriptors store)))
      (let ((descriptor (plugin-install store hello-dir)))
        (is (eq :hello (plugin-descriptor-id descriptor)))
        (is (probe-file (merge-pathnames "hello/plugin.sexp" store-dir)))
        (is (equal '(:hello)
                   (mapcar #'plugin-descriptor-id
                           (plugin-store-descriptors store))))
        (signals plugin-store-error (plugin-install store hello-dir))
        (is (eq :hello
                (plugin-descriptor-id (plugin-install store hello-dir :force t))))
        (let ((why (plugin-why store :hello)))
          (is (eq :hello (getf why :id)))
          (is (string= "ailh-plugin-hello" (getf why :system)))
          (is (getf why :system-available-p))
          (is (member (getf why :factory-status) '(:fbound :function) :test #'eq))
          (is (null (getf why :issues)))
          (is (search "hello/plugin.sexp" (getf why :manifest))))
        (let ((doctor (plugin-doctor store)))
          (is (getf doctor :ok))
          (is (= 1 (length (getf doctor :plugins))))))
      ;; Kernel reload/restart and transactional replacement.
      (let* ((context (make-context))
             (kernel (make-kernel :context context)))
        (kernel-start kernel)
        (let ((result (plugin-reload store :hello :kernel kernel)))
          (is (getf result :reloaded-p))
          (is (not (getf result :replaced-p)))
          (is (eq :registered (getf result :status))))
        (let* ((why (plugin-why store :hello :kernel kernel))
               (issues (getf why :issues)))
          (is (getf why :registered-p))
          (is (eq :registered (getf why :status)))
          (is (some (lambda (issue)
                      (eq :not-started (getf issue :issue)))
                    issues)))
        (is (not (getf (plugin-doctor store :kernel kernel) :ok)))
        (let ((result (plugin-restart kernel :hello)))
          (is (getf result :restarted-p))
          (is (not (getf result :stopped-p)))
          (is (eq :activated (getf result :status))))
        (is (context-service-present-p context :hello/greeting))
        (let ((result (plugin-restart kernel :hello)))
          (is (getf result :restarted-p))
          (is (getf result :stopped-p))
          (is (eq :activated (getf result :status))))
        (let ((result (plugin-reload store :hello :kernel kernel)))
          (is (getf result :replaced-p))
          (is (eq :committed (getf result :transaction-status)))
          (is (eq :activated (getf result :status))))
        (let ((doctor (plugin-doctor store :kernel kernel)))
          (is (getf doctor :ok))
          (let ((why (plugin-why store :hello :kernel kernel)))
            (is (getf why :registered-p))
            (is (eq :activated (getf why :status)))
            (is (null (getf why :issues))))))
      ;; ASDF system manifest install and removal.
      (let ((descriptor
              (plugin-install-system
               store :id :sysplug
               :system "ailh-plugin-hello"
               :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
               :description "System-backed plugin")))
        (is (eq :sysplug (plugin-descriptor-id descriptor)))
        (let ((why (plugin-why store :sysplug)))
          (is (eq :fbound (getf why :factory-status)))
          (is (getf why :system-available-p))
          (is (null (getf why :issues)))))
      (signals plugin-store-error
        (plugin-install-system store :id :sysplug
                               :system "ailh-plugin-hello"
                               :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"))
      (is (not (null (plugin-remove store :sysplug))))
      (signals plugin-store-error (plugin-remove store :sysplug))
      ;; Remove the API-installed HELLO plugin so CLI add exercises installation.
      (is (not (null (plugin-remove store :hello))))
      ;; CLI plugin management over a local store.
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "add" (namestring hello-dir)
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "Plugin HELLO" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "list"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "HELLO" output))
        (is (search "system=ailh-plugin-hello" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "why" "HELLO"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "Plugin HELLO" output))
        (is (search "system: ailh-plugin-hello" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "doctor"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "HELLO" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "add" "--system" "ailh-plugin-hello"
                             "--id" "sysplug"
                             "--factory" "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "Plugin SYSPLUG" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "remove" "SYSPLUG"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "Removed plugin SYSPLUG" output)))
      ;; Profile plugin directory loading, reload, restart, and list status.
      (let ((profile (merge-pathnames "profile.sexp" directory))
            (workspace (merge-pathnames "workspace/" directory))
            (adapter
              (ailh-platform:make-fake-runtime-adapter
               :environment
               (list (cons "HOME" (namestring directory))
                     (cons "XDG_DATA_HOME" (namestring data-home))))))
        (ensure-directories-exist workspace)
        (m24-write-file
         profile
         (format nil "(:id \"m24-plugin-profile\" :configuration (:workspace-root ~S :workspace-directory ~S :start-plugins t :max-turns 4) :bundles (:core-base) :plugins ((:id :hello-row :plugin :hello :service-binding :hello/greeting :config (:greeting \"Hello\" :recipient \"Tree\" :punctuation \"!\"))))~%"
                 (namestring workspace) (namestring workspace)))
        (ailh-platform:with-runtime-adapter (adapter)
          (multiple-value-bind (code output error)
              (m21-cli-run (list "--profile" (namestring profile) "plugin" "list")
                           :interactive-p nil)
            (declare (ignore error))
            (is (= 0 code))
            (is (search "HELLO" output))
            (is (search "status=ACTIVATED" output)))
          (multiple-value-bind (code output error)
              (m21-cli-run (list "--profile" (namestring profile)
                                 "plugin" "reload" "HELLO")
                           :interactive-p nil)
            (declare (ignore error))
            (is (= 0 code))
            (is (search "Plugin HELLO reloaded" output))
            (is (search "replaced=T" output)))
          (multiple-value-bind (code output error)
              (m21-cli-run (list "--profile" (namestring profile)
                                 "plugin" "restart" "HELLO")
                           :interactive-p nil)
            (declare (ignore error))
            (is (= 0 code))
            (is (search "Plugin HELLO restarted" output))
            (is (search "status=ACTIVATED" output)))))
      (is (not (null (plugin-remove store :hello))))
      (is (null (plugin-store-descriptors store))))))

(test m24-health-reload-servers-skills-and-cli
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (skills (merge-pathnames "skills/" workspace))
           (data-home (merge-pathnames "data/" directory))
           (store-dir (merge-pathnames "ailisp-harness/plugins/" data-home))
           (store (make-plugin-store :directory store-dir))
           (profile-file (merge-pathnames "health-profile.sexp" directory))
           (loaded nil)
           (adapter
             (ailh-platform:make-fake-runtime-adapter
              :environment
              (list (cons "HOME" (namestring directory))
                    (cons "XDG_DATA_HOME" (namestring data-home))))))
      (ensure-directories-exist workspace)
      (m24-write-skill skills "initial" "INITIAL_SKILL")
      (plugin-install store (m24-hello-plugin-directory))
      (m19-write-profile
       profile-file
       (list :id "m24-health"
             :workspace-root (namestring workspace)
             :workspace-directory (namestring workspace)
             :session-directory nil
             :plugin-bundles '(:core-base :core-orchestration)
             :start-plugins t
             :plugins
             (list
              (list :id :core/builtin-tools
                    :plugin :core/builtin-tools
                    :config '(:auto-register-p t
                              :web-config (:enabled t :search-backend :none)))
              (list :id :core/mcp
                    :plugin :core/mcp
                    :config
                    (list :start-p t
                          :servers
                          (list (m19-mcp-config-plist
                                 :id "mock"
                                 :allow-tools '("echo")))))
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
                    :config '(:context-window 8192)))))
      (setf loaded (load-headless-profile profile-file))
      (let* ((runtime (headless-profile-runtime loaded))
             (context (headless-profile-context loaded)))
        (install-test-providers
         context
         (list (make-fake-provider :id :fake :responses (list "ok"))))
        (unwind-protect
             (progn
               (let ((diagnostics (runtime-diagnostics runtime)))
                 (is (getf diagnostics :ok))
                 (is (eq :ready (getf (first (getf diagnostics :mcp)) :status)))
                 (is (eq :ready (getf (first (getf diagnostics :lsp)) :status)))
                 (is (member :MCP__MOCK__ECHO
                             (tool-registry-ids (runtime-tool-registry runtime))))
                 (is (member :lsp_definition
                             (tool-registry-ids (runtime-tool-registry runtime)))))
               ;; Skills catalog reload observes newly added skills.
               (m24-write-skill skills "late" "LATE_SKILL")
               (runtime-reload-skill-catalog runtime)
               (is (member :late (skill-catalog-ids (runtime-skill-catalog runtime))))
               ;; Manual MCP/LSP/skill reload.
               (let ((reload (runtime-reload-all runtime)))
                 (is (getf reload :ok))
                 (is (getf reload :reloaded-p))
                 (is (getf (getf reload :skills) :reloaded-p))
                 (is (getf (getf reload :mcp) :reloaded-p))
                 (is (getf (getf reload :mcp) :ok))
                 (is (getf (getf reload :lsp) :reloaded-p))
                 (is (getf (getf reload :lsp) :ok)))
               (let ((diagnostics (runtime-diagnostics runtime)))
                 (is (getf diagnostics :ok))
                 (is (eq :ready (getf (first (getf diagnostics :mcp)) :status)))
                 (is (eq :ready (getf (first (getf diagnostics :lsp)) :status)))
                 (is (member :MCP__MOCK__ECHO
                             (tool-registry-ids (runtime-tool-registry runtime))))
                 (is (member :lsp_definition
                             (tool-registry-ids (runtime-tool-registry runtime)))))
               ;; Combined health report with kernel/plugin/composition diagnostics.
               (let* ((kernel (make-kernel :context (make-context)))
                      (composition (compose-profile :profile-path nil
                                                    :composition :headless
                                                    :base-directory directory)))
                 (plugin-reload store :hello :kernel kernel)
                 (kernel-start kernel)
                 (let* ((report (management-health-report
                                 runtime :kernel kernel :plugin-store store
                                 :composition composition))
                        (text (format-health-report report)))
                   (is (getf report :ok))
                   (is (getf (getf report :kernel) :available-p))
                   (is (getf (getf report :plugins) :ok))
                   (is (eq :headless (getf (getf report :composition) :composition)))
                   (is (search "Health: ok" text))
                   (is (search "MCP servers:" text))
                   (is (search "LSP servers:" text))
                   (is (search "Kernel:" text))
                   (is (search "Plugin store:" text))
                   (is (search "Profile composition:" text)))
                 (kernel-stop-plugin kernel :hello)
                 (let ((report (management-health-report
                                runtime :kernel kernel :plugin-store store)))
                   (is (not (getf report :ok)))
                   (is (eq :degraded (getf report :status)))
                   (is (some (lambda (issue)
                               (eq :not-started (getf issue :issue)))
                             (getf report :issues)))))
               ;; A profile without MCP/LSP rows reports no configured servers.
               (let* ((core-profile (merge-pathnames "health-core-base.sexp" directory))
                      (core-loaded nil))
                 (m19-write-profile
                  core-profile
                  (list :id "m24-health-core-base"
                        :workspace-root (namestring workspace)
                        :workspace-directory (namestring workspace)
                        :session-directory nil
                        :plugin-bundles '(:core-base)
                        :plugins nil
                        :start-plugins t))
                 (unwind-protect
                      (progn
                        (setf core-loaded (load-headless-profile core-profile))
                        (let ((disabled-runtime
                                (headless-profile-runtime core-loaded)))
                          (is (eq :not-configured
                                  (getf (runtime-reload-mcp disabled-runtime)
                                        :reason)))
                          (is (eq :not-configured
                                  (getf (runtime-reload-lsp disabled-runtime)
                                        :reason)))))
                   (when core-loaded
                     (ignore-errors
                      (runtime-close
                       (headless-profile-runtime core-loaded)))
                     (ignore-errors
                      (ailh-boot:bootstrap-shutdown
                       (headless-profile-bootstrap-host core-loaded)))))))
          (ignore-errors (runtime-close runtime))
          (ignore-errors
           (ailh-boot:bootstrap-shutdown
            (headless-profile-bootstrap-host loaded)))))
        ;; CLI health/reload/diagnostics surfaces with a profile and plugin store.
        (let ((profile (merge-pathnames "profile.sexp" directory)))
          (m24-write-file
           profile
           (format nil "(:id \"m24-health-cli\" :configuration (:workspace-root ~S :workspace-directory ~S :start-plugins t :max-turns 4) :bundles (:core-base) :plugins ((:id :hello-row :plugin :hello :service-binding :hello/greeting :config (:greeting \"Hello\" :recipient \"Tree\" :punctuation \"!\"))))~%"
                   (namestring workspace) (namestring workspace)))
          (ailh-platform:with-runtime-adapter (adapter)
          (multiple-value-bind (code output error)
              (m21-cli-run (list "--profile" (namestring profile) "health")
                           :interactive-p nil)
            (declare (ignore error))
            (is (= 0 code))
            (is (search "Health: ok" output))
            (is (search "Kernel:" output))
            (is (search "Kernel services:" output))
            (is (search "Scoped contribution scopes:" output))
            (is (search "Profile composition:" output)))
          (multiple-value-bind (code output error)
              (m21-cli-run (list "--profile" (namestring profile) "--json" "health")
                           :interactive-p nil)
            (declare (ignore error))
            (is (= 0 code))
            (let* ((lines (m22-json-lines output))
                   (object (first lines)))
              (is (eq :true (json-object-get object "ok")))
              (is (eq :true (json-object-get (json-object-get object "runtime") "ok")))
              (is (eq :true (json-object-get (json-object-get object "plugins") "ok")))
              (let ((kernel (json-object-get object "kernel")))
                (is (not (null (json-object-get kernel "service_graph"))))
                (is (not (null (json-object-get kernel "plugin_states"))))
                (is (not (null (json-object-get kernel "scoped_contributions"))))
                (is (not (null (json-object-get kernel "health")))))))
          (multiple-value-bind (code output error)
              (m21-cli-run (list "--profile" (namestring profile)
                                 "reload" "skills")
                           :interactive-p nil)
            (declare (ignore error))
            (is (= 0 code))
            (is (search "Reload: ok=T" output))
            (is (search "SKILLS: reloaded=T" output)))
          (multiple-value-bind (code output error)
              (m21-cli-run (list "--profile" (namestring profile) "diagnostics")
                           :interactive-p nil)
            (declare (ignore error))
            (is (= 0 code))
            (let ((data (m24-read-data output)))
              (is (not (null (getf data :runtime))))
              (is (not (null (getf (getf data :runtime) :tools))))
              (is (not (null (getf data :service-graph))))
              (is (not (null (getf data :plugin-states))))
              (is (not (null (getf data :scoped-contributions))))
              (is (not (null (getf data :health))))
              (is (some (lambda (plugin)
                          (eq :hello (getf plugin :id)))
                        (getf data :plugins))))))))))

(test m24-profile-composition-satisfies-kernel-config-protocol
  (let* ((composition (compose-profile :composition :headless))
         (kernel (make-kernel :config composition)))
    (is (kernel-configuration-p composition))
    (let ((data (kernel-configuration-dump (kernel-config kernel))))
      (is (equal (mapcar #'profile-layer-name
                         (profile-composition-layers composition))
                 (mapcar (lambda (layer) (getf layer :name))
                         (getf data :layers))))
      (is (equal (profile-composition-effective composition)
                 (getf data :effective)))
      (is (equal (profile-config-schema)
                 (getf data :schema)))
      (dolist (layer (getf data :layers))
        (is (member :name layer))
        (is (member :priority layer))
        (is (member :source layer))
        (is (member :values layer))))
    (is (eq kernel (kernel-start kernel)))
    (is (eq :running (kernel-state kernel)))
    (kernel-stop kernel)))

(test m24-built-in-core-plugin-catalog-plugin-list-why-doctor-and-cli
  (m24-with-temp-dir (directory)
    (let* ((store-dir (merge-pathnames "plugins/" directory))
           (store (make-plugin-store :directory store-dir))
           (catalog (ailh-boot:default-core-plugin-catalog)))
      (let* ((why (plugin-why store :core/model-gateway
                              :builtin-catalog catalog))
             (doctor (plugin-doctor store :builtin-catalog catalog)))
        (is (eq :core/model-gateway (getf why :id)))
        (is (eq :built-in (getf why :source-type)))
        (is (getf why :built-in-p))
        (is (equal '(:core-base :core-model :core-providers) (getf why :bundles)))
        (is (member (getf why :factory-status) '(:fbound :function) :test #'eq))
        (is (null (getf why :issues)))
        (is (getf doctor :ok))
        (is (member :core/model-gateway
                    (getf doctor :builtin-plugin-ids)))
        (is (= 48 (length (getf doctor :plugins)))))
      ;; Protected built-in contracts expose permissions without authorization issues.
      (let ((why (plugin-why store :core/security-manager
                             :builtin-catalog catalog)))
        (is (equal '(:security :policy :approval) (getf why :permissions)))
        (is (equal '(:security-manager :security-policy
                     :capability-service :approval-service
                     :audit-service :security-pipeline)
                   (mapcar (lambda (contract) (getf contract :id))
                           (getf why :protected-services))))
        (is (null (getf why :issues))))
      ;; External protected-service providers require declared permissions and
      ;; explicit profile :TRUSTED-PLUGINS authorization diagnostics.
      (let* ((protected-store
               (make-plugin-store
                :directory (merge-pathnames "protected-plugins/" directory))))
        (plugin-install-system
         protected-store
         :id :protected-probe
         :system "ailh-plugin-hello"
         :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
         :provided-services '((:id :security-manager :version "1.0")))
        (let ((why (plugin-why protected-store :protected-probe)))
          (is (null (getf why :permissions)))
          (is (some (lambda (issue)
                      (eq :missing-protected-service-permission
                          (getf issue :issue)))
                    (getf why :issues)))
          (is (some (lambda (issue)
                      (eq :protected-service-authorization-required
                          (getf issue :issue)))
                    (getf why :issues)))
          (is (search "protected-services:"
                      (format-plugin-report why))))
        (plugin-install-system
         protected-store
         :id :protected-probe
         :system "ailh-plugin-hello"
         :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
         :provided-services '((:id :security-manager :version "1.0"))
         :permissions '(:security)
         :force t)
        (let ((why (plugin-why protected-store :protected-probe)))
          (is (equal '(:security) (getf why :permissions)))
          (is (not (some (lambda (issue)
                           (eq :missing-protected-service-permission
                               (getf issue :issue)))
                         (getf why :issues))))
          (is (some (lambda (issue)
                      (eq :protected-service-authorization-required
                          (getf issue :issue)))
                    (getf why :issues)))))
      ;; A conflicting external plugin with a built-in id is diagnosed, not hidden.
      (let* ((builtin
               (ailh-kernel:make-plugin-descriptor
                :id :probe
                :system "ailh-plugin-hello"
                :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
                :source-type :built-in
                :version "1.0.0"
                :kernel-min-version "0.3.1"))
             (probe-catalog
               (ailh-boot:make-core-plugin-catalog
                :descriptors (list builtin)
                :bundles (list (list :id :probe-bundle
                                     :plugin-ids '(:probe)
                                     :default-enabled-p t)))))
        (plugin-install-system
         store :id :probe
         :system "ailh-plugin-hello"
         :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN")
        (let* ((why (plugin-why store :probe
                                :builtin-catalog probe-catalog))
               (doctor (plugin-doctor store :builtin-catalog probe-catalog)))
          (is (eq :built-in (getf why :source-type)))
          (is (some (lambda (issue)
                      (eq :duplicate-plugin-id (getf issue :issue)))
                    (getf why :issues)))
          (is (not (getf doctor :ok)))
          (is (some (lambda (issue)
                      (and (eq :duplicate-plugin-id (getf issue :issue))
                           (eq :probe (getf issue :plugin-id))))
                    (getf doctor :issues)))))
      ;; CLI plugin list/why/doctor expose built-ins without user plugin directories.
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "list"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "CORE/MODEL-GATEWAY" output))
        (is (search "source=BUILT-IN" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "why" "CORE/MODEL-GATEWAY"
                             "--plugin-dir"
                             (namestring
                              (merge-pathnames "empty-plugins/" directory)))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "Plugin CORE/MODEL-GATEWAY" output))
        (is (search "source: BUILT-IN" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "doctor"
                             "--plugin-dir"
                             (namestring
                              (merge-pathnames "empty-plugins/" directory)))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "CORE/MODEL-GATEWAY" output))))))

(test m24-profile-plugin-rows-patches-dump-and-activation
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "plugin-profile.sexp" directory))
           (patch (merge-pathnames "plugin-patch.sexp" directory))
           (activation-profile
             (merge-pathnames "plugin-activation.sexp" directory))
           (xdg-data (merge-pathnames "data/" directory))
           (plugin-target (merge-pathnames "ailisp-harness/plugins/hello/"
                                           xdg-data))
           (adapter
             (ailh-platform:make-fake-runtime-adapter
              :environment
              (list (cons "HOME" (namestring directory))
                    (cons "XDG_DATA_HOME" (namestring xdg-data)))))
           (hello-catalog
             (ailh-kernel:make-plugin-catalog
              :descriptors
              (list (ailh-kernel:load-plugin-descriptor
                     (merge-pathnames "plugin.sexp"
                                      (m24-hello-plugin-directory)))))))
      (ensure-directories-exist workspace)
      (ensure-directories-exist plugin-target)
      (dolist (name '("plugin.sexp" "hello.lisp" "package.lisp"))
        (uiop:copy-file
         (merge-pathnames name (m24-hello-plugin-directory))
         (merge-pathnames name plugin-target)))
      (m24-write-file
       profile
       (format nil "(:id \"plugin-tree\" :configuration (:workspace-root ~S :workspace-directory ~S :start-plugins t) :bundles (:core-base :core-observability) :plugins ((:id :core/workspace-instructions :plugin :hello :replace t :config (:greeting \"Hey\"))))~%"
               (namestring workspace) (namestring workspace)))
      (m24-write-file
       patch
       "(:plugins ((:id :core/observability :plugin :core/observability :disabled t) (:id :core/workspace-instructions :plugin :hello :config (:recipient \"Ada\"))))")
      (m24-write-file
       activation-profile
       (format nil "(:id \"plugin-activation\" :configuration (:workspace-root ~S :workspace-directory ~S :start-plugins t) :bundles (:core-base) :plugins ((:id :core/workspace-instructions :plugin :core/workspace-instructions :disabled t) (:id :hello-row :plugin :hello :config (:greeting \"Hi\" :recipient \"Ada\") :service-binding :hello/greeting)))~%"
               (namestring workspace) (namestring workspace)))
      (let* ((composition (compose-profile
                           :profile-path profile
                           :patches (list patch)
                           :base-directory directory
                           :catalog hello-catalog))
             (tree (profile-composition-plugin-tree composition))
             (dump (profile-composition-dump composition))
             (observability (ailh-boot:bootstrap-plugin-tree-find-row
                             tree :core/observability))
             (workspace-row (ailh-boot:bootstrap-plugin-tree-find-row
                             tree :core/workspace-instructions)))
        (is (profile-composition-plugin-tree-explicit-p composition))
        (is (getf observability :disabled))
        (is (eq :hello (getf workspace-row :plugin)))
        (is (getf workspace-row :replace))
        (is (string= "Hey" (getf (getf workspace-row :config) :greeting)))
        (is (string= "Ada" (getf (getf workspace-row :config) :recipient)))
        (is (not (null (getf observability :sources))))
        (is (= (length (getf tree :rows))
               (length (getf (getf dump :plugin-tree) :rows)))))
      (multiple-value-bind (code output error)
          (ailh-platform:with-runtime-adapter (adapter)
            (m21-cli-run (list "--profile" (namestring profile)
                               "--patch" (namestring patch)
                               "--dump-config")
                         :interactive-p nil))
        (is (= 0 code) "CLI dump-config failed: ~A" error)
        (let* ((data (m24-read-data output))
               (tree (getf data :plugin-tree))
               (rows (getf tree :rows)))
          (is (not (null tree)))
          (let ((workspace-row (find "CORE/WORKSPACE-INSTRUCTIONS" rows
                                     :key (lambda (row)
                                            (string-upcase
                                             (princ-to-string (getf row :id))))
                                     :test #'string=))
                (observability-row (find "CORE/OBSERVABILITY" rows
                                         :key (lambda (row)
                                                (string-upcase
                                                 (princ-to-string
                                                  (getf row :id))))
                                         :test #'string=)))
            (is (not (null workspace-row)))
            (is (not (null observability-row)))
            (is (string= "HELLO"
                         (string-upcase (princ-to-string
                                         (getf workspace-row :plugin)))))
            (is (getf workspace-row :replace))
            (is (getf observability-row :disabled)))))
      ;; Explicit plugin rows activate through the profile loader with config
      ;; initargs and disabled rows excluded from the kernel tree.
      (let* ((loaded (ailh-platform:with-runtime-adapter (adapter)
                        (load-headless-profile activation-profile)))
             (kernel (headless-profile-kernel loaded))
             (hello (kernel-find-plugin kernel :hello)))
        (unwind-protect
             (progn
               (is (typep hello 'hello-plugin))
               (is (eq :activated (plugin-state hello)))
               (is (string= "Hi, Ada!" (hello-plugin-greeting hello)))
               (is (null (kernel-find-plugin kernel :core/workspace-instructions)))
               (let ((active-rows
                       (getf (test-bootstrap-profile-plugin-tree
                              (test-compose-bootstrap-profile
                               :profile-path activation-profile
                               :base-directory directory
                               :schema-domain :profile
                               :catalog hello-catalog))
                             :active-row-ids)))
                 (is (member :hello-row active-rows :test #'eq))
                 (is (not (member :core/workspace-instructions active-rows
                                  :test #'eq)))))
          (ignore-errors (runtime-close (headless-profile-runtime loaded)))
          (ignore-errors
           (ailh-boot:bootstrap-shutdown
            (headless-profile-bootstrap-host loaded)))))
      ;; An explicit plugin tree is authoritative: unlisted plugins in the
      ;; legacy plugin directory are discovered but not loaded.
      (let ((explicit-empty (merge-pathnames "plugin-explicit-empty.sexp" directory)))
        (m24-write-file
         explicit-empty
         (format nil "(:id \"plugin-explicit-empty\" :configuration (:workspace-root ~S :workspace-directory ~S :start-plugins t) :bundles (:core-base) :plugins nil)~%"
                 (namestring workspace) (namestring workspace)))
        (let ((loaded (ailh-platform:with-runtime-adapter (adapter)
                        (load-headless-profile explicit-empty))))
          (unwind-protect
               (progn
                 (is (null (kernel-find-plugin
                            (headless-profile-kernel loaded) :hello)))
                 (is (not (null (headless-profile-composition loaded)))))
            (ignore-errors (runtime-close (headless-profile-runtime loaded)))
            (ignore-errors
             (ailh-boot:bootstrap-shutdown
              (headless-profile-bootstrap-host loaded)))))))))

(test m24-bootstrap-diagnostics-health-report-and-format
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (runtime nil)
           (bootstrap-diagnostics
             (list :ok nil
                   :stage :health
                   :state :failed
                   :code :bootstrap/missing-service
                   :issues
                   (list (list :code :bootstrap/missing-service
                               :issue :missing-service
                               :severity :error
                               :stage :health
                               :message "Plugin :demo requires missing service :demo/service."
                               :plugin-id :demo
                               :service-id :demo/service))
                   :summary '(:bootstrap/missing-service 1))))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((context (make-context))
                  (config (make-runtime-config
                           :id "diag-health"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace)))
                  (runtime (setf runtime
                                 (make-runtime
                                  :context context
                                  :config config
                                  :service-registry
                                  (make-test-runtime-services
                                   context config :start-managers nil))))
                  (report (management-health-report
                           runtime
                           :bootstrap-diagnostics bootstrap-diagnostics))
                  (text (format-health-report report)))
             (is (not (getf report :ok)))
             (is (eq :degraded (getf report :status)))
             (is (equal bootstrap-diagnostics (getf report :bootstrap)))
             (is (some (lambda (issue)
                         (and (eq :bootstrap (getf issue :kind))
                              (eq :bootstrap/missing-service
                                  (getf issue :code))))
                       (getf report :issues)))
             (is (search "Bootstrap diagnostics: failed" text))
             (is (search "bootstrap/missing-service" text))
             (is (search "missing service :demo/service" text)))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test m24-plugin-reload-enforces-kernel-governance-before-load
  (m24-with-temp-dir (directory)
    (let* ((data-home (merge-pathnames "data/" directory))
           (store-dir (merge-pathnames "ailisp-harness/plugins/" data-home))
           (store (make-plugin-store :directory store-dir))
           (hello-dir (m24-hello-plugin-directory))
           (denied-operation nil)
           (kernel (make-kernel
                    :authorize
                    (lambda (request)
                      (if (eq (getf request :operation) denied-operation)
                          (values nil "management governance denied")
                          t)))))
      (plugin-install store hello-dir)
      (setf denied-operation :plugin/load)
      (handler-case
          (progn
            (plugin-reload store :hello :kernel kernel)
            (fail "Expected KERNEL-GOVERNANCE-DENIED."))
        (kernel-governance-denied (condition)
          (is (eq :plugin/load (kernel-governance-denied-operation condition)))
          (is (eq :hello (kernel-governance-denied-plugin-id condition)))
          (is (null (kernel-find-plugin kernel :hello)))))
      (setf denied-operation nil)
      (let ((result (plugin-reload store :hello :kernel kernel)))
        (is (getf result :reloaded-p))
        (is (eq :registered (getf result :status))))
      (ignore-errors (kernel-stop kernel)))))
