(in-package #:ailh-kernel)

;;; Per-plugin lifecycle serialization and governance helpers

(defvar *held-plugin-operation-locks* nil
  "Dynamic list of (MANAGER PLUGIN-ID) pairs whose operation locks are held.")

(defun %plugin-operation-lock-held-p (manager plugin-id)
  (loop for entry in *held-plugin-operation-locks*
        thereis (and (eq (first entry) manager)
                     (eq (second entry) plugin-id))))

(defun %plugin-operation-lock (manager plugin-id)
  (with-lock ((%plugin-manager-lock-table-lock manager))
    (or (gethash plugin-id (%plugin-manager-plugin-locks manager))
        (setf (gethash plugin-id (%plugin-manager-plugin-locks manager))
              (make-lock :name (format nil "plugin-lifecycle-~A"
                                       plugin-id))))))

(defun %call-with-plugin-operation-lock (manager plugin-id function)
  (if (%plugin-operation-lock-held-p manager plugin-id)
      (funcall function)
      (let ((lock (%plugin-operation-lock manager plugin-id)))
        (with-lock (lock)
          (let ((*held-plugin-operation-locks*
                  (cons (list manager plugin-id)
                        *held-plugin-operation-locks*)))
            (funcall function))))))

(defmacro %with-plugin-operation-lock ((manager plugin-id) &body body)
  (let ((manager-var (gensym "MANAGER"))
        (plugin-id-var (gensym "PLUGIN-ID")))
    `(let ((,manager-var ,manager)
           (,plugin-id-var ,plugin-id))
       (%call-with-plugin-operation-lock
        ,manager-var ,plugin-id-var (lambda () ,@body)))))

(defun %plugin-governance-details (plugin)
  (list :plugin-id (plugin-id plugin)
        :plugin plugin
        :capabilities (plugin-capabilities plugin)
        :permissions (plugin-permissions plugin)
        :trusted-p (and (%plugin-trusted-p plugin) t)
        :source-type (%plugin-source-type plugin)))

(defun %plugin-manager-authorize (manager plugin operation &key reason extra)
  (let ((kernel (plugin-manager-kernel manager)))
    (when kernel
      (apply #'kernel-authorize kernel operation
             (append (%plugin-governance-details plugin)
                     (list :reason reason)
                     extra))))
  t)

(defun %plugin-manager-drain-effects (kernel plugin timeout)
  (multiple-value-bind (drained-p remaining)
      (effect-pipeline-drain
       (kernel-effect-pipeline kernel)
       :plugin-id (plugin-id plugin)
       :timeout timeout)
    (values drained-p remaining)))

;;; Unified lifecycle state machine

(defparameter +plugin-state-transitions+
  '((:discovered :registered :failed)
    (:registered :resolved :stopped :failed)
    (:resolved :initialized :stopped :failed)
    (:initialized :activated :stopped :failed)
    (:activated :deactivating :failed)
    (:deactivating :stopped :failed)
    (:stopped :resolved :unloaded :failed)
    (:failed :resolved :stopped :unloaded)
    (:unloaded))
  "Allowed forward and recovery plugin lifecycle transitions.")

(defun %plugin-transition-allowed-p (from to)
  (or (eq to :failed)
      (member to (cdr (assoc from +plugin-state-transitions+)) :test #'eq)))

(defmethod transition-plugin-state ((plugin plugin) new-state
                                   &key operation reason (emit t))
  (check-type new-state keyword)
  (check-type plugin plugin)
  (let ((current (%plugin-state-slot plugin)))
    (when (eq current new-state)
      (return-from transition-plugin-state plugin))
    (unless (%plugin-transition-allowed-p current new-state)
      (error 'invalid-plugin-state-transition
             :plugin plugin
             :from-state current
             :to-state new-state
             :operation (or operation 'transition-plugin-state)))
    (setf (%plugin-state-slot plugin) new-state)
    (setf (%plugin-state-history-slot plugin)
          (append (%plugin-state-history-slot plugin) (list new-state)))
    (when (eq new-state :failed)
      (setf (%plugin-failure-condition plugin)
            (or reason (%plugin-failure-condition plugin))))
    (when (and emit (%plugin-manager-slot plugin))
      (let* ((manager (%plugin-manager-slot plugin))
             (kernel (plugin-manager-kernel manager)))
        (%emit-event kernel new-state plugin
                     :condition (when (eq new-state :failed) reason)
                     :data (append (list :from-state current
                                         :to-state new-state
                                         :operation operation)
                                   (when reason (list :reason reason))))))
    plugin))

;;; Lifecycle entry point dispatch

(defun %resolve-lifecycle-entry-point (plugin stage)
  (let* ((entry-points (or (plugin-lifecycle-entry-points plugin)
                           +default-plugin-lifecycle-entry-points+))
         (designator (getf entry-points stage)))
    (cond
      ((null designator)
       (case stage
         (:resolve #'plugin-resolve)
         (:initialize #'plugin-initialize)
         (:activate #'plugin-activate)
         (:deactivate #'plugin-deactivate)
         (:stop #'plugin-stop)
         (:unload #'plugin-unload)
         (:health #'plugin-health)
         (:migrate #'plugin-migrate)
         (otherwise
          (error 'invalid-plugin-descriptor
                 :source (plugin-id plugin)
                 :reason (format nil "No lifecycle entry point for stage ~S." stage)))))
      ((functionp designator) designator)
      ((symbolp designator)
       (unless (fboundp designator)
         (error 'invalid-plugin-descriptor
                :source (plugin-id plugin)
                :reason (format nil "Lifecycle entry point ~S for ~S is not fbound."
                                designator stage)))
       (symbol-function designator))
      ((stringp designator)
       (let ((symbol
               (handler-case
                   (with-standard-io-syntax
                     (let ((*read-eval* nil))
                       (read-from-string designator)))
                 (error (cause)
                   (error 'invalid-plugin-descriptor
                          :source (plugin-id plugin)
                          :reason (format nil "Invalid lifecycle entry point ~S: ~A"
                                          designator cause))))))
         (unless (and symbol (symbolp symbol))
           (error 'invalid-plugin-descriptor
                  :source (plugin-id plugin)
                  :reason (format nil "Lifecycle entry point ~S does not name a symbol."
                                  designator)))
         (unless (fboundp symbol)
           (error 'invalid-plugin-descriptor
                  :source (plugin-id plugin)
                  :reason (format nil "Lifecycle entry point ~S for ~S is not fbound."
                                  designator stage)))
         (symbol-function symbol)))
      (t
       (error 'invalid-plugin-descriptor
              :source (plugin-id plugin)
              :reason (format nil "Invalid lifecycle entry point ~S for ~S."
                              designator stage))))))

(defun %invoke-plugin-lifecycle (plugin stage &rest arguments)
  (apply (%resolve-lifecycle-entry-point plugin stage) plugin arguments))

;;; Shutdown timeout helpers

(defun %validate-shutdown-timeout (plugin operation timeout)
  (unless (or (null timeout)
              (and (realp timeout) (>= timeout 0)))
    (error 'invalid-plugin-configuration
           :plugin plugin
           :configuration (plugin-config plugin)
           :reason (format nil
                           "Shutdown timeout for ~S must be a non-negative real or NIL, got ~S."
                           operation timeout)))
  timeout)

(defun %shutdown-deadline (timeout)
  (and timeout (ailh-platform:make-platform-deadline timeout)))

(defun %remaining-shutdown-timeout (deadline timeout)
  (if deadline
      (ailh-platform:deadline-remaining deadline)
      timeout))

(defun %scope-cleanup-timeout-p (errors)
  (some (lambda (entry)
          (typep (getf entry :condition) 'scope-cleanup-timeout))
        errors))

(defun %plugin-manager-cancel-event-handler-fibers (kernel plugin deadline timeout)
  "Cancel and join active event-handler fibers owned by PLUGIN.

Returns (VALUES CANCELLED-P REMAINING-FIBERS)."
  (let ((plugin-id (plugin-id plugin))
        (fibers '()))
    (dolist (fiber (fiber-supervisor-fibers (kernel-fiber-supervisor kernel)))
      (when (and (eq (getf (fiber-metadata fiber) :listener-owner) plugin-id)
                 (not (fiber-completed-p fiber)))
        (setf fibers (append fibers (list fiber)))))
    (dolist (fiber fibers)
      (fiber-cancel fiber
                    (format nil "Plugin ~S deactivated." plugin-id)))
    (let ((remaining '()))
      (dolist (fiber fibers)
        (handler-case
            (progn
              (fiber-join fiber
                          :timeout (%remaining-shutdown-timeout deadline timeout)
                          :signal-errors nil)
              (unless (fiber-completed-p fiber)
                (setf remaining (append remaining (list fiber)))))
          (error ()
            (setf remaining (append remaining (list fiber))))))
      (values (null remaining) remaining))))

(defun %call-with-plugin-timeout (plugin operation timeout thunk)
  (%validate-shutdown-timeout plugin operation timeout)
  (cond
    ((null timeout) (funcall thunk))
    ((zerop timeout)
     (let ((deadline (ailh-platform:make-platform-deadline 0)))
       (funcall thunk)
       (when (ailh-platform:deadline-expired-p deadline)
         (error 'plugin-shutdown-timeout
                :plugin plugin
                :operation operation
                :timeout-seconds timeout))))
    (t
     (handler-case
         (ailh-platform:call-with-platform-timeout
          timeout
          (lambda () (funcall thunk)))
       (ailh-platform:platform-timeout ()
         (error 'plugin-shutdown-timeout
                :plugin plugin
                :operation operation
                :timeout-seconds timeout))))))

;;; Manager lookup helpers

(defun %plugin-manager-instance (manager plugin-id)
  (let* ((kernel (plugin-manager-kernel manager))
         (plugin (and kernel (kernel-find-plugin kernel plugin-id))))
    (or plugin
        (gethash plugin-id (%plugin-manager-instances manager))
        (gethash plugin-id (%plugin-manager-definitions manager)))))

(defun %plugin-manager-require-plugin (manager plugin-or-id)
  (cond
    ((typep plugin-or-id 'plugin) plugin-or-id)
    (t (or (and (plugin-manager-kernel manager)
                (kernel-find-plugin (plugin-manager-kernel manager) plugin-or-id))
           (gethash plugin-or-id (%plugin-manager-instances manager))
           (gethash plugin-or-id (%plugin-manager-definitions manager))
           (error 'unknown-plugin :plugin-id plugin-or-id)))))

(defun %plugin-manager-require-instance (manager plugin-or-id)
  (let ((value (%plugin-manager-require-plugin manager plugin-or-id)))
    (unless (typep value 'plugin)
      (error 'unknown-plugin :plugin-id (plugin-descriptor-id value)))
    value))

(defun %plugin-manager-store-definition (manager descriptor)
  (check-type descriptor plugin-descriptor)
  (let ((id (plugin-descriptor-id descriptor)))
    (with-lock ((%plugin-manager-lock manager))
      (setf (gethash id (%plugin-manager-definitions manager)) descriptor)
      (unless (member id (%plugin-manager-definition-order manager) :test #'eq)
        (setf (%plugin-manager-definition-order manager)
              (append (%plugin-manager-definition-order manager) (list id)))))
    descriptor))

(defun %plugin-manager-missing-required-dependencies (kernel plugin)
  (remove-if (lambda (dependency-id)
               (kernel-find-plugin kernel dependency-id))
             (plugin-required-dependencies plugin)))

(defun %plugin-manager-ensure-required-dependencies (kernel plugin)
  (let ((missing (%plugin-manager-missing-required-dependencies kernel plugin)))
    (when missing
      (error 'plugin-dependency-error
             :plugin plugin
             :dependency (first missing)
             :dependencies missing))))

(defun %plugin-manager-check-version-requirements (kernel plugin)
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

(defun %plugin-manager-runtime-compatible-p
    (plugin &optional (runtime-version +ailisp-harness-version+))
  (let ((min-version (plugin-kernel-min-version plugin))
        (max-version (plugin-kernel-max-version plugin)))
    (and (or (null min-version)
             (>= (compare-versions runtime-version min-version) 0))
         (or (null max-version)
             (<= (compare-versions runtime-version max-version) 0)))))

(defun %plugin-manager-ensure-compatible (plugin)
  (unless (%plugin-manager-runtime-compatible-p plugin)
    (error 'plugin-compatibility-error
           :plugin-id (plugin-id plugin)
           :reason (format nil "Kernel ~A is outside plugin ~S compatibility bounds."
                           +ailisp-harness-version+ (plugin-id plugin))
           :required-version (or (plugin-kernel-min-version plugin)
                                 (plugin-kernel-max-version plugin))
           :actual-version +ailisp-harness-version+))
  plugin)

(defun %plugin-manager-dependent-ids (kernel plugin-id &key active-only)
  (let ((dependents '()))
    (dolist (plugin (kernel-plugins kernel))
      (unless (eq (plugin-id plugin) plugin-id)
        (when (and (member plugin-id (plugin-required-dependencies plugin) :test #'eq)
                   (or (not active-only)
                       (eq (plugin-state plugin) :activated)))
          (push (plugin-id plugin) dependents))))
    (nreverse dependents)))

(defun %plugin-manager-ensure-no-dependents (kernel plugin &key active-only)
  (let ((dependents (%plugin-manager-dependent-ids kernel (plugin-id plugin)
                                                  :active-only active-only)))
    (when dependents
      (error 'plugin-has-dependents
             :plugin plugin
             :dependent-ids dependents))))

(defun %plugin-manager-fail (manager plugin condition operation &key cleanup)
  (declare (ignore manager))
  (setf (%plugin-failure-condition plugin) condition)
  (when cleanup
    (handler-case
        (progn (funcall cleanup))
      (error () nil)))
  (transition-plugin-state plugin :failed
                           :operation operation
                           :reason condition)
  (error condition))

;;; Discover / Register

(defgeneric %plugin-manager-discover-implementation (manager source kind))

(defun %plugin-manager-source-descriptors (source kind)
  (cond
    ((and (pathnamep source) (probe-file source))
     (if (or (uiop:directory-pathname-p source)
             (eq kind :directory))
         (discover-plugin-descriptors source)
         (list (load-plugin-descriptor source))))
    ((and (stringp source) (plusp (length source)))
     (let ((path (probe-file source)))
       (unless path
         (error 'invalid-plugin-descriptor
                :source source
                :reason "Plugin manifest source does not exist."))
       (if (or (uiop:directory-pathname-p path)
               (eq kind :directory))
           (discover-plugin-descriptors path)
           (list (load-plugin-descriptor path)))))
    ((typep source 'plugin-descriptor) (list source))
    ((and (listp source)
          (every (lambda (item) (typep item 'plugin-descriptor)) source))
     (copy-list source))
    (t
     (error 'invalid-plugin-descriptor
            :source source
            :reason "Plugin discovery source must be a pathname, manifest path, manifest, or list of manifests."))))

(defmethod plugin-manager-discover ((manager plugin-manager) source &key kind)
  "Discover plugin manifests from SOURCE and return discovered descriptors.

Discovery records manifests in MANAGER without registering or loading them.
Each returned descriptor is usable with PLUGIN-MANAGER-REGISTER."
  (let ((descriptors (%plugin-manager-source-descriptors source kind))
        (seen (make-hash-table :test #'eq)))
    (dolist (descriptor descriptors)
      (validate-plugin-descriptor-compatibility descriptor)
      (let ((id (plugin-descriptor-id descriptor)))
        (when (nth-value 1 (gethash id seen))
          (error 'duplicate-plugin-descriptor :plugin-id id))
        (setf (gethash id seen) t)))
    (dolist (descriptor descriptors)
      (%plugin-manager-store-definition manager descriptor))
    descriptors))

(defun %plugin-manager-instantiate-descriptor (manager descriptor &key initargs trusted-p)
  (let ((kernel (plugin-manager-kernel manager)))
    (validate-plugin-descriptor-compatibility descriptor)
    (when (or (plugin-descriptor-source descriptor)
              (eq (plugin-descriptor-source-type descriptor)
                  +plugin-source-type-built-in+))
      (validate-plugin-bundle descriptor))
    (load-plugin-system descriptor :kernel kernel)
    (when kernel
      (kernel-authorize kernel :plugin/instantiate
                        :plugin-id (plugin-descriptor-id descriptor)
                        :descriptor descriptor
                        :system (plugin-descriptor-system descriptor)
                        :source-type (plugin-descriptor-source-type descriptor)))
    (let* ((factory (%resolve-plugin-factory descriptor))
           (plugin (apply factory initargs)))
      (unless (typep plugin 'plugin)
        (error 'invalid-plugin-instance
               :plugin-id (plugin-descriptor-id descriptor)
               :value plugin))
      (unless (eq (plugin-id plugin) (plugin-descriptor-id descriptor))
        (error 'plugin-id-mismatch
               :plugin plugin
               :expected-id (plugin-descriptor-id descriptor)))
      (%copy-plugin-descriptor-to-plugin plugin descriptor)
      (setf (slot-value plugin 'trusted-p)
            (or (eq (plugin-descriptor-source-type descriptor)
                    +plugin-source-type-built-in+)
                (and trusted-p t)))
      plugin)))

(defmethod plugin-manager-register ((manager plugin-manager) plugin-or-descriptor
                                    &key initargs trusted-p)
  "Register PLUGIN-OR-DESCRIPTOR with MANAGER and return the plugin instance.

A manifest descriptor is loaded through ASDF and instantiated; a plugin
instance must be in DISCOVERED state. Registration transitions the plugin to
REGISTERED and never initializes or activates it automatically."
  (let* ((kernel (plugin-manager-kernel manager))
         (descriptor (and (typep plugin-or-descriptor 'plugin-descriptor)
                          plugin-or-descriptor))
         (lock-key (or (and descriptor
                            (plugin-descriptor-id descriptor))
                       (and (typep plugin-or-descriptor 'plugin)
                            (plugin-id plugin-or-descriptor))
                       plugin-or-descriptor)))
    (%with-plugin-operation-lock (manager lock-key)
      (let* ((plugin (if descriptor
                         (progn
                           (%plugin-manager-store-definition manager descriptor)
                           (%plugin-manager-instantiate-descriptor
                            manager descriptor :initargs initargs
                            :trusted-p trusted-p))
                         plugin-or-descriptor)))
        (check-type plugin plugin)
        (check-type kernel kernel)
        (%ensure-kernel-state kernel '(:created :running) 'plugin-manager-register)
        (unless (member (%plugin-state-slot plugin) '(:discovered))
          (error 'invalid-plugin-state-transition
                 :plugin plugin
                 :from-state (%plugin-state-slot plugin)
                 :to-state :registered
                 :operation 'plugin-manager-register))
        (when (kernel-find-plugin kernel (plugin-id plugin))
          (error 'duplicate-plugin :plugin-id (plugin-id plugin)))
        (when (and descriptor
                   (not (eq (plugin-id plugin) (plugin-descriptor-id descriptor))))
          (error 'plugin-id-mismatch
                 :plugin plugin
                 :expected-id (plugin-descriptor-id descriptor)))
        (%plugin-manager-authorize manager plugin :plugin/register
                                   :reason "Plugin registration.")
        (setf (%plugin-manager-slot plugin) manager)
        (with-lock ((%plugin-manager-lock manager))
          (setf (gethash (plugin-id plugin) (%plugin-manager-instances manager))
                plugin)
          (when (or descriptor (plugin-manifest plugin))
            (setf (gethash (plugin-id plugin) (%plugin-manager-definitions manager))
                  (or descriptor (plugin-manifest plugin)))))
        (remhash (plugin-id plugin) (%kernel-service-handles kernel))
        (setf (%kernel-plugins kernel)
              (append (%kernel-plugins kernel) (list plugin)))
        (transition-plugin-state plugin :registered
                                 :operation 'plugin-manager-register)
        plugin))))

;;; Resolve

(defmethod plugin-manager-resolve ((manager plugin-manager) plugin-or-id
                                   &key (run-resolver t))
  "Resolve PLUGIN-OR-ID dependencies, compatibility, and contracts.

Returns a resolution report plist. Moves the plugin to RESOLVED or FAILS it on
resolution errors."
  (let ((lock-plugin (%plugin-manager-require-instance manager plugin-or-id)))
    (%with-plugin-operation-lock (manager (plugin-id lock-plugin))
      (let* ((kernel (plugin-manager-kernel manager))
             (plugin (%plugin-manager-require-instance manager plugin-or-id))
             (state (plugin-state plugin)))
        (%ensure-kernel-state kernel '(:created :running) 'plugin-manager-resolve)
    (unless (member state '(:registered :resolved :stopped :failed))
      (error 'invalid-plugin-state-transition
             :plugin plugin
             :from-state state
             :to-state :resolved
             :operation 'plugin-manager-resolve))
    (handler-case
        (progn
          (%plugin-manager-ensure-compatible plugin)
          (%plugin-manager-ensure-required-dependencies kernel plugin)
          (%plugin-manager-check-version-requirements kernel plugin)
          (unless (%plugin-manager-runtime-compatible-p plugin)
            (error 'plugin-compatibility-error
                   :plugin-id (plugin-id plugin)
                   :reason "Plugin is incompatible with the running kernel."))
          (when run-resolver
            (unless (%invoke-plugin-lifecycle plugin :resolve manager)
              (error 'plugin-compatibility-error
                     :plugin-id (plugin-id plugin)
                     :reason "Plugin resolver rejected the plugin.")))
          (when (not (eq (plugin-state plugin) :resolved))
            (transition-plugin-state plugin :resolved
                                     :operation 'plugin-manager-resolve))
          (setf (%plugin-failure-condition plugin) nil)
          (list :ok t
                :plugin-id (plugin-id plugin)
                :version (plugin-version plugin)
                :state (plugin-state plugin)
                :runtime-version +ailisp-harness-version+
                :runtime-compatible-p t
                :manifest-version (plugin-manifest-schema-version plugin)
                :dependencies (plugin-required-dependencies plugin)
                :optional-dependencies (plugin-optional-dependencies plugin)
                :version-requirements (plugin-dependency-requirements plugin)
                :provided-services (plugin-provided-services plugin)
                :required-services (plugin-required-services plugin)
                :optional-services (plugin-optional-services plugin)
                :published-events (plugin-published-events plugin)
                :subscribed-events (plugin-subscribed-events plugin)))
      (error (condition)
        (%plugin-manager-fail manager plugin condition 'plugin-manager-resolve)))))))

;;; Initialize

(defmethod plugin-manager-initialize ((manager plugin-manager) plugin-id)
  "Initialize PLUGIN-ID and transition it to INITIALIZED."
  (let ((lock-plugin (%plugin-manager-require-instance manager plugin-id)))
    (%with-plugin-operation-lock (manager (plugin-id lock-plugin))
      (let* ((kernel (plugin-manager-kernel manager))
             (plugin (%plugin-manager-require-instance manager plugin-id))
             (context (kernel-context kernel)))
        (%ensure-kernel-state kernel '(:created :running) 'plugin-manager-initialize)
        (unless (eq (plugin-state plugin) :resolved)
          (error 'invalid-plugin-state-transition
                 :plugin plugin
                 :from-state (plugin-state plugin)
                 :to-state :initialized
                 :operation 'plugin-manager-initialize))
        (let ((context-snapshot (%snapshot-context context)))
          (handler-case
              (progn
                (%with-plugin-lifecycle (kernel plugin)
                  (%invoke-plugin-lifecycle plugin :initialize context))
                (setf (%plugin-failure-condition plugin) nil)
                (transition-plugin-state plugin :initialized
                                         :operation 'plugin-manager-initialize)
                plugin)
            (error (condition)
              (%dispose-plugin-scope kernel (plugin-id plugin))
              (%restore-context context context-snapshot)
              (%plugin-manager-fail manager plugin condition
                                    'plugin-manager-initialize))))))))

;;; Activate

(defun %plugin-activate-requirements-error (kernel plugin)
  (let ((unstarted
          (remove-if (lambda (dependency-id)
                       (let ((dependency (kernel-find-plugin kernel dependency-id)))
                         (and dependency
                              (eq (plugin-state dependency) :activated))))
                     (plugin-required-dependencies plugin)))
        (missing-services (%plugin-missing-required-services kernel plugin)))
    (when (or unstarted missing-services)
      (error 'plugin-activation-blocked
             :plugin plugin
             :dependencies unstarted
             :service-ids (mapcar (lambda (entry) (getf entry :id))
                                  missing-services)
             :reason (if missing-services
                         "Required services are unavailable."
                         "Required dependencies are not activated.")))))

(defmethod plugin-manager-activate ((manager plugin-manager) plugin-id)
  "Activate PLUGIN-ID and transition it to ACTIVATED."
  (let ((lock-plugin (%plugin-manager-require-instance manager plugin-id)))
    (%with-plugin-operation-lock (manager (plugin-id lock-plugin))
      (let* ((kernel (plugin-manager-kernel manager))
             (plugin (%plugin-manager-require-instance manager plugin-id))
             (context (kernel-context kernel)))
        (%ensure-kernel-state kernel '(:created :running) 'plugin-manager-activate)
        (unless (eq (plugin-state plugin) :initialized)
          (error 'invalid-plugin-state-transition
                 :plugin plugin
                 :from-state (plugin-state plugin)
                 :to-state :activated
                 :operation 'plugin-manager-activate))
        (%plugin-manager-authorize manager plugin :plugin/activate
                                   :reason "Plugin activation.")
        (let ((context-snapshot (%snapshot-context context)))
          (handler-case
              (progn
                (%plugin-activate-requirements-error kernel plugin)
                (%with-plugin-lifecycle (kernel plugin)
                  (%invoke-plugin-lifecycle plugin :activate context))
                (setf (%plugin-failure-condition plugin) nil)
                (transition-plugin-state plugin :activated
                                         :operation 'plugin-manager-activate)
                plugin)
            (error (condition)
              (%dispose-plugin-scope kernel (plugin-id plugin))
              (%restore-context context context-snapshot)
              (%plugin-manager-fail manager plugin condition
                                    'plugin-manager-activate))))))))

;;; Deactivate / Stop / Unload

(defun %plugin-deactivate-transition (manager plugin operation timeout)
  "Transition PLUGIN from ACTIVATED to DEACTIVATING and run its deactivate hook.

On hook or timeout failure PLUGIN's prior state and history are restored and
the condition is re-signaled."
  (let* ((kernel (plugin-manager-kernel manager))
         (context (kernel-context kernel))
         (previous-state (plugin-state plugin))
         (previous-history (plugin-state-history plugin)))
    (transition-plugin-state plugin :deactivating :operation operation)
    (handler-case
        (progn
          (%with-plugin-lifecycle (kernel plugin)
            (%call-with-plugin-timeout
             plugin operation timeout
             (lambda ()
               (%invoke-plugin-lifecycle plugin :deactivate context))))
          plugin)
      (error (condition)
        (setf (%plugin-state-slot plugin) previous-state
              (%plugin-state-history-slot plugin) previous-history)
        (setf (%plugin-failure-condition plugin) condition)
        (%emit-event kernel :failed plugin
                     :condition condition
                     :data (list :from-state :deactivating
                                 :operation operation
                                 :reason condition))
        (error condition)))))

(defun %plugin-mark-owned-services-unavailable (kernel plugin)
  "Mark AVAILABLE services owned by PLUGIN unavailable during deactivation."
  (let ((registry (kernel-service-registry kernel)))
    (dolist (service-id (service-registry-ids registry))
      (let ((definition (service-registry-find registry service-id)))
        (when (and definition
                   (eq (service-definition-owner definition) (plugin-id plugin))
                   (eq (service-definition-state definition) :available))
          (handler-case
              (service-registry-deactivate registry service-id)
            (error (condition)
              (diagnostics-emit
               (kernel-context kernel) :error
               (format nil "Plugin ~S service ~S could not be marked unavailable: ~A"
                       (plugin-id plugin) service-id condition)
               :data (list :plugin-id (plugin-id plugin)
                           :service-id service-id
                           :condition condition))))))))
  nil)

(defun %plugin-manager-deactivate-cleanup
    (manager plugin deadline timeout operation)
  "Drain Effects, release resources, and remove registrations during deactivation."
  (let* ((kernel (plugin-manager-kernel manager))
         (context (kernel-context kernel)))
    (%plugin-mark-owned-services-unavailable kernel plugin)
    (multiple-value-bind (event-handlers-cancelled-p remaining-event-handlers)
        (%plugin-manager-cancel-event-handler-fibers
         kernel plugin deadline timeout)
      (unless event-handlers-cancelled-p
        (diagnostics-emit
         context :error
         (format nil "Plugin ~S still had ~D active event handler fiber~:P during deactivation."
                 (plugin-id plugin) (length remaining-event-handlers))
         :data (list :plugin-id (plugin-id plugin)
                     :remaining-handlers
                     (mapcar #'fiber-id remaining-event-handlers))))
      (multiple-value-bind (effect-drained-p effect-remaining)
          (%plugin-manager-drain-effects
           kernel plugin (%remaining-shutdown-timeout deadline timeout))
        (unless effect-drained-p
          (diagnostics-emit
           context :error
           (format nil "Plugin ~S still had ~D active Effect~:P during deactivation."
                   (plugin-id plugin) (length effect-remaining))
           :data (list :plugin-id (plugin-id plugin)
                       :remaining-effects effect-remaining)))
        (let* ((disposal-errors
                 (%dispose-plugin-scope
                  kernel (plugin-id plugin)
                  :timeout (%remaining-shutdown-timeout deadline timeout)))
               (cleanup-timeout-p (%scope-cleanup-timeout-p disposal-errors)))
          (when disposal-errors
            (diagnostics-emit
             context :error
             (format nil "Plugin ~S scope disposal reported ~D error~:P."
                     (plugin-id plugin) (length disposal-errors))
             :data (list :plugin-id (plugin-id plugin)
                         :errors disposal-errors)))
          (when (or cleanup-timeout-p
                    (not effect-drained-p)
                    (not event-handlers-cancelled-p))
            (error 'plugin-shutdown-timeout
                   :plugin plugin
                   :operation operation
                   :timeout-seconds timeout))
          plugin)))))

(defmethod plugin-manager-deactivate ((manager plugin-manager) plugin-id
                                      &key (timeout +default-shutdown-timeout+))
  "Deactivate PLUGIN-ID and transition it to DEACTIVATING.

Deactivation stops new plugin-owned work, marks owned services unavailable,
cancels/drains active Effects, releases plugin-owned resources, and removes
services/subscriptions/registrations through Scope disposal. If the deactivate
hook or timeout fails, PLUGIN is restored to its prior ACTIVATED state and the
error is re-signaled without disposing resources."
  (let ((lock-plugin (%plugin-manager-require-instance manager plugin-id)))
    (%with-plugin-operation-lock (manager (plugin-id lock-plugin))
      (let* ((kernel (plugin-manager-kernel manager))
             (plugin (%plugin-manager-require-instance manager plugin-id))
             (deadline nil))
        (%validate-shutdown-timeout plugin 'plugin-manager-deactivate timeout)
        (%ensure-kernel-state kernel '(:created :running) 'plugin-manager-deactivate)
        (when (eq (plugin-state plugin) :deactivating)
          (return-from plugin-manager-deactivate plugin))
        (unless (eq (plugin-state plugin) :activated)
          (error 'invalid-plugin-state-transition
                 :plugin plugin
                 :from-state (plugin-state plugin)
                 :to-state :deactivating
                 :operation 'plugin-manager-deactivate))
        (%plugin-manager-ensure-no-dependents kernel plugin :active-only t)
        (setf deadline (%shutdown-deadline timeout))
        (%plugin-deactivate-transition
         manager plugin 'plugin-manager-deactivate
         (%remaining-shutdown-timeout deadline timeout))
        (%plugin-manager-deactivate-cleanup
         manager plugin deadline timeout 'plugin-manager-deactivate)))))

(defun %plugin-manager-stop-hook-and-scope (manager plugin operation timeout)
  (%validate-shutdown-timeout plugin operation timeout)
  (let* ((kernel (plugin-manager-kernel manager))
         (context (kernel-context kernel))
         (initial-state (plugin-state plugin))
         (initial-history (plugin-state-history plugin))
         (deadline (%shutdown-deadline timeout)))
    (when (eq initial-state :activated)
      (%plugin-deactivate-transition
       manager plugin 'plugin-manager-deactivate
       (%remaining-shutdown-timeout deadline timeout)))
    (when (member (plugin-state plugin) '(:deactivating :initialized))
      (handler-case
          (%with-plugin-lifecycle (kernel plugin)
            (%call-with-plugin-timeout
             plugin operation (%remaining-shutdown-timeout deadline timeout)
             (lambda ()
               (%invoke-plugin-lifecycle plugin :stop context))))
        (error (condition)
          (setf (%plugin-state-slot plugin) initial-state
                (%plugin-state-history-slot plugin) initial-history)
          (setf (%plugin-failure-condition plugin) condition)
          (%emit-event kernel :failed plugin
                       :condition condition
                       :data (list :from-state initial-state
                                   :operation operation
                                   :reason condition))
          (error condition))))
    (%plugin-mark-owned-services-unavailable kernel plugin)
    (multiple-value-bind (event-handlers-cancelled-p remaining-event-handlers)
        (%plugin-manager-cancel-event-handler-fibers
         kernel plugin deadline timeout)
      (unless event-handlers-cancelled-p
        (diagnostics-emit
         context :error
         (format nil "Plugin ~S still had ~D active event handler fiber~:P during stop."
                 (plugin-id plugin) (length remaining-event-handlers))
         :data (list :plugin-id (plugin-id plugin)
                     :remaining-handlers
                     (mapcar #'fiber-id remaining-event-handlers))))
      (multiple-value-bind (effect-drained-p effect-remaining)
          (%plugin-manager-drain-effects
           kernel plugin
           (%remaining-shutdown-timeout deadline timeout))
        (unless effect-drained-p
          (diagnostics-emit
           context :error
           (format nil "Plugin ~S still had ~D active Effect~:P during stop."
                   (plugin-id plugin) (length effect-remaining))
           :data (list :plugin-id (plugin-id plugin)
                       :remaining-effects effect-remaining)))
        (let* ((disposal-errors
                 (%dispose-plugin-scope
                  kernel (plugin-id plugin)
                  :timeout (%remaining-shutdown-timeout deadline timeout)))
               (cleanup-timeout-p (%scope-cleanup-timeout-p disposal-errors)))
          (unless (eq (plugin-state plugin) :stopped)
            (transition-plugin-state plugin :stopped :operation operation))
          (setf (%plugin-failure-condition plugin) nil)
          (%clear-plugin-optional-degraded-state kernel (plugin-id plugin))
          (when disposal-errors
            (diagnostics-emit context :error
                              (format nil "Plugin ~S scope disposal reported ~D error~:P."
                                      (plugin-id plugin) (length disposal-errors))
                              :data (list :plugin-id (plugin-id plugin)
                                          :errors disposal-errors)))
          (setf (%kernel-start-order kernel)
                (remove plugin (%kernel-start-order kernel) :test #'eq))
          (when (or cleanup-timeout-p
                    (not effect-drained-p)
                    (not event-handlers-cancelled-p))
            (error 'plugin-shutdown-timeout
                   :plugin plugin
                   :operation operation
                   :timeout-seconds timeout))
          plugin)))))

(defmethod plugin-manager-stop ((manager plugin-manager) plugin-id
                                &key (timeout +default-shutdown-timeout+))
  "Stop PLUGIN-ID and transition it to STOPPED under a bounded timeout."
  (let ((lock-plugin (%plugin-manager-require-instance manager plugin-id)))
    (%with-plugin-operation-lock (manager (plugin-id lock-plugin))
      (let* ((kernel (plugin-manager-kernel manager))
             (plugin (%plugin-manager-require-instance manager plugin-id))
             (state (plugin-state plugin)))
        (%validate-shutdown-timeout plugin 'plugin-manager-stop timeout)
        (%ensure-kernel-state kernel '(:created :running) 'plugin-manager-stop)
        (when (eq state :stopped)
          (return-from plugin-manager-stop plugin))
        (unless (member state '(:activated :deactivating :initialized :resolved :registered :failed))
          (error 'invalid-plugin-state-transition
                 :plugin plugin
                 :from-state state
                 :to-state :stopped
                 :operation 'plugin-manager-stop))
        (%plugin-manager-ensure-no-dependents kernel plugin :active-only t)
        (%plugin-manager-stop-hook-and-scope manager plugin 'plugin-manager-stop timeout)))))

(defmethod plugin-manager-unload ((manager plugin-manager) plugin-id
                                  &key (timeout +default-shutdown-timeout+))
  "Unload PLUGIN-ID and transition it to UNLOADED under a bounded timeout."
  (let ((lock-plugin (%plugin-manager-require-instance manager plugin-id)))
    (%with-plugin-operation-lock (manager (plugin-id lock-plugin))
      (let* ((kernel (plugin-manager-kernel manager))
             (plugin (%plugin-manager-require-instance manager plugin-id)))
        (%validate-shutdown-timeout plugin 'plugin-manager-unload timeout)
        (%ensure-kernel-state kernel '(:created :running) 'plugin-manager-unload)
        (when (eq (plugin-state plugin) :unloaded)
          (return-from plugin-manager-unload plugin))
        (%plugin-manager-ensure-no-dependents kernel plugin)
        (let ((deadline (%shutdown-deadline timeout)))
          (unless (member (plugin-state plugin) '(:stopped :failed))
            (plugin-manager-stop
             manager plugin-id
             :timeout (%remaining-shutdown-timeout deadline timeout)))
          (let ((context (kernel-context kernel)))
            (handler-case
                (progn
                  (%with-plugin-lifecycle (kernel plugin)
                    (%call-with-plugin-timeout
                     plugin 'plugin-manager-unload
                     (%remaining-shutdown-timeout deadline timeout)
                     (lambda ()
                       (%invoke-plugin-lifecycle plugin :unload context))))
                  (let ((disposal-errors
                          (%dispose-plugin-scope
                           kernel plugin-id
                           :timeout (%remaining-shutdown-timeout deadline timeout))))
                    (with-lock ((%plugin-manager-lock manager))
                      (setf (gethash plugin-id (%plugin-manager-instances manager))
                            plugin))
                    (setf (%kernel-plugins kernel)
                          (remove plugin (%kernel-plugins kernel) :test #'eq))
                    (setf (%kernel-start-order kernel)
                          (remove plugin (%kernel-start-order kernel) :test #'eq))
                    (remhash plugin-id (%kernel-service-handles kernel))
                    (transition-plugin-state plugin :unloaded
                                             :operation 'plugin-manager-unload)
                    (when disposal-errors
                      (diagnostics-emit context :error
                                        (format nil "Plugin ~S scope disposal reported ~D error~:P."
                                                plugin-id (length disposal-errors))
                                        :data (list :plugin-id plugin-id
                                                    :errors disposal-errors)))
                    plugin))
              (error (condition)
                (%plugin-manager-fail manager plugin condition 'plugin-manager-unload)))))))))

;;; Restart / Recover

(defun %plugin-manager-restart (manager plugin-id)
  (let ((plugin (%plugin-manager-require-instance manager plugin-id)))
    (when (eq (plugin-state plugin) :activated)
      (plugin-manager-stop manager plugin-id))
    (when (eq (plugin-state plugin) :deactivating)
      (plugin-manager-stop manager plugin-id))
    (let ((state (plugin-state plugin)))
      (unless (member state '(:stopped :failed :registered :resolved))
        (error 'invalid-plugin-state-transition
               :plugin plugin
               :from-state state
               :to-state :resolved
               :operation 'plugin-manager-restart)))
    (plugin-manager-resolve manager plugin-id)
    (plugin-manager-initialize manager plugin-id)
    (plugin-manager-activate manager plugin-id)
    plugin))

(defmethod plugin-manager-restart ((manager plugin-manager) plugin-id)
  "Restart PLUGIN-ID through Resolve, Initialize, and Activate transitions."
  (let ((plugin (%plugin-manager-require-instance manager plugin-id)))
    (%with-plugin-operation-lock (manager (plugin-id plugin))
      (%plugin-manager-authorize manager plugin :plugin/restart
                                 :reason "Plugin restart.")
      (%plugin-manager-restart manager plugin-id))))

(defmethod plugin-manager-replace ((manager plugin-manager) plugin-id new-plugin
                                   &key initargs trusted-p)
  "Replace PLUGIN-ID transactionally with NEW-PLUGIN or a manifest descriptor.

Descriptor replacements are validated, instantiated, and installed under the
same Plugin Manager replacement transaction as plugin-instance replacements."
  (let* ((kernel (plugin-manager-kernel manager))
         (old-plugin (%plugin-manager-require-instance manager plugin-id)))
    (check-type kernel kernel)
    (let* ((descriptor (and (typep new-plugin 'plugin-descriptor) new-plugin))
           (replacement
             (if descriptor
                 (%plugin-manager-instantiate-descriptor
                  manager descriptor :initargs initargs :trusted-p trusted-p)
                 (progn
                   (check-type new-plugin plugin)
                   new-plugin))))
      (let ((result (kernel-replace-plugin kernel (plugin-id old-plugin)
                                           replacement))
            (definition (or descriptor (plugin-manifest replacement))))
        (when definition
          (%plugin-manager-store-definition manager definition))
        result))))

(defmethod plugin-manager-recover ((manager plugin-manager) plugin-id)
  "Recover a failed or stopped plugin through controlled restart."
  (let ((plugin (%plugin-manager-require-instance manager plugin-id)))
    (%with-plugin-operation-lock (manager (plugin-id plugin))
      (unless (member (plugin-state plugin) '(:failed :stopped))
        (error 'invalid-plugin-state-transition
               :plugin plugin
               :from-state (plugin-state plugin)
               :to-state :resolved
               :operation 'plugin-manager-recover))
      (%plugin-manager-authorize manager plugin :plugin/recover
                                 :reason "Plugin recovery.")
      (%plugin-manager-restart manager plugin-id))))

;;; Listing and health

(defmethod plugin-manager-list ((manager plugin-manager) &key state)
  (let* ((kernel (plugin-manager-kernel manager))
         (plugins (kernel-plugins kernel)))
    (if state
        (remove-if-not (lambda (plugin) (eq (plugin-state plugin) state)) plugins)
        (copy-list plugins))))

(defmethod plugin-manager-find ((manager plugin-manager) plugin-id)
  (%plugin-manager-instance manager plugin-id))

(defmethod plugin-manager-health ((manager plugin-manager) &optional plugin-id)
  (kernel-health-check (plugin-manager-kernel manager) plugin-id))
