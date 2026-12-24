(in-package #:ailh-integrations)

;;; MCP and LSP integration core plugins

(defparameter +mcp-manager-service-contract-version+ "1.0"
  "Contract version for the :MCP-MANAGER service.")

(defparameter +lsp-manager-service-contract-version+ "1.0"
  "Contract version for the :LSP-MANAGER service.")

(defconstant +mcp-manager-context-key+ :ailh-integrations/mcp-manager
  "Context key under which the MCP integration plugin installs its manager.")

(defconstant +lsp-manager-context-key+ :ailh-integrations/lsp-manager
  "Context key under which the LSP integration plugin installs its manager.")

(defun %integration-plugin-install-context-binding (context key value description)
  (let ((previous (context-get context key nil))
        (previous-present-p (context-has-p context key)))
    (plugin-register-effect
     (lambda ()
       (if previous-present-p
           (context-set context key previous)
           (when (eq (context-get context key nil) value)
             (context-remove context key))))
     :description description)
    (context-set context key value)))

(defun %integration-plugin-resolve-service (context service-id condition-maker)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (funcall condition-maker
               (format nil "Integration plugin requires kernel service registry to resolve ~S."
                       service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (funcall condition-maker
                 (format nil "Could not resolve required integration service ~S: ~A"
                         service-id condition))))))

(defun %integration-plugin-optional-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (when registry
      (handler-case
          (service-registry-resolve registry service-id :context context)
        (error () nil)))))

(defun %integration-plugin-root-scope ()
  (let* ((kernel (current-kernel))
         (root (and kernel (kernel-root-scope kernel))))
    (and root (not (scope-disposed-p root)) root)))

(defun %integration-plugin-manager-status-report (manager diagnostics-fn)
  (let* ((diagnostics (funcall diagnostics-fn manager))
         (statuses (mapcar (lambda (entry)
                             (list :id (getf entry :id)
                                   :status (getf entry :status)
                                   :ready-p (not (null (getf entry :ready-p)))))
                           diagnostics)))
    (list :server-count (length diagnostics)
          :ready-count (count-if (lambda (entry) (getf entry :ready-p))
                                 statuses)
          :error-count (count :error statuses
                              :key (lambda (entry) (getf entry :status)))
          :statuses statuses)))

(defun %integration-plugin-healthy-p (manager diagnostics-fn)
  (not (some (lambda (entry)
               (eq :error (getf entry :status)))
             (funcall diagnostics-fn manager))))

;;; MCP integration plugin

(defclass mcp-core-plugin (plugin)
  ((manager :initarg :manager :initform nil
            :accessor mcp-plugin-manager)
   (created-p :initform nil
              :accessor mcp-plugin-created-p)
   (http-transport :initarg :http-transport :initform nil
                   :reader mcp-plugin-http-transport)
   (prompt-registry :initarg :prompt-registry :initform nil
                    :reader mcp-plugin-prompt-registry)
   (sampling-handler :initarg :sampling-handler :initform nil
                     :reader mcp-plugin-sampling-handler)
   (elicitation-handler :initarg :elicitation-handler :initform nil
                        :reader mcp-plugin-elicitation-handler))
  (:documentation "Core integration plugin providing :MCP-MANAGER.

The plugin requires :TOOL-REGISTRY and :TOOL-EXECUTOR, optionally resolves
:PROMPT-REGISTRY for server instructions, starts configured MCP servers into
the guarded tool pipeline with root-scoped tool contributions, and closes the
manager (releasing clients, tools, permissions, and prompt sections) on stop
or rollback. Per-server failures remain isolated in diagnostics."))

(defmethod plugin-config-spec ((plugin mcp-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :servers :type '(or null list) :default nil)
        (make-config-spec :start-p :type '(member t nil) :default t)))

(defun make-mcp-core-plugin
    (&key (id :core/mcp)
          (version +ailisp-harness-version+)
          manager
          (servers nil servers-supplied-p)
          (start-p nil start-p-supplied-p)
          http-transport prompt-registry sampling-handler elicitation-handler)
  "Create the built-in MCP integration core plugin."
  (make-instance 'mcp-core-plugin
                 :id id
                 :name "Core MCP integration plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :manager manager
                 :http-transport http-transport
                 :prompt-registry prompt-registry
                 :sampling-handler sampling-handler
                 :elicitation-handler elicitation-handler
                 :config
                 (list :servers (if servers-supplied-p servers nil)
                       :start-p (if start-p-supplied-p start-p t))
                 :required-service-injections
                 '((:id :tool-registry :contract-version "1.0")
                   (:id :tool-executor :contract-version "1.0"))
                 :service-contracts
                 (list (list :id :mcp-manager
                             :version
                             +mcp-manager-service-contract-version+))))

(defun make-mcp-integration-core-plugin (&rest arguments)
  "Compatibility alias for MAKE-MCP-CORE-PLUGIN."
  (apply #'make-mcp-core-plugin arguments))

(defmethod plugin-initialize ((plugin mcp-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin mcp-core-plugin) context)
  (let* ((registry
           (%integration-plugin-resolve-service
            context :tool-registry
            (lambda (reason)
              (error 'invalid-integration-config :reason reason))))
         (executor
           (%integration-plugin-resolve-service
            context :tool-executor
            (lambda (reason)
              (error 'invalid-integration-config :reason reason))))
         (existing (context-get context +mcp-manager-context-key+ nil))
         (existing (and (typep existing 'mcp-manager) existing))
         (prompt-registry
           (or (mcp-plugin-prompt-registry plugin)
               (%integration-plugin-optional-service context :prompt-registry)
               (let ((value (context-get context :prompt-registry nil)))
                 (and (typep value 'prompt-section-registry) value))))
         (manager
           (or (mcp-plugin-manager plugin)
               existing
               (make-mcp-manager
                :servers (plugin-config-value plugin :servers)
                :http-transport (mcp-plugin-http-transport plugin)
                :prompt-registry prompt-registry
                :prompt-scope
                (and prompt-registry (%integration-plugin-root-scope))
                :sampling-handler (mcp-plugin-sampling-handler plugin)
                :elicitation-handler
                (mcp-plugin-elicitation-handler plugin))))
         (created-p (not (and existing (eq manager existing)))))
    (unless (typep registry 'tool-registry)
      (error 'invalid-integration-config
             :reason (format nil "MCP plugin requires a TOOL-REGISTRY, got ~S."
                             registry)))
    (unless (typep executor 'tool-executor)
      (error 'invalid-integration-config
             :reason (format nil "MCP plugin requires a TOOL-EXECUTOR, got ~S."
                             executor)))
    (unless (typep manager 'mcp-manager)
      (error 'invalid-integration-config
             :reason (format nil "MCP plugin requires an MCP-MANAGER, got ~S."
                             manager)))
    (when (and created-p (plugin-config-value plugin :start-p))
      (mcp-manager-start manager
                         :registry registry
                         :executor executor
                         :scope (%integration-plugin-root-scope)))
    (setf (mcp-plugin-manager plugin) manager
          (mcp-plugin-created-p plugin) created-p)
    (%integration-plugin-install-context-binding
     context +mcp-manager-context-key+ manager
     "restore MCP manager context binding")
    (plugin-provide-service :mcp-manager
                            :value manager
                            :scope :singleton
                            :contract-version
                            +mcp-manager-service-contract-version+)
    (diagnostics-emit
     context :info
     (format nil "MCP integration core plugin ~S started."
             (plugin-id plugin))
     :data (append (list :plugin-id (plugin-id plugin)
                         :service-id :mcp-manager
                         :created-p created-p
                         :tool-count (length (mcp-manager-tools manager)))
                   (%integration-plugin-manager-status-report
                    manager #'mcp-manager-diagnostics)))
    plugin))

(defmethod plugin-stop ((plugin mcp-core-plugin) context)
  (let ((manager (mcp-plugin-manager plugin)))
    (when manager
      (when (mcp-plugin-created-p plugin)
        (ailh-kernel:with-cleanup-errors-ignored
         (mcp-manager-close manager)))
      (when (eq (context-get context +mcp-manager-context-key+ nil) manager)
        (context-remove context +mcp-manager-context-key+))
      (diagnostics-emit context :info
                        (format nil "MCP integration core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :mcp-manager)))
    (setf (mcp-plugin-manager plugin) nil
          (mcp-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin mcp-core-plugin) context)
  (declare (ignore context))
  (setf (mcp-plugin-manager plugin) nil
        (mcp-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin mcp-core-plugin) context)
  (let ((manager (mcp-plugin-manager plugin)))
    (if (and manager
             (context-has-p context +mcp-manager-context-key+)
             (eq (context-get context +mcp-manager-context-key+ nil) manager)
             (%integration-plugin-healthy-p manager #'mcp-manager-diagnostics))
        :healthy
        :degraded)))

;;; LSP integration plugin

(defclass lsp-core-plugin (plugin)
  ((manager :initarg :manager :initform nil
            :accessor lsp-plugin-manager)
   (created-p :initform nil
              :accessor lsp-plugin-created-p))
  (:documentation "Core integration plugin providing :LSP-MANAGER.

The plugin requires :TOOL-REGISTRY and :TOOL-EXECUTOR, starts configured LSP
servers, installs guarded navigation/edit tools with root-scoped contributions,
and closes the manager (terminating servers and removing tools, handlers, and
permissions) on stop or rollback."))

(defmethod plugin-config-spec ((plugin lsp-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :servers :type '(or null list) :default nil)
        (make-config-spec :start-p :type '(member t nil) :default t)))

(defun make-lsp-core-plugin
    (&key (id :core/lsp)
          (version +ailisp-harness-version+)
          manager
          (servers nil servers-supplied-p)
          (start-p nil start-p-supplied-p))
  "Create the built-in LSP integration core plugin."
  (make-instance 'lsp-core-plugin
                 :id id
                 :name "Core LSP integration plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :manager manager
                 :config
                 (list :servers (if servers-supplied-p servers nil)
                       :start-p (if start-p-supplied-p start-p t))
                 :required-service-injections
                 '((:id :tool-registry :contract-version "1.0")
                   (:id :tool-executor :contract-version "1.0"))
                 :service-contracts
                 (list (list :id :lsp-manager
                             :version
                             +lsp-manager-service-contract-version+))))

(defun make-lsp-integration-core-plugin (&rest arguments)
  "Compatibility alias for MAKE-LSP-CORE-PLUGIN."
  (apply #'make-lsp-core-plugin arguments))

(defmethod plugin-initialize ((plugin lsp-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin lsp-core-plugin) context)
  (let* ((registry
           (%integration-plugin-resolve-service
            context :tool-registry
            (lambda (reason)
              (error 'invalid-integration-config :reason reason))))
         (executor
           (%integration-plugin-resolve-service
            context :tool-executor
            (lambda (reason)
              (error 'invalid-integration-config :reason reason))))
         (existing (context-get context +lsp-manager-context-key+ nil))
         (existing (and (typep existing 'lsp-manager) existing))
         (manager
           (or (lsp-plugin-manager plugin)
               existing
               (make-lsp-manager
                :servers (plugin-config-value plugin :servers))))
         (created-p (not (and existing (eq manager existing)))))
    (unless (typep registry 'tool-registry)
      (error 'invalid-integration-config
             :reason (format nil "LSP plugin requires a TOOL-REGISTRY, got ~S."
                             registry)))
    (unless (typep executor 'tool-executor)
      (error 'invalid-integration-config
             :reason (format nil "LSP plugin requires a TOOL-EXECUTOR, got ~S."
                             executor)))
    (unless (typep manager 'lsp-manager)
      (error 'invalid-integration-config
             :reason (format nil "LSP plugin requires an LSP-MANAGER, got ~S."
                             manager)))
    (when (and created-p (plugin-config-value plugin :start-p))
      (lsp-manager-start manager
                         :registry registry
                         :executor executor
                         :scope (%integration-plugin-root-scope)))
    (setf (lsp-plugin-manager plugin) manager
          (lsp-plugin-created-p plugin) created-p)
    (%integration-plugin-install-context-binding
     context +lsp-manager-context-key+ manager
     "restore LSP manager context binding")
    (plugin-provide-service :lsp-manager
                            :value manager
                            :scope :singleton
                            :contract-version
                            +lsp-manager-service-contract-version+)
    (diagnostics-emit
     context :info
     (format nil "LSP integration core plugin ~S started."
             (plugin-id plugin))
     :data (append (list :plugin-id (plugin-id plugin)
                         :service-id :lsp-manager
                         :created-p created-p)
                   (%integration-plugin-manager-status-report
                    manager #'lsp-manager-diagnostics)))
    plugin))

(defmethod plugin-stop ((plugin lsp-core-plugin) context)
  (let ((manager (lsp-plugin-manager plugin)))
    (when manager
      (when (lsp-plugin-created-p plugin)
        (ailh-kernel:with-cleanup-errors-ignored
         (lsp-manager-close manager)))
      (when (eq (context-get context +lsp-manager-context-key+ nil) manager)
        (context-remove context +lsp-manager-context-key+))
      (diagnostics-emit context :info
                        (format nil "LSP integration core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :lsp-manager)))
    (setf (lsp-plugin-manager plugin) nil
          (lsp-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin lsp-core-plugin) context)
  (declare (ignore context))
  (setf (lsp-plugin-manager plugin) nil
        (lsp-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin lsp-core-plugin) context)
  (let ((manager (lsp-plugin-manager plugin)))
    (if (and manager
             (context-has-p context +lsp-manager-context-key+)
             (eq (context-get context +lsp-manager-context-key+ nil) manager)
             (%integration-plugin-healthy-p manager #'lsp-manager-diagnostics))
        :healthy
        :degraded)))
