(in-package #:ailh-runtime)

;;; Runtime prompt, diagnostics, report, and reload helpers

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

(defun runtime-agents (runtime)
  "Return the agents created by RUNTIME in creation order."
  (check-type runtime runtime)
  (with-lock ((%runtime-agents-lock runtime))
    (copy-list (%runtime-agents runtime))))

(defun %runtime-track-agent (runtime agent)
  (with-lock ((%runtime-agents-lock runtime))
    (setf (%runtime-agents runtime)
          (append (%runtime-agents runtime) (list agent))))
  agent)

(defun %runtime-next-agent-name (runtime)
  (with-lock ((%runtime-agents-lock runtime))
    (incf (%runtime-agent-sequence runtime))
    (format nil "agent-~D" (%runtime-agent-sequence runtime))))

(defun %runtime-effective-parent-scope (runtime)
  "Return RUNTIME's configured scope or the scope attached to its registries."
  (or (%runtime-scope runtime)
      (let ((registry (runtime-prompt-registry runtime)))
        (and registry (prompt-registry-scope registry)))
      (let ((registry (runtime-tool-registry runtime)))
        (and registry (tool-registry-scope registry)))))

(defun runtime-create-agent (runtime
                             &key
                               context
                               scope
                               provider-id
                               model
                               event-log
                               session-handle
                               system-prompt
                               (max-turns nil max-turns-supplied-p)
                               (streaming-p nil streaming-p-supplied-p)
                               temperature
                               max-tokens
                               hooks
                               preset
                               preset-overrides)
  "Create an AGENT assembled from RUNTIME's tools, context, and managers.

EVENT-LOG and SESSION-HANDLE are supplied by the control host so durable
session creation/checkpointing remains host-owned. Each agent receives a child
context and a child scope under SCOPE (or RUNTIME's configured scope), layering
scoped :TOOL, :PROMPT, :SKILL, and :PROVIDER plugin contributions and optional
AGENT-PRESET contributions without leaking them to sibling agents. The child
scope and context are owned by the agent and disposed by DISPOSE-AGENT or when
the runtime closes.

PRESET and PRESET-OVERRIDES may be AGENT-PRESET instances or property lists;
explicit keyword arguments take precedence over preset fields."
  (check-type runtime runtime)
  (when (%runtime-closed-p runtime)
    (error 'runtime-error :reason "Runtime has been closed."))
  (unless context
    (setf context (runtime-context runtime)))
  (check-type context context)
  (when (and scope
             (not (and (typep scope 'scope) (not (scope-disposed-p scope)))))
    (error 'invalid-runtime-config
           :reason (format nil "Scope must be NIL or a live SCOPE, got ~S." scope)))
  (let* ((effective-preset
           (%merge-agent-presets
            (%merge-agent-presets (runtime-agent-preset runtime)
                                  (%coerce-agent-preset preset))
            (%coerce-agent-preset preset-overrides)))
         (effective-provider-id
           (or provider-id
               (and effective-preset (agent-preset-provider-id effective-preset))))
         (effective-model
           (or model
               (and effective-preset (agent-preset-model effective-preset))))
         (effective-system-prompt
           (or system-prompt
               (and effective-preset (agent-preset-system-prompt effective-preset))))
         (effective-max-turns
           (if max-turns-supplied-p
               max-turns
               (or (and effective-preset (agent-preset-max-turns effective-preset))
                   24)))
         (effective-streaming-p
           (if streaming-p-supplied-p
               streaming-p
               (and effective-preset
                    (agent-preset-streaming-p effective-preset))))
         (effective-temperature
           (or temperature
               (and effective-preset (agent-preset-temperature effective-preset))))
         (effective-max-tokens
           (or max-tokens
               (and effective-preset (agent-preset-max-tokens effective-preset))))
         (parent-scope (or scope (%runtime-effective-parent-scope runtime))))
    (when (and parent-scope (scope-disposed-p parent-scope))
      (error 'invalid-runtime-config
             :reason (format nil "Scope must be NIL or a live SCOPE, got ~S."
                             parent-scope)))
    (let* ((agent-context (context-child context))
           (agent-scope nil)
           (agent nil))
      (handler-case
          (progn
            (setf agent-scope
                  (make-scope :parent parent-scope
                              :name (%runtime-next-agent-name runtime)
                              :context agent-context
                              :dispose-context-p t))
            (let* ((log (or event-log (make-session-log)))
                   (scope-state (%runtime-prepare-agent-scope
                                 runtime agent-context agent-scope
                                 effective-system-prompt effective-preset))
                   (prompt-registry
                     (%agent-scope-state-prompt-registry scope-state))
                   (tool-registry
                     (%agent-scope-state-tool-registry scope-state))
                   (effective-system
                     (%runtime-combine-system-prompt
                      runtime effective-system-prompt prompt-registry agent-context))
                   (agent-system (%runtime-prepare-system-prompt log effective-system))
                   (effective-hooks
                     (%runtime-merge-scope-hooks hooks scope-state log))
                   (meter
                     (make-token-meter
                      :model effective-model
                      :budget (%runtime-context-budget-for-model
                               runtime effective-model
                               :provider-id effective-provider-id)))
                   (governor
                     (make-context-governor
                      :token-meter meter
                      :compaction-policy (runtime-compaction-policy runtime)
                      :spill-policy (runtime-spill-policy runtime)
                      :content-store (runtime-content-store runtime)))
                   (args
                     (list :context agent-context
                           :provider-id effective-provider-id
                           :model effective-model
                           :system-prompt agent-system
                           :event-log log
                           :scope agent-scope
                           :owns-scope-p t
                           :owns-context-p t
                           :tool-registry tool-registry
                           :tool-executor (runtime-tool-executor runtime)
                           :context-controller governor
                           :streaming-p effective-streaming-p
                           :max-turns effective-max-turns
                           :temperature effective-temperature
                           :max-tokens effective-max-tokens)))
              (when session-handle
                (setf args (append args
                                   (list :checkpoint-function
                                         (make-session-checkpoint-function
                                          session-handle)))))
              (when effective-hooks
                (setf args (append args (list :hooks effective-hooks))))
              (let* ((loop (context-get agent-context +agent-loop-context-key+ nil))
                     (created
                       (if (typep loop 'agent-loop)
                           (apply #'agent-loop-build-runtime loop args)
                           (apply #'make-agent args))))
                (setf agent created)
                (when (runtime-workspace-instruction-loader runtime)
                  (sync-workspace-instructions
                   (runtime-workspace-instruction-loader runtime) log))
                (%runtime-inject-scoped-skill-catalog scope-state log)
                (%runtime-track-agent runtime created))))
        (error (condition)
          (if agent
              (handler-case
                  (dispose-agent agent)
                (error () nil))
              (progn
                (when agent-scope
                  (handler-case
                      (scope-dispose agent-scope :signal-errors nil)
                    (error () nil)))
                (unless (context-disposed-p agent-context)
                  (handler-case
                      (context-dispose agent-context)
                    (error () nil)))))
          (error condition))))))

(defun runtime-make-agent-factory (runtime)
  "Return an agent factory closure suitable for MAKE-CONTROL-HOST :AGENT-FACTORY."
  (check-type runtime runtime)
  (lambda (info)
    (runtime-create-agent
     runtime
     :context (getf info :context)
     :scope (getf info :scope)
     :provider-id (getf info :provider-id)
     :model (getf info :model)
     :event-log (getf info :event-log)
     :session-handle (getf info :session-handle)
     :system-prompt (getf info :system-prompt)
     :max-turns (or (getf info :max-turns) 24)
     :streaming-p (not (null (getf info :streaming-p)))
     :hooks (getf info :hooks)
     :preset (getf info :preset)
     :preset-overrides (getf info :preset-overrides))))

(defun runtime-close (runtime)
  "Close runtime managers and mark RUNTIME closed. Idempotent."
  (check-type runtime runtime)
  (unless (%runtime-closed-p runtime)
    (let ((agents (runtime-agents runtime)))
      (dolist (agent agents)
        (ailh-kernel:with-cleanup-errors-ignored
          (dispose-agent agent)))
      (with-lock ((%runtime-agents-lock runtime))
        (setf (%runtime-agents runtime) '())))
    (when (runtime-mcp-manager runtime)
      (ailh-kernel:with-cleanup-errors-ignored
       (mcp-manager-close (runtime-mcp-manager runtime))))
    (when (runtime-lsp-manager runtime)
      (ailh-kernel:with-cleanup-errors-ignored
       (lsp-manager-close (runtime-lsp-manager runtime))))
    (when (runtime-execution runtime)
      (ailh-kernel:with-cleanup-errors-ignored
       (advanced-execution-close (runtime-execution runtime))))
    (let ((manager (runtime-subagent-manager runtime)))
      (when manager
        (dolist (handle (subagent-manager-list manager))
          (when (not (eq (managed-subagent-status handle) :settled))
            (ailh-kernel:with-cleanup-errors-ignored
       (subagent-cancel handle "Runtime closed."))))))
    (when (runtime-model-gateway runtime)
      (ailh-kernel:with-cleanup-errors-ignored
       (gateway-close (runtime-model-gateway runtime))))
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
  (check-type runtime runtime)
  (let ((config-plist (runtime-config-effective-plist (runtime-config runtime))))
    (when (runtime-web-config runtime)
      (setf (getf config-plist :web)
            (web-config-effective-plist (runtime-web-config runtime))))
    (append
   config-plist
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
                         :policies (mapcar #'ailh-security:security-policy-id
                                           (ailh-security:security-manager-policies manager)))))
    :mcp (%runtime-sanitize-mcp-diagnostics (runtime-mcp-manager runtime))
    :lsp (%runtime-sanitize-lsp-diagnostics (runtime-lsp-manager runtime))
    :model-gateway (and (runtime-model-gateway runtime)
                        (gateway-health (runtime-model-gateway runtime)))
    :capabilities (and (runtime-capability-registry-of runtime)
                       (runtime-capability-ids (runtime-capability-registry-of runtime)))
    :agent-manager (and (runtime-agent-manager runtime)
                        (agent-manager-report (runtime-agent-manager runtime)))))))

(defun %runtime-environment-credential-available-p (env-name)
  (and (stringp env-name)
       (plusp (length env-name))
       (handler-case
           (let ((value (environment-variable env-name)))
             (and (stringp value) (plusp (length value))))
         (error () nil))))

(defun %runtime-web-backend-name (backend)
  (if backend (symbol-name backend) "NONE"))

(defun %runtime-web-readiness (runtime)
  "Return sanitized readiness information for web fetch and search."
  (let* ((config (runtime-config runtime))
         (web (or (runtime-web-config runtime)
                  (runtime-config-web config)))
         (enabled-p (web-config-enabled-p web))
         (backend (web-config-search-backend web))
         (endpoint (web-config-search-endpoint web))
         (env-name (web-config-search-api-key-env web))
         (network-allowed-p
           (or (eq (runtime-config-sandbox-mode config) :danger-full-access)
               (runtime-config-allow-network-p config)))
         (tool-names (mapcar #'%runtime-name-string
                             (tool-registry-ids (runtime-tool-registry runtime))))
         (fetch-tool-available-p (not (null (member "WEB_FETCH" tool-names :test #'string=))))
         (search-tool-available-p (not (null (member "WEB_SEARCH" tool-names :test #'string=))))
         (injected-p (not (null (runtime-web-search-function-p runtime))))
         (credential-available-p
           (and (member backend '(:tavily :brave) :test #'eq)
                (%runtime-environment-credential-available-p env-name)))
         (fetch
           (cond
             ((not enabled-p)
              (list :status :disabled :ready-p nil :degraded-p nil
                    :reason :web-disabled
                    :message "Web tools are disabled by :WEB :ENABLED NIL."))
             ((not fetch-tool-available-p)
              (list :status :disabled :ready-p nil :degraded-p nil
                    :reason :tool-disabled
                    :message "web_fetch is disabled by :ENABLED-TOOLS/:DISABLED-TOOLS."))
             ((not network-allowed-p)
              (list :status :network-disabled :ready-p nil :degraded-p nil
                    :reason :network-disabled
                    :message "Network access is disabled (:ALLOW-NETWORK-P NIL or sandbox mode); web_fetch calls will be denied by sandbox policy."))
             (t
              (list :status :ready :ready-p t :degraded-p nil :reason nil
                    :message "web_fetch is ready."))))
         (search
           (append
            (list :backend backend
                  :credential-env env-name
                  :credential-available-p credential-available-p
                  :injected-function-p injected-p
                  :network-allowed-p network-allowed-p)
            (cond
              ((not enabled-p)
               (list :status :disabled :ready-p nil :degraded-p nil
                     :reason :web-disabled
                     :message "Web tools are disabled by :WEB :ENABLED NIL."))
              ((not search-tool-available-p)
               (list :status :disabled :ready-p nil :degraded-p nil
                     :reason :tool-disabled
                     :message "web_search is disabled by :ENABLED-TOOLS/:DISABLED-TOOLS."))
              (injected-p
               (if network-allowed-p
                   (list :status :ready :ready-p t :degraded-p nil
                         :reason :injected-function
                         :message "web_search uses an injected search function.")
                   (list :status :degraded :ready-p nil :degraded-p t
                         :reason :network-disabled
                         :message "web_search has an injected search function but network access is disabled; calls will be denied by sandbox policy.")))
              ((eq backend :none)
               (list :status :unconfigured :ready-p nil :degraded-p nil
                     :reason :backend-none
                     :message "Web search backend is :NONE; configure :TAVILY or :BRAVE with :SEARCH-ENDPOINT and :SEARCH-API-KEY-ENV, inject :WEB-SEARCH-FUNCTION, or add a search MCP server."))
              ((or (null endpoint) (null env-name))
               (list :status :degraded :ready-p nil :degraded-p t
                     :reason :backend-incomplete
                     :message (format nil "Web search backend ~A is configured but :SEARCH-ENDPOINT or :SEARCH-API-KEY-ENV is missing."
                                      (%runtime-web-backend-name backend))))
              ((not network-allowed-p)
               (list :status :degraded :ready-p nil :degraded-p t
                     :reason :network-disabled
                     :message (format nil "Web search backend ~A is configured but network access is disabled (:ALLOW-NETWORK-P NIL or sandbox mode)."
                                      (%runtime-web-backend-name backend))))
              ((not credential-available-p)
               (list :status :degraded :ready-p nil :degraded-p t
                     :reason :credential-missing
                     :message (format nil "Web search backend ~A is not ready: credential environment variable ~A is not set."
                                      (%runtime-web-backend-name backend) env-name)))
              (t
               (list :status :ready :ready-p t :degraded-p nil :reason nil
                     :message (format nil "Web search backend ~A is ready."
                                      (%runtime-web-backend-name backend))))))))
    (list :enabled-p enabled-p
          :network-allowed-p network-allowed-p
          :web-fetch-tool-available-p fetch-tool-available-p
          :web-search-tool-available-p search-tool-available-p
          :fetch fetch
          :search search)))

(defun %runtime-mcp-readiness (mcp)
  (mapcar
   (lambda (entry)
     (let* ((status (getf entry :status))
            (ready-p (not (null (getf entry :ready-p))))
            (lazy-p (eq status :lazy))
            (usable-p (or ready-p lazy-p))
            (degraded-p (not usable-p))
            (reason (cond
                      (ready-p nil)
                      (lazy-p :lazy-loading)
                      ((eq status :error) :startup-error)
                      (t :not-ready)))
            (message (cond
                       (ready-p nil)
                       (lazy-p "Tools load on demand.")
                       ((eq status :error)
                        (or (getf entry :last-error)
                            "MCP server failed to start."))
                       (t
                        (format nil "MCP server status is ~(~A~)." status)))))
       (list :id (getf entry :id)
             :status status
             :ready-p ready-p
             :lazy-p lazy-p
             :usable-p usable-p
             :degraded-p degraded-p
             :reason reason
             :message message)))
   mcp))

(defun runtime-diagnostics (runtime)
  "Return deterministic, safe diagnostics for RUNTIME and its managers."
  (check-type runtime runtime)
  (let* ((mcp (%runtime-sanitize-mcp-diagnostics (runtime-mcp-manager runtime)))
         (lsp (%runtime-sanitize-lsp-diagnostics (runtime-lsp-manager runtime)))
         (mcp-readiness (%runtime-mcp-readiness mcp))
         (web-readiness (%runtime-web-readiness runtime))
         (web-search (getf web-readiness :search))
         (issues
           (append
            (loop for entry in mcp
                  for status = (getf entry :status)
                  unless (member status '(:ready :lazy :stopped) :test #'eq)
                    collect (list :kind :mcp
                                  :id (getf entry :id)
                                  :issue (if (eq status :error)
                                             :startup-error
                                             :not-ready)
                                  :status status
                                  :message (or (getf entry :last-error)
                                               (format nil "MCP server status is ~(~A~)."
                                                       status))))
            (loop for entry in lsp
                  when (eq (getf entry :status) :error)
                    collect (list :kind :lsp
                                  :id (getf entry :id)
                                  :issue :startup-error
                                  :message (getf entry :last-error)))
            (when (getf web-search :degraded-p)
              (list (list :kind :web-search
                          :id (getf web-search :backend)
                          :issue (getf web-search :reason)
                          :message (getf web-search :message)))))))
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
          :web (web-config-effective-plist (or (runtime-web-config runtime)
                                                (runtime-config-web (runtime-config runtime))))
          :readiness (list :ok (null issues)
                           :mcp mcp-readiness
                           :web web-readiness)
          :attachments (attachment-store-summary (runtime-attachment-store runtime))
          :execution (advanced-execution-report (runtime-execution runtime))
          :execution-service
          (let ((service (runtime-execution-service runtime)))
            (and service (execution-service-health service)))
          :security
          (let ((manager (runtime-security-manager runtime)))
            (and manager (list :name (security-manager-name manager)
                               :policies (mapcar #'ailh-security:security-policy-id
                                                 (ailh-security:security-manager-policies manager)))))
          :mcp mcp
          :lsp lsp
          :model-gateway (and (runtime-model-gateway runtime)
                              (gateway-health (runtime-model-gateway runtime)))
          :agents (mapcar
                   (lambda (agent)
                     (let ((agent-scope (agent-scope agent)))
                       (list :scope-name
                             (and agent-scope
                                  (princ-to-string
                                   (ailh-kernel:scope-name agent-scope)))
                             :disposed-p (agent-disposed-p agent)
                             :scope-disposed-p
                             (and agent-scope
                                  (scope-disposed-p agent-scope)))))
                   (runtime-agents runtime))
          :issues issues)))

(defun %runtime-model-capability-data (capability)
  (when capability
    (model-capability-plist capability)))

(defun runtime-model-report (runtime &key provider-id model refresh-models)
  "Return a safe, deterministic provider/model diagnostics plist for RUNTIME.

PROVIDER-ID defaults to the first registered provider. MODEL defaults to the
provider's configured model when discoverable. When REFRESH-MODELS is true,
HTTP providers may query their remote models endpoint. No credential material
is included; only availability is reported."
  (check-type runtime runtime)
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
             (configured-window (runtime-config-context-window config))
             (explicit-window-p
               (runtime-config-context-window-explicit-p config))
             (effective-window
               (%runtime-effective-context-window config cap-window))
             (capped-p (and cap-window explicit-window-p
                            (> configured-window cap-window)))
             (window-source
               (cond
                 ((null cap-window) (if explicit-window-p :profile :default))
                 ((and explicit-window-p (<= configured-window cap-window))
                  :profile)
                 (explicit-window-p :model-capability-capped)
                 (t :model-capability)))
             (provider-catalog (and provider
                                    (handler-case
                                        (provider-capability-catalog provider)
                                      (error () nil))))
           (model-list (when provider
                         (handler-case
                             (provider-list-models provider :refresh refresh-models)
                           (error (condition)
                             (if refresh-models
                                 (error condition)
                                 nil)))))
           (available-models
             (or (getf model-list :available-models)
                 (mapcar (lambda (entry) (getf entry :model)) capabilities))))
        (list
         :provider-id selected-id
         :registered-providers registered
         :provider-found-p (not (null provider))
         :model configured-model
         :summary summary
         :provider-catalog provider-catalog
         :models (getf model-list :models)
         :model-list-source (or (getf model-list :source)
                                (and capabilities :catalog))
         :model-list-remote-p (getf model-list :remote-p)
         :model-list-count (or (getf model-list :model-count)
                               (length capabilities))
         :credential-available-p (and provider
                                      (provider-credential-available-p provider))
         :capabilities capabilities
         :model-capability selected-data
         :reasoning-supported-p
         (and selected-data (getf selected-data :supports-reasoning-p))
         :reasoning-effort (and summary (getf summary :reasoning-effort))
         :context
         (list :configured-window configured-window
               :configured-explicit-p explicit-window-p
               :model-context-window cap-window
               :effective-window effective-window
               :budget-source window-source
               :capped-p capped-p
               :output-reserve (runtime-config-output-reserve config)
               :pressure-threshold (runtime-config-pressure-threshold config)
               :critical-threshold (runtime-config-critical-threshold config)
               :keep-recent-turns (runtime-config-keep-recent-turns config)
               :keep-recent-events (runtime-config-keep-recent-events config)
               :prune-tool-results-p (runtime-config-prune-tool-results-p config)
               :max-summary-chars (runtime-config-max-summary-chars config))
         :available-models available-models)))))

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
  (check-type runtime runtime)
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
  (check-type runtime runtime)
  (let ((orchestration (runtime-orchestration runtime)))
    (and orchestration (orchestration-runtime-workflow-registry orchestration))))

(defun runtime-subagent-manager (runtime)
  "Return RUNTIME's managed subagent manager, or NIL."
  (check-type runtime runtime)
  (let ((orchestration (runtime-orchestration runtime)))
    (and orchestration (orchestration-runtime-subagent-manager orchestration))))

(defun runtime-orchestration-report (runtime)
  "Return a safe orchestration report for RUNTIME, or NIL."
  (check-type runtime runtime)
  (let ((orchestration (runtime-orchestration runtime)))
    (and orchestration (orchestration-runtime-report orchestration))))

(defun runtime-reload-skill-catalog (runtime)
  "Reload RUNTIME's layered skill catalog and return RUNTIME."
  (check-type runtime runtime)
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
  (check-type runtime runtime)
  (let ((orchestration (runtime-orchestration runtime)))
    (unless orchestration
      (%runtime-invalid "Runtime has no orchestration runtime."))
    (orchestration-register-job orchestration id function
                                :kind kind :output-limit output-limit
                                :metadata metadata :due-at due-at
                                :interval interval)))

(defun runtime-orchestration-state (runtime target)
  "Return durable orchestration projections for TARGET under RUNTIME."
  (check-type runtime runtime)
  (let ((orchestration (runtime-orchestration runtime)))
    (unless orchestration
      (%runtime-invalid "Runtime has no orchestration runtime."))
    (project-orchestration-state target)))


(defun runtime-skill-text (runtime identifier)
  "Return full instruction text for skill IDENTIFIER, or signal UNKNOWN-SKILL."
  (check-type runtime runtime)
  (let ((orchestration (runtime-orchestration runtime)))
    (unless orchestration
      (%runtime-invalid "Runtime has no orchestration runtime."))
    (orchestration-skill-text orchestration identifier)))


(defun runtime-register-workflow (runtime workflow)
  "Register or replace WORKFLOW in RUNTIME's workflow registry and return it."
  (check-type runtime runtime)
  (let ((orchestration (runtime-orchestration runtime)))
    (unless orchestration
      (%runtime-invalid "Runtime has no orchestration runtime."))
    (orchestration-register-workflow orchestration workflow)))

(defun runtime-bundle-report (runtime)
  "Return enabled/disabled bundle metadata for RUNTIME."
  (check-type runtime runtime)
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
      (ailh-kernel:with-cleanup-errors-ignored
       (tool-registry-remove registry tool-id))
      (ailh-kernel:with-cleanup-errors-ignored
       (tool-executor-unregister executor tool-id))
      (ailh-kernel:with-cleanup-errors-ignored
       (tool-executor-remove-permission executor tool-id)))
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
  (check-type runtime runtime)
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
         (when old-manager (ailh-kernel:with-cleanup-errors-ignored
       (mcp-manager-close old-manager)))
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
  (check-type runtime runtime)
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
       (when old-manager (ailh-kernel:with-cleanup-errors-ignored
       (lsp-manager-close old-manager)))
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
