(in-package #:lisp-harness.kernel)

(defgeneric plugin-id (plugin)
  (:documentation "Return the unique, non-nil symbol identifier of PLUGIN."))

(defgeneric plugin-name (plugin)
  (:documentation "Return the human-readable name of PLUGIN."))

(defgeneric plugin-version (plugin)
  (:documentation "Return the version string of PLUGIN."))

(defgeneric plugin-depends-on (plugin)
  (:documentation "Return the list of plugin ids that PLUGIN depends on."))

(defgeneric plugin-status (plugin)
  (:documentation "Return the lifecycle status keyword of PLUGIN.

Statuses are :NEW, :REGISTERED, :INITIALIZED, :STARTED, :STOPPED, and
:FAILED. Status transitions are owned by the kernel lifecycle functions."))

(defgeneric plugin-initialize (plugin context)
  (:documentation "Prepare PLUGIN for use, using services from CONTEXT.

Called once by the kernel after registration and before PLUGIN is started."))

(defgeneric plugin-start (plugin context)
  (:documentation "Activate PLUGIN and publish its services into CONTEXT.

Called once by the kernel after PLUGIN has been initialized."))

(defgeneric plugin-stop (plugin context)
  (:documentation "Deactivate PLUGIN and release resources, using CONTEXT.

Called by the kernel on shutdown and during rollback. A plugin may be
stopped after initialize even if start was never reached."))
