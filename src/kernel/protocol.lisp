(in-package #:ailh-kernel)

(defgeneric plugin-id (plugin)
  (:documentation "Return the unique, non-nil symbol identifier of PLUGIN."))

(defgeneric plugin-name (plugin)
  (:documentation "Return the human-readable name of PLUGIN."))

(defgeneric plugin-version (plugin)
  (:documentation "Return the version string of PLUGIN.

Versions are dotted numeric strings such as \"1.0.0\"."))

(defgeneric plugin-state (plugin)
  (:documentation "Return the lifecycle state keyword of PLUGIN.

States are :DISCOVERED, :REGISTERED, :RESOLVED, :INITIALIZED, :ACTIVATED,
:DEACTIVATING, :STOPPED, :UNLOADED, and :FAILED. State transitions are owned by
the plugin manager; capability code must not mutate state directly."))

(defgeneric plugin-state-history (plugin)
  (:documentation "Return PLUGIN's observed lifecycle state history, oldest first."))

(defgeneric transition-plugin-state (plugin new-state &key operation reason emit)
  (:documentation "Validate and perform one unified plugin lifecycle state transition.

Signals INVALID-PLUGIN-STATE-TRANSITION for illegal transitions and records the
transition in PLUGIN's state history."))

(defgeneric plugin-manager-kernel (manager)
  (:documentation "Return the kernel owned by MANAGER."))

(defgeneric plugin-manager-discover (manager source &key kind)
  (:documentation "Discover plugin manifests from SOURCE and return discovered descriptors.

SOURCE may be a directory pathname, manifest file pathname, manifest object, or
list of manifest objects."))

(defgeneric plugin-manager-register (manager plugin-or-descriptor
                                    &key initargs trusted-p)
  (:documentation "Register a plugin instance or manifest with MANAGER.

Registered plugins enter REGISTERED state; registration does not initialize or
activate them."))

(defgeneric plugin-manager-resolve (manager plugin-or-id &key run-resolver)
  (:documentation "Resolve plugin dependencies, compatibility, and contracts.

Returns a resolution report plist and moves the plugin to RESOLVED state on
success or FAILED on failure."))

(defgeneric plugin-manager-initialize (manager plugin-id)
  (:documentation "Initialize a resolved plugin and transition it to INITIALIZED."))

(defgeneric plugin-manager-activate (manager plugin-id)
  (:documentation "Activate an initialized plugin and transition it to ACTIVATED."))

(defgeneric plugin-manager-deactivate (manager plugin-id &key timeout)
  (:documentation "Stop accepting new work for a plugin and transition it to DEACTIVATING."))

(defgeneric plugin-manager-stop (manager plugin-id &key timeout)
  (:documentation "Deactivate when needed and release a plugin's resources, entering STOPPED."))

(defgeneric plugin-manager-unload (manager plugin-id &key timeout)
  (:documentation "Remove plugin-owned registrations after lifecycle cleanup, entering UNLOADED."))

(defgeneric plugin-manager-restart (manager plugin-id)
  (:documentation "Perform a controlled restart of a stopped or failed plugin."))

(defgeneric plugin-manager-recover (manager plugin-id)
  (:documentation "Recover a failed or stopped plugin through controlled restart."))

(defgeneric plugin-manager-replace (manager plugin-id new-plugin
                                    &key initargs trusted-p)
  (:documentation "Transactionally replace PLUGIN-ID with NEW-PLUGIN or a manifest descriptor."))

(defgeneric plugin-manager-list (manager &key state)
  (:documentation "Return managed plugin instances, optionally filtered by STATE."))

(defgeneric plugin-manager-find (manager plugin-id)
  (:documentation "Return the managed plugin instance or manifest definition for PLUGIN-ID."))

(defgeneric plugin-manager-health (manager &optional plugin-id)
  (:documentation "Return lifecycle health information for MANAGER plugins."))

(defgeneric plugin-manifest (plugin)
  (:documentation "Return the PLUGIN-MANIFEST declaration attached to PLUGIN, or NIL."))

(defgeneric plugin-required-dependencies (plugin)
  (:documentation "Return the list of plugin ids that PLUGIN requires."))

(defgeneric plugin-optional-dependencies (plugin)
  (:documentation "Return the list of plugin ids that PLUGIN may use if present."))

(defgeneric plugin-dependency-requirements (plugin)
  (:documentation "Return version requirement plists for PLUGIN's dependencies.

Each requirement is a plist (:ID ID :MIN-VERSION STRING :MAX-VERSION STRING),
where at least one bound is supplied and bounds are inclusive."))

(defgeneric plugin-kernel-min-version (plugin)
  (:documentation "Return the minimum compatible Kernel version, or NIL."))

(defgeneric plugin-kernel-max-version (plugin)
  (:documentation "Return the maximum compatible Kernel version, or NIL."))

(defgeneric plugin-kernel-compatibility (plugin)
  (:documentation "Return PLUGIN's Kernel compatibility plist (:min-version ... :max-version ...)."))

(defgeneric plugin-manifest-schema-version (plugin)
  (:documentation "Return the plugin manifest schema version integer."))

(defgeneric plugin-provided-services (plugin)
  (:documentation "Return declared provided service contract plists for PLUGIN."))

(defgeneric plugin-consumed-services (plugin)
  (:documentation "Return all consumed service declaration plists for PLUGIN."))

(defgeneric plugin-required-services (plugin)
  (:documentation "Return required consumed service declarations for PLUGIN."))

(defgeneric plugin-optional-services (plugin)
  (:documentation "Return optional consumed service declarations for PLUGIN."))

(defgeneric plugin-published-events (plugin)
  (:documentation "Return event declarations published by PLUGIN."))

(defgeneric plugin-subscribed-events (plugin)
  (:documentation "Return event declarations subscribed by PLUGIN."))

(defgeneric plugin-lifecycle-entry-points (plugin)
  (:documentation "Return PLUGIN's manifest lifecycle entry-point mapping."))

(defgeneric plugin-configuration-requirements (plugin)
  (:documentation "Return PLUGIN's declared configuration requirements plist."))

(defgeneric plugin-capabilities (plugin)
  (:documentation "Return capability keywords declared by PLUGIN."))

(defgeneric plugin-permissions (plugin)
  (:documentation "Return permission keywords declared by PLUGIN."))

(defgeneric plugin-metadata (plugin)
  (:documentation "Return PLUGIN's validated extension metadata plist."))

(defgeneric plugin-config (plugin)
  (:documentation "Return the validated configuration plist of PLUGIN."))

(defgeneric plugin-config-spec (plugin)
  (:documentation "Return the configuration specification entries for PLUGIN.

Each entry is created with MAKE-CONFIG-SPEC. The default method returns NIL,
meaning PLUGIN accepts no configuration keys."))

(defgeneric plugin-resolve (plugin resolver)
  (:documentation "Resolve PLUGIN dependencies and compatibility using RESOLVER.

Called during the Resolve lifecycle operation. Return true when resolution
succeeds; signal a condition otherwise."))

(defgeneric plugin-initialize (plugin context)
  (:documentation "Prepare PLUGIN for activation using CONTEXT.

Called once during Initialize after registration and resolution. Allocate
internal resources and internal components; do not expose capabilities yet."))

(defgeneric plugin-activate (plugin context)
  (:documentation "Activate PLUGIN and expose its capabilities using CONTEXT.

Called during Activate after initialization and dependency validation."))

(defgeneric plugin-deactivate (plugin context)
  (:documentation "Stop accepting new work and drain PLUGIN using CONTEXT.

Called during Deactivate before resources are released by Stop."))

(defgeneric plugin-stop (plugin context)
  (:documentation "Terminate PLUGIN execution and release resources using CONTEXT.

Called during Stop after deactivation and during rollback cleanup."))

(defgeneric plugin-unload (plugin context)
  (:documentation "Remove PLUGIN-owned registrations and instance references using CONTEXT.

Called during Unload after lifecycle cleanup is complete."))

(defgeneric plugin-health (plugin context)
  (:documentation "Return a health keyword (for example :HEALTHY/:DEGRADED/:UNHEALTHY) for PLUGIN."))

(defgeneric plugin-migrate (plugin from-version context)
  (:documentation "Migrate PLUGIN state from FROM-VERSION using CONTEXT.

Returns true on success. Called by controlled plugin upgrade/replacement."))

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
