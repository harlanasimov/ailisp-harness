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

(defun %runtime-context-budget-for-model (runtime model &key provider-id)
  (%runtime-context-budget
   (runtime-config runtime)
   (%runtime-model-context-window (runtime-context runtime) model provider-id)))

(defun %runtime-register-model-budgets (registry config context)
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
                       (%runtime-context-budget
                        config window
                        :name (format nil "~A/~A" provider-id model)))))))
            (error () nil))))
    (provider-registry-missing () nil)
    (error () nil)))

(defun %runtime-directory-string (directory)
  (when directory
    (handler-case
        (namestring
         (uiop:ensure-directory-pathname
          (truename (uiop:ensure-directory-pathname directory))))
      (error ()
        (namestring (uiop:ensure-directory-pathname directory))))))

(defun %runtime-budget-equal-p (left right)
  (and (typep left 'context-budget)
       (typep right 'context-budget)
       (= (context-budget-context-window left)
          (context-budget-context-window right))
       (= (context-budget-output-reserve left)
          (context-budget-output-reserve right))
       (= (context-budget-pressure-threshold left)
          (context-budget-pressure-threshold right))
       (= (context-budget-critical-threshold left)
          (context-budget-critical-threshold right))))

(defun %runtime-plugin-workspace-instruction-loader (context config)
  (let ((loader (context-get context +workspace-instructions-context-key+ nil)))
    (when (and (typep loader 'workspace-instruction-loader)
               (string= (%runtime-directory-string
                         (workspace-instruction-loader-root loader))
                        (%runtime-directory-string
                         (runtime-config-workspace-root config)))
               (string= (%runtime-directory-string
                         (workspace-instruction-loader-directory loader))
                        (%runtime-directory-string
                         (runtime-config-workspace-directory config)))
               (equal (workspace-instruction-loader-filenames loader)
                      (runtime-config-instruction-filenames config))
               (= (workspace-instruction-loader-max-file-bytes loader)
                  (runtime-config-instruction-max-file-bytes config))
               (= (workspace-instruction-loader-max-total-bytes loader)
                  (runtime-config-instruction-max-total-bytes config))
               (eq (workspace-instruction-loader-role loader) :developer))
      loader)))

(defun %runtime-plugin-budget-registry (context config)
  (let ((plugin-registry
          (context-get context +context-budgets-context-key+ nil))
        (default (%runtime-context-budget config nil)))
    (cond
      ((not (typep plugin-registry 'context-budget-registry))
       (make-context-budget-registry :default-budget default))
      ((%runtime-budget-equal-p
        (context-budget-registry-default plugin-registry) default)
       plugin-registry)
      (t
       (make-context-budget-registry
        :default-budget default
        :budgets (context-budget-entries plugin-registry))))))

(defun %runtime-plugin-compaction-policy (context config)
  (let ((policy (context-get context +context-compaction-context-key+ nil)))
    (when (and (typep policy 'compaction-policy)
               (= (compaction-policy-keep-recent-turns policy)
                  (runtime-config-keep-recent-turns config))
               (= (compaction-policy-keep-recent-events policy)
                  (runtime-config-keep-recent-events config))
               (eq (compaction-policy-prune-tool-results-p policy)
                   (runtime-config-prune-tool-results-p config))
               (= (compaction-policy-keep-recent-tool-results policy)
                  (runtime-config-keep-recent-tool-results config))
               (= (compaction-policy-max-summary-chars policy)
                  (runtime-config-max-summary-chars config))
               (string= (compaction-policy-summary-prefix policy)
                        "[Compacted context]"))
      policy)))

(defun %runtime-plugin-spill-policy (context config)
  (let ((policy (context-get context +context-spill-context-key+ nil)))
    (when (and (typep policy 'spill-policy)
               (= (spill-policy-max-inline-bytes policy)
                  (runtime-config-spill-max-inline-bytes config))
               (= (spill-policy-preview-bytes policy)
                  (runtime-config-spill-preview-bytes config))
               (eq (spill-policy-enabled-p policy)
                   (runtime-config-spill-enabled-p config)))
      policy)))

(defun %runtime-plugin-skill-catalog (context)
  (context-skill-catalog context))

(defun %runtime-plugin-workflow-registry (context)
  (let ((registry (context-get context +workflow-registry-context-key+ nil)))
    (and (typep registry 'workflow-registry) registry)))

(defun %runtime-plugin-subagent-manager (context)
  (let ((manager (context-get context +subagent-manager-context-key+ nil)))
    (and (typep manager 'subagent-manager) manager)))

(defun %runtime-service-component (service-registry context id type)
  (when service-registry
    (let ((definition (service-registry-find service-registry id)))
      (when definition
        (let ((version (service-definition-contract-version definition)))
          (when (and version (< (compare-versions version "1.0") 0))
            (%runtime-invalid
             "Service ~S contract ~A does not satisfy required 1.0."
             id version))
          (let ((value (service-registry-resolve
                        service-registry id :context context)))
            (when (and value type (not (typep value type)))
              (%runtime-invalid
               "Service ~S must provide ~S, got ~S." id type value))
            value))))))

(defparameter +runtime-core-service-ids+
  '(:prompt-registry :content-store :attachment-store :security-manager
    :execution-service :execution :tool-registry :tool-executor
    :model-gateway :agent-manager :context-budgets :context-compaction
    :context-spill)
  "Kernel services that indicate a plugin-composed runtime.")

(defun %runtime-plugin-services-p (service-registry)
  (and service-registry
       (some (lambda (service-id)
               (service-registry-find service-registry service-id))
             +runtime-core-service-ids+)))

(defun %runtime-resolve-service (service-registry context id type fallback)
  (let ((service (%runtime-service-component
                  service-registry context id type)))
    (cond
      (service service)
      ((%runtime-plugin-services-p service-registry)
       (%runtime-invalid
        "Required core service ~S is not registered; declare its plugin tree row."
        id))
      (t (funcall fallback)))))

(defun runtime-plugin-skill-layers (config)
  "Return runtime-derived skill layers for CONFIG as a fresh list."
  (check-type config runtime-configuration)
  (copy-list (%runtime-build-skill-layers config)))

(defun runtime-plugin-workflow-directories (config)
  "Return runtime-derived workflow directories for CONFIG as pathnames."
  (check-type config runtime-configuration)
  (copy-list (%runtime-build-workflow-directories config)))

(defun runtime-plugin-subagent-session-backend (config)
  "Return the runtime-configured subagent session backend for CONFIG."
  (check-type config runtime-configuration)
  (%runtime-subagent-session-backend config))

(defun make-runtime-mcp-sampling-handler (context &key provider-id model)
  "Return the runtime MCP sampling handler for CONTEXT/provider/model."
  (check-type context context)
  (%runtime-make-mcp-sampling-handler context
                                       :provider-id provider-id
                                       :model model))

(defun context-runtime (context)
  "Return the RUNTIME installed in CONTEXT, or NIL."
  (check-type context context)
  (let ((runtime (context-get context +runtime-context-key+ nil)))
    (and (typep runtime 'runtime) runtime)))

(defun context-runtime-tool-registry (context)
  "Return the runtime tool registry installed in CONTEXT, or NIL."
  (check-type context context)
  (let ((registry (context-get context +runtime-tool-registry-context-key+ nil)))
    (and (typep registry 'tool-registry) registry)))

(defun context-runtime-tool-executor (context)
  "Return the runtime tool executor installed in CONTEXT, or NIL."
  (check-type context context)
  (let ((executor (context-get context +runtime-tool-executor-context-key+ nil)))
    (and (typep executor 'tool-executor) executor)))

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
        (executor (runtime-tool-executor runtime)))
    (dolist (tool-id (tool-registry-ids registry))
      (unless (%runtime-tool-allowed-p tool-id config)
        (tool-registry-remove registry tool-id)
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
      (loop for directory in (runtime-config-skill-directories config)
            for index from 0
            do (add (if (zerop index)
                        :profile
                        (intern (format nil "PROFILE-~D" (1+ index)) :keyword))
                    directory
                    (+ 40 index))))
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
        (add (merge-pathnames "workflows/" directory)))
      (dolist (directory (runtime-config-workflow-directories config))
        (add directory)))
    directories))

(defun %runtime-subagent-session-backend (config)
  (let ((directory (runtime-config-subagent-session-directory config)))
    (if directory
        (make-file-session-backend :directory directory)
        (make-memory-session-backend))))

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
                          (start-managers t)
                          mcp-http-transport
                          approval-hook
                          question-hook
                          web-transport
                          web-search-function
                          attachment-store
                          execution
                          execution-service
                          security-manager
                          browser-adapter
                          computer-use-adapter
                          mcp-sampling-handler
                          mcp-sampling-provider
                          mcp-sampling-model
                          agent-manager
                          persistence-service
                          agent-preset
                          service-registry)
  "Assemble and optionally start the default runtime for CONTEXT and CONFIG."
  (check-type context context)
  (check-type config runtime-configuration)
  (when (and scope
             (not (and (typep scope 'scope) (not (scope-disposed-p scope)))))
    (%runtime-invalid "Scope must be NIL or a live SCOPE, got ~S." scope))
  (unless (member start-managers '(t nil) :test #'eq)
    (%runtime-invalid "Start-managers must be T or NIL, got ~S." start-managers))
  (when (and mcp-sampling-handler (not (functionp mcp-sampling-handler)))
    (%runtime-invalid "MCP sampling handler must be NIL or a function."))
  (when (and mcp-sampling-provider (not (symbolp mcp-sampling-provider)))
    (%runtime-invalid "MCP sampling provider must be NIL or a symbol."))
  (when (and mcp-sampling-model
             (not (and (stringp mcp-sampling-model) (plusp (length mcp-sampling-model)))))
    (%runtime-invalid "MCP sampling model must be NIL or a non-empty string."))
  (when (and service-registry (not (typep service-registry 'service-registry)))
    (%runtime-invalid "Service registry must be NIL or a KERNEL SERVICE-REGISTRY, got ~S."
                      service-registry))
  (setf agent-preset (%coerce-agent-preset agent-preset))
  (let* ((plugin-services-p (%runtime-plugin-services-p service-registry))
         (builtin-tools-p
           (and (not plugin-services-p)
                (runtime-config-bundle-enabled-p config :builtin-tools)))
         (workspace-instructions-p
           (and (not plugin-services-p)
                (runtime-config-bundle-enabled-p config :workspace-instructions)))
         (service-orchestration-runtime
           (and plugin-services-p
                (%runtime-service-component
                 service-registry context :orchestration-runtime
                 'orchestration-runtime)))
         (service-mcp-manager
           (and plugin-services-p
                (%runtime-service-component
                 service-registry context :mcp-manager 'mcp-manager)))
         (service-lsp-manager
           (and plugin-services-p
                (%runtime-service-component
                 service-registry context :lsp-manager 'lsp-manager)))
         (orchestration-p
           (or (not (null service-orchestration-runtime))
               (and (not plugin-services-p)
                    (runtime-config-bundle-enabled-p config :orchestration))))
         (mcp-p (or (not (null service-mcp-manager))
                    (and (not plugin-services-p)
                         (runtime-config-bundle-enabled-p config :mcp))))
         (lsp-p (or (not (null service-lsp-manager))
                    (and (not plugin-services-p)
                         (runtime-config-bundle-enabled-p config :lsp))))
        (prompt-registry nil)
        (instruction-loader nil)
        (budget-registry nil)
        (compaction-policy nil)
        (spill-policy nil)
        (content-store nil)
        (effective-attachment-store attachment-store)
        (effective-execution execution)
        (effective-execution-service execution-service)
        (effective-security-manager security-manager)
        (skill-catalog nil)
        (skill-registry nil)
        (workflow-registry nil)
        (subagent-manager nil)
        (orchestration-runtime nil)
        (tool-registry nil)
        (tool-executor nil)
        (effective-web-config (runtime-config-web config))
        (effective-mcp-sampling-handler
          (or mcp-sampling-handler
              (%runtime-make-mcp-sampling-handler
               context
               :provider-id mcp-sampling-provider
               :model mcp-sampling-model)))
        (mcp-manager nil)
        (lsp-manager nil)
        (model-gateway nil)
        (effective-agent-manager agent-manager)
        (effective-persistence-service persistence-service)
        (build-context nil))
    (when (and effective-security-manager
               (not (typep effective-security-manager 'security-manager)))
      (%runtime-invalid "Security manager must be NIL or a SECURITY-MANAGER, got ~S."
                        effective-security-manager))
    (when (and effective-execution-service
               (not (typep effective-execution-service 'execution-service)))
      (%runtime-invalid "Execution service must be NIL or an EXECUTION-SERVICE, got ~S."
                        effective-execution-service))
    (when (and effective-agent-manager
               (not (typep effective-agent-manager 'agent-manager)))
      (%runtime-invalid "Agent manager must be NIL or an AGENT-MANAGER, got ~S."
                        effective-agent-manager))
    (setf build-context
          (list :context context
                :config config
                :security-manager security-manager
                :execution-service execution-service
                :execution execution
                :attachment-store attachment-store
                :browser-adapter browser-adapter
                :computer-use-adapter computer-use-adapter
                :approval-hook approval-hook
                :question-hook question-hook
                :persistence-service effective-persistence-service
                :runtime-id (runtime-config-id config)))
    (handler-case
        (progn
          (setf prompt-registry
                (%runtime-resolve-service
                 service-registry context :prompt-registry
                 'prompt-section-registry
                 (lambda ()
                   (%runtime-default-prompt-registry build-context))))
          (%runtime-install-time-context-prompt-section
           prompt-registry
           (runtime-config-time-context config))
          (let ((service-loader
                  (when plugin-services-p
                    (%runtime-service-component
                     service-registry context :workspace-instructions
                     'workspace-instruction-loader))))
            (when (and (or service-loader workspace-instructions-p)
                       (runtime-config-instruction-filenames config))
              (setf instruction-loader
                    (or service-loader
                        (%runtime-plugin-workspace-instruction-loader
                         context config)
                        (make-workspace-instruction-loader
                         :root (runtime-config-workspace-root config)
                         :directory (runtime-config-workspace-directory config)
                         :filenames (runtime-config-instruction-filenames config)
                         :max-file-bytes
                         (runtime-config-instruction-max-file-bytes config)
                         :max-total-bytes
                         (runtime-config-instruction-max-total-bytes config)
                         :role :developer)))))
          (setf content-store
                (%runtime-resolve-service
                 service-registry context :content-store 'content-store
                 (lambda ()
                   (%runtime-default-content-store build-context))))
          (unless effective-attachment-store
            (setf effective-attachment-store
                  (%runtime-resolve-service
                   service-registry context :attachment-store
                   'attachment-store
                   (lambda ()
                     (%runtime-default-attachment-store build-context)))))
          (unless (typep effective-attachment-store 'attachment-store)
            (%runtime-invalid "Attachment store must satisfy ATTACHMENT-STORE, got ~S."
                              effective-attachment-store))
          (setf effective-security-manager
                (or effective-security-manager
                    (%runtime-resolve-service
                     service-registry context :security-manager
                     'security-manager
                     (lambda ()
                       (%runtime-default-security-manager build-context)))))
          (setf (getf build-context :security-manager) effective-security-manager)
          (setf effective-execution-service
                (or effective-execution-service
                    (%runtime-resolve-service
                     service-registry context :execution-service
                     'execution-service
                     (lambda ()
                       (%runtime-default-execution-service build-context)))))
          (setf (getf build-context :execution-service) effective-execution-service)
          (unless effective-execution
            (setf effective-execution
                  (%runtime-resolve-service
                   service-registry context :execution
                   'advanced-execution
                   (lambda ()
                     (%runtime-default-execution build-context)))))
          (setf effective-security-manager
                (or effective-security-manager
                    (advanced-execution-security-manager effective-execution)
                    (default-security-manager)))
          (setf effective-execution-service
                (or effective-execution-service
                    (advanced-execution-execution-service effective-execution)))
          (setf (getf build-context :security-manager) effective-security-manager
                (getf build-context :execution-service) effective-execution-service
                (getf build-context :execution) effective-execution)
          (unless (typep effective-execution 'advanced-execution)
            (%runtime-invalid "Execution runtime must satisfy ADVANCED-EXECUTION, got ~S."
                              effective-execution))
          (setf budget-registry
                (%runtime-resolve-service
                 service-registry context :context-budgets
                 'context-budget-registry
                 (lambda ()
                   (or (%runtime-plugin-budget-registry context config)
                       (make-context-budget-registry
                        :default-budget (make-context-budget
                                  :context-window
                                  (runtime-config-context-window config)
                                  :output-reserve
                                  (runtime-config-output-reserve config)))))))
          (%runtime-register-model-budgets budget-registry config context)
          (setf compaction-policy
                (%runtime-resolve-service
                 service-registry context :context-compaction
                 'compaction-policy
                 (lambda ()
                   (or (%runtime-plugin-compaction-policy context config)
                       (make-compaction-policy
                        :keep-recent-turns
                        (runtime-config-keep-recent-turns config)
                        :keep-recent-events
                        (runtime-config-keep-recent-events config)
                        :prune-tool-results-p
                        (runtime-config-prune-tool-results-p config)
                        :keep-recent-tool-results
                        (runtime-config-keep-recent-tool-results config)
                        :max-summary-chars
                        (runtime-config-max-summary-chars config))))))
          (setf spill-policy
                (%runtime-resolve-service
                 service-registry context :context-spill 'spill-policy
                 (lambda ()
                   (or (%runtime-plugin-spill-policy context config)
                       (make-spill-policy
                        :max-inline-bytes
                        (runtime-config-spill-max-inline-bytes config)
                        :preview-bytes
                        (runtime-config-spill-preview-bytes config)
                        :enabled-p
                        (runtime-config-spill-enabled-p config))))))
          (when plugin-services-p
            (when (and (not orchestration-p)
                       (null skill-registry))
              (setf skill-registry
                    (%runtime-service-component
                     service-registry context :skill-registry
                     'skill-registry)))
            (setf workflow-registry
                  (%runtime-service-component
                   service-registry context :workflow-registry
                   'workflow-registry))
            (setf subagent-manager
                  (%runtime-service-component
                   service-registry context :subagent-manager
                   'subagent-manager)))
          (when orchestration-p
            (let ((plugin-catalog (%runtime-plugin-skill-catalog context)))
              (if plugin-catalog
                  (setf skill-catalog plugin-catalog
                        skill-registry (skill-catalog-registry plugin-catalog))
                  (setf skill-catalog
                        (make-skill-catalog
                         :layers (%runtime-build-skill-layers config))
                        skill-registry (skill-catalog-registry skill-catalog))))
            (setf workflow-registry
                  (or (%runtime-service-component
                       service-registry context :workflow-registry
                       'workflow-registry)
                      (%runtime-plugin-workflow-registry context)
                      (load-workflow-registry
                       (%runtime-build-workflow-directories config))))
            (setf subagent-manager
                  (or (%runtime-service-component
                       service-registry context :subagent-manager
                       'subagent-manager)
                      (%runtime-plugin-subagent-manager context)
                      (make-subagent-manager
                       :backend (%runtime-subagent-session-backend config)
                       :max-active-subagents (runtime-config-subagent-max-active config)
                       :max-depth (runtime-config-subagent-max-depth config)))))
          (setf tool-registry
                (%runtime-resolve-service
                 service-registry context :tool-registry 'tool-registry
                 (lambda ()
                   (%runtime-default-tool-registry build-context))))
          (when (and web-search-function
                     (not (or (functionp web-search-function)
                              (and (symbolp web-search-function)
                                   (fboundp web-search-function)))))
            (%runtime-invalid "Web search function must be NIL, a function, or an fbound symbol, got ~S."
                              web-search-function))
          (setf tool-executor
                (%runtime-resolve-service
                 service-registry context :tool-executor 'tool-executor
                 (lambda ()
                   (%runtime-default-tool-executor build-context))))
          (let* ((builtin-tools-service
                   (%runtime-service-component
                    service-registry context :builtin-tools
                    'builtin-tools-service))
                 (plugin-web-config
                   (and builtin-tools-service
                        (builtin-tools-service-web-config builtin-tools-service))))
            (when plugin-web-config
              (setf effective-web-config plugin-web-config)))
          (when (and builtin-tools-p
                     (not (%runtime-builtin-tools-registered-p
                           tool-registry tool-executor)))
            (register-builtin-tools
             tool-registry tool-executor
             :workspace-root (runtime-config-workspace-root config)
             :workspace-directory (runtime-config-workspace-directory config)
             :additional-roots (runtime-config-additional-roots config)
             :content-store content-store
             :attachment-store effective-attachment-store
             :execution-runtime effective-execution
             :web-config effective-web-config
             :web-transport web-transport
             :web-search-function web-search-function))
          (when orchestration-p
            (let ((plugin-runtime
                    (or (%runtime-service-component
                         service-registry context :orchestration-runtime
                         'orchestration-runtime)
                        (context-orchestration-runtime context))))
              (if plugin-runtime
                  (progn
                    (setf orchestration-runtime plugin-runtime)
                    (let ((catalog
                            (orchestration-runtime-skill-catalog plugin-runtime)))
                      (when catalog
                        (setf skill-catalog catalog
                              skill-registry (skill-catalog-registry catalog))))
                    (let ((registry
                            (orchestration-runtime-workflow-registry
                             plugin-runtime)))
                      (when registry
                        (setf workflow-registry registry)))
                    (let ((manager
                            (orchestration-runtime-subagent-manager
                             plugin-runtime)))
                      (when manager
                        (setf subagent-manager manager)))
                    (unless (some (lambda (tool-id)
                                    (tool-registry-find tool-registry tool-id))
                                  (orchestration-tool-ids))
                      (orchestration-register-tools
                       orchestration-runtime tool-registry tool-executor)))
                  (unless plugin-services-p
                    (setf orchestration-runtime
                          (make-orchestration-runtime
                           :context context
                           :tool-registry tool-registry
                           :tool-executor tool-executor
                           :skill-catalog skill-catalog
                           :workflow-registry workflow-registry
                           :subagent-manager subagent-manager))
                    (orchestration-register-tools
                     orchestration-runtime tool-registry tool-executor)))))
          (when mcp-p
            (let ((service-manager
                    (%runtime-service-component
                     service-registry context :mcp-manager 'mcp-manager))
                  (plugin-manager
                    (context-get context +mcp-manager-context-key+ nil)))
              (cond
                (service-manager
                 (setf mcp-manager service-manager))
                ((and (typep plugin-manager 'mcp-manager)
                      (or (null (runtime-config-mcp-servers config))
                          (mcp-manager-matches-configs-p
                           plugin-manager
                           (runtime-config-mcp-servers config))))
                 (setf mcp-manager plugin-manager))
                ((and (not plugin-services-p)
                      start-managers (runtime-config-mcp-servers config))
                 (setf mcp-manager
                       (make-mcp-manager
                        :servers (runtime-config-mcp-servers config)
                        :http-transport mcp-http-transport
                        :prompt-registry prompt-registry
                        :sampling-handler effective-mcp-sampling-handler))
                 (mcp-manager-start mcp-manager
                                    :registry tool-registry
                                    :executor tool-executor)))))
          (when lsp-p
            (let ((service-manager
                    (%runtime-service-component
                     service-registry context :lsp-manager 'lsp-manager))
                  (plugin-manager
                    (context-get context +lsp-manager-context-key+ nil)))
              (cond
                (service-manager
                 (setf lsp-manager service-manager))
                ((and (typep plugin-manager 'lsp-manager)
                      (or (null (runtime-config-lsp-servers config))
                          (lsp-manager-matches-configs-p
                           plugin-manager
                           (runtime-config-lsp-servers config))))
                 (setf lsp-manager plugin-manager))
                ((and (not plugin-services-p)
                      start-managers (runtime-config-lsp-servers config))
                 (setf lsp-manager
                       (make-lsp-manager
                        :servers (runtime-config-lsp-servers config)))
                 (lsp-manager-start lsp-manager
                                    :registry tool-registry
                                    :executor tool-executor)))))
          (setf model-gateway
                (%runtime-resolve-service
                 service-registry context :model-gateway 'model-gateway
                 (lambda ()
                   (%runtime-default-model-gateway build-context))))
          (unless effective-agent-manager
            (setf effective-agent-manager
                  (%runtime-resolve-service
                   service-registry context :agent-manager 'agent-manager
                   (lambda ()
                     (%runtime-default-agent-manager build-context)))))
          (let ((runtime
                  (make-instance 'runtime
                                 :config config
                                 :context context
                                 :prompt-registry prompt-registry
                                 :workspace-instruction-loader instruction-loader
                                 :budget-registry budget-registry
                                 :compaction-policy compaction-policy
                                 :spill-policy spill-policy
                                 :content-store content-store
                                 :attachment-store effective-attachment-store
                                 :execution effective-execution
                                 :security-manager effective-security-manager
                                 :execution-service effective-execution-service
                                 :tool-registry tool-registry
                                 :tool-executor tool-executor
                                 :web-config effective-web-config
                                 :web-search-function-p (not (null web-search-function))
                                 :mcp-manager mcp-manager
                                 :mcp-sampling-handler effective-mcp-sampling-handler
                                 :lsp-manager lsp-manager
                                 :skill-registry skill-registry
                                 :skill-catalog skill-catalog
                                 :orchestration-runtime orchestration-runtime
                                 :model-gateway model-gateway
                                 :agent-manager effective-agent-manager
                                 :agent-preset agent-preset
                                 :scope scope)))
            (when orchestration-runtime
              (setf (orchestration-runtime-workflow-agent-factory orchestration-runtime)
                    (lambda (&key provider-id model system-prompt max-turns event-log)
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
            runtime))
      (invalid-runtime-config (condition)
        (when mcp-manager (ailh-kernel:with-cleanup-errors-ignored
       (mcp-manager-close mcp-manager)))
        (when lsp-manager (ailh-kernel:with-cleanup-errors-ignored
       (lsp-manager-close lsp-manager)))
        (when effective-execution (ailh-kernel:with-cleanup-errors-ignored
       (advanced-execution-close effective-execution)))
        (error condition))
      (error (condition)
        (when mcp-manager (ailh-kernel:with-cleanup-errors-ignored
       (mcp-manager-close mcp-manager)))
        (when lsp-manager (ailh-kernel:with-cleanup-errors-ignored
       (lsp-manager-close lsp-manager)))
        (when effective-execution (ailh-kernel:with-cleanup-errors-ignored
       (advanced-execution-close effective-execution)))
        (%runtime-invalid "Could not initialize runtime: ~A" condition)))))
