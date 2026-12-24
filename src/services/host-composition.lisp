(in-package #:ailh-services)

;;; Capability host composition and kernel-service resolution for host modes

(defparameter +host-service-contract-version+ "1.0"
  "Contract version for host-provided services resolved through the bootstrap host.")

(defparameter +host-control-plane-service-id+ :host/control-plane
  "Kernel service id for the host control plane.")

(defparameter +host-session-backend-service-id+ :host/session-backend
  "Kernel service id for the host session backend.")

(defparameter +host-runtime-service-id+ :host/runtime
  "Kernel service id for the host runtime.")

(defparameter +host-control-host-factory-service-id+ :host/control-host-factory
  "Kernel service id for the factory that composes control hosts on demand.")

(defun compose-host-control-plane ()
  "Create the control plane used by a composed headless host."
  (make-control-plane))

(defun compose-host-session-backend (directory)
  "Create a file session backend for DIRECTORY, or a memory backend when NIL."
  (application-make-session-backend directory))

(defun compose-host-runtime (context &key config id scope
                                       service-registry
                                       mcp-sampling-provider mcp-sampling-model)
  "Create the runtime for CONTEXT from CONFIG or a default config named ID.

SCOPE optionally supplies the runtime root scope used to resolve scoped
plugin contributions for agents created without an explicit agent scope.
SERVICE-REGISTRY optionally supplies the kernel service registry used to
resolve plugin-provided core services through their service contracts."
  (apply #'make-runtime
         :context context
         :scope scope
         :service-registry service-registry
         :config (or config (make-runtime-config :id (or id "default")))
         (append (when mcp-sampling-provider
                   (list :mcp-sampling-provider mcp-sampling-provider))
                 (when mcp-sampling-model
                   (list :mcp-sampling-model mcp-sampling-model)))))

(defun %host-service-provider-rows (plugin-states)
  (mapcar (lambda (state)
            (list :plugin-id (getf state :id)
                  :status (getf state :status)
                  :service-providers (copy-tree (getf state :service-providers))
                  :service-contracts (copy-tree (getf state :service-contracts))))
          plugin-states))

(defun %host-waiting-reason-rows (plugin-states)
  (loop for state in plugin-states
        for waiting = (copy-tree (getf state :waiting-reasons))
        for degraded = (copy-tree (getf state :degraded-reasons))
        when (or waiting degraded)
          collect (list :plugin-id (getf state :id)
                        :status (getf state :status)
                        :waiting-reasons waiting
                        :degraded-reasons degraded)))

(defun %inspect-object-type-name (value)
  (let ((type (type-of value)))
    (cond
      ((symbolp type) (symbol-name type))
      ((and (consp type) (symbolp (car type))) (symbol-name (car type)))
      (t "OBJECT"))))

(defun %inspect-safe-value (value &optional (depth 0))
  "Return a detached printable/wire-safe copy of VALUE for public inspect output.

Opaque objects are represented by a stable type marker without identity or
memory addresses so repeated inspect calls remain equal and serializable."
  (when (> depth 64)
    (return-from %inspect-safe-value "[truncated]"))
  (cond
    ((or (null value) (eq value t) (keywordp value)) value)
    ((stringp value) (copy-seq value))
    ((numberp value) value)
    ((characterp value) (string value))
    ((pathnamep value) (namestring value))
    ((symbolp value)
     (intern (string-upcase (symbol-name value)) :keyword))
    ((consp value)
     (let ((length (handler-case (list-length value) (error () nil))))
       (if (and length (<= length 100000))
           (mapcar (lambda (item) (%inspect-safe-value item (1+ depth)))
                   value)
           (format nil "#<LIST>"))))
    (t (format nil "#<~A>" (%inspect-object-type-name value)))))

(defun %host-environment-inspect-data (host)
  "Return public inspect/diagnostics data for bootstrap HOST."
  (let* ((kernel (bootstrap-host-kernel host))
         (snapshot (and kernel (make-kernel-snapshot kernel)))
         (plugin-states (and snapshot (kernel-snapshot-plugin-states snapshot)))
         (plugin-tree (or (bootstrap-host-profile-plugin-tree host)
                          (bootstrap-plugin-tree host)))
         (runtime (when (bootstrap-service-bound-p
                         host +host-runtime-service-id+)
                    (bootstrap-resolve-service
                     host +host-runtime-service-id+
                     :contract-version +host-service-contract-version+)))
         (effective-profile (copy-tree (bootstrap-host-effective-profile host)))
         (effective-runtime (and runtime
                                 (copy-tree (runtime-effective-config runtime))))
         (plugin-composition (bootstrap-host-plugin-composition host)))
    (bootstrap-redact-profile-values
     (list :plugin-tree (%inspect-safe-value plugin-tree)
           :plugin-composition (%inspect-safe-value plugin-composition)
           :service-providers
           (%inspect-safe-value (%host-service-provider-rows plugin-states))
           :waiting-reasons
           (%inspect-safe-value (%host-waiting-reason-rows plugin-states))
           :effective-config
           (%inspect-safe-value
            (list :profile effective-profile
                  :runtime effective-runtime
                  :plugin-tree plugin-tree))
           :health (%inspect-safe-value (bootstrap-host-health host))
           :diagnostics
           (%inspect-safe-value
            (bootstrap-host-diagnostics host :stage :inspect))))))

(defun compose-host-control-host (host auth-token)
  "Compose a control host from HOST's resolved host services."
  (let* ((plane (bootstrap-resolve-service
                 host +host-control-plane-service-id+
                 :contract-version +host-service-contract-version+))
         (session-backend (bootstrap-resolve-service
                           host +host-session-backend-service-id+
                           :contract-version +host-service-contract-version+))
         (runtime (bootstrap-resolve-service
                   host +host-runtime-service-id+
                   :contract-version +host-service-contract-version+))
         (context (bootstrap-host-context host))
         (factory (and runtime (runtime-make-agent-factory runtime)))
         (environment-provider (lambda ()
                                 (%host-environment-inspect-data host))))
    (if auth-token
        (make-control-host :plane plane
                           :session-backend session-backend
                           :context context
                           :agent-factory factory
                           :environment-provider environment-provider
                           :auth-token auth-token)
        (make-control-host :plane plane
                           :session-backend session-backend
                           :context context
                           :agent-factory factory
                           :environment-provider environment-provider))))

(defun %ensure-host-value-service (host service-id value)
  (let ((current
          (when (bootstrap-service-bound-p host service-id)
            (handler-case
                (bootstrap-resolve-service
                 host service-id
                 :contract-version +host-service-contract-version+)
              (error () nil)))))
    (unless (and current (eq current value))
      (bootstrap-register-service
       host service-id
       :value value
       :contract-version +host-service-contract-version+
       :replace t))))

(defun compose-host-profile-services
    (host &key runtime session-backend control-plane)
  "Register the standard profile host services on HOST and return HOST.

Registrations are idempotent for services previously registered through the
bootstrap host service API; only changed values are replaced. Control host
construction is deferred behind the control-host factory service so host modes
resolve it through service resolution instead of assembling control components
in entrypoints."
  (%ensure-host-value-service host +host-control-plane-service-id+ control-plane)
  (%ensure-host-value-service host +host-session-backend-service-id+ session-backend)
  (%ensure-host-value-service host +host-runtime-service-id+ runtime)
  (unless (bootstrap-service-bound-p host +host-control-host-factory-service-id+)
    (bootstrap-register-service
     host +host-control-host-factory-service-id+
     :value (lambda (&key auth-token)
              (compose-host-control-host host auth-token))
     :contract-version +host-service-contract-version+))
  host)

(defun compose-host-runtime-for-overrides (context config &key service-registry)
  "Create a runtime for CONTEXT and CONFIG, used for CLI/service overrides."
  (compose-host-runtime context
                        :config config
                        :service-registry service-registry))

;;; Runtime config to core plugin row translation

(defun %runtime-plugin-plist-key-p (plist key)
  (loop for tail on plist by #'cddr
        thereis (eq (car tail) key)))

(defun %merge-generated-plugin-config (generated existing)
  "Merge GENERATED plugin config defaults with explicit EXISTING row config.

Explicit row configuration wins over runtime-derived defaults."
  (cond
    ((null generated) (copy-tree existing))
    ((null existing) (copy-tree generated))
    ((and (listp generated) (listp existing)
          (evenp (length generated)) (evenp (length existing)))
     (let ((result (copy-tree existing)))
       (loop for (key value) on generated by #'cddr
             unless (%runtime-plugin-plist-key-p result key)
               do (setf result (append result (list key (copy-tree value)))))
       result))
    (t (copy-tree existing))))

(defun %runtime-attachment-limit-config (config)
  (list :max-files (runtime-config-attachment-max-files config)
        :max-image-bytes (runtime-config-attachment-max-image-bytes config)
        :max-file-bytes (runtime-config-attachment-max-file-bytes config)
        :max-total-bytes (runtime-config-attachment-max-total-bytes config)))

(defun %runtime-profile-plugin-config
    (plugin-id config context provider-id model)
  "Return runtime-derived factory config for built-in core PLUGIN-ID."
  (case plugin-id
    (:core/workspace-instructions
     (list :root (namestring (runtime-config-workspace-root config))
           :directory (namestring (runtime-config-workspace-directory config))
           :filenames (copy-list (runtime-config-instruction-filenames config))
           :max-file-bytes (runtime-config-instruction-max-file-bytes config)
           :max-total-bytes (runtime-config-instruction-max-total-bytes config)
           :role :developer))
    (:core/context-budgets
     (list :context-window (runtime-config-context-window config)
           :output-reserve (runtime-config-output-reserve config)
           :pressure-threshold (runtime-config-pressure-threshold config)
           :critical-threshold (runtime-config-critical-threshold config)))
    (:core/context-compaction
     (list :keep-recent-turns (runtime-config-keep-recent-turns config)
           :keep-recent-events (runtime-config-keep-recent-events config)
           :prune-tool-results-p
           (runtime-config-prune-tool-results-p config)
           :keep-recent-tool-results
           (runtime-config-keep-recent-tool-results config)
           :max-summary-chars (runtime-config-max-summary-chars config)
           :summary-prefix "[Compacted context]"
           :spill-max-inline-bytes
           (runtime-config-spill-max-inline-bytes config)
           :spill-preview-bytes (runtime-config-spill-preview-bytes config)
           :spill-enabled-p (runtime-config-spill-enabled-p config)))
    (:core/security-manager
     (list :approval-policy (runtime-config-approval-policy config)))
    (:core/execution-service
     (list :approval-policy (runtime-config-approval-policy config)))
    (:core/execution
     (list :workspace-root (namestring (runtime-config-workspace-root config))
           :workspace-directory
           (namestring (runtime-config-workspace-directory config))
           :terminal-config (runtime-config-terminal config)
           :run-code-config (runtime-config-run-code config)
           :worktree-config (runtime-config-worktrees config)))
    (:core/tool-executor
     (list :approval-policy (runtime-config-approval-policy config)
           :sandbox-mode (runtime-config-sandbox-mode config)
           :workspace-root (namestring (runtime-config-workspace-root config))
           :additional-roots
           (mapcar #'namestring (runtime-config-additional-roots config))
           :allow-network-p (runtime-config-allow-network-p config)
           :timeout nil
           :max-attempts 1))
    (:core/model-gateway
     (list :name "runtime-model-gateway"
           :request-validation nil
           :budget-middleware nil
           :telemetry-middleware nil))
    (:core/agent-manager
     (list :runtime-id (runtime-config-id config)
           :persist-p t))
    (:core/builtin-tools
     (list :workspace-root (namestring (runtime-config-workspace-root config))
           :workspace-directory
           (namestring (runtime-config-workspace-directory config))
           :additional-roots
           (mapcar #'namestring (runtime-config-additional-roots config))
           :auto-register-p t
           :web-config (runtime-config-web config)))
    (:core/skills
     (list :layers (runtime-plugin-skill-layers config)))
    (:core/workflow
     (list :workflow-directories
           (mapcar #'namestring
                   (runtime-plugin-workflow-directories config))))
    (:core/subagent-manager
     (list :max-active-subagents (runtime-config-subagent-max-active config)
           :max-depth (runtime-config-subagent-max-depth config)
           :backend (runtime-plugin-subagent-session-backend config)))
    (:core/mcp
     (let ((servers (runtime-config-mcp-servers config)))
       (append
        (list :servers servers :start-p t)
        (when (or provider-id model)
          (let ((handler (make-runtime-mcp-sampling-handler
                          context
                          :provider-id provider-id
                          :model model)))
            (when handler (list :sampling-handler handler)))))))
    (:core/lsp
     (list :servers (runtime-config-lsp-servers config)
           :start-p t))
    (:provider/content-file
     (let ((directory (runtime-config-artifact-directory config)))
       (when directory
         (list :directory (namestring directory)))))
    (:provider/attachment-memory
     (%runtime-attachment-limit-config config))
    (:provider/attachment-file
     (let ((directory (runtime-config-attachment-directory config)))
       (when directory
         (append (list :directory (namestring directory))
                 (%runtime-attachment-limit-config config)))))
    (otherwise nil)))

(defun %runtime-transformed-plugin-row
    (row config context provider-id model)
  (let* ((copy (copy-tree row))
         (plugin-id (getf copy :plugin))
         (disabled (getf copy :disabled)))
    (when (and plugin-id (not disabled))
      (let ((effective-plugin-id plugin-id)
            (generated nil))
        (cond
          ((eq plugin-id :provider/content-memory)
           (when (runtime-config-artifact-directory config)
             (setf effective-plugin-id :provider/content-file)))
          ((eq plugin-id :provider/attachment-memory)
           (when (runtime-config-attachment-directory config)
             (setf effective-plugin-id :provider/attachment-file))))
        (setf generated
              (%runtime-profile-plugin-config
               effective-plugin-id config context provider-id model)
              (getf copy :plugin) effective-plugin-id
              (getf copy :config)
              (%merge-generated-plugin-config generated
                                              (getf copy :config)))))
    copy))

(defun %runtime-optional-plugin-ids (config)
  (append
   (when (runtime-config-bundle-enabled-p config :builtin-tools)
     '(:core/builtin-tools))
   (when (runtime-config-bundle-enabled-p config :orchestration)
     '(:core/skills :core/workflow :core/orchestration-scheduler
       :core/subagent-manager :core/orchestration))
   (when (and (runtime-config-bundle-enabled-p config :mcp)
              (runtime-config-mcp-servers config))
     '(:core/mcp))
   (when (and (runtime-config-bundle-enabled-p config :lsp)
              (runtime-config-lsp-servers config))
     '(:core/lsp))))

(defun compose-runtime-profile-plugin-tree
    (tree config &key context provider-id model (explicit-p nil))
  "Translate runtime CONFIG into an activation tree for profile plugin TREE.

Existing rows keep explicit config overrides and receive runtime-derived
configuration. When the profile did not explicitly configure a plugin tree,
runtime-enabled built-in bundles contribute missing rows so production boot
starts core service plugins instead of constructing them in MAKE-RUNTIME."
  (let* ((effective-tree (if (listp tree)
                             (copy-tree tree)
                             (list :rows nil :trusted-plugins nil)))
         (rows (mapcar (lambda (row)
                         (%runtime-transformed-plugin-row
                          row config context provider-id model))
                       (bootstrap-plugin-tree-rows effective-tree))))
    (unless explicit-p
      (dolist (plugin-id (%runtime-optional-plugin-ids config))
        (unless (find plugin-id rows
                      :key (lambda (row) (getf row :plugin))
                      :test #'eq)
          (setf rows
                (append rows
                        (list (list :id plugin-id
                                    :plugin plugin-id
                                    :config (%runtime-profile-plugin-config
                                             plugin-id config context
                                             provider-id model)
                                    :disabled nil
                                    :replace nil)))))))
    (setf (getf effective-tree :rows) rows)
    effective-tree))

(defun install-host-runtime-capability-bridge (context)
  "Install the compatibility runtime capability registry in CONTEXT."
  (install-runtime-capability-registry context
                                       (make-runtime-capability-registry)))

(defun %normalize-host-mode-service-name (mode)
  (cond
    ((keywordp mode) mode)
    ((and (stringp mode) (plusp (length mode)))
     (intern (string-upcase (substitute #\- #\_ mode)) :keyword))
    ((and (symbolp mode) mode)
     (intern (string-upcase (substitute #\- #\_ (symbol-name mode))) :keyword))
    (t mode)))

(defun application-mode-required-services (mode)
  "Return host service requirements for MODE as a service-id/version plist.

Headless/TUI modes resolve runtime and session backend services; serve,
control, socket, ACP, and SDK modes additionally resolve control plane and
control-host factory services."
  (let ((normalized (%normalize-host-mode-service-name mode)))
    (case normalized
      ((:headless :tui)
       (list +host-runtime-service-id+ +host-service-contract-version+
             +host-session-backend-service-id+ +host-service-contract-version+))
      ((:serve :control :socket :acp :sdk)
       (list +host-runtime-service-id+ +host-service-contract-version+
             +host-session-backend-service-id+ +host-service-contract-version+
             +host-control-plane-service-id+ +host-service-contract-version+
             +host-control-host-factory-service-id+ +host-service-contract-version+))
      (otherwise
       (list +host-runtime-service-id+ +host-service-contract-version+
             +host-session-backend-service-id+ +host-service-contract-version+)))))

(defun close-service-hosts (hosts)
  "Shut down each bootstrap HOST in HOSTS, ignoring individual errors."
  (dolist (host hosts)
    (when host
      (ailh-kernel:with-cleanup-errors-ignored
        (bootstrap-shutdown host)))))
