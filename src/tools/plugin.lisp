(in-package #:ailh-tools)

;;; Tool registry and guarded execution pipeline core plugins

(defparameter +tool-registry-service-contract-version+ "1.0"
  "Contract version for the :TOOL-REGISTRY service.")

(defparameter +tool-executor-service-contract-version+ "1.0"
  "Contract version for the :TOOL-EXECUTOR service.")

(defparameter +tool-provider-registry-service-contract-version+ "1.0"
  "Contract version for the :TOOL-PROVIDER-REGISTRY service.")

(defun %tool-plugin-resolve-service (context service-id)
  (handler-case
      (plugin-resolve-service service-id :context context)
    (error (condition)
      (error 'invalid-tool-pipeline
             :reason (format nil "Could not resolve required tool service ~S: ~A"
                             service-id condition)))))

;;; Tool registry core plugin

(defclass tool-registry-core-plugin (plugin)
  ((registry :initarg :registry :initform nil
             :accessor tool-registry-plugin-registry)
   (provider-registry :initarg :provider-registry :initform nil
                      :accessor tool-registry-plugin-provider-registry)
   (attached-scope :initform nil
                   :accessor tool-registry-plugin-attached-scope))
  (:documentation "Core plugin providing the scope-aware :TOOL-REGISTRY service.

The plugin reuses an injected or already-published registry or creates one,
attaches the kernel root scope so :TOOL contributions apply and unwind, and
publishes the service with scope-owned cleanup."))

(defun make-tool-registry-core-plugin
    (&key (id :core/tool-registry) (version +ailisp-harness-version+)
          registry provider-registry)
  "Create the built-in core tool registry plugin."
  (make-instance 'tool-registry-core-plugin
                 :id id
                 :name "Core tool registry plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :registry registry
                 :provider-registry provider-registry
                 :provided-services
                 (list (list :id :tool-registry
                             :version
                             +tool-registry-service-contract-version+)
                       (list :id :tool-provider-registry
                             :version
                             +tool-provider-registry-service-contract-version+))))

(defmethod plugin-initialize ((plugin tool-registry-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-activate ((plugin tool-registry-core-plugin) context)
  (let ((registry (or (tool-registry-plugin-registry plugin)
                      (make-tool-registry))))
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
          (plugin-register-resource
           (lambda ()
             (when (eq (tool-registry-scope registry) root)
               (setf (%tool-registry-scope-slot registry) nil)))
           :description "detach tool registry root scope"))))
    (let ((provider-registry
            (or (tool-registry-plugin-provider-registry plugin)
                (make-tool-provider-registry))))
      (unless (typep provider-registry 'tool-provider-registry)
        (error 'invalid-tool-provider
               :reason
               (format nil "Tool registry plugin requires a TOOL-PROVIDER-REGISTRY, got ~S."
                       provider-registry)))
      (setf (tool-registry-plugin-provider-registry plugin) provider-registry)
      (plugin-provide-service :tool-provider-registry
                              :value provider-registry
                              :scope :singleton
                              :contract-version
                              +tool-provider-registry-service-contract-version+))
    (setf (tool-registry-plugin-registry plugin) registry)
    (plugin-provide-service :tool-registry
                            :value registry
                            :scope :singleton
                            :contract-version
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
      (diagnostics-emit context :info
                        (format nil "Tool registry core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :tool-registry)))
    (setf (tool-registry-plugin-registry plugin) nil
          (tool-registry-plugin-provider-registry plugin) nil
          (tool-registry-plugin-attached-scope plugin) nil)
    plugin))

(defmethod plugin-unload ((plugin tool-registry-core-plugin) context)
  (declare (ignore context))
  (setf (tool-registry-plugin-registry plugin) nil
        (tool-registry-plugin-provider-registry plugin) nil
        (tool-registry-plugin-attached-scope plugin) nil)
  plugin)

(defmethod plugin-health ((plugin tool-registry-core-plugin) context)
  (let ((registry (tool-registry-plugin-registry plugin)))
    (if (and registry
             (eq (context-resolve-service context :tool-registry) registry))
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
   (security-pipeline :initarg :security-pipeline :initform nil
                      :accessor tool-executor-plugin-security-pipeline)
   (execution-service :initarg :execution-service :initform nil
                      :accessor tool-executor-plugin-execution-service)
   (approval-hook :initarg :approval-hook :initform nil
                  :accessor tool-executor-plugin-approval-hook)
   (question-hook :initarg :question-hook :initform nil
                  :accessor tool-executor-plugin-question-hook))
  (:documentation "Core plugin providing the guarded :TOOL-EXECUTOR pipeline.

The plugin requires :TOOL-REGISTRY, :SECURITY-MANAGER, :SECURITY-PIPELINE, and
:EXECUTION-SERVICE, configures approval policy and sandbox boundaries, reuses a
host-installed executor when present, applies explicitly injected approval and
question hooks, and publishes the service."))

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
          approval-hook
          question-hook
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
                 :kernel-min-version +ailisp-harness-version+
                 :executor executor
                 :approval-hook (%normalize-approval-hook approval-hook)
                 :question-hook (%normalize-question-hook question-hook)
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
                 :required-services
                 '((:id :tool-registry :contract-version "1.0")
                   (:id :security-manager :contract-version "1.0")
                   (:id :security-pipeline :contract-version "1.0")
                   (:id :execution-service :contract-version "1.0"))
                 :optional-services
                 (list (list :id :tool-approval-provider
                             :contract-version
                             +tool-approval-provider-service-contract-version+)
                       (list :id :question-provider
                             :contract-version
                             +question-provider-service-contract-version+))
                 :provided-services
                 (list (list :id :tool-executor
                             :version
                             +tool-executor-service-contract-version+))))

(defmethod plugin-initialize ((plugin tool-executor-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-activate ((plugin tool-executor-core-plugin) context)
  (let* ((registry (%tool-plugin-resolve-service context :tool-registry))
         (security-manager
           (%tool-plugin-resolve-service context :security-manager))
         (security-pipeline
           (%tool-plugin-resolve-service context :security-pipeline))
         (execution-service
           (%tool-plugin-resolve-service context :execution-service)))
    (unless (typep registry 'tool-registry)
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor requires :TOOL-REGISTRY to provide a TOOL-REGISTRY, got ~S."
                             registry)))
    (unless (typep security-manager 'security-manager)
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor requires :SECURITY-MANAGER to provide a SECURITY-MANAGER, got ~S."
                             security-manager)))
    (unless (typep security-pipeline 'security-pipeline-service)
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor requires :SECURITY-PIPELINE to provide a SECURITY-PIPELINE-SERVICE, got ~S."
                             security-pipeline)))
    (unless (typep execution-service 'execution-service)
      (error 'invalid-tool-pipeline
             :reason (format nil "Tool executor requires :EXECUTION-SERVICE to provide an EXECUTION-SERVICE, got ~S."
                             execution-service)))
    (let* ((kernel (current-kernel))
           (event-bus (and kernel (kernel-event-bus kernel)))
           (effect-pipeline (and kernel (kernel-effect-pipeline kernel)))
           (workspace-root
             (or (plugin-config-value plugin :workspace-root)
                 (namestring (uiop:getcwd))))
           (executor
             (or (tool-executor-plugin-executor plugin)
                 (make-tool-executor
                  :approval-hook (tool-executor-plugin-approval-hook plugin)
                  :question-hook (tool-executor-plugin-question-hook plugin)
                  :approval-policy (plugin-config-value plugin :approval-policy)
                  :security-manager security-manager
                  :execution-service execution-service
                  :event-bus event-bus
                  :effect-pipeline effect-pipeline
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
           (created-p (not (eq executor (tool-executor-plugin-executor plugin)))))
      (unless (typep executor 'tool-executor)
        (error 'invalid-tool-pipeline
               :reason (format nil "Tool executor plugin requires a TOOL-EXECUTOR, got ~S."
                               executor)))
      (when (and event-bus
                 (null (%tool-executor-event-bus executor)))
        (setf (%tool-executor-event-bus executor) event-bus))
      (when effect-pipeline
        (tool-executor-enable-effect-pipeline executor effect-pipeline))
      (setf (tool-executor-plugin-executor plugin) executor
            (tool-executor-plugin-created-p plugin) created-p
            (tool-executor-plugin-registry plugin) registry
            (tool-executor-plugin-security-manager plugin) security-manager
            (tool-executor-plugin-security-pipeline plugin) security-pipeline
            (tool-executor-plugin-execution-service plugin) execution-service)
      (plugin-provide-service :tool-executor
                              :value executor
                              :scope :singleton
                              :contract-version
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
      (diagnostics-emit context :info
                        (format nil "Tool executor core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :tool-executor)))
    (setf (tool-executor-plugin-executor plugin) nil
          (tool-executor-plugin-created-p plugin) nil
          (tool-executor-plugin-registry plugin) nil
          (tool-executor-plugin-security-manager plugin) nil
          (tool-executor-plugin-security-pipeline plugin) nil
          (tool-executor-plugin-execution-service plugin) nil)
    plugin))

(defmethod plugin-unload ((plugin tool-executor-core-plugin) context)
  (declare (ignore context))
  (setf (tool-executor-plugin-executor plugin) nil
        (tool-executor-plugin-created-p plugin) nil
        (tool-executor-plugin-registry plugin) nil
        (tool-executor-plugin-security-manager plugin) nil
        (tool-executor-plugin-security-pipeline plugin) nil
        (tool-executor-plugin-execution-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin tool-executor-core-plugin) context)
  (let ((executor (tool-executor-plugin-executor plugin)))
    (if (and executor
             (eq (context-resolve-service context :tool-executor) executor))
        :healthy
        :degraded)))
