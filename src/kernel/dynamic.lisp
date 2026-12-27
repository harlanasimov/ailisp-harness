(in-package #:ailh-kernel)

(defun %dependent-plugin-ids (kernel plugin-id &key active-only)
  (let ((dependents '()))
    (dolist (plugin (%kernel-plugins kernel))
      (unless (eq (plugin-id plugin) plugin-id)
        (when (and (member plugin-id (plugin-required-dependencies plugin) :test #'eq)
                   (or (not active-only)
                       (%plugin-active-state-p (plugin-state plugin))))
          (push (plugin-id plugin) dependents))))
    (nreverse dependents)))

(defun %ensure-no-dependents (kernel plugin &key active-only)
  (let ((dependents (%dependent-plugin-ids kernel (plugin-id plugin)
                                           :active-only active-only)))
    (when dependents
      (error 'plugin-has-dependents
             :plugin plugin
             :dependent-ids dependents))))

(defun %plugin-ready-for-activation-p (kernel plugin)
  (and (%plugin-required-dependencies-registered-p kernel plugin)
       (null (%plugin-blocking-dependencies kernel plugin))
       (null (%plugin-missing-required-services kernel plugin))))

(defun %activate-plugin-from-state (kernel plugin)
  (let ((manager (kernel-plugin-manager kernel)))
    (unless (member (plugin-state plugin) '(:resolved :initialized))
      (plugin-manager-resolve manager plugin))
    (unless (eq (plugin-state plugin) :initialized)
      (plugin-manager-initialize manager (plugin-id plugin)))
    (plugin-manager-activate manager (plugin-id plugin))
    (%sync-plugin-optional-degraded-state kernel plugin)
    (setf (%kernel-start-order kernel)
          (remove plugin (%kernel-start-order kernel) :test #'eq))
    (setf (%kernel-start-order kernel)
          (append (%kernel-start-order kernel) (list plugin)))
    plugin))

(defun %kernel-start-plugin-locked (kernel plugin-id)
  "Resolve, initialize, and activate a single registered or stopped plugin.

A plugin in state :REGISTERED, :RESOLVED, or :STOPPED is accepted. Required
dependencies must already be activated. If required services are unavailable
the plugin remains RESOLVED as an activation-blocked plugin and is returned
without running initialize/activate hooks. Return the plugin on success."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:running) 'kernel-start-plugin)
  (let* ((plugin (%require-plugin kernel plugin-id))
         (manager (kernel-plugin-manager kernel)))
    (%ensure-no-service-provider-conflicts kernel)
    (%ensure-no-service-cycles kernel)
    (unless (member (plugin-state plugin) '(:registered :resolved :stopped :failed))
      (error 'invalid-plugin-state-transition
             :plugin plugin
             :from-state (plugin-state plugin)
             :to-state :resolved
             :operation 'kernel-start-plugin))
    (%ensure-required-dependencies-registered kernel plugin)
    (%check-version-requirements kernel plugin)
    (%ensure-required-dependencies-started kernel plugin)
    (plugin-manager-resolve manager plugin)
    (let ((missing (%plugin-missing-required-services kernel plugin)))
      (if missing
          (progn
            (%set-plugin-waiting
             kernel plugin
             :data (list :missing-required-services (copy-tree missing))
             :emit t)
            plugin)
          (%with-service-reconcile-deferred (kernel)
            (%activate-plugin-from-state kernel plugin))))))

(defun kernel-start-plugin (kernel plugin-id)
  "Resolve, initialize, and activate a single registered or stopped plugin.

Serialized per Kernel. Return the plugin on success or in RESOLVED blocked state."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (%kernel-start-plugin-locked kernel plugin-id)))

(defun %plugin-runtime-compatible-p (plugin &optional (runtime-version +ailisp-harness-version+))
  (%plugin-manager-runtime-compatible-p plugin runtime-version))

(defun %ensure-plugin-runtime-compatible (plugin)
  (%plugin-manager-ensure-compatible plugin))

(defun kernel-resolve-plugin (kernel plugin-or-id &key (run-resolver t))
  "Resolve PLUGIN-OR-ID dependencies, compatibility, and contract declarations.

Return a deterministic resolution report plist and move the plugin to RESOLVED
state on success or FAILED on failure."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-resolve-plugin)
  (plugin-manager-resolve (kernel-plugin-manager kernel)
                          plugin-or-id
                          :run-resolver run-resolver))

(defun %plugin-record-reported-health (kernel plugin health)
  (let ((previous (%plugin-reported-health plugin)))
    (unless (eq previous health)
      (setf (%plugin-reported-health plugin) health)
      (%emit-event kernel :health-changed plugin
                   :data (list :from-health previous
                               :to-health health
                               :health health))))
  health)

(defun kernel-health-check (kernel &optional plugin-id)
  "Return a deterministic health report for KERNEL plugins.

Invokes the plugin's declared :HEALTH lifecycle entry point for activated
plugins and isolates errors as :UNHEALTHY entries. Activation-blocked resolved
plugins are reported :DEGRADED and failed plugins :UNHEALTHY without invoking
PLUGIN-HEALTH; failed entries include the captured lifecycle failure as
:ERROR. Activated plugins with missing optional services are reported
:DEGRADED instead of :HEALTHY. Health changes emit :HEALTH-CHANGED lifecycle
events and runtime :PLUGIN/HEALTH-CHANGED events."
  (check-type kernel kernel)
  (let* ((plugins (if plugin-id
                      (list (%require-plugin kernel plugin-id))
                      (%kernel-plugins kernel)))
         (entries
           (mapcar
            (lambda (plugin)
              (let* ((state (plugin-state plugin))
                     (blocked-p (and (eq state :resolved)
                                     (not (null (%plugin-waiting-data kernel plugin)))))
                     (waiting-reasons (%plugin-waiting-reasons kernel plugin))
                     (degraded-reasons (%plugin-degraded-reasons kernel plugin))
                     (service-providers
                       (%plugin-service-provider-diagnostics kernel plugin))
                     (failure-condition
                       (and (eq state :failed)
                            (%plugin-failure-condition plugin)))
                     (failure-text
                       (and failure-condition
                            (princ-to-string failure-condition))))
                (multiple-value-bind (health health-error)
                    (handler-case
                        (let* ((reported-health
                                 (cond
                                   (blocked-p :degraded)
                                   ((eq state :failed) :unhealthy)
                                   ((not (eq state :activated)) :degraded)
                                   (t (%invoke-plugin-lifecycle
                                       plugin :health
                                       (kernel-context kernel)))))
                               (health
                                 (cond
                                   (blocked-p :degraded)
                                   ((eq state :failed) :unhealthy)
                                   ((and degraded-reasons
                                         (eq reported-health :healthy))
                                    :degraded)
                                   (t reported-health))))
                          (values health nil))
                      (error (condition)
                        (values :unhealthy
                                (or failure-text
                                    (princ-to-string condition)))))
                  (%plugin-record-reported-health kernel plugin health)
                  (append
                   (list :id (plugin-id plugin)
                         :state state
                         :status state
                         :health health
                         :blocked-p blocked-p
                         :waiting-reasons waiting-reasons
                         :degraded-reasons degraded-reasons
                         :service-providers service-providers)
                   (when (or health-error failure-text)
                     (list :error (or health-error failure-text)))))))
            plugins)))
    (list :ok (every (lambda (entry) (eq (getf entry :health) :healthy)) entries)
          :waiting-plugins
          (loop for entry in entries
                when (getf entry :blocked-p)
                  collect (getf entry :id))
          :blocked-plugins
          (loop for entry in entries
                when (getf entry :blocked-p)
                  collect (getf entry :id))
          :degraded-plugins
          (loop for entry in entries
                when (or (and (not (getf entry :blocked-p))
                              (eq (getf entry :health) :degraded))
                         (getf entry :degraded-reasons))
                  collect (getf entry :id))
          :failed-plugins
          (loop for entry in entries
                when (eq (getf entry :state) :failed)
                  collect (getf entry :id))
          :issues (%kernel-health-issues entries)
          :plugins entries)))

(defun %kernel-upgrade-plugin-locked (kernel plugin-id new-plugin &key from-version)
  "Upgrade PLUGIN-ID to NEW-PLUGIN transactionally and return NEW-PLUGIN.

The new plugin must be discovered and have a strictly greater version.
PLUGIN-UPGRADE-INSTANCE runs before transactional replacement; migration
failures leave the old plugin untouched."
  (check-type kernel kernel)
  (check-type new-plugin plugin)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-upgrade-plugin)
  (let* ((old-plugin (%require-plugin kernel plugin-id))
         (effective-from (or from-version (plugin-version old-plugin)))
         (to-version (plugin-version new-plugin)))
    (unless (eq (plugin-id new-plugin) plugin-id)
      (error 'plugin-id-mismatch :plugin new-plugin :expected-id plugin-id))
    (unless (eq (plugin-state new-plugin) :discovered)
      (error 'invalid-plugin-state-transition
             :plugin new-plugin
             :from-state (plugin-state new-plugin)
             :to-state :registered
             :operation 'kernel-upgrade-plugin))
    (unless (> (compare-versions to-version effective-from) 0)
      (error 'plugin-upgrade-error
             :plugin new-plugin
             :from-version effective-from :to-version to-version
             :reason "Upgrade target version must be greater than the current version."))
    (%ensure-plugin-runtime-compatible new-plugin)
    (%ensure-required-dependencies-registered kernel new-plugin)
    (%check-version-requirements kernel new-plugin)
    (kernel-authorize kernel :plugin/replace
                      :plugin-id plugin-id
                      :old-plugin old-plugin
                      :new-plugin new-plugin
                      :reason "Plugin upgrade.")
    (handler-case
        (%with-plugin-lifecycle (kernel new-plugin)
          (if (getf (plugin-lifecycle-entry-points new-plugin) :migrate)
              (%invoke-plugin-lifecycle
               new-plugin :migrate effective-from (kernel-context kernel))
              (plugin-upgrade-instance
               new-plugin effective-from (kernel-context kernel))))
      (error (condition)
        (error 'plugin-upgrade-error
               :plugin new-plugin
               :from-version effective-from :to-version to-version
               :reason (format nil "Upgrade/migration failed: ~A" condition))))
    (let ((result (kernel-replace-plugin kernel plugin-id new-plugin)))
      (%emit-event kernel :upgraded result)
      result)))

(defun kernel-upgrade-plugin (kernel plugin-id new-plugin &key from-version)
  "Upgrade PLUGIN-ID to NEW-PLUGIN transactionally and return NEW-PLUGIN.

Serialized per Kernel under the governance :PLUGIN/REPLACE check."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (%kernel-upgrade-plugin-locked kernel plugin-id new-plugin
                                   :from-version from-version)))

(defun %kernel-stop-plugin-locked (kernel plugin-id)
  "Stop a single active, initialized, blocked, or failed plugin in a running kernel.

The plugin remains registered in STOPPED state and can be restarted later.
Stopping is rejected with PLUGIN-HAS-DEPENDENTS when another active plugin
requires it."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:running) 'kernel-stop-plugin)
  (let* ((plugin (%require-plugin kernel plugin-id))
         (state (plugin-state plugin))
         (manager (kernel-plugin-manager kernel)))
    (unless (member state '(:initialized :activated :deactivating :resolved :failed))
      (error 'invalid-plugin-state-transition
             :plugin plugin
             :from-state state
             :to-state :stopped
             :operation 'kernel-stop-plugin))
    (%ensure-no-dependents kernel plugin :active-only t)
    (%with-service-reconcile-deferred (kernel)
      (if (member state '(:initialized :activated :deactivating))
          (let ((stop-info (%call-plugin-stop-with-service-dependents kernel plugin)))
            (%finalize-service-dependent-stops kernel plugin stop-info)
            plugin)
          (progn
            (plugin-manager-stop manager plugin-id)
            plugin)))))

(defun kernel-stop-plugin (kernel plugin-id)
  "Stop a single active, initialized, blocked, or failed plugin in a running kernel.

Serialized per Kernel; the plugin remains registered in STOPPED state."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (%kernel-stop-plugin-locked kernel plugin-id)))

(defun %kernel-unload-plugin-locked (kernel plugin-id)
  "Stop (when active) and unload PLUGIN-ID from KERNEL, returning the plugin.

The plugin's final state is :UNLOADED and it is removed from the kernel plugin
registry. Unloading is rejected with PLUGIN-HAS-DEPENDENTS when another
registered plugin requires it. If stop fails, context state is restored and the
plugin remains registered."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-unload-plugin)
  (let* ((plugin (%require-plugin kernel plugin-id))
         (manager (kernel-plugin-manager kernel))
         (context (kernel-context kernel))
         (transaction (%begin-plugin-transaction kernel :unload plugin-id :plugin plugin))
         (snapshot (%snapshot-context context))
         (state (plugin-state plugin))
         (active-p (member state '(:initialized :activated :deactivating) :test #'eq)))
    (%ensure-no-dependents kernel plugin)
    (%with-service-reconcile-deferred (kernel)
      (let ((stop-info nil))
        (when active-p
          (handler-case
              (setf stop-info
                    (%call-plugin-stop-with-service-dependents kernel plugin))
            (error (condition)
              (%restore-context context snapshot)
              (%finish-plugin-transaction transaction :failed :condition condition)
              (diagnostics-emit context :error
                                (format nil "Plugin ~S unload failed and was rolled back: ~A"
                                        plugin-id condition)
                                :data (list :plugin-id plugin-id :condition condition))
              (error 'plugin-unload-error
                     :operation :unload
                     :plugin-id plugin-id
                     :cause condition))))
        (handler-case
            (progn
              (plugin-manager-unload manager plugin-id)
              (when stop-info
                (%finalize-service-dependent-stops kernel plugin stop-info))
              (%finish-plugin-transaction transaction :committed)
              plugin)
          (error (condition)
            (%restore-context context snapshot)
            (%finish-plugin-transaction transaction :failed :condition condition)
            (diagnostics-emit context :error
                              (format nil "Plugin ~S unload failed and was rolled back: ~A"
                                      plugin-id condition)
                              :data (list :plugin-id plugin-id :condition condition))
            (error 'plugin-unload-error
                   :operation :unload
                   :plugin-id plugin-id
                   :cause condition)))))))

(defun kernel-unload-plugin (kernel plugin-id)
  "Stop (when active) and unload PLUGIN-ID from KERNEL, returning the plugin.

Serialized per Kernel."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (%kernel-unload-plugin-locked kernel plugin-id)))

(defun %restart-replaced-service-consumers (kernel consumers replacement-id)
  "Restart stopped CONSUMERS against the replacement provider in start order."
  (dolist (consumer (reverse consumers))
    (when (eq (plugin-state consumer) :stopped)
      (let ((missing (%plugin-missing-required-services kernel consumer)))
        (when missing
          (error 'plugin-service-rebind-error
                 :plugin (kernel-find-plugin kernel replacement-id)
                 :service-ids (mapcar (lambda (entry) (getf entry :id))
                                      missing)
                 :consumer-ids (list (plugin-id consumer))
                 :reason
                 (format nil
                         "Replacement ~S did not restore required services for active consumer ~S."
                         replacement-id (plugin-id consumer)))))
      (%with-service-reconcile-suppressed (kernel)
        (%activate-plugin-from-state kernel consumer)))))

(defun %restore-replacement-start-order (kernel original-start-order)
  (setf (%kernel-start-order kernel)
        (remove-if-not (lambda (plugin)
                         (%plugin-active-state-p (plugin-state plugin)))
                       original-start-order)))

(defun %stop-replacement-service-consumers (kernel consumers)
  (let ((errors '()))
    (dolist (consumer consumers)
      (when (%plugin-active-state-p (plugin-state consumer))
        (handler-case
            (%with-service-reconcile-suppressed (kernel)
              (%call-plugin-stop kernel consumer))
          (error (condition)
            (push (list :plugin-id (plugin-id consumer)
                        :condition condition)
                  errors)))))
    (nreverse errors)))

(defun %restart-old-plugin-after-replace (kernel old-plugin context snapshot
                                          original-plugins original-start-order
                                          &optional stopped-consumers)
  "Restore OLD-PLUGIN and STOPPED-CONSUMERS after a failed replacement."
  (let ((errors
          (append (%stop-replacement-service-consumers
                   kernel stopped-consumers)
                  nil)))
    (%restore-context context snapshot)
    (setf (%kernel-plugins kernel) original-plugins)
    (handler-case
        (progn
          (%with-service-reconcile-suppressed (kernel)
            (when (eq (plugin-state old-plugin) :stopped)
              (%activate-plugin-from-state kernel old-plugin)))
          (dolist (consumer (reverse stopped-consumers))
            (when (eq (plugin-state consumer) :stopped)
              (%with-service-reconcile-suppressed (kernel)
                (%activate-plugin-from-state kernel consumer))))
          (%restore-replacement-start-order kernel original-start-order)
          (nreverse errors))
      (error (condition)
        (%restore-context context snapshot)
        (%restore-replacement-start-order kernel original-start-order)
        (nreverse (cons condition errors))))))

(defun %kernel-replace-plugin-locked (kernel plugin-id new-plugin)
  "Transactionally replace PLUGIN-ID with NEW-PLUGIN and return NEW-PLUGIN.

For an active plugin in a running kernel the old plugin is stopped and its
resources disposed, then the new plugin is registered, resolved, initialized,
and activated. On failure the old plugin and its consumers are restored.
Successful replacement marks the old plugin :UNLOADED and emits a :REPLACED
lifecycle event."
  (check-type kernel kernel)
  (check-type new-plugin plugin)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-replace-plugin)
  (let ((old-plugin (%require-plugin kernel plugin-id)))
    (unless (eq (plugin-id new-plugin) plugin-id)
      (error 'plugin-id-mismatch
             :plugin new-plugin
             :expected-id plugin-id))
    (unless (eq (plugin-state new-plugin) :discovered)
      (error 'invalid-plugin-state-transition
             :plugin new-plugin
             :from-state (plugin-state new-plugin)
             :to-state :registered
             :operation 'kernel-replace-plugin))
    (%ensure-plugin-runtime-compatible new-plugin)
    (kernel-authorize kernel :plugin/replace
                      :plugin-id plugin-id
                      :old-plugin old-plugin
                      :new-plugin new-plugin
                      :reason "Plugin replacement.")
    (%ensure-no-dependents kernel old-plugin)
    (%ensure-no-service-provider-conflicts kernel)
    (%ensure-no-service-cycles kernel)
    (%ensure-required-dependencies-registered kernel new-plugin)
    (%check-version-requirements kernel new-plugin)
    (let ((result
            (%with-service-reconcile-deferred (kernel)
              (let* ((context (kernel-context kernel))
                     (was-active-p
                       (%plugin-active-state-p (plugin-state old-plugin)))
                     (transaction
                       (%begin-plugin-transaction kernel :replace plugin-id
                                                  :plugin old-plugin
                                                  :new-plugin new-plugin)))
                (if (not (and was-active-p
                              (eq (kernel-state kernel) :running)))
                    (%replace-inactive-plugin kernel old-plugin new-plugin
                                              context transaction)
                    (progn
                      (%ensure-required-dependencies-started
                       kernel new-plugin)
                      (%replace-active-plugin kernel plugin-id old-plugin
                                              new-plugin context transaction)))))))
      (%emit-event kernel :replaced result
                   :data (list :from-plugin (plugin-id old-plugin)
                               :from-version (plugin-version old-plugin)
                               :to-version (plugin-version result)))
      result)))

(defun kernel-replace-plugin (kernel plugin-id new-plugin)
  "Transactionally replace PLUGIN-ID with NEW-PLUGIN and return NEW-PLUGIN.

Serialized per Kernel under the governance :PLUGIN/REPLACE check."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (%kernel-replace-plugin-locked kernel plugin-id new-plugin)))

(defun %replace-inactive-plugin (kernel old-plugin new-plugin
                                context transaction)
  (let ((snapshot (%snapshot-context context))
        (original-plugins (%kernel-plugins kernel))
        (original-start-order (%kernel-start-order kernel))
        (old-state (plugin-state old-plugin))
        (old-history (plugin-state-history old-plugin)))
    (%dispose-plugin-scope kernel (plugin-id old-plugin))
    (handler-case
        (let ((manager (kernel-plugin-manager kernel)))
          (plugin-manager-unload manager old-plugin)
          (kernel-register-plugin kernel new-plugin)
          (%finish-plugin-transaction transaction :committed)
          new-plugin)
      (error (condition)
        (setf (%kernel-plugins kernel) original-plugins
              (%kernel-start-order kernel) original-start-order)
        (setf (%plugin-state-slot old-plugin) old-state
              (%plugin-state-history-slot old-plugin) old-history)
        (%restore-context context snapshot)
        (%finish-plugin-transaction transaction :rolled-back :condition condition)
        (diagnostics-emit context :error
                          (format nil "Plugin ~S replacement failed and was rolled back: ~A"
                                  (plugin-id old-plugin) condition)
                          :data (list :plugin-id (plugin-id old-plugin)
                                      :condition condition))
        (error 'plugin-replace-error
               :operation :replace
               :plugin-id (plugin-id old-plugin)
               :cause condition)))))

(defun %notify-service-rebindings (kernel old-plugin new-plugin
                                   changed-service-ids consumers)
  (let ((registry (kernel-service-registry kernel)))
    (dolist (service-id changed-service-ids)
      (let ((definition (service-registry-find registry service-id)))
        (when (and definition
                   (eq (service-definition-owner definition)
                       (plugin-id new-plugin)))
          (let ((consumer-ids
                  (loop for consumer in consumers
                        when (%plugin-injects-any-service-p
                              consumer (list service-id))
                          collect (plugin-id consumer))))
            (when consumer-ids
              (kernel-emit-event
               kernel :kernel/service-rebound
               :data (list :service-id service-id
                           :contract-version
                           (service-definition-contract-version definition)
                           :previous-provider (plugin-id old-plugin)
                           :provider (plugin-id new-plugin)
                           :consumer-ids (copy-list consumer-ids))))))))))

(defun %replace-active-plugin (kernel plugin-id old-plugin new-plugin
                              context transaction)
  (let* ((snapshot (%snapshot-context context))
         (original-plugins (%kernel-plugins kernel))
         (original-start-order (%kernel-start-order kernel))
         (old-service-ids (%plugin-owned-service-ids kernel old-plugin))
         (changed-service-ids
           (remove-duplicates
            (append old-service-ids
                    (%plugin-provided-service-ids
                     (plugin-provided-services old-plugin))
                    (%plugin-provided-service-ids
                     (plugin-provided-services new-plugin)))
            :test #'eq))
         (service-consumers
           (%service-consumer-plugins kernel changed-service-ids
                                      :include-optional t
                                      :exclude-plugin old-plugin))
         (stopped-consumers '()))
    (handler-case
        (let ((stop-info
                (%call-plugin-stop-with-service-dependents
                 kernel old-plugin
                 :include-optional t
                 :consumers service-consumers
                 :consumers-supplied-p t)))
          (setf stopped-consumers
                (mapcar #'car (getf stop-info :service-records))))
      (error (condition)
        (%restore-context context snapshot)
        (%finish-plugin-transaction transaction :failed :condition condition)
        (diagnostics-emit context :error
                          (format nil "Plugin ~S replacement could not stop old plugin: ~A"
                                  plugin-id condition)
                          :data (list :plugin-id plugin-id :condition condition))
        (error 'plugin-replace-error
               :operation :replace
               :plugin-id plugin-id
               :cause condition)))
    (setf (%kernel-plugins kernel)
          (remove old-plugin (%kernel-plugins kernel) :test #'eq))
    (setf (%kernel-start-order kernel)
          (remove-if (lambda (candidate)
                       (or (eq candidate old-plugin)
                           (member candidate stopped-consumers :test #'eq)))
                     original-start-order))
    (handler-case
        (progn
          (kernel-register-plugin kernel new-plugin)
          (let ((manager (kernel-plugin-manager kernel)))
            (plugin-manager-resolve manager new-plugin)
            (plugin-manager-initialize manager (plugin-id new-plugin))
            (plugin-manager-activate manager (plugin-id new-plugin)))
          (%restart-replaced-service-consumers kernel stopped-consumers
                                               plugin-id)
          (transition-plugin-state old-plugin :unloaded
                                   :operation 'plugin-replace)
          (setf (%kernel-start-order kernel)
                (substitute new-plugin old-plugin original-start-order))
          (%notify-service-rebindings kernel old-plugin new-plugin
                                      changed-service-ids service-consumers)
          (%finish-plugin-transaction transaction :committed)
          (diagnostics-emit context :info
                            (format nil "Plugin ~S replaced transactionally." plugin-id)
                            :data (list :plugin-id plugin-id))
          new-plugin)
      (error (condition)
        (ailh-kernel:with-cleanup-errors-ignored
          (%dispose-plugin-scope kernel plugin-id))
        (handler-case
            (transition-plugin-state new-plugin :failed
                                     :operation 'plugin-replace
                                     :reason condition
                                     :emit nil)
          (error () nil))
        (setf (%kernel-plugins kernel)
              (remove new-plugin (%kernel-plugins kernel) :test #'eq))
        (let ((rollback-errors
                (%restart-old-plugin-after-replace
                 kernel old-plugin context snapshot
                 original-plugins original-start-order
                 stopped-consumers)))
          (if rollback-errors
              (%finish-plugin-transaction transaction :rollback-failed
                                          :condition condition
                                          :rollback-errors rollback-errors)
              (%finish-plugin-transaction transaction :rolled-back
                                          :condition condition))
          (diagnostics-emit
           context
           (if rollback-errors :error :warn)
           (format nil "Plugin ~S replacement failed; rollback ~A: ~A"
                   plugin-id
                   (if rollback-errors "incomplete" "restored old plugin")
                   condition)
           :data (list :plugin-id plugin-id
                       :condition condition
                       :rollback-errors rollback-errors))
          (error 'plugin-replace-error
                 :operation :replace
                 :plugin-id plugin-id
                 :cause condition
                 :rollback-errors rollback-errors))))))
