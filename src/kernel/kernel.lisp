(in-package #:ailh-kernel)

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
   (event-registry :initarg :event-registry
                   :reader kernel-event-registry)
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
                               :accessor %kernel-service-reconcile-active-p))
  (:documentation "Plugin kernel owning a registry, context, observers, and lifecycle."))

(defun make-kernel (&key context observers config)
  "Create and return a kernel in state :CREATED.

If CONTEXT is NIL a fresh context is created; otherwise CONTEXT is used as the
kernel's dependency-injection container. OBSERVERS is an optional list of
lifecycle observers invoked in order. CONFIG is NIL or an object implementing
the minimal kernel configuration protocol (KERNEL-CONFIGURATION-P); schema,
layer, and effective configuration resolution belong to AILH-CONFIG and are
provided by the composition root."
  (check-type context (or null context))
  (check-type observers list)
  (unless (or (null config) (kernel-configuration-p config))
    (error 'invalid-kernel-configuration
           :configuration config
           :reason (format nil "Kernel :CONFIG must be NIL or implement KERNEL-CONFIGURATION-P, got ~S."
                           config)))
  (let* ((context (or context (make-context)))
         (service-registry (make-service-registry))
         (kernel
           (make-instance 'kernel
                          :context context
                          :observers (copy-list observers)
                          :scope (make-scope :name :kernel
                                             :context context
                                             :service-registry service-registry)
                          :service-registry service-registry
                          :event-registry (make-event-registry)
                          :config config)))
    (%service-registry-add-listener
     (kernel-service-registry kernel)
     (lambda (change)
       (%handle-service-registry-change kernel change)))
    kernel))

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
  "Register PLUGIN with KERNEL and return PLUGIN.

Registration requires KERNEL in state :CREATED or :RUNNING and PLUGIN in
status :NEW. A plugin registered in a running kernel stays :REGISTERED until
started explicitly with KERNEL-START-PLUGIN."
  (check-type kernel kernel)
  (check-type plugin plugin)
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

(defun %plugin-active-status-p (status)
  (member status '(:initialized :started :degraded)))

(defun %started-p (plugin)
  (member (plugin-status plugin) '(:started :degraded)))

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

(defun %plugin-service-contract-version (contract)
  (or (getf contract :version)
      +default-service-injection-contract-version+))

(defun %service-provider-map (kernel)
  (let ((providers (make-hash-table :test #'eq)))
    (dolist (plugin (%kernel-plugins kernel))
      (dolist (contract (plugin-service-contracts plugin))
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
  (let ((injections (append (plugin-required-service-injections plugin)
                            (plugin-optional-service-injections plugin))))
    (remove-duplicates
     (loop for entry in injections
           for provider = (%compatible-service-provider provider-map entry)
           when (and provider (not (eq provider plugin)))
             collect (plugin-id provider))
     :test #'eq)))

(defun %plugin-missing-required-services (kernel plugin)
  (%missing-service-injections (kernel-service-registry kernel)
                               (plugin-required-service-injections plugin)))

(defun %plugin-missing-optional-services (kernel plugin)
  (%missing-service-injections (kernel-service-registry kernel)
                               (plugin-optional-service-injections plugin)))

(defun %plugin-blocking-dependencies (kernel plugin)
  (remove-if (lambda (dependency-id)
               (let ((dependency (kernel-find-plugin kernel dependency-id)))
                 (and dependency (%started-p dependency))))
             (plugin-depends-on plugin)))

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
in ordering. Ties are broken by registration order. Signals
PLUGIN-DEPENDENCY-ERROR, PLUGIN-VERSION-MISMATCH, PLUGIN-SERVICE-CONFLICT,
PLUGIN-SERVICE-CYCLE, or PLUGIN-DEPENDENCY-CYCLE before any lifecycle method
runs."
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
                                            (plugin-depends-on plugin)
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
                                   (plugin-required-service-injections plugin)
                                   (plugin-optional-service-injections plugin))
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
  "Signal PLUGIN-SERVICE-CYCLE when registered plugins form a service cycle.

Unlike %RESOLVE-START-ORDER this ignores missing depends-on entries so it can
validate a newly started plugin without rejecting unrelated registered plugins."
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
                              (plugin-depends-on plugin)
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
                                   (plugin-required-service-injections plugin)
                                   (plugin-optional-service-injections plugin))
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

(defun %dispose-plugin-scope (kernel plugin-id)
  (let ((scope (gethash plugin-id (%kernel-plugin-scopes kernel))))
    (when scope
      (remhash plugin-id (%kernel-plugin-scopes kernel))
      (scope-dispose scope :signal-errors nil))))

(defmacro %with-plugin-lifecycle ((kernel plugin) &body body)
  `(let ((*current-kernel* ,kernel)
         (*current-plugin-id* (plugin-id ,plugin))
         (*current-plugin-scope* (or (kernel-plugin-scope ,kernel (plugin-id ,plugin))
                                     (%ensure-plugin-scope ,kernel ,plugin))))
     ,@body))

(defun %require-plugin-scope (operation)
  (or *current-plugin-scope*
      (error 'invalid-scope
             :reason (format nil "~A requires an active plugin scope." operation))))

(defun plugin-register-effect (function &key description)
  "Create an effect and attach it to the current plugin scope.

Plugins call this during initialize/start to register reversible
contributions; stopping, unloading, or failed start disposes them."
  (let ((scope (%require-plugin-scope 'plugin-register-effect))
        (owner *current-plugin-id*))
    (scope-add-effect scope
                      (make-effect function
                                   :description description
                                   :owner owner))))

(defun plugin-contribute (namespace id value &key replace)
  "Register a scoped contribution in the current plugin scope and return its effect."
  (let ((scope (%require-plugin-scope 'plugin-contribute)))
    (scope-register scope namespace id value
                    :owner *current-plugin-id*
                    :replace replace)))

(defun plugin-provide-service (id &key dependencies inject factory
                                         (value nil value-supplied-p)
                                         (scope :singleton) (contract-version "1.0"))
  "Register service ID in the current kernel and attach its disposer to the
current plugin scope. Returns the SERVICE-DEFINITION."
  (let ((kernel (or *current-kernel*
                    (error 'invalid-service-definition
                           :reason "plugin-provide-service requires an active kernel.")))
        (plugin-scope (%require-plugin-scope 'plugin-provide-service)))
    (let ((effect (apply #'service-registry-register
                         (kernel-service-registry kernel)
                         id
                         (append (list :dependencies dependencies
                                       :inject inject
                                       :factory factory
                                       :scope scope
                                       :owner *current-plugin-id*
                                       :contract-version contract-version)
                                 (when value-supplied-p (list :value value))))))
      (scope-add-effect plugin-scope effect)
      (service-registry-find (kernel-service-registry kernel) id))))

(defun plugin-listen-event (type handler &key (priority 0) once-p)
  "Register a global typed event listener whose disposer is owned by the current
plugin scope. Returns the listener EFFECT."
  (let ((kernel (or *current-kernel*
                    (error 'invalid-event-handler
                           :reason "plugin-listen-event requires an active kernel.")))
        (plugin-scope (%require-plugin-scope 'plugin-listen-event)))
    (let ((effect (event-registry-register (kernel-event-registry kernel)
                                           type handler
                                           :priority priority
                                           :once-p once-p
                                           :owner *current-plugin-id*)))
      (scope-add-effect plugin-scope effect)
      effect)))

(defun %call-plugin-initialize (kernel plugin)
  (%ensure-plugin-status plugin '(:registered :stopped :waiting) 'plugin-initialize)
  (%with-plugin-lifecycle (kernel plugin)
    (handler-case
        (plugin-initialize plugin (kernel-context kernel))
      (error (condition)
        (%dispose-plugin-scope kernel (plugin-id plugin))
        (setf (plugin-status plugin) :failed)
        (%emit-event kernel :failed plugin :condition condition)
        (error condition))))
  (setf (plugin-status plugin) :initialized)
  (%emit-event kernel :initialized plugin)
  plugin)

(defun %call-plugin-start (kernel plugin)
  (%ensure-plugin-status plugin '(:initialized) 'plugin-start)
  (%with-plugin-lifecycle (kernel plugin)
    (handler-case
        (plugin-start plugin (kernel-context kernel))
      (error (condition)
        (%dispose-plugin-scope kernel (plugin-id plugin))
        (setf (plugin-status plugin) :failed)
        (%emit-event kernel :failed plugin :condition condition)
        (error condition))))
  (let ((missing-optional (%plugin-missing-optional-services kernel plugin)))
    (if missing-optional
        (progn
          (setf (plugin-status plugin) :degraded)
          (%emit-event kernel :degraded plugin
                       :data (list :missing-optional-services
                                   (copy-tree missing-optional))))
        (progn
          (setf (plugin-status plugin) :started)
          (%emit-event kernel :started plugin))))
  plugin)

(defun %call-plugin-stop (kernel plugin)
  (%ensure-plugin-status plugin '(:initialized :started :degraded) 'plugin-stop)
  (%with-plugin-lifecycle (kernel plugin)
    (handler-case
        (plugin-stop plugin (kernel-context kernel))
      (error (condition)
        (%emit-event kernel :failed plugin :condition condition)
        (error condition))))
  (setf (plugin-status plugin) :stopped)
  (%emit-event kernel :stopped plugin)
  (let ((disposal-errors (%dispose-plugin-scope kernel (plugin-id plugin))))
    (when disposal-errors
      (diagnostics-emit (kernel-context kernel)
                        :error
                        (format nil "Plugin ~S scope disposal reported ~D error~:P."
                                (plugin-id plugin) (length disposal-errors))
                        :data (list :plugin-id (plugin-id plugin)
                                    :errors disposal-errors))))
  plugin)

(defun %set-plugin-waiting (kernel plugin &key data (emit nil))
  (let ((previous-status (plugin-status plugin)))
    (setf (plugin-status plugin) :waiting)
    (setf (%kernel-start-order kernel)
          (remove plugin (%kernel-start-order kernel) :test #'eq))
    (when (and emit (not (eq previous-status :waiting)))
      (%emit-event kernel :waiting plugin :data data)))
  plugin)

(defun %plugin-required-dependencies-registered-p (kernel plugin)
  (every (lambda (dependency-id)
           (kernel-find-plugin kernel dependency-id))
         (plugin-depends-on plugin)))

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
  (let* ((change-type (getf change :type))
         (event-type (if (eq change-type :registered)
                         :kernel/service-available
                         :kernel/service-unavailable))
         (data (list :service-id (getf change :id)
                     :contract-version (getf change :contract-version)
                     :owner (getf change :owner))))
    (dispatch-event (kernel-event-registry kernel)
                    (make-runtime-event event-type :data data :kernel kernel)
                    :mode :emit
                    :kernel kernel
                    :diagnostics-context (kernel-context kernel))
    (%request-service-reconciliation kernel)))

(defun %request-service-reconciliation (kernel)
  (when (kernel-running-p kernel)
    (setf (%kernel-service-reconcile-pending-p kernel) t)
    (when (and (zerop (%kernel-service-reconcile-depth kernel))
               (not (%kernel-service-reconcile-active-p kernel)))
      (%reconcile-service-activation kernel)))
  nil)

(defun %active-plugins-in-stop-order (kernel)
  (let ((order (%kernel-start-order kernel)))
    (sort (remove-if-not (lambda (plugin)
                           (%plugin-active-status-p (plugin-status plugin)))
                         (%kernel-plugins kernel))
          #'>
          :key (lambda (plugin)
                 (or (position plugin order :test #'eq) -1)))))

(defun %reconcile-service-activation (kernel)
  "Reconcile plugin statuses with currently available kernel services.

Active plugins missing required services are stopped transactionally and
marked :WAITING. Started plugins with optional services missing are marked
:DEGRADED, and recovered when the optional services return. Waiting plugins
whose required dependencies and services became available are activated.
Returns NIL."
  (when (or (%kernel-service-reconcile-active-p kernel)
            (not (kernel-running-p kernel)))
    (return-from %reconcile-service-activation nil))
  (setf (%kernel-service-reconcile-active-p kernel) t)
  (unwind-protect
       (loop
         (setf (%kernel-service-reconcile-pending-p kernel) nil)
         (let ((changed nil))
           (dolist (plugin (%active-plugins-in-stop-order kernel))
             (when (%plugin-active-status-p (plugin-status plugin))
               (let ((missing (%plugin-missing-required-services kernel plugin)))
                 (when missing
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
                                    :condition condition))))))))
           (dolist (plugin (copy-list (%kernel-plugins kernel)))
             (let ((status (plugin-status plugin))
                   (missing (%plugin-missing-optional-services kernel plugin)))
               (cond
                 ((and (eq status :started) missing)
                  (setf (plugin-status plugin) :degraded)
                  (%emit-event kernel :degraded plugin
                               :data (list :missing-optional-services
                                           (copy-tree missing)))
                  (setf changed t))
                 ((and (eq status :degraded) (null missing))
                  (setf (plugin-status plugin) :started)
                  (%emit-event kernel :recovered plugin
                               :data (list :optional-services-restored t))
                  (setf changed t)))))
           (dolist (plugin (copy-list (%kernel-plugins kernel)))
             (when (and (eq (plugin-status plugin) :waiting)
                        (%plugin-required-dependencies-registered-p kernel plugin)
                        (null (%plugin-blocking-dependencies kernel plugin))
                        (null (%plugin-missing-required-services kernel plugin)))
               (handler-case
                   (progn
                     (%check-version-requirements kernel plugin)
                     (%with-service-reconcile-suppressed (kernel)
                       (%call-plugin-initialize kernel plugin)
                       (%call-plugin-start kernel plugin))
                     (setf (%kernel-start-order kernel)
                           (append (%kernel-start-order kernel) (list plugin)))
                     (setf changed t))
                 (error (condition)
                   (diagnostics-emit
                    (kernel-context kernel)
                    :error
                    (format nil "Waiting plugin ~S activation failed: ~A"
                            (plugin-id plugin) condition)
                    :data (list :plugin-id (plugin-id plugin)
                                :condition condition))))))
           (when (or (not changed)
                     (not (%kernel-service-reconcile-pending-p kernel)))
             (setf (%kernel-service-reconcile-pending-p kernel) nil)
             (return))))
    (setf (%kernel-service-reconcile-active-p kernel) nil))
  nil)

(defun %plugin-owned-service-ids (kernel plugin)
  (let ((registry (kernel-service-registry kernel))
        (ids '()))
    (dolist (service-id (service-registry-ids registry) (nreverse ids))
      (let ((definition (service-registry-find registry service-id)))
        (when (and definition
                   (eq (service-definition-owner definition) (plugin-id plugin)))
          (push service-id ids))))))

(defun %plugin-requires-any-service-p (plugin service-ids)
  (some (lambda (entry)
          (member (getf entry :id) service-ids :test #'eq))
        (plugin-required-service-injections plugin)))

(defun %service-dependent-plugins (kernel plugin)
  (let ((seen '())
        (queue (list plugin))
        (dependents '()))
    (loop while queue
          do (let* ((current (pop queue))
                    (service-ids (%plugin-owned-service-ids kernel current)))
               (when service-ids
                 (dolist (candidate (%kernel-plugins kernel))
                   (when (and (not (eq candidate plugin))
                              (not (member candidate seen :test #'eq))
                              (%plugin-active-status-p (plugin-status candidate))
                              (%plugin-requires-any-service-p candidate service-ids))
                     (push candidate seen)
                     (push candidate dependents)
                     (push candidate queue))))))
    (let ((order (%kernel-start-order kernel)))
      (sort dependents #'>
            :key (lambda (plugin)
                   (or (position plugin order :test #'eq) -1))))))

(defun %restart-stopped-service-dependents (kernel stopped-plugins original-order)
  (dolist (plugin (reverse stopped-plugins))
    (when (eq (plugin-status plugin) :stopped)
      (handler-case
          (%with-service-reconcile-suppressed (kernel)
            (%call-plugin-initialize kernel plugin)
            (%call-plugin-start kernel plugin))
        (error (condition)
          (diagnostics-emit
           (kernel-context kernel)
           :error
           (format nil "Plugin ~S rollback restart failed: ~A"
                   (plugin-id plugin) condition)
           :data (list :plugin-id (plugin-id plugin)
                       :condition condition))))))
  (setf (%kernel-start-order kernel)
        (remove-if-not (lambda (plugin)
                         (%plugin-active-status-p (plugin-status plugin)))
                       original-order)))

(defun %call-plugin-stop-with-service-dependents (kernel plugin)
  (let* ((context (kernel-context kernel))
         (context-snapshot (%snapshot-context context))
         (original-order (%kernel-start-order kernel))
         (dependents (%service-dependent-plugins kernel plugin))
         (records (mapcar (lambda (dependent)
                            (cons dependent (plugin-status dependent)))
                          dependents))
         (stopped '()))
    (handler-case
        (progn
          (dolist (dependent dependents)
            (%with-service-reconcile-suppressed (kernel)
              (%call-plugin-stop kernel dependent))
            (push dependent stopped))
          (%with-service-reconcile-suppressed (kernel)
            (%call-plugin-stop kernel plugin))
          (list :service-records records
                :original-start-order original-order))
      (error (condition)
        (%restart-stopped-service-dependents kernel stopped original-order)
        (%restore-context context context-snapshot)
        (error condition)))))

(defun %finalize-service-dependent-stops (kernel plugin stop-info)
  (let* ((records (getf stop-info :service-records))
         (original-order (getf stop-info :original-start-order))
         (removed (cons plugin (mapcar #'car records))))
    (setf (%kernel-start-order kernel)
          (remove-if (lambda (candidate)
                       (member candidate removed :test #'eq))
                     original-order))
    (dolist (record records)
      (let ((consumer (car record)))
        (when (eq (plugin-status consumer) :stopped)
          (let ((missing (%plugin-missing-required-services kernel consumer)))
            (if missing
                (%set-plugin-waiting
                 kernel consumer
                 :data (list :missing-required-services (copy-tree missing)
                             :reason :provider-stopped)
                 :emit t)
                (handler-case
                    (progn
                      (%with-service-reconcile-suppressed (kernel)
                        (%call-plugin-initialize kernel consumer)
                        (%call-plugin-start kernel consumer))
                      (setf (%kernel-start-order kernel)
                            (append (%kernel-start-order kernel)
                                    (list consumer))))
                  (error (condition)
                    (diagnostics-emit
                     (kernel-context kernel)
                     :error
                     (format nil "Plugin ~S restart after provider stop failed: ~A"
                             (plugin-id consumer) condition)
                     :data (list :plugin-id (plugin-id consumer)
                                 :condition condition))))))))))
  nil)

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
      (when (%plugin-active-status-p (plugin-status plugin))
        (handler-case
            (%call-plugin-stop kernel plugin)
          (error (condition)
            (push condition errors)))))
    (nreverse errors)))

(defun kernel-start (kernel)
  "Initialize and start all eligible registered plugins in dependency order.

Return KERNEL on success. Plugins with missing required services enter
:WAITING without running lifecycle methods; plugins with missing optional
services start as :DEGRADED. If any plugin fails to initialize or start, stop
all plugins initialized during this call (best effort), restore waiting
plugins to :REGISTERED, and put KERNEL into state :STOPPED before re-signaling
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
         (attempted '())
         (waiting-mutated '())
         (active-order '()))
    (handler-case
        (%with-service-reconcile-deferred (kernel)
          (dolist (plugin order)
            (%ensure-required-dependencies-registered kernel plugin)
            (%check-version-requirements kernel plugin)
            (let ((waiting-data (%plugin-waiting-data kernel plugin)))
              (if waiting-data
                  (progn
                    (%set-plugin-waiting kernel plugin
                                         :data waiting-data
                                         :emit t)
                    (push plugin waiting-mutated))
                  (progn
                    (push plugin attempted)
                    (%call-plugin-initialize kernel plugin)
                    (%call-plugin-start kernel plugin)
                    (push plugin active-order)))))
          (loop
            (let ((activated-p nil))
              (dolist (plugin (copy-list (%kernel-plugins kernel)))
                (when (and (eq (plugin-status plugin) :waiting)
                           (null (%plugin-blocking-dependencies kernel plugin))
                           (null (%plugin-missing-required-services kernel plugin)))
                  (%check-version-requirements kernel plugin)
                  (push plugin attempted)
                  (%call-plugin-initialize kernel plugin)
                  (%call-plugin-start kernel plugin)
                  (push plugin active-order)
                  (setf activated-p t)))
              (unless activated-p
                (return))))
          (setf (%kernel-start-order kernel) (nreverse active-order))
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
        (dolist (plugin waiting-mutated)
          (when (eq (plugin-status plugin) :waiting)
            (setf (plugin-status plugin) :registered)))
        (setf (%kernel-start-order kernel) '())
        (setf (%kernel-service-reconcile-pending-p kernel) nil)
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
  (check-type kernel kernel)
  (%ensure-kernel-state kernel '(:created :running) 'kernel-stop)
  (%with-service-reconcile-suppressed (kernel)
    (let ((errors (%stop-plugins kernel (reverse (%kernel-start-order kernel)))))
      (setf (kernel-state kernel) :stopped)
      (setf (%kernel-service-reconcile-pending-p kernel) nil)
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
            kernel)))))
