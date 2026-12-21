(in-package #:lisp-harness.kernel)

(defgeneric plugin-id (plugin)
  (:documentation "Return the unique, non-nil symbol identifier of PLUGIN."))

(defgeneric plugin-name (plugin)
  (:documentation "Return the human-readable name of PLUGIN."))

(defgeneric plugin-version (plugin)
  (:documentation "Return the version string of PLUGIN.

Versions are numeric dotted strings such as \"0.1.0\"."))

(defgeneric plugin-depends-on (plugin)
  (:documentation "Return the list of plugin ids that PLUGIN requires."))

(defgeneric plugin-optional-dependencies (plugin)
  (:documentation "Return the list of plugin ids that PLUGIN can use if present."))

(defgeneric plugin-version-requirements (plugin)
  (:documentation "Return version requirement plists for PLUGIN's dependencies.

Each requirement is a plist of the form (:id ID :min-version STRING
:max-version STRING), where at least one bound is supplied and bounds are
inclusive."))

(defgeneric plugin-status (plugin)
  (:documentation "Return the lifecycle status keyword of PLUGIN.

Statuses are :NEW, :REGISTERED, :INITIALIZED, :STARTED, :STOPPED, :FAILED,
and :UNREGISTERED. Status transitions are owned by the kernel lifecycle
functions."))

(defgeneric plugin-config (plugin)
  (:documentation "Return the validated configuration plist of PLUGIN."))

(defgeneric plugin-config-spec (plugin)
  (:documentation "Return the configuration specification entries for PLUGIN.

Each entry is created with MAKE-CONFIG-SPEC. The default method returns NIL,
meaning PLUGIN accepts no configuration keys."))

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

(defgeneric observe-lifecycle-event (observer event)
  (:documentation "Handle a structured lifecycle EVENT emitted by a kernel.

Observers are invoked in the order they were added to the kernel. Observer
errors do not interrupt kernel lifecycle operations."))
