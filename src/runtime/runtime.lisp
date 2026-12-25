(in-package #:ailh-runtime)

;;; Runtime assembly: tools, context governance, MCP/LSP managers, agent factory

(defparameter +runtime-context-key+ :ailh-runtime/runtime)
(defparameter +runtime-tool-registry-context-key+ :ailh-runtime/tool-registry)
(defparameter +runtime-tool-executor-context-key+ :ailh-runtime/tool-executor)

(defclass runtime ()
  ((config :initarg :config :reader runtime-config)
   (context :initarg :context :reader runtime-context)
   (prompt-registry :initarg :prompt-registry :reader runtime-prompt-registry)
   (workspace-instruction-loader :initarg :workspace-instruction-loader
                                 :initform nil
                                 :reader runtime-workspace-instruction-loader)
   (budget-registry :initarg :budget-registry :reader runtime-budget-registry)
   (compaction-policy :initarg :compaction-policy
                      :reader runtime-compaction-policy)
   (spill-policy :initarg :spill-policy :reader runtime-spill-policy)
   (content-store :initarg :content-store :reader runtime-content-store)
   (context-controller :initarg :context-controller
                       :reader runtime-context-controller)
   (attachment-store :initarg :attachment-store :reader runtime-attachment-store)
   (execution :initarg :execution :reader runtime-execution)
   (security-manager :initarg :security-manager :initform nil
                     :reader runtime-security-manager)
   (execution-service :initarg :execution-service :initform nil
                      :reader runtime-execution-service)
   (tool-registry :initarg :tool-registry :reader runtime-tool-registry)
   (tool-executor :initarg :tool-executor :reader runtime-tool-executor)
   (web-config :initarg :web-config :initform nil
               :reader runtime-web-config)
   (web-search-function-p :initarg :web-search-function-p :initform nil
                          :reader runtime-web-search-function-p)
   (mcp-manager :initarg :mcp-manager :initform nil :reader runtime-mcp-manager)
   (mcp-sampling-handler :initarg :mcp-sampling-handler :initform nil
                         :reader runtime-mcp-sampling-handler)
   (lsp-manager :initarg :lsp-manager :initform nil :reader runtime-lsp-manager)
   (skill-registry :initarg :skill-registry :reader runtime-skill-registry)
   (skill-catalog :initarg :skill-catalog :initform nil
                  :reader runtime-skill-catalog)
   (orchestration-runtime :initarg :orchestration-runtime :initform nil
                          :reader runtime-orchestration)
   (model-gateway :initarg :model-gateway :initform nil
                  :reader runtime-model-gateway)
   (agent-manager :initarg :agent-manager :initform nil
                  :reader runtime-agent-manager)
   (agent-loop :initarg :agent-loop :reader runtime-agent-loop)
   (agent-preset :initarg :agent-preset :initform nil
                 :reader runtime-agent-preset)
   (agents :initform '() :accessor %runtime-agents)
   (agents-lock :initform (make-lock :name "runtime-agents")
                :reader %runtime-agents-lock)
   (agent-sequence :initform 0
                   :accessor %runtime-agent-sequence)
   (scope :initarg :scope :initform nil :reader %runtime-scope)
   (closed-p :initform nil :accessor %runtime-closed-p))
  (:documentation "Assembled default runtime shared by CLI/control agents."))

(defun runtime-closed-p (runtime)
  "Return true when RUNTIME has been closed."
  (check-type runtime runtime)
  (%runtime-closed-p runtime))

(defun %runtime-model-context-window (context model provider-id)
  (when (and (stringp model) (plusp (length model)))
    (handler-case
        (let* ((registry (context-provider-registry context))
               (selected (or provider-id (first (provider-registry-ids registry))))
               (provider (and selected
                              (provider-registry-find registry selected))))
          (when provider
            (model-capability-context-window
             (provider-model-capability provider model))))
      (provider-registry-missing () nil)
      (error () nil))))

(defun %runtime-default-context-window ()
  "Return the default context window used by the context-budgets plugin."
  32768)

(defun %runtime-budget-window-for-model (configured-window model-window)
  (cond
    ((and (integerp model-window) (plusp model-window))
     (if (or (null configured-window)
             (= configured-window (%runtime-default-context-window)))
         model-window
         (min configured-window model-window)))
    (t configured-window)))

(defun %runtime-budget-from-default (default-budget context-window &key name)
  (let* ((window (%runtime-budget-window-for-model
                  (context-budget-context-window default-budget)
                  context-window))
         (reserve (min (context-budget-output-reserve default-budget)
                       (max 0 (1- window)))))
    (handler-case
        (make-context-budget
         :name (or name (context-budget-name default-budget))
         :context-window window
         :output-reserve reserve
         :pressure-threshold (context-budget-pressure-threshold default-budget)
         :critical-threshold (context-budget-critical-threshold default-budget))
      (error () default-budget))))

(defun %runtime-context-budget-for-model (runtime model &key provider-id)
  (let* ((registry (runtime-budget-registry runtime))
         (default (context-budget-registry-default registry))
         (model-window (%runtime-model-context-window
                        (runtime-context runtime) model provider-id)))
    (%runtime-budget-from-default default model-window)))

(defun %runtime-register-model-budgets (registry context)
  (let ((default (context-budget-registry-default registry)))
    (handler-case
        (let ((provider-registry (context-provider-registry context)))
          (dolist (provider-id (provider-registry-ids provider-registry))
            (handler-case
                (let ((provider (provider-registry-find provider-registry provider-id)))
                  (dolist (capability (provider-model-capabilities provider))
                    (let ((model (model-capability-model capability))
                          (window (model-capability-context-window capability)))
                      (when (and (stringp model) (plusp (length model))
                                 (integerp window) (plusp window))
                        (context-budget-register
                         registry model
                         (%runtime-budget-from-default
                          default window
                          :name (format nil "~A/~A" provider-id model)))))))
              (error () nil))))
      (provider-registry-missing () nil)
      (error () nil))))

(defun %runtime-directory-string (directory)
  (when directory
    (handler-case
        (namestring
         (uiop:ensure-directory-pathname
          (truename (uiop:ensure-directory-pathname directory))))
      (error ()
        (namestring (uiop:ensure-directory-pathname directory))))))

(defun %runtime-service-component (service-registry context id type)
  (unless service-registry
    (%runtime-invalid
     "MAKE-RUNTIME requires a kernel service registry providing plugin services; got NIL."))
  (let ((definition (service-registry-find service-registry id)))
    (unless definition
      (%runtime-invalid
       "Required service ~S is not registered; declare its plugin tree row."
       id))
    (let ((version (service-definition-contract-version definition)))
      (when (and version (< (compare-versions version "1.0") 0))
        (%runtime-invalid
         "Service ~S contract ~A does not satisfy required 1.0."
         id version)))
    (let ((value (service-registry-resolve
                  service-registry id :context context)))
      (when (and type (not (typep value type)))
        (%runtime-invalid
         "Service ~S must provide ~S, got ~S." id type value))
      value)))

(defun %runtime-optional-service (service-registry context id type)
  (when (and service-registry
             (service-registry-find service-registry id))
    (%runtime-service-component service-registry context id type)))

(defun %runtime-optional-orchestration-service (service-registry context)
  (when (and service-registry
             (service-registry-find service-registry :orchestration-runtime))
    (let ((value (%runtime-service-component
                  service-registry context :orchestration-runtime nil)))
      (unless (orchestration-runtime-p value)
        (%runtime-invalid
         "Service ~S must provide an orchestration runtime, got ~S."
         :orchestration-runtime value))
      value)))

(defun runtime-plugin-skill-layers (config)
  "Return runtime-derived skill layers for CONFIG as a fresh list."
  (check-type config runtime-configuration)
  (copy-list (%runtime-build-skill-layers config)))

(defun runtime-plugin-workflow-directories (config)
  "Return runtime-derived workflow directories for CONFIG as pathnames."
  (check-type config runtime-configuration)
  (copy-list (%runtime-build-workflow-directories config)))

(defun make-runtime-mcp-sampling-handler (context &key provider-id model)
  "Return the runtime MCP sampling handler for CONTEXT/provider/model."
  (check-type context context)
  (%runtime-make-mcp-sampling-handler context
                                       :provider-id provider-id
                                       :model model))

(defun runtime-plugin-config-values (config context &key provider-id model)
  "Return runtime-derived projection values for plugin row config metadata.

The returned property list is consumed by declarative descriptor metadata
bindings; it contains no plugin-id dispatch."
  (check-type config runtime-configuration)
  (list
   :runtime-id (runtime-config-id config)
   :workspace-root (namestring (runtime-config-workspace-root config))
   :workspace-directory (namestring (runtime-config-workspace-directory config))
   :instruction-filenames (copy-list (runtime-config-instruction-filenames config))
   :instruction-max-file-bytes
   (runtime-config-instruction-max-file-bytes config)
   :instruction-max-total-bytes
   (runtime-config-instruction-max-total-bytes config)
   :additional-roots
   (mapcar #'namestring (runtime-config-additional-roots config))
   :sandbox-mode (runtime-config-sandbox-mode config)
   :approval-policy (runtime-config-approval-policy config)
   :allow-network-p (runtime-config-allow-network-p config)
   :terminal-config (runtime-config-terminal config)
   :run-code-config (runtime-config-run-code config)
   :worktree-config (runtime-config-worktrees config)
   :artifact-directory
   (let ((directory (runtime-config-artifact-directory config)))
     (and directory (namestring directory)))
   :attachment-directory
   (let ((directory (runtime-config-attachment-directory config)))
     (and directory (namestring directory)))
   :attachment-max-files (runtime-config-attachment-max-files config)
   :attachment-max-image-bytes
   (runtime-config-attachment-max-image-bytes config)
   :attachment-max-file-bytes
   (runtime-config-attachment-max-file-bytes config)
   :attachment-max-total-bytes
   (runtime-config-attachment-max-total-bytes config)
   :subagent-max-active (runtime-config-subagent-max-active config)
   :subagent-max-depth (runtime-config-subagent-max-depth config)
   :subagent-session-directory
   (runtime-config-subagent-session-directory config)
   :skill-layers (%runtime-build-skill-layers config)
   :workflow-directories
   (mapcar #'namestring (%runtime-build-workflow-directories config))
   :mcp-sampling-handler
   (when (or provider-id model)
     (make-runtime-mcp-sampling-handler
      context :provider-id provider-id :model model))))

(defun context-runtime (context)
  "Return the RUNTIME installed in CONTEXT, or NIL."
  (check-type context context)
  (let ((runtime (context-get context +runtime-context-key+ nil)))
    (and (typep runtime 'runtime) runtime)))

(defun context-runtime-tool-registry (context)
  "Return the runtime tool registry resolved for CONTEXT, or NIL.

Resolution uses CONTEXT's authoritative service registry when bound and only
falls back to the legacy context key for standalone compatibility contexts."
  (check-type context context)
  (multiple-value-bind (registry found-p)
      (context-resolve-service context :tool-registry
                               :compatibility-key +runtime-tool-registry-context-key+)
    (and found-p (typep registry 'tool-registry) registry)))

(defun context-runtime-tool-executor (context)
  "Return the runtime tool executor resolved for CONTEXT, or NIL.

Resolution uses CONTEXT's authoritative service registry when bound and only
falls back to the legacy context key for standalone compatibility contexts."
  (check-type context context)
  (multiple-value-bind (executor found-p)
      (context-resolve-service context :tool-executor
                               :compatibility-key +runtime-tool-executor-context-key+)
    (and found-p (typep executor 'tool-executor) executor)))

(defun %runtime-name-string (value)
  (cond
    ((stringp value) (string-upcase value))
    ((symbolp value) (string-upcase (symbol-name value)))
    (t (string-upcase (princ-to-string value)))))

(defun %runtime-tool-allowed-p (tool-id config)
  (let ((name (%runtime-name-string tool-id))
        (enabled (runtime-config-enabled-tools config))
        (disabled (runtime-config-disabled-tools config)))
    (and (or (null enabled) (member name enabled :test #'string=))
         (not (member name disabled :test #'string=)))))

(defun %runtime-builtin-tools-registered-p (registry executor)
  (let ((ids (builtin-tool-ids)))
    (and (subsetp ids (tool-registry-ids registry) :test #'eq)
         (subsetp ids (tool-executor-ids executor) :test #'eq))))

(defun %runtime-apply-tool-filter (runtime)
  (let ((config (runtime-config runtime))
        (registry (runtime-tool-registry runtime))
        (executor (runtime-tool-executor runtime))
        (scope (%runtime-scope runtime)))
    (dolist (tool-id (tool-registry-ids registry))
      (unless (%runtime-tool-allowed-p tool-id config)
        (tool-registry-remove registry tool-id)
        (when (and scope (not (scope-disposed-p scope)))
          (ailh-kernel:with-cleanup-errors-ignored
            (scope-remove scope :tool tool-id)))
        (ailh-kernel:with-cleanup-errors-ignored
          (tool-executor-unregister executor tool-id))
        (ailh-kernel:with-cleanup-errors-ignored
          (tool-executor-remove-permission executor tool-id))))
    runtime))

(defun %runtime-install-context (runtime)
  (let ((context (runtime-context runtime)))
    (install-prompt-registry context (runtime-prompt-registry runtime))
    (when (runtime-skill-registry runtime)
      (install-skill-registry context (runtime-skill-registry runtime)))
    (when (runtime-orchestration runtime)
      (install-orchestration-runtime context (runtime-orchestration runtime)))
    (when (runtime-model-gateway runtime)
      (install-model-gateway context (runtime-model-gateway runtime)))
    (when (runtime-security-manager runtime)
      (install-security-manager context (runtime-security-manager runtime)))
    (when (runtime-execution-service runtime)
      (install-execution-service context (runtime-execution-service runtime)))
    (context-set context +runtime-tool-registry-context-key+
                 (runtime-tool-registry runtime))
    (context-set context +runtime-tool-executor-context-key+
                 (runtime-tool-executor runtime))
    (when (runtime-mcp-manager runtime)
      (context-set context +mcp-manager-context-key+
                   (runtime-mcp-manager runtime)))
    (when (runtime-lsp-manager runtime)
      (context-set context +lsp-manager-context-key+
                   (runtime-lsp-manager runtime)))
    (context-set context +runtime-context-key+ runtime))
  runtime)

(defun %runtime-existing-directory (directory)
  (handler-case
      (let ((true (truename (uiop:ensure-directory-pathname directory))))
        (and (uiop:directory-pathname-p true)
             (uiop:ensure-directory-pathname true)))
    (error () nil)))

(defun %runtime-user-config-directories ()
  (user-config-directories "ailisp-harness"))

(defun %runtime-build-skill-layers (config)
  (let ((layers '()))
    (flet ((add (name directory priority)
             (let ((existing (%runtime-existing-directory directory)))
               (when existing
                 (setf layers (append layers
                                      (list (make-skill-layer
                                             :name name
                                             :directory existing
                                             :priority priority))))))))
      (loop for directory in (%runtime-user-config-directories)
            for index from 0
            for name = (if (zerop index)
                           :user
                           (intern (format nil "USER-~D" (1+ index)) :keyword))
            do (add name (merge-pathnames "skills/" directory) (- 10 index)))
      (add :project (merge-pathnames "skills/"
                                     (runtime-config-workspace-root config))
           30)
      (let ((workspace-skills
              (merge-pathnames "skills/" (runtime-config-workspace-directory config)))
            (root-skills
              (merge-pathnames "skills/" (runtime-config-workspace-root config))))
        (unless (equal (namestring (uiop:ensure-directory-pathname workspace-skills))
                       (namestring (uiop:ensure-directory-pathname root-skills)))
          (add :workspace workspace-skills 25)))
      )
    layers))

(defun %runtime-build-workflow-directories (config)
  (let ((directories '()))
    (flet ((add (directory)
             (let ((existing (%runtime-existing-directory directory)))
               (when (and existing
                          (not (member existing directories :test #'equal)))
                 (setf directories (append directories (list existing)))))))
      (add (merge-pathnames "workflows/" (runtime-config-workspace-root config)))
      (dolist (directory (%runtime-user-config-directories))
        (add (merge-pathnames "workflows/" directory))))
    directories))

(defun %runtime-make-mcp-sampling-handler (context &key provider-id model)
  "Return a provider-backed MCP sampling handler closed over CONTEXT, or NIL."
  (handler-case
      (let ((registry (context-provider-registry context)))
        (lambda (request)
          (let* ((selected-id (or provider-id
                                  (first (provider-registry-ids registry))))
                 (provider (and selected-id
                                (provider-registry-find registry selected-id))))
            (unless provider
              (error "No LLM provider is available for MCP sampling."))
            (let* ((summary (provider-config-summary provider))
                   (effective-model (or model
                                        (let ((value (getf summary :model)))
                                          (and (stringp value) value)))))
              (unless (and (stringp effective-model) (plusp (length effective-model)))
                (error "No model is configured for MCP sampling."))
              (let* ((system-prompt (getf request :system-prompt))
                     (messages
                       (append
                        (when (and system-prompt (plusp (length system-prompt)))
                          (list (make-system-message system-prompt)))
                        (loop for message in (getf request :messages)
                              for role = (getf message :role)
                              for text = (getf message :text)
                              collect (if (string= role "assistant")
                                          (make-assistant-message text)
                                          (make-user-message text)))))
                     (completion
                       (complete-once-with-context
                        context selected-id
                        (make-completion-request
                         :model effective-model
                         :messages messages
                         :temperature (getf request :temperature)
                         :max-tokens (getf request :max-tokens))))
                     (response-message (completion-response-message completion)))
                (list :role "assistant"
                      :content (message-content response-message)
                      :model (completion-response-model completion)
                      :stop-reason (string-downcase
                                    (symbol-name
                                     (completion-response-finish-reason completion)))))))))
    (provider-registry-missing () nil)))

(defun make-runtime (&key context
                          scope
                          (config (make-runtime-config))
                          agent-preset
                          service-registry)
  "Assemble the runtime for CONTEXT and CONFIG from plugin-provided services.

All capability components resolve through SERVICE-REGISTRY (normally the
kernel service registry of an activated plugin tree). Direct component
construction and capability bundles are not supported."
  (check-type context context)
  (check-type config runtime-configuration)
  (when (and scope
             (not (and (typep scope 'scope) (not (scope-disposed-p scope)))))
    (%runtime-invalid "Scope must be NIL or a live SCOPE, got ~S." scope))
  (unless (typep service-registry 'service-registry)
    (%runtime-invalid "MAKE-RUNTIME requires a KERNEL SERVICE-REGISTRY, got ~S."
                      service-registry))
  (context-bind-service-registry context service-registry)
  (setf agent-preset (%coerce-agent-preset agent-preset))
  (let* ((prompt-registry
           (%runtime-service-component
            service-registry context :prompt-registry 'prompt-section-registry))
         (instruction-loader
           (%runtime-optional-service
            service-registry context :workspace-instructions
            'workspace-instruction-loader))
         (content-store
           (%runtime-service-component
            service-registry context :content-store 'content-store))
         (context-controller
           (%runtime-service-component
            service-registry context :context-controller 'context-controller))
         (attachment-store
           (%runtime-service-component
            service-registry context :attachment-store 'attachment-store))
         (security-manager
           (%runtime-service-component
            service-registry context :security-manager 'security-manager))
         (execution-service
           (%runtime-service-component
            service-registry context :execution-service 'execution-service))
         (execution
           (%runtime-service-component
            service-registry context :execution 'advanced-execution))
         (budget-registry
           (%runtime-service-component
            service-registry context :context-budgets 'context-budget-registry))
         (compaction-policy
           (%runtime-service-component
            service-registry context :context-compaction 'compaction-policy))
         (spill-policy
           (%runtime-service-component
            service-registry context :context-spill 'spill-policy))
         (tool-registry
           (%runtime-service-component
            service-registry context :tool-registry 'tool-registry))
         (tool-executor
           (%runtime-service-component
            service-registry context :tool-executor 'tool-executor))
         (builtin-tools-service
           (%runtime-optional-service
            service-registry context :builtin-tools 'builtin-tools-service))
         (effective-web-config
           (and builtin-tools-service
                (builtin-tools-service-web-config builtin-tools-service)))
         (orchestration-runtime
           (%runtime-optional-orchestration-service
            service-registry context))
         (skill-registry
           (%runtime-optional-service
            service-registry context :skill-registry 'skill-registry))
         (skill-catalog nil)
         (workflow-registry
           (%runtime-optional-service
            service-registry context :workflow-registry 'workflow-registry))
         (subagent-manager
           (%runtime-optional-service
            service-registry context :subagent-manager 'subagent-manager))
         (mcp-manager
           (%runtime-optional-service
            service-registry context :mcp-manager 'mcp-manager))
         (lsp-manager
           (%runtime-optional-service
            service-registry context :lsp-manager 'lsp-manager))
         (model-gateway
           (%runtime-service-component
            service-registry context :model-gateway 'model-gateway))
         (agent-manager
           (%runtime-service-component
            service-registry context :agent-manager 'agent-manager))
         (agent-loop
           (%runtime-service-component
            service-registry context :agent-loop 'agent-loop))
         (mcp-sampling-handler
           (%runtime-make-mcp-sampling-handler context))
         (runtime nil))
    (%runtime-install-time-context-prompt-section
     prompt-registry
     (runtime-config-time-context config))
    (%runtime-register-model-budgets budget-registry context)
    (when orchestration-runtime
      (let ((catalog (orchestration-runtime-skill-catalog orchestration-runtime)))
        (when catalog
          (setf skill-catalog catalog
                skill-registry (skill-catalog-registry catalog))))
      (let ((registry (orchestration-runtime-workflow-registry
                       orchestration-runtime)))
        (when registry
          (setf workflow-registry registry)))
      (let ((manager (orchestration-runtime-subagent-manager
                      orchestration-runtime)))
        (when manager
          (setf subagent-manager manager))))
    (handler-case
        (progn
          (setf runtime
                (make-instance 'runtime
                               :config config
                               :context context
                               :prompt-registry prompt-registry
                               :workspace-instruction-loader instruction-loader
                               :budget-registry budget-registry
                               :compaction-policy compaction-policy
                               :spill-policy spill-policy
                               :content-store content-store
                               :context-controller context-controller
                               :attachment-store attachment-store
                               :execution execution
                               :security-manager security-manager
                               :execution-service execution-service
                               :tool-registry tool-registry
                               :tool-executor tool-executor
                               :web-config effective-web-config
                               :web-search-function-p
                               (and builtin-tools-service
                                    (builtin-tools-service-web-search-function-p
                                     builtin-tools-service))
                               :mcp-manager mcp-manager
                               :mcp-sampling-handler mcp-sampling-handler
                               :lsp-manager lsp-manager
                               :skill-registry skill-registry
                               :skill-catalog skill-catalog
                               :orchestration-runtime orchestration-runtime
                               :model-gateway model-gateway
                               :agent-manager agent-manager
                               :agent-loop agent-loop
                               :agent-preset agent-preset
                               :scope scope))
          (when orchestration-runtime
            (setf (orchestration-runtime-workflow-agent-factory
                   orchestration-runtime)
                  (lambda (&key provider-id model system-prompt max-turns
                                  event-log)
                    (runtime-create-agent
                     runtime
                     :context context
                     :provider-id provider-id
                     :model model
                     :system-prompt system-prompt
                     :max-turns (or max-turns 4)
                     :event-log event-log))))
          (%runtime-install-context runtime)
          (%runtime-apply-tool-filter runtime)
          runtime)
      (error (condition)
        (%runtime-invalid "Could not initialize runtime: ~A" condition)))))
