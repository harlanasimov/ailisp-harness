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
   (optional-dependencies :initarg :optional-dependencies
                          :initform '()
                          :reader plugin-optional-dependencies)
   (version-requirements :initarg :version-requirements
                         :initform '()
                         :reader plugin-version-requirements)
   (config :initarg :config
           :initform nil
           :accessor %plugin-config)
   (status :initform :new
           :accessor plugin-status))
  (:documentation "Base class for harness plugins.

Subclasses specialize PLUGIN-CONFIG-SPEC, PLUGIN-INITIALIZE, PLUGIN-START,
and PLUGIN-STOP as needed. Lifecycle status is managed exclusively by the
kernel."))

(defmethod initialize-instance :after ((plugin <plugin>) &key)
  (let ((id (plugin-id plugin))
        (version (plugin-version plugin)))
    (check-type id (and symbol (not null)))
    (check-type version string)
    (%validate-version-string version))
  (dolist (dependency (plugin-depends-on plugin))
    (check-type dependency (and symbol (not null))))
  (dolist (dependency (plugin-optional-dependencies plugin))
    (check-type dependency (and symbol (not null))))
  (setf (%plugin-config plugin)
        (%validate-plugin-config plugin (%plugin-config plugin)))
  (%validate-plugin-version-requirements plugin))

(defmethod plugin-name ((plugin <plugin>))
  "Return the human-readable name of PLUGIN, defaulting to its id string."
  (let ((name (when (slot-boundp plugin 'name)
                (%plugin-name plugin))))
    (or name (symbol-name (plugin-id plugin)))))

(defmethod plugin-config ((plugin <plugin>))
  "Return a copy of the validated configuration plist of PLUGIN."
  (copy-list (%plugin-config plugin)))

(defmethod plugin-config-spec ((plugin <plugin>))
  (declare (ignore plugin))
  nil)

(defun plugin-config-value (plugin key &optional (default nil default-supplied-p))
  "Return the configuration value for KEY from PLUGIN.

If KEY is absent and DEFAULT was supplied, return DEFAULT. Otherwise signal
MISSING-PLUGIN-CONFIG-KEY."
  (check-type plugin <plugin>)
  (check-type key (and symbol (not null)))
  (let ((config (plugin-config plugin)))
    (loop for (candidate value) on config by #'cddr
          when (eq candidate key)
            do (return-from plugin-config-value value))
    (if default-supplied-p
        default
        (error 'missing-plugin-config-key :plugin plugin :key key))))

(defmethod plugin-initialize ((plugin <plugin>) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-start ((plugin <plugin>) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-stop ((plugin <plugin>) context)
  (declare (ignore context))
  plugin)
