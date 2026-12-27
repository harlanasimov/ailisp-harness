(in-package #:ailh-workspace)

(defclass workspace-core-plugin (plugin)
  ((service :initarg :service :initform nil :accessor %workspace-plugin-service)
   (store :initarg :store :initform nil :accessor %workspace-plugin-store)
   (event-sink :initarg :event-sink :initform nil
               :accessor %workspace-plugin-event-sink))
  (:documentation "Core plugin providing the :WORKSPACE-SERVICE domain contract."))

(defun make-workspace-core-plugin
    (&key (id :core/workspace) (version +ailisp-harness-version+)
          service store event-sink)
  "Create the built-in RFC-0010 Workspace domain core plugin."
  (when (and service (not (typep service 'workspace-service)))
    (error 'invalid-workspace
           :reason (format nil "Workspace plugin service must be a WORKSPACE-SERVICE, got ~S."
                           service)))
  (when (and store (not (typep store 'workspace-store)))
    (error 'invalid-workspace
           :reason (format nil "Workspace plugin store must be a WORKSPACE-STORE, got ~S."
                           store)))
  (make-instance 'workspace-core-plugin
                 :id id
                 :name "Core Workspace domain plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :service service
                 :store store
                 :event-sink event-sink
                 :provided-services
                 (list (list :id :workspace-service
                             :version +workspace-service-contract-version+))))

(defmethod plugin-initialize ((plugin workspace-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-activate ((plugin workspace-core-plugin) context)
  (let ((service (or (%workspace-plugin-service plugin)
                     (make-workspace-service
                      :store (%workspace-plugin-store plugin)
                      :event-sink (%workspace-plugin-event-sink plugin)))))
    (setf (%workspace-plugin-service plugin) service)
    (plugin-provide-service :workspace-service
                            :value service
                            :scope :singleton
                            :contract-version +workspace-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Workspace domain core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :workspace-service
                                  :store-type (type-of (workspace-service-store service))))
    plugin))

(defmethod plugin-stop ((plugin workspace-core-plugin) context)
  (diagnostics-emit context :info
                    (format nil "Workspace domain core plugin ~S stopped."
                            (plugin-id plugin))
                    :data (list :plugin-id (plugin-id plugin)
                                :service-id :workspace-service))
  (setf (%workspace-plugin-store plugin) nil)
  plugin)

(defmethod plugin-unload ((plugin workspace-core-plugin) context)
  (declare (ignore context))
  (setf (%workspace-plugin-service plugin) nil
        (%workspace-plugin-store plugin) nil)
  plugin)

(defmethod plugin-health ((plugin workspace-core-plugin) context)
  (declare (ignore context))
  (if (%workspace-plugin-service plugin) :healthy :degraded))
