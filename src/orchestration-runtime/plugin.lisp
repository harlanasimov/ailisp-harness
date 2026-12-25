(in-package #:ailh-orchestration-runtime)

;;; Orchestration runtime core plugin

(defun %orchestration-runtime-plugin-invalid (reason)
  (error 'invalid-orchestration-target :reason reason))

(defun %orchestration-runtime-plugin-resolve-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (%orchestration-runtime-plugin-invalid
       (format nil "Orchestration runtime plugin requires kernel service registry to resolve ~S."
               service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (%orchestration-runtime-plugin-invalid
         (format nil "Could not resolve required orchestration service ~S: ~A"
                 service-id condition))))))

(defun %orchestration-runtime-plugin-install-context-binding
    (context runtime)
  (let ((previous (context-get context +orchestration-runtime-context-key+ nil))
        (previous-present-p
          (context-has-p context +orchestration-runtime-context-key+)))
    (plugin-register-effect
     (lambda ()
       (if previous-present-p
           (context-set context +orchestration-runtime-context-key+ previous)
           (when (eq (context-get context +orchestration-runtime-context-key+ nil)
                     runtime)
             (context-remove context +orchestration-runtime-context-key+))))
     :description "restore orchestration runtime context binding")
    (context-set context +orchestration-runtime-context-key+ runtime)))

(defun %orchestration-runtime-plugin-contribute-tools
    (runtime registry executor)
  (let ((handlers (%product-handlers runtime))
        (contributed '()))
    (dolist (definition (orchestration-tool-definitions))
      (let* ((tool-id (ailh-ir:tool-definition-id definition))
             (handler (getf handlers tool-id)))
        (unless handler
          (%orchestration-runtime-plugin-invalid
           (format nil "Missing handler for orchestration tool ~S." tool-id)))
        (when (null (tool-registry-find registry tool-id))
          (tool-registry-register registry definition)
          (plugin-register-effect
           (lambda ()
             (when (eq (tool-registry-find registry tool-id) definition)
               (tool-registry-remove registry tool-id)))
           :description
           (format nil "remove orchestration tool definition ~S" tool-id))
          (setf contributed (append contributed (list tool-id))))
        (when (null (tool-executor-find executor tool-id))
          (tool-executor-register executor tool-id handler)
          (plugin-register-effect
           (lambda ()
             (when (eq (tool-executor-find executor tool-id) handler)
               (tool-executor-unregister executor tool-id)))
           :description
           (format nil "remove orchestration tool handler ~S" tool-id)))
        (when (null (tool-executor-find-permission executor tool-id))
          (let ((permission
                  (make-tool-permission
                   :tool-id tool-id
                   :risk-level
                   (if (member tool-id +orchestration-read-tool-ids+ :test #'eq)
                       :low
                       :medium)
                   :requires-approval-p nil)))
            (tool-executor-register-permission executor permission)
            (plugin-register-effect
             (lambda ()
               (when (eq (tool-executor-find-permission executor tool-id)
                         permission)
                 (tool-executor-remove-permission executor tool-id)))
             :description
             (format nil "remove orchestration tool permission ~S" tool-id))))))
    (nreverse contributed)))

(defclass orchestration-runtime-core-plugin (plugin)
  ((runtime :initarg :runtime :initform nil
            :accessor orchestration-runtime-plugin-runtime)
   (created-p :initform nil
              :accessor %orchestration-runtime-plugin-created-p)
   (runtime-tools-registered-p :initform nil
                               :accessor %orchestration-runtime-plugin-tools-registered-p))
  (:documentation "Core plugin providing the :ORCHESTRATION-RUNTIME service.

The plugin requires :TOOL-REGISTRY, :TOOL-EXECUTOR, :SKILL-REGISTRY,
:WORKFLOW-REGISTRY, and :SUBAGENT-MANAGER, assembles or reuses an
ORCHESTRATION-RUNTIME, contributes missing orchestration product tools into
the guarded tool pipeline with rollback effects, publishes the service, and
installs the :ailh-orchestration/runtime context binding with scope-owned
cleanup."))

(defmethod plugin-config-spec ((plugin orchestration-runtime-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :register-tools-p
                          :type '(member t nil)
                          :default t)))

(defun make-orchestration-runtime-core-plugin
    (&key (id :core/orchestration)
          (version +ailisp-harness-version+)
          runtime
          (register-tools-p nil register-tools-p-supplied-p))
  "Create the built-in core orchestration runtime plugin."
  (when (and runtime (not (typep runtime 'orchestration-runtime)))
    (%orchestration-runtime-plugin-invalid
     (format nil "Orchestration runtime plugin requires an ORCHESTRATION-RUNTIME, got ~S."
             runtime)))
  (make-instance 'orchestration-runtime-core-plugin
                 :id id
                 :name "Core orchestration runtime plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :runtime runtime
                 :config
                 (list :register-tools-p
                       (if register-tools-p-supplied-p
                           register-tools-p
                           t))
                 :required-service-injections
                 '((:id :tool-registry :contract-version "1.0")
                   (:id :tool-executor :contract-version "1.0")
                   (:id :skill-registry :contract-version "1.0")
                   (:id :workflow-registry :contract-version "1.0")
                   (:id :subagent-manager :contract-version "1.0"))
                 :optional-service-injections
                 '((:id :session-persistence :contract-version "1.0"))
                 :service-contracts
                 (list (list :id :orchestration-runtime
                             :version
                             +orchestration-runtime-service-contract-version+))))

(defmethod plugin-initialize ((plugin orchestration-runtime-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin orchestration-runtime-core-plugin) context)
  (let* ((tool-registry
           (%orchestration-runtime-plugin-resolve-service context
                                                          :tool-registry))
         (tool-executor
           (%orchestration-runtime-plugin-resolve-service context
                                                          :tool-executor))
         (skill-registry
           (%orchestration-runtime-plugin-resolve-service context
                                                          :skill-registry))
         (skill-catalog (context-skill-catalog context))
         (workflow-registry
           (%orchestration-runtime-plugin-resolve-service context
                                                          :workflow-registry))
         (subagent-manager
           (%orchestration-runtime-plugin-resolve-service context
                                                          :subagent-manager))
         (existing (let ((value (context-get
                                 context
                                 +orchestration-runtime-context-key+ nil)))
                     (and (orchestration-runtime-p value) value)))
         (runtime
           (or (orchestration-runtime-plugin-runtime plugin)
               existing
               (make-orchestration-runtime
                :context context
                :tool-registry tool-registry
                :tool-executor tool-executor
                :skill-catalog skill-catalog
                :workflow-registry workflow-registry
                :subagent-manager subagent-manager))))
    (unless (typep tool-registry 'tool-registry)
      (%orchestration-runtime-plugin-invalid
       (format nil "Orchestration runtime plugin requires a TOOL-REGISTRY, got ~S."
               tool-registry)))
    (unless (typep tool-executor 'tool-executor)
      (%orchestration-runtime-plugin-invalid
       (format nil "Orchestration runtime plugin requires a TOOL-EXECUTOR, got ~S."
               tool-executor)))
    (unless (typep skill-registry 'skill-registry)
      (%orchestration-runtime-plugin-invalid
       (format nil "Orchestration runtime plugin requires a SKILL-REGISTRY, got ~S."
               skill-registry)))
    (unless (typep skill-catalog 'skill-catalog)
      (%orchestration-runtime-plugin-invalid
       (format nil "Orchestration runtime plugin requires a SKILL-CATALOG in context, got ~S."
               skill-catalog)))
    (unless (typep workflow-registry 'workflow-registry)
      (%orchestration-runtime-plugin-invalid
       (format nil "Orchestration runtime plugin requires a WORKFLOW-REGISTRY, got ~S."
               workflow-registry)))
    (unless (typep subagent-manager 'subagent-manager)
      (%orchestration-runtime-plugin-invalid
       (format nil "Orchestration runtime plugin requires a SUBAGENT-MANAGER, got ~S."
               subagent-manager)))
    (unless (typep runtime 'orchestration-runtime)
      (%orchestration-runtime-plugin-invalid
       (format nil "Orchestration runtime plugin requires an ORCHESTRATION-RUNTIME, got ~S."
               runtime)))
    (let ((contributed-tool-ids '()))
      (when (plugin-config-value plugin :register-tools-p)
        (setf contributed-tool-ids
              (%orchestration-runtime-plugin-contribute-tools
               runtime tool-registry tool-executor)))
      (setf (orchestration-runtime-plugin-runtime plugin) runtime
            (%orchestration-runtime-plugin-created-p plugin)
            (not (and existing (eq runtime existing)))
            (%orchestration-runtime-plugin-tools-registered-p plugin)
            (not (null contributed-tool-ids)))
      (%orchestration-runtime-plugin-install-context-binding context runtime)
      (plugin-provide-service :orchestration-runtime
                              :value runtime
                              :scope :singleton
                              :contract-version
                              +orchestration-runtime-service-contract-version+)
      (diagnostics-emit context :info
                        (format nil "Orchestration runtime core plugin ~S started."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :orchestration-runtime
                                    :workflow-ids
                                    (mapcar #'%product-name-string
                                            (workflow-registry-ids
                                             workflow-registry))
                                    :skill-ids
                                    (mapcar #'%product-name-string
                                            (skill-registry-ids
                                             skill-registry))
                                    :subagent-provider-ids
                                    (mapcar #'%product-name-string
                                            (subagent-provider-ids
                                             (subagent-manager-providers
                                              subagent-manager)))
                                    :contributed-tool-ids contributed-tool-ids
                                    :tool-count
                                    (length contributed-tool-ids))))
    plugin))

(defmethod plugin-stop ((plugin orchestration-runtime-core-plugin) context)
  (let ((runtime (orchestration-runtime-plugin-runtime plugin)))
    (when runtime
      (when (eq (context-get context
                             +orchestration-runtime-context-key+ nil)
                runtime)
        (context-remove context +orchestration-runtime-context-key+))
      (diagnostics-emit context :info
                        (format nil "Orchestration runtime core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :orchestration-runtime)))
    (setf (orchestration-runtime-plugin-runtime plugin) nil
          (%orchestration-runtime-plugin-created-p plugin) nil
          (%orchestration-runtime-plugin-tools-registered-p plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin orchestration-runtime-core-plugin) context)
  (declare (ignore context))
  (setf (orchestration-runtime-plugin-runtime plugin) nil
        (%orchestration-runtime-plugin-created-p plugin) nil
        (%orchestration-runtime-plugin-tools-registered-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin orchestration-runtime-core-plugin) context)
  (let ((runtime (orchestration-runtime-plugin-runtime plugin)))
    (if (and runtime
             (typep runtime 'orchestration-runtime)
             (context-has-p context
                            +orchestration-runtime-context-key+)
             (eq (context-get context
                              +orchestration-runtime-context-key+ nil)
                 runtime))
        :healthy
        :degraded)))
