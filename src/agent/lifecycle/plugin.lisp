(in-package #:ailh-agent-lifecycle)

;;; Agent registry and lifecycle manager core plugins

(defparameter +agent-registry-service-contract-version+ "1.0"
  "Contract version for the :AGENT-REGISTRY service.")

(defparameter +agent-manager-service-contract-version+ "1.0"
  "Contract version for the :AGENT-MANAGER service.")

(defconstant +agent-registry-context-key+ :ailh-agent-lifecycle/agent-registry
  "Context key under which the core agent registry plugin installs its registry.")

(defconstant +agent-manager-context-key+ :AILH-RUNTIME/AGENT-MANAGER
  "Compatibility context key for the active AGENT-MANAGER.")

(defconstant +runtime-capability-bridge-context-key+
  :ailh-plugin/capability-bridge
  "Optional context hook installed by the host for capability plugin bridges.")

(defun %agent-plugin-install-context-binding (context key value description)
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

(defun %agent-plugin-register-runtime-capability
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

(defun %agent-plugin-resolve-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'invalid-agent-definition
             :reason
             (format nil "Agent plugin requires kernel service registry to resolve ~S."
                     service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (error 'invalid-agent-definition
               :reason
               (format nil "Could not resolve required agent service ~S: ~A"
                       service-id condition))))))

(defun %agent-plugin-resolve-optional-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (when registry
      (handler-case
          (service-registry-resolve registry service-id :context context)
        (error () nil)))))

(declaim (inline %agent-plugin-manager-counts))
(defun %agent-plugin-manager-counts (manager)
  (let ((registry (agent-manager-registry manager)))
    (list :definition-count (length (list-agent-definitions registry))
          :instance-count (length (list-agent-instances registry))
          :run-count (length (list-agent-runs registry)))))

;;; Agent registry core plugin

(defclass agent-registry-core-plugin (plugin)
  ((registry :initarg :registry :initform nil
             :accessor agent-registry-plugin-registry)
   (created-p :initform nil
              :accessor %agent-registry-plugin-created-p))
  (:documentation "Core plugin providing the :AGENT-REGISTRY service.

The plugin reuses a supplied or context-installed AGENT-REGISTRY or creates a
fresh one, publishes the service, installs the context binding with scope-owned
cleanup, and reports registry counts in diagnostics."))

(defun make-agent-registry-core-plugin
    (&key (id :core/agent-registry) (version +ailisp-harness-version+)
          registry)
  "Create the built-in core agent registry plugin."
  (when (and registry (not (typep registry 'agent-registry)))
    (error 'invalid-agent-definition
           :reason (format nil "Agent registry plugin requires an AGENT-REGISTRY, got ~S."
                           registry)))
  (make-instance 'agent-registry-core-plugin
                 :id id
                 :name "Core agent registry plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :registry registry
                 :service-contracts
                 (list (list :id :agent-registry
                             :version
                             +agent-registry-service-contract-version+))))

(defmethod plugin-initialize ((plugin agent-registry-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin agent-registry-core-plugin) context)
  (let* ((supplied (agent-registry-plugin-registry plugin))
         (existing (context-get context +agent-registry-context-key+ nil))
         (registry
           (or supplied
               (cond
                 ((null existing) (make-agent-registry))
                 ((typep existing 'agent-registry) existing)
                 (t
                  (error 'invalid-agent-definition
                         :reason
                         (format nil "Context agent registry must be an AGENT-REGISTRY, got ~S."
                                 existing)))))))
    (unless (typep registry 'agent-registry)
      (error 'invalid-agent-definition
             :reason (format nil "Agent registry plugin requires an AGENT-REGISTRY, got ~S."
                             registry)))
    (setf (agent-registry-plugin-registry plugin) registry
          (%agent-registry-plugin-created-p plugin) (null existing))
    (%agent-plugin-install-context-binding
     context +agent-registry-context-key+ registry
     "restore agent registry context binding")
    (plugin-provide-service :agent-registry
                            :value registry
                            :scope :singleton
                            :contract-version
                            +agent-registry-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Agent registry core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :agent-registry
                                  :definition-count
                                  (length (list-agent-definitions registry))
                                  :instance-count
                                  (length (list-agent-instances registry))
                                  :run-count
                                  (length (list-agent-runs registry))))
    plugin))

(defmethod plugin-stop ((plugin agent-registry-core-plugin) context)
  (let ((registry (agent-registry-plugin-registry plugin)))
    (when registry
      (when (eq (context-get context +agent-registry-context-key+ nil) registry)
        (context-remove context +agent-registry-context-key+))
      (diagnostics-emit context :info
                        (format nil "Agent registry core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :agent-registry)))
    (setf (agent-registry-plugin-registry plugin) nil
          (%agent-registry-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin agent-registry-core-plugin) context)
  (declare (ignore context))
  (setf (agent-registry-plugin-registry plugin) nil
        (%agent-registry-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin agent-registry-core-plugin) context)
  (let ((registry (agent-registry-plugin-registry plugin)))
    (if (and registry
             (typep registry 'agent-registry)
             (context-has-p context +agent-registry-context-key+)
             (eq (context-get context +agent-registry-context-key+ nil) registry))
        :healthy
        :degraded)))

;;; Agent manager/lifecycle core plugin

(defclass agent-manager-core-plugin (plugin)
  ((manager :initarg :manager :initform nil
            :accessor agent-manager-plugin-manager)
   (agent-registry :initarg :agent-registry :initform nil
                   :accessor %agent-manager-plugin-registry)
   (agent-loop :initarg :agent-loop :initform nil
               :accessor %agent-manager-plugin-loop)
   (created-p :initform nil
              :accessor %agent-manager-plugin-created-p))
  (:documentation "Core plugin providing the :AGENT-MANAGER lifecycle service.

The plugin requires :AGENT-REGISTRY, :AGENT-LOOP, and :MODEL-GATEWAY, optionally
resolves :PERSISTENCE-SERVICE, constructs or reuses an AGENT-MANAGER, and
publishes lifecycle operations (run creation/execution, pause/resume,
checkpoints, recovery) through the service contract, context binding, and
legacy runtime :AGENT-MANAGER capability bridge."))

(defmethod plugin-config-spec ((plugin agent-manager-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :runtime-id
                          :type 'string
                          :default "agent-lifecycle")
        (make-config-spec :persist-p
                          :type '(member t nil)
                          :default t)))

(defun make-agent-manager-core-plugin
    (&key (id :core/agent-manager) (version +ailisp-harness-version+)
          manager agent-registry agent-loop
          (runtime-id nil runtime-id-supplied-p)
          (persist-p nil persist-p-supplied-p))
  "Create the built-in core agent manager/lifecycle plugin."
  (when (and manager (not (typep manager 'agent-manager)))
    (error 'invalid-agent-definition
           :reason (format nil "Agent manager plugin requires an AGENT-MANAGER, got ~S."
                           manager)))
  (when (and agent-registry (not (typep agent-registry 'agent-registry)))
    (error 'invalid-agent-definition
           :reason (format nil "Agent manager plugin registry must be an AGENT-REGISTRY, got ~S."
                           agent-registry)))
  (when (and agent-loop (not (typep agent-loop 'agent-loop)))
    (error 'invalid-agent-definition
           :reason (format nil "Agent manager plugin loop must be an AGENT-LOOP, got ~S."
                           agent-loop)))
  (make-instance 'agent-manager-core-plugin
                 :id id
                 :name "Core agent manager plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :manager manager
                 :agent-registry agent-registry
                 :agent-loop agent-loop
                 :config
                 (list :runtime-id (if runtime-id-supplied-p
                                       runtime-id
                                       "agent-lifecycle")
                       :persist-p (if persist-p-supplied-p
                                      persist-p
                                      t))
                 :required-service-injections
                 '((:id :agent-registry :contract-version "1.0")
                   (:id :agent-loop :contract-version "1.0")
                   (:id :model-gateway :contract-version "1.0"))
                 :service-contracts
                 (list (list :id :agent-manager
                             :version
                             +agent-manager-service-contract-version+))))

(defmethod plugin-initialize ((plugin agent-manager-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin agent-manager-core-plugin) context)
  (let* ((registry (or (%agent-manager-plugin-registry plugin)
                       (%agent-plugin-resolve-service
                        context :agent-registry)))
         (loop (or (%agent-manager-plugin-loop plugin)
                   (%agent-plugin-resolve-service context :agent-loop)))
         (runtime-id (plugin-config-value plugin :runtime-id))
         (persist-p (plugin-config-value plugin :persist-p))
         (_gateway (%agent-plugin-resolve-service context :model-gateway))
         (persistence
           (when persist-p
             (%agent-plugin-resolve-optional-service
              context :persistence-service)))
         (existing (context-get context +agent-manager-context-key+ nil))
         (manager
           (or (agent-manager-plugin-manager plugin)
               (and (typep existing 'agent-manager) existing)
               (make-agent-manager
                :registry registry
                :agent-loop loop
                :runtime-id runtime-id
                :persistence-service persistence))))
    (declare (ignore _gateway))
    (unless (typep registry 'agent-registry)
      (error 'invalid-agent-definition
             :reason (format nil "Agent manager plugin requires :AGENT-REGISTRY to provide an AGENT-REGISTRY, got ~S."
                             registry)))
    (unless (typep loop 'agent-loop)
      (error 'invalid-agent-definition
             :reason (format nil "Agent manager plugin requires :AGENT-LOOP to provide an AGENT-LOOP, got ~S."
                             loop)))
    (unless (typep manager 'agent-manager)
      (error 'invalid-agent-definition
             :reason (format nil "Agent manager plugin requires an AGENT-MANAGER, got ~S."
                             manager)))
    (unless (and (stringp runtime-id) (plusp (length runtime-id)))
      (error 'invalid-agent-definition
             :reason "Agent manager runtime-id must be a non-empty string."))
    (setf (agent-manager-plugin-manager plugin) manager
          (%agent-manager-plugin-registry plugin) registry
          (%agent-manager-plugin-loop plugin) loop
          (%agent-manager-plugin-created-p plugin)
          (not (and existing (eq manager existing))))
    (%agent-plugin-install-context-binding
     context +agent-manager-context-key+ manager
     "restore agent manager context binding")
    (plugin-provide-service :agent-manager
                            :value manager
                            :scope :singleton
                            :contract-version
                            +agent-manager-service-contract-version+)
    (%agent-plugin-register-runtime-capability
     plugin context :agent-manager manager
     +agent-manager-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Agent manager core plugin ~S started."
                              (plugin-id plugin))
                      :data (append
                             (list :plugin-id (plugin-id plugin)
                                   :service-id :agent-manager
                                   :runtime-id (agent-manager-runtime-id manager)
                                   :agent-loop-type (type-of loop)
                                   :persist-p persist-p
                                   :persistence-present-p
                                   (not (null persistence)))
                             (%agent-plugin-manager-counts manager)))
    plugin))

(defmethod plugin-stop ((plugin agent-manager-core-plugin) context)
  (let ((manager (agent-manager-plugin-manager plugin)))
    (when manager
      (when (eq (context-get context +agent-manager-context-key+ nil) manager)
        (context-remove context +agent-manager-context-key+))
      (diagnostics-emit context :info
                        (format nil "Agent manager core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :agent-manager)))
    (setf (agent-manager-plugin-manager plugin) nil
          (%agent-manager-plugin-registry plugin) nil
          (%agent-manager-plugin-loop plugin) nil
          (%agent-manager-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin agent-manager-core-plugin) context)
  (declare (ignore context))
  (setf (agent-manager-plugin-manager plugin) nil
        (%agent-manager-plugin-registry plugin) nil
        (%agent-manager-plugin-loop plugin) nil
        (%agent-manager-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin agent-manager-core-plugin) context)
  (let ((manager (agent-manager-plugin-manager plugin)))
    (if (and manager
             (typep manager 'agent-manager)
             (context-has-p context +agent-manager-context-key+)
             (eq (context-get context +agent-manager-context-key+ nil) manager))
        :healthy
        :degraded)))
