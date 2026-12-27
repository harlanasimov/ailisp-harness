(in-package #:ailh-task)

(defclass task-core-plugin (plugin)
  ((service :initarg :service :initform nil :accessor %task-plugin-service)
   (store :initarg :store :initform nil :accessor %task-plugin-store)
   (event-sink :initarg :event-sink :initform nil
               :accessor %task-plugin-event-sink))
  (:documentation "Core plugin providing the :TASK-SERVICE domain contract."))

(defun make-task-core-plugin
    (&key (id :core/task) (version +ailisp-harness-version+)
          service store event-sink)
  "Create the built-in RFC-0010 Task domain core plugin."
  (when (and service (not (typep service 'task-service)))
    (error 'invalid-task
           :reason (format nil "Task plugin service must be a TASK-SERVICE, got ~S."
                           service)))
  (when (and store (not (typep store 'task-store)))
    (error 'invalid-task
           :reason (format nil "Task plugin store must be a TASK-STORE, got ~S."
                           store)))
  (make-instance 'task-core-plugin
                 :id id
                 :name "Core Task domain plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :service service
                 :store store
                 :event-sink event-sink
                 :provided-services
                 (list (list :id :task-service
                             :version +task-service-contract-version+))))

(defmethod plugin-initialize ((plugin task-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-activate ((plugin task-core-plugin) context)
  (let ((service (or (%task-plugin-service plugin)
                     (make-task-service
                      :store (%task-plugin-store plugin)
                      :event-sink (%task-plugin-event-sink plugin)))))
    (setf (%task-plugin-service plugin) service)
    (plugin-provide-service :task-service
                            :value service
                            :scope :singleton
                            :contract-version +task-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Task domain core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :task-service
                                  :store-type (type-of (task-service-store service))))
    plugin))

(defmethod plugin-stop ((plugin task-core-plugin) context)
  (diagnostics-emit context :info
                    (format nil "Task domain core plugin ~S stopped."
                            (plugin-id plugin))
                    :data (list :plugin-id (plugin-id plugin)
                                :service-id :task-service))
  (setf (%task-plugin-store plugin) nil)
  plugin)

(defmethod plugin-unload ((plugin task-core-plugin) context)
  (declare (ignore context))
  (setf (%task-plugin-service plugin) nil
        (%task-plugin-store plugin) nil)
  plugin)

(defmethod plugin-health ((plugin task-core-plugin) context)
  (declare (ignore context))
  (if (%task-plugin-service plugin) :healthy :degraded))
