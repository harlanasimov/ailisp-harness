(in-package #:ailh.plugin.example)

(defconstant +greeting-service-key+ :ailh.plugin.example/greeting
  "Context key under which the example plugin publishes its greeting service.")

(defclass <greeting-service> ()
  ((message :initarg :message
            :reader greeting-message))
  (:documentation "Trivial service published into the kernel context by the example plugin."))

(defclass <example-plugin> (<plugin>)
  ()
  (:documentation "Example plugin that publishes a greeting service while started.

It demonstrates declarative configuration, context injection, and explicit
lifecycle methods without coupling the kernel to any concrete capability."))

(defmethod plugin-config-spec ((plugin <example-plugin>))
  (declare (ignore plugin))
  (list (make-config-spec :greeting
                          :type 'string
                          :default "Hello from the example plugin.")))

(defun make-example-plugin (&key (id :example) greeting)
  "Create an example plugin with the given plugin ID and optional greeting."
  (make-instance '<example-plugin>
                 :id id
                 :name "Example Plugin"
                 :version +ailisp-harness-version+
                 :config (when greeting
                           (list :greeting greeting))))

(defun example-plugin-greeting (plugin)
  "Return the configured greeting message of example PLUGIN."
  (plugin-config-value plugin :greeting))

(defmethod plugin-start ((plugin <example-plugin>) context)
  (context-set context
               +greeting-service-key+
               (make-instance '<greeting-service>
                              :message (example-plugin-greeting plugin)))
  plugin)

(defmethod plugin-stop ((plugin <example-plugin>) context)
  (context-remove context +greeting-service-key+)
  plugin)
