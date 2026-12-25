(in-package #:ailh-kernel)

(defun %dependent-plugin-ids (kernel plugin-id &key started-only)
  (let ((dependents '()))
    (dolist (plugin (%kernel-plugins kernel))
      (unless (eq (plugin-id plugin) plugin-id)
        (when (and (member plugin-id (plugin-depends-on plugin) :test #'eq)
                   (or (not started-only)
                       (%plugin-active-status-p (plugin-status plugin))))
          (push (plugin-id plugin) dependents))))
    (nreverse dependents)))

(defun %ensure-no-dependents (kernel plugin &key started-only)
  (let ((dependents (%dependent-plugin-ids kernel (plugin-id plugin)
                                           :started-only started-only)))
    (when dependents
      (error 'plugin-has-dependents
             :plugin plugin
             :dependent-ids dependents))))

(defun kernel-start-plugin (kernel plugin-id)
  "Initialize and start a single registered, stopped, or waiting plugin.

A plugin in status :REGISTERED, :STOPPED, or :WAITING is accepted; a
previously stopped plugin is initialized again before starting. Required
dependencies must already be started. If required services are unavailable the
plugin enters :WAITING and is returned without running lifecycle methods.
Return the plugin on success. If initialize or start fails, remove nothing and
re-signal the plugin's condition."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:running) 'kernel-start-plugin)
  (let ((plugin (%require-plugin kernel plugin-id)))
    (%ensure-no-service-provider-conflicts kernel)
    (%ensure-no-service-cycles kernel)
    (%ensure-plugin-status plugin '(:registered :stopped :waiting) 'kernel-start-plugin)
    (%ensure-required-dependencies-registered kernel plugin)
    (%check-version-requirements kernel plugin)
    (%ensure-required-dependencies-started kernel plugin)
    (let ((missing (%plugin-missing-required-services kernel plugin)))
      (if missing
          (progn
            (%set-plugin-waiting
             kernel plugin
             :data (list :missing-required-services (copy-tree missing))
             :emit t)
            plugin)
          (%with-service-reconcile-deferred (kernel)
            (%call-plugin-initialize kernel plugin)
            (%call-plugin-start kernel plugin)
            (setf (%kernel-start-order kernel)
                  (append (%kernel-start-order kernel) (list plugin)))
            plugin)))))

(defun %plugin-runtime-compatible-p (plugin &optional (runtime-version +ailisp-harness-version+))
  (let ((min-version (plugin-runtime-min-version plugin))
        (max-version (plugin-runtime-max-version plugin)))
    (and (or (null min-version)
             (>= (compare-versions runtime-version min-version) 0))
         (or (null max-version)
             (<= (compare-versions runtime-version max-version) 0)))))

(defun %ensure-plugin-runtime-compatible (plugin)
  (unless (%plugin-runtime-compatible-p plugin)
    (error 'plugin-compatibility-error
           :plugin-id (plugin-id plugin)
           :reason (format nil "Runtime ~A is outside plugin ~S compatibility bounds."
                           +ailisp-harness-version+ (plugin-id plugin))
           :required-version (or (plugin-runtime-min-version plugin)
                                 (plugin-runtime-max-version plugin))
           :actual-version +ailisp-harness-version+))
  plugin)

(defun kernel-resolve-plugin (kernel plugin-or-id &key (run-resolver t))
  "Resolve PLUGIN-OR-ID dependencies, compatibility, and contract declarations.

Return a deterministic resolution plan plist. Does not change plugin status or
run startup lifecycle methods. RUN-RESOLVER controls whether PLUGIN-RESOLVE is
invoked."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-resolve-plugin)
  (let ((plugin (if (typep plugin-or-id 'plugin)
                    plugin-or-id
                    (%require-plugin kernel plugin-or-id))))
    (%ensure-plugin-runtime-compatible plugin)
    (%ensure-required-dependencies-registered kernel plugin)
    (%check-version-requirements kernel plugin)
    (when run-resolver
      (unless (plugin-resolve plugin kernel)
        (error 'plugin-compatibility-error
               :plugin-id (plugin-id plugin)
               :reason "Plugin resolver rejected the plugin.")))
    (let ((optional-registered (%registered-optional-dependencies kernel plugin)))
      (list :ok t
            :plugin-id (plugin-id plugin)
            :version (plugin-version plugin)
            :status (plugin-status plugin)
            :runtime-version +ailisp-harness-version+
            :runtime-compatible-p t
            :manifest-version (plugin-manifest-version plugin)
            :dependencies (copy-list (plugin-depends-on plugin))
            :optional-dependencies (copy-list (plugin-optional-dependencies plugin))
            :registered-optional-dependencies optional-registered
            :version-requirements (copy-tree (plugin-version-requirements plugin))
            :service-contracts (copy-tree (plugin-service-contracts plugin))
            :required-service-injections
            (copy-tree (plugin-required-service-injections plugin))
            :optional-service-injections
            (copy-tree (plugin-optional-service-injections plugin))))))

(defun kernel-install-plugin (kernel plugin)
  "Resolve, install, and register PLUGIN in KERNEL and return PLUGIN.

PLUGIN must be in status :NEW. Resolution runs compatibility/dependency checks
and PLUGIN-RESOLVE; PLUGIN-INSTALL runs before registration. Registration keeps
the existing KERNEL-REGISTER-PLUGIN status semantics (:REGISTERED)."
  (check-type kernel kernel)
  (check-type plugin plugin)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-install-plugin)
  (%ensure-plugin-status plugin '(:new) 'kernel-install-plugin)
  (handler-case
      (progn
        (kernel-resolve-plugin kernel plugin)
        (plugin-install-resources plugin (kernel-context kernel))
        (kernel-register-plugin kernel plugin))
    (error (condition)
      (setf (plugin-status plugin) :failed)
      (%emit-event kernel :failed plugin :condition condition)
      (error condition))))

(defun kernel-dispose-plugin (kernel plugin-id)
  "Dispose PLUGIN-ID: stop when active, run PLUGIN-DISPOSE, remove registration.

The final status is :DISPOSED. Rejected with PLUGIN-HAS-DEPENDENTS when other
registered plugins depend on it. Active required-service consumers are stopped
and moved to :WAITING before their provider is disposed."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-dispose-plugin)
  (let* ((plugin (%require-plugin kernel plugin-id))
         (context (kernel-context kernel))
         (active-p (%plugin-active-status-p (plugin-status plugin))))
    (%ensure-no-dependents kernel plugin)
    (%with-service-reconcile-deferred (kernel)
      (let ((stop-info (when active-p
                         (%call-plugin-stop-with-service-dependents kernel plugin))))
        (plugin-dispose plugin context)
        (let ((disposal-errors (%dispose-plugin-scope kernel plugin-id)))
          (setf (%kernel-plugins kernel)
                (remove plugin (%kernel-plugins kernel) :test #'eq))
          (setf (%kernel-start-order kernel)
                (remove plugin (%kernel-start-order kernel) :test #'eq))
          (remhash plugin-id (%kernel-service-handles kernel))
          (setf (plugin-status plugin) :disposed)
          (%emit-event kernel :disposed plugin)
          (when stop-info
            (%finalize-service-dependent-stops kernel plugin stop-info))
          (when disposal-errors
            (diagnostics-emit context :error
                              (format nil "Plugin ~S scope disposal reported ~D error~:P."
                                      plugin-id (length disposal-errors))
                              :data (list :plugin-id plugin-id :errors disposal-errors)))
          plugin)))))

(defun kernel-health-check (kernel &optional plugin-id)
  "Return a deterministic health report for KERNEL plugins.

Calls PLUGIN-HEALTH for active plugins and isolates errors as :UNHEALTHY
entries. Waiting plugins are reported :DEGRADED and failed plugins :UNHEALTHY
without invoking PLUGIN-HEALTH; failed entries include the captured lifecycle
failure as :ERROR. Plugins with missing optional services are reported
:DEGRADED instead of :HEALTHY. Each entry includes waiting/degraded reasons and
service provider diagnostics, and :ISSUES contains actionable problem plists
derived from waiting, failed, degraded, and unhealthy entries."
  (check-type kernel kernel)
  (let* ((plugins (if plugin-id
                      (list (%require-plugin kernel plugin-id))
                      (%kernel-plugins kernel)))
         (entries
           (mapcar
            (lambda (plugin)
              (let* ((status (plugin-status plugin))
                     (waiting-reasons (%plugin-waiting-reasons kernel plugin))
                     (degraded-reasons (%plugin-degraded-reasons kernel plugin))
                     (service-providers
                       (%plugin-service-provider-diagnostics kernel plugin))
                     (failure-condition
                       (and (eq status :failed)
                            (%plugin-failure-condition plugin)))
                     (failure-text
                       (and failure-condition
                            (princ-to-string failure-condition))))
                (handler-case
                    (let* ((reported-health
                             (cond
                               ((eq status :waiting) :degraded)
                               ((eq status :failed) :unhealthy)
                               (t (plugin-health plugin
                                                 (kernel-context kernel)))))
                           (health
                             (cond
                               ((eq status :waiting) :degraded)
                               ((eq status :failed) :unhealthy)
                               ((and (eq status :degraded)
                                     (eq reported-health :healthy))
                                :degraded)
                               (t reported-health))))
                      (append
                       (list :id (plugin-id plugin)
                             :status status
                             :health health
                             :waiting-reasons waiting-reasons
                             :degraded-reasons degraded-reasons
                             :service-providers service-providers)
                       (when failure-text
                         (list :error failure-text))))
                  (error (condition)
                    (append
                     (list :id (plugin-id plugin)
                           :status status
                           :health :unhealthy
                           :error (or failure-text
                                      (princ-to-string condition))
                           :waiting-reasons waiting-reasons
                           :degraded-reasons degraded-reasons
                           :service-providers service-providers))))))
            plugins)))
    (list :ok (every (lambda (entry) (eq (getf entry :health) :healthy)) entries)
          :waiting-plugins
          (loop for entry in entries
                when (eq (getf entry :status) :waiting)
                  collect (getf entry :id))
          :degraded-plugins
          (loop for entry in entries
                when (or (eq (getf entry :status) :degraded)
                         (and (not (eq (getf entry :status) :waiting))
                              (eq (getf entry :health) :degraded)))
                  collect (getf entry :id))
          :issues (%kernel-health-issues entries)
          :plugins entries)))

(defun kernel-upgrade-plugin (kernel plugin-id new-plugin &key from-version)
  "Upgrade PLUGIN-ID to NEW-PLUGIN transactionally and return NEW-PLUGIN.

The new plugin version must be strictly greater than FROM-VERSION (or the
current plugin version). PLUGIN-UPGRADE (which defaults to PLUGIN-MIGRATE) runs
before transactional replacement; migration failures leave the old plugin
untouched."
  (check-type kernel kernel)
  (check-type new-plugin plugin)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-upgrade-plugin)
  (let* ((old-plugin (%require-plugin kernel plugin-id))
         (effective-from (or from-version (plugin-version old-plugin)))
         (to-version (plugin-version new-plugin)))
    (unless (eq (plugin-id new-plugin) plugin-id)
      (error 'plugin-id-mismatch :plugin new-plugin :expected-id plugin-id))
    (%ensure-plugin-status new-plugin '(:new) 'kernel-upgrade-plugin)
    (unless (> (compare-versions to-version effective-from) 0)
      (error 'plugin-upgrade-error
             :plugin new-plugin
             :from-version effective-from :to-version to-version
             :reason "Upgrade target version must be greater than the current version."))
    (%ensure-plugin-runtime-compatible new-plugin)
    (%ensure-required-dependencies-registered kernel new-plugin)
    (%check-version-requirements kernel new-plugin)
    (handler-case
        (plugin-upgrade-instance new-plugin effective-from (kernel-context kernel))
      (error (condition)
        (error 'plugin-upgrade-error
               :plugin new-plugin
               :from-version effective-from :to-version to-version
               :reason (format nil "Upgrade/migration failed: ~A" condition))))
    (let ((result (kernel-replace-plugin kernel plugin-id new-plugin)))
      (%emit-event kernel :upgraded result)
      result)))

(defun kernel-stop-plugin (kernel plugin-id)
  "Stop a single active or waiting plugin in a running kernel.

The plugin remains registered with status :STOPPED and can later be started
again with KERNEL-START-PLUGIN or removed with KERNEL-UNLOAD-PLUGIN. Stopping
is rejected with PLUGIN-HAS-DEPENDENTS when another active plugin uses
:depends-on. Active required-service consumers are stopped first and moved to
:WAITING when their service disappears. Return the plugin on success."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:running) 'kernel-stop-plugin)
  (let ((plugin (%require-plugin kernel plugin-id)))
    (%ensure-plugin-status plugin '(:initialized :started :degraded :waiting)
                           'kernel-stop-plugin)
    (%ensure-no-dependents kernel plugin :started-only t)
    (if (eq (plugin-status plugin) :waiting)
        (progn
          (%with-service-reconcile-deferred (kernel)
            (setf (plugin-status plugin) :stopped)
            (%emit-event kernel :stopped plugin)
            (setf (%kernel-start-order kernel)
                  (remove plugin (%kernel-start-order kernel) :test #'eq))
            plugin))
        (%with-service-reconcile-deferred (kernel)
          (let ((stop-info (%call-plugin-stop-with-service-dependents kernel plugin)))
            (%finalize-service-dependent-stops kernel plugin stop-info)
            plugin)))))

(defun kernel-unload-plugin (kernel plugin-id)
  "Stop (when active) and remove a plugin from KERNEL, returning the plugin.

The plugin's final status is :UNREGISTERED and it can no longer be registered
in another kernel. Unloading is rejected with PLUGIN-HAS-DEPENDENTS when any
other registered plugin requires this plugin. Active required-service consumers
are stopped and moved to :WAITING when their provider is unloaded. Plugin
contributions/effects are disposed after a successful stop; if stopping fails,
the context snapshot is restored and the plugin remains registered in its
previous active status."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-unload-plugin)
  (let* ((plugin (%require-plugin kernel plugin-id))
         (context (kernel-context kernel))
         (transaction (%begin-plugin-transaction kernel :unload plugin-id :plugin plugin))
         (snapshot (%snapshot-context context))
         (was-active-p (%plugin-active-status-p (plugin-status plugin))))
    (%ensure-no-dependents kernel plugin)
    (%with-service-reconcile-deferred (kernel)
      (let ((stop-info nil))
        (when was-active-p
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
        (let ((disposal-errors
                (if was-active-p
                    nil
                    (%dispose-plugin-scope kernel plugin-id))))
          (setf (%kernel-plugins kernel)
                (remove plugin (%kernel-plugins kernel) :test #'eq))
          (setf (%kernel-start-order kernel)
                (remove plugin (%kernel-start-order kernel) :test #'eq))
          (remhash plugin-id (%kernel-service-handles kernel))
          (setf (plugin-status plugin) :unregistered)
          (%emit-event kernel :unregistered plugin)
          (when stop-info
            (%finalize-service-dependent-stops kernel plugin stop-info))
          (when disposal-errors
            (diagnostics-emit context :error
                              (format nil "Plugin ~S scope disposal reported ~D error~:P."
                                      plugin-id (length disposal-errors))
                              :data (list :plugin-id plugin-id :errors disposal-errors)))
          (%finish-plugin-transaction transaction
                                      (if disposal-errors :committed-with-errors :committed)
                                      :rollback-errors disposal-errors)
          plugin)))))

(defun %restart-replaced-service-consumers (kernel consumers replacement-id)
  "Restart stopped CONSUMERS against the replacement provider in start order.

Each consumer's required services are validated immediately before its start so
transitive consumers can see services restored by earlier consumers."
  (dolist (consumer (reverse consumers))
    (when (eq (plugin-status consumer) :stopped)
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
        (%call-plugin-initialize kernel consumer)
        (%call-plugin-start kernel consumer))))
  nil)

(defun %restore-replacement-start-order (kernel original-start-order)
  (setf (%kernel-start-order kernel)
        (remove-if-not (lambda (plugin)
                         (%plugin-active-status-p (plugin-status plugin)))
                       original-start-order)))

(defun %stop-replacement-service-consumers (kernel consumers)
  (let ((errors '()))
    (dolist (consumer consumers)
      (when (%plugin-active-status-p (plugin-status consumer))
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
  "Restore OLD-PLUGIN and STOPPED-CONSUMERS after a failed replacement.

Any consumers already restarted against the failed replacement are stopped
before the old provider and original consumers are restored. Return rollback
errors."
  (let ((errors
          (append (%stop-replacement-service-consumers
                   kernel stopped-consumers)
                  nil)))
    (%restore-context context snapshot)
    (setf (%kernel-plugins kernel) original-plugins)
    (setf (plugin-status old-plugin) :registered)
    (handler-case
        (progn
          (%with-service-reconcile-suppressed (kernel)
            (%call-plugin-initialize kernel old-plugin)
            (%call-plugin-start kernel old-plugin))
          (dolist (consumer (reverse stopped-consumers))
            (unless (eq (plugin-status consumer) :started)
              (setf (plugin-status consumer) :registered))
            (%with-service-reconcile-suppressed (kernel)
              (%call-plugin-initialize kernel consumer)
              (%call-plugin-start kernel consumer)))
          (%restore-replacement-start-order kernel original-start-order)
          (nreverse errors))
      (error (condition)
        (%restore-context context snapshot)
        (%restore-replacement-start-order kernel original-start-order)
        (nreverse (cons condition errors))))))

(defun kernel-replace-plugin (kernel plugin-id new-plugin)
  "Transactionally replace PLUGIN-ID with NEW-PLUGIN and return NEW-PLUGIN.

Validation happens before any mutation. For an active plugin in a running
kernel the old plugin is stopped and its contributions disposed, then the new
plugin is registered and started. If starting the new plugin fails, the new
plugin's contributions/context are rolled back, the old plugin is reinitialized
and restarted, the old context snapshot is restored, and PLUGIN-REPLACE-ERROR
is signaled with the new failure as cause. The old plugin ends :UNREGISTERED on
commit; on rollback it is restored to :STARTED (or :FAILED if rollback restart
fails). Transaction records are available through KERNEL-TRANSACTIONS."
  (check-type kernel kernel)
  (check-type new-plugin plugin)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-replace-plugin)
  (let ((old-plugin (%require-plugin kernel plugin-id)))
    (unless (eq (plugin-id new-plugin) plugin-id)
      (error 'plugin-id-mismatch
             :plugin new-plugin
             :expected-id plugin-id))
    (%ensure-plugin-status new-plugin '(:new) 'kernel-replace-plugin)
    (%ensure-no-dependents kernel old-plugin)
    (%ensure-no-service-provider-conflicts kernel)
    (%ensure-no-service-cycles kernel)
    (%ensure-required-dependencies-registered kernel new-plugin)
    (%check-version-requirements kernel new-plugin)
    (%with-service-reconcile-deferred (kernel)
      (let* ((context (kernel-context kernel))
             (was-active-p (%plugin-active-status-p (plugin-status old-plugin)))
             (transaction (%begin-plugin-transaction kernel :replace plugin-id
                                                     :plugin old-plugin
                                                     :new-plugin new-plugin)))
        (if (not (and was-active-p (eq (kernel-state kernel) :running)))
            (%replace-inactive-plugin kernel plugin-id old-plugin new-plugin
                                      context transaction)
            (progn
              (%ensure-required-dependencies-started kernel new-plugin)
              (%replace-active-plugin kernel plugin-id old-plugin new-plugin
                                      context transaction)))))))

(defun %replace-inactive-plugin (kernel plugin-id old-plugin new-plugin
                                context transaction)
  (let ((snapshot (%snapshot-context context))
        (original-plugins (%kernel-plugins kernel))
        (original-start-order (%kernel-start-order kernel))
        (old-status (plugin-status old-plugin)))
    (%dispose-plugin-scope kernel plugin-id)
    (setf (%kernel-plugins kernel)
          (remove old-plugin (%kernel-plugins kernel) :test #'eq))
    (setf (%kernel-start-order kernel)
          (remove old-plugin (%kernel-start-order kernel) :test #'eq))
    (setf (plugin-status old-plugin) :unregistered)
    (%emit-event kernel :unregistered old-plugin)
    (handler-case
        (progn
          (kernel-register-plugin kernel new-plugin)
          (%finish-plugin-transaction transaction :committed)
          new-plugin)
      (error (condition)
        (setf (%kernel-plugins kernel) original-plugins
              (%kernel-start-order kernel) original-start-order
              (plugin-status old-plugin) old-status)
        (%restore-context context snapshot)
        (%finish-plugin-transaction transaction :rolled-back :condition condition)
        (diagnostics-emit context :error
                          (format nil "Plugin ~S replacement failed and was rolled back: ~A"
                                  plugin-id condition)
                          :data (list :plugin-id plugin-id :condition condition))
        (error 'plugin-replace-error
               :operation :replace
               :plugin-id plugin-id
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
                     (plugin-service-contracts old-plugin))
                    (%plugin-provided-service-ids
                     (plugin-service-contracts new-plugin)))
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
    (setf (plugin-status old-plugin) :unregistered)
    (%emit-event kernel :unregistered old-plugin)
    (handler-case
        (progn
          (kernel-register-plugin kernel new-plugin)
          (kernel-start-plugin kernel plugin-id)
          (%restart-replaced-service-consumers kernel stopped-consumers
                                               plugin-id)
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
        (setf (plugin-status new-plugin) :failed)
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
