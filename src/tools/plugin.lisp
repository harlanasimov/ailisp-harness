(in-package #:ailh-tools)

;;; Tool registry and guarded execution pipeline core plugins

(defparameter +tool-registry-service-contract-version+ "1.0"
  "Contract version for the :TOOL-REGISTRY service.")

(defparameter +tool-executor-service-contract-version+ "1.0"
  "Contract version for the :TOOL-EXECUTOR service.")

(defconstant +tool-registry-context-key+ :AILH-RUNTIME/TOOL-REGISTRY
  "Compatibility context key for the active TOOL-REGISTRY.")

(defconstant +tool-executor-context-key+ :AILH-RUNTIME/TOOL-EXECUTOR
  "Compatibility context key for the active TOOL-EXECUTOR.")

(defconstant +runtime-capability-bridge-context-key+
  :ailh-plugin/capability-bridge
  "Optional context hook installed by the host for capability plugin bridges.")

(defun %tool-plugin-install-context-binding (context key value description)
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

(defun %tool-plugin-register-runtime-capability
    (plugin context id value contract-version)
  (let ((bridge (context-get context +runtime-capability-bridge-context-key+ nil)))
    (when bridge
      (funcall (getf bridge :register)
               id
               :contract-version contract-version
               :value value
               :owner (plugin-id plugin))
      (plugin-register-effect
       (lambda ()
         (when (getf bridge :unregister)
           (funcall (getf bridge :unregister) id)))
       :description (format nil "unregister ~S runtime capability bridge" id)))))

(defun %tool-plugin-resolve-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool plugin requires kernel service registry to resolve ~S."
                             service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (error 'invalid-tool-pipeline
               :reason (format nil "Could not resolve required tool service ~S: ~A"
                               service-id condition))))))

;;; Tool registry core plugin

(defclass tool-registry-core-plugin (plugin)
  ((registry :initarg :registry :initform nil
             :accessor tool-registry-plugin-registry)
   (attached-scope :initform nil
                   :accessor tool-registry-plugin-attached-scope))
  (:documentation "Core plugin providing the scope-aware :TOOL-REGISTRY service.

The plugin reuses a registry already installed in the host context or creates
one, attaches the kernel root scope so :TOOL contributions apply and unwind,
publishes the service, installs the compatibility context binding, and bridges
the legacy runtime :TOOL-REGISTRY capability."))

(defun make-tool-registry-core-plugin
    (&key (id :core/tool-registry) (version +ailisp-harness-version+)
          registry)
  "Create the built-in core tool registry plugin."
  (make-instance 'tool-registry-core-plugin
                 :id id
                 :name "Core tool registry plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :registry registry
                 :service-contracts
                 (list (list :id :tool-registry
                             :version
                             +tool-registry-service-contract-version+))))

(defmethod plugin-initialize ((plugin tool-registry-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin tool-registry-core-plugin) context)
  (let* ((supplied (tool-registry-plugin-registry plugin))
         (existing (context-get context +tool-registry-context-key+ nil))
         (registry
           (or supplied
               (cond
                 ((null existing) (make-tool-registry))
                 ((typep existing 'tool-registry) existing)
                 (t (error 'invalid-tool-definition
                           :reason (format nil "Context tool registry must be a TOOL-REGISTRY, got ~S."
                                           existing)))))))
    (unless (typep registry 'tool-registry)
      (error 'invalid-tool-definition
             :reason (format nil "Tool registry plugin requires a TOOL-REGISTRY, got ~S."
                             registry)))
    (when (null (tool-registry-scope registry))
      (let* ((kernel (current-kernel))
             (root (and kernel (kernel-root-scope kernel))))
        (when (and root (not (scope-disposed-p root)))
          (tool-registry-attach-scope registry root)
          (setf (tool-registry-plugin-attached-scope plugin) root)
          (plugin-register-effect
           (lambda ()
             (when (eq (tool-registry-scope registry) root)
               (setf (%tool-registry-scope-slot registry) nil)))
           :description "detach tool registry root scope"))))
    (setf (tool-registry-plugin-registry plugin) registry)
    (%tool-plugin-install-context-binding
     context +tool-registry-context-key+ registry
     "restore tool registry context binding")
    (plugin-provide-service :tool-registry
                            :value registry
                            :scope :singleton
                            :contract-version
                            +tool-registry-service-contract-version+)
    (%tool-plugin-register-runtime-capability
     plugin context :tool-registry registry
     +tool-registry-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Tool registry core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :tool-registry
                                  :definition-count
                                  (length (tool-registry-definitions registry))
                                  :scope-attached-p
                                  (not (null (tool-registry-scope registry)))))
    plugin))

(defmethod plugin-stop ((plugin tool-registry-core-plugin) context)
  (let ((registry (tool-registry-plugin-registry plugin)))
    (when registry
      (when (eq (context-get context +tool-registry-context-key+ nil) registry)
        (context-remove context +tool-registry-context-key+))
      (diagnostics-emit context :info
                        (format nil "Tool registry core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :tool-registry)))
    (setf (tool-registry-plugin-registry plugin) nil
          (tool-registry-plugin-attached-scope plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin tool-registry-core-plugin) context)
  (declare (ignore context))
  (setf (tool-registry-plugin-registry plugin) nil
        (tool-registry-plugin-attached-scope plugin) nil)
  plugin)

(defmethod plugin-health ((plugin tool-registry-core-plugin) context)
  (let ((registry (tool-registry-plugin-registry plugin)))
    (if (and registry
             (context-has-p context +tool-registry-context-key+)
             (eq (context-get context +tool-registry-context-key+ nil) registry))
        :healthy
        :degraded)))

;;; Tool executor core plugin

(defclass tool-executor-core-plugin (plugin)
  ((executor :initarg :executor :initform nil
             :accessor tool-executor-plugin-executor)
   (created-p :initform nil
              :accessor tool-executor-plugin-created-p)
   (tools-registry :initarg :tool-registry :initform nil
                   :accessor tool-executor-plugin-registry)
   (security-manager :initarg :security-manager :initform nil
                     :accessor tool-executor-plugin-security-manager)
   (execution-service :initarg :execution-service :initform nil
                      :accessor tool-executor-plugin-execution-service))
  (:documentation "Core plugin providing the guarded :TOOL-EXECUTOR pipeline.

The plugin requires :TOOL-REGISTRY, :SECURITY-MANAGER, and
:EXECUTION-SERVICE, configures approval policy and sandbox boundaries, reuses a
host-installed executor when present, publishes the service, installs the
compatibility context key, and bridges the runtime capability."))

(defmethod plugin-config-spec ((plugin tool-executor-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :approval-policy
                          :type '(member :ask :never)
                          :default :ask)
        (make-config-spec :sandbox-mode
                          :type '(member :read-only :workspace-write
                                         :danger-full-access)
                          :default :workspace-write)
        (make-config-spec :workspace-root
                          :type '(or null string)
                          :default nil)
        (make-config-spec :additional-roots
                          :type '(or null list)
                          :default nil)
        (make-config-spec :allow-network-p
                          :type '(member t nil)
                          :default nil)
        (make-config-spec :timeout
                          :type '(or null (real (0)))
                          :default nil)
        (make-config-spec :max-attempts
                          :type '(integer 1)
                          :default 1)))

(defun tool-executor-plugin-configuration (plugin)
  "Return the validated executor configuration description for PLUGIN."
  (check-type plugin tool-executor-core-plugin)
  (list :approval-policy (plugin-config-value plugin :approval-policy)
        :sandbox-mode (plugin-config-value plugin :sandbox-mode)
        :workspace-root (plugin-config-value plugin :workspace-root)
        :additional-roots (plugin-config-value plugin :additional-roots)
        :allow-network-p (plugin-config-value plugin :allow-network-p)
        :timeout (plugin-config-value plugin :timeout)
        :max-attempts (plugin-config-value plugin :max-attempts)))

(defun make-tool-executor-core-plugin
    (&key (id :core/tool-executor)
          (version +ailisp-harness-version+)
          executor
          (approval-policy nil approval-policy-supplied-p)
          (sandbox-mode nil sandbox-mode-supplied-p)
          (workspace-root nil workspace-root-supplied-p)
          (additional-roots nil additional-roots-supplied-p)
          (allow-network-p nil allow-network-p-supplied-p)
          (timeout nil timeout-supplied-p)
          (max-attempts nil max-attempts-supplied-p))
  "Create the built-in core guarded tool executor plugin."
  (make-instance 'tool-executor-core-plugin
                 :id id
                 :name "Core tool executor plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :executor executor
                 :config
                 (list :approval-policy (if approval-policy-supplied-p
                                           approval-policy :ask)
                       :sandbox-mode (if sandbox-mode-supplied-p
                                          sandbox-mode :workspace-write)
                       :workspace-root (if workspace-root-supplied-p
                                           workspace-root nil)
                       :additional-roots (if additional-roots-supplied-p
                                             additional-roots nil)
                       :allow-network-p (if allow-network-p-supplied-p
                                            allow-network-p nil)
                       :timeout (if timeout-supplied-p timeout nil)
                       :max-attempts (if max-attempts-supplied-p
                                         max-attempts 1))
                 :required-service-injections
                 '((:id :tool-registry :contract-version "1.0")
                   (:id :security-manager :contract-version "1.0")
                   (:id :execution-service :contract-version "1.0"))
                 :service-contracts
                 (list (list :id :tool-executor
                             :version
                             +tool-executor-service-contract-version+))))

(defmethod plugin-initialize ((plugin tool-executor-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin tool-executor-core-plugin) context)
  (let* ((registry (%tool-plugin-resolve-service context :tool-registry))
         (security-manager
           (%tool-plugin-resolve-service context :security-manager))
         (execution-service
           (%tool-plugin-resolve-service context :execution-service))
         (existing (context-get context +tool-executor-context-key+ nil))
         (existing (and (typep existing 'tool-executor) existing)))
    (unless (typep registry 'tool-registry)
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor requires :TOOL-REGISTRY to provide a TOOL-REGISTRY, got ~S."
                             registry)))
    (unless (typep security-manager 'security-manager)
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor requires :SECURITY-MANAGER to provide a SECURITY-MANAGER, got ~S."
                             security-manager)))
    (unless (typep execution-service 'execution-service)
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor requires :EXECUTION-SERVICE to provide an EXECUTION-SERVICE, got ~S."
                             execution-service)))
    (let* ((workspace-root
             (or (plugin-config-value plugin :workspace-root)
                 (namestring (uiop:getcwd))))
           (executor
             (or (tool-executor-plugin-executor plugin)
                 existing
                 (make-tool-executor
                  :approval-hook (context-get context :approval-hook nil)
                  :question-hook (context-get context :question-hook nil)
                  :approval-policy (plugin-config-value plugin :approval-policy)
                  :security-manager security-manager
                  :execution-service execution-service
                  :sandbox-policy
                  (make-sandbox-policy
                   :mode (plugin-config-value plugin :sandbox-mode)
                   :workspace-roots (list workspace-root)
                   :additional-roots
                   (plugin-config-value plugin :additional-roots)
                   :allow-network-p
                   (plugin-config-value plugin :allow-network-p))
                  :timeout (plugin-config-value plugin :timeout)
                  :max-attempts (plugin-config-value plugin :max-attempts))))
           (created-p (not (and existing (eq executor existing)))))
      (unless (typep executor 'tool-executor)
        (error 'invalid-tool-pipeline
               :reason (format nil "Tool executor plugin requires a TOOL-EXECUTOR, got ~S."
                               executor)))
      (setf (tool-executor-plugin-executor plugin) executor
            (tool-executor-plugin-created-p plugin) created-p
            (tool-executor-plugin-registry plugin) registry
            (tool-executor-plugin-security-manager plugin) security-manager
            (tool-executor-plugin-execution-service plugin) execution-service)
      (%tool-plugin-install-context-binding
       context +tool-executor-context-key+ executor
       "restore tool executor context binding")
      (plugin-provide-service :tool-executor
                              :value executor
                              :scope :singleton
                              :contract-version
                              +tool-executor-service-contract-version+)
      (%tool-plugin-register-runtime-capability
       plugin context :tool-executor executor
       +tool-executor-service-contract-version+)
      (diagnostics-emit context :info
                        (format nil "Tool executor core plugin ~S started."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :tool-executor
                                    :created-p created-p
                                    :approval-policy
                                    (tool-executor-approval-policy executor)
                                    :sandbox-mode
                                    (let ((policy
                                            (tool-executor-sandbox-policy
                                             executor)))
                                      (and policy
                                           (sandbox-policy-mode policy)))
                                    :security-manager
                                    (security-manager-name security-manager)
                                    :execution-service
                                    (execution-service-name execution-service)))
      plugin)))

(defmethod plugin-stop ((plugin tool-executor-core-plugin) context)
  (let ((executor (tool-executor-plugin-executor plugin)))
    (when executor
      (when (eq (context-get context +tool-executor-context-key+ nil) executor)
        (context-remove context +tool-executor-context-key+))
      (diagnostics-emit context :info
                        (format nil "Tool executor core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :tool-executor)))
    (setf (tool-executor-plugin-executor plugin) nil
          (tool-executor-plugin-created-p plugin) nil
          (tool-executor-plugin-registry plugin) nil
          (tool-executor-plugin-security-manager plugin) nil
          (tool-executor-plugin-execution-service plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin tool-executor-core-plugin) context)
  (declare (ignore context))
  (setf (tool-executor-plugin-executor plugin) nil
        (tool-executor-plugin-created-p plugin) nil
        (tool-executor-plugin-registry plugin) nil
        (tool-executor-plugin-security-manager plugin) nil
        (tool-executor-plugin-execution-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin tool-executor-core-plugin) context)
  (let ((executor (tool-executor-plugin-executor plugin)))
    (if (and executor
             (context-has-p context +tool-executor-context-key+)
             (eq (context-get context +tool-executor-context-key+ nil) executor))
        :healthy
        :degraded)))
