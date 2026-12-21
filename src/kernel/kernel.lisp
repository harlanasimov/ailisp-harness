(in-package #:lisp-harness.kernel)

(defclass <kernel> ()
  ((context :initarg :context
            :reader kernel-context)
   (observers :initarg :observers
              :initform '()
              :accessor %kernel-observers)
   (observer-errors :initform '()
                    :accessor %kernel-observer-errors)
   (plugins :initform '()
             :accessor %kernel-plugins)
   (start-order :initform '()
                 :accessor %kernel-start-order)
   (state :initform :created
          :accessor kernel-state))
  (:documentation "Plugin kernel owning a registry, context, observers, and lifecycle."))

(defun make-kernel (&key context observers)
  "Create and return a kernel in state :CREATED.

If CONTEXT is NIL a fresh context is created; otherwise CONTEXT is used as the
kernel's dependency-injection container. OBSERVERS is an optional list of
lifecycle observers invoked in order."
  (check-type context (or null <context>))
  (check-type observers list)
  (make-instance '<kernel>
                 :context (or context (make-context))
                 :observers (copy-list observers)))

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

(defun kernel-observers (kernel)
  "Return a copy of KERNEL's lifecycle observers in invocation order."
  (check-type kernel <kernel>)
  (copy-list (%kernel-observers kernel)))

(defun kernel-add-observer (kernel observer)
  "Append OBSERVER to KERNEL's observer list and return OBSERVER."
  (check-type kernel <kernel>)
  (setf (%kernel-observers kernel)
        (append (%kernel-observers kernel) (list observer)))
  observer)

(defun kernel-remove-observer (kernel observer)
  "Remove all occurrences of OBSERVER from KERNEL.

Return true when at least one observer was removed, NIL otherwise."
  (check-type kernel <kernel>)
  (let ((before (%kernel-observers kernel)))
    (setf (%kernel-observers kernel)
          (remove observer before :test #'eq))
    (/= (length before) (length (%kernel-observers kernel)))))

(defun kernel-observer-errors (kernel)
  "Return observer failures recorded by KERNEL as (OBSERVER . CONDITION) pairs.

Pairs are returned in chronological order."
  (check-type kernel <kernel>)
  (copy-list (%kernel-observer-errors kernel)))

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

(defun %require-plugin (kernel plugin-id)
  (or (kernel-find-plugin kernel plugin-id)
      (error 'unknown-plugin :plugin-id plugin-id)))

(defun %emit-event (kernel type plugin &key condition)
  "Emit a lifecycle EVENT to observers and diagnostics for KERNEL.

Observer errors are isolated, recorded in KERNEL, and reported through
diagnostics; they never interrupt kernel lifecycle operations."
  (let* ((plugin-id (plugin-id plugin))
         (event (make-instance '<lifecycle-event>
                               :type type
                               :kernel kernel
                               :plugin plugin
                               :plugin-id plugin-id
                               :condition condition)))
    (dolist (observer (copy-list (%kernel-observers kernel)))
      (handler-case
          (observe-lifecycle-event observer event)
        (error (observer-error)
          (setf (%kernel-observer-errors kernel)
                (append (%kernel-observer-errors kernel)
                        (list (cons observer observer-error))))
          (diagnostics-emit (kernel-context kernel)
                            :warn
                            (format nil "Lifecycle observer ~S failed: ~A"
                                    observer observer-error)
                            :data (list :event-type type
                                        :plugin-id plugin-id
                                        :condition observer-error)))))
    (diagnostics-emit (kernel-context kernel)
                      (if (eq type :failed) :error :info)
                      (format nil "Plugin ~S lifecycle event ~S." plugin-id type)
                      :data (list :event-type type
                                  :plugin-id plugin-id
                                  :condition condition))
    event))

(defun kernel-register-plugin (kernel plugin)
  "Register PLUGIN with KERNEL and return PLUGIN.

Registration requires KERNEL in state :CREATED or :RUNNING and PLUGIN in
status :NEW. A plugin registered in a running kernel stays :REGISTERED until
started explicitly with KERNEL-START-PLUGIN."
  (check-type kernel <kernel>)
  (check-type plugin <plugin>)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-register-plugin)
  (%ensure-plugin-status plugin '(:new) 'kernel-register-plugin)
  (when (kernel-find-plugin kernel (plugin-id plugin))
    (error 'duplicate-plugin :plugin-id (plugin-id plugin)))
  (setf (plugin-status plugin) :registered)
  (setf (%kernel-plugins kernel)
        (append (%kernel-plugins kernel) (list plugin)))
  (%emit-event kernel :registered plugin)
  plugin)

(defun %missing-required-dependencies (kernel plugin)
  (remove-if (lambda (dependency)
               (kernel-find-plugin kernel dependency))
             (plugin-depends-on plugin)))

(defun %ensure-required-dependencies-registered (kernel plugin)
  (let ((missing (%missing-required-dependencies kernel plugin)))
    (when missing
      (error 'plugin-dependency-error
             :plugin plugin
             :dependency (first missing)
             :dependencies missing))))

(defun %registered-optional-dependencies (kernel plugin)
  (remove-if-not (lambda (dependency)
                   (kernel-find-plugin kernel dependency))
                 (plugin-optional-dependencies plugin)))

(defun %check-version-requirements (kernel plugin)
  (dolist (requirement (plugin-version-requirements plugin))
    (let* ((dependency-id (getf requirement :id))
           (dependency (kernel-find-plugin kernel dependency-id)))
      (when dependency
        (let ((actual-version (plugin-version dependency)))
          (unless (%version-satisfies-p actual-version requirement)
            (error 'plugin-version-mismatch
                   :plugin plugin
                   :dependency dependency-id
                   :actual-version actual-version
                   :min-version (getf requirement :min-version)
                   :max-version (getf requirement :max-version))))))))

(defun %started-p (plugin)
  (eq (plugin-status plugin) :started))

(defun %ensure-required-dependencies-started (kernel plugin)
  (let ((unstarted
          (remove-if (lambda (dependency-id)
                       (let ((dependency (kernel-find-plugin kernel dependency-id)))
                         (and dependency (%started-p dependency))))
                     (plugin-depends-on plugin))))
    (when unstarted
      (error 'plugin-dependency-not-started
             :plugin plugin
             :dependencies unstarted))))

(defun %resolve-start-order (kernel)
  "Return KERNEL's plugins ordered so dependencies start before dependents.

Required dependencies must be registered and satisfy version requirements.
Registered optional dependencies participate in ordering. Ties are broken by
registration order. Signals PLUGIN-DEPENDENCY-ERROR,
PLUGIN-VERSION-MISMATCH, or PLUGIN-DEPENDENCY-CYCLE before any lifecycle
method runs."
  (let ((plugins (%kernel-plugins kernel))
        (resolved '())
        (ordered '()))
    (dolist (plugin plugins)
      (%ensure-required-dependencies-registered kernel plugin)
      (%check-version-requirements kernel plugin))
    (loop
      (let ((ready (find-if (lambda (plugin)
                              (and (not (member plugin resolved :test #'eq))
                                   (every (lambda (dependency)
                                            (member dependency resolved
                                                    :key #'plugin-id
                                                    :test #'eq))
                                          (append (plugin-depends-on plugin)
                                                  (%registered-optional-dependencies kernel plugin)))))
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

(defun %call-plugin-initialize (kernel plugin)
  (%ensure-plugin-status plugin '(:registered :stopped) 'plugin-initialize)
  (handler-case
      (plugin-initialize plugin (kernel-context kernel))
    (error (condition)
      (setf (plugin-status plugin) :failed)
      (%emit-event kernel :failed plugin :condition condition)
      (error condition)))
  (setf (plugin-status plugin) :initialized)
  (%emit-event kernel :initialized plugin)
  plugin)

(defun %call-plugin-start (kernel plugin)
  (%ensure-plugin-status plugin '(:initialized) 'plugin-start)
  (handler-case
      (plugin-start plugin (kernel-context kernel))
    (error (condition)
      (setf (plugin-status plugin) :failed)
      (%emit-event kernel :failed plugin :condition condition)
      (error condition)))
  (setf (plugin-status plugin) :started)
  (%emit-event kernel :started plugin)
  plugin)

(defun %call-plugin-stop (kernel plugin)
  (%ensure-plugin-status plugin '(:initialized :started) 'plugin-stop)
  (handler-case
      (plugin-stop plugin (kernel-context kernel))
    (error (condition)
      (%emit-event kernel :failed plugin :condition condition)
      (error condition)))
  (setf (plugin-status plugin) :stopped)
  (%emit-event kernel :stopped plugin)
  plugin)

(defun %stop-plugins (kernel plugins)
  "Attempt to stop PLUGINS in the given order and return all errors as a list."
  (let ((errors '()))
    (dolist (plugin plugins)
      (handler-case
          (%call-plugin-stop kernel plugin)
        (error (condition)
          (push condition errors))))
    (nreverse errors)))

(defun %rollback-started-plugins (kernel plugins)
  "Best-effort stop of initialized or started PLUGINS in reverse start order.

PLUGINS must be ordered newest-first. Return the list of stop errors."
  (let ((errors '()))
    (dolist (plugin plugins)
      (when (member (plugin-status plugin) '(:initialized :started))
        (handler-case
            (%call-plugin-stop kernel plugin)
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
            (%call-plugin-initialize kernel plugin)
            (%call-plugin-start kernel plugin))
          (setf (%kernel-start-order kernel) order)
          (setf (kernel-state kernel) :running)
          (diagnostics-emit context
                            :info
                            (format nil "Kernel started with ~D plugin~:P."
                                    (length order))
                            :data (list :plugin-ids (mapcar #'plugin-id order)))
          kernel)
      (error (condition)
        (setf (%kernel-start-order kernel) '())
        (%rollback-started-plugins kernel attempted)
        (setf (kernel-state kernel) :stopped)
        (diagnostics-emit context
                          :error
                          (format nil "Kernel start failed and was rolled back: ~A"
                                  condition)
                          :data (list :condition condition))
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
    (if errors
        (progn
          (diagnostics-emit (kernel-context kernel)
                            :error
                            (format nil "Kernel stopped with ~D plugin stop error~:P."
                                    (length errors))
                            :data (list :errors errors))
          (error 'kernel-stop-error :errors errors))
        (progn
          (diagnostics-emit (kernel-context kernel) :info "Kernel stopped.")
          kernel))))
