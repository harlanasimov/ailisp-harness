(in-package #:ailh-kernel)

(define-condition harness-error (error)
  ()
  (:documentation "Base condition for all errors signaled by the harness."))

(define-condition context-error (harness-error)
  ()
  (:documentation "Base condition for context lookup and mutation errors."))

(define-condition invalid-context-metadata (context-error)
  ((field :initarg :field
          :reader invalid-context-metadata-field)
   (value :initarg :value
          :reader invalid-context-metadata-value))
  (:report (lambda (condition stream)
             (format stream "Invalid context metadata for ~S: ~S."
                     (invalid-context-metadata-field condition)
                     (invalid-context-metadata-value condition))))
  (:documentation "Signaled when structured context metadata has an invalid value."))

(define-condition context-disposed (context-error)
  ((context :initarg :context
            :reader context-disposed-context)
   (operation :initarg :operation
              :reader context-disposed-operation))
  (:report (lambda (condition stream)
             (format stream "Cannot perform ~S on disposed context ~S."
                     (context-disposed-operation condition)
                     (context-disposed-context condition))))
  (:documentation "Signaled when an operation targets a disposed context."))

(define-condition kernel-error (harness-error)
  ()
  (:documentation "Base condition for kernel lifecycle and registry errors."))

(define-condition invalid-kernel-state (kernel-error)
  ((kernel :initarg :kernel
           :reader invalid-kernel-state-kernel)
   (operation :initarg :operation
              :reader invalid-kernel-state-operation)
   (state :initarg :state
          :reader invalid-kernel-state-state))
  (:report (lambda (condition stream)
             (format stream "Cannot perform ~S on kernel in state ~S."
                     (invalid-kernel-state-operation condition)
                     (invalid-kernel-state-state condition))))
  (:documentation "Signaled when an operation is not valid for the kernel's current state."))

(define-condition duplicate-plugin (kernel-error)
  ((plugin-id :initarg :plugin-id
              :reader duplicate-plugin-id))
  (:report (lambda (condition stream)
             (format stream "A plugin with id ~S is already registered."
                     (duplicate-plugin-id condition))))
  (:documentation "Signaled when registering a plugin whose id is already taken."))

(define-condition unknown-plugin (kernel-error)
  ((plugin-id :initarg :plugin-id
              :reader unknown-plugin-id))
  (:report (lambda (condition stream)
             (format stream "No plugin with id ~S is registered in the kernel."
                     (unknown-plugin-id condition))))
  (:documentation "Signaled when a kernel operation references an unregistered plugin id."))

(define-condition kernel-governance-denied (kernel-error)
  ((operation :initarg :operation
              :reader kernel-governance-denied-operation)
   (plugin-id :initarg :plugin-id
              :initform nil
              :reader kernel-governance-denied-plugin-id)
   (reason :initarg :reason
           :initform nil
           :reader kernel-governance-denied-reason)
   (request :initarg :request
            :initform nil
            :reader kernel-governance-denied-request))
  (:report (lambda (condition stream)
             (format stream "Kernel governance denied operation ~S~@[ for plugin ~S~]~@[ (~A)~]."
                     (kernel-governance-denied-operation condition)
                     (kernel-governance-denied-plugin-id condition)
                     (kernel-governance-denied-reason condition))))
  (:documentation "Signaled when a configured Kernel governance hook denies an operation."))

(define-condition kernel-stop-error (kernel-error)
  ((errors :initarg :errors
           :reader kernel-stop-error-errors))
  (:report (lambda (condition stream)
             (format stream "~D plugin~:P failed to stop: ~{~A~^; ~}."
                     (length (kernel-stop-error-errors condition))
                     (kernel-stop-error-errors condition))))
  (:documentation "Signaled after all stop attempts finish when one or more plugins fail to stop."))

(define-condition kernel-failure (kernel-error)
  ((kernel :initarg :kernel
           :reader kernel-failure-kernel)
   (operation :initarg :operation
              :reader kernel-failure-operation)
   (reason :initarg :reason
           :initform nil
           :reader kernel-failure-reason)
   (cause :initarg :cause
          :initform nil
          :reader kernel-failure-cause))
  (:report (lambda (condition stream)
             (format stream "Kernel fatal inconsistency during ~S~@[ (~A)~]~@[: ~A~]."
                     (kernel-failure-operation condition)
                     (kernel-failure-reason condition)
                     (kernel-failure-cause condition))))
  (:documentation "Structured fatal Kernel consistency failure reported to the host.

The Kernel records the failure and notifies its host callback; host/runtime
orchestration remains responsible for shutdown."))

(define-condition invalid-version-string (harness-error)
  ((version :initarg :version
            :reader invalid-version-string-version))
  (:report (lambda (condition stream)
             (format stream "Invalid version string ~S (expected dotted non-negative integers)."
                     (invalid-version-string-version condition))))
  (:documentation "Signaled when a version string cannot be parsed."))

(define-condition plugin-error (harness-error)
  ((plugin :initarg :plugin
           :reader plugin-error-plugin))
  (:report (lambda (condition stream)
             (format stream "Plugin error for ~S."
                     (plugin-error-plugin condition))))
  (:documentation "Base condition for errors concerning a specific plugin."))

(define-condition invalid-plugin-state-transition (plugin-error)
  ((from-state :initarg :from-state
               :reader invalid-plugin-state-transition-from-state)
   (to-state :initarg :to-state
             :reader invalid-plugin-state-transition-to-state)
   (operation :initarg :operation
              :reader invalid-plugin-state-transition-operation))
  (:report (lambda (condition stream)
             (format stream
                     "Cannot perform ~S: plugin ~S cannot transition from state ~S to ~S."
                     (invalid-plugin-state-transition-operation condition)
                     (plugin-id (plugin-error-plugin condition))
                     (invalid-plugin-state-transition-from-state condition)
                     (invalid-plugin-state-transition-to-state condition))))
  (:documentation "Signaled when a plugin lifecycle transition is not permitted."))

(define-condition plugin-shutdown-timeout (plugin-error)
  ((timeout-seconds :initarg :timeout-seconds
                    :reader plugin-shutdown-timeout-seconds)
   (operation :initarg :operation
              :reader plugin-shutdown-timeout-operation))
  (:report (lambda (condition stream)
             (format stream
                     "Plugin ~S did not complete ~S within ~A seconds."
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-shutdown-timeout-operation condition)
                     (plugin-shutdown-timeout-seconds condition))))
  (:documentation "Signaled when plugin deactivation or stop exceeds its shutdown timeout."))

(define-condition plugin-activation-blocked (plugin-error)
  ((service-ids :initarg :service-ids
                :initform nil
                :reader plugin-activation-blocked-service-ids)
   (dependencies :initarg :dependencies
                 :initform nil
                 :reader plugin-activation-blocked-dependencies)
   (reason :initarg :reason
           :initform nil
           :reader plugin-activation-blocked-reason))
  (:report (lambda (condition stream)
             (format stream
                     "Plugin ~S cannot activate: services ~{~S~^, ~} / dependencies ~{~S~^, ~}~@[: ~A~]."
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-activation-blocked-service-ids condition)
                     (plugin-activation-blocked-dependencies condition)
                     (plugin-activation-blocked-reason condition))))
  (:documentation "Signaled when activation requirements are unavailable."))

(define-condition plugin-recovery-error (plugin-error)
  ((operation :initarg :operation
              :reader plugin-recovery-error-operation)
   (cause :initarg :cause
          :reader plugin-recovery-error-cause))
  (:report (lambda (condition stream)
             (format stream "Plugin ~S recovery operation ~S failed: ~A"
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-recovery-error-operation condition)
                     (plugin-recovery-error-cause condition))))
  (:documentation "Signaled when controlled recovery of a failed or stopped plugin fails."))

(define-condition plugin-dependency-error (plugin-error)
  ((dependency :initarg :dependency
               :initform nil
               :reader %plugin-dependency-error-dependency)
   (dependencies :initarg :dependencies
                 :initform nil
                 :reader plugin-dependency-error-dependencies))
  (:report (lambda (condition stream)
             (let ((dependencies (plugin-dependency-error-dependencies condition)))
               (unless dependencies
                 (setf dependencies
                       (list (plugin-dependency-error-dependency condition))))
               (format stream "Plugin ~S has missing required dependencies: ~{~S~^, ~}."
                       (plugin-id (plugin-error-plugin condition))
                       dependencies))))
  (:documentation "Signaled when a plugin requires unregistered plugin ids."))

(defun plugin-dependency-error-dependency (condition)
  "Return the first missing dependency reported by CONDITION."
  (or (%plugin-dependency-error-dependency condition)
      (first (plugin-dependency-error-dependencies condition))))

(define-condition plugin-dependency-not-started (plugin-error)
  ((dependencies :initarg :dependencies
                 :reader plugin-dependency-not-started-dependencies))
  (:report (lambda (condition stream)
             (format stream
                     "Plugin ~S requires dependencies to be started first: ~{~S~^, ~}."
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-dependency-not-started-dependencies condition))))
  (:documentation "Signaled when a single plugin is started before its required dependencies."))

(define-condition plugin-dependency-cycle (plugin-error)
  ((plugin-ids :initarg :plugin-ids
               :reader plugin-dependency-cycle-plugin-ids))
  (:report (lambda (condition stream)
             (format stream "Plugin dependency cycle detected among: ~{~S~^, ~}."
                     (plugin-dependency-cycle-plugin-ids condition))))
  (:documentation "Signaled when registered plugins form a dependency cycle."))

(define-condition plugin-has-dependents (plugin-error)
  ((dependent-ids :initarg :dependent-ids
                  :reader plugin-has-dependents-dependent-ids))
  (:report (lambda (condition stream)
             (format stream
                     "Plugin ~S cannot be stopped, removed, or replaced while plugins depend on it: ~{~S~^, ~}."
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-has-dependents-dependent-ids condition))))
  (:documentation "Signaled when other registered plugins depend on the target plugin."))

(define-condition plugin-service-conflict (plugin-error)
  ((service-id :initarg :service-id
               :reader plugin-service-conflict-service-id)
   (provider-ids :initarg :provider-ids
                 :reader plugin-service-conflict-provider-ids)
   (reason :initarg :reason
           :initform nil
           :reader plugin-service-conflict-reason))
  (:report (lambda (condition stream)
             (format stream
                     "Service ~S provided by plugin ~S conflicts with providers ~{~S~^, ~}~@[: ~A~]."
                     (plugin-service-conflict-service-id condition)
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-service-conflict-provider-ids condition)
                     (plugin-service-conflict-reason condition))))
  (:documentation "Signaled when multiple plugins declare the same provided service id."))

(define-condition plugin-service-cycle (plugin-error)
  ((plugin-ids :initarg :plugin-ids
               :reader plugin-service-cycle-plugin-ids)
   (service-ids :initarg :service-ids
                :initform nil
                :reader plugin-service-cycle-service-ids))
  (:report (lambda (condition stream)
             (format stream
                     "Plugin service dependency cycle among ~{~S~^, ~}~@[ via services ~{~S~^, ~}~]."
                     (plugin-service-cycle-plugin-ids condition)
                     (plugin-service-cycle-service-ids condition))))
  (:documentation "Signaled when required/optional service injections form a cycle."))

(define-condition plugin-service-rebind-error (plugin-error)
  ((service-ids :initarg :service-ids
                :reader plugin-service-rebind-error-service-ids)
   (consumer-ids :initarg :consumer-ids
                 :initform nil
                 :reader plugin-service-rebind-error-consumer-ids)
   (reason :initarg :reason
           :reader plugin-service-rebind-error-reason))
  (:report (lambda (condition stream)
             (format stream
                     "Replacement plugin ~S does not provide required services ~{~S~^, ~} for active consumers ~{~S~^, ~}: ~A"
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-service-rebind-error-service-ids condition)
                     (plugin-service-rebind-error-consumer-ids condition)
                     (plugin-service-rebind-error-reason condition))))
  (:documentation "Signaled when a replacement fails to keep active service consumers bound."))

(define-condition plugin-id-mismatch (plugin-error)
  ((expected-id :initarg :expected-id
                :reader plugin-id-mismatch-expected-id))
  (:report (lambda (condition stream)
             (format stream "Plugin ~S does not match the expected plugin id ~S."
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-id-mismatch-expected-id condition))))
  (:documentation "Signaled when an instantiated plugin id differs from its descriptor id."))

(define-condition plugin-version-mismatch (plugin-error)
  ((dependency :initarg :dependency
               :reader plugin-version-mismatch-dependency)
   (actual-version :initarg :actual-version
                   :reader plugin-version-mismatch-actual-version)
   (min-version :initarg :min-version
                :initform nil
                :reader plugin-version-mismatch-min-version)
   (max-version :initarg :max-version
                :initform nil
                :reader plugin-version-mismatch-max-version))
  (:report (lambda (condition stream)
             (let ((min (plugin-version-mismatch-min-version condition))
                   (max (plugin-version-mismatch-max-version condition)))
               (format stream
                       "Plugin ~S requires ~S version ~A, but version ~A is registered."
                       (plugin-id (plugin-error-plugin condition))
                       (plugin-version-mismatch-dependency condition)
                       (cond ((and min max)
                              (format nil "between ~A and ~A (inclusive)" min max))
                             (min (format nil ">= ~A" min))
                             (max (format nil "<= ~A" max))
                             (t "any"))
                       (plugin-version-mismatch-actual-version condition)))))
  (:documentation "Signaled when a registered dependency does not satisfy a version requirement."))

(define-condition invalid-plugin-version-requirement (plugin-error)
  ((requirement :initarg :requirement
                :reader invalid-plugin-version-requirement-requirement)
   (reason :initarg :reason
           :reader invalid-plugin-version-requirement-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid version requirement ~S for plugin ~S: ~A"
                     (invalid-plugin-version-requirement-requirement condition)
                     (plugin-id (plugin-error-plugin condition))
                     (invalid-plugin-version-requirement-reason condition))))
  (:documentation "Signaled when a plugin declares a malformed version requirement."))

(define-condition invalid-plugin-configuration (plugin-error)
  ((configuration :initarg :configuration
                  :reader invalid-plugin-configuration-configuration)
   (reason :initarg :reason
           :reader invalid-plugin-configuration-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid configuration ~S for plugin ~S: ~A"
                     (invalid-plugin-configuration-configuration condition)
                     (plugin-id (plugin-error-plugin condition))
                     (invalid-plugin-configuration-reason condition))))
  (:documentation "Signaled when a plugin configuration is not a valid property list."))

(define-condition unknown-plugin-config-key (plugin-error)
  ((key :initarg :key
        :reader unknown-plugin-config-key-key))
  (:report (lambda (condition stream)
             (format stream "Plugin ~S does not accept configuration key ~S."
                     (plugin-id (plugin-error-plugin condition))
                     (unknown-plugin-config-key-key condition))))
  (:documentation "Signaled when configuration contains a key absent from the plugin spec."))

(define-condition missing-plugin-config-key (plugin-error)
  ((key :initarg :key
        :reader missing-plugin-config-key-key))
  (:report (lambda (condition stream)
             (format stream "Plugin ~S is missing required configuration key ~S."
                     (plugin-id (plugin-error-plugin condition))
                     (missing-plugin-config-key-key condition))))
  (:documentation "Signaled when a required configuration key has no value or default."))

(define-condition invalid-plugin-config-value (plugin-error)
  ((key :initarg :key
        :reader invalid-plugin-config-value-key)
   (value :initarg :value
          :reader invalid-plugin-config-value-value)
   (expected-type :initarg :expected-type
                  :reader invalid-plugin-config-value-expected-type))
  (:report (lambda (condition stream)
             (format stream
                     "Invalid value ~S for configuration key ~S of plugin ~S (expected type ~S)."
                     (invalid-plugin-config-value-value condition)
                     (invalid-plugin-config-value-key condition)
                     (plugin-id (plugin-error-plugin condition))
                     (invalid-plugin-config-value-expected-type condition))))
  (:documentation "Signaled when a configuration value does not match its declared type."))

(define-condition invalid-plugin-config-spec (plugin-error)
  ((spec :initarg :spec
         :reader invalid-plugin-config-spec-spec)
   (reason :initarg :reason
           :reader invalid-plugin-config-spec-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid configuration spec ~S for plugin ~S: ~A"
                     (invalid-plugin-config-spec-spec condition)
                     (plugin-id (plugin-error-plugin condition))
                     (invalid-plugin-config-spec-reason condition))))
  (:documentation "Signaled when PLUGIN-CONFIG-SPEC returns a malformed entry."))

(define-condition plugin-descriptor-error (harness-error)
  ()
  (:documentation "Base condition for plugin descriptor, catalog, and loading errors."))

(define-condition invalid-plugin-descriptor (plugin-descriptor-error)
  ((source :initarg :source
           :initform nil
           :reader invalid-plugin-descriptor-source)
   (reason :initarg :reason
           :reader invalid-plugin-descriptor-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid plugin descriptor~@[ at ~A~]: ~A"
                     (invalid-plugin-descriptor-source condition)
                     (invalid-plugin-descriptor-reason condition))))
  (:documentation "Signaled when a plugin descriptor is malformed or invalid."))

(define-condition duplicate-plugin-descriptor (plugin-descriptor-error)
  ((plugin-id :initarg :plugin-id
              :reader duplicate-plugin-descriptor-id))
  (:report (lambda (condition stream)
             (format stream "A descriptor for plugin ~S is already registered."
                     (duplicate-plugin-descriptor-id condition))))
  (:documentation "Signaled when registering a descriptor whose id is already present."))

(define-condition unknown-plugin-descriptor (plugin-descriptor-error)
  ((plugin-id :initarg :plugin-id
              :reader unknown-plugin-descriptor-id))
  (:report (lambda (condition stream)
             (format stream "No plugin descriptor found for id ~S."
                     (unknown-plugin-descriptor-id condition))))
  (:documentation "Signaled when a catalog lookup cannot find a plugin descriptor."))

(define-condition plugin-load-error (plugin-descriptor-error)
  ((plugin-id :initarg :plugin-id
              :reader plugin-load-error-plugin-id)
   (system :initarg :system
           :reader plugin-load-error-system)
   (cause :initarg :cause
          :reader plugin-load-error-cause))
  (:report (lambda (condition stream)
             (format stream "Failed to load ASDF system ~A for plugin ~S: ~A"
                     (plugin-load-error-system condition)
                     (plugin-load-error-plugin-id condition)
                     (plugin-load-error-cause condition))))
  (:documentation "Signaled when loading a plugin's ASDF system fails."))

(define-condition plugin-compatibility-error (plugin-descriptor-error)
  ((plugin-id :initarg :plugin-id
              :initform nil
              :reader plugin-compatibility-error-plugin-id)
   (reason :initarg :reason
           :reader plugin-compatibility-error-reason)
   (required-version :initarg :required-version
                     :initform nil
                     :reader plugin-compatibility-error-required-version)
   (actual-version :initarg :actual-version
                   :initform nil
                   :reader plugin-compatibility-error-actual-version))
  (:report (lambda (condition stream)
             (format stream "Plugin ~S compatibility error~@[ (required ~A, runtime ~A)~]: ~A"
                     (plugin-compatibility-error-plugin-id condition)
                     (plugin-compatibility-error-required-version condition)
                     (plugin-compatibility-error-actual-version condition)
                     (plugin-compatibility-error-reason condition))))
  (:documentation "Signaled when a plugin manifest or descriptor is incompatible with the runtime."))

(define-condition plugin-upgrade-error (plugin-error)
  ((reason :initarg :reason
           :reader plugin-upgrade-error-reason)
   (from-version :initarg :from-version
                 :initform nil
                 :reader plugin-upgrade-error-from-version)
   (to-version :initarg :to-version
               :initform nil
               :reader plugin-upgrade-error-to-version))
  (:report (lambda (condition stream)
             (format stream "Plugin ~S upgrade from ~A to ~A failed: ~A"
                     (plugin-id (plugin-error-plugin condition))
                     (plugin-upgrade-error-from-version condition)
                     (plugin-upgrade-error-to-version condition)
                     (plugin-upgrade-error-reason condition))))
  (:documentation "Signaled when a plugin upgrade or version ordering check fails."))

(define-condition invalid-plugin-instance (plugin-descriptor-error)
  ((plugin-id :initarg :plugin-id
              :reader invalid-plugin-instance-plugin-id)
   (value :initarg :value
          :reader invalid-plugin-instance-value))
  (:report (lambda (condition stream)
             (format stream "Factory for plugin ~S returned ~S, which is not a plugin instance."
                     (invalid-plugin-instance-plugin-id condition)
                     (invalid-plugin-instance-value condition))))
  (:documentation "Signaled when a plugin factory does not return a PLUGIN instance."))

;;; Effects, scopes, services, typed events, layered configuration, and transactions

(define-condition kernel-v2-error (kernel-error)
  ()
  (:documentation "Base condition for kernel 2.0 facilities."))

(define-condition invalid-effect (kernel-v2-error)
  ((reason :initarg :reason
           :reader invalid-effect-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid effect: ~A"
                     (invalid-effect-reason condition))))
  (:documentation "Signaled when an effect, handler, or resource is malformed."))

(define-condition effect-error (kernel-v2-error)
  ()
  (:documentation "Base condition for controlled Effect pipeline failures."))

(define-condition unknown-effect-handler (effect-error)
  ((effect-type :initarg :effect-type
                :reader unknown-effect-handler-type))
  (:report (lambda (condition stream)
             (format stream "No Effect handler is registered for type ~S."
                     (unknown-effect-handler-type condition))))
  (:documentation "Signaled when an Effect has no registered handler."))

(define-condition effect-handler-conflict (effect-error)
  ((effect-type :initarg :effect-type
                :reader effect-handler-conflict-effect-type)
   (existing-handler :initarg :existing-handler
                     :reader effect-handler-conflict-existing-handler)
   (handler :initarg :handler
            :reader effect-handler-conflict-handler))
  (:report (lambda (condition stream)
             (format stream
                     "An Effect handler is already registered for type ~S (~S); explicit replacement is required."
                     (effect-handler-conflict-effect-type condition)
                     (effect-handler-conflict-existing-handler condition))))
  (:documentation "Signaled when registering a second Effect handler for the same type without replacement."))

(define-condition effect-denied (effect-error)
  ((effect :initarg :effect
           :reader effect-denied-effect)
   (reason :initarg :reason
           :initform nil
           :reader effect-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Effect ~S was denied by policy~@[ (~A)~]."
                     (and (effect-denied-effect condition)
                          (effect-id (effect-denied-effect condition)))
                     (effect-denied-reason condition))))
  (:documentation "Signaled when Effect policy checks deny execution."))

(define-condition effect-unauthorized (effect-error)
  ((effect :initarg :effect
           :reader effect-unauthorized-effect)
   (reason :initarg :reason
           :initform nil
           :reader effect-unauthorized-reason))
  (:report (lambda (condition stream)
             (format stream "Effect ~S was not authorized~@[ (~A)~]."
                     (and (effect-unauthorized-effect condition)
                          (effect-id (effect-unauthorized-effect condition)))
                     (effect-unauthorized-reason condition))))
  (:documentation "Signaled when Effect authorization checks deny execution."))

(define-condition effect-timeout (effect-error)
  ((effect :initarg :effect
           :reader effect-timeout-effect)
   (seconds :initarg :seconds
            :initform nil
            :reader effect-timeout-seconds))
  (:report (lambda (condition stream)
             (format stream "Effect ~S exceeded its deadline~@[ (~A second~:P)~]."
                     (and (effect-timeout-effect condition)
                          (effect-id (effect-timeout-effect condition)))
                     (effect-timeout-seconds condition))))
  (:documentation "Signaled when an Effect exceeds its deadline."))

(define-condition effect-cancelled (effect-error)
  ((effect :initarg :effect
           :reader effect-cancelled-effect)
   (reason :initarg :reason
           :initform nil
           :reader effect-cancelled-reason))
  (:report (lambda (condition stream)
             (format stream "Effect ~S was cancelled~@[ (~A)~]."
                     (and (effect-cancelled-effect condition)
                          (effect-id (effect-cancelled-effect condition)))
                     (effect-cancelled-reason condition))))
  (:documentation "Signaled when an Effect observes cancellation."))

(define-condition effect-drain-timeout (kernel-v2-error)
  ((plugin-id :initarg :plugin-id
              :initform nil
              :reader effect-drain-timeout-plugin-id)
   (remaining-effects :initarg :remaining-effects
                      :initform 0
                      :reader effect-drain-timeout-remaining-effects)
   (timeout-seconds :initarg :timeout-seconds
                    :initform nil
                    :reader effect-drain-timeout-timeout-seconds))
  (:report (lambda (condition stream)
             (format stream "Effect drain~@[ for plugin ~S~] timed out after ~A second~:P with ~D active effect~:P remaining."
                     (effect-drain-timeout-plugin-id condition)
                     (effect-drain-timeout-timeout-seconds condition)
                     (effect-drain-timeout-remaining-effects condition))))
  (:documentation "Signaled when active Effects do not drain within the shutdown timeout."))

(define-condition fiber-error (kernel-v2-error)
  ()
  (:documentation "Base condition for kernel execution Fiber operations."))

(define-condition invalid-fiber (fiber-error)
  ((reason :initarg :reason
           :reader invalid-fiber-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid fiber: ~A" (invalid-fiber-reason condition))))
  (:documentation "Signaled when a fiber operation receives invalid arguments or state."))

(define-condition fiber-cancelled (fiber-error)
  ((fiber :initarg :fiber
          :reader fiber-cancelled-fiber)
   (reason :initarg :reason
           :initform nil
           :reader fiber-cancelled-reason))
  (:report (lambda (condition stream)
             (format stream "Fiber ~S was cancelled~@[ (~A)~]."
                     (and (fiber-cancelled-fiber condition)
                          (fiber-id (fiber-cancelled-fiber condition)))
                     (fiber-cancelled-reason condition))))
  (:documentation "Signaled when joining a cancelled fiber."))

(define-condition invalid-plugin-contribution (kernel-v2-error)
  ((namespace :initarg :namespace
              :reader invalid-plugin-contribution-namespace)
   (id :initarg :id
       :reader invalid-plugin-contribution-id)
   (reason :initarg :reason
           :reader invalid-plugin-contribution-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid plugin contribution ~S/~S: ~A"
                     (invalid-plugin-contribution-namespace condition)
                     (invalid-plugin-contribution-id condition)
                     (invalid-plugin-contribution-reason condition))))
  (:documentation "Signaled when a plugin contribution value is invalid for its namespace."))

(define-condition scope-error (kernel-v2-error)
  ()
  (:documentation "Base condition for scope operations."))

(define-condition invalid-scope (scope-error)
  ((reason :initarg :reason
           :reader invalid-scope-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid scope: ~A" (invalid-scope-reason condition))))
  (:documentation "Signaled when a scope name, parent, or argument is invalid."))

(define-condition scope-disposed (scope-error)
  ((scope :initarg :scope
          :reader scope-disposed-scope)
   (operation :initarg :operation
              :reader scope-disposed-operation))
  (:report (lambda (condition stream)
             (format stream "Cannot perform ~S on disposed scope ~S."
                     (scope-disposed-operation condition)
                     (scope-name (scope-disposed-scope condition)))))
  (:documentation "Signaled when an operation targets a disposed scope."))

(define-condition duplicate-scope-contribution (scope-error)
  ((namespace :initarg :namespace
              :reader duplicate-scope-contribution-namespace)
   (id :initarg :id
       :reader duplicate-scope-contribution-id))
  (:report (lambda (condition stream)
             (format stream "Scope already contains contribution ~S in namespace ~S."
                     (duplicate-scope-contribution-id condition)
                     (duplicate-scope-contribution-namespace condition))))
  (:documentation "Signaled when a scope already contains the same contribution id."))

(define-condition missing-scope-contribution (scope-error)
  ((namespace :initarg :namespace
              :reader missing-scope-contribution-namespace)
   (id :initarg :id
       :reader missing-scope-contribution-id))
  (:report (lambda (condition stream)
             (format stream "No scope contribution ~S exists in namespace ~S."
                     (missing-scope-contribution-id condition)
                     (missing-scope-contribution-namespace condition))))
  (:documentation "Signaled when a scoped lookup misses and no default was supplied."))

(define-condition scope-disposal-error (scope-error)
  ((scope :initarg :scope
          :reader scope-disposal-error-scope)
   (errors :initarg :errors
           :reader scope-disposal-error-errors))
  (:report (lambda (condition stream)
             (format stream "Scope ~S disposal reported ~D error~:P: ~{~A~^; ~}."
                     (scope-name (scope-disposal-error-scope condition))
                     (length (scope-disposal-error-errors condition))
                     (scope-disposal-error-errors condition))))
  (:documentation "Signaled after all scope disposers are attempted when errors occurred."))

(define-condition scope-cleanup-timeout (scope-error)
  ((scope :initarg :scope
          :reader scope-cleanup-timeout-scope)
   (operation :initarg :operation
              :reader scope-cleanup-timeout-operation)
   (timeout-seconds :initarg :timeout-seconds
                    :initform nil
                    :reader scope-cleanup-timeout-timeout-seconds))
  (:report (lambda (condition stream)
             (format stream
                     "Scope ~S did not complete cleanup operation ~S within ~A second~:P."
                     (scope-name (scope-cleanup-timeout-scope condition))
                     (scope-cleanup-timeout-operation condition)
                     (scope-cleanup-timeout-timeout-seconds condition))))
  (:documentation "Signaled when a scope cleanup operation exceeds its disposal deadline."))

(define-condition service-error (kernel-v2-error)
  ()
  (:documentation "Base condition for named service registry operations."))

(define-condition invalid-service-definition (service-error)
  ((reason :initarg :reason
           :reader invalid-service-definition-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid service definition: ~A"
                     (invalid-service-definition-reason condition))))
  (:documentation "Signaled when a service declaration is malformed."))

(define-condition protected-service-violation (service-error)
  ((service-id :initarg :service-id :initform nil
               :reader protected-service-violation-service-id)
   (plugin-id :initarg :plugin-id :initform nil
              :reader protected-service-violation-plugin-id)
   (required-permission :initarg :required-permission :initform nil
                        :reader protected-service-violation-required-permission)
   (trusted-p :initarg :trusted-p :initform nil
              :reader protected-service-violation-trusted-p)
   (reason :initarg :reason :initform nil
           :reader protected-service-violation-reason))
  (:report (lambda (condition stream)
             (format stream "Protected service violation~@[ for ~S~]~@[ by plugin ~S~]: ~A"
                     (protected-service-violation-service-id condition)
                     (protected-service-violation-plugin-id condition)
                     (protected-service-violation-reason condition))))
  (:documentation "Signaled when an untrusted or unauthorized plugin attempts to provide a protected service."))

(define-condition duplicate-service (service-error)
  ((service-id :initarg :service-id
               :reader duplicate-service-id))
  (:report (lambda (condition stream)
             (format stream "Service ~S is already registered." (duplicate-service-id condition))))
  (:documentation "Signaled when registering an already present service id."))

(define-condition unknown-service (service-error)
  ((service-id :initarg :service-id
               :reader unknown-service-id))
  (:report (lambda (condition stream)
             (format stream "Service ~S is not registered." (unknown-service-id condition))))
  (:documentation "Signaled when resolving or inspecting an unknown service."))

(define-condition missing-service-dependency (service-error)
  ((service-id :initarg :service-id
               :reader missing-service-dependency-service-id)
   (dependency :initarg :dependency
               :reader missing-service-dependency-dependency))
  (:report (lambda (condition stream)
             (format stream "Service ~S depends on unregistered service ~S."
                     (missing-service-dependency-service-id condition)
                     (missing-service-dependency-dependency condition))))
  (:documentation "Signaled when a service dependency cannot be resolved."))

(define-condition service-dependency-cycle (service-error)
  ((service-ids :initarg :service-ids
                :reader service-dependency-cycle-service-ids))
  (:report (lambda (condition stream)
             (format stream "Service dependency cycle detected among ~{~S~^, ~}."
                     (service-dependency-cycle-service-ids condition))))
  (:documentation "Signaled when service dependencies form a cycle."))

(define-condition invalid-service-state-transition (service-error)
  ((service-id :initarg :service-id
               :reader invalid-service-state-transition-service-id)
   (from-state :initarg :from-state
               :reader invalid-service-state-transition-from-state)
   (to-state :initarg :to-state
             :reader invalid-service-state-transition-to-state)
   (operation :initarg :operation
              :initform nil
              :reader invalid-service-state-transition-operation))
  (:report (lambda (condition stream)
             (format stream "Cannot perform ~S on service ~S: invalid transition from ~S to ~S."
                     (invalid-service-state-transition-operation condition)
                     (invalid-service-state-transition-service-id condition)
                     (invalid-service-state-transition-from-state condition)
                     (invalid-service-state-transition-to-state condition))))
  (:documentation "Signaled when a service lifecycle operation is not valid for its current state."))

(define-condition service-unavailable (service-error)
  ((service-id :initarg :service-id
               :reader service-unavailable-service-id)
   (state :initarg :state
          :reader service-unavailable-state))
  (:report (lambda (condition stream)
             (format stream "Service ~S is not available (state ~S)."
                     (service-unavailable-service-id condition)
                     (service-unavailable-state condition))))
  (:documentation "Signaled when resolving a service that exists but is not in AVAILABLE state."))

(define-condition service-compatibility-error (service-error)
  ((service-id :initarg :service-id
               :reader service-compatibility-error-service-id)
   (dependency :initarg :dependency
               :initform nil
               :reader service-compatibility-error-dependency)
   (required-version :initarg :required-version
                     :initform nil
                     :reader service-compatibility-error-required-version)
   (actual-version :initarg :actual-version
                   :initform nil
                   :reader service-compatibility-error-actual-version)
   (reason :initarg :reason
           :initform nil
           :reader service-compatibility-error-reason))
  (:report (lambda (condition stream)
             (format stream "Service ~S compatibility error~@[ for dependency ~S~]: ~A"
                     (service-compatibility-error-service-id condition)
                     (service-compatibility-error-dependency condition)
                     (or (service-compatibility-error-reason condition)
                         (format nil "required ~S but found ~S."
                                 (service-compatibility-error-required-version condition)
                                 (service-compatibility-error-actual-version condition))))))
  (:documentation "Signaled when a service contract or dependency version is incompatible."))

(define-condition service-replacement-incompatible (service-error)
  ((service-id :initarg :service-id
               :reader service-replacement-incompatible-service-id)
   (current-contract-version :initarg :current-contract-version
                             :initform nil
                             :reader service-replacement-incompatible-current-contract-version)
   (proposed-contract-version :initarg :proposed-contract-version
                              :initform nil
                              :reader service-replacement-incompatible-proposed-contract-version)
   (incompatible-consumers :initarg :incompatible-consumers
                           :initform nil
                           :reader service-replacement-incompatible-incompatible-consumers)
   (reason :initarg :reason
           :initform nil
           :reader service-replacement-incompatible-reason))
  (:report (lambda (condition stream)
             (format stream "Service ~S replacement is incompatible~@[: ~A~]."
                     (service-replacement-incompatible-service-id condition)
                     (service-replacement-incompatible-reason condition))))
  (:documentation "Signaled when a service replacement would break compatibility or active consumers."))

(define-condition service-authorization-denied (service-error)
  ((service-id :initarg :service-id
               :reader service-authorization-denied-service-id)
   (operation :initarg :operation
              :reader service-authorization-denied-operation)
   (reason :initarg :reason
           :initform nil
           :reader service-authorization-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Service ~S operation ~S denied~@[: ~A~]."
                     (service-authorization-denied-service-id condition)
                     (service-authorization-denied-operation condition)
                     (service-authorization-denied-reason condition))))
  (:documentation "Signaled when a configured service governance authorizer denies an operation."))

(define-condition service-factory-error (service-error)
  ((service-id :initarg :service-id
               :reader service-factory-error-service-id)
   (cause :initarg :cause
          :reader service-factory-error-cause))
  (:report (lambda (condition stream)
             (format stream "Service ~S factory failed: ~A"
                     (service-factory-error-service-id condition)
                     (service-factory-error-cause condition))))
  (:documentation "Signaled when a service factory signals an error."))

(define-condition service-has-dependents (service-error)
  ((service-id :initarg :service-id
               :reader service-has-dependents-service-id)
   (dependents :initarg :dependents
               :initform nil
               :reader service-has-dependents-dependents))
  (:report (lambda (condition stream)
             (format stream "Service ~S has ~D dependent consumer~:P: ~{~S~^, ~}."
                     (service-has-dependents-service-id condition)
                     (length (service-has-dependents-dependents condition))
                     (service-has-dependents-dependents condition))))
  (:documentation "Signaled when unregistering a service with dependent consumers without :FORCE."))

(define-condition event-error (kernel-v2-error)
  ()
  (:documentation "Base condition for typed event listener and dispatch errors."))

(define-condition invalid-event (event-error)
  ((reason :initarg :reason
           :reader invalid-event-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid event: ~A" (invalid-event-reason condition))))
  (:documentation "Signaled when an event type, payload, or dispatch mode is invalid."))

(define-condition event-authorization-denied (event-error)
  ((event-type :initarg :event-type
               :initform nil
               :reader event-authorization-denied-event-type)
   (operation :initarg :operation
              :reader event-authorization-denied-operation)
   (reason :initarg :reason
           :initform nil
           :reader event-authorization-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Event ~S operation ~S denied~@[: ~A~]."
                     (event-authorization-denied-event-type condition)
                     (event-authorization-denied-operation condition)
                     (event-authorization-denied-reason condition))))
  (:documentation "Signaled when a configured event governance authorizer denies publication or subscription."))

(define-condition event-handler-timeout (event-error)
  ((event-type :initarg :event-type
               :initform nil
               :reader event-handler-timeout-event-type)
   (listener :initarg :listener
             :initform nil
             :reader event-handler-timeout-listener)
   (timeout-seconds :initarg :timeout-seconds
                    :initform nil
                    :reader event-handler-timeout-timeout-seconds))
  (:report (lambda (condition stream)
             (format stream "Event ~S listener exceeded its ~A second handler timeout."
                     (event-handler-timeout-event-type condition)
                     (event-handler-timeout-timeout-seconds condition))))
  (:documentation "Signaled/recorded when an event listener exceeds its per-listener timeout."))

(define-condition invalid-event-handler (event-error)
  ((reason :initarg :reason
           :reader invalid-event-handler-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid event handler: ~A"
                     (invalid-event-handler-reason condition))))
  (:documentation "Signaled when an event listener handler is malformed."))

(define-condition invalid-kernel-configuration (kernel-v2-error)
  ((configuration :initarg :configuration
                  :reader invalid-kernel-configuration-value)
   (reason :initarg :reason
           :reader invalid-kernel-configuration-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid kernel configuration ~S: ~A"
                     (invalid-kernel-configuration-value condition)
                     (invalid-kernel-configuration-reason condition))))
  (:documentation "Signaled when MAKE-KERNEL receives a configuration object that does not implement the minimal kernel configuration protocol."))

(define-condition plugin-transaction-error (kernel-v2-error)
  ((operation :initarg :operation
              :reader plugin-transaction-error-operation)
   (plugin-id :initarg :plugin-id
              :reader plugin-transaction-error-plugin-id)
   (cause :initarg :cause
          :reader plugin-transaction-error-cause)
   (rollback-errors :initarg :rollback-errors
                    :initform nil
                    :reader plugin-transaction-error-rollback-errors))
  (:report (lambda (condition stream)
             (format stream "Plugin transaction ~S for ~S failed: ~A~@[ (rollback errors: ~{~A~^; ~})~]."
                     (plugin-transaction-error-operation condition)
                     (plugin-transaction-error-plugin-id condition)
                     (plugin-transaction-error-cause condition)
                     (plugin-transaction-error-rollback-errors condition))))
  (:documentation "Signaled when a transactional plugin operation fails and is rolled back."))

(define-condition plugin-replace-error (plugin-transaction-error)
  ()
  (:documentation "Signaled when transactional plugin replacement fails."))

(define-condition plugin-unload-error (plugin-transaction-error)
  ()
  (:documentation "Signaled when transactional plugin unload fails."))
