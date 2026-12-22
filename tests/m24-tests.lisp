(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.management.m24)

(defmacro m24-with-temp-dir ((directory) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "lisp-harness-m24-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,directory (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,path))
            :validate t :if-does-not-exist :ignore))))))

(defun m24-write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :if-does-not-exist :create :external-format :utf-8)
    (write-string text stream))
  path)

(defun m24-read-data (text)
  (let ((*package* (find-package '#:keyword))
        (*read-eval* nil))
    (read-from-string text)))

(defun m24-write-skill (directory id content)
  (m23-write-skill directory id content))

(defun m24-example-plugin-directory ()
  (asdf:system-relative-pathname "lisp-harness-tests" "plugins/example/"))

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
       (format nil "(:id \"parent\" :workspace-root ~S :workspace-directory ~S :sandbox-mode :workspace-write :context (:context-window 4096 :pressure-threshold 0.7))~%"
               (namestring workspace) (namestring workspace)))
      (m24-write-file
       child
       "(:id \"m24\" :extends \"base.sexp\" :composition :tui :context (:context-window 8192) :max-turns 10 :disabled-bundles (:lsp))")
      (m24-write-file
       patch1
       "(:approval-policy :never :max-turns 20 :context (:pressure-threshold 0.8 :keep-recent-turns 3))")
      (m24-write-file
       patch2
       "(:disabled-bundles (:lsp :mcp) :allow-network-p t)")
      (let* ((composition (compose-profile :profile-path child
                                          :patches (list patch1 patch2)
                                          :base-directory directory))
             (layers (profile-composition-layers composition))
             (effective (profile-composition-effective composition)))
        (is (eq :tui (profile-composition-name composition)))
        (is (equal '(:defaults :composition :profile-parent-1 :profile
                     :patch-overlay-1 :patch-overlay-2)
                   (mapcar #'profile-layer-name layers)))
        (is (equal '(:profile-parent-1 :profile) (subseq (mapcar #'profile-layer-name layers) 2 4)))
        (is (string= "m24" (getf effective :id)))
        (is (= 20 (getf effective :max-turns)))
        (is (eq :never (getf effective :approval-policy)))
        (is (eq :workspace-write (getf effective :sandbox-mode)))
        (is (getf effective :allow-network-p))
        (is (equal '(:lsp :mcp) (getf effective :disabled-bundles)))
        (is (= 8192 (getf (getf effective :context) :context-window)))
        (is (eql 0.8 (getf (getf effective :context) :pressure-threshold)))
        (is (= 3 (getf (getf effective :context) :keep-recent-turns)))
        (is (not (getf effective :composition)))
        (is (not (getf effective :extends)))
        (is (not (getf effective :patches)))
        (let ((dump (profile-composition-dump composition)))
          (is (= 6 (length (getf dump :layers))))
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
          (is (equal (list :builtin-tools :workspace-instructions :orchestration :mcp :lsp)
                     (getf (getf headless :effective) :bundles))))
        (let ((schema (profile-config-schema)))
          (is (not (null (getf schema :profile))))
          (is (not (null (getf schema :runtime))))
          (is (= 5 (length (getf schema :bundles))))
          (is (= 3 (length (getf schema :compositions)))))
        (let* ((loaded (load-headless-profile child :patches (list patch1 patch2)))
               (config (runtime-config (headless-profile-runtime loaded))))
          (unwind-protect
               (progn
                 (is (string= "m24" (headless-profile-id loaded)))
                 (is (not (null (headless-profile-composition loaded))))
                 (is (= 8192 (runtime-config-context-window config)))
                 (is (eql 0.8 (runtime-config-pressure-threshold config)))
                 (is (= 20 (headless-profile-max-turns loaded)))
                 (is (equal '(:lsp :mcp) (runtime-config-disabled-bundles config)))
                 (is (not (runtime-config-bundle-enabled-p config :lsp)))
                 (is (runtime-config-bundle-enabled-p config :builtin-tools))
                 (is (equal effective
                            (headless-profile-effective-plist loaded))))
            (ignore-errors (runtime-close (headless-profile-runtime loaded)))))
        ;; CLI dump flags.
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--profile" (namestring child)
                               "--patch" (namestring patch1)
                               "--patch" (namestring patch2)
                               "--dump-config")
                         :interactive-p nil)
          (declare (ignore error))
          (is (= 0 code))
          (let ((data (m24-read-data output)))
            (is (eq :tui (getf data :composition)))
            (is (= 6 (length (getf data :layers))))
            (is (= 20 (getf (getf data :effective) :max-turns)))
            (is (not (null (getf data :runtime))))
            (is (= 8192 (getf (getf (getf data :runtime) :context)
                              :context-window)))))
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
            (is (not (null (getf data :profile))))
            (is (= 5 (length (getf data :bundles))))))
        ;; Composition applies when the profile does not override it.
        (let ((plain (merge-pathnames "plain.sexp" directory)))
          (m24-write-file
           plain
           (format nil "(:id \"plain\" :workspace-root ~S :workspace-directory ~S)~%"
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
        (compose-profile :profile-path cycle-a :base-directory directory))
      (m24-write-file unsafe "(:id #.(error \"boom\"))")
      (signals invalid-management-profile
        (compose-profile :profile-path unsafe :base-directory directory))
      (signals invalid-management-profile
        (compose-profile :composition :missing :base-directory directory))
      (signals invalid-management-profile
        (compose-profile :profile-path (merge-pathnames "missing.sexp" directory)
                         :base-directory directory)))))

(test m24-runtime-bundles-gating-and-reporting
  (m24-with-temp-dir (directory)
    (let ((workspace (merge-pathnames "workspace/" directory)))
      (ensure-directories-exist workspace)
      (m24-write-file (merge-pathnames "AGENTS.md" workspace) "workspace rule")
      (let* ((context (m23-provider-context
                       (make-fake-provider :id :fake :responses (list "ok"))))
             (config (make-runtime-config
                      :id "m24-bundles"
                      :workspace-root workspace
                      :workspace-directory workspace
                      :disabled-bundles '(:builtin-tools :orchestration :mcp :lsp
                                          :workspace-instructions)
                      :context-window 8192))
             (runtime (make-runtime :context context :config config)))
        (unwind-protect
             (progn
               (is (equal '(:builtin-tools :workspace-instructions :orchestration
                            :mcp :lsp)
                          (mapcar (lambda (entry) (getf entry :id))
                                  (runtime-bundle-definitions))))
               (is (null (runtime-config-enabled-bundles config)))
               (is (null (runtime-workspace-instruction-loader runtime)))
               (is (null (runtime-orchestration runtime)))
               (is (null (runtime-mcp-manager runtime)))
               (is (null (runtime-lsp-manager runtime)))
               (let ((tools (tool-registry-ids (runtime-tool-registry runtime))))
                 (is (not (member :read tools)))
                 (is (not (member :skill tools)))
                 (is (not (member :todo_write tools))))
               (let ((diagnostics (runtime-diagnostics runtime)))
                 (is (getf diagnostics :ok))
                 (is (equal '() (getf (getf diagnostics :bundles) :enabled)))
                 (is (null (getf diagnostics :orchestration)))
                 (is (null (getf diagnostics :mcp)))
                 (is (null (getf diagnostics :lsp)))))
          (ignore-errors (runtime-close runtime))))
      (let* ((context (m23-provider-context
                       (make-fake-provider :id :fake :responses (list "ok"))))
             (config (make-runtime-config
                      :id "m24-partial"
                      :workspace-root workspace
                      :workspace-directory workspace
                      :disabled-bundles '(:builtin-tools :mcp :lsp)
                      :context-window 8192))
             (runtime (make-runtime :context context :config config)))
        (unwind-protect
             (let ((tools (tool-registry-ids (runtime-tool-registry runtime))))
               (is (not (member :read tools)))
               (is (member :skill tools))
               (is (member :todo_write tools))
               (is (not (null (runtime-orchestration runtime))))
               (is (not (null (runtime-workspace-instruction-loader runtime))))
               (is (getf (runtime-diagnostics runtime) :ok))
               (let ((report (runtime-bundle-report runtime)))
                 (is (member :orchestration (getf report :enabled)))
                 (is (member :builtin-tools (getf report :disabled)))))
          (ignore-errors (runtime-close runtime))))
      (signals invalid-runtime-config
        (make-runtime-config :workspace-root workspace :workspace-directory workspace
                             :disabled-bundles '(:not-a-bundle)))
      (let* ((plist (list :workspace-root (namestring workspace)
                          :workspace-directory (namestring workspace)
                          :bundles '("builtin-tools" "orchestration")
                          :disabled-bundles '(:orchestration)))
             (profile-config (runtime-config-from-profile-plist plist :id "bundle-profile")))
        (is (equal '(:builtin-tools :orchestration)
                   (runtime-config-bundles profile-config)))
        (is (runtime-config-bundle-enabled-p profile-config :builtin-tools))
        (is (not (runtime-config-bundle-enabled-p profile-config :orchestration)))))))

(test m24-plugin-store-install-list-remove-why-doctor-reload-and-cli
  (m24-with-temp-dir (directory)
    (let* ((store-dir (merge-pathnames "plugins/" directory))
           (store (make-plugin-store :directory store-dir))
           (example-dir (m24-example-plugin-directory)))
      (is (null (plugin-store-descriptors store)))
      (let ((descriptor (plugin-install store example-dir)))
        (is (eq :example (plugin-descriptor-id descriptor)))
        (is (probe-file (merge-pathnames "example/plugin.sexp" store-dir)))
        (is (equal '(:example)
                   (mapcar #'plugin-descriptor-id
                           (plugin-store-descriptors store))))
        (signals plugin-store-error (plugin-install store example-dir))
        (is (eq :example
                (plugin-descriptor-id (plugin-install store example-dir :force t))))
        (let ((why (plugin-why store :example)))
          (is (eq :example (getf why :id)))
          (is (string= "lisp-harness/plugin-example" (getf why :system)))
          (is (getf why :system-available-p))
          (is (member (getf why :factory-status) '(:fbound :function) :test #'eq))
          (is (null (getf why :issues)))
          (is (search "example/plugin.sexp" (getf why :manifest))))
        (let ((doctor (plugin-doctor store)))
          (is (getf doctor :ok))
          (is (= 1 (length (getf doctor :plugins))))))
      ;; Kernel reload/restart and transactional replacement.
      (let* ((context (make-context))
             (kernel (make-kernel :context context)))
        (kernel-start kernel)
        (let ((result (plugin-reload store :example :kernel kernel)))
          (is (getf result :reloaded-p))
          (is (not (getf result :replaced-p)))
          (is (eq :registered (getf result :status))))
        (let* ((why (plugin-why store :example :kernel kernel))
               (issues (getf why :issues)))
          (is (getf why :registered-p))
          (is (eq :registered (getf why :status)))
          (is (some (lambda (issue)
                      (eq :not-started (getf issue :issue)))
                    issues)))
        (is (not (getf (plugin-doctor store :kernel kernel) :ok)))
        (let ((result (plugin-restart kernel :example)))
          (is (getf result :restarted-p))
          (is (not (getf result :stopped-p)))
          (is (eq :started (getf result :status))))
        (is (context-has-p context lisp-harness.plugin.example:+greeting-service-key+))
        (let ((result (plugin-restart kernel :example)))
          (is (getf result :restarted-p))
          (is (getf result :stopped-p))
          (is (eq :started (getf result :status))))
        (let ((result (plugin-reload store :example :kernel kernel)))
          (is (getf result :replaced-p))
          (is (eq :committed (getf result :transaction-status)))
          (is (eq :started (getf result :status))))
        (let ((doctor (plugin-doctor store :kernel kernel)))
          (is (getf doctor :ok))
          (let ((why (plugin-why store :example :kernel kernel)))
            (is (getf why :registered-p))
            (is (eq :started (getf why :status)))
            (is (null (getf why :issues))))))
      ;; ASDF system manifest install and removal.
      (let ((descriptor
              (plugin-install-system
               store :id :sysplug
               :system "lisp-harness/plugin-example"
               :factory "LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN"
               :description "System-backed plugin")))
        (is (eq :sysplug (plugin-descriptor-id descriptor)))
        (let ((why (plugin-why store :sysplug)))
          (is (eq :fbound (getf why :factory-status)))
          (is (getf why :system-available-p))
          (is (null (getf why :issues)))))
      (signals plugin-store-error
        (plugin-install-system store :id :sysplug
                               :system "lisp-harness/plugin-example"
                               :factory "LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN"))
      (is (not (null (plugin-remove store :sysplug))))
      (signals plugin-store-error (plugin-remove store :sysplug))
      ;; Remove the API-installed example so CLI add exercises installation.
      (is (not (null (plugin-remove store :example))))
      ;; CLI plugin management over a local store.
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "add" (namestring example-dir)
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "Plugin EXAMPLE" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "list"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "EXAMPLE" output))
        (is (search "system=lisp-harness/plugin-example" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "why" "EXAMPLE"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "Plugin EXAMPLE" output))
        (is (search "system: lisp-harness/plugin-example" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "doctor"
                             "--plugin-dir" (namestring store-dir))
                       :interactive-p nil)
        (declare (ignore error))
        (is (= 0 code))
        (is (search "EXAMPLE" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "plugin" "add" "--system" "lisp-harness/plugin-example"
                             "--id" "sysplug"
                             "--factory" "LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN"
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
            (workspace (merge-pathnames "workspace/" directory)))
        (ensure-directories-exist workspace)
        (m24-write-file
         profile
         (format nil "(:id \"m24-plugin-profile\" :workspace-root ~S :workspace-directory ~S :plugin-directory ~S :start-plugins t :max-turns 4)~%"
                 (namestring workspace) (namestring workspace)
                 (namestring store-dir)))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--profile" (namestring profile) "plugin" "list")
                         :interactive-p nil)
          (declare (ignore error))
          (is (= 0 code))
          (is (search "EXAMPLE" output))
          (is (search "status=STARTED" output)))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--profile" (namestring profile)
                               "plugin" "reload" "EXAMPLE")
                         :interactive-p nil)
          (declare (ignore error))
          (is (= 0 code))
          (is (search "Plugin EXAMPLE reloaded" output))
          (is (search "replaced=T" output)))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--profile" (namestring profile)
                               "plugin" "restart" "EXAMPLE")
                         :interactive-p nil)
          (declare (ignore error))
          (is (= 0 code))
          (is (search "Plugin EXAMPLE restarted" output))
          (is (search "status=STARTED" output))))
      (is (not (null (plugin-remove store :example))))
      (is (null (plugin-store-descriptors store))))))

(test m24-health-reload-servers-skills-and-cli
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (skills (merge-pathnames "skills/" workspace))
           (store-dir (merge-pathnames "plugins/" directory))
           (store (make-plugin-store :directory store-dir)))
      (ensure-directories-exist workspace)
      (m24-write-skill skills "initial" "INITIAL_SKILL")
      (plugin-install store (m24-example-plugin-directory))
      (let* ((context (m23-provider-context
                       (make-fake-provider :id :fake :responses (list "ok"))))
             (config (runtime-config-from-profile-plist
                      (list :workspace-root (namestring workspace)
                            :workspace-directory (namestring workspace)
                            :mcp-servers (list (m19-mcp-config-plist
                                                :id "mock"
                                                :allow-tools '("echo")))
                            :lsp-servers (list (m19-lsp-config-plist
                                                :id "mocklsp"
                                                :workspace workspace))
                            :context '(:context-window 8192))
                      :base-directory directory
                      :id "m24-health"))
             (runtime (make-runtime :context context :config config)))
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
               (runtime-reload-skills runtime)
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
                 (plugin-reload store :example :kernel kernel)
                 (kernel-start kernel)
                 (let* ((report (management-health-report
                                 runtime :kernel kernel :plugin-store store
                                 :composition composition))
                        (text (format-health-report report)))
                   (is (getf report :ok))
                   (is (getf (getf report :kernel) :available-p))
                   (is (getf (getf report :plugins) :ok))
                   (is (eq :headless (getf (getf report :composition) :composition)))
                   (is (= 5 (length (getf (getf report :bundles) :definitions))))
                   (is (search "Health: ok" text))
                   (is (search "MCP servers:" text))
                   (is (search "LSP servers:" text))
                   (is (search "Kernel:" text))
                   (is (search "Plugin store:" text))
                   (is (search "Profile composition:" text)))
                 (kernel-stop-plugin kernel :example)
                 (let ((report (management-health-report
                                runtime :kernel kernel :plugin-store store)))
                   (is (not (getf report :ok)))
                   (is (eq :degraded (getf report :status)))
                   (is (some (lambda (issue)
                               (eq :not-started (getf issue :issue)))
                             (getf report :issues)))))
               ;; Disabled bundles report skipped reload safely.
               (let* ((disabled-context (m23-provider-context
                                         (make-fake-provider :id :fake
                                                             :responses (list "ok"))))
                      (disabled-config (runtime-config-from-profile-plist
                                        (list :workspace-root (namestring workspace)
                                              :workspace-directory (namestring workspace)
                                              :disabled-bundles '(:mcp :lsp))
                                        :base-directory directory :id "disabled"))
                      (disabled-runtime (make-runtime
                                         :context disabled-context
                                         :config disabled-config)))
                 (unwind-protect
                      (progn
                        (is (eq :bundle-disabled
                                (getf (runtime-reload-mcp disabled-runtime) :reason)))
                        (is (eq :bundle-disabled
                                (getf (runtime-reload-lsp disabled-runtime) :reason))))
                   (ignore-errors (runtime-close disabled-runtime)))))
          (ignore-errors (runtime-close runtime))))
        ;; CLI health/reload/diagnostics surfaces with a profile and plugin store.
        (let ((profile (merge-pathnames "profile.sexp" directory)))
          (m24-write-file
           profile
           (format nil "(:id \"m24-health-cli\" :workspace-root ~S :workspace-directory ~S :plugin-directory ~S :start-plugins t :max-turns 4)~%"
                   (namestring workspace) (namestring workspace)
                   (namestring store-dir)))
          (multiple-value-bind (code output error)
              (m21-cli-run (list "--profile" (namestring profile) "health")
                           :interactive-p nil)
            (declare (ignore error))
            (is (= 0 code))
            (is (search "Health: ok" output))
            (is (search "Bundles enabled:" output))
            (is (search "Kernel:" output))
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
              (is (not (null (json-object-get object "bundles"))))))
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
              (is (not (null (getf (getf data :runtime) :bundles))))
              (is (not (null (getf (getf data :runtime) :tools))))
              (is (some (lambda (plugin)
                          (eq :example (getf plugin :id)))
                        (getf data :plugins)))))))))
