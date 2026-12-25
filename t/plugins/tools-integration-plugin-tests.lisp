(in-package #:ailh-tests)

(in-suite :ailh-tools-integration-plugins)

(defun scoped-write-profile (directory name workspace &key (bundles '(:core-tools))
                                                       (plugins "()"))
  (let ((path (merge-pathnames name directory)))
    (m24-write-file
     path
     (format nil "(:id ~S :workspace-root ~S :workspace-directory ~S :plugin-bundles ~S :plugins ~A)~%"
             name (namestring workspace) (namestring workspace) bundles plugins))
    path))

(defun scoped-build-host (directory profile)
  (let* ((resolved
           (ailh-boot:compose-bootstrap-profile
            :profile-path profile
            :base-directory directory
            :schema-domain :profile))
         (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
         (context (make-context))
         (sink (make-recording-diagnostics)))
    (context-set context +diagnostics-context-key+ sink)
    (list :resolved resolved
          :tree tree
          :context context
          :sink sink
          :host (ailh-boot:make-bootstrap-host
                 :context context
                 :profile-plugin-tree tree))))

(defun scoped-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defclass scoped-tool-contributor-plugin (plugin)
  ((definition :initarg :definition :reader scoped-tool-contributor-definition))
  (:documentation "Test plugin contributing one tool definition to the kernel root scope."))

(defun make-scoped-tool-contributor-plugin (plugin-id definition)
  (make-instance 'scoped-tool-contributor-plugin
                 :id plugin-id
                 :name "Scoped tool contributor"
                 :version "1.0.0"
                 :runtime-min-version ailh-kernel:+ailisp-harness-version+
                 :manifest-version 1
                 :definition definition))

(defmethod plugin-start ((plugin scoped-tool-contributor-plugin) context)
  (declare (ignore context))
  (let ((definition (scoped-tool-contributor-definition plugin)))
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
         (tool-approval-provider
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :provider/tool-approval-provider))
         (question-provider
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :provider/question-provider))
         (builtins
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/builtin-tools))
         (mcp (ailh-boot:core-plugin-catalog-find-descriptor catalog :core/mcp))
         (lsp (ailh-boot:core-plugin-catalog-find-descriptor catalog :core/lsp)))
    (is (= 48 (length descriptor-ids)))
    (dolist (id '(:core/tool-registry :core/tool-executor
                  :provider/tool-approval-provider
                  :provider/question-provider
                  :core/builtin-tools :core/mcp :core/lsp))
      (is (member id descriptor-ids :test #'eq)))
    (is (= 13 (length (getf tools :plugin-ids))))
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
                 (:id :security-pipeline :contract-version "1.0")
                 (:id :execution-service :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-service-injections
                tool-executor)))
    (is (equal '((:id :tool-approval-provider :contract-version "1.0")
                 (:id :question-provider :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-optional-service-injections
                tool-executor)))
    (is (string= "ailh-tools"
                 (ailh-kernel:plugin-descriptor-system
                  tool-approval-provider)))
    (is (string= "AILH-TOOLS:MAKE-TOOL-APPROVAL-PROVIDER-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory
                  tool-approval-provider)))
    (is (equal '((:id :tool-approval-provider :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts
                tool-approval-provider)))
    (is (string= "ailh-tools"
                 (ailh-kernel:plugin-descriptor-system question-provider)))
    (is (string= "AILH-TOOLS:MAKE-QUESTION-PROVIDER-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory question-provider)))
    (is (equal '((:id :question-provider :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts
                question-provider)))
    (is (string= "ailh-builtins"
                 (ailh-kernel:plugin-descriptor-system builtins)))
    (is (string= "AILH-BUILTINS:MAKE-BUILTIN-TOOLS-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory builtins)))
    (is (equal '((:id :builtin-tools :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts builtins)))
    (is (equal '((:id :tool-registry :contract-version "1.0")
                 (:id :tool-executor :contract-version "1.0")
                 (:id :content-store :contract-version "1.0")
                 (:id :attachment-store :contract-version "1.0"))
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
    (is (typep (ailh-tools:make-tool-approval-provider-plugin)
               'ailh-tools:tool-approval-provider-plugin))
    (is (typep (ailh-tools:make-question-provider-plugin)
               'ailh-tools:question-provider-plugin))
    (is (typep (ailh-builtins:make-builtin-tools-core-plugin)
               'ailh-builtins:builtin-tools-core-plugin))
    (is (typep (ailh-integrations:make-mcp-core-plugin)
               'ailh-integrations:mcp-core-plugin))
    (is (typep (ailh-integrations:make-lsp-core-plugin)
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

(test register-builtin-tools-requires-explicit-stores
  (session-with-temp-dir (directory)
    (let ((workspace (merge-pathnames "workspace/" directory)))
      (ensure-directories-exist workspace)
      (let ((registry (make-tool-registry))
            (executor (make-standalone-tool-executor)))
        (signals ailh-builtins:builtin-tool-error
          (register-builtin-tools registry executor
                                  :workspace-root workspace
                                  :workspace-directory workspace))
        (signals ailh-builtins:builtin-tool-error
          (register-builtin-tools registry executor
                                  :workspace-root workspace
                                  :workspace-directory workspace
                                  :content-store (make-memory-content-store)))
        (signals ailh-builtins:builtin-tool-error
          (register-builtin-tools registry executor
                                  :workspace-root workspace
                                  :workspace-directory workspace
                                  :attachment-store (make-attachment-store)))
        (register-builtin-tools registry executor
                                :workspace-root workspace
                                :workspace-directory workspace
                                :content-store (make-memory-content-store)
                                :attachment-store (make-attachment-store))
        (is (not (null (tool-registry-find registry :read))))
        (is (not (null (tool-executor-find executor :read))))))))

(test builtin-tools-plugin-disabled-store-service-fails-closed
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (scoped-write-profile
                     directory "builtin-missing-store.sexp" workspace
                     :bundles '(:core-base :core-tools)
                     :plugins
                     "((:id :core/content-store :plugin :core/content-store :disabled t))"))
           (host nil)
           (fails-fast-p nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((fixture (scoped-build-host directory profile))
                  (host (setf host (getf fixture :host))))
             (handler-case
                 (progn
                   (ailh-boot:bootstrap-activate-plugin-tree host :start t)
                   (fail "Expected built-in tools to fail without :content-store."))
               (ailh-boot:bootstrap-fail-fast-error (condition)
                 (setf fails-fast-p t)
                 (is (some (lambda (issue)
                             (and (eq :core/builtin-tools
                                      (getf issue :plugin-id))
                                  (eq :content-store
                                      (getf issue :service-id))))
                           (ailh-boot:bootstrap-fail-fast-error-issues
                            condition))))))
        (is (not (null fails-fast-p)))
        (scoped-shutdown-host host)))))

(test tools-builtins-plugins-services-scope-runtime-and-cleanup
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (additional (merge-pathnames "additional/" directory))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist additional)
      (m24-write-file (merge-pathnames "sample.txt" workspace) "scoped sample")
      (setf profile
            (scoped-write-profile
             directory "scoped-tools.sexp" workspace
             :bundles '(:core-base :core-tools)
             :plugins
             (format nil "((:id :core/tool-executor :plugin :core/tool-executor :config (:workspace-root ~S :additional-roots (~S) :approval-policy :never :sandbox-mode :workspace-write)) (:id :core/builtin-tools :plugin :core/builtin-tools :config (:workspace-root ~S :workspace-directory ~S :auto-register-p t)))"
                     (namestring workspace) (namestring additional)
                     (namestring workspace) (namestring workspace))))
      (unwind-protect
           (let* ((fixture (scoped-build-host directory profile))
                  (context (getf fixture :context))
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
                       (context-resolve-service context :tool-registry)))
               (is (typep tool-executor 'tool-executor))
               (is (eq tool-executor
                       (context-resolve-service context :tool-executor)))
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
                       (context-resolve-service context :builtin-tools)))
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
                         :id :scoped-echo
                         :description "Scoped tool."
                         :output-type 'string))
                      (contributor
                        (make-scoped-tool-contributor-plugin
                         :scoped/tool-contributor definition))
                      (permission
                        (make-tool-permission :tool-id :scoped-echo
                                              :risk-level :low
                                              :requires-approval-p nil)))
                 (kernel-register-plugin kernel contributor)
                 (kernel-start-plugin kernel :scoped/tool-contributor)
                 (is (not (null (tool-registry-find tools-registry :scoped-echo))))
                 (tool-executor-register
                  tool-executor :scoped-echo
                  (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    "scoped-executed"))
                 (tool-executor-register-permission tool-executor permission)
                 (unwind-protect
                      (let ((result
                              (execute-tool-call
                               tool-executor
                               (make-tool-call :id "scoped-1"
                                               :name :scoped-echo
                                               :arguments nil)
                               (make-tool-execution-context
                                :context context
                                :definition
                                (tool-registry-find tools-registry :scoped-echo)
                                :permission permission))))
                        (is (string= "scoped-executed" result)))
                   (tool-executor-unregister tool-executor :scoped-echo)
                   (tool-executor-remove-permission tool-executor :scoped-echo))
                 (kernel-stop-plugin kernel :scoped/tool-contributor)
                 (is (null (tool-registry-find tools-registry :scoped-echo))))
               ;; Built-in plugin stop removes only its own registrations and
               ;; restart restores them.
               (kernel-stop-plugin kernel :core/builtin-tools)
               (is (null (ailh-kernel:service-registry-find
                          services :builtin-tools)))
               (is (not (context-service-present-p context :builtin-tools)))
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
                        :id "scoped-runtime"
                        :workspace-root (namestring workspace)
                        :workspace-directory (namestring workspace)
                        :additional-roots (list (namestring additional)))))
                 (setf runtime
                       (make-runtime :context context
                                     :config runtime-config
                                     :service-registry services))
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
                   )
                 (dolist (id '(:tool-registry :tool-executor :builtin-tools))
                   (is (not (context-service-present-p context id))
                       "service ~S must not resolve after shutdown" id))
                 (is (null (tool-registry-scope tools-registry)))
                 (is (null (tool-registry-find tools-registry :read))))))
        (when runtime (ignore-errors (runtime-close runtime)))
        (scoped-shutdown-host host))))
  ;; Disabled built-in plugin preserves runtime bundle gating and lets a
  ;; runtime-enabled built-in-tools bundle register into plugin tool services.
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (scoped-write-profile
                     directory "scoped-tools-disabled.sexp" workspace
                     :bundles '(:core-tools)
                     :plugins "((:id :core/builtin-tools :plugin :core/builtin-tools :disabled t) (:id :core/tool-executor :plugin :core/tool-executor :config (:workspace-root \"PLACEHOLDER\")))"))
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"scoped-tools-disabled\" :workspace-root ~S :workspace-directory ~S :plugin-bundles (:core-base :core-tools) :plugins ((:id :core/builtin-tools :plugin :core/builtin-tools :disabled t) (:id :core/tool-executor :plugin :core/tool-executor :config (:workspace-root ~S))))~%"
               (namestring workspace) (namestring workspace) (namestring workspace)))
      (unwind-protect
           (let* ((fixture (scoped-build-host directory profile))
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
                      :service-registry services
                      :config
                      (make-runtime-config
                       :id "scoped-gated"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace))))
               (is (null (tool-registry-ids tools-registry)))
               (runtime-close runtime)
               (setf runtime nil)
               ;; Plugin composition is authoritative: a disabled
               ;; :core/builtin-tools row does not register built-ins and
               ;; runtime configuration cannot re-enable them.
               (setf runtime
                     (make-runtime
                      :context context
                      :service-registry services
                      :config
                      (make-runtime-config
                       :id "scoped-runtime-builtins"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace))))
               (is (null (tool-registry-ids tools-registry)))
               (is (null (tool-executor-find tool-executor :read)))
               (runtime-close runtime)
               (setf runtime nil))
             (ailh-boot:bootstrap-shutdown host)
             (setf host nil))
        (when runtime (ignore-errors (runtime-close runtime)))
        (scoped-shutdown-host host)))))

(test builtin-tools-plugin-records-injected-web-search-function
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (scoped-write-profile
                     directory "scoped-injected-search.sexp" workspace
                     :bundles '(:core-base :core-tools)))
           (host nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (let* ((fixture (scoped-build-host directory profile))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel)))
               (kernel-stop-plugin kernel :core/builtin-tools)
               (kernel-unload-plugin kernel :core/builtin-tools)
               (let ((plugin
                       (ailh-builtins:make-builtin-tools-core-plugin
                        :web-search-function
                        (lambda (query limit)
                          (declare (ignore query limit))
                          nil))))
                 (kernel-register-plugin kernel plugin)
                 (kernel-start-plugin kernel :core/builtin-tools))
               (let ((service
                       (ailh-kernel:service-registry-resolve
                        services :builtin-tools)))
                 (is (typep service 'ailh-builtins:builtin-tools-service))
                 (is (ailh-builtins:builtin-tools-service-web-search-function-p
                      service)))))
        (scoped-shutdown-host host)))))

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
            (scoped-write-profile
             directory "scoped-integrations.sexp" workspace
             :bundles '(:core-base :core-tools)
             :plugins
             (format nil "((:id :core/builtin-tools :plugin :core/builtin-tools :disabled t) (:id :core/tool-executor :plugin :core/tool-executor :config (:workspace-root ~S :approval-policy :never :sandbox-mode :workspace-write)))"
                     (namestring workspace))))
      (unwind-protect
           (let* ((fixture (scoped-build-host directory profile))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t))
                  (prompt-registry nil)
                  (mcp-config (m17-mcp-config
                               :id "scoped"
                               :allow-tools '("echo" "add" "write")
                               :deny-tools '("write")))
                  (lsp-config (m17-lsp-config workspace :id "scopedlsp")))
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
                           (context-resolve-service context :mcp-manager)))
                   (is (ailh-integrations:mcp-manager-matches-configs-p
                        manager (list mcp-config)))
                   (is (not (null (tool-registry-find
                                   tools-registry :MCP__SCOPED__ECHO))))
                   (is (null (tool-registry-find
                              tools-registry :MCP__SCOPED__WRITE)))
                   (is (member :MCP__SCOPED__ECHO
                               (ailh-kernel:scope-keys root-scope :tool)
                               :test #'eq))
                   (is (not (null (prompt-registry-find
                                   prompt-registry :MCP-INSTRUCTIONS-SCOPED))))
                   (let* ((definition
                            (tool-registry-find
                             tools-registry :MCP__SCOPED__ECHO))
                          (permission
                            (tool-executor-find-permission
                             tool-executor :MCP__SCOPED__ECHO))
                          (result
                            (execute-tool-call
                             tool-executor
                             (make-tool-call
                              :id "scoped-mcp-echo"
                              :name :MCP__SCOPED__ECHO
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
                   (is (not (context-service-present-p context :mcp-manager)))
                   (is (null (tool-registry-find
                              tools-registry :MCP__SCOPED__ECHO)))
                   (is (null (tool-executor-find
                              tool-executor :MCP__SCOPED__ECHO)))
                   (is (null (tool-executor-find-permission
                              tool-executor :MCP__SCOPED__ECHO)))
                   (is (null (prompt-registry-find
                              prompt-registry :MCP-INSTRUCTIONS-SCOPED)))
                   (is (not (member :MCP__SCOPED__ECHO
                                    (ailh-kernel:scope-keys root-scope :tool)
                                    :test #'eq)))
                   (kernel-start-plugin kernel :core/mcp)
                   (is (not (null (ailh-kernel:service-registry-find
                                   services :mcp-manager))))
                   (is (not (null (tool-registry-find
                                   tools-registry :MCP__SCOPED__ECHO))))
                   (kernel-stop-plugin kernel :core/mcp)
                   (is (null (tool-registry-find
                              tools-registry :MCP__SCOPED__ECHO)))
                   (kernel-unload-plugin kernel :core/mcp)))
               ;; Failed servers stay isolated while good servers remain usable.
               (let* ((good-config (m17-mcp-config
                                    :id "scopedgood"
                                    :allow-tools '("echo")))
                      (bad-config (m17-mcp-config
                                   :id "scopedbad"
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
                        (good (find "scopedgood" diagnostics
                                    :key (lambda (entry) (getf entry :id))
                                    :test #'string=))
                        (bad (find "scopedbad" diagnostics
                                   :key (lambda (entry) (getf entry :id))
                                   :test #'string=)))
                   (is (eq :ready (getf good :status)))
                   (is (getf good :ready-p))
                   (is (eq :error (getf bad :status)))
                   (is (not (null (getf bad :last-error))))
                   (is (not (null (tool-registry-find
                                   tools-registry :MCP__SCOPEDGOOD__ECHO))))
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
                           (context-resolve-service context :lsp-manager)))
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
                              :id "scoped-lsp-def"
                              :name :LSP_DEFINITION
                              :arguments
                              (list :server_id "scopedlsp"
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
                            :service-registry services
                            :config
                            (make-runtime-config
                             :id "scoped-integrations-runtime"
                             :workspace-root (namestring workspace)
                             :workspace-directory (namestring workspace))))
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
                              tools-registry :MCP__SCOPED__ECHO)))
                   (is (null (tool-registry-find
                              tools-registry :LSP_DEFINITION)))
                   (is (not (context-service-present-p context :mcp-manager)))
                   (is (not (context-service-present-p context :lsp-manager)))))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)))
        (when runtime (ignore-errors (runtime-close runtime)))
        (scoped-shutdown-host host)))))


(test tool-interaction-provider-plugins-fail-closed-and-publish-services
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (approval-plugin (ailh-tools:make-tool-approval-provider-plugin))
         (question-plugin (ailh-tools:make-question-provider-plugin)))
    (ailh-kernel:kernel-start kernel)
    (dolist (plugin (list approval-plugin question-plugin))
      (ailh-kernel:kernel-register-plugin kernel plugin)
      (ailh-kernel:kernel-start-plugin kernel (plugin-id plugin)))
    (let ((approval
            (context-resolve-service context :tool-approval-provider))
          (question
            (context-resolve-service context :question-provider)))
      (is (typep approval 'approval-hook))
      (is (typep approval 'deny-all-approver))
      (is (typep question 'question-hook))
      (is (typep question 'fail-closed-question-provider))
      (multiple-value-bind (approved reason)
          (request-tool-approval approval nil)
        (is (null approved))
        (is (search "deny-all" (string-downcase reason))))
      (signals tool-question-error
        (request-user-question
         question
         (make-question-request :prompt "Question?" :arguments nil)))
      (is (eq :healthy (plugin-health approval-plugin context)))
      (is (eq :healthy (plugin-health question-plugin context))))
    (dolist (id '(:provider/tool-approval-provider
                  :provider/question-provider))
      (ailh-kernel:kernel-stop-plugin kernel id))
    (is (null (ailh-kernel:service-registry-find
               (ailh-kernel:kernel-service-registry kernel)
               :tool-approval-provider)))
    (is (null (ailh-kernel:service-registry-find
               (ailh-kernel:kernel-service-registry kernel)
               :question-provider)))
    (ailh-kernel:kernel-stop kernel))
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (approval-hook
           (make-function-approval-hook
            (lambda (request) (declare (ignore request)) t)))
         (question-hook
           (make-function-question-hook
            (lambda (request) (declare (ignore request)) "answer"))))
    (ailh-kernel:kernel-start kernel)
    (dolist (plugin
             (list
              (ailh-tools:make-tool-approval-provider-plugin
               :id :test/tool-approval-provider
               :provider approval-hook)
              (ailh-tools:make-question-provider-plugin
               :id :test/question-provider
               :provider question-hook)))
      (ailh-kernel:kernel-register-plugin kernel plugin)
      (ailh-kernel:kernel-start-plugin kernel (plugin-id plugin)))
    (is (eq approval-hook
            (context-resolve-service context :tool-approval-provider)))
    (is (eq question-hook
            (context-resolve-service context :question-provider)))
    (ailh-kernel:kernel-stop kernel)))
