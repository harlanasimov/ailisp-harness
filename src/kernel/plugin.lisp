(in-package #:lisp-harness.kernel)

(defclass <plugin> ()
  ((id :initarg :id
       :reader plugin-id)
   (name :initarg :name
         :reader %plugin-name)
   (version :initarg :version
            :initform "0.1.0"
            :reader plugin-version)
   (depends-on :initarg :depends-on
               :initform '()
               :reader plugin-depends-on)
   (status :initform :new
           :accessor plugin-status))
  (:documentation "Base class for harness plugins.

Subclasses specialize PLUGIN-INITIALIZE, PLUGIN-START, and PLUGIN-STOP as
needed. Lifecycle status is managed exclusively by the kernel."))

(defmethod initialize-instance :after ((plugin <plugin>) &key)
  (let ((id (plugin-id plugin))
        (version (plugin-version plugin)))
    (check-type id (and symbol (not null)))
    (check-type version string))
  (dolist (dependency (plugin-depends-on plugin))
    (check-type dependency (and symbol (not null)))))

(defmethod plugin-name ((plugin <plugin>))
  "Return the human-readable name of PLUGIN, defaulting to its id string."
  (let ((name (when (slot-boundp plugin 'name)
                (%plugin-name plugin))))
    (or name (symbol-name (plugin-id plugin)))))

(defmethod plugin-initialize ((plugin <plugin>) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-start ((plugin <plugin>) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-stop ((plugin <plugin>) context)
  (declare (ignore context))
  plugin)
