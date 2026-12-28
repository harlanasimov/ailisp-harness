(in-package #:ailh-tests)

(defun m19-repo-root ()
  (asdf:system-source-directory "ailh"))

(defun m19-mock-script ()
  (namestring (merge-pathnames "t/support/mock-integration-server.lisp"
                               (m19-repo-root))))

(defun test-sbcl-command ()
  "Return the absolute SBCL executable path used by subprocess tests."
  (flet ((probe (candidate)
           (let ((pathname (and candidate (probe-file candidate))))
             (and pathname (namestring (truename pathname))))))
    (or (probe (sb-ext:posix-getenv "SBCL"))
        #+sbcl (probe sb-ext:*runtime-pathname*)
        (probe (first sb-ext:*posix-argv*))
        (error "SBCL executable not found."))))

(defun m19-sbcl-command ()
  (test-sbcl-command))

(defun m19-environment (&key (mode "mcp") (behavior ""))
  (append (list (cons :lang "C")
                (cons :mock_mode mode)
                (cons :mock_behavior behavior)
                (cons :path "/usr/bin:/bin"))
          (let ((home (sb-ext:posix-getenv "HOME")))
            (when home (list (cons :home home))))
          (let ((sbcl-home (sb-ext:posix-getenv "SBCL_HOME")))
            (when sbcl-home (list (cons :sbcl_home sbcl-home))))))

(defun m19-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string text stream))
  path)

(defun m19-cli-run (arguments &key input profile)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (ailh-cli:run-cli
                 arguments
                 :input (or input (make-string-input-stream ""))
                 :output output
                 :error-output error-output
                 :profile profile)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun canonical-test-profile-plist (plist)
  "Return PLIST adapted to canonical RFC-0005 profile sections for test fixtures.

Flat runtime/profile keys are moved into :CONFIGURATION, legacy :PLUGIN-BUNDLES
becomes :BUNDLES, and :TRUSTED-PLUGINS moves into :GOVERNANCE. Unknown keys are
left intact so rejection tests remain meaningful."
  (let ((result '())
        (configuration '()))
    (loop for tail on plist by #'cddr
          for key = (first tail)
          for value = (second tail)
          do (cond
               ((eq key :plugin-bundles)
                (setf result (append result (list :bundles value))))
               ((eq key :disabled-plugin-bundles)
                ;; Legacy disabled-bundle list has no canonical profile field.
                nil)
               ((eq key :trusted-plugins)
                (let ((governance (copy-list (getf result :governance))))
                  (setf (getf governance :trusted-plugins) value
                        (getf result :governance) governance)))
               ((eq key :config)
                (setf configuration
                      (append configuration (copy-tree value))))
               ((and (member key ailh-services:+profile-keys+ :test #'eq)
                     (not (member key '(:plugins :extends :patches :composition
                                         :governance :configuration :metadata
                                         :environment-compatibility)
                                  :test #'eq)))
                (setf configuration
                      (append configuration (list key value))))
               (t
                (setf result (append result (list key value))))))
    (when configuration
      (let ((existing (getf result :configuration)))
        (if (loop for tail on result by #'cddr
                  thereis (eq (first tail) :configuration))
            (setf (getf result :configuration)
                  (append (copy-tree existing) configuration))
            (setf result (append result (list :configuration configuration))))))
    result))

(defun m19-write-profile (pathname plist)
  (setf plist (canonical-test-profile-plist plist))
  (with-open-file (stream pathname :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*package* (find-package '#:keyword)))
        (prin1 plist stream)
        (terpri stream))))
  pathname)

(defun m19-mcp-config-plist (&key (id "mock") (behavior "") (timeout 5)
                                  (allow-tools '("echo" "add"))
                                  (deny-tools '("write"))
                                  (loading-policy :eager))
  (list :id id
        :transport :stdio
        :command (m19-sbcl-command)
        :arguments (list "--script" (m19-mock-script))
        :environment (m19-environment :mode "mcp" :behavior behavior)
        :working-directory (namestring (m19-repo-root))
        :timeout timeout
        :allow-tools allow-tools
        :deny-tools deny-tools
        :tool-loading-policy loading-policy))

(defun m19-lsp-config-plist (&key (id "mocklsp") workspace (behavior "") (timeout 5))
  (list :id id
        :command (m19-sbcl-command)
        :arguments (list "--script" (m19-mock-script))
        :environment (m19-environment :mode "lsp" :behavior behavior)
        :working-directory (namestring (m19-repo-root))
        :workspace-roots (list (namestring workspace))
        :timeout timeout))

(defun m19-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    context))

(defun m19-tool-call-response (calls)
  (list :content "" :tool-calls calls))

;;; Explicit runtime test service registry fixture

(defun install-test-providers (context providers)
  "Register PROVIDERS into CONTEXT's effective provider registry.

Uses the bound service registry registry when one exists so tests exercise the
authoritative service path while still preserving standalone compatibility
contexts."
  (check-type context context)
  (let ((registry (handler-case (context-provider-registry context)
                    (provider-registry-missing () nil))))
    (if registry
        (progn
          (dolist (provider providers)
            (provider-registry-register registry provider :replace t))
          registry)
        (install-provider-registry
         context
         (make-provider-registry :providers providers)))))

(defun make-test-runtime-services
    (context config
     &key
       (services '(:builtin-tools :workspace-instructions :orchestration))
       (start-managers t)
       (context-controller nil context-controller-supplied-p)
       (agent-loop nil agent-loop-supplied-p)
       (agent-registry nil agent-registry-supplied-p)
       mcp-servers lsp-servers
       web-config web-transport web-search-function
       context-budget compaction-policy spill-policy
       approval-hook question-hook
       security-manager execution-service execution
       attachment-store run-manager persistence-service
       prompt-registry tool-registry model-gateway skill-catalog
       browser-adapter computer-use-adapter
       mcp-http-transport mcp-sampling-handler
       mcp-sampling-provider mcp-sampling-model
       skill-directories workflow-directories
       artifact-directory)
  "Build an explicit in-memory kernel service registry for runtime tests.

CONTEXT and CONFIG match the production MAKE-RUNTIME arguments. SERVICES
selects the fixture capabilities: :BUILTIN-TOOLS, :WORKSPACE-INSTRUCTIONS,
and :ORCHESTRATION. A CONTEXT-CONTROLLER service is created by default from the
fixture budget/policy/content services; pass :CONTEXT-CONTROLLER NIL to omit it
or supply a custom controller. An AGENT-LOOP service is created by default from
a context-installed loop or a default loop; pass :AGENT-LOOP NIL to omit it or
supply a custom loop. MCP/LSP managers are created only when MCP-SERVERS or
LSP-SERVERS are supplied."
  (check-type context context)
  (check-type config ailh-services:runtime-configuration)
  (let* ((builtin-tools-p (not (null (member :builtin-tools services :test #'eq))))
         (workspace-instructions-p
           (not (null (member :workspace-instructions services :test #'eq))))
         (orchestration-p
           (not (null (member :orchestration services :test #'eq))))
         (artifact-directory (or artifact-directory
                                 (runtime-config-artifact-directory config)))
         (prompt-registry (or prompt-registry (make-prompt-section-registry)))
         (instruction-loader
           (when (and workspace-instructions-p
                      (runtime-config-instruction-filenames config))
             (make-workspace-instruction-loader
              :root (runtime-config-workspace-root config)
              :directory (runtime-config-workspace-directory config)
              :filenames (copy-list
                          (runtime-config-instruction-filenames config))
              :max-file-bytes
              (runtime-config-instruction-max-file-bytes config)
              :max-total-bytes
              (runtime-config-instruction-max-total-bytes config)
              :role :developer)))
         (content-store
           (if artifact-directory
               (make-file-content-store
                :directory (if (pathnamep artifact-directory)
                               artifact-directory
                               (uiop:ensure-directory-pathname artifact-directory)))
               (make-memory-content-store)))
         (attachment-store
           (or attachment-store
               (make-attachment-store
                :directory (runtime-config-attachment-directory config)
                :max-files (runtime-config-attachment-max-files config)
                :max-image-bytes (runtime-config-attachment-max-image-bytes config)
                :max-file-bytes (runtime-config-attachment-max-file-bytes config)
                :max-total-bytes (runtime-config-attachment-max-total-bytes config))))
         (execution-service execution-service)
         (effective-execution-security-manager
           (or security-manager
               (and execution-service
                    (execution-service-security-manager execution-service))
               (default-security-manager)))
         (execution
           (or execution
               (make-advanced-execution
                :workspace-root (runtime-config-workspace-root config)
                :workspace-directory (runtime-config-workspace-directory config)
                :terminal-config (runtime-config-terminal config)
                :run-code-config (runtime-config-run-code config)
                :worktree-config (runtime-config-worktrees config)
                :browser-adapter browser-adapter
                :computer-use-adapter computer-use-adapter
                :execution-service execution-service
                :security-manager effective-execution-security-manager)))
         (execution-service
           (or execution-service
               (advanced-execution-execution-service execution)))
         (security-manager
           (or security-manager
               (advanced-execution-security-manager execution)
               effective-execution-security-manager))
         (budget-registry
           (make-context-budget-registry
            :default-budget
            (or context-budget
                (make-context-budget
                 :context-window 32768
                 :output-reserve 0
                 :pressure-threshold 0.75
                 :critical-threshold 0.9))))
         (compaction-policy
           (or compaction-policy
               (make-compaction-policy
                :keep-recent-turns 1
                :keep-recent-events 4
                :prune-tool-results-p t
                :keep-recent-tool-results 2
                :max-summary-chars 4000)))
         (spill-policy
           (or spill-policy
               (make-spill-policy
                :max-inline-bytes 2048
                :preview-bytes 256
                :enabled-p t)))
         (effective-context-controller
           (if context-controller-supplied-p
               context-controller
               (make-context-governor
                :token-meter
                (make-token-meter
                 :model "default"
                 :budget (context-budget-registry-default budget-registry))
                :compaction-policy compaction-policy
                :spill-policy spill-policy
                :content-store content-store)))
         (effective-agent-loop
           (if agent-loop-supplied-p
               agent-loop
               (let ((existing (context-resolve-service context :agent-loop)))
                 (if (typep existing 'ailh-agent-runtime:agent-loop)
                     existing
                     (ailh-agent-runtime:make-default-agent-loop)))))
         (effective-agent-registry
           (if agent-registry-supplied-p
               agent-registry
               (let ((existing
                       (context-resolve-service context :agent-registry)))
                 (if (typep existing 'ailh-agent-runtime:agent-registry)
                     existing
                     (ailh-agent-runtime:make-agent-registry)))))
         (tool-registry (or tool-registry (make-tool-registry)))
         (tool-executor
           (make-tool-executor
            :approval-hook approval-hook
            :question-hook question-hook
            :approval-policy (runtime-config-approval-policy config)
            :security-manager security-manager
            :execution-service execution-service
            :sandbox-policy
            (make-sandbox-policy
             :mode (runtime-config-sandbox-mode config)
             :workspace-roots (list (runtime-config-workspace-root config))
             :additional-roots
             (copy-list (runtime-config-additional-roots config))
             :allow-network-p (runtime-config-allow-network-p config))))
         (effective-web-config (or web-config (make-web-config)))
         (builtin-service nil)
         (model-gateway (or model-gateway
                            (make-model-gateway
                             :name "runtime-model-gateway"
                             :context context)))
         (provider-registry
           (or (context-resolve-service context :provider-registry)
               (ailh-llm::model-gateway-provider-registry model-gateway)
               (make-provider-registry)))
         (skill-registry (and skill-catalog (skill-catalog-registry skill-catalog)))
         (run-manager
           (or run-manager
               (let ((existing (context-resolve-service context :run-manager)))
                 (and (typep existing 'ailh-agent-runtime:run-manager)
                      existing))
               (make-run-manager
                :registry (and (typep effective-agent-registry
                                      'ailh-agent-runtime:agent-registry)
                               effective-agent-registry)
                :agent-loop (and (typep effective-agent-loop
                                        'ailh-agent-runtime:agent-loop)
                                 effective-agent-loop)
                :runtime-id (runtime-config-id config)
                :persistence-service persistence-service)))
         (skill-layers
           (let ((layers (ailh-services:runtime-plugin-skill-layers config)))
             (loop for directory in skill-directories
                   for index from 0
                   for path = (if (pathnamep directory)
                                  (uiop:ensure-directory-pathname directory)
                                  (uiop:ensure-directory-pathname directory))
                   when (uiop:directory-exists-p path)
                     do (setf layers
                              (append layers
                                      (list (make-skill-layer
                                             :name (if (zerop index)
                                                       :profile
                                                       (intern (format nil "PROFILE-~D"
                                                                       (1+ index))
                                                               :keyword))
                                             :directory path
                                             :priority (+ 40 index))))))
             layers))
         (skill-catalog
           (or skill-catalog
               (when orchestration-p
                 (ailh-skills:context-skill-catalog context))
               (when orchestration-p
                 (make-skill-catalog :layers skill-layers))))
         (workflow-registry
           (or (when orchestration-p
                 (let ((existing (context-resolve-service context :workflow-registry)))
                   (and (typep existing 'ailh-workflow:workflow-registry) existing)))
               (when orchestration-p
                 (ailh-orchestration-runtime-protocol:load-workflow-registry
                  (append (ailh-services:runtime-plugin-workflow-directories config)
                          (loop for directory in workflow-directories
                                for path = (if (pathnamep directory)
                                               (uiop:ensure-directory-pathname directory)
                                               (uiop:ensure-directory-pathname directory))
                                when (uiop:directory-exists-p path)
                                  collect path))))))
         (subagent-manager
           (or (when orchestration-p
                 (let ((existing (context-resolve-service context :subagent-manager)))
                   (and (typep existing 'ailh-orchestration:subagent-manager)
                        existing)))
               (when orchestration-p
                 (make-subagent-manager
                  :backend
                  (let ((directory
                          (ailh-services:runtime-config-subagent-session-directory
                           config)))
                    (if directory
                        (make-file-session-backend :directory directory)
                        (make-memory-session-backend)))
                  :max-active-subagents
                  (runtime-config-subagent-max-active config)
                  :max-depth (runtime-config-subagent-max-depth config)))))
         (orchestration-runtime
           (when orchestration-p
             (or (ailh-orchestration-runtime-protocol:context-orchestration-runtime context)
                 (ailh-orchestration-runtime-protocol:make-orchestration-runtime
                  :context context
                  :tool-registry tool-registry
                  :tool-executor tool-executor
                  :skill-catalog skill-catalog
                  :workflow-registry workflow-registry
                  :subagent-manager subagent-manager))))
         (mcp-manager
           (or (when mcp-servers
                 (let ((existing (context-resolve-service context :mcp-manager)))
                   (and (typep existing 'ailh-integrations:mcp-manager)
                        (or (null mcp-servers)
                            (ailh-integrations:mcp-manager-matches-configs-p
                             existing mcp-servers))
                        existing)))
               (when mcp-servers
                 (let ((manager (make-mcp-manager
                                 :servers mcp-servers
                                 :http-transport mcp-http-transport
                                 :prompt-registry prompt-registry
                                 :sampling-handler
                                 (or mcp-sampling-handler
                                     (ailh-services:make-runtime-mcp-sampling-handler
                                      context
                                      :provider-id mcp-sampling-provider
                                      :model mcp-sampling-model)))))
                   (when start-managers
                     (mcp-manager-start manager
                                        :registry tool-registry
                                        :executor tool-executor))
                   manager))))
         (lsp-manager
           (or (when lsp-servers
                 (let ((existing (context-resolve-service context :lsp-manager)))
                   (and (typep existing 'ailh-integrations:lsp-manager)
                        (or (null lsp-servers)
                            (ailh-integrations:lsp-manager-matches-configs-p
                             existing lsp-servers))
                        existing)))
               (when lsp-servers
                 (let ((manager (make-lsp-manager :servers lsp-servers)))
                   (when start-managers
                     (lsp-manager-start manager
                                        :registry tool-registry
                                        :executor tool-executor))
                   manager))))
         (bound-registry (context-service-registry context))
         (registry (if (and bound-registry
                            (null (service-registry-ids bound-registry)))
                       bound-registry
                       (make-service-registry))))
    (when orchestration-runtime
      (ailh-orchestration-runtime-protocol:orchestration-register-tools
       orchestration-runtime tool-registry tool-executor))
    (when builtin-tools-p
      (register-builtin-tools
       tool-registry tool-executor
       :workspace-root (runtime-config-workspace-root config)
       :workspace-directory (runtime-config-workspace-directory config)
       :additional-roots (runtime-config-additional-roots config)
       :content-store content-store
       :attachment-store attachment-store
       :execution-runtime execution
       :web-config effective-web-config
       :web-transport web-transport
       :web-search-function web-search-function)
      (setf builtin-service
            (make-builtin-tools-service
             :workspace-root (runtime-config-workspace-root config)
             :workspace-directory (runtime-config-workspace-directory config)
             :additional-roots (runtime-config-additional-roots config)
             :content-store content-store
             :attachment-store attachment-store
             :execution-runtime execution
             :web-config effective-web-config
             :web-search-function-p (not (null web-search-function))
             :tool-ids (builtin-tool-ids)
             :registered-p t)))
    (flet ((register (id value)
             (service-registry-register registry id :value value)))
      (register :prompt-registry prompt-registry)
      (when instruction-loader
        (register :workspace-instructions instruction-loader))
      (register :content-store content-store)
      (register :attachment-store attachment-store)
      (register :security-manager security-manager)
      (register :execution-service execution-service)
      (register :execution execution)
      (register :context-budgets budget-registry)
      (register :context-compaction compaction-policy)
      (register :context-spill spill-policy)
      (when effective-context-controller
        (register :context-controller effective-context-controller))
      (register :tool-registry tool-registry)
      (register :tool-executor tool-executor)
      (when builtin-service (register :builtin-tools builtin-service))
      (when orchestration-runtime
        (register :orchestration-runtime orchestration-runtime))
      (when mcp-manager (register :mcp-manager mcp-manager))
      (when lsp-manager (register :lsp-manager lsp-manager))
      (register :provider-registry provider-registry)
      (register :model-gateway model-gateway)
      (when skill-registry
        (register :skill-registry skill-registry))
      (when skill-catalog
        (register :skill-catalog skill-catalog))
      (when effective-agent-registry
        (register :agent-registry effective-agent-registry))
      (register :run-manager run-manager)
      (when effective-agent-loop
        (register :agent-loop effective-agent-loop)))
    (let ((existing-kernel (context-kernel context)))
      (when existing-kernel
        (ensure-model-effect-handlers-for-kernel existing-kernel
                                                 :owner :core/model-gateway)))
    (context-bind-service-registry context registry)
    (let ((kernel (make-kernel :context context)))
      (ensure-model-effect-handlers-for-kernel kernel :owner :core/model-gateway))
    registry))


(defun context-service-present-p (context service-id)
  "Return true when SERVICE-ID resolves through CONTEXT's bound service registry."
  (nth-value 1 (context-resolve-service context service-id)))
