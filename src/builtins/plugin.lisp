(in-package #:ailh-builtins)

;;; Built-in tools core plugin

(defparameter +builtin-tools-service-contract-version+ "1.0"
  "Contract version for the :BUILTIN-TOOLS service.")

(defconstant +builtin-tools-context-key+ :ailh-builtins/builtin-tools
  "Context key under which the built-in tools core plugin installs its service.")

(defclass builtin-tools-service ()
  ((workspace-root :initarg :workspace-root :reader builtin-tools-service-workspace-root)
   (workspace-directory :initarg :workspace-directory
                        :reader builtin-tools-service-workspace-directory)
   (additional-roots :initarg :additional-roots :initform '())
   (content-store :initarg :content-store :initform nil
                  :reader builtin-tools-service-content-store)
   (attachment-store :initarg :attachment-store :initform nil
                     :reader builtin-tools-service-attachment-store)
   (execution-runtime :initarg :execution-runtime :initform nil
                      :reader builtin-tools-service-execution-runtime)
   (web-config :initarg :web-config :initform nil
               :reader builtin-tools-service-web-config)
   (web-search-function-p :initarg :web-search-function-p :initform nil
                          :reader builtin-tools-service-web-search-function-p)
   (tool-ids :initarg :tool-ids :initform '()
             :accessor builtin-tools-service-tool-ids)
   (registered-p :initarg :registered-p :initform nil
                 :accessor builtin-tools-service-registered-p))
  (:documentation "Service description for built-in tools registered through the plugin.

It exposes the effective workspace/store/execution dependencies and the tool
ids contributed or observed by the plugin without duplicating tool handlers."))

(defun make-builtin-tools-service
    (&key workspace-root workspace-directory (additional-roots '())
          content-store attachment-store execution-runtime web-config
          web-search-function-p
          (tool-ids '()) registered-p)
  "Create a BUILTIN-TOOLS-SERVICE."
  (check-type additional-roots list)
  (check-type tool-ids list)
  (when (and web-config (not (typep web-config 'web-config)))
    (error 'builtin-tool-error
           :reason (format nil "Built-in tools service web config must be NIL or a WEB-CONFIG, got ~S."
                           web-config)))
  (make-instance 'builtin-tools-service
                 :workspace-root workspace-root
                 :workspace-directory workspace-directory
                 :additional-roots (copy-list additional-roots)
                 :content-store content-store
                 :attachment-store attachment-store
                 :execution-runtime execution-runtime
                 :web-config web-config
                 :web-search-function-p (not (null web-search-function-p))
                 :tool-ids (copy-list tool-ids)
                 :registered-p (not (null registered-p))))

(defun builtin-tools-service-additional-roots (service)
  "Return SERVICE's additional roots as a fresh list."
  (check-type service builtin-tools-service)
  (copy-list (slot-value service 'additional-roots)))

(defun builtin-tools-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service builtin-tools-service)
  (list :workspace-root (builtin-tools-service-workspace-root service)
        :workspace-directory (builtin-tools-service-workspace-directory service)
        :additional-root-count
        (length (builtin-tools-service-additional-roots service))
        :tool-ids (copy-list (builtin-tools-service-tool-ids service))
        :tool-count (length (builtin-tools-service-tool-ids service))
        :registered-p (builtin-tools-service-registered-p service)
        :content-store-type
        (let ((store (builtin-tools-service-content-store service)))
          (and store (type-of store)))
        :attachment-store-type
        (let ((store (builtin-tools-service-attachment-store service)))
          (and store (type-of store)))
        :execution-runtime-type
        (let ((execution (builtin-tools-service-execution-runtime service)))
          (and execution (type-of execution)))
        :web-config
        (let ((web (builtin-tools-service-web-config service)))
          (and web (web-config-effective-plist web)))))

(defun %builtin-plugin-resolve-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'builtin-tool-error
             :reason (format nil "Built-in tools plugin requires kernel service registry to resolve ~S."
                             service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (error 'builtin-tool-error
               :reason (format nil "Could not resolve required built-in tools service ~S: ~A"
                               service-id condition))))))

(defun %builtin-plugin-optional-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (when registry
      (handler-case
          (service-registry-resolve registry service-id :context context)
        (error () nil)))))

(defun %builtin-plugin-install-context-binding (context key value description)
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

(defclass builtin-tools-core-plugin (plugin)
  ((service :initarg :service :initform nil
            :accessor builtin-tools-plugin-service)
   (tools-registry :initarg :tool-registry :initform nil
                   :accessor builtin-tools-plugin-registry)
   (tool-executor :initarg :tool-executor :initform nil
                  :accessor builtin-tools-plugin-executor)
   (auto-register-p :initarg :auto-register-p :initform t
                    :reader builtin-tools-plugin-auto-register-p)
   (web-config :initarg :web-config :initform nil
               :accessor builtin-tools-plugin-web-config)
   (web-transport :initarg :web-transport :initform nil
                  :accessor builtin-tools-plugin-web-transport)
   (web-search-function :initarg :web-search-function :initform nil
                        :accessor builtin-tools-plugin-web-search-function))
  (:documentation "Core plugin registering the first-party built-in tool set.

Definitions are contributed as scoped :TOOL entries when the kernel root scope
is available; handlers and permissions are registered in the resolved guarded
tool executor. Existing built-in registrations are preserved so runtime/profile
boot order does not duplicate tools, and plugin effects clean up only entries
owned by the plugin."))

(defmethod plugin-config-spec ((plugin builtin-tools-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :workspace-root
                          :type '(or null string)
                          :default nil)
        (make-config-spec :workspace-directory
                          :type '(or null string)
                          :default nil)
        (make-config-spec :additional-roots
                          :type '(or null list)
                          :default nil)
        (make-config-spec :shell-executable
                          :type '(or null string)
                          :default nil)
        (make-config-spec :auto-register-p
                          :type '(member t nil)
                          :default t)
        (make-config-spec :web-config
                          :type '(or null list web-config)
                          :default nil)))

(defparameter +builtin-plugin-web-config-keys+
  '(:enabled :enabled-p :allowed-domains :denied-domains :max-redirects
    :max-bytes :max-pdf-pages :timeout :search-backend :search-endpoint
    :search-api-key-env :allow-private-network-p)
  "Safe web configuration keys accepted in a plugin row :WEB-CONFIG plist.")

(defun %coerce-builtin-plugin-web-config (value)
  (cond
    ((null value) nil)
    ((typep value 'web-config) value)
    ((listp value)
     (unless (config-proper-plist-p value)
       (error 'builtin-tool-error
              :reason "Plugin web config must be a safe property list."))
     (let ((args '())
           (seen '()))
       (loop for (key item) on value by #'cddr
             do (unless (keywordp key)
                  (error 'builtin-tool-error
                         :reason (format nil "Plugin web config key must be a keyword, got ~S."
                                         key)))
                (unless (member key +builtin-plugin-web-config-keys+ :test #'eq)
                  (error 'builtin-tool-error
                         :reason (format nil "Unknown plugin web config key ~S." key)))
                (let ((canonical-key (if (eq key :enabled) :enabled-p key)))
                  (when (member canonical-key seen :test #'eq)
                    (error 'builtin-tool-error
                           :reason (format nil "Duplicate plugin web config key ~S."
                                           canonical-key)))
                  (push canonical-key seen)
                  (setf args (append args (list canonical-key item)))))
       (apply #'make-web-config args)))
    (t
     (error 'builtin-tool-error
            :reason (format nil "Web config must be NIL, a WEB-CONFIG, or a safe plist, got ~S."
                            value)))))

(defun make-builtin-tools-core-plugin
    (&key (id :core/builtin-tools)
          (version +ailisp-harness-version+)
          service
          (workspace-root nil workspace-root-supplied-p)
          (workspace-directory nil workspace-directory-supplied-p)
          (additional-roots nil additional-roots-supplied-p)
          (shell-executable nil shell-executable-supplied-p)
          (auto-register-p nil auto-register-p-supplied-p)
          web-config web-transport web-search-function)
  "Create the built-in core built-in tools plugin."
  (let ((web-config (%coerce-builtin-plugin-web-config web-config))
        (auto-p (if auto-register-p-supplied-p auto-register-p t)))
    (make-instance 'builtin-tools-core-plugin
                   :id id
                   :name "Core built-in tools plugin"
                   :version version
                   :runtime-min-version +ailisp-harness-version+
                   :manifest-version 1
                   :service service
                   :auto-register-p auto-p
                   :web-config web-config
                   :web-transport web-transport
                   :web-search-function web-search-function
                   :config
                   (list :workspace-root (if workspace-root-supplied-p
                                             workspace-root nil)
                         :workspace-directory
                         (if workspace-directory-supplied-p
                             workspace-directory nil)
                         :additional-roots
                         (if additional-roots-supplied-p additional-roots nil)
                         :shell-executable
                         (if shell-executable-supplied-p
                             shell-executable nil)
                         :auto-register-p auto-p
                         :web-config web-config)
                   :required-service-injections
                   '((:id :tool-registry :contract-version "1.0")
                     (:id :tool-executor :contract-version "1.0")
                     (:id :content-store :contract-version "1.0")
                     (:id :attachment-store :contract-version "1.0"))
                   :service-contracts
                   (list (list :id :builtin-tools
                               :version
                               +builtin-tools-service-contract-version+)))))

(defmethod plugin-initialize ((plugin builtin-tools-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defun %builtin-plugin-contribute-tool
    (registry executor root-scope entry)
  (let* ((tool-id (getf entry :tool-id))
         (definition (getf entry :definition))
         (handler (getf entry :handler))
         (permission (getf entry :permission))
         (added-p nil))
    (when (null (tool-registry-find registry tool-id))
      (if (and root-scope (not (scope-disposed-p root-scope)))
          (plugin-contribute :tool tool-id definition :scope root-scope)
          (progn
            (tool-registry-register registry definition)
            (plugin-register-effect
             (lambda ()
               (when (tool-registry-find registry tool-id)
                 (tool-registry-remove registry tool-id)))
             :description (format nil "remove built-in tool definition ~S" tool-id))))
      (setf added-p t))
    (when (null (tool-executor-find executor tool-id))
      (tool-executor-register executor tool-id handler)
      (plugin-register-effect
       (lambda ()
         (when (eq (tool-executor-find executor tool-id) handler)
           (tool-executor-unregister executor tool-id)))
       :description (format nil "remove built-in tool handler ~S" tool-id))
      (setf added-p t))
    (when (null (tool-executor-find-permission executor tool-id))
      (tool-executor-register-permission executor permission)
      (plugin-register-effect
       (lambda ()
         (when (eq (tool-executor-find-permission executor tool-id) permission)
           (tool-executor-remove-permission executor tool-id)))
       :description (format nil "remove built-in tool permission ~S" tool-id))
      (setf added-p t))
    (when added-p tool-id)))

(defmethod plugin-start ((plugin builtin-tools-core-plugin) context)
  (let* ((registry (%builtin-plugin-resolve-service context :tool-registry))
         (executor (%builtin-plugin-resolve-service context :tool-executor))
         (workspace-root
           (or (plugin-config-value plugin :workspace-root)
               (namestring (uiop:getcwd))))
         (workspace-directory
           (or (plugin-config-value plugin :workspace-directory)
               workspace-root))
         (additional-roots
           (or (plugin-config-value plugin :additional-roots) '()))
         (shell-executable
           (plugin-config-value plugin :shell-executable))
         (content-store
           (%builtin-plugin-resolve-service context :content-store))
         (attachment-store
           (%builtin-plugin-resolve-service context :attachment-store))
         (execution-runtime
           (%builtin-plugin-optional-service context :execution))
         (auto-register-p (builtin-tools-plugin-auto-register-p plugin)))
    (unless (typep registry 'tool-registry)
      (error 'builtin-tool-error
             :reason (format nil "Built-in tools plugin requires a TOOL-REGISTRY, got ~S."
                             registry)))
    (unless (typep executor 'tool-executor)
      (error 'builtin-tool-error
             :reason (format nil "Built-in tools plugin requires a TOOL-EXECUTOR, got ~S."
                             executor)))
    (unless (typep content-store 'content-store)
      (error 'builtin-tool-error
             :reason (format nil "Built-in tools plugin requires a CONTENT-STORE, got ~S."
                             content-store)))
    (unless (typep attachment-store 'attachment-store)
      (error 'builtin-tool-error
             :reason (format nil "Built-in tools plugin requires an ATTACHMENT-STORE, got ~S."
                             attachment-store)))
    (let* ((kernel (current-kernel))
           (root-scope (and kernel (kernel-root-scope kernel)))
           (effective-web-config
             (or (builtin-tools-plugin-web-config plugin)
                 (make-web-config)))
           (service
             (or (builtin-tools-plugin-service plugin)
                 (make-builtin-tools-service
                  :workspace-root workspace-root
                  :workspace-directory workspace-directory
                  :additional-roots additional-roots
                  :content-store content-store
                  :attachment-store attachment-store
                  :execution-runtime execution-runtime
                  :web-config effective-web-config
                  :web-search-function-p
                  (not (null (builtin-tools-plugin-web-search-function plugin))))))
           (added-tool-ids '()))
      (when auto-register-p
        (dolist (entry
                 (%builtin-registration-entries
                  :workspace-root workspace-root
                  :workspace-directory workspace-directory
                  :additional-roots additional-roots
                  :content-store content-store
                  :attachment-store attachment-store
                  :execution-runtime execution-runtime
                  :web-config effective-web-config
                  :web-transport (builtin-tools-plugin-web-transport plugin)
                  :web-search-function
                  (builtin-tools-plugin-web-search-function plugin)
                  :shell-executable shell-executable))
          (let ((added (or (%builtin-plugin-contribute-tool
                            registry executor root-scope entry)
                           (getf entry :tool-id))))
            (setf added-tool-ids (append added-tool-ids (list added))))))
      (setf (builtin-tools-service-tool-ids service)
            (if auto-register-p
                (remove-duplicates added-tool-ids :test #'eq)
                '())
            (builtin-tools-service-registered-p service) auto-register-p)
      (setf (builtin-tools-plugin-service plugin) service
            (builtin-tools-plugin-registry plugin) registry
            (builtin-tools-plugin-executor plugin) executor)
      (%builtin-plugin-install-context-binding
       context +builtin-tools-context-key+ service
       "restore built-in tools service context binding")
      (plugin-provide-service :builtin-tools
                              :value service
                              :scope :singleton
                              :contract-version
                              +builtin-tools-service-contract-version+)
      (diagnostics-emit context :info
                        (format nil "Built-in tools core plugin ~S started."
                                (plugin-id plugin))
                        :data (append (list :plugin-id (plugin-id plugin)
                                            :service-id :builtin-tools)
                                      (builtin-tools-service-report service)))
      plugin)))

(defmethod plugin-stop ((plugin builtin-tools-core-plugin) context)
  (let ((service (builtin-tools-plugin-service plugin)))
    (when service
      (when (eq (context-get context +builtin-tools-context-key+ nil) service)
        (context-remove context +builtin-tools-context-key+))
      (diagnostics-emit context :info
                        (format nil "Built-in tools core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :builtin-tools)))
    (setf (builtin-tools-plugin-service plugin) nil
          (builtin-tools-plugin-registry plugin) nil
          (builtin-tools-plugin-executor plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin builtin-tools-core-plugin) context)
  (declare (ignore context))
  (setf (builtin-tools-plugin-service plugin) nil
        (builtin-tools-plugin-registry plugin) nil
        (builtin-tools-plugin-executor plugin) nil)
  plugin)

(defmethod plugin-health ((plugin builtin-tools-core-plugin) context)
  (let ((service (builtin-tools-plugin-service plugin)))
    (if (and service
             (context-has-p context +builtin-tools-context-key+)
             (eq (context-get context +builtin-tools-context-key+ nil) service))
        :healthy
        :degraded)))
