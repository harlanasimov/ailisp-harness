(in-package #:lisp-harness.kernel)

(defclass <kernel> ()
  ((context :initarg :context
            :reader kernel-context)
   (plugins :initform '()
             :accessor %kernel-plugins)
   (start-order :initform '()
                 :accessor %kernel-start-order)
   (state :initform :created
          :accessor kernel-state))
  (:documentation "Minimal plugin kernel owning a plugin registry, a context, and a lifecycle."))

(defun make-kernel (&key context)
  "Create and return a kernel in state :CREATED.

If CONTEXT is NIL a fresh context is created; otherwise CONTEXT is used as the
kernel's dependency-injection container."
  (check-type context (or null <context>))
  (make-instance '<kernel> :context (or context (make-context))))

(defun kernel-running-p (kernel)
  "Return true when KERNEL is in state :RUNNING."
  (check-type kernel <kernel>)
  (eq (kernel-state kernel) :running))

(defun kernel-plugins (kernel)
  "Return the plugins registered in KERNEL in registration order."
  (check-type kernel <kernel>)
  (copy-list (%kernel-plugins kernel)))

(defun kernel-find-plugin (kernel plugin-id)
  "Return the plugin registered in KERNEL with id PLUGIN-ID, or NIL."
  (check-type kernel <kernel>)
  (find plugin-id (%kernel-plugins kernel)
        :key #'plugin-id
        :test #'eq))

(defun %ensure-kernel-state (kernel allowed-states operation)
  (unless (member (kernel-state kernel) allowed-states)
    (error 'invalid-kernel-state
           :kernel kernel
           :operation operation
           :state (kernel-state kernel))))

(defun %ensure-plugin-status (plugin expected-statuses operation)
  (unless (member (plugin-status plugin) expected-statuses)
    (error 'invalid-plugin-status
           :plugin plugin
           :status (plugin-status plugin)
           :operation operation
           :expected expected-statuses)))

(defun kernel-register-plugin (kernel plugin)
  "Register PLUGIN with KERNEL and return PLUGIN.

Registration requires KERNEL in state :CREATED and PLUGIN in status :NEW."
  (check-type kernel <kernel>)
  (check-type plugin <plugin>)
  (%ensure-kernel-state kernel '(:created) 'kernel-register-plugin)
  (%ensure-plugin-status plugin '(:new) 'kernel-register-plugin)
  (when (kernel-find-plugin kernel (plugin-id plugin))
    (error 'duplicate-plugin :plugin-id (plugin-id plugin)))
  (setf (plugin-status plugin) :registered)
  (setf (%kernel-plugins kernel)
        (append (%kernel-plugins kernel) (list plugin)))
  plugin)

(defun %resolve-start-order (kernel)
  "Return KERNEL's plugins ordered so dependencies start before dependents.

Ties are broken by registration order. Signals PLUGIN-DEPENDENCY-ERROR for
missing dependencies and PLUGIN-DEPENDENCY-CYCLE when a cycle exists."
  (let ((plugins (%kernel-plugins kernel))
        (resolved '())
        (ordered '()))
    (dolist (plugin plugins)
      (dolist (dependency (plugin-depends-on plugin))
        (unless (kernel-find-plugin kernel dependency)
          (error 'plugin-dependency-error
                 :plugin plugin
                 :dependency dependency))))
    (loop
      (let ((ready (find-if (lambda (plugin)
                              (and (not (member plugin resolved :test #'eq))
                                   (every (lambda (dependency)
                                            (member dependency resolved
                                                    :key #'plugin-id
                                                    :test #'eq))
                                          (plugin-depends-on plugin))))
                            plugins)))
        (unless ready
          (return))
        (push ready resolved)
        (push ready ordered)))
    (unless (= (length ordered) (length plugins))
      (let ((unresolved (remove-if (lambda (plugin)
                                     (member plugin resolved :test #'eq))
                                   plugins)))
        (error 'plugin-dependency-cycle
               :plugin (first unresolved)
               :plugin-ids (mapcar #'plugin-id unresolved))))
    (nreverse ordered)))

(defun %call-plugin-initialize (plugin context)
  (%ensure-plugin-status plugin '(:registered) 'plugin-initialize)
  (handler-case
      (progn
        (plugin-initialize plugin context)
        (setf (plugin-status plugin) :initialized)
        plugin)
    (error (condition)
      (setf (plugin-status plugin) :failed)
      (error condition))))

(defun %call-plugin-start (plugin context)
  (%ensure-plugin-status plugin '(:initialized) 'plugin-start)
  (handler-case
      (progn
        (plugin-start plugin context)
        (setf (plugin-status plugin) :started)
        plugin)
    (error (condition)
      (setf (plugin-status plugin) :failed)
      (error condition))))

(defun %call-plugin-stop (plugin context)
  (%ensure-plugin-status plugin '(:initialized :started) 'plugin-stop)
  (plugin-stop plugin context)
  (setf (plugin-status plugin) :stopped)
  plugin)

(defun %stop-plugins (kernel plugins)
  "Attempt to stop PLUGINS in the given order and return all errors as a list."
  (let ((context (kernel-context kernel))
        (errors '()))
    (dolist (plugin plugins)
      (handler-case
          (%call-plugin-stop plugin context)
        (error (condition)
          (push condition errors))))
    (nreverse errors)))

(defun %rollback-started-plugins (kernel plugins)
  "Best-effort stop of initialized or started PLUGINS in reverse start order.

PLUGINS must be ordered newest-first. Return the list of stop errors."
  (let ((context (kernel-context kernel))
        (errors '()))
    (dolist (plugin plugins)
      (when (member (plugin-status plugin) '(:initialized :started))
        (handler-case
            (%call-plugin-stop plugin context)
          (error (condition)
            (push condition errors)))))
    (nreverse errors)))

(defun kernel-start (kernel)
  "Initialize and start all registered plugins in dependency order.

Return KERNEL on success. If any plugin fails to initialize or start, stop all
plugins that were initialized during this call (best effort) and put KERNEL
into state :STOPPED before re-signaling the original condition."
  (check-type kernel <kernel>)
  (%ensure-kernel-state kernel '(:created) 'kernel-start)
  (let ((order (%resolve-start-order kernel))
        (context (kernel-context kernel))
        (attempted '()))
    (handler-case
        (progn
          (dolist (plugin order)
            (push plugin attempted)
            (%call-plugin-initialize plugin context)
            (%call-plugin-start plugin context))
          (setf (%kernel-start-order kernel) order)
          (setf (kernel-state kernel) :running)
          kernel)
      (error (condition)
        (setf (%kernel-start-order kernel) '())
        (%rollback-started-plugins kernel attempted)
        (setf (kernel-state kernel) :stopped)
        (error condition)))))

(defun kernel-stop (kernel)
  "Stop all plugins started by KERNEL in reverse start order.

Return KERNEL on success. If any plugin fails to stop, the remaining plugins
are still stopped, KERNEL is put into state :STOPPED, and KERNEL-STOP-ERROR is
signaled with the collected conditions."
  (check-type kernel <kernel>)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-stop)
  (let ((errors (%stop-plugins kernel (reverse (%kernel-start-order kernel)))))
    (setf (kernel-state kernel) :stopped)
    (when errors
      (error 'kernel-stop-error :errors errors))
    kernel))
