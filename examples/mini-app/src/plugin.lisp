(in-package #:mini-app)

(defconstant +echo-service-id+ :demo/echo
  "Kernel service id published by ECHO-PLUGIN.")

(defclass echo-service ()
  ((prefix :initarg :prefix
           :reader echo-service-prefix))
  (:documentation "Plain service value published through the kernel service registry."))

(defun echo-message (service text)
  "Return a prefixed echo of TEXT using SERVICE."
  (check-type service echo-service)
  (check-type text string)
  (format nil "~A: ~A" (echo-service-prefix service) text))

(defclass echo-plugin (plugin)
  ((service :initform nil
            :accessor echo-plugin-service))
  (:documentation "The simplest useful plugin: publishes one kernel service.

It demonstrates declarative configuration, lifecycle hooks, service
publication through PLUGIN-PROVIDE-SERVICE, diagnostics, health reporting, and
reversible cleanup."))

(defmethod plugin-config-spec ((plugin echo-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :prefix :type 'string :default "echo")))

(defun make-echo-plugin (&key (id :demo/echo) (prefix nil prefix-supplied-p))
  "Create an ECHO-PLUGIN with ID and optional PREFIX configuration."
  (make-instance 'echo-plugin
                 :id id
                 :name "Echo Plugin"
                 :version "1.0.0"
                 :kernel-min-version +ailisp-harness-version+
                 :provided-services (list (list :id +echo-service-id+
                                                :version "1.0"))
                 :configuration-requirements '(:optional (:prefix))
                 :config (when prefix-supplied-p (list :prefix prefix))))

(defmethod plugin-initialize ((plugin echo-plugin) context)
  (declare (ignore context))
  (setf (echo-plugin-service plugin)
        (make-instance 'echo-service
                       :prefix (plugin-config-value plugin :prefix)))
  plugin)

(defmethod plugin-activate ((plugin echo-plugin) context)
  (plugin-provide-service +echo-service-id+
                          :value (echo-plugin-service plugin)
                          :contract-version "1.0")
  (diagnostics-emit context :info
                    (format nil "Echo plugin ~S activated." (plugin-id plugin))
                    :data (list :plugin-id (plugin-id plugin)))
  plugin)

(defmethod plugin-stop ((plugin echo-plugin) context)
  (declare (ignore context))
  (setf (echo-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin echo-plugin) context)
  (let ((service (echo-plugin-service plugin)))
    (if (and service
             (eq (context-resolve-service context +echo-service-id+) service))
        :healthy
        :degraded)))
