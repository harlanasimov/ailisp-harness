(in-package #:ailh-kernel)

(defparameter +default-shutdown-timeout+ 30.0
  "Default bounded timeout in seconds for Kernel and plugin shutdown operations.")

(defclass kernel ()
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
          :accessor kernel-state)
   (scope :initarg :scope
          :reader %kernel-root-scope)
   (service-registry :initarg :service-registry
                     :reader kernel-service-registry)
   (event-bus :initarg :event-bus
              :reader kernel-event-bus)
   (event-contract-registry :initarg :event-contract-registry
                            :reader kernel-event-contract-registry)
   (plugin-scopes :initform (make-hash-table :test #'eq)
                  :reader %kernel-plugin-scopes)
   (config :initarg :config
           :reader kernel-config)
   (transactions :initform '()
                 :accessor %kernel-transactions)
   (service-reconcile-depth :initform 0
                            :accessor %kernel-service-reconcile-depth)
   (service-reconcile-pending-p :initform nil
                                :accessor %kernel-service-reconcile-pending-p)
   (service-reconcile-active-p :initform nil
                               :accessor %kernel-service-reconcile-active-p)
   (optional-degraded-plugins :initform (make-hash-table :test #'eq)
                              :reader %kernel-optional-degraded-plugins)
   (protected-services :initform (make-hash-table :test #'eq)
                       :reader %kernel-protected-services)
   (service-handles :initform (make-hash-table :test #'eq)
                    :reader %kernel-service-handles)
   (fiber-supervisor :initarg :fiber-supervisor
                     :reader kernel-fiber-supervisor)
   (effect-pipeline :initarg :effect-pipeline
                    :reader kernel-effect-pipeline)
   (governance-authorizer :initarg :authorize
                          :initform nil
                          :reader kernel-governance-authorizer)
   (on-failure :initarg :on-failure
               :initform nil
               :reader kernel-on-failure)
   (failures :initform '()
             :accessor %kernel-failures)
   (operation-lock :initform (make-lock :name "kernel-operations")
                   :reader %kernel-operation-lock)
   (plugin-manager :initarg :plugin-manager
                   :accessor kernel-plugin-manager))
  (:documentation "Plugin kernel owning a registry, context, observers, and lifecycle."))

(defun make-kernel (&key context observers config event-contract-registry
                          (authorize nil) (on-failure nil))
  "Create and return a kernel in state :CREATED.

If CONTEXT is NIL a fresh context is created; otherwise CONTEXT is used as the
kernel's dependency-injection container. When CONTEXT is already bound to a
service registry, the kernel adopts that registry as its authoritative service
source instead of replacing the binding. OBSERVERS is an optional list of
lifecycle observers invoked in order. CONFIG is NIL or an object implementing
the minimal kernel configuration protocol (KERNEL-CONFIGURATION-P); schema,
layer, and effective configuration resolution belong to AILH-CONFIG and are
provided by the composition root. AUTHORIZE is an optional governance hook
predicate receiving a request plist and defaulting to allow-all. ON-FAILURE is
an optional host callback invoked with a report plist when a fatal Kernel
inconsistency is recorded; the host remains responsible for Runtime shutdown."
  (check-type context (or null context))
  (check-type observers list)
  (check-type authorize (or null function))
  (check-type on-failure (or null function))
  (unless (or (null config) (kernel-configuration-p config))
    (error 'invalid-kernel-configuration
           :configuration config
           :reason (format nil "Kernel :CONFIG must be NIL or implement KERNEL-CONFIGURATION-P, got ~S."
                           config)))
  (let* ((context (or context (make-context)))
         (bound-registry (context-service-registry context))
         (service-registry (or bound-registry (make-service-registry)))
         (contract-registry
           (or event-contract-registry
               (context-event-contract-registry context)
               (make-event-contract-registry :inherit-default-contracts t)))
         (kernel
           (make-instance 'kernel
                          :context context
                          :observers (copy-list observers)
                          :scope (make-scope :name :kernel
                                             :context context
                                             :service-registry service-registry
                                             :event-contract-registry contract-registry)
                          :service-registry service-registry
                          :event-contract-registry contract-registry
                          :event-bus (make-event-bus
                                      :contract-registry contract-registry)
                          :config config
                          :authorize authorize
                          :on-failure on-failure
                          :fiber-supervisor
                          (make-fiber-supervisor
                           :id (%next-object-id "kernel-fiber-supervisor"))
                          :effect-pipeline (make-effect-pipeline))))
    (unless (context-runtime-id context)
      (setf (context-runtime-id context) (%next-object-id "runtime")))
    (setf (context-active-scope context) (kernel-root-scope kernel))
    (context-bind-service-registry context service-registry)
    (context-bind-event-contract-registry context contract-registry)
    (setf (%service-registry-kernel service-registry) kernel)
    (setf (%effect-pipeline-kernel (kernel-effect-pipeline kernel)) kernel
          (%event-bus-kernel (kernel-event-bus kernel)) kernel)
    (setf (kernel-plugin-manager kernel)
          (make-plugin-manager :kernel kernel))
    (%service-registry-add-listener
     (kernel-service-registry kernel)
     (lambda (change)
       (%handle-service-registry-change kernel change)))
    kernel))

(defvar *held-kernel-operation-locks* nil
  "Dynamic list of (KERNEL) entries whose operation lock the current call chain holds.")

(defun %kernel-operation-lock-held-p (kernel)
  (member kernel *held-kernel-operation-locks* :test #'eq))

(defun %call-with-kernel-operation-lock (kernel function)
  (if (%kernel-operation-lock-held-p kernel)
      (funcall function)
      (with-lock ((%kernel-operation-lock kernel))
        (let ((*held-kernel-operation-locks*
                (cons kernel *held-kernel-operation-locks*)))
          (funcall function)))))

(defmacro %with-kernel-operation-lock ((kernel) &body body)
  (let ((kernel-var (gensym "KERNEL")))
    `(let ((,kernel-var ,kernel))
       (%call-with-kernel-operation-lock
        ,kernel-var (lambda () ,@body)))))

(declaim (ftype (function (t t &rest t) t) kernel-authorize))
(declaim (ftype (function (&rest t) t) kernel-failures
                kernel-clear-failures kernel-report-failure))

(defun kernel-root-scope (kernel)
  "Return KERNEL's root SCOPE."
  (check-type kernel kernel)
  (%kernel-root-scope kernel))

(defun kernel-scope (kernel)
  "Return KERNEL's root SCOPE."
  (check-type kernel kernel)
  (kernel-root-scope kernel))

(defun kernel-effective-config (kernel)
  "Return KERNEL's effective configuration plist from its configuration protocol view."
  (check-type kernel kernel)
  (copy-tree (getf (kernel-configuration-dump (kernel-config kernel)) :effective)))

(defun kernel-transactions (kernel)
  "Return KERNEL's transaction records in chronological order."
  (check-type kernel kernel)
  (copy-list (%kernel-transactions kernel)))

(defun kernel-running-p (kernel)
  "Return true when KERNEL is in state :RUNNING."
  (check-type kernel kernel)
  (eq (kernel-state kernel) :running))

(defun kernel-plugins (kernel)
  "Return the plugins registered in KERNEL in registration order."
  (check-type kernel kernel)
  (copy-list (%kernel-plugins kernel)))

(defun kernel-find-plugin (kernel plugin-id)
  "Return the plugin registered in KERNEL with id PLUGIN-ID, or NIL."
  (check-type kernel kernel)
  (find plugin-id (%kernel-plugins kernel)
        :key #'plugin-id
        :test #'eq))

(defun kernel-observers (kernel)
  "Return a copy of KERNEL's lifecycle observers in invocation order."
  (check-type kernel kernel)
  (copy-list (%kernel-observers kernel)))

(defun kernel-add-observer (kernel observer)
  "Append OBSERVER to KERNEL's observer list and return OBSERVER."
  (check-type kernel kernel)
  (setf (%kernel-observers kernel)
        (append (%kernel-observers kernel) (list observer)))
  observer)

(defun kernel-remove-observer (kernel observer)
  "Remove all occurrences of OBSERVER from KERNEL.

Return true when at least one observer was removed, NIL otherwise."
  (check-type kernel kernel)
  (let ((before (%kernel-observers kernel)))
    (setf (%kernel-observers kernel)
          (remove observer before :test #'eq))
    (/= (length before) (length (%kernel-observers kernel)))))

(defun kernel-observer-errors (kernel)
  "Return observer failures recorded by KERNEL as (OBSERVER . CONDITION) pairs.

Pairs are returned in chronological order."
  (check-type kernel kernel)
  (copy-list (%kernel-observer-errors kernel)))

(defun %ensure-kernel-state (kernel allowed-states operation)
  (unless (member (kernel-state kernel) allowed-states)
    (error 'invalid-kernel-state
           :kernel kernel
           :operation operation
           :state (kernel-state kernel))))

(defun %ensure-plugin-state (plugin expected-states operation)
  (unless (member (plugin-state plugin) expected-states :test #'eq)
    (error 'invalid-plugin-state-transition
           :plugin plugin
           :from-state (plugin-state plugin)
           :to-state (or (first expected-states) :unknown)
           :operation operation)))

(defun %require-plugin (kernel plugin-id)
  (or (kernel-find-plugin kernel plugin-id)
      (error 'unknown-plugin :plugin-id plugin-id)))

(defun %emit-event (kernel type plugin &key condition data)
  "Emit a lifecycle EVENT to observers and diagnostics for KERNEL.

Observer errors are isolated, recorded in KERNEL, and reported through
diagnostics; they never interrupt kernel lifecycle operations."
  (let* ((plugin-id (plugin-id plugin))
         (event (make-instance 'lifecycle-event
                               :type type
                               :kernel kernel
                               :plugin plugin
                               :plugin-id plugin-id
                               :condition condition
                               :data data)))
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
  "Register PLUGIN with KERNEL's plugin manager and return PLUGIN.

Registration requires PLUGIN in state :DISCOVERED and KERNEL in state
:CREATED or :RUNNING. A plugin registered in a running kernel stays
:REGISTERED until activated explicitly with the plugin manager."
  (check-type kernel kernel)
  (check-type plugin plugin)
  (%with-kernel-operation-lock (kernel)
    (plugin-manager-register (kernel-plugin-manager kernel) plugin))
  plugin)

(defun %missing-required-dependencies (kernel plugin)
  (remove-if (lambda (dependency)
               (kernel-find-plugin kernel dependency))
             (plugin-required-dependencies plugin)))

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
  (dolist (requirement (plugin-dependency-requirements plugin))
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

(defun %plugin-active-state-p (state)
  (member state '(:initialized :activated :deactivating)))

(defun %plugin-active-status-p (plugin)
  (%plugin-active-state-p (plugin-state plugin)))

(defun %started-p (plugin)
  (eq (plugin-state plugin) :activated))

(defun %ensure-required-dependencies-started (kernel plugin)
  (let ((unstarted
          (remove-if (lambda (dependency-id)
                       (let ((dependency (kernel-find-plugin kernel dependency-id)))
                         (and dependency (%started-p dependency))))
                     (plugin-required-dependencies plugin))))
    (when unstarted
      (error 'plugin-dependency-not-started
             :plugin plugin
             :dependencies unstarted))))

(defun %plugin-service-contract-version (contract)
  (or (getf contract :version)
      +default-service-injection-contract-version+))

(defun %service-provider-map (kernel)
  (let ((providers (make-hash-table :test #'eq)))
    (dolist (plugin (%kernel-plugins kernel))
      (dolist (contract (plugin-provided-services plugin))
        (when (and (%service-injection-proper-list-p contract)
                   (evenp (length contract)))
          (let ((id (getf contract :id)))
            (when (and id (symbolp id))
              (setf (gethash id providers)
                    (append (gethash id providers)
                            (list (cons plugin
                                        (%plugin-service-contract-version contract))))))))))
    providers))

(defun %ensure-no-service-provider-conflicts (kernel)
  (let ((providers (%service-provider-map kernel)))
    (dolist (service-id
             (sort (loop for key being the hash-keys of providers collect key)
                   #'string<
                   :key #'symbol-name))
      (let ((entries (gethash service-id providers)))
        (when (> (length entries) 1)
          (let ((duplicate (car (car (last entries)))))
            (error 'plugin-service-conflict
                   :plugin duplicate
                   :service-id service-id
                   :provider-ids (mapcar (lambda (entry) (plugin-id (car entry)))
                                         entries)
                   :reason (format nil "Service ~S is declared by multiple plugins."
                                   service-id))))))))

(defun %compatible-service-provider (provider-map entry)
  (let* ((service-id (getf entry :id))
         (required-version (%service-injection-contract-version entry))
         (providers (gethash service-id provider-map)))
    (when (= 1 (length providers))
      (let* ((provider-entry (first providers))
             (provider (car provider-entry))
             (available-version (cdr provider-entry)))
        (when (service-contract-version-compatible-p
               available-version required-version)
          provider)))))

(defun %plugin-service-provider-dependencies (plugin provider-map)
  (let ((injections (append (plugin-required-services plugin)
                            (plugin-optional-services plugin))))
    (remove-duplicates
     (loop for entry in injections
           for provider = (%compatible-service-provider provider-map entry)
           when (and provider (not (eq provider plugin)))
             collect (plugin-id provider))
     :test #'eq)))

(defun %plugin-missing-required-services (kernel plugin)
  (%missing-service-injections (kernel-service-registry kernel)
                               (plugin-required-services plugin)))

(defun %plugin-missing-optional-services (kernel plugin)
  (%missing-service-injections (kernel-service-registry kernel)
                               (plugin-optional-services plugin)))

(defun %plugin-blocking-dependencies (kernel plugin)
  (remove-if (lambda (dependency-id)
               (let ((dependency (kernel-find-plugin kernel dependency-id)))
                 (and dependency (%started-p dependency))))
             (plugin-required-dependencies plugin)))

(defun %plugin-waiting-data (kernel plugin)
  (let ((missing-services (%plugin-missing-required-services kernel plugin))
        (blocking-dependencies (%plugin-blocking-dependencies kernel plugin)))
    (when (or missing-services blocking-dependencies)
      (list :missing-required-services (copy-tree missing-services)
            :waiting-dependencies (copy-list blocking-dependencies)))))

(defun %resolve-start-order (kernel)
  "Return KERNEL's plugins ordered so dependencies start before dependents.

Required dependencies must be registered and satisfy version requirements.
Registered optional dependencies and compatible service providers participate
in ordering. Ties are broken by registration order."
  (let ((plugins (%kernel-plugins kernel))
        (provider-map (%service-provider-map kernel))
        (resolved '())
        (ordered '()))
    (%ensure-no-service-provider-conflicts kernel)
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
                                          (remove-duplicates
                                           (append
                                            (plugin-required-dependencies plugin)
                                            (%registered-optional-dependencies kernel plugin)
                                            (%plugin-service-provider-dependencies
                                             plugin provider-map))
                                           :test #'eq))))
                            plugins)))
        (unless ready
          (return))
        (push ready resolved)
        (push ready ordered)))
    (unless (= (length ordered) (length plugins))
      (let* ((unresolved (remove-if (lambda (plugin)
                                      (member plugin resolved :test #'eq))
                                    plugins))
             (service-edges
               (loop for plugin in unresolved
                     append (loop for entry in
                                  (append
                                   (plugin-required-services plugin)
                                   (plugin-optional-services plugin))
                                  for provider = (%compatible-service-provider
                                                  provider-map entry)
                                  when (and provider
                                            (member provider unresolved :test #'eq))
                                    collect (getf entry :id)))))
        (if service-edges
            (error 'plugin-service-cycle
                   :plugin (first unresolved)
                   :plugin-ids (mapcar #'plugin-id unresolved)
                   :service-ids (remove-duplicates service-edges :test #'eq))
            (error 'plugin-dependency-cycle
                   :plugin (first unresolved)
                   :plugin-ids (mapcar #'plugin-id unresolved)))))
    (nreverse ordered)))

(defun %ensure-no-service-cycles (kernel)
  "Signal PLUGIN-SERVICE-CYCLE when registered plugins form a service cycle."
  (let* ((plugins (%kernel-plugins kernel))
         (provider-map (%service-provider-map kernel))
         (resolved '()))
    (loop
      (let ((ready (find-if
                    (lambda (plugin)
                      (and (not (member plugin resolved :test #'eq))
                           (every
                            (lambda (dependency-id)
                              (let ((dependency (kernel-find-plugin kernel dependency-id)))
                                (or (null dependency)
                                    (member dependency resolved :test #'eq))))
                            (remove-duplicates
                             (append
                              (plugin-required-dependencies plugin)
                              (%registered-optional-dependencies kernel plugin)
                              (%plugin-service-provider-dependencies
                               plugin provider-map))
                             :test #'eq))))
                    plugins)))
        (unless ready
          (return))
        (push ready resolved)))
    (unless (= (length resolved) (length plugins))
      (let* ((unresolved (remove-if (lambda (plugin)
                                      (member plugin resolved :test #'eq))
                                    plugins))
             (service-edges
               (loop for plugin in unresolved
                     append (loop for entry in
                                  (append
                                   (plugin-required-services plugin)
                                   (plugin-optional-services plugin))
                                  for provider = (%compatible-service-provider
                                                  provider-map entry)
                                  when (and provider
                                            (member provider unresolved :test #'eq))
                                    collect (getf entry :id)))))
        (when service-edges
          (error 'plugin-service-cycle
                 :plugin (first unresolved)
                 :plugin-ids (mapcar #'plugin-id unresolved)
                 :service-ids (remove-duplicates service-edges :test #'eq))))))
  nil)

(defun kernel-plugin-scope (kernel plugin-id)
  "Return the active SCOPE for PLUGIN-ID in KERNEL, or NIL."
  (check-type kernel kernel)
  (gethash plugin-id (%kernel-plugin-scopes kernel)))

(defun %ensure-plugin-scope (kernel plugin)
  (let* ((plugin-id (plugin-id plugin))
         (existing (gethash plugin-id (%kernel-plugin-scopes kernel))))
    (if (and existing (not (scope-disposed-p existing)))
        existing
        (let ((scope (make-scope :parent (kernel-root-scope kernel)
                                 :name (list :plugin plugin-id))))
          (setf (gethash plugin-id (%kernel-plugin-scopes kernel)) scope)
          scope))))

(defun %dispose-plugin-scope (kernel plugin-id &key timeout)
  (let ((scope (gethash plugin-id (%kernel-plugin-scopes kernel))))
    (when scope
      (remhash plugin-id (%kernel-plugin-scopes kernel))
      (scope-dispose scope :signal-errors nil :timeout timeout))))

(defmacro %with-plugin-lifecycle ((kernel plugin) &body body)
  (let ((plugin-var (gensym "PLUGIN"))
        (scope-var (gensym "SCOPE")))
    `(let* ((,plugin-var ,plugin)
            (,scope-var (or (kernel-plugin-scope ,kernel (plugin-id ,plugin-var))
                            (%ensure-plugin-scope ,kernel ,plugin-var)))
            (*current-kernel* ,kernel)
            (*current-plugin-id* (plugin-id ,plugin-var))
            (*current-plugin-scope* ,scope-var)
            (*current-resource-owner*
              (make-resource-owner :scope ,scope-var
                                 :id (plugin-id ,plugin-var)
                                 :kind :plugin)))
       ,@body)))

(defun %call-plugin-initialize (kernel plugin)
  (plugin-manager-initialize (kernel-plugin-manager kernel) (plugin-id plugin)))

(defun %call-plugin-activate (kernel plugin)
  (plugin-manager-activate (kernel-plugin-manager kernel) (plugin-id plugin)))

(defun %call-plugin-stop (kernel plugin)
  (plugin-manager-stop (kernel-plugin-manager kernel) (plugin-id plugin)))

(defun %set-plugin-waiting (kernel plugin &key data (emit nil))
  (let ((previous-state (plugin-state plugin)))
    (unless (eq previous-state :resolved)
      (handler-case
          (transition-plugin-state plugin :resolved
                                   :operation 'plugin-manager-wait
                                   :emit nil)
        (invalid-plugin-state-transition ()
          nil)))
    (setf (%kernel-start-order kernel)
          (remove plugin (%kernel-start-order kernel) :test #'eq))
    (when emit
      (%emit-event kernel :activation-blocked plugin :data data)))
  plugin)

(defun %plugin-required-dependencies-registered-p (kernel plugin)
  (every (lambda (dependency-id)
           (kernel-find-plugin kernel dependency-id))
         (plugin-required-dependencies plugin)))

(defmacro %with-service-reconcile-suppressed ((kernel) &body body)
  (let ((kernel-var (gensym "KERNEL")))
    `(let ((,kernel-var ,kernel))
       (incf (%kernel-service-reconcile-depth ,kernel-var))
       (unwind-protect
            (progn ,@body)
         (decf (%kernel-service-reconcile-depth ,kernel-var))))))

(defmacro %with-service-reconcile-deferred ((kernel) &body body)
  (let ((kernel-var (gensym "KERNEL")))
    `(let ((,kernel-var ,kernel))
       (incf (%kernel-service-reconcile-depth ,kernel-var))
       (unwind-protect
            (progn ,@body)
         (decf (%kernel-service-reconcile-depth ,kernel-var))
         (%request-service-reconciliation ,kernel-var)))))

(defun %handle-service-registry-change (kernel change)
  (service-handles-registry-changed kernel change)
  (let* ((change-type (getf change :type))
         (state (getf change :state))
         (availability-change-p
           (or (member change-type
                       '(:available :unavailable :failed :unregistered :replaced)
                       :test #'eq)
               (and state (member state
                                  '(:available :unavailable :failed :unregistered)
                                  :test #'eq))))
         (available-p
           (if (eq change-type :replaced)
               (eq state :available)
               (eq change-type :available))))
    (when availability-change-p
      (let ((event-type (if available-p
                            :kernel/service-available
                            :kernel/service-unavailable))
            (data (list :service-id (getf change :id)
                        :contract-version (getf change :contract-version)
                        :owner (getf change :owner)
                        :state state)))
        (dispatch-event (kernel-event-bus kernel)
                        (make-runtime-event event-type
                                            :data data
                                            :source :kernel
                                            :kernel kernel)
                        :mode :emit
                        :kernel kernel
                        :diagnostics-context (kernel-context kernel))
        (%request-service-reconciliation kernel)))))

(defun %request-service-reconciliation (kernel)
  (when (kernel-running-p kernel)
    (setf (%kernel-service-reconcile-pending-p kernel) t)
    (when (and (zerop (%kernel-service-reconcile-depth kernel))
               (not (%kernel-service-reconcile-active-p kernel)))
      (%reconcile-service-activation kernel)))
  nil)

(defun %active-plugins-in-stop-order (kernel)
  (let ((order (%kernel-start-order kernel)))
    (sort (copy-list
           (remove-if-not (lambda (plugin)
                            (%plugin-active-state-p (plugin-state plugin)))
                          (%kernel-plugins kernel)))
          #'>
          :key (lambda (plugin)
                 (or (position plugin order :test #'eq) -1)))))

(defun %sync-plugin-optional-degraded-state (kernel plugin)
  "Emit optional degradation/recovery events for PLUGIN when availability changes."
  (let* ((table (%kernel-optional-degraded-plugins kernel))
         (plugin-id (plugin-id plugin))
         (missing (%plugin-missing-optional-services kernel plugin))
         (was-degraded (gethash plugin-id table)))
    (cond
      ((and missing (not was-degraded))
       (setf (gethash plugin-id table) t)
       (%emit-event kernel :degraded plugin
                    :data (list :missing-optional-services
                                (copy-tree missing)))
       t)
      ((and (null missing) was-degraded)
       (remhash plugin-id table)
       (%emit-event kernel :recovered plugin
                    :data (list :optional-services-restored t))
       t)
      (t nil))))

(defun %clear-plugin-optional-degraded-state (kernel plugin-id)
  (remhash plugin-id (%kernel-optional-degraded-plugins kernel))
  nil)

(defun %reconcile-service-activation (kernel)
  "Reconcile plugin states with currently available kernel services.

Active plugins missing required services are stopped and returned to RESOLVED
(blocked) state. Activated plugins with missing optional services are reported
degraded through health diagnostics. Blocked resolved plugins whose required
dependencies and services become available are initialized and activated."
  (when (or (%kernel-service-reconcile-active-p kernel)
            (not (kernel-running-p kernel)))
    (return-from %reconcile-service-activation nil))
  (setf (%kernel-service-reconcile-active-p kernel) t)
  (unwind-protect
       (loop
         (setf (%kernel-service-reconcile-pending-p kernel) nil)
         (let ((changed nil))
           (dolist (plugin (%active-plugins-in-stop-order kernel))
             (when (%plugin-active-state-p (plugin-state plugin))
               (let ((missing (%plugin-missing-required-services kernel plugin)))
                 (if missing
                     (handler-case
                         (progn
                           (%with-service-reconcile-suppressed (kernel)
                             (%call-plugin-stop kernel plugin))
                           (%set-plugin-waiting
                            kernel plugin
                            :data (list :missing-required-services
                                        (copy-tree missing)
                                        :reason :required-service-removed)
                            :emit t)
                           (setf changed t))
                       (error (condition)
                         (diagnostics-emit
                          (kernel-context kernel)
                          :error
                          (format nil
                                  "Plugin ~S could not stop after losing required services: ~A"
                                  (plugin-id plugin) condition)
                          :data (list :plugin-id (plugin-id plugin)
                                      :condition condition))
                         (kernel-report-failure
                          kernel :kernel/service-reconcile condition
                          :reason "required-service-stop-failed")))
                     (when (%sync-plugin-optional-degraded-state kernel plugin)
                       (setf changed t))))))
           (dolist (plugin (copy-list (%kernel-plugins kernel)))
             (when (and (eq (plugin-state plugin) :resolved)
                        (%plugin-required-dependencies-registered-p kernel plugin)
                        (null (%plugin-blocking-dependencies kernel plugin))
                        (null (%plugin-missing-required-services kernel plugin)))
               (handler-case
                   (progn
                     (%check-version-requirements kernel plugin)
                     (%with-service-reconcile-suppressed (kernel)
                       (%call-plugin-initialize kernel plugin)
                       (%call-plugin-activate kernel plugin))
                     (setf (%kernel-start-order kernel)
                           (append (%kernel-start-order kernel) (list plugin)))
                     (setf changed t))
                 (error (condition)
                   (diagnostics-emit
                    (kernel-context kernel)
                    :error
                    (format nil "Blocked plugin ~S activation failed: ~A"
                            (plugin-id plugin) condition)
                    :data (list :plugin-id (plugin-id plugin)
                                :condition condition))))))
           (when (or (not changed)
                     (not (%kernel-service-reconcile-pending-p kernel)))
             (setf (%kernel-service-reconcile-pending-p kernel) nil)
             (return))))
    (setf (%kernel-service-reconcile-active-p kernel) nil))
  nil)

(defun %dispose-plugin-scope-after-failed-stop (kernel plugin &key timeout)
  (with-cleanup-errors-ignored
    (%dispose-plugin-scope kernel (plugin-id plugin) :timeout timeout)))

(defun %stop-plugins (kernel plugins)
  "Attempt to stop PLUGINS in the given order and return all errors as a list."
  (let ((errors '()))
    (dolist (plugin plugins)
      (handler-case
          (%call-plugin-stop kernel plugin)
        (error (condition)
          (push condition errors)
          (%dispose-plugin-scope-after-failed-stop kernel plugin))))
    (nreverse errors)))

(defun %rollback-started-plugins (kernel plugins)
  "Best-effort stop of initialized or activated PLUGINS in reverse start order.

PLUGINS must be ordered newest-first. Failed plugins keep their FAILED state
after scope cleanup; active plugins are stopped best-effort."
  (let ((errors '()))
    (dolist (plugin plugins)
      (cond
        ((eq (plugin-state plugin) :failed)
         (%dispose-plugin-scope-after-failed-stop kernel plugin))
        ((member (plugin-state plugin) '(:initialized :activated :deactivating)
                 :test #'eq)
         (handler-case
             (%call-plugin-stop kernel plugin)
           (error (condition)
             (push condition errors)
             (%dispose-plugin-scope-after-failed-stop kernel plugin))))))
    (nreverse errors)))

(defun %kernel-start-locked (kernel)
  "Resolve, initialize, and activate all eligible registered plugins.

Return KERNEL on success. Plugins whose required services are unavailable are
resolved but remain blocked in RESOLVED state. If any plugin fails to initialize
or activate, stop active plugins initialized during this call (best effort),
restore blocked plugins, and put KERNEL into state :STOPPED before re-signaling
the original condition."
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:created) 'kernel-start)
  (let* ((context (kernel-context kernel))
         (config-data
           (handler-case
               (kernel-configuration-dump (kernel-config kernel))
             (error (condition)
               (diagnostics-emit context :error
                                 (format nil "Kernel configuration validation failed: ~A"
                                         condition)
                                 :data (list :condition condition))
               (error condition))))
         (layers (getf config-data :layers))
         (effective-values (getf config-data :effective))
         (order (%resolve-start-order kernel))
         (start-context-snapshot (%snapshot-context context))
         (attempted '())
         (active-order '()))
    (handler-case
        (%with-service-reconcile-deferred (kernel)
          (let ((manager (kernel-plugin-manager kernel)))
            (dolist (plugin order)
              (%ensure-required-dependencies-registered kernel plugin)
              (%check-version-requirements kernel plugin)
              (plugin-manager-resolve manager plugin)
              (let ((waiting-data (%plugin-waiting-data kernel plugin)))
                (if waiting-data
                    (progn
                      (%set-plugin-waiting kernel plugin
                                           :data waiting-data
                                           :emit t))
                    (progn
                      (push plugin attempted)
                      (plugin-manager-initialize manager (plugin-id plugin))
                      (plugin-manager-activate manager (plugin-id plugin))
                      (push plugin active-order)))))
            (loop
              (let ((activated-p nil))
                (dolist (plugin (copy-list (%kernel-plugins kernel)))
                  (when (and (eq (plugin-state plugin) :resolved)
                             (null (%plugin-blocking-dependencies kernel plugin))
                             (null (%plugin-missing-required-services kernel plugin)))
                    (%check-version-requirements kernel plugin)
                    (push plugin attempted)
                    (plugin-manager-initialize manager (plugin-id plugin))
                    (plugin-manager-activate manager (plugin-id plugin))
                    (push plugin active-order)
                    (setf activated-p t)))
                (unless activated-p
                  (return)))))
          (setf (%kernel-start-order kernel) (nreverse active-order))
          (dolist (plugin (%kernel-start-order kernel))
            (%sync-plugin-optional-degraded-state kernel plugin))
          (setf (%kernel-service-reconcile-pending-p kernel) nil)
          (setf (kernel-state kernel) :running)
          (diagnostics-emit context
                            :info
                            (format nil "Kernel configuration resolved (~D layer~:P, ~D key~:P)."
                                    (length layers)
                                    (floor (length effective-values) 2))
                            :data (list :layer-names
                                        (mapcar (lambda (layer)
                                                  (if (listp layer)
                                                      (getf layer :name)
                                                      layer))
                                                layers)
                                        :effective-keys (loop for (key nil) on effective-values
                                                              by #'cddr collect key)))
          (diagnostics-emit context
                            :info
                            (format nil "Kernel started with ~D plugin~:P."
                                    (length active-order))
                            :data (list :plugin-ids (mapcar #'plugin-id
                                                            (%kernel-start-order kernel))))
          kernel)
      (error (condition)
        (setf (%kernel-start-order kernel) '())
        (setf (%kernel-service-reconcile-pending-p kernel) nil)
        (let ((rollback-errors (%rollback-started-plugins kernel attempted)))
          (%restore-context context start-context-snapshot)
          (setf (kernel-state kernel) :stopped)
          (diagnostics-emit context
                            :error
                            (format nil "Kernel start failed and was rolled back: ~A"
                                    condition)
                            :data (list :condition condition
                                        :rollback-errors rollback-errors))
          (when rollback-errors
            (kernel-report-failure kernel :kernel-start condition
                                   :reason "startup-rollback-errors")))
        (error condition)))))

(defun kernel-start (kernel)
  "Resolve, initialize, and activate all eligible registered plugins.

Serialized per Kernel. Return KERNEL on success; see %KERNEL-START-LOCKED for
rollback and failure semantics."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (%kernel-start-locked kernel)))

(defun %validate-kernel-shutdown-timeout (timeout)
  (unless (or (null timeout)
              (and (realp timeout) (>= timeout 0)))
    (error 'invalid-kernel-configuration
           :configuration timeout
           :reason
           (format nil
                   "Kernel shutdown timeout must be NIL or a non-negative real, got ~S."
                   timeout)))
  timeout)

(defun %kernel-stop-locked (kernel timeout)
  "Stop all active plugins in reverse activation order and return KERNEL.

FIBERS and in-flight Effects are cancelled and drained under the same bounded
TIMEOUT as plugin shutdown and scope cleanup. TIMEOUT defaults to
+default-shutdown-timeout+; pass NIL explicitly for an unbounded wait.

If any fiber drain, Effect drain, or plugin stop fails, remaining cleanup is
still attempted, KERNEL is put into state :STOPPED, a KERNEL-FAILURE is recorded
and reported to the host callback, and KERNEL-STOP-ERROR is signaled with
collected conditions."
  (%validate-kernel-shutdown-timeout timeout)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-stop)
  (let ((deadline (and timeout
                       (ailh-platform:make-platform-deadline timeout)))
        (errors '()))
    (setf errors
          (append errors
                  (%fiber-supervisor-drain (kernel-fiber-supervisor kernel)
                                           timeout
                                           "Kernel stopped.")))
    (%with-service-reconcile-suppressed (kernel)
      (let* ((manager (kernel-plugin-manager kernel))
             (ordered
               (sort (copy-list
                      (%kernel-plugins kernel))
                     #'>
                     :key (lambda (plugin)
                            (or (position plugin (%kernel-start-order kernel)
                                          :test #'eq)
                                -1)))))
        (dolist (plugin ordered)
          (when (member (plugin-state plugin)
                        '(:initialized :activated :deactivating)
                        :test #'eq)
            (handler-case
                (plugin-manager-stop
                 manager (plugin-id plugin)
                 :timeout (if deadline
                              (ailh-platform:deadline-remaining deadline)
                              timeout))
              (error (condition)
                (push condition errors)
                (%dispose-plugin-scope-after-failed-stop
                 kernel plugin
                 :timeout (if deadline
                              (ailh-platform:deadline-remaining deadline)
                              timeout))))))
        (multiple-value-bind (drained-p remaining)
            (effect-pipeline-drain
             (kernel-effect-pipeline kernel)
             :timeout (if deadline
                          (ailh-platform:deadline-remaining deadline)
                          timeout))
          (unless drained-p
            (push (make-condition 'effect-drain-timeout
                                  :remaining-effects (length remaining)
                                  :timeout-seconds timeout)
                  errors)))
        (setf (kernel-state kernel) :stopped)
        (setf (%kernel-service-reconcile-pending-p kernel) nil)
        (if errors
            (let ((stop-error (make-condition 'kernel-stop-error
                                              :errors errors)))
              (diagnostics-emit (kernel-context kernel)
                                :error
                                (format nil "Kernel stopped with ~D shutdown error~:P."
                                        (length errors))
                                :data (list :errors errors))
              (kernel-report-failure kernel :kernel-stop stop-error
                                     :reason "shutdown-errors")
              (error stop-error))
            (progn
              (diagnostics-emit (kernel-context kernel) :info "Kernel stopped.")
              kernel))))))

(defun kernel-stop (kernel &key (timeout +default-shutdown-timeout+))
  "Stop KERNEL under TIMEOUT, draining Fibers and Effects and stopping plugins.

Serialized per Kernel; see %KERNEL-STOP-LOCKED for cleanup and failure
semantics."
  (check-type kernel kernel)
  (%with-kernel-operation-lock (kernel)
    (%kernel-stop-locked kernel timeout)))
