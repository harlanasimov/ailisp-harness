(in-package #:lisp-harness.kernel)

(defun %dependent-plugin-ids (kernel plugin-id &key started-only)
  (let ((dependents '()))
    (dolist (plugin (%kernel-plugins kernel))
      (unless (eq (plugin-id plugin) plugin-id)
        (when (and (member plugin-id (plugin-depends-on plugin) :test #'eq)
                   (or (not started-only)
                       (member (plugin-status plugin) '(:initialized :started))))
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
  "Initialize and start a single registered plugin in a running kernel.

A plugin in status :REGISTERED or :STOPPED is accepted; a previously stopped
plugin is initialized again before starting. Required dependencies must already
be started. Return the plugin on success. If initialize or start fails, remove
nothing and re-signal the plugin's condition."
  (check-type kernel <kernel>)
  (%ensure-kernel-state kernel '(:running) 'kernel-start-plugin)
  (let ((plugin (%require-plugin kernel plugin-id)))
    (%ensure-plugin-status plugin '(:registered :stopped) 'kernel-start-plugin)
    (%ensure-required-dependencies-registered kernel plugin)
    (%check-version-requirements kernel plugin)
    (%ensure-required-dependencies-started kernel plugin)
    (%call-plugin-initialize kernel plugin)
    (%call-plugin-start kernel plugin)
    (setf (%kernel-start-order kernel)
          (append (%kernel-start-order kernel) (list plugin)))
    plugin))

(defun kernel-stop-plugin (kernel plugin-id)
  "Stop a single initialized or started plugin in a running kernel.

The plugin remains registered with status :STOPPED and can later be started
again with KERNEL-START-PLUGIN or removed with KERNEL-UNLOAD-PLUGIN. Stopping
is rejected with PLUGIN-HAS-DEPENDENTS when another started or initialized
plugin requires this plugin. Return the plugin on success."
  (check-type kernel <kernel>)
  (%ensure-kernel-state kernel '(:running) 'kernel-stop-plugin)
  (let ((plugin (%require-plugin kernel plugin-id)))
    (%ensure-plugin-status plugin '(:initialized :started) 'kernel-stop-plugin)
    (%ensure-no-dependents kernel plugin :started-only t)
    (%call-plugin-stop kernel plugin)
    (setf (%kernel-start-order kernel)
          (remove plugin (%kernel-start-order kernel) :test #'eq))
    plugin))

(defun kernel-unload-plugin (kernel plugin-id)
  "Stop (when active) and remove a plugin from KERNEL, returning the plugin.

The plugin's final status is :UNREGISTERED and it can no longer be registered
in another kernel. Unloading is rejected with PLUGIN-HAS-DEPENDENTS when any
other registered plugin requires this plugin. Plugin contributions/effects are
disposed after a successful stop; if stopping fails, the context snapshot is
restored and the plugin remains registered in its previous active status."
  (check-type kernel <kernel>)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-unload-plugin)
  (let* ((plugin (%require-plugin kernel plugin-id))
         (context (kernel-context kernel))
         (transaction (%begin-plugin-transaction kernel :unload plugin-id :plugin plugin))
         (snapshot (%snapshot-context context))
         (was-active-p (member (plugin-status plugin) '(:initialized :started))))
    (%ensure-no-dependents kernel plugin)
    (when was-active-p
      (handler-case
          (%call-plugin-stop kernel plugin)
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
      (setf (plugin-status plugin) :unregistered)
      (%emit-event kernel :unregistered plugin)
      (when disposal-errors
        (diagnostics-emit context :error
                          (format nil "Plugin ~S scope disposal reported ~D error~:P."
                                  plugin-id (length disposal-errors))
                          :data (list :plugin-id plugin-id :errors disposal-errors)))
      (%finish-plugin-transaction transaction
                                  (if disposal-errors :committed-with-errors :committed)
                                  :rollback-errors disposal-errors)
      plugin)))

(defun %restart-old-plugin-after-replace (kernel old-plugin context snapshot
                                          original-plugins original-start-order)
  "Restore OLD-PLUGIN after a failed replacement. Return rollback errors."
  (%restore-context context snapshot)
  (setf (%kernel-plugins kernel) original-plugins)
  (setf (plugin-status old-plugin) :registered)
  (handler-case
      (progn
        (%call-plugin-initialize kernel old-plugin)
        (%call-plugin-start kernel old-plugin)
        (setf (%kernel-start-order kernel) original-start-order)
        nil)
    (error (condition)
      (%restore-context context snapshot)
      (setf (%kernel-start-order kernel)
            (remove old-plugin original-start-order :test #'eq))
      (list condition))))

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
  (check-type kernel <kernel>)
  (check-type new-plugin <plugin>)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-replace-plugin)
  (let ((old-plugin (%require-plugin kernel plugin-id)))
    (unless (eq (plugin-id new-plugin) plugin-id)
      (error 'plugin-id-mismatch
             :plugin new-plugin
             :expected-id plugin-id))
    (%ensure-plugin-status new-plugin '(:new) 'kernel-replace-plugin)
    (%ensure-no-dependents kernel old-plugin)
    (%ensure-required-dependencies-registered kernel new-plugin)
    (%check-version-requirements kernel new-plugin)
    (let* ((context (kernel-context kernel))
           (was-active-p (member (plugin-status old-plugin) '(:initialized :started)))
           (transaction (%begin-plugin-transaction kernel :replace plugin-id
                                                   :plugin old-plugin
                                                   :new-plugin new-plugin)))
      (if (not (and was-active-p (eq (kernel-state kernel) :running)))
          (%replace-inactive-plugin kernel plugin-id old-plugin new-plugin
                                    context transaction)
          (progn
            (%ensure-required-dependencies-started kernel new-plugin)
            (%replace-active-plugin kernel plugin-id old-plugin new-plugin
                                    context transaction))))))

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

(defun %replace-active-plugin (kernel plugin-id old-plugin new-plugin
                              context transaction)
  (let ((snapshot (%snapshot-context context))
        (original-plugins (%kernel-plugins kernel))
        (original-start-order (%kernel-start-order kernel)))
    (handler-case
        (%call-plugin-stop kernel old-plugin)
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
          (remove old-plugin (%kernel-start-order kernel) :test #'eq))
    (setf (plugin-status old-plugin) :unregistered)
    (%emit-event kernel :unregistered old-plugin)
    (handler-case
        (progn
          (kernel-register-plugin kernel new-plugin)
          (kernel-start-plugin kernel plugin-id)
          (%finish-plugin-transaction transaction :committed)
          (diagnostics-emit context :info
                            (format nil "Plugin ~S replaced transactionally." plugin-id)
                            :data (list :plugin-id plugin-id))
          new-plugin)
      (error (condition)
        (ignore-errors (%dispose-plugin-scope kernel plugin-id))
        (setf (%kernel-plugins kernel)
              (remove new-plugin (%kernel-plugins kernel) :test #'eq))
        (setf (%kernel-start-order kernel)
              (remove new-plugin (%kernel-start-order kernel) :test #'eq))
        (let ((rollback-errors
                (%restart-old-plugin-after-replace
                 kernel old-plugin context snapshot
                 original-plugins original-start-order)))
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
