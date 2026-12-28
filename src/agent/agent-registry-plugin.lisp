(in-package #:ailh-agent-runtime)

;;; RFC-0009 Agent definition registry core plugin

(defparameter +agent-registry-service-contract-version+ "1.0"
  "Contract version for the :AGENT-REGISTRY service.")

(defclass agent-registry-core-plugin (plugin)
  ((registry :initarg :registry :initform nil
             :accessor agent-registry-plugin-registry)
   (created-p :initform nil
              :accessor %agent-registry-plugin-created-p))
  (:documentation "Core plugin providing the :AGENT-REGISTRY service.

The plugin reuses an injected or already-published AGENT-REGISTRY or creates a
fresh one, publishes the service with scope-owned cleanup, and reports registry
counts in diagnostics."))

(defun make-agent-registry-core-plugin
    (&key (id :core/agent-registry) (version +ailisp-harness-version+)
          registry)
  "Create the built-in core agent registry plugin."
  (when (and registry (not (typep registry 'agent-registry)))
    (error 'agent-definition-invalid
           :reason (format nil "Agent registry plugin requires an AGENT-REGISTRY, got ~S."
                           registry)))
  (make-instance 'agent-registry-core-plugin
                 :id id
                 :name "Core agent registry plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :registry registry
                 :provided-services
                 (list (list :id :agent-registry
                             :version
                             +agent-registry-service-contract-version+))))

(defmethod plugin-initialize ((plugin agent-registry-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-activate ((plugin agent-registry-core-plugin) context)
  (let ((registry (or (agent-registry-plugin-registry plugin)
                      (make-agent-registry))))
    (unless (typep registry 'agent-registry)
      (error 'agent-definition-invalid
             :reason (format nil "Agent registry plugin requires an AGENT-REGISTRY, got ~S."
                             registry)))
    (setf (agent-registry-plugin-registry plugin) registry
          (%agent-registry-plugin-created-p plugin) t)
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
                                  (length (list-agent-definitions registry))))
    plugin))

(defmethod plugin-stop ((plugin agent-registry-core-plugin) context)
  (let ((registry (agent-registry-plugin-registry plugin)))
    (when registry
      (diagnostics-emit context :info
                        (format nil "Agent registry core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :agent-registry)))
    (setf (agent-registry-plugin-registry plugin) nil
          (%agent-registry-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-unload ((plugin agent-registry-core-plugin) context)
  (declare (ignore context))
  (setf (agent-registry-plugin-registry plugin) nil
        (%agent-registry-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin agent-registry-core-plugin) context)
  (let ((registry (agent-registry-plugin-registry plugin)))
    (if (and registry
             (typep registry 'agent-registry)
             (eq (context-resolve-service context :agent-registry) registry))
        :healthy
        :degraded)))
