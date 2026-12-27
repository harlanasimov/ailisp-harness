(in-package #:ailh-example)

(defconstant +example-service-id+ :example/service
  "Kernel service id under which the example core plugin publishes its runtime.")

(defparameter +example-service-contract-version+ "1.0"
  "Contract version for the :EXAMPLE/SERVICE service.")

(defparameter +example-plugin-version+ "1.0.0"
  "Version of the example core plugin.")

(defclass example-core-plugin (plugin)
  ((runtime :initarg :runtime
            :initform nil
            :accessor example-core-plugin-runtime))
  (:documentation "Minimal built-in core plugin following the core plugin template.

While started it publishes a configured EXAMPLE-RUNTIME as :EXAMPLE/SERVICE and
exposes it as a scoped contribution. All contributions are attached to the
plugin scope and disposed on stop."))

(defun apply-example-prefix (prefix item)
  (let ((label (example-item-label item)))
    (format nil "~A:~A" prefix label)))

(defmethod plugin-config-spec ((plugin example-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :prefix
                          :type 'string
                          :default "example")))

(defun make-example-core-plugin (&key (id :core/example)
                                      (version +example-plugin-version+)
                                      (prefix "example"))
  "Create the built-in example core plugin with ID, VERSION, and PREFIX config."
  (make-instance 'example-core-plugin
                 :id id
                 :name "Example core plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :provided-services
                 (list (list :id +example-service-id+
                             :version +example-service-contract-version+))
                 :configuration-requirements '(:optional (:prefix))
                 :capabilities '(:example-renderer)
                 :permissions nil
                 :config (list :prefix prefix)))

(defun %build-example-runtime (plugin)
  (let ((runtime (make-example-runtime))
        (prefix (plugin-config-value plugin :prefix)))
    (example-runtime-register runtime (make-default-example-adapter))
    (example-runtime-register
     runtime
     (make-function-example-adapter
      :id :prefixed
      :function (lambda (item)
                  (apply-example-prefix prefix item))))
    runtime))

(defmethod plugin-initialize ((plugin example-core-plugin) context)
  (declare (ignore context))
  (setf (example-core-plugin-runtime plugin) (%build-example-runtime plugin))
  plugin)

(defmethod plugin-activate ((plugin example-core-plugin) context)
  (let ((runtime (or (example-core-plugin-runtime plugin)
                     (progn
                       (plugin-initialize plugin context)
                       (example-core-plugin-runtime plugin)))))
    (plugin-provide-service +example-service-id+
                            :value runtime
                            :scope :singleton
                            :contract-version +example-service-contract-version+)
    (plugin-contribute :example :runtime runtime)
    plugin))

(defmethod plugin-stop ((plugin example-core-plugin) context)
  (declare (ignore context))
  (setf (example-core-plugin-runtime plugin) nil)
  plugin)

(defmethod plugin-unload ((plugin example-core-plugin) context)
  (declare (ignore context))
  (setf (example-core-plugin-runtime plugin) nil)
  plugin)

(defmethod plugin-health ((plugin example-core-plugin) context)
  (let ((runtime (example-core-plugin-runtime plugin)))
    (if (and runtime
             (eq (context-resolve-service context +example-service-id+)
                 runtime))
        :healthy
        :degraded)))
