(in-package #:ailh-kernel)

(defgeneric plugin-id (plugin)
  (:documentation "Return the unique, non-nil symbol identifier of PLUGIN."))

(defgeneric plugin-name (plugin)
  (:documentation "Return the human-readable name of PLUGIN."))

(defgeneric plugin-version (plugin)
  (:documentation "Return the version string of PLUGIN.

Versions are numeric dotted strings such as \"1.0.0\"."))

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

Statuses are :NEW, :REGISTERED, :WAITING, :INITIALIZED, :STARTED, :DEGRADED,
:STOPPED, :FAILED, and :UNREGISTERED. :WAITING means required services or
dependencies are unavailable; :DEGRADED means active with optional services
unavailable. Status transitions are owned by the kernel lifecycle functions."))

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

(defgeneric plugin-runtime-min-version (plugin)
  (:documentation "Return the minimum compatible AILisp Harness runtime version, or NIL."))

(defgeneric plugin-runtime-max-version (plugin)
  (:documentation "Return the maximum compatible AILisp Harness runtime version, or NIL."))

(defgeneric plugin-manifest-version (plugin)
  (:documentation "Return the plugin manifest schema version integer."))

(defgeneric plugin-service-contracts (plugin)
  (:documentation "Return declared service contract plists for PLUGIN."))

(defgeneric plugin-required-service-injections (plugin)
  (:documentation "Return required service injection plists for PLUGIN.

Each normalized entry has the form (:id SERVICE-ID :contract-version STRING)."))

(defgeneric plugin-optional-service-injections (plugin)
  (:documentation "Return optional service injection plists for PLUGIN.

Each normalized entry has the form (:id SERVICE-ID :contract-version STRING)."))

(defgeneric plugin-resolve (plugin resolver)
  (:documentation "Resolve PLUGIN dependencies and compatibility using RESOLVER.

Return true when resolution succeeds; signal a condition otherwise."))

(defgeneric plugin-install-resources (plugin context)
  (:documentation "Install PLUGIN resources using CONTEXT and return PLUGIN."))

(defgeneric plugin-dispose (plugin context)
  (:documentation "Dispose PLUGIN instance resources using CONTEXT and return PLUGIN."))

(defgeneric plugin-health (plugin context)
  (:documentation "Return a health keyword (for example :HEALTHY/:DEGRADED/:UNHEALTHY) for PLUGIN."))

(defgeneric plugin-migrate (plugin from-version context)
  (:documentation "Migrate PLUGIN state from FROM-VERSION using CONTEXT.

Returns true on success. Called by PLUGIN-UPGRADE."))

(defgeneric plugin-upgrade-instance (plugin from-version context)
  (:documentation "Prepare PLUGIN for upgrade from FROM-VERSION using CONTEXT.

The default implementation calls PLUGIN-MIGRATE and returns PLUGIN."))

(defgeneric observe-lifecycle-event (observer event)
  (:documentation "Handle a structured lifecycle EVENT emitted by a kernel.

Observers are invoked in the order they were added to the kernel. Observer
errors do not interrupt kernel lifecycle operations."))

(defgeneric plugin-contribution-validation-error (namespace id value)
  (:documentation "Return NIL when VALUE is valid for contribution NAMESPACE and ID.

Return a human-readable reason string when invalid. Capability modules add
methods for their known namespaces (:TOOL, :PROMPT, :PROVIDER, :SKILL, ...);
the default method accepts any value for extension namespaces."))

(defmethod plugin-contribution-validation-error (namespace id value)
  (declare (ignore namespace id value))
  nil)
