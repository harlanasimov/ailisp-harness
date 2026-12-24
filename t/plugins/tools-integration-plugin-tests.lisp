(in-package #:ailh-tests)

(in-suite :ailh-tools-integration-plugins)

(defun ap404-write-profile (directory name workspace &key (bundles '(:core-tools))
                                                       (plugins "()"))
  (let ((path (merge-pathnames name directory)))
    (m24-write-file
     path
     (format nil "(:id ~S :workspace-root ~S :workspace-directory ~S :plugin-bundles ~S :plugins ~A)~%"
             name (namestring workspace) (namestring workspace) bundles plugins))
    path))

(defun ap404-build-host (directory profile)
  (let* ((resolved
           (ailh-boot:compose-bootstrap-profile
            :profile-path profile
            :base-directory directory
            :schema-domain :profile))
         (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
         (context (make-context))
         (registry (ailh-runtime:make-runtime-capability-registry))
         (sink (make-recording-diagnostics)))
    (context-set context +diagnostics-context-key+ sink)
    (ailh-runtime:install-runtime-capability-registry context registry)
    (list :resolved resolved
          :tree tree
          :context context
          :registry registry
          :sink sink
          :host (ailh-boot:make-bootstrap-host
                 :context context
                 :profile-plugin-tree tree
                 :plugin-directories nil))))

(defun ap404-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defclass ap404-tool-contributor-plugin (plugin)
  ((definition :initarg :definition :reader ap404-tool-contributor-definition))
  (:documentation "Test plugin contributing one tool definition to the kernel root scope."))

(defun make-ap404-tool-contributor-plugin (plugin-id definition)
  (make-instance 'ap404-tool-contributor-plugin
                 :id plugin-id
                 :name "AP4-04 tool contributor"
                 :version "1.0.0"
                 :runtime-min-version ailh-kernel:+ailisp-harness-version+
                 :manifest-version 1
                 :definition definition))

(defmethod plugin-start ((plugin ap404-tool-contributor-plugin) context)
  (declare (ignore context))
  (let ((definition (ap404-tool-contributor-definition plugin)))
    (plugin-contribute :tool (tool-definition-id definition) definition
                       :scope (kernel-root-scope (current-kernel))))
  plugin)

(test tools-integration-plugin-catalog-config-and-validation
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog))
         (tools (ailh-boot:core-plugin-bundle-assembly catalog
                                                       :bundles '(:core-tools)))
         (integrations
           (ailh-boot:core-plugin-bundle-assembly catalog
                                                  :bundles '(:core-integrations)))
         (tool-registry
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/tool-registry))
         (tool-executor
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/tool-executor))
         (builtins
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/builtin-tools))
         (mcp (ailh-boot:core-plugin-catalog-find-descriptor catalog :core/mcp))
         (lsp (ailh-boot:core-plugin-catalog-find-descriptor catalog :core/lsp)))
    (is (= 44 (length descriptor-ids)))
    (dolist (id '(:core/tool-registry :core/tool-executor
                  :core/builtin-tools :core/mcp :core/lsp))
      (is (member id descriptor-ids :test #'eq)))
    (is (= 11 (length (getf tools :plugin-ids))))
    (is (member :core/builtin-tools (getf tools :plugin-ids) :test #'eq))
    (is (= 2 (length (getf integrations :plugin-ids))))
    (is (equal '(:core/mcp :core/lsp)
               (getf integrations :plugin-ids)))
    (is (string= "ailh-tools"
                 (ailh-kernel:plugin-descriptor-system tool-registry)))
    (is (string= "AILH-TOOLS:MAKE-TOOL-REGISTRY-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory tool-registry)))
    (is (equal '((:id :tool-registry :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts tool-registry)))
    (is (string= "ailh-tools"
                 (ailh-kernel:plugin-descriptor-system tool-executor)))
    (is (string= "AILH-TOOLS:MAKE-TOOL-EXECUTOR-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory tool-executor)))
    (is (equal '((:id :tool-registry :contract-version "1.0")
                 (:id :security-manager :contract-version "1.0")
                 (:id :execution-service :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-service-injections
                tool-executor)))
    (is (string= "ailh-builtins"
                 (ailh-kernel:plugin-descriptor-system builtins)))
    (is (string= "AILH-BUILTINS:MAKE-BUILTIN-TOOLS-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory builtins)))
    (is (equal '((:id :builtin-tools :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts builtins)))
    (is (equal '((:id :tool-registry :contract-version "1.0")
                 (:id :tool-executor :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-service-injections
                builtins)))
    (is (string= "ailh-integrations"
                 (ailh-kernel:plugin-descriptor-system mcp)))
    (is (string= "AILH-INTEGRATIONS:MAKE-MCP-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory mcp)))
    (is (equal '((:id :mcp-manager :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts mcp)))
    (is (string= "ailh-integrations"
                 (ailh-kernel:plugin-descriptor-system lsp)))
    (is (string= "AILH-INTEGRATIONS:MAKE-LSP-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory lsp)))
    (is (equal '((:id :lsp-manager :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts lsp)))
    (is (typep (ailh-tools:make-tool-registry-core-plugin)
               'ailh-tools:tool-registry-core-plugin))
    (is (typep (ailh-tools:make-tool-executor-core-plugin)
               'ailh-tools:tool-executor-core-plugin))
    (is (typep (ailh-builtins:make-builtin-tools-core-plugin)
               'ailh-builtins:builtin-tools-core-plugin))
    (is (typep (ailh-builtins:make-builtins-core-plugin)
               'ailh-builtins:builtin-tools-core-plugin))
    (is (typep (ailh-integrations:make-mcp-core-plugin)
               'ailh-integrations:mcp-core-plugin))
    (is (typep (ailh-integrations:make-mcp-integration-core-plugin)
               'ailh-integrations:mcp-core-plugin))
    (is (typep (ailh-integrations:make-lsp-core-plugin)
               'ailh-integrations:lsp-core-plugin))
    (is (typep (ailh-integrations:make-lsp-integration-core-plugin)
               'ailh-integrations:lsp-core-plugin))
    (let ((executor (ailh-tools:make-tool-executor-core-plugin))
          (builtins-plugin (ailh-builtins:make-builtin-tools-core-plugin))
          (mcp-plugin (ailh-integrations:make-mcp-core-plugin))
          (lsp-plugin (ailh-integrations:make-lsp-core-plugin)))
      (is (eq :ask (plugin-config-value executor :approval-policy)))
      (is (eq :workspace-write
              (plugin-config-value executor :sandbox-mode)))
      (is (null (plugin-config-value executor :workspace-root)))
      (is (= 1 (plugin-config-value executor :max-attempts)))
      (is (eq t (plugin-config-value builtins-plugin :auto-register-p)))
      (is (null (plugin-config-value mcp-plugin :servers)))
      (is (eq t (plugin-config-value mcp-plugin :start-p)))
      (is (null (plugin-config-value lsp-plugin :servers)))
      (is (eq t (plugin-config-value lsp-plugin :start-p))))
    (signals invalid-plugin-config-value
      (ailh-tools:make-tool-executor-core-plugin :approval-policy :sometimes))
    (signals invalid-plugin-config-value
      (ailh-tools:make-tool-executor-core-plugin :sandbox-mode :bogus))
    (signals invalid-plugin-config-value
      (ailh-tools:make-tool-executor-core-plugin :max-attempts 0))
    (signals invalid-plugin-config-value
      (ailh-tools:make-tool-executor-core-plugin :workspace-root 42))
    (signals invalid-plugin-config-value
      (ailh-builtins:make-builtin-tools-core-plugin :workspace-root 42))
    (signals invalid-plugin-config-value
      (ailh-builtins:make-builtin-tools-core-plugin :additional-roots :nope))
    (signals invalid-plugin-config-value
      (ailh-builtins:make-builtin-tools-core-plugin :auto-register-p :maybe))
    (let* ((plugin (ailh-builtins:make-builtin-tools-core-plugin
                    :web-config '(:enabled t
                                  :search-backend :tavily
                                  :search-endpoint "https://api.tavily.com/search"
                                  :search-api-key-env "TAVILY_API_KEY")))
           (web-config (plugin-config-value plugin :web-config)))
      (is (typep web-config 'ailh-builtins:web-config))
      (is (eq t (ailh-builtins:web-config-enabled-p web-config)))
      (is (eq :tavily (ailh-builtins:web-config-search-backend web-config)))
      (is (string= "TAVILY_API_KEY"
                   (ailh-builtins:web-config-search-api-key-env web-config))))
    (signals ailh-builtins:builtin-tool-error
      (ailh-builtins:make-builtin-tools-core-plugin
       :web-config '(:enabled t :unknown-key 1)))
    (signals ailh-builtins:builtin-tool-error
      (ailh-builtins:make-builtin-tools-core-plugin
       :web-config '(:enabled t :enabled-p nil)))
    (signals invalid-plugin-config-value
      (ailh-integrations:make-mcp-core-plugin :servers :nope))
    (signals invalid-plugin-config-value
      (ailh-integrations:make-mcp-core-plugin :start-p :maybe))
    (signals invalid-plugin-config-value
      (ailh-integrations:make-lsp-core-plugin :servers :nope))
    (signals invalid-plugin-config-value
      (ailh-integrations:make-lsp-core-plugin :start-p :maybe))))

(test tools-builtins-plugins-services-scope-runtime-and-cleanup
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (additional (merge-pathnames "additional/" directory))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist additional)
      (m24-write-file (merge-pathnames "sample.txt" workspace) "ap404 sample")
      (setf profile
            (ap404-write-profile
             directory "ap404-tools.sexp" workspace
             :bundles '(:core-tools)
             :plugins
             (format nil "((:id :core/tool-executor :plugin :core/tool-executor :config (:workspace-root ~S :additional-roots (~S) :approval-policy :never :sandbox-mode :workspace-write)) (:id :core/builtin-tools :plugin :core/builtin-tools :config (:workspace-root ~S :workspace-directory ~S :auto-register-p t)))"
                     (namestring workspace) (namestring additional)
                     (namestring workspace) (namestring workspace))))
      (unwind-protect
           (let* ((fixture (ap404-build-host directory profile))
                  (context (getf fixture :context))
                  (capability-registry (getf fixture :registry))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (root-scope (kernel-root-scope kernel))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (tools-registry
                      (ailh-kernel:service-registry-resolve
                       services :tool-registry))
                    (tool-executor
                      (ailh-kernel:service-registry-resolve
                       services :tool-executor))
                    (builtin-service
                      (ailh-kernel:service-registry-resolve
                       services :builtin-tools))
                    (security-manager
                      (ailh-kernel:service-registry-resolve
                       services :security-manager))
                    (execution-service
                      (ailh-kernel:service-registry-resolve
                       services :execution-service)))
               (is (typep tools-registry 'tool-registry))
               (is (eq root-scope (tool-registry-scope tools-registry)))
               (is (eq tools-registry
                       (context-get context
                                    ailh-tools:+tool-registry-context-key+)))
               (is (eq tools-registry
                       (ailh-runtime:runtime-capability-resolve
                        capability-registry :tool-registry)))
               (is (typep tool-executor 'tool-executor))
               (is (eq tool-executor
                       (context-get context
                                    ailh-tools:+tool-executor-context-key+)))
               (is (eq tool-executor
                       (ailh-runtime:runtime-capability-resolve
                        capability-registry :tool-executor)))
               (is (eq security-manager
                       (tool-executor-security-manager tool-executor)))
               (is (eq execution-service
                       (tool-executor-execution-service tool-executor)))
               (is (eq :never (ailh-tools:tool-executor-approval-policy tool-executor)))
               (let ((polarity (ailh-tools:tool-executor-sandbox-policy tool-executor)))
                 (is (typep polarity 'ailh-tools:sandbox-policy))
                 (is (eq :workspace-write
                         (ailh-tools:sandbox-policy-mode polarity)))
                 (is (equal (list (namestring (truename workspace)))
                            (mapcar #'namestring
                                    (sandbox-policy-workspace-roots polarity))))
                 (is (equal (list (namestring (truename additional)))
                            (mapcar #'namestring
                                    (sandbox-policy-additional-roots polarity)))))
               (is (typep builtin-service 'ailh-builtins:builtin-tools-service))
               (is (eq builtin-service
                       (context-get context
                                    ailh-builtins:+builtin-tools-context-key+)))
               (is (string= (namestring (truename workspace))
                            (namestring
                             (truename
                              (ailh-builtins:builtin-tools-service-workspace-root
                               builtin-service)))))
               (is (ailh-builtins:builtin-tools-service-registered-p
                    builtin-service))
               (dolist (tool-id (builtin-tool-ids))
                 (is (not (null (tool-registry-find tools-registry tool-id))))
                 (is (not (null (tool-executor-find tool-executor tool-id))))
                 (is (not (null (tool-executor-find-permission
                                 tool-executor tool-id)))))
               (is (member :read (ailh-kernel:scope-keys root-scope :tool)
                           :test #'eq))
               (let ((health (ailh-boot:bootstrap-host-health host)))
                 (is (getf health :ok))
                 (dolist (plugin-health
                          (getf (getf health :kernel-health) :plugins))
                   (is (eq :healthy (getf plugin-health :health)))))
               (let ((entries (recording-diagnostics-entries sink)))
                 (dolist (service-id '(:tool-registry :tool-executor :builtin-tools))
                   (is (some (lambda (entry)
                               (let ((data (getf entry :data)))
                                 (or (eq service-id (getf data :service-id))
                                     (member service-id
                                             (getf data :service-ids)
                                             :test #'eq))))
                             entries))))
               ;; Scoped tool contributions apply and unwind through the plugin
               ;; registry, and execute through the guarded pipeline.
               (let* ((definition
                        (make-tool-definition
                         :id :ap404-echo
                         :description "AP4-04 scoped tool."
                         :output-type 'string))
                      (contributor
                        (make-ap404-tool-contributor-plugin
                         :ap404/tool-contributor definition))
                      (permission
                        (make-tool-permission :tool-id :ap404-echo
                                              :risk-level :low
                                              :requires-approval-p nil)))
                 (kernel-register-plugin kernel contributor)
                 (kernel-start-plugin kernel :ap404/tool-contributor)
                 (is (not (null (tool-registry-find tools-registry :ap404-echo))))
                 (tool-executor-register
                  tool-executor :ap404-echo
                  (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    "ap404-executed"))
                 (tool-executor-register-permission tool-executor permission)
                 (unwind-protect
                      (let ((result
                              (execute-tool-call
                               tool-executor
                               (make-tool-call :id "ap404-1"
                                               :name :ap404-echo
                                               :arguments nil)
                               (make-tool-execution-context
                                :context context
                                :definition
                                (tool-registry-find tools-registry :ap404-echo)
                                :permission permission))))
                        (is (string= "ap404-executed" result)))
                   (tool-executor-unregister tool-executor :ap404-echo)
                   (tool-executor-remove-permission tool-executor :ap404-echo))
                 (kernel-stop-plugin kernel :ap404/tool-contributor)
                 (is (null (tool-registry-find tools-registry :ap404-echo))))
               ;; Built-in plugin stop removes only its own registrations and
               ;; restart restores them.
               (kernel-stop-plugin kernel :core/builtin-tools)
               (is (null (ailh-kernel:service-registry-find
                          services :builtin-tools)))
               (is (not (context-has-p
                         context
                         ailh-builtins:+builtin-tools-context-key+)))
               (is (null (tool-registry-find tools-registry :read)))
               (is (null (tool-executor-find tool-executor :read)))
               (is (null (tool-executor-find-permission tool-executor :read)))
               (kernel-start-plugin kernel :core/builtin-tools)
               (is (not (null (ailh-kernel:service-registry-find
                               services :builtin-tools))))
               (is (not (null (tool-registry-find tools-registry :read))))
               (is (not (null (tool-executor-find tool-executor :read))))
               (is (not (null (tool-executor-find-permission
                               tool-executor :read))))
               ;; Runtime resolves the plugin registry/executor services.
               (let ((runtime-config
                       (make-runtime-config
                        :id "ap404-runtime"
                        :workspace-root (namestring workspace)
                        :workspace-directory (namestring workspace)
                        :additional-roots (list (namestring additional))
                        :bundles '()
                        :disabled-bundles '(:builtin-tools
                                            :workspace-instructions
                                            :orchestration
                                            :mcp :lsp))))
                 (setf runtime
                       (make-runtime :context context
                                     :config runtime-config
                                     :start-managers nil))
                 (is (eq tools-registry (runtime-tool-registry runtime)))
                 (is (eq tool-executor (runtime-tool-executor runtime)))
                 (runtime-close runtime)
                 (setf runtime nil))
               ;; Shutdown unregisters services, context bindings, capability
               ;; bridges, and detaches the registry root scope.
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (let ((services (ailh-kernel:kernel-service-registry
                                (ailh-boot:bootstrap-host-kernel
                                 (getf fixture :host)))))
                 (dolist (id '(:tool-registry :tool-executor :builtin-tools))
                   (is (null (ailh-kernel:service-registry-find services id)))
                   (is (null (ailh-runtime:runtime-capability-find
                              capability-registry id))))
                 (dolist (key (list ailh-tools:+tool-registry-context-key+
                                    ailh-tools:+tool-executor-context-key+
                                    ailh-builtins:+builtin-tools-context-key+))
                   (is (not (context-has-p context key))
                       "context key ~S must be removed after shutdown" key))
                 (is (null (tool-registry-scope tools-registry)))
                 (is (null (tool-registry-find tools-registry :read))))))
        (when runtime (ignore-errors (runtime-close runtime)))
        (ap404-shutdown-host host))))
  ;; Disabled built-in plugin preserves runtime bundle gating and lets a
  ;; runtime-enabled built-in-tools bundle register into plugin tool services.
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (ap404-write-profile
                     directory "ap404-tools-disabled.sexp" workspace
                     :bundles '(:core-tools)
                     :plugins "((:id :core/builtin-tools :plugin :core/builtin-tools :disabled t) (:id :core/tool-executor :plugin :core/tool-executor :config (:workspace-root \"PLACEHOLDER\")))"))
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"ap404-tools-disabled\" :workspace-root ~S :workspace-directory ~S :plugin-bundles (:core-tools) :plugins ((:id :core/builtin-tools :plugin :core/builtin-tools :disabled t) (:id :core/tool-executor :plugin :core/tool-executor :config (:workspace-root ~S))))~%"
               (namestring workspace) (namestring workspace) (namestring workspace)))
      (unwind-protect
           (let* ((fixture (ap404-build-host directory profile))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (is (not (member :core/builtin-tools
                              (getf report :loaded-plugin-ids)
                              :test #'eq)))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (tools-registry
                      (ailh-kernel:service-registry-resolve
                       services :tool-registry))
                    (tool-executor
                      (ailh-kernel:service-registry-resolve
                       services :tool-executor)))
               (is (null (tool-registry-ids tools-registry)))
               (setf runtime
                     (make-runtime
                      :context context
                      :start-managers nil
                      :config
                      (make-runtime-config
                       :id "ap404-gated"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)
                       :bundles '()
                       :disabled-bundles '(:builtin-tools
                                           :workspace-instructions
                                           :orchestration
                                           :mcp :lsp))))
               (is (null (tool-registry-ids tools-registry)))
               (runtime-close runtime)
               (setf runtime nil)
               (setf runtime
                     (make-runtime
                      :context context
                      :start-managers nil
                      :config
                      (make-runtime-config
                       :id "ap404-runtime-builtins"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)
                       :bundles '(:builtin-tools)
                       :disabled-bundles '(:workspace-instructions
                                           :orchestration
                                           :mcp :lsp))))
               (dolist (tool-id (builtin-tool-ids))
                 (is (not (null (tool-registry-find tools-registry tool-id))))
                 (is (not (null (tool-executor-find tool-executor tool-id)))))
               (runtime-close runtime)
               (setf runtime nil))
             (ailh-boot:bootstrap-shutdown host)
             (setf host nil))
        (when runtime (ignore-errors (runtime-close runtime)))
        (ap404-shutdown-host host)))))

(test mcp-lsp-plugins-tools-failure-isolation-and-cleanup
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (sample (merge-pathnames "sample.lsp" workspace))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (m17-write-file sample "(defun main () 1)\n")
      (setf profile
            (ap404-write-profile
             directory "ap404-integrations.sexp" workspace
             :bundles '(:core-tools)
             :plugins
             (format nil "((:id :core/builtin-tools :plugin :core/builtin-tools :disabled t) (:id :core/tool-executor :plugin :core/tool-executor :config (:workspace-root ~S :approval-policy :never :sandbox-mode :workspace-write)))"
                     (namestring workspace))))
      (unwind-protect
           (let* ((fixture (ap404-build-host directory profile))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t))
                  (prompt-registry nil)
                  (mcp-config (m17-mcp-config
                               :id "ap404"
                               :allow-tools '("echo" "add" "write")
                               :deny-tools '("write")))
                  (lsp-config (m17-lsp-config workspace :id "ap404lsp")))
             (is (getf report :ok))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (root-scope (kernel-root-scope kernel))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (tools-registry
                      (ailh-kernel:service-registry-resolve
                       services :tool-registry))
                    (tool-executor
                      (ailh-kernel:service-registry-resolve
                       services :tool-executor)))
               (setf prompt-registry (make-prompt-section-registry))
               (prompt-registry-attach-scope prompt-registry root-scope)
               ;; MCP plugin lifecycle, filter, instructions, execution, stop,
               ;; and restart.
               (let ((mcp-plugin
                       (ailh-integrations:make-mcp-core-plugin
                        :servers (list mcp-config)
                        :prompt-registry prompt-registry)))
                 (kernel-register-plugin kernel mcp-plugin)
                 (kernel-start-plugin kernel :core/mcp)
                 (let ((manager
                         (ailh-kernel:service-registry-resolve
                          services :mcp-manager)))
                   (is (typep manager 'ailh-integrations:mcp-manager))
                   (is (eq manager
                           (context-get
                            context
                            ailh-integrations:+mcp-manager-context-key+)))
                   (is (ailh-integrations:mcp-manager-matches-configs-p
                        manager (list mcp-config)))
                   (is (not (null (tool-registry-find
                                   tools-registry :MCP__AP404__ECHO))))
                   (is (null (tool-registry-find
                              tools-registry :MCP__AP404__WRITE)))
                   (is (member :MCP__AP404__ECHO
                               (ailh-kernel:scope-keys root-scope :tool)
                               :test #'eq))
                   (is (not (null (prompt-registry-find
                                   prompt-registry :MCP-INSTRUCTIONS-AP404))))
                   (let* ((definition
                            (tool-registry-find
                             tools-registry :MCP__AP404__ECHO))
                          (permission
                            (tool-executor-find-permission
                             tool-executor :MCP__AP404__ECHO))
                          (result
                            (execute-tool-call
                             tool-executor
                             (make-tool-call
                              :id "ap404-mcp-echo"
                              :name :MCP__AP404__ECHO
                              :arguments (list :text "pipeline"))
                             (make-tool-execution-context
                              :context context
                              :definition definition
                              :permission permission))))
                     (is (string= "echo: pipeline" result)))
                   (is (eq :healthy (plugin-health mcp-plugin context)))
                   (kernel-stop-plugin kernel :core/mcp)
                   (is (null (ailh-kernel:service-registry-find
                              services :mcp-manager)))
                   (is (not (context-has-p
                             context
                             ailh-integrations:+mcp-manager-context-key+)))
                   (is (null (tool-registry-find
                              tools-registry :MCP__AP404__ECHO)))
                   (is (null (tool-executor-find
                              tool-executor :MCP__AP404__ECHO)))
                   (is (null (tool-executor-find-permission
                              tool-executor :MCP__AP404__ECHO)))
                   (is (null (prompt-registry-find
                              prompt-registry :MCP-INSTRUCTIONS-AP404)))
                   (is (not (member :MCP__AP404__ECHO
                                    (ailh-kernel:scope-keys root-scope :tool)
                                    :test #'eq)))
                   (kernel-start-plugin kernel :core/mcp)
                   (is (not (null (ailh-kernel:service-registry-find
                                   services :mcp-manager))))
                   (is (not (null (tool-registry-find
                                   tools-registry :MCP__AP404__ECHO))))
                   (kernel-stop-plugin kernel :core/mcp)
                   (is (null (tool-registry-find
                              tools-registry :MCP__AP404__ECHO)))
                   (kernel-unload-plugin kernel :core/mcp)))
               ;; Failed servers stay isolated while good servers remain usable.
               (let* ((good-config (m17-mcp-config
                                    :id "ap404good"
                                    :allow-tools '("echo")))
                      (bad-config (m17-mcp-config
                                   :id "ap404bad"
                                   :behavior "malformed_tools"))
                      (failing-plugin
                        (ailh-integrations:make-mcp-core-plugin
                         :servers (list good-config bad-config)
                         :prompt-registry prompt-registry)))
                 (kernel-register-plugin kernel failing-plugin)
                 (kernel-start-plugin kernel :core/mcp)
                 (let* ((manager
                          (ailh-kernel:service-registry-resolve
                           services :mcp-manager))
                        (diagnostics (mcp-manager-diagnostics manager))
                        (good (find "ap404good" diagnostics
                                    :key (lambda (entry) (getf entry :id))
                                    :test #'string=))
                        (bad (find "ap404bad" diagnostics
                                   :key (lambda (entry) (getf entry :id))
                                   :test #'string=)))
                   (is (eq :ready (getf good :status)))
                   (is (getf good :ready-p))
                   (is (eq :error (getf bad :status)))
                   (is (not (null (getf bad :last-error))))
                   (is (not (null (tool-registry-find
                                   tools-registry :MCP__AP404GOOD__ECHO))))
                   (is (eq :degraded (plugin-health failing-plugin context))))
                 (kernel-stop-plugin kernel :core/mcp)
                 (is (null (ailh-kernel:service-registry-find
                            services :mcp-manager)))
                 (kernel-unload-plugin kernel :core/mcp))
               ;; LSP plugin lifecycle and guarded tools.
               (let ((lsp-plugin
                       (ailh-integrations:make-lsp-core-plugin
                        :servers (list lsp-config))))
                 (kernel-register-plugin kernel lsp-plugin)
                 (kernel-start-plugin kernel :core/lsp)
                 (let ((manager
                         (ailh-kernel:service-registry-resolve
                          services :lsp-manager)))
                   (is (typep manager 'ailh-integrations:lsp-manager))
                   (is (eq manager
                           (context-get
                            context
                            ailh-integrations:+lsp-manager-context-key+)))
                   (is (ailh-integrations:lsp-manager-matches-configs-p
                        manager (list lsp-config)))
                   (dolist (tool-id '(:LSP_DEFINITION :LSP_REFERENCES
                                      :LSP_DOCUMENT_SYMBOLS
                                      :LSP_WORKSPACE_SYMBOLS :LSP_DIAGNOSTICS
                                      :LSP_APPLY_FORMAT :LSP_APPLY_RENAME))
                     (is (not (null (tool-registry-find
                                     tools-registry tool-id))))
                     (is (not (null (tool-executor-find
                                     tool-executor tool-id))))
                     (is (not (null (tool-executor-find-permission
                                     tool-executor tool-id)))))
                   (let ((write-permission
                           (tool-executor-find-permission
                            tool-executor :LSP_APPLY_FORMAT))
                         (read-permission
                           (tool-executor-find-permission
                            tool-executor :LSP_DEFINITION)))
                     (is (not (null (tool-permission-requires-approval-p
                                     write-permission))))
                     (is (null (tool-permission-requires-approval-p
                                read-permission))))
                   (let* ((definition
                            (tool-registry-find
                             tools-registry :LSP_DEFINITION))
                          (permission
                            (tool-executor-find-permission
                             tool-executor :LSP_DEFINITION))
                          (result
                            (execute-tool-call
                             tool-executor
                             (make-tool-call
                              :id "ap404-lsp-def"
                              :name :LSP_DEFINITION
                              :arguments
                              (list :server_id "ap404lsp"
                                    :path (namestring sample)
                                    :line 0 :character 0))
                             (make-tool-execution-context
                              :context context
                              :definition definition
                              :permission permission))))
                     (is (stringp result))
                     (is (search "locations" result)))
                   ;; Runtime reuses matching plugin managers and respects
                   ;; bundle gating.
                   (let ((runtime-mcp-plugin
                           (ailh-integrations:make-mcp-core-plugin
                            :servers (list mcp-config)
                            :prompt-registry prompt-registry)))
                     (kernel-register-plugin kernel runtime-mcp-plugin)
                     (kernel-start-plugin kernel :core/mcp))
                   (let ((mcp-manager
                           (ailh-kernel:service-registry-resolve
                            services :mcp-manager)))
                     (setf runtime
                           (make-runtime
                            :context context
                            :start-managers nil
                            :config
                            (make-runtime-config
                             :id "ap404-integrations-runtime"
                             :workspace-root (namestring workspace)
                             :workspace-directory (namestring workspace)
                             :bundles '(:mcp :lsp)
                             :mcp-servers (list mcp-config)
                             :lsp-servers (list lsp-config))))
                     (is (eq mcp-manager (runtime-mcp-manager runtime)))
                     (is (eq manager (runtime-lsp-manager runtime)))
                     (runtime-close runtime)
                     (setf runtime nil))
                   (kernel-stop-plugin kernel :core/mcp)
                   (kernel-stop-plugin kernel :core/lsp)
                   (is (null (ailh-kernel:service-registry-find
                              services :mcp-manager)))
                   (is (null (ailh-kernel:service-registry-find
                              services :lsp-manager)))
                   (is (null (tool-registry-find
                              tools-registry :MCP__AP404__ECHO)))
                   (is (null (tool-registry-find
                              tools-registry :LSP_DEFINITION)))
                   (is (not (context-has-p
                             context
                             ailh-integrations:+mcp-manager-context-key+)))
                   (is (not (context-has-p
                             context
                             ailh-integrations:+lsp-manager-context-key+)))))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)))
        (when runtime (ignore-errors (runtime-close runtime)))
        (ap404-shutdown-host host)))))
