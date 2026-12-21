(in-package #:lisp-harness.plugin.example)

(defconstant +greeting-service-key+ :lisp-harness.plugin.example/greeting
  "Context key under which the example plugin publishes its greeting service.")

(defclass <greeting-service> ()
  ((message :initarg :message
            :reader greeting-message))
  (:documentation "Trivial service published into the kernel context by the example plugin."))

(defclass <example-plugin> (<plugin>)
  ((greeting :initarg :greeting
             :initform "Hello from the example plugin."
             :reader example-plugin-greeting))
  (:documentation "Example plugin that publishes a greeting service while started.

It demonstrates context injection and explicit lifecycle methods without
coupling the kernel to any concrete capability."))

(defun make-example-plugin (&key (id :example) greeting)
  "Create an example plugin with the given plugin ID and optional greeting."
  (make-instance '<example-plugin>
                 :id id
                 :name "Example Plugin"
                 :version "0.1.0"
                 :greeting (or greeting "Hello from the example plugin.")))

(defmethod plugin-start ((plugin <example-plugin>) context)
  (context-set context
               +greeting-service-key+
               (make-instance '<greeting-service>
                              :message (example-plugin-greeting plugin)))
  plugin)

(defmethod plugin-stop ((plugin <example-plugin>) context)
  (context-remove context +greeting-service-key+)
  plugin)
