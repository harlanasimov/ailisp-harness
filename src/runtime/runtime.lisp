(in-package #:lisp-harness.runtime)

;;; Runtime assembly: tools, context governance, MCP/LSP managers, agent factory

(defparameter +runtime-context-key+ :lisp-harness.runtime/runtime)
(defparameter +runtime-tool-registry-context-key+ :lisp-harness.runtime/tool-registry)
(defparameter +runtime-tool-executor-context-key+ :lisp-harness.runtime/tool-executor)

(defclass <runtime> ()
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
   (capability-registry :initarg :capability-registry :initform nil
                        :reader runtime-capability-registry)
   (agent-manager :initarg :agent-manager :initform nil
                  :reader runtime-agent-manager)
   (closed-p :initform nil :accessor %runtime-closed-p))
  (:documentation "Assembled default runtime shared by CLI/control agents."))

(defun runtime-closed-p (runtime)
  (check-type runtime <runtime>)
  (%runtime-closed-p runtime))

(defun context-runtime (context)
  "Return the <RUNTIME> installed in CONTEXT, or NIL."
  (check-type context <context>)
  (let ((runtime (context-get context +runtime-context-key+ nil)))
    (and (typep runtime '<runtime>) runtime)))

(defun context-runtime-tool-registry (context)
  "Return the runtime tool registry installed in CONTEXT, or NIL."
  (check-type context <context>)
  (let ((registry (context-get context +runtime-tool-registry-context-key+ nil)))
    (and (typep registry '<tool-registry>) registry)))

(defun context-runtime-tool-executor (context)
  "Return the runtime tool executor installed in CONTEXT, or NIL."
  (check-type context <context>)
  (let ((executor (context-get context +runtime-tool-executor-context-key+ nil)))
    (and (typep executor '<tool-executor>) executor)))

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

(defun %runtime-apply-tool-filter (runtime)
  (let ((config (runtime-config runtime))
        (registry (runtime-tool-registry runtime))
        (executor (runtime-tool-executor runtime)))
    (dolist (tool-id (tool-registry-ids registry))
      (unless (%runtime-tool-allowed-p tool-id config)
        (tool-registry-remove registry tool-id)
        (ignore-errors (tool-executor-unregister executor tool-id))
        (ignore-errors (tool-executor-remove-permission executor tool-id))))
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
    (when (runtime-capability-registry runtime)
      (install-runtime-capability-registry context
                                          (runtime-capability-registry runtime)))
    (when (runtime-agent-manager runtime)
      (context-set context +runtime-agent-manager-context-key+
                   (runtime-agent-manager runtime)))
    (context-set context +runtime-tool-registry-context-key+
                 (runtime-tool-registry runtime))
    (context-set context +runtime-tool-executor-context-key+
                 (runtime-tool-executor runtime))
    (context-set context +runtime-context-key+ runtime))
  runtime)

(defun %runtime-existing-directory (directory)
  (handler-case
      (let ((true (truename (uiop:ensure-directory-pathname directory))))
        (and (uiop:directory-pathname-p true)
             (uiop:ensure-directory-pathname true)))
    (error () nil)))

(defun %runtime-user-home-skills-directory ()
  (let ((home (user-homedir-pathname)))
    (and home (merge-pathnames ".lisp-harness/skills/" home))))

(defun %runtime-user-home-workflows-directory ()
  (let ((home (user-homedir-pathname)))
    (and home (merge-pathnames ".lisp-harness/workflows/" home))))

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
      (add :user (%runtime-user-home-skills-directory) 10)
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
      (add (%runtime-user-home-workflows-directory))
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
                          capability-registry
                          agent-manager
                          persistence-service)
  "Assemble and optionally start the default runtime for CONTEXT and CONFIG."
  (check-type context <context>)
  (check-type config <runtime-config>)
  (unless (member start-managers '(t nil) :test #'eq)
    (%runtime-invalid "Start-managers must be T or NIL, got ~S." start-managers))
  (when (and mcp-sampling-handler (not (functionp mcp-sampling-handler)))
    (%runtime-invalid "MCP sampling handler must be NIL or a function."))
  (when (and mcp-sampling-provider (not (symbolp mcp-sampling-provider)))
    (%runtime-invalid "MCP sampling provider must be NIL or a symbol."))
  (when (and mcp-sampling-model
             (not (and (stringp mcp-sampling-model) (plusp (length mcp-sampling-model)))))
    (%runtime-invalid "MCP sampling model must be NIL or a non-empty string."))
  (let ((builtin-tools-p
          (runtime-config-bundle-enabled-p config :builtin-tools))
        (workspace-instructions-p
          (runtime-config-bundle-enabled-p config :workspace-instructions))
        (orchestration-p
          (runtime-config-bundle-enabled-p config :orchestration))
        (mcp-p (runtime-config-bundle-enabled-p config :mcp))
        (lsp-p (runtime-config-bundle-enabled-p config :lsp))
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
        (effective-mcp-sampling-handler
          (or mcp-sampling-handler
              (%runtime-make-mcp-sampling-handler
               context
               :provider-id mcp-sampling-provider
               :model mcp-sampling-model)))
        (mcp-manager nil)
        (lsp-manager nil)
        (model-gateway nil)
        (effective-capability-registry
          (or capability-registry
              (context-runtime-capability-registry context)
              (make-runtime-capability-registry)))
        (effective-agent-manager agent-manager)
        (effective-persistence-service persistence-service)
        (build-context nil))
    (when (and effective-security-manager
               (not (typep effective-security-manager '<security-manager>)))
      (%runtime-invalid "Security manager must be NIL or a <SECURITY-MANAGER>, got ~S."
                        effective-security-manager))
    (when (and effective-execution-service
               (not (typep effective-execution-service '<execution-service>)))
      (%runtime-invalid "Execution service must be NIL or an <EXECUTION-SERVICE>, got ~S."
                        effective-execution-service))
    (when (and effective-agent-manager
               (not (typep effective-agent-manager '<agent-manager>)))
      (%runtime-invalid "Agent manager must be NIL or an <AGENT-MANAGER>, got ~S."
                        effective-agent-manager))
    (register-default-runtime-capabilities effective-capability-registry)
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
                (runtime-capability-resolve effective-capability-registry
                                            :prompt-registry
                                            :context build-context
                                            :require-version "1.0"))
          (when (and workspace-instructions-p
                     (runtime-config-instruction-filenames config))
            (setf instruction-loader
                  (make-workspace-instruction-loader
                   :root (runtime-config-workspace-root config)
                   :directory (runtime-config-workspace-directory config)
                   :filenames (runtime-config-instruction-filenames config)
                   :max-file-bytes (runtime-config-instruction-max-file-bytes config)
                   :max-total-bytes (runtime-config-instruction-max-total-bytes config)
                   :role :developer)))
          (setf content-store
                (runtime-capability-resolve effective-capability-registry
                                            :content-store
                                            :context build-context
                                            :require-version "1.0"))
          (unless effective-attachment-store
            (setf effective-attachment-store
                  (runtime-capability-resolve effective-capability-registry
                                              :attachment-store
                                              :context build-context
                                              :require-version "1.0")))
          (unless (typep effective-attachment-store '<attachment-store>)
            (%runtime-invalid "Attachment store must satisfy <ATTACHMENT-STORE>, got ~S."
                              effective-attachment-store))
          (setf effective-security-manager
                (or effective-security-manager
                    (runtime-capability-resolve effective-capability-registry
                                                :security-manager
                                                :context build-context
                                                :require-version "1.0")))
          (setf (getf build-context :security-manager) effective-security-manager)
          (setf effective-execution-service
                (or effective-execution-service
                    (runtime-capability-resolve effective-capability-registry
                                                :execution-service
                                                :context build-context
                                                :require-version "1.0")))
          (setf (getf build-context :execution-service) effective-execution-service)
          (unless effective-execution
            (setf effective-execution
                  (runtime-capability-resolve effective-capability-registry
                                              :execution
                                              :context build-context
                                              :require-version "1.0")))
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
          (unless (typep effective-execution '<advanced-execution>)
            (%runtime-invalid "Execution runtime must satisfy <ADVANCED-EXECUTION>, got ~S."
                              effective-execution))
          (setf budget-registry
                (make-context-budget-registry
                 :default-budget
                 (make-context-budget
                  :name (runtime-config-id config)
                  :context-window (runtime-config-context-window config)
                  :output-reserve (runtime-config-output-reserve config)
                  :pressure-threshold (runtime-config-pressure-threshold config)
                  :critical-threshold (runtime-config-critical-threshold config))))
          (setf compaction-policy
                (make-compaction-policy
                 :keep-recent-turns (runtime-config-keep-recent-turns config)
                 :keep-recent-events (runtime-config-keep-recent-events config)
                 :prune-tool-results-p (runtime-config-prune-tool-results-p config)
                 :keep-recent-tool-results (runtime-config-keep-recent-tool-results config)
                 :max-summary-chars (runtime-config-max-summary-chars config)))
          (setf spill-policy
                (make-spill-policy
                 :max-inline-bytes (runtime-config-spill-max-inline-bytes config)
                 :preview-bytes (runtime-config-spill-preview-bytes config)
                 :enabled-p (runtime-config-spill-enabled-p config)))
          (when orchestration-p
            (setf skill-catalog
                  (make-skill-catalog
                   :layers (%runtime-build-skill-layers config))
                  skill-registry (skill-catalog-registry skill-catalog))
            (setf workflow-registry
                  (load-workflow-registry
                   (%runtime-build-workflow-directories config)))
            (setf subagent-manager
                  (make-subagent-manager
                   :backend (%runtime-subagent-session-backend config)
                   :max-active-subagents (runtime-config-subagent-max-active config)
                   :max-depth (runtime-config-subagent-max-depth config))))
          (setf tool-registry
                (runtime-capability-resolve effective-capability-registry
                                            :tool-registry
                                            :context build-context
                                            :require-version "1.0"))
          (when (and web-search-function
                     (not (or (functionp web-search-function)
                              (and (symbolp web-search-function)
                                   (fboundp web-search-function)))))
            (%runtime-invalid "Web search function must be NIL, a function, or an fbound symbol, got ~S."
                              web-search-function))
          (setf tool-executor
                (runtime-capability-resolve effective-capability-registry
                                            :tool-executor
                                            :context build-context
                                            :require-version "1.0"))
          (when builtin-tools-p
            (register-builtin-tools
             tool-registry tool-executor
             :workspace-root (runtime-config-workspace-root config)
             :workspace-directory (runtime-config-workspace-directory config)
             :additional-roots (runtime-config-additional-roots config)
             :content-store content-store
             :attachment-store effective-attachment-store
             :execution-runtime effective-execution
             :web-config (runtime-config-web config)
             :web-transport web-transport
             :web-search-function web-search-function))
          (when orchestration-p
            (setf orchestration-runtime
                  (make-orchestration-runtime
                   :context context
                   :tool-registry tool-registry
                   :tool-executor tool-executor
                   :skill-catalog skill-catalog
                   :workflow-registry workflow-registry
                   :subagent-manager subagent-manager))
            (orchestration-register-tools orchestration-runtime
                                          tool-registry tool-executor))
          (when start-managers
            (when (and mcp-p (runtime-config-mcp-servers config))
              (setf mcp-manager
                    (make-mcp-manager
                     :servers (runtime-config-mcp-servers config)
                     :http-transport mcp-http-transport
                     :prompt-registry prompt-registry
                     :sampling-handler effective-mcp-sampling-handler))
              (mcp-manager-start mcp-manager
                                 :registry tool-registry
                                 :executor tool-executor))
            (when (and lsp-p (runtime-config-lsp-servers config))
              (setf lsp-manager
                    (make-lsp-manager :servers (runtime-config-lsp-servers config)))
              (lsp-manager-start lsp-manager
                                 :registry tool-registry
                                 :executor tool-executor)))
          (setf model-gateway
                (runtime-capability-resolve effective-capability-registry
                                            :model-gateway
                                            :context build-context
                                            :require-version "1.0"))
          (unless effective-agent-manager
            (setf effective-agent-manager
                  (runtime-capability-resolve effective-capability-registry
                                              :agent-manager
                                              :context build-context
                                              :require-version "1.0")))
          (let ((runtime
                  (make-instance '<runtime>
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
                                 :mcp-manager mcp-manager
                                 :mcp-sampling-handler effective-mcp-sampling-handler
                                 :lsp-manager lsp-manager
                                 :skill-registry skill-registry
                                 :skill-catalog skill-catalog
                                 :orchestration-runtime orchestration-runtime
                                 :model-gateway model-gateway
                                 :capability-registry effective-capability-registry
                                 :agent-manager effective-agent-manager)))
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
        (when mcp-manager (ignore-errors (mcp-manager-close mcp-manager)))
        (when lsp-manager (ignore-errors (lsp-manager-close lsp-manager)))
        (when effective-execution (ignore-errors (advanced-execution-close effective-execution)))
        (error condition))
      (error (condition)
        (when mcp-manager (ignore-errors (mcp-manager-close mcp-manager)))
        (when lsp-manager (ignore-errors (lsp-manager-close lsp-manager)))
        (when effective-execution (ignore-errors (advanced-execution-close effective-execution)))
        (%runtime-invalid "Could not initialize runtime: ~A" condition)))))

(defun %runtime-combine-system-prompt (runtime system-prompt)
  (let* ((snapshot (assemble-prompt (runtime-prompt-registry runtime)
                                    (runtime-context runtime)))
         (prompt-text (prompt-snapshot-text snapshot))
         (has-system (and (stringp system-prompt) (plusp (length system-prompt))))
         (has-prompt (and (stringp prompt-text) (plusp (length prompt-text)))))
    (cond
      ((and has-system has-prompt)
       (concatenate 'string system-prompt (string #\Newline)
                    (string #\Newline) prompt-text))
      (has-system system-prompt)
      (has-prompt prompt-text)
      (t nil))))

(defun %runtime-prepare-system-prompt (log prompt)
  (cond
    ((null prompt) nil)
    ((zerop (session-log-length log)) prompt)
    (t
     (let ((existing
             (find-if (lambda (message)
                        (eq (message-role message) :system))
                      (session-log-model-messages log))))
       (if (and existing
                (string= (or (message-content existing) "") prompt))
           nil
           (progn
             (session-log-append
              log
              (make-message-event :message (make-system-message prompt)
                                  :delivery :normal))
             nil))))))

(defun runtime-create-agent (runtime
                             &key
                               context
                               provider-id
                               model
                               event-log
                               session-handle
                               system-prompt
                               (max-turns 8)
                               (streaming-p nil)
                               hooks)
  "Create an <AGENT> assembled from RUNTIME's tools, context, and managers.

EVENT-LOG and SESSION-HANDLE are supplied by the control host so durable
session creation/checkpointing remains host-owned."
  (check-type runtime <runtime>)
  (when (%runtime-closed-p runtime)
    (error 'runtime-error :reason "Runtime has been closed."))
  (unless context
    (setf context (runtime-context runtime)))
  (check-type context <context>)
  (let* ((log (or event-log (make-session-log)))
         (effective-system (%runtime-combine-system-prompt runtime system-prompt))
         (agent-system (%runtime-prepare-system-prompt log effective-system))
         (meter (make-token-meter-for-model (runtime-budget-registry runtime) model))
         (governor (make-context-governor
                    :token-meter meter
                    :compaction-policy (runtime-compaction-policy runtime)
                    :spill-policy (runtime-spill-policy runtime)
                    :content-store (runtime-content-store runtime)))
         (args (list :context context
                     :provider-id provider-id
                     :model model
                     :system-prompt agent-system
                     :event-log log
                     :tool-registry (runtime-tool-registry runtime)
                     :tool-executor (runtime-tool-executor runtime)
                     :context-controller governor
                     :streaming-p streaming-p
                     :max-turns max-turns)))
    (when session-handle
      (setf args (append args
                         (list :checkpoint-function
                               (make-session-checkpoint-function session-handle)))))
    (when hooks
      (setf args (append args (list :hooks hooks))))
    (let ((agent (apply #'make-agent args)))
      (when (runtime-workspace-instruction-loader runtime)
        (sync-workspace-instructions
         (runtime-workspace-instruction-loader runtime) log))
      (when (runtime-orchestration runtime)
        (orchestration-inject-skill-catalog (runtime-orchestration runtime) log))
      agent)))

(defun runtime-make-agent-factory (runtime)
  "Return an agent factory closure suitable for MAKE-CONTROL-HOST :AGENT-FACTORY."
  (check-type runtime <runtime>)
  (lambda (info)
    (runtime-create-agent
     runtime
     :context (getf info :context)
     :provider-id (getf info :provider-id)
     :model (getf info :model)
     :event-log (getf info :event-log)
     :session-handle (getf info :session-handle)
     :system-prompt (getf info :system-prompt)
     :max-turns (or (getf info :max-turns) 8)
     :streaming-p (not (null (getf info :streaming-p)))
     :hooks (getf info :hooks))))

(defun runtime-close (runtime)
  "Close runtime managers and mark RUNTIME closed. Idempotent."
  (check-type runtime <runtime>)
  (unless (%runtime-closed-p runtime)
    (when (runtime-mcp-manager runtime)
      (ignore-errors (mcp-manager-close (runtime-mcp-manager runtime))))
    (when (runtime-lsp-manager runtime)
      (ignore-errors (lsp-manager-close (runtime-lsp-manager runtime))))
    (when (runtime-execution runtime)
      (ignore-errors (advanced-execution-close (runtime-execution runtime))))
    (let ((manager (runtime-subagent-manager runtime)))
      (when manager
        (dolist (handle (subagent-manager-list manager))
          (when (not (eq (managed-subagent-status handle) :settled))
            (ignore-errors (subagent-cancel handle "Runtime closed."))))))
    (when (runtime-model-gateway runtime)
      (ignore-errors (gateway-close (runtime-model-gateway runtime))))
    (setf (%runtime-closed-p runtime) t))
  runtime)

(defun %runtime-sanitize-mcp-diagnostics (manager)
  (when manager
    (mapcar
     (lambda (entry)
       (list :id (getf entry :id)
             :transport (getf entry :transport)
             :loading-policy (getf entry :loading-policy)
             :status (getf entry :status)
             :ready-p (not (null (getf entry :ready-p)))
             :protocol-version (and (stringp (getf entry :protocol-version))
                                    (getf entry :protocol-version))
             :instructions-present-p
             (not (null (getf entry :instructions-present-p)))
             :tools (mapcar #'%runtime-name-string (getf entry :tools))
             :discovered-tools
             (mapcar #'%runtime-name-string (getf entry :discovered-tools))
             :filtered-tools
             (mapcar #'%runtime-name-string (getf entry :filtered-tools))
             :roots (copy-tree (getf entry :roots))
             :authorization (copy-tree (getf entry :authorization))
             :sampling-policy (getf entry :sampling-policy)
             :sampling-max-tokens (getf entry :sampling-max-tokens)
             :elicitation-policy (getf entry :elicitation-policy)
             :notification-count (or (getf entry :notification-count) 0)
             :last-error (getf entry :last-error)))
     (mcp-manager-diagnostics manager))))

(defun %runtime-sanitize-lsp-diagnostics (manager)
  (when manager
    (mapcar
     (lambda (entry)
       (list :id (getf entry :id)
             :command (getf entry :command)
             :language-id (getf entry :language-id)
             :workspace-roots (copy-list (getf entry :workspace-roots))
             :status (getf entry :status)
             :ready-p (not (null (getf entry :ready-p)))
             :open-documents (copy-tree (getf entry :open-documents))
             :last-error (getf entry :last-error)))
     (lsp-manager-diagnostics manager))))

(defun runtime-effective-config (runtime)
  "Return the effective configuration and live wiring summary for RUNTIME."
  (check-type runtime <runtime>)
  (append
   (runtime-config-effective-plist (runtime-config runtime))
   (list
    :closed-p (%runtime-closed-p runtime)
    :prompt-sections (mapcar #'prompt-section-name
                             (prompt-registry-sections
                              (runtime-prompt-registry runtime)))
    :registered-tools (mapcar #'%runtime-name-string
                              (tool-registry-ids
                               (runtime-tool-registry runtime)))
    :skills (let ((registry (runtime-skill-registry runtime)))
              (and registry
                   (mapcar #'%runtime-name-string
                           (skill-registry-ids registry))))
    :bundles (runtime-bundle-report runtime)
    :orchestration (runtime-orchestration-report runtime)
    :attachments (attachment-store-summary (runtime-attachment-store runtime))
    :execution (advanced-execution-report (runtime-execution runtime))
    :execution-service
    (let ((service (runtime-execution-service runtime)))
      (and service (execution-service-health service)))
    :security
    (let ((manager (runtime-security-manager runtime)))
      (and manager (list :name (security-manager-name manager)
                         :policies (mapcar #'lisp-harness.security:security-policy-id
                                           (lisp-harness.security:security-manager-policies manager)))))
    :mcp (%runtime-sanitize-mcp-diagnostics (runtime-mcp-manager runtime))
    :lsp (%runtime-sanitize-lsp-diagnostics (runtime-lsp-manager runtime))
    :model-gateway (and (runtime-model-gateway runtime)
                        (gateway-health (runtime-model-gateway runtime)))
    :capabilities (and (runtime-capability-registry runtime)
                       (runtime-capability-ids (runtime-capability-registry runtime)))
    :agent-manager (and (runtime-agent-manager runtime)
                        (agent-manager-report (runtime-agent-manager runtime))))))

(defun runtime-diagnostics (runtime)
  "Return deterministic, safe diagnostics for RUNTIME and its managers."
  (check-type runtime <runtime>)
  (let* ((mcp (%runtime-sanitize-mcp-diagnostics (runtime-mcp-manager runtime)))
         (lsp (%runtime-sanitize-lsp-diagnostics (runtime-lsp-manager runtime)))
         (issues
           (append
            (loop for entry in mcp
                  when (eq (getf entry :status) :error)
                    collect (list :kind :mcp
                                  :id (getf entry :id)
                                  :issue :startup-error
                                  :message (getf entry :last-error)))
            (loop for entry in lsp
                  when (eq (getf entry :status) :error)
                    collect (list :kind :lsp
                                  :id (getf entry :id)
                                  :issue :startup-error
                                  :message (getf entry :last-error))))))
    (list :ok (null issues)
          :closed-p (%runtime-closed-p runtime)
          :workspace-root (namestring (runtime-config-workspace-root
                                       (runtime-config runtime)))
          :workspace-directory (namestring (runtime-config-workspace-directory
                                            (runtime-config runtime)))
          :prompt-sections (mapcar #'prompt-section-name
                                   (prompt-registry-sections
                                    (runtime-prompt-registry runtime)))
          :tools (list :registered
                       (mapcar #'%runtime-name-string
                               (tool-registry-ids (runtime-tool-registry runtime)))
                       :enabled (copy-list
                                 (runtime-config-enabled-tools (runtime-config runtime)))
                       :disabled (copy-list
                                  (runtime-config-disabled-tools (runtime-config runtime))))
          :skills (let ((registry (runtime-skill-registry runtime)))
                    (and registry
                         (mapcar #'%runtime-name-string
                                 (skill-registry-ids registry))))
          :bundles (runtime-bundle-report runtime)
          :orchestration (runtime-orchestration-report runtime)
          :web (web-config-effective-plist (runtime-config-web (runtime-config runtime)))
          :attachments (attachment-store-summary (runtime-attachment-store runtime))
          :execution (advanced-execution-report (runtime-execution runtime))
          :execution-service
          (let ((service (runtime-execution-service runtime)))
            (and service (execution-service-health service)))
          :security
          (let ((manager (runtime-security-manager runtime)))
            (and manager (list :name (security-manager-name manager)
                               :policies (mapcar #'lisp-harness.security:security-policy-id
                                                 (lisp-harness.security:security-manager-policies manager)))))
          :mcp mcp
          :lsp lsp
          :model-gateway (and (runtime-model-gateway runtime)
                              (gateway-health (runtime-model-gateway runtime)))
          :issues issues)))

(defun %runtime-model-capability-data (capability)
  (when capability
    (model-capability-plist capability)))

(defun runtime-model-report (runtime &key provider-id model)
  "Return a safe, deterministic provider/model diagnostics plist for RUNTIME.

PROVIDER-ID defaults to the first registered provider. MODEL defaults to the
provider's configured model when discoverable. No credential material is
included; only availability is reported."
  (check-type runtime <runtime>)
  (let ((registered '())
        (registry nil))
    (handler-case
        (setf registry (context-provider-registry (runtime-context runtime)))
      (provider-registry-missing () nil))
    (when registry
      (setf registered (copy-list (provider-registry-ids registry))))
    (let* ((selected-id (or provider-id (first registered)))
           (provider (when (and registry selected-id)
                       (provider-registry-find registry selected-id)))
           (summary (when provider (provider-config-summary provider)))
           (configured-model (or model
                                 (and provider
                                      (handler-case (getf summary :model)
                                        (error () nil)))))
           (capabilities (when provider
                           (mapcar #'%runtime-model-capability-data
                                   (provider-model-capabilities provider))))
           (selected-capability nil)
           (selected-data nil))
      (when (and provider (stringp configured-model))
        (handler-case
            (setf selected-capability
                  (provider-model-capability provider configured-model))
          (error () nil)))
      (setf selected-data (%runtime-model-capability-data selected-capability))
      (let* ((config (runtime-config runtime))
             (cap-window (and selected-data (getf selected-data :context-window)))
             (effective-window (or cap-window (runtime-config-context-window config)))
             (provider-catalog (and provider
                                    (handler-case
                                        (provider-capability-catalog provider)
                                      (error () nil)))))
        (list
         :provider-id selected-id
         :registered-providers registered
         :provider-found-p (not (null provider))
         :model configured-model
         :summary summary
         :provider-catalog provider-catalog
         :credential-available-p (and provider
                                      (provider-credential-available-p provider))
         :capabilities capabilities
         :model-capability selected-data
         :reasoning-supported-p
         (and selected-data (getf selected-data :supports-reasoning-p))
         :reasoning-effort (and summary (getf summary :reasoning-effort))
         :context
         (list :configured-window (runtime-config-context-window config)
               :model-context-window cap-window
               :effective-window effective-window
               :output-reserve (runtime-config-output-reserve config)
               :pressure-threshold (runtime-config-pressure-threshold config)
               :critical-threshold (runtime-config-critical-threshold config)
               :keep-recent-turns (runtime-config-keep-recent-turns config)
               :keep-recent-events (runtime-config-keep-recent-events config)
               :prune-tool-results-p (runtime-config-prune-tool-results-p config)
               :max-summary-chars (runtime-config-max-summary-chars config))
         :available-models (mapcar (lambda (entry) (getf entry :model))
                                   capabilities))))))

(defun %runtime-prompt-section-data (entry include-prompt)
  (append
   (list :name (getf entry :name)
         :digest (getf entry :digest)
         :cacheable-p (getf entry :cacheable-p)
         :char-count (length (or (getf entry :text) ""))
         :metadata (copy-list (getf entry :metadata)))
   (when include-prompt
     (list :text (getf entry :text)))))

(defun %runtime-instruction-data (instruction include-content)
  (append
   (list :path (workspace-instruction-path instruction)
         :name (workspace-instruction-name instruction)
         :digest (workspace-instruction-digest instruction)
         :size (workspace-instruction-size instruction)
         :truncated-p (workspace-instruction-truncated-p instruction)
         :metadata (copy-list (workspace-instruction-metadata instruction)))
   (when include-content
     (list :content (workspace-instruction-content instruction)))))

(defun runtime-prompt-report (runtime &key include-prompt include-instructions refresh)
  "Return a safe report of assembled prompt sections and instruction sources.

When REFRESH is true, workspace instruction files are reloaded before reporting."
  (check-type runtime <runtime>)
  (let* ((config (runtime-config runtime))
         (snapshot (assemble-prompt (runtime-prompt-registry runtime)
                                    (runtime-context runtime)))
         (loader (runtime-workspace-instruction-loader runtime))
         (chain nil)
         (error-message nil))
    (when loader
      (handler-case
          (progn
            (when refresh
              (setf chain (refresh-workspace-instructions loader)))
            (setf chain (or chain
                            (workspace-instruction-loader-last-chain loader)))
            (unless chain
              (setf chain (refresh-workspace-instructions loader))))
        (error (condition)
          (setf error-message (princ-to-string condition)))))
    (let ((instructions (when chain
                          (workspace-instruction-chain-instructions chain))))
      (append
       (list
        :digest (prompt-snapshot-digest snapshot)
        :section-count (length (prompt-snapshot-sections snapshot))
        :sections (mapcar (lambda (entry)
                            (%runtime-prompt-section-data entry include-prompt))
                          (prompt-snapshot-sections snapshot))
        :notices (prompt-snapshot-notices snapshot)
        :workspace-root (namestring (runtime-config-workspace-root config))
        :workspace-directory (namestring (runtime-config-workspace-directory config))
        :instruction-filenames (copy-list (runtime-config-instruction-filenames config))
        :instruction-max-file-bytes (runtime-config-instruction-max-file-bytes config)
        :instruction-max-total-bytes (runtime-config-instruction-max-total-bytes config)
        :instruction-chain
        (when chain
          (list :root (namestring (workspace-instruction-chain-root chain))
                :directory (namestring (workspace-instruction-chain-directory chain))
                :digest (workspace-instruction-chain-digest chain)
                :truncated-p (workspace-instruction-chain-truncated-p chain)
                :instruction-count (length instructions)
                :instructions (mapcar (lambda (instruction)
                                        (%runtime-instruction-data
                                         instruction include-instructions))
                                      instructions)))
        :instruction-error error-message)
       (when include-prompt
         (list :prompt-text (prompt-snapshot-text snapshot)))))))

;;; Orchestration runtime accessors and helpers (M23)

(defun runtime-workflow-registry (runtime)
  "Return RUNTIME's workflow registry, or NIL."
  (check-type runtime <runtime>)
  (let ((orchestration (runtime-orchestration runtime)))
    (and orchestration (orchestration-runtime-workflow-registry orchestration))))

(defun runtime-subagent-manager (runtime)
  "Return RUNTIME's managed subagent manager, or NIL."
  (check-type runtime <runtime>)
  (let ((orchestration (runtime-orchestration runtime)))
    (and orchestration (orchestration-runtime-subagent-manager orchestration))))

(defun runtime-orchestration-report (runtime)
  "Return a safe orchestration report for RUNTIME, or NIL."
  (check-type runtime <runtime>)
  (let ((orchestration (runtime-orchestration runtime)))
    (and orchestration (orchestration-runtime-report orchestration))))

(defun runtime-reload-skill-catalog (runtime)
  "Reload RUNTIME's layered skill catalog and return RUNTIME."
  (check-type runtime <runtime>)
  (let ((orchestration (runtime-orchestration runtime)))
    (when orchestration
      (orchestration-reload-skill-catalog orchestration)))
  runtime)

(defun runtime-reload-skills (runtime)
  "Alias for RUNTIME-RELOAD-SKILL-CATALOG used by management reload UX."
  (runtime-reload-skill-catalog runtime))

(defun runtime-register-job (runtime id function &key (kind :task)
                                                   (output-limit 20) metadata
                                                   due-at interval)
  "Register a background job template on RUNTIME for session job managers."
  (check-type runtime <runtime>)
  (let ((orchestration (runtime-orchestration runtime)))
    (unless orchestration
      (%runtime-invalid "Runtime has no orchestration runtime."))
    (orchestration-register-job orchestration id function
                                :kind kind :output-limit output-limit
                                :metadata metadata :due-at due-at
                                :interval interval)))

(defun runtime-orchestration-state (runtime target)
  "Return durable orchestration projections for TARGET under RUNTIME."
  (check-type runtime <runtime>)
  (let ((orchestration (runtime-orchestration runtime)))
    (unless orchestration
      (%runtime-invalid "Runtime has no orchestration runtime."))
    (project-orchestration-state target)))


(defun runtime-skill-text (runtime identifier)
  "Return full instruction text for skill IDENTIFIER, or signal UNKNOWN-SKILL."
  (check-type runtime <runtime>)
  (let ((orchestration (runtime-orchestration runtime)))
    (unless orchestration
      (%runtime-invalid "Runtime has no orchestration runtime."))
    (orchestration-skill-text orchestration identifier)))


(defun runtime-register-workflow (runtime workflow)
  "Register or replace WORKFLOW in RUNTIME's workflow registry and return it."
  (check-type runtime <runtime>)
  (let ((orchestration (runtime-orchestration runtime)))
    (unless orchestration
      (%runtime-invalid "Runtime has no orchestration runtime."))
    (orchestration-register-workflow orchestration workflow)))

(defun runtime-bundle-report (runtime)
  "Return enabled/disabled bundle metadata for RUNTIME."
  (check-type runtime <runtime>)
  (let* ((config (runtime-config runtime))
         (enabled (runtime-config-enabled-bundles config))
         (disabled (runtime-config-disabled-bundles config)))
    (list :enabled (copy-list enabled)
          :disabled (copy-list disabled)
          :definitions (runtime-bundle-definitions))))

(defun %runtime-remove-tool-ids (runtime tool-ids)
  (let ((registry (runtime-tool-registry runtime))
        (executor (runtime-tool-executor runtime)))
    (dolist (tool-id tool-ids)
      (ignore-errors (tool-registry-remove registry tool-id))
      (ignore-errors (tool-executor-unregister executor tool-id))
      (ignore-errors (tool-executor-remove-permission executor tool-id)))
    runtime))

(defun %runtime-restart-mcp-manager (runtime server-configs)
  (let ((manager (make-mcp-manager
                  :servers server-configs
                  :prompt-registry (runtime-prompt-registry runtime)
                  :sampling-handler (runtime-mcp-sampling-handler runtime))))
    (mcp-manager-start manager
                       :registry (runtime-tool-registry runtime)
                       :executor (runtime-tool-executor runtime))
    manager))

(defun %runtime-restart-lsp-manager (runtime server-configs)
  (let ((manager (make-lsp-manager :servers server-configs)))
    (lsp-manager-start manager
                       :registry (runtime-tool-registry runtime)
                       :executor (runtime-tool-executor runtime))
    manager))

(defun runtime-reload-mcp (runtime)
  "Reload configured MCP servers, replacing the manager and its tools.

The previous manager is closed only after its tools are removed; if creating
the replacement manager signals an error, the previous configuration is started
again and a safe reload report is returned."
  (check-type runtime <runtime>)
  (let* ((config (runtime-config runtime))
         (server-configs (runtime-config-mcp-servers config))
         (old-manager (runtime-mcp-manager runtime)))
    (cond
      ((not (runtime-config-bundle-enabled-p config :mcp))
       (list :reloaded-p nil :reason :bundle-disabled :kind :mcp :diagnostics '()))
      ((null server-configs)
       (list :reloaded-p nil :reason :not-configured :kind :mcp :diagnostics '()))
      (t
       (let ((old-tools (and old-manager (mcp-manager-tools old-manager))))
         (when old-manager (ignore-errors (mcp-manager-close old-manager)))
         (%runtime-remove-tool-ids runtime old-tools)
         (handler-case
             (let ((new-manager (%runtime-restart-mcp-manager runtime server-configs)))
               (setf (slot-value runtime 'mcp-manager) new-manager)
               (%runtime-apply-tool-filter runtime)
               (let ((diagnostics (%runtime-sanitize-mcp-diagnostics new-manager)))
                 (list :reloaded-p t :kind :mcp :diagnostics diagnostics
                       :ok (every (lambda (entry)
                                    (not (eq :error (getf entry :status))))
                                  diagnostics))))
           (error (condition)
             (let ((current-tools
                     (loop for tool-id in (tool-registry-ids (runtime-tool-registry runtime))
                           for name = (string-upcase (symbol-name tool-id))
                           when (and (>= (length name) 5)
                                     (string= "MCP__" name :end2 5))
                             collect tool-id)))
               (%runtime-remove-tool-ids runtime current-tools))
             (let ((restored nil)
                   (rollback-error nil))
               (handler-case
                   (setf restored (%runtime-restart-mcp-manager runtime server-configs))
                 (error (rollback-condition)
                   (setf rollback-error (princ-to-string rollback-condition))))
               (setf (slot-value runtime 'mcp-manager) restored)
               (%runtime-apply-tool-filter runtime)
               (list :reloaded-p nil
                     :rolled-back-p (not (null restored))
                     :reload-failed-p t
                     :kind :mcp
                     :error (princ-to-string condition)
                     :rollback-error rollback-error
                     :diagnostics (and restored
                                       (%runtime-sanitize-mcp-diagnostics restored)))))))))))

(defun runtime-reload-lsp (runtime)
  "Reload configured LSP servers, replacing the manager and navigation tools."
  (check-type runtime <runtime>)
  (let* ((config (runtime-config runtime))
         (server-configs (runtime-config-lsp-servers config))
         (old-manager (runtime-lsp-manager runtime))
         (lsp-tool-ids (mapcar #'tool-definition-id
                               (lsp-tool-definitions))))
    (cond
      ((not (runtime-config-bundle-enabled-p config :lsp))
       (list :reloaded-p nil :reason :bundle-disabled :kind :lsp :diagnostics '()))
      ((null server-configs)
       (list :reloaded-p nil :reason :not-configured :kind :lsp :diagnostics '()))
      (t
       (when old-manager (ignore-errors (lsp-manager-close old-manager)))
       (%runtime-remove-tool-ids runtime lsp-tool-ids)
       (handler-case
           (let ((new-manager (%runtime-restart-lsp-manager runtime server-configs)))
             (setf (slot-value runtime 'lsp-manager) new-manager)
             (%runtime-apply-tool-filter runtime)
             (let ((diagnostics (%runtime-sanitize-lsp-diagnostics new-manager)))
               (list :reloaded-p t :kind :lsp :diagnostics diagnostics
                     :ok (every (lambda (entry)
                                  (not (eq :error (getf entry :status))))
                                diagnostics))))
         (error (condition)
           (%runtime-remove-tool-ids runtime lsp-tool-ids)
           (let ((restored nil)
                 (rollback-error nil))
             (handler-case
                 (setf restored (%runtime-restart-lsp-manager runtime server-configs))
               (error (rollback-condition)
                 (setf rollback-error (princ-to-string rollback-condition))))
             (setf (slot-value runtime 'lsp-manager) restored)
             (%runtime-apply-tool-filter runtime)
             (list :reloaded-p nil
                   :rolled-back-p (not (null restored))
                   :reload-failed-p t
                   :kind :lsp
                   :error (princ-to-string condition)
                   :rollback-error rollback-error
                   :diagnostics (and restored
                                     (%runtime-sanitize-lsp-diagnostics restored))))))))))
