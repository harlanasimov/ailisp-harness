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
other registered plugin requires this plugin. If stopping an active plugin
fails, the plugin remains registered in its previous status."
  (check-type kernel <kernel>)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-unload-plugin)
  (let ((plugin (%require-plugin kernel plugin-id)))
    (%ensure-no-dependents kernel plugin)
    (when (member (plugin-status plugin) '(:initialized :started))
      (%call-plugin-stop kernel plugin))
    (setf (%kernel-plugins kernel)
          (remove plugin (%kernel-plugins kernel) :test #'eq))
    (setf (%kernel-start-order kernel)
          (remove plugin (%kernel-start-order kernel) :test #'eq))
    (setf (plugin-status plugin) :unregistered)
    (%emit-event kernel :unregistered plugin)
    plugin))

(defun kernel-replace-plugin (kernel plugin-id new-plugin)
  "Replace the registered plugin PLUGIN-ID with NEW-PLUGIN and return NEW-PLUGIN.

NEW-PLUGIN must be fresh (status :NEW) and have the same plugin id. The old
plugin must not have registered dependents. If the old plugin was active in a
running kernel, it is stopped and the new plugin is initialized and started;
otherwise the new plugin stays :REGISTERED. The old plugin ends in status
:UNREGISTERED. If starting NEW-PLUGIN fails, the error is re-signaled and
NEW-PLUGIN remains registered in status :FAILED."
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
    (let ((was-active-p (member (plugin-status old-plugin) '(:initialized :started))))
      (when was-active-p
        (%call-plugin-stop kernel old-plugin))
      (setf (%kernel-plugins kernel)
            (remove old-plugin (%kernel-plugins kernel) :test #'eq))
      (setf (%kernel-start-order kernel)
            (remove old-plugin (%kernel-start-order kernel) :test #'eq))
      (setf (plugin-status old-plugin) :unregistered)
      (%emit-event kernel :unregistered old-plugin)
      (kernel-register-plugin kernel new-plugin)
      (when (and (eq (kernel-state kernel) :running) was-active-p)
        (kernel-start-plugin kernel plugin-id))
      new-plugin)))
