(in-package #:ailh-boot)

(declaim (ftype (function (t) t) bootstrap-shutdown))
(declaim (ftype (function (t t) t) %bootstrap-handle-kernel-failure))

(defparameter *bootstrap-runtime-instance-counter* 0
  "Monotonic counter for host-assigned runtime instance identifiers.")

(defparameter *bootstrap-runtime-instance-lock*
  (make-lock :name "bootstrap-runtime-instance")
  "Lock protecting *BOOTSTRAP-RUNTIME-INSTANCE-COUNTER*.")

(defun %next-bootstrap-runtime-instance-id ()
  "Return a fresh host-assigned runtime instance identifier."
  (with-lock (*bootstrap-runtime-instance-lock*)
    (format nil "runtime-instance-~D"
            (incf *bootstrap-runtime-instance-counter*))))

(defun %validate-bootstrap-runtime-id (value)
  (unless (or (and (stringp value) (plusp (length value)))
              (and value (symbolp value)))
    (error 'bootstrap-error
           :reason (format nil
                           "Bootstrap host :RUNTIME-ID must be a non-empty string or non-nil symbol, got ~S."
                           value)))
  value)

(defun %bootstrap-kernel-failure-issue (report)
  (let* ((condition (getf report :condition))
         (operation (getf report :operation))
         (reason (getf report :reason)))
    (%bootstrap-diagnostic-issue
     :bootstrap/kernel-failure
     (format nil
             "Kernel fatal consistency failure during ~S triggered controlled host shutdown."
             operation)
     :stage :runtime
     :reason :kernel-failure
     :detail (format nil "operation=~S reason=~S condition=~A"
                     operation reason condition))))

(defun %bootstrap-handle-kernel-failure (host report)
  "Record REPORT on HOST and perform controlled host-orchestrated shutdown.

Returns true when this call initiated shutdown, or NIL when another callback
invocation is already handling the failure. Reentrant reports (for example
during Kernel stop cleanup) are isolated so shutdown cannot recurse."
  (check-type host bootstrap-host)
  (let ((handling-p nil))
    (with-lock ((%bootstrap-host-lock host))
      (unless (%bootstrap-host-kernel-failure-handling-p host)
        (setf (%bootstrap-host-kernel-failure-handling-p host) t
              handling-p t)))
    (when handling-p
      (unwind-protect
           (let ((shutdown-error nil))
             (let ((existing (%bootstrap-host-failure-diagnostics host)))
               (%bootstrap-record-failure-diagnostics
                host
                (append (copy-tree existing)
                        (list (%bootstrap-kernel-failure-issue report)))))
             (handler-case
                 (bootstrap-shutdown host)
               (error (condition)
                 (setf shutdown-error condition)))
             (with-lock ((%bootstrap-host-lock host))
               (setf (bootstrap-host-state host) :failed))
             (when shutdown-error
               (error shutdown-error))
             t)
        (with-lock ((%bootstrap-host-lock host))
          (setf (%bootstrap-host-kernel-failure-handling-p host) nil))))
    handling-p))

(defun %bootstrap-install-kernel-failure-handler (host kernel)
  "Wire HOST's controlled shutdown into KERNEL while preserving existing callbacks."
  (let ((existing (kernel-on-failure kernel)))
    (setf (kernel-on-failure kernel)
          (lambda (report)
            (let ((existing-error nil))
              (when existing
                (handler-case
                    (funcall existing report)
                  (error (condition)
                    (setf existing-error condition))))
              (%bootstrap-handle-kernel-failure host report)
              (when existing-error
                (error existing-error)))))
    kernel))

(defun make-bootstrap-host
    (&key context kernel config catalog core-catalog composition-manager
          active-composition composition-plan composition-lock-manifest
          runtime-id)
  "Create and return an RFC-0005 BOOTSTRAP-HOST.

The host owns a capability-free context, kernel, catalog, and composition
manager. Capability-specific runtime, session, control, and protocol objects
are attached by outer host layers after the active composition is resolved.

The host assigns the Context's runtime instance identifier when absent (or
accepts RUNTIME-ID explicitly) and installs an :ON-FAILURE callback on the
Kernel that triggers controlled host shutdown on fatal Kernel consistency
failures."
  (when runtime-id
    (%validate-bootstrap-runtime-id runtime-id))
  (let* ((resolved-context
           (or context
               (and kernel (kernel-context kernel))
               (make-context)))
         (host-holder (list nil))
         (resolved-kernel nil))
    (when (and kernel (not (eq resolved-context (kernel-context kernel))))
      (error 'bootstrap-error
             :reason "Bootstrap host CONTEXT must match the supplied KERNEL context."))
    (when (and runtime-id
               (context-runtime-id resolved-context)
               (not (equal runtime-id
                           (context-runtime-id resolved-context))))
      (error 'bootstrap-error
             :reason "Bootstrap host :RUNTIME-ID must match the supplied Context runtime identifier."))
    (unless (context-runtime-id resolved-context)
      (setf (context-runtime-id resolved-context)
            (or runtime-id (%next-bootstrap-runtime-instance-id))))
    (when (and core-catalog (not (typep core-catalog 'core-plugin-catalog)))
      (error 'invalid-core-plugin-catalog
             :reason "Bootstrap host core catalog must be a CORE-PLUGIN-CATALOG."))
    (setf resolved-kernel
          (or kernel
              (make-kernel
               :context resolved-context
               :config config
               :on-failure
               (lambda (report)
                 (let ((host (first host-holder)))
                   (when host
                     (%bootstrap-handle-kernel-failure host report)))))))
    (dolist (contract +protected-service-contracts+)
      (kernel-register-protected-service
       resolved-kernel
       (getf contract :id)
       :permission (getf contract :permission)
       :contract-version (getf contract :contract-version)))
    (let ((host
            (make-instance 'bootstrap-host
                           :context resolved-context
                           :kernel resolved-kernel
                           :catalog (or catalog (make-plugin-catalog))
                           :core-catalog (or core-catalog
                                             (default-core-plugin-catalog))
                           :composition-manager composition-manager
                           :active-composition active-composition
                           :composition-plan composition-plan
                           :composition-lock-manifest composition-lock-manifest)))
      (setf (first host-holder) host)
      (when kernel
        (%bootstrap-install-kernel-failure-handler host resolved-kernel))
      host)))

(defun bootstrap-shutdown-p (host)
  "Return true when HOST has been shut down."
  (check-type host bootstrap-host)
  (eq (bootstrap-host-state host) :shutdown))

(defun %bootstrap-require-active (host operation)
  (when (bootstrap-shutdown-p host)
    (error 'bootstrap-state-error
           :operation operation
           :state (bootstrap-host-state host)
           :reason "Bootstrap host has been shut down."))
  host)

(defun %bootstrap-require-not-failed (host operation)
  (when (eq (bootstrap-host-state host) :failed)
    (error 'bootstrap-state-error
           :operation operation
           :state (bootstrap-host-state host)
           :reason "Bootstrap host is in a failed state."))
  host)

(defun %bootstrap-dispose-host-services (host)
  (let ((entries (%bootstrap-host-host-services host)))
    (setf (%bootstrap-host-host-services host) nil)
    (dolist (entry entries)
      (handler-case
          (scope-resource-dispose (getf entry :effect))
        (error () nil)))))

(defun %bootstrap-cleanup-failed-host (host &optional issues)
  (let ((kernel (bootstrap-host-kernel host)))
    (when (kernel-running-p kernel)
      (handler-case
          (kernel-stop kernel)
        (error () nil))))
  (%bootstrap-dispose-host-services host)
  (setf (bootstrap-host-state host) :failed)
  (when issues
    (%bootstrap-record-failure-diagnostics host issues))
  host)

(defun bootstrap-host-trusted-plugin-ids (host)
  "Return plugin ids explicitly trusted for protected services on HOST."
  (check-type host bootstrap-host)
  (copy-list (%bootstrap-host-trusted-plugins host)))

(defun %tree-trusted-plugin-ids (tree)
  (let ((raw (and (listp tree)
                  (config-plist-key-p tree :trusted-plugins)
                  (getf tree :trusted-plugins))))
    (if raw (%normalize-trusted-plugin-ids raw nil nil) '())))

(defun %validate-descriptor-protected-services
    (descriptor trusted-external-p &key row-id binding-service-id)
  (let* ((plugin-id (plugin-descriptor-id descriptor))
         (built-in-p (eq (plugin-descriptor-source-type descriptor)
                         +plugin-source-type-built-in+))
         (trusted-p (or built-in-p trusted-external-p))
         (contracts (plugin-descriptor-protected-services descriptor))
         (binding-contract (and binding-service-id
                                (protected-service-contract binding-service-id))))
    (when (and binding-contract
               (not (member binding-contract contracts :test #'equal)))
      (setf contracts (append contracts (list binding-contract))))
    (dolist (contract contracts)
      (let ((service-id (getf contract :id))
            (category (getf contract :category))
            (permission (getf contract :permission)))
        (unless (or built-in-p trusted-external-p)
          (error 'bootstrap-protected-service-error
                 :row-id row-id
                 :plugin-id plugin-id
                 :service-id service-id
                 :category category
                 :required-permission permission
                 :trusted-p nil
                 :reason
                 (format nil "External plugin ~S cannot provide or replace protected service ~S without explicit profile :TRUSTED-PLUGINS authorization."
                         plugin-id service-id)))
        (unless (plugin-permission-satisfies-p
                 (plugin-descriptor-permissions descriptor)
                 permission)
          (error 'bootstrap-protected-service-error
                 :row-id row-id
                 :plugin-id plugin-id
                 :service-id service-id
                 :category category
                 :required-permission permission
                 :trusted-p trusted-p
                 :reason
                 (format nil "Plugin ~S lacks required permission ~S for protected service ~S."
                         plugin-id permission service-id)))))
    (and (not built-in-p) trusted-external-p)))

(defun bootstrap-discover-plugins (host &key directories)
  "Register external plugin descriptors found under DIRECTORIES into HOST's
catalog without loading or starting them. Existing catalog ids are not
overwritten."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-discover-plugins)
  (%bootstrap-require-not-failed host 'bootstrap-discover-plugins)
  (let ((catalog (bootstrap-host-catalog host)))
    (dolist (directory directories)
      (when (and directory (probe-file directory))
        (dolist (descriptor (discover-plugin-descriptors directory))
          (let ((id (plugin-descriptor-id descriptor)))
            (unless (catalog-find-descriptor catalog id)
              (catalog-register-descriptor catalog descriptor))))))
    host))

(defun bootstrap-load-core-plugin-bundles
    (host &key (bundles nil bundles-supplied-p) (disabled-bundles '()))
  "Assemble and load built-in core plugin bundles into HOST's catalog/kernel.

Descriptors are selected from HOST's built-in core plugin catalog and loaded
without starting them; call BOOTSTRAP-START to start the resulting plugin tree.
An external descriptor with the same id as a selected built-in plugin is
rejected instead of silently shadowing the built-in plugin. Returns the
assembled descriptors."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-load-core-plugin-bundles)
  (%bootstrap-require-not-failed host 'bootstrap-load-core-plugin-bundles)
  (let* ((core-catalog (bootstrap-host-core-catalog host))
         (catalog (bootstrap-host-catalog host))
         (kernel (bootstrap-host-kernel host))
         (loaded (%bootstrap-host-loaded-plugin-ids host)))
    (handler-case
        (let ((descriptors
                (apply #'assemble-core-plugin-bundles
                       core-catalog
                       :disabled-bundles disabled-bundles
                       (when bundles-supplied-p
                         (list :bundles bundles)))))
          (dolist (descriptor descriptors)
            (let* ((id (plugin-descriptor-id descriptor))
                   (existing (catalog-find-descriptor catalog id)))
              (cond
                ((and existing
                      (not (eq (plugin-descriptor-source-type existing)
                               +plugin-source-type-built-in+)))
                 (error 'invalid-core-plugin-catalog
                        :code :bootstrap/bundle-error
                        :plugin-id id
                        :reason (format nil "Built-in core plugin ~S conflicts with external descriptor in the host catalog." id)))
                ((null existing)
                 (catalog-register-descriptor catalog descriptor)))
              (%validate-descriptor-protected-services descriptor nil)
              (unless (member id loaded :test #'eq)
                (catalog-load-plugin catalog id :kernel kernel)
                (push id loaded))))
          (setf (%bootstrap-host-loaded-plugin-ids host) loaded)
          (when (member (bootstrap-host-state host) '(:created :plugins-loaded)
                        :test #'eq)
            (setf (bootstrap-host-state host) :plugins-loaded))
          descriptors)
      (error (condition)
        (setf (%bootstrap-host-loaded-plugin-ids host) loaded)
        (%bootstrap-cleanup-failed-host
         host (%bootstrap-condition-issues condition :bundle-load))
        (error condition)))))

(defun %bootstrap-adopt-plugin-tree (host tree)
  "Replace HOST's effective profile plugin tree with TREE and return it.

Host composition uses this to record runtime-derived plugin row config and
built-in bundle rows before activation so diagnostics inspect the same tree
that is activated."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host '%bootstrap-adopt-plugin-tree)
  (%bootstrap-require-not-failed host '%bootstrap-adopt-plugin-tree)
  (unless (listp tree)
    (error 'bootstrap-plugin-tree-error
           :reason "Plugin tree must be a list."))
  (setf (%bootstrap-host-active-plugin-tree host) (copy-tree tree))
  (bootstrap-host-active-plugin-tree host))

(defun %bootstrap-activate-plugin-tree
    (host &key (plugin-tree nil plugin-tree-supplied-p) (start t))
  "Activate the effective profile plugin TREE on HOST.

Rows are loaded by plugin id rather than row order; dependency and service
activation order is delegated to the kernel's plugin tree startup. Disabled
rows are not loaded. Row :CONFIG is passed as factory initargs. When START is
true (default), HOST is started after all active rows load and the returned
report includes the kernel's service-driven start order and waiting/degraded
state."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host '%bootstrap-activate-plugin-tree)
  (%bootstrap-require-not-failed host '%bootstrap-activate-plugin-tree)
  (let* ((tree (if plugin-tree-supplied-p
                   plugin-tree
                   (bootstrap-host-active-plugin-tree host)))
         (catalog (bootstrap-host-catalog host))
         (kernel (bootstrap-host-kernel host))
         (core-catalog (bootstrap-host-core-catalog host))
         (loaded (%bootstrap-host-loaded-plugin-ids host)))
    (unless (listp tree)
      (error 'bootstrap-plugin-tree-error
             :reason "Bootstrap host has no effective plugin tree to activate."))
    (let* ((rows (remove-if-not
                  (lambda (row)
                    (and (listp row)
                         (getf row :plugin)
                         (not (getf row :disabled))
                         (or (not (config-plist-key-p row :active-p))
                             (getf row :active-p))))
                  (bootstrap-plugin-tree-rows tree)))
           (trusted-plugin-ids (%tree-trusted-plugin-ids tree))
           (ordered-rows
             (sort (copy-list rows)
                   #'string<
                   :key (lambda (row) (symbol-name (getf row :plugin))))))
      (handler-case
          (progn
            (%bootstrap-ensure-diagnostics-ok host :stage :activation)
            (dolist (row ordered-rows)
              (let* ((row-id (getf row :id))
                     (plugin-id (getf row :plugin))
                     (config (copy-tree (getf row :config)))
                     (core-descriptor
                       (core-plugin-catalog-find-descriptor core-catalog
                                                            plugin-id))
                     (existing (catalog-find-descriptor catalog plugin-id)))
                (when (and core-descriptor existing
                           (not (eq (plugin-descriptor-source-type existing)
                                    +plugin-source-type-built-in+)))
                  (error 'bootstrap-plugin-tree-error
                         :row-id row-id
                         :plugin-id plugin-id
                         :reason (format nil "Built-in plugin ~S conflicts with external descriptor in host catalog."
                                         plugin-id)))
                (unless existing
                  (cond
                    (core-descriptor
                     (catalog-register-descriptor catalog core-descriptor))
                    (t
                     (error 'bootstrap-plugin-tree-error
                            :row-id row-id
                            :plugin-id plugin-id
                            :reason (format nil "Plugin row ~S references unknown plugin ~S."
                                            row-id plugin-id)))))
                (let* ((descriptor (catalog-find-descriptor catalog plugin-id))
                       (binding (getf row :service-binding))
                       (binding-service-id (and binding (getf binding :service)))
                       (trusted-external-p
                         (and (member plugin-id trusted-plugin-ids :test #'eq) t)))
                  (%validate-descriptor-protected-services
                   descriptor trusted-external-p
                   :row-id row-id
                   :binding-service-id binding-service-id)
                  (unless (member plugin-id loaded :test #'eq)
                    (handler-case
                        (progn
                          (catalog-load-plugin catalog plugin-id
                                               :kernel kernel
                                               :initargs config
                                               :trusted-p trusted-external-p)
                          (push plugin-id loaded))
                      (bootstrap-protected-service-error (condition)
                        (error condition))
                      (bootstrap-plugin-tree-error (condition)
                        (error condition))
                      (error (condition)
                        (error 'bootstrap-plugin-tree-error
                               :row-id row-id
                               :plugin-id plugin-id
                               :reason (format nil "Could not load plugin ~S for row ~S: ~A"
                                               plugin-id row-id condition))))))))
            (setf (%bootstrap-host-loaded-plugin-ids host) loaded)
            (when (member (bootstrap-host-state host) '(:created :plugins-loaded)
                          :test #'eq)
              (setf (bootstrap-host-state host) :plugins-loaded))
            (when start
              (bootstrap-start host))
            (let* ((health (kernel-health-check kernel))
                   (waiting (copy-list (getf health :waiting-plugins)))
                   (degraded (copy-list (getf health :degraded-plugins)))
                   (runtime-tree (bootstrap-plugin-tree host)))
              (list :ok t
                    :active-row-ids (mapcar (lambda (row) (getf row :id))
                                            ordered-rows)
                    :loaded-plugin-ids (copy-list loaded)
                    :started-p (and start t)
                    :start-order (getf runtime-tree :start-order)
                    :waiting-plugin-ids waiting
                    :degraded-plugin-ids degraded
                    :plugin-tree (copy-tree tree))))
        (error (condition)
          (setf (%bootstrap-host-loaded-plugin-ids host) loaded)
          (%bootstrap-cleanup-failed-host
           host (%bootstrap-condition-issues condition :activation))
          (error condition))))))

(defun bootstrap-start (host)
  "Start HOST's kernel/plugin tree and return HOST.

Idempotent when already started. Signals BOOTSTRAP-STATE-ERROR for shut-down
or failed hosts and re-signals kernel start failures after marking the host
failed."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-start)
  (%bootstrap-require-not-failed host 'bootstrap-start)
  (case (bootstrap-host-state host)
    (:started host)
    ((:created :plugins-loaded)
     (let ((kernel (bootstrap-host-kernel host)))
       (handler-case
           (progn
             (%bootstrap-ensure-diagnostics-ok host :stage :start)
             (unless (kernel-running-p kernel)
               (kernel-start kernel))
             (%bootstrap-ensure-diagnostics-ok host :stage :start)
             (setf (bootstrap-host-state host) :started)
             host)
         (bootstrap-fail-fast-error (condition)
           (%bootstrap-cleanup-failed-host
            host (bootstrap-error-issues condition))
           (error condition))
         (error (condition)
           (let ((issue
                   (%bootstrap-diagnostic-issue
                    :bootstrap/partial-startup
                    (format nil "Bootstrap startup failed and was rolled back: ~A"
                            condition)
                    :stage :start
                    :reason :start-failed
                    :detail (princ-to-string condition))))
             (%bootstrap-cleanup-failed-host host (list issue))
             (error 'bootstrap-fail-fast-error
                    :code :bootstrap/partial-startup
                    :stage :start
                    :issues (list issue)
                    :reason (format nil "~A: ~A"
                                    :bootstrap/partial-startup
                                    (getf issue :message))))))))
    (otherwise
     (error 'bootstrap-state-error
            :operation 'bootstrap-start
            :state (bootstrap-host-state host)
            :reason "Bootstrap host cannot be started in its current state."))))

(defun bootstrap-shutdown (host)
  "Shut down HOST's plugin tree in reverse dependency order and return HOST.

Idempotent after shutdown. Kernel stop errors are re-signaled after the host
state is marked shut down."
  (check-type host bootstrap-host)
  (if (bootstrap-shutdown-p host)
      host
      (let ((error-condition nil))
        (unwind-protect
             (handler-case
                 (let ((kernel (bootstrap-host-kernel host)))
                   (when (kernel-running-p kernel)
                     (kernel-stop kernel)))
               (error (condition)
                 (setf error-condition condition)))
          (let ((entries (%bootstrap-host-host-services host)))
            (setf (%bootstrap-host-host-services host) nil)
            (dispose-scope-resources
             (mapcar (lambda (entry) (getf entry :effect)) entries)))
          (with-lock ((%bootstrap-host-lock host))
            (setf (bootstrap-host-state host) :shutdown
                  (bootstrap-host-mode host) nil
                  (%bootstrap-host-mode-services host) nil)))
        (if error-condition
            (error error-condition)
            host))))

(defun bootstrap-host-mode-history (host)
  "Return HOST's launched mode history in chronological order."
  (check-type host bootstrap-host)
  (reverse (copy-list (%bootstrap-host-mode-history host))))

(defun bootstrap-plugin-tree (host)
  "Return a detached inspectable description of HOST's plugin tree."
  (check-type host bootstrap-host)
  (let ((kernel (bootstrap-host-kernel host))
        (catalog (bootstrap-host-catalog host))
        (diagnostics (bootstrap-host-diagnostics host :stage :inspect)))
    (list :state (bootstrap-host-state host)
          :mode (bootstrap-host-mode host)
          :mode-history (bootstrap-host-mode-history host)
          :kernel-state (kernel-state kernel)
          :composition (let ((composition (bootstrap-host-active-composition host)))
                         (and composition (composition-id composition)))
          :core-plugin-ids
          (core-plugin-catalog-plugin-ids (bootstrap-host-core-catalog host))
          :core-bundle-ids
          (core-plugin-catalog-bundle-ids (bootstrap-host-core-catalog host))
          :catalog
          (mapcar (lambda (descriptor)
                    (list :id (plugin-descriptor-id descriptor)
                          :system (plugin-descriptor-system descriptor)
                          :version (plugin-descriptor-version descriptor)))
                  (catalog-descriptors catalog))
          :plugins
          (mapcar (lambda (plugin)
                    (list :id (plugin-id plugin)
                          :status (plugin-state plugin)
                          :version (plugin-version plugin)
                          :dependencies (copy-list (plugin-required-dependencies plugin))))
                  (kernel-plugins kernel))
          :start-order (copy-list (kernel-snapshot-start-order
                                   (make-kernel-snapshot kernel)))
          :diagnostics diagnostics
          :issues (copy-tree (getf diagnostics :issues)))))

(defun bootstrap-host-health (host)
  "Return bootstrap host state, plugin tree, diagnostics, and kernel health for HOST."
  (check-type host bootstrap-host)
  (let* ((diagnostics (bootstrap-host-diagnostics host :stage :health))
         (kernel-health (kernel-health-check (bootstrap-host-kernel host)))
         (composition (bootstrap-host-active-composition host))
         (lock (bootstrap-host-composition-lock-manifest host))
         (plan (bootstrap-host-composition-plan host)))
    (list :ok (and (not (eq (bootstrap-host-state host) :failed))
                   (getf diagnostics :ok)
                   (getf kernel-health :ok))
          :bootstrap-state (bootstrap-host-state host)
          :mode (bootstrap-host-mode host)
          :plugin-tree (or (and plan (composition-plan-plugin-tree plan))
                           (and composition (composition-plugin-tree composition))
                           (bootstrap-plugin-tree host))
          :composition (when composition
                         (list :id (composition-id composition)
                               :state (composition-state composition)
                               :profile-version
                               (composition-profile-version composition)
                               :environment-name
                               (composition-environment-name composition)
                               :activation-order
                               (composition-activation-order composition)
                               :governance (composition-governance-report composition)
                               :lock-manifest
                               (and lock
                                    (composition-lock-manifest-to-plist lock))))
          :kernel-health kernel-health
          :diagnostics diagnostics
          :issues (copy-tree (getf diagnostics :issues)))))

(defun %normalize-bootstrap-service-specs (services)
  "Normalize SERVICE specifications into (:ID ... :CONTRACT-VERSION ...) entries.

SERVICES may be NIL or a list of service id symbols optionally followed by a
required contract version string (for example (:HOST/RUNTIME \"1.0\"
:HOST/SESSION-BACKEND)). Version NIL or omitted accepts any contract version."
  (unless (or (null services) (listp services))
    (error 'bootstrap-service-error
           :reason (format nil "Service specifications must be a list, got ~S."
                           services)))
  (let ((remaining (copy-list services))
        (seen '())
        (specs '()))
    (loop while remaining
          for id = (pop remaining)
          do (unless (and id (symbolp id))
               (error 'bootstrap-service-error
                      :reason (format nil "Service specification id must be a non-nil symbol, got ~S."
                                      id)))
             (when (member id seen :test #'eq)
               (error 'bootstrap-service-error
                      :service-id id
                      :reason "Duplicate service specification."))
             (push id seen)
             (let ((version nil))
               (when (and remaining
                          (or (stringp (first remaining))
                              (null (first remaining))))
                 (setf version (pop remaining)))
               (push (list :id id :contract-version version) specs)))
    (nreverse specs)))

(defun %bootstrap-host-service-entry (host service-id)
  (find service-id (%bootstrap-host-host-services host)
        :key (lambda (entry) (getf entry :id))
        :test #'eq))

(defun bootstrap-host-service-ids (host)
  "Return service ids registered on HOST through the bootstrap service API."
  (check-type host bootstrap-host)
  (mapcar (lambda (entry) (getf entry :id))
          (copy-list (%bootstrap-host-host-services host))))

(defun bootstrap-service-bound-p (host service-id)
  "Return true when SERVICE-ID is bound in HOST's kernel service registry."
  (check-type host bootstrap-host)
  (not (null (service-registry-find (kernel-service-registry
                                     (bootstrap-host-kernel host))
                                    service-id))))

(defun bootstrap-register-service
    (host service-id &key (value nil value-supplied-p)
                         factory dependencies inject
                         (scope :singleton) (contract-version "1.0")
                         owner replace)
  "Register SERVICE-ID in HOST's kernel service registry and return its effect.

The service definition is resolved through the kernel service registry, so
mode launchers and plugins can inject it. VALUE supplies a constant service;
FACTORY is called with (DEPENDENCY-PLIST CONTEXT). Exactly one is required,
matching SERVICE-REGISTRY-REGISTER. REPLACE true replaces a service previously
registered through this bootstrap host API; replacing a service owned by a
plugin is rejected."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-register-service)
  (%bootstrap-require-not-failed host 'bootstrap-register-service)
  (unless (and service-id (symbolp service-id))
    (error 'bootstrap-service-error
           :service-id service-id
           :reason "Bootstrap host service id must be a non-nil symbol."))
  (unless (%valid-dotted-version-p contract-version)
    (error 'bootstrap-service-error
           :service-id service-id
           :reason (format nil "Service contract version must be a dotted numeric string, got ~S."
                           contract-version)))
  (let* ((registry (kernel-service-registry (bootstrap-host-kernel host)))
         (existing (service-registry-find registry service-id))
         (entry (%bootstrap-host-service-entry host service-id)))
    (when existing
      (unless replace
        (error 'bootstrap-service-error
               :service-id service-id
               :reason "Service is already bound in the bootstrap host kernel registry."))
      (unless entry
        (error 'bootstrap-service-error
               :service-id service-id
               :reason "Cannot replace a service not registered through the bootstrap host."))
      (setf (%bootstrap-host-host-services host)
            (remove entry (%bootstrap-host-host-services host) :test #'eq))
      (scope-resource-dispose (getf entry :effect)))
    (let* ((arguments
             (append (list :dependencies dependencies
                           :inject inject
                           :factory factory
                           :scope scope
                           :owner owner
                           :contract-version contract-version)
                     (when value-supplied-p
                       (list :value value))))
           (effect
             (apply #'service-registry-register registry service-id arguments)))
      (setf (%bootstrap-host-host-services host)
            (append (%bootstrap-host-host-services host)
                    (list (list :id service-id :effect effect))))
      effect)))

(defun bootstrap-unregister-service (host service-id)
  "Unregister a host-registered service SERVICE-ID from HOST and return true when removed."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-unregister-service)
  (let ((entry (%bootstrap-host-service-entry host service-id)))
    (when entry
      (setf (%bootstrap-host-host-services host)
            (remove entry (%bootstrap-host-host-services host) :test #'eq))
      (scope-resource-dispose (getf entry :effect))
      t)))

(defun %bootstrap-resolve-service-or-error
    (host service-id contract-version mode)
  (let* ((registry (kernel-service-registry (bootstrap-host-kernel host)))
         (definition (service-registry-find registry service-id)))
    (unless definition
      (error 'bootstrap-service-error
             :code :bootstrap/missing-service
             :issues (list (%bootstrap-diagnostic-issue
                            :bootstrap/missing-service
                            (format nil "Service ~S is not registered." service-id)
                            :service-id service-id
                            :required-contract-version contract-version
                            :reason :provider-missing))
             :service-id service-id
             :required-contract-version contract-version
             :mode mode
             :reason "Service is not registered."))
    (let ((available (service-definition-contract-version definition)))
      (when (and contract-version
                 (not (%bootstrap-service-contract-version-compatible-p
                       available contract-version)))
        (error 'bootstrap-service-error
               :code :bootstrap/provider-incompatible
               :issues (list (%bootstrap-diagnostic-issue
                              :bootstrap/provider-incompatible
                              (format nil "Service ~S contract ~A is incompatible with required ~A."
                                      service-id available contract-version)
                              :service-id service-id
                              :available-contract-version available
                              :required-contract-version contract-version
                              :reason :contract-version-incompatible))
               :service-id service-id
               :required-contract-version contract-version
               :available-contract-version available
               :mode mode
               :reason "Service contract version is incompatible.")))
    (handler-case
        (service-registry-resolve registry service-id
                                  :context (bootstrap-host-context host))
      (bootstrap-service-error (condition)
        (error condition))
      (error (condition)
        (error 'bootstrap-service-error
               :code :bootstrap/missing-service
               :issues (list (%bootstrap-diagnostic-issue
                              :bootstrap/missing-service
                              (format nil "Service ~S resolution failed: ~A"
                                      service-id condition)
                              :service-id service-id
                              :required-contract-version contract-version
                              :reason :resolution-failed
                              :detail (princ-to-string condition)))
               :service-id service-id
               :required-contract-version contract-version
               :mode mode
               :reason (format nil "Service resolution failed: ~A" condition))))))

(defun bootstrap-resolve-service (host service-id &key contract-version)
  "Resolve SERVICE-ID from HOST's kernel service registry.

Signals BOOTSTRAP-SERVICE-ERROR when missing, contract-incompatible, or when
resolution fails."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-resolve-service)
  (%bootstrap-require-not-failed host 'bootstrap-resolve-service)
  (%bootstrap-resolve-service-or-error host service-id contract-version nil))

(defun %bootstrap-resolve-normalized-services (host specs mode)
  (loop for spec in specs
        append (list (getf spec :id)
                     (%bootstrap-resolve-service-or-error
                      host (getf spec :id)
                      (getf spec :contract-version)
                      mode))))

(defun bootstrap-resolve-services (host services &key mode)
  "Resolve SERVICES specifications through HOST and return a service-id/value plist."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-resolve-services)
  (%bootstrap-require-not-failed host 'bootstrap-resolve-services)
  (%bootstrap-resolve-normalized-services
   host (%normalize-bootstrap-service-specs services) mode))

(defun bootstrap-host-mode-services (host)
  "Return the service plist resolved for HOST's most recent mode launch."
  (check-type host bootstrap-host)
  (copy-tree (%bootstrap-host-mode-services host)))

(defun %normalize-bootstrap-mode (mode)
  (cond
    ((keywordp mode) mode)
    ((and (stringp mode) (plusp (length mode)))
     (intern (string-upcase (substitute #\- #\_ mode)) :keyword))
    ((and (symbolp mode) mode)
     (intern (string-upcase (substitute #\- #\_ (symbol-name mode))) :keyword))
    (t
     (error 'bootstrap-mode-error
            :mode mode
            :reason "Mode must be a non-nil symbol, keyword, or non-empty string."))))

(defun bootstrap-register-mode (host mode launcher &key replace services)
  "Register LAUNCHER for MODE on HOST and return LAUNCHER.

LAUNCHER is called as (LAUNCHER HOST ARGUMENTS). SERVICES declares service
specifications resolved through the host before the launcher runs. Existing
registrations signal BOOTSTRAP-MODE-ERROR unless REPLACE is true."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-register-mode)
  (let ((normalized (%normalize-bootstrap-mode mode))
        (normalized-services
          (%normalize-bootstrap-service-specs services)))
    (unless (or (functionp launcher)
                (and (symbolp launcher) (fboundp launcher)))
      (error 'bootstrap-mode-error
             :mode normalized
             :reason "Mode launcher must be a function designator."))
    (with-lock ((%bootstrap-host-lock host))
      (let ((existing (gethash normalized
                               (%bootstrap-host-mode-launchers host))))
        (when (and existing (not replace))
          (error 'bootstrap-mode-error
                 :mode normalized
                 :reason "Mode is already registered."))
        (setf (gethash normalized (%bootstrap-host-mode-launchers host))
              launcher
              (gethash normalized (%bootstrap-host-mode-requirements host))
              normalized-services)))
    launcher))

(defun bootstrap-mode-required-services (host mode)
  "Return MODE's registered service specifications on HOST."
  (check-type host bootstrap-host)
  (let ((normalized (%normalize-bootstrap-mode mode)))
    (with-lock ((%bootstrap-host-lock host))
      (copy-tree (gethash normalized (%bootstrap-host-mode-requirements host))))))

(defun bootstrap-unregister-mode (host mode)
  "Remove MODE from HOST's mode launchers and requirements, returning true when removed."
  (check-type host bootstrap-host)
  (let ((normalized (%normalize-bootstrap-mode mode)))
    (with-lock ((%bootstrap-host-lock host))
      (let ((launchers (%bootstrap-host-mode-launchers host))
            (requirements (%bootstrap-host-mode-requirements host)))
        (when (nth-value 1 (gethash normalized launchers))
          (remhash normalized launchers)
          (remhash normalized requirements)
          t)))))

(defun bootstrap-mode-registered-p (host mode)
  "Return true when MODE has a registered launcher on HOST."
  (check-type host bootstrap-host)
  (let ((normalized (%normalize-bootstrap-mode mode)))
    (with-lock ((%bootstrap-host-lock host))
      (and (gethash normalized (%bootstrap-host-mode-launchers host)) t))))

(defun bootstrap-launch-mode
    (host mode &key launcher arguments (services nil services-supplied-p))
  "Launch host MODE through HOST and return the launcher's values.

LAUNCHER defaults to the mode registered with BOOTSTRAP-REGISTER-MODE and is
called as (LAUNCHER HOST ARGUMENTS). SERVICES overrides the mode's registered
service specifications; each service is resolved through the host and exposed
via BOOTSTRAP-HOST-MODE-SERVICES while the launcher runs. HOST's current mode
and chronological mode history are updated for the duration of the launch; a
failing launcher or service resolution restores the previous mode before
re-signaling."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-launch-mode)
  (%bootstrap-require-not-failed host 'bootstrap-launch-mode)
  (let* ((normalized (%normalize-bootstrap-mode mode))
         (effective-launcher
           (or launcher
               (with-lock ((%bootstrap-host-lock host))
                 (gethash normalized (%bootstrap-host-mode-launchers host)))))
         (service-specs
           (if services-supplied-p
               (%normalize-bootstrap-service-specs services)
               (bootstrap-mode-required-services host normalized)))
         (resolved-services
           (when service-specs
             (%bootstrap-resolve-normalized-services
              host service-specs normalized)))
         (previous-mode nil)
         (previous-services nil))
    (unless (or (functionp effective-launcher)
                (and (symbolp effective-launcher)
                     (fboundp effective-launcher)))
      (error 'bootstrap-mode-error
             :mode normalized
             :reason "No mode launcher is registered or supplied."))
    (with-lock ((%bootstrap-host-lock host))
      (setf previous-mode (bootstrap-host-mode host)
            previous-services (%bootstrap-host-mode-services host)
            (bootstrap-host-mode host) normalized
            (%bootstrap-host-mode-services host) resolved-services)
      (push normalized (%bootstrap-host-mode-history host)))
    (handler-case
        (funcall effective-launcher host arguments)
      (error (condition)
        (with-lock ((%bootstrap-host-lock host))
          (setf (bootstrap-host-mode host) previous-mode
                (%bootstrap-host-mode-services host) previous-services)
          (setf (%bootstrap-host-mode-history host)
                (rest (%bootstrap-host-mode-history host))))
        (error condition)))))
