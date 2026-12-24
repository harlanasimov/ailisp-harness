(in-package #:ailh-runtime)

(defparameter +runtime-capability-registry-context-key+
  :ailh-runtime/capability-registry)
(defparameter +runtime-agent-manager-context-key+
  :ailh-runtime/agent-manager)
(defparameter +runtime-capability-bridge-context-key+
  :ailh-plugin/capability-bridge
  "Context key for the optional capability-plugin compatibility bridge hooks.")

(defun %capability-contract-version-valid-p (version)
  (and (stringp version)
       (plusp (length version))
       (every (lambda (character)
                (or (digit-char-p character) (char= character #\.)))
              version)))

(defclass runtime-capability-definition ()
  ((id :initarg :id :reader runtime-capability-id)
   (contract-version :initarg :contract-version :initform "1.0"
                     :reader runtime-capability-contract-version)
   (factory :initarg :factory :initform nil
            :reader runtime-capability-factory)
   (value :initarg :value :initform nil
          :reader runtime-capability-value)
   (value-supplied-p :initarg :value-supplied-p :initform nil
                     :reader %runtime-capability-value-supplied-p)
   (owner :initarg :owner :initform nil
          :reader runtime-capability-owner)
   (metadata :initarg :metadata :initform nil
             :reader runtime-capability-metadata))
  (:documentation "Registered provider definition for one runtime capability."))

(defclass runtime-capability-registry ()
  ((definitions :initform (make-hash-table :test #'eq)
                :reader %runtime-capability-definitions)
   (order :initform '()
          :accessor %runtime-capability-order)
   (lock :initform (make-lock :name "runtime-capability-registry")
         :reader %runtime-capability-lock))
  (:documentation "Thread-safe registry of runtime capability providers."))

(defun make-runtime-capability-registry ()
  "Create an empty RUNTIME-CAPABILITY-REGISTRY."
  (make-instance 'runtime-capability-registry))

(defgeneric runtime-capability-register (registry id &key contract-version
                                                          factory value
                                                          owner metadata replace)
  (:documentation "Register capability provider ID in REGISTRY and return its definition."))

(defmethod runtime-capability-register ((registry runtime-capability-registry) id
                                        &key (contract-version "1.0") factory
                                          (value nil value-supplied-p)
                                          owner metadata replace)
  (check-type registry runtime-capability-registry)
  (unless (and id (symbolp id))
    (error 'invalid-runtime-config
           :reason (format nil "Capability id must be a non-nil symbol, got ~S." id)))
  (unless (%capability-contract-version-valid-p contract-version)
    (error 'invalid-runtime-config
           :reason (format nil "Capability contract version must be dotted numeric, got ~S."
                           contract-version)))
  (when (and factory value-supplied-p)
    (error 'invalid-runtime-config
           :reason "Capability registration accepts either :FACTORY or :VALUE, not both."))
  (when (and factory (not (functionp factory)))
    (error 'invalid-runtime-config
           :reason (format nil "Capability factory must be a function, got ~S." factory)))
  (when (and (null factory) (not value-supplied-p))
    (error 'invalid-runtime-config
           :reason "Capability registration requires :FACTORY or :VALUE."))
  (unless (or (null metadata)
              (and (listp metadata) (evenp (length metadata))))
    (error 'invalid-runtime-config
           :reason "Capability metadata must be NIL or a property list."))
  (with-lock ((%runtime-capability-lock registry))
    (let ((existing (gethash id (%runtime-capability-definitions registry))))
      (when (and existing (not replace))
        (error 'invalid-runtime-config
               :reason (format nil "Runtime capability ~S is already registered." id)))
      (let ((definition
              (make-instance 'runtime-capability-definition
                             :id id :contract-version contract-version
                             :factory factory :value value
                             :value-supplied-p value-supplied-p
                             :owner owner :metadata metadata)))
        (setf (gethash id (%runtime-capability-definitions registry)) definition)
        (unless existing
          (setf (%runtime-capability-order registry)
                (append (%runtime-capability-order registry) (list id))))
        definition))))

(defgeneric runtime-capability-unregister (registry id)
  (:documentation "Remove capability ID from REGISTRY and return its definition or NIL."))

(defmethod runtime-capability-unregister ((registry runtime-capability-registry) id)
  (check-type registry runtime-capability-registry)
  (with-lock ((%runtime-capability-lock registry))
    (let ((definition (gethash id (%runtime-capability-definitions registry))))
      (when definition
        (remhash id (%runtime-capability-definitions registry))
        (setf (%runtime-capability-order registry)
              (remove id (%runtime-capability-order registry) :test #'eq)))
      definition)))

(defgeneric runtime-capability-find (registry id)
  (:documentation "Return the capability definition ID in REGISTRY, or NIL."))

(defmethod runtime-capability-find ((registry runtime-capability-registry) id)
  (check-type registry runtime-capability-registry)
  (with-lock ((%runtime-capability-lock registry))
    (gethash id (%runtime-capability-definitions registry))))

(defgeneric runtime-capability-ids (registry)
  (:documentation "Return registered capability ids in registration order."))

(defmethod runtime-capability-ids ((registry runtime-capability-registry))
  (check-type registry runtime-capability-registry)
  (with-lock ((%runtime-capability-lock registry))
    (copy-list (%runtime-capability-order registry))))

(defgeneric runtime-capability-resolve (registry id &key context require-version)
  (:documentation "Resolve capability ID from REGISTRY using CONTEXT.

When REQUIRE-VERSION is supplied the registered contract version must be at
least that version."))

(defmethod runtime-capability-resolve ((registry runtime-capability-registry) id
                                       &key context require-version)
  (check-type registry runtime-capability-registry)
  (let ((definition (runtime-capability-find registry id)))
    (unless definition
      (error 'invalid-runtime-config
             :reason (format nil "No runtime capability provider registered for ~S." id)))
    (when require-version
      (unless (%capability-contract-version-valid-p require-version)
        (error 'invalid-runtime-config
               :reason (format nil "Required contract version must be dotted numeric, got ~S."
                               require-version)))
      (when (< (compare-versions (runtime-capability-contract-version definition)
                                 require-version)
               0)
        (error 'invalid-runtime-config
               :reason (format nil "Capability ~S contract ~A does not satisfy required ~A."
                               id (runtime-capability-contract-version definition)
                               require-version))))
    (if (%runtime-capability-value-supplied-p definition)
        (runtime-capability-value definition)
        (funcall (runtime-capability-factory definition) context))))

(defun install-runtime-capability-registry (context registry)
  "Install REGISTRY into CONTEXT and return REGISTRY.

Also installs callback hooks under :AILH-RUNTIME/CAPABILITY-BRIDGE so domain
core plugins can publish compatibility capability values without depending on
this host package."
  (check-type context context)
  (check-type registry runtime-capability-registry)
  (context-set context +runtime-capability-registry-context-key+ registry)
  (context-set context +runtime-capability-bridge-context-key+
               (list :register
                     (lambda (id &rest options)
                       (apply #'runtime-capability-register registry id
                              :replace t options))
                     :unregister
                     (lambda (id)
                       (runtime-capability-unregister registry id))))
  registry)

(defun context-runtime-capability-registry (context)
  "Return the RUNTIME-CAPABILITY-REGISTRY installed in CONTEXT, or NIL."
  (check-type context context)
  (let ((registry (context-get context +runtime-capability-registry-context-key+ nil)))
    (and (typep registry 'runtime-capability-registry) registry)))

(define-condition runtime-capability-plugin-deprecated (warning)
  ((plugin-id :initarg :plugin-id :reader runtime-capability-plugin-deprecated-plugin-id)
   (capability-id :initarg :capability-id
                  :reader runtime-capability-plugin-deprecated-capability-id))
  (:report (lambda (condition stream)
             (format stream
                     "Runtime capability plugin ~S (capability ~S) is deprecated: ~A Migration window: AP5-04 through AP6-06; removal conditions are documented in docs/configuration.md#deprecations-and-migration-window."
                     (runtime-capability-plugin-deprecated-plugin-id condition)
                     (runtime-capability-plugin-deprecated-capability-id condition)
                     "provide a versioned kernel service contract or :plugins row instead of the runtime-capability-plugin compatibility bridge.")))
  (:documentation "Signaled when the deprecated runtime-capability-plugin compatibility bridge is constructed."))

(defparameter +runtime-capability-plugin-deprecation-replacement+
  "Provide a domain core plugin or :plugins row publishing a versioned kernel service contract (for example :prompt-registry, :model-gateway, or :tool-executor) instead of registering a runtime capability through runtime-capability-plugin.")

(defparameter +runtime-capability-plugin-deprecation-migration+
  "Move the capability provider into a core/domain plugin that declares :service-contracts and required service injections, select it through :plugin-bundles/:plugins rows, and remove the legacy runtime capability registration once consumers resolve the kernel service contract.")

(defclass runtime-capability-plugin (plugin)
  ((capability-id :initarg :capability-id :reader runtime-capability-plugin-id)
   (capability-contract-version :initarg :capability-contract-version
                                :initform "1.0"
                                :reader runtime-capability-plugin-contract-version)
   (capability-factory :initarg :capability-factory
                       :reader runtime-capability-plugin-factory)
   (capability-replace :initarg :capability-replace :initform t
                       :reader runtime-capability-plugin-replace)
   (metadata :initarg :metadata :initform nil
             :reader runtime-capability-plugin-metadata)
   (registered-p :initform nil :accessor %runtime-capability-plugin-registered-p))
  (:documentation "Kernel plugin that registers a runtime capability provider while started."))

(defun make-runtime-capability-plugin (&key id name version capability-id
                                           (contract-version "1.0") factory
                                           (replace t) runtime-min-version
                                           runtime-max-version metadata
                                           depends-on optional-dependencies
                                           version-requirements)
  "Create a plugin that registers CAPABILITY-ID with FACTORY on start."
  (unless (and id (symbolp id))
    (error 'invalid-runtime-config
           :reason "Runtime capability plugin requires a non-nil symbol :ID."))
  (unless (and capability-id (symbolp capability-id))
    (error 'invalid-runtime-config
           :reason "Runtime capability plugin requires a non-nil symbol :CAPABILITY-ID."))
  (unless (functionp factory)
    (error 'invalid-runtime-config
           :reason "Runtime capability plugin requires a function :FACTORY."))
  (warn 'runtime-capability-plugin-deprecated
        :plugin-id id
        :capability-id capability-id)
  (make-instance 'runtime-capability-plugin
                 :id id
                 :name (or name (format nil "Runtime capability ~S" capability-id))
                 :version (or version +ailisp-harness-version+)
                 :depends-on (copy-list depends-on)
                 :optional-dependencies (copy-list optional-dependencies)
                 :version-requirements (copy-tree version-requirements)
                 :runtime-min-version runtime-min-version
                 :runtime-max-version runtime-max-version
                 :manifest-version 1
                 :config nil
                 :capability-id capability-id
                 :capability-contract-version contract-version
                 :capability-factory factory
                 :capability-replace replace
                 :metadata metadata))

(defmethod plugin-start ((plugin runtime-capability-plugin) context)
  (let ((registry (or (context-runtime-capability-registry context)
                      (error 'invalid-runtime-config
                             :reason "Runtime capability plugin requires a capability registry in context."))))
    (runtime-capability-register
     registry
     (runtime-capability-plugin-id plugin)
     :contract-version (runtime-capability-plugin-contract-version plugin)
     :factory (runtime-capability-plugin-factory plugin)
     :owner (plugin-id plugin)
     :replace (runtime-capability-plugin-replace plugin))
    (setf (%runtime-capability-plugin-registered-p plugin) t)
    plugin))

(defmethod plugin-stop ((plugin runtime-capability-plugin) context)
  (let ((registry (context-runtime-capability-registry context)))
    (when (and registry (%runtime-capability-plugin-registered-p plugin))
      (runtime-capability-unregister registry (runtime-capability-plugin-id plugin))
      (setf (%runtime-capability-plugin-registered-p plugin) nil)))
  plugin)

(defmethod plugin-health ((plugin runtime-capability-plugin) context)
  (let ((registry (context-runtime-capability-registry context)))
    (if (and registry (runtime-capability-find
                       registry (runtime-capability-plugin-id plugin)))
        :healthy
        :unhealthy)))

(defmethod plugin-deprecation-diagnostics ((plugin runtime-capability-plugin))
  (list (list :code :deprecation/runtime-capability-plugin
              :issue :deprecated-runtime-capability-plugin
              :severity :warning
              :status :deprecated
              :plugin-id (plugin-id plugin)
              :capability-id (runtime-capability-plugin-id plugin)
              :replacement +runtime-capability-plugin-deprecation-replacement+
              :migration +runtime-capability-plugin-deprecation-migration+
              :migration-window "AP5-04 through AP6-06"
              :removal-task :ap6-06
              :message
              (format nil
                      "Runtime capability plugin ~S uses the deprecated runtime-capability-plugin compatibility bridge for capability ~S."
                      (plugin-id plugin)
                      (runtime-capability-plugin-id plugin)))))

(defun %default-prompt-registry-capability-factory (context)
  (declare (ignore context))
  (make-prompt-section-registry))

(defun %default-content-store-capability-factory (context)
  (let ((config (getf context :config)))
    (if (runtime-config-artifact-directory config)
        (make-file-content-store
         :directory (runtime-config-artifact-directory config))
        (make-memory-content-store))))

(defun %default-attachment-store-capability-factory (context)
  (let ((config (getf context :config)))
    (make-attachment-store
     :directory (runtime-config-attachment-directory config)
     :max-files (runtime-config-attachment-max-files config)
     :max-image-bytes (runtime-config-attachment-max-image-bytes config)
     :max-file-bytes (runtime-config-attachment-max-file-bytes config)
     :max-total-bytes (runtime-config-attachment-max-total-bytes config))))

(defun %default-security-manager-capability-factory (context)
  (or (getf context :security-manager)
      (default-security-manager)))

(defun %default-execution-service-capability-factory (context)
  (getf context :execution-service))

(defun %default-execution-capability-factory (context)
  (let ((config (getf context :config)))
    (or (getf context :execution)
        (make-advanced-execution
         :workspace-root (runtime-config-workspace-root config)
         :workspace-directory (runtime-config-workspace-directory config)
         :terminal-config (runtime-config-terminal config)
         :run-code-config (runtime-config-run-code config)
         :worktree-config (runtime-config-worktrees config)
         :browser-adapter (getf context :browser-adapter)
         :computer-use-adapter (getf context :computer-use-adapter)
         :execution-service (getf context :execution-service)
         :security-manager (getf context :security-manager)))))

(defun %default-tool-registry-capability-factory (context)
  (declare (ignore context))
  (make-tool-registry))

(defun %default-tool-executor-capability-factory (context)
  (let ((config (getf context :config)))
    (make-tool-executor
     :approval-hook (getf context :approval-hook)
     :question-hook (getf context :question-hook)
     :approval-policy (runtime-config-approval-policy config)
     :security-manager (getf context :security-manager)
     :execution-service (getf context :execution-service)
     :sandbox-policy
     (make-sandbox-policy
      :mode (runtime-config-sandbox-mode config)
      :workspace-roots (list (runtime-config-workspace-root config))
      :additional-roots (runtime-config-additional-roots config)
      :allow-network-p (runtime-config-allow-network-p config)))))

(defun %default-model-gateway-capability-factory (context)
  (make-model-gateway :name "runtime-model-gateway"
                      :context (getf context :context)))

(defun %default-agent-manager-capability-factory (context)
  (let* ((config (getf context :config))
         (app-context (getf context :context))
         (existing (and (typep app-context 'context)
                        (context-get app-context +agent-manager-context-key+ nil)))
         (registry (and (typep app-context 'context)
                        (context-get app-context +agent-registry-context-key+ nil)))
         (loop (and (typep app-context 'context)
                    (context-get app-context +agent-loop-context-key+ nil))))
    (or (and (typep existing 'agent-manager) existing)
        (make-agent-manager
         :registry (and (typep registry 'agent-registry) registry)
         :agent-loop (and (typep loop 'agent-loop) loop)
         :runtime-id (or (getf context :runtime-id)
                         (runtime-config-id config))
         :persistence-service (getf context :persistence-service)))))

(defun register-default-runtime-capabilities (registry)
  "Register default runtime capability providers not already present in REGISTRY."
  (flet ((register-default (id factory &key (contract-version "1.0"))
           (unless (runtime-capability-find registry id)
             (runtime-capability-register registry id
                                          :contract-version contract-version
                                          :factory factory
                                          :owner :runtime-core))))
    (register-default :prompt-registry
                      #'%default-prompt-registry-capability-factory)
    (register-default :content-store
                      #'%default-content-store-capability-factory)
    (register-default :attachment-store
                      #'%default-attachment-store-capability-factory)
    (register-default :security-manager
                      #'%default-security-manager-capability-factory)
    (register-default :execution-service
                      #'%default-execution-service-capability-factory)
    (register-default :execution
                      #'%default-execution-capability-factory)
    (register-default :tool-registry
                      #'%default-tool-registry-capability-factory)
    (register-default :tool-executor
                      #'%default-tool-executor-capability-factory)
    (register-default :model-gateway
                      #'%default-model-gateway-capability-factory)
    (register-default :agent-manager
                      #'%default-agent-manager-capability-factory)
    registry))

(defun %make-built-in-core-capability-plugin
    (id capability-id name factory &key depends-on)
  (make-runtime-capability-plugin
   :id id
   :name name
   :version +ailisp-harness-version+
   :runtime-min-version +ailisp-harness-version+
   :capability-id capability-id
   :contract-version "1.0"
   :factory factory
   :depends-on depends-on))

(defun make-core-prompt-registry-plugin ()
  "Return the built-in core plugin for the :PROMPT-REGISTRY capability."
  (%make-built-in-core-capability-plugin
   :core/prompt-registry :prompt-registry "Core prompt registry capability plugin"
   #'%default-prompt-registry-capability-factory))

(defun make-core-content-store-plugin ()
  "Return the built-in core plugin for the :CONTENT-STORE capability."
  (%make-built-in-core-capability-plugin
   :core/content-store :content-store "Core content store capability plugin"
   #'%default-content-store-capability-factory))

(defun make-core-attachment-store-plugin ()
  "Return the built-in core plugin for the :ATTACHMENT-STORE capability."
  (%make-built-in-core-capability-plugin
   :core/attachment-store :attachment-store "Core attachment store capability plugin"
   #'%default-attachment-store-capability-factory))

(defun make-core-security-manager-plugin ()
  "Return the built-in core plugin for the :SECURITY-MANAGER capability."
  (%make-built-in-core-capability-plugin
   :core/security-manager :security-manager "Core security manager capability plugin"
   #'%default-security-manager-capability-factory))

(defun make-core-execution-service-plugin ()
  "Return the built-in core plugin for the :EXECUTION-SERVICE capability."
  (%make-built-in-core-capability-plugin
   :core/execution-service :execution-service "Core execution service capability plugin"
   #'%default-execution-service-capability-factory))

(defun make-core-execution-plugin ()
  "Return the built-in core plugin for the :EXECUTION capability."
  (%make-built-in-core-capability-plugin
   :core/execution :execution "Core execution capability plugin"
   #'%default-execution-capability-factory
   :depends-on '(:core/security-manager :core/execution-service)))

(defun make-core-tool-registry-plugin ()
  "Return the built-in core plugin for the :TOOL-REGISTRY capability."
  (%make-built-in-core-capability-plugin
   :core/tool-registry :tool-registry "Core tool registry capability plugin"
   #'%default-tool-registry-capability-factory))

(defun make-core-tool-executor-plugin ()
  "Return the built-in core plugin for the :TOOL-EXECUTOR capability."
  (%make-built-in-core-capability-plugin
   :core/tool-executor :tool-executor "Core tool executor capability plugin"
   #'%default-tool-executor-capability-factory
   :depends-on '(:core/tool-registry :core/security-manager
                 :core/execution-service)))

(defun make-core-model-gateway-plugin ()
  "Return the built-in core plugin for the :MODEL-GATEWAY capability."
  (%make-built-in-core-capability-plugin
   :core/model-gateway :model-gateway "Core model gateway capability plugin"
   #'%default-model-gateway-capability-factory))

(defun make-core-agent-manager-plugin ()
  "Return the built-in core plugin for the :AGENT-MANAGER capability."
  (%make-built-in-core-capability-plugin
   :core/agent-manager :agent-manager "Core agent manager capability plugin"
   #'%default-agent-manager-capability-factory
   :depends-on '(:core/model-gateway)))
