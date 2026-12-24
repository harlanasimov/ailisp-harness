(in-package #:ailh-boot)

(defclass bootstrap-host ()
  ((context :initarg :context :reader bootstrap-host-context)
   (kernel :initarg :kernel :reader bootstrap-host-kernel)
   (catalog :initarg :catalog :accessor bootstrap-host-catalog)
   (core-catalog :initarg :core-catalog :initform nil
                 :reader bootstrap-host-core-catalog)
   (profile :initarg :profile :initform nil :reader bootstrap-host-profile)
   (effective-profile :initarg :effective-profile :initform nil
                      :reader bootstrap-host-effective-profile)
   (profile-plugin-tree :initarg :profile-plugin-tree :initform nil
                        :reader bootstrap-host-profile-plugin-tree)
   (profile-path :initarg :profile-path :initform nil
                 :reader bootstrap-host-profile-path)
   (composition :initarg :composition :initform nil
                :reader bootstrap-host-composition)
   (plugin-directories :initarg :plugin-directories :initform '()
                       :accessor bootstrap-host-plugin-directories)
   (loaded-plugin-ids :initform '()
                      :accessor %bootstrap-host-loaded-plugin-ids)
   (state :initform :created :accessor bootstrap-host-state)
   (mode :initform nil :accessor bootstrap-host-mode)
   (mode-history :initform '() :accessor %bootstrap-host-mode-history)
   (mode-launchers :initform (make-hash-table :test #'eq)
                   :reader %bootstrap-host-mode-launchers)
   (lock :initform (make-lock :name "bootstrap-host")
         :reader %bootstrap-host-lock))
  (:documentation "Capability-free bootstrap host owning a context, kernel, plugin catalog, plugin tree lifecycle, and host-mode launchers.

Capability-specific runtime, session, control, and protocol objects are
attached by outer host layers; this class only creates the kernel/context/
catalog, resolves profiles/bundles/patches, boots/shuts down plugins in
dependency order, and launches registered host modes."))

(defun make-bootstrap-host
    (&key context kernel config profile effective-profile profile-path composition
          profile-plugin-tree (plugin-directories '()) catalog core-catalog)
  "Create and return a BOOTSTRAP-HOST.

When PROFILE is a BOOTSTRAP-PROFILE its effective values, path, composition,
and plugin directories are used as defaults. CONTEXT/KERNEL default to a fresh
context and a kernel bound to it; CATALOG defaults to an empty plugin catalog."
  (let* ((boot-profile-p (bootstrap-profile-p profile))
         (effective (or effective-profile
                        (and boot-profile-p
                             (bootstrap-profile-effective profile))))
         (path (or profile-path
                   (and boot-profile-p
                        (bootstrap-profile-path profile))))
         (composition-name (or composition
                               (and boot-profile-p
                                     (bootstrap-profile-name profile))))
         (directories (or plugin-directories
                          (and boot-profile-p
                               (bootstrap-profile-plugin-directories profile))))
         (resolved-context
           (or context
               (and kernel (kernel-context kernel))
               (make-context)))
         (resolved-kernel
           (or kernel
               (make-kernel :context resolved-context :config config))))
    (when (and kernel (not (eq resolved-context (kernel-context kernel))))
      (error 'bootstrap-error
             :reason "Bootstrap host CONTEXT must match the supplied KERNEL context."))
    (when (and core-catalog (not (typep core-catalog 'core-plugin-catalog)))
      (error 'invalid-core-plugin-catalog
             :reason "Bootstrap host core catalog must be a CORE-PLUGIN-CATALOG."))
    (make-instance 'bootstrap-host
                   :context resolved-context
                   :kernel resolved-kernel
                   :catalog (or catalog (make-plugin-catalog))
                   :core-catalog (or core-catalog (default-core-plugin-catalog))
                   :profile profile
                   :effective-profile effective
                   :profile-plugin-tree (and profile-plugin-tree
                                             (copy-tree profile-plugin-tree))
                   :profile-path path
                   :composition composition-name
                   :plugin-directories (copy-list directories))))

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

(defun bootstrap-load-plugins (host &key directories)
  "Discover and load plugins into HOST's plugin catalog and kernel.

When DIRECTORIES is supplied it replaces the host plugin directories. Loading
is idempotent for already loaded plugin ids. Returns HOST."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-load-plugins)
  (%bootstrap-require-not-failed host 'bootstrap-load-plugins)
  (when directories
    (setf (bootstrap-host-plugin-directories host) (copy-list directories)))
  (let ((catalog (bootstrap-host-catalog host))
        (kernel (bootstrap-host-kernel host))
        (loaded (%bootstrap-host-loaded-plugin-ids host)))
    (dolist (directory (bootstrap-host-plugin-directories host))
      (dolist (descriptor (discover-plugin-descriptors directory))
        (let ((id (plugin-descriptor-id descriptor)))
          (unless (catalog-find-descriptor catalog id)
            (catalog-register-descriptor catalog descriptor)))))
    (handler-case
        (dolist (descriptor (catalog-descriptors catalog))
          (let ((id (plugin-descriptor-id descriptor)))
            (unless (member id loaded :test #'eq)
              (catalog-load-plugin catalog id :kernel kernel)
              (push id loaded))))
      (error (condition)
        (setf (%bootstrap-host-loaded-plugin-ids host) loaded
              (bootstrap-host-state host) :failed)
        (error condition)))
    (setf (%bootstrap-host-loaded-plugin-ids host) loaded)
    (when (member (bootstrap-host-state host) '(:created :plugins-loaded)
                  :test #'eq)
      (setf (bootstrap-host-state host) :plugins-loaded))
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
         (descriptors
           (apply #'assemble-core-plugin-bundles
                  core-catalog
                  :disabled-bundles disabled-bundles
                  (when bundles-supplied-p
                    (list :bundles bundles))))
         (catalog (bootstrap-host-catalog host))
         (kernel (bootstrap-host-kernel host))
         (loaded (%bootstrap-host-loaded-plugin-ids host)))
    (handler-case
        (dolist (descriptor descriptors)
          (let* ((id (plugin-descriptor-id descriptor))
                 (existing (catalog-find-descriptor catalog id)))
            (cond
              ((and existing
                    (not (eq (plugin-descriptor-source-type existing)
                             +plugin-source-type-built-in+)))
               (error 'invalid-core-plugin-catalog
                      :plugin-id id
                      :reason (format nil "Built-in core plugin ~S conflicts with external descriptor in the host catalog." id)))
              ((null existing)
               (catalog-register-descriptor catalog descriptor)))
            (unless (member id loaded :test #'eq)
              (catalog-load-plugin catalog id :kernel kernel)
              (push id loaded))))
      (error (condition)
        (setf (%bootstrap-host-loaded-plugin-ids host) loaded
              (bootstrap-host-state host) :failed)
        (error condition)))
    (setf (%bootstrap-host-loaded-plugin-ids host) loaded)
    (when (member (bootstrap-host-state host) '(:created :plugins-loaded)
                  :test #'eq)
      (setf (bootstrap-host-state host) :plugins-loaded))
    descriptors))

(defun %bootstrap-register-external-descriptors (host)
  (let ((catalog (bootstrap-host-catalog host)))
    (dolist (directory (bootstrap-host-plugin-directories host))
      (dolist (descriptor (discover-plugin-descriptors directory))
        (let ((id (plugin-descriptor-id descriptor)))
          (unless (catalog-find-descriptor catalog id)
            (catalog-register-descriptor catalog descriptor)))))))

(defun bootstrap-activate-plugin-tree
    (host &key (plugin-tree nil plugin-tree-supplied-p) (start t))
  "Activate the effective profile plugin TREE on HOST.

Rows are loaded by plugin id rather than row order; dependency and service
activation order is delegated to the kernel's plugin tree startup. Disabled
rows are not loaded. Row :CONFIG is passed as factory initargs. When START is
true (default), HOST is started after all active rows load and the returned
report includes the kernel's service-driven start order and waiting/degraded
state."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-activate-plugin-tree)
  (%bootstrap-require-not-failed host 'bootstrap-activate-plugin-tree)
  (let* ((tree (if plugin-tree-supplied-p
                   plugin-tree
                   (bootstrap-host-profile-plugin-tree host)))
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
           (ordered-rows
             (sort (copy-list rows)
                   #'string<
                   :key (lambda (row) (symbol-name (getf row :plugin))))))
      (handler-case
          (progn
            (%bootstrap-register-external-descriptors host)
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
                (unless (member plugin-id loaded :test #'eq)
                  (handler-case
                      (progn
                        (catalog-load-plugin catalog plugin-id
                                             :kernel kernel
                                             :initargs config)
                        (push plugin-id loaded))
                    (bootstrap-plugin-tree-error (condition)
                      (error condition))
                    (error (condition)
                      (error 'bootstrap-plugin-tree-error
                             :row-id row-id
                             :plugin-id plugin-id
                             :reason (format nil "Could not load plugin ~S for row ~S: ~A"
                                             plugin-id row-id condition)))))))
            (setf (%bootstrap-host-loaded-plugin-ids host) loaded)
            (when (member (bootstrap-host-state host) '(:created :plugins-loaded)
                          :test #'eq)
              (setf (bootstrap-host-state host) :plugins-loaded))
            (when start
              (bootstrap-start host))
            (let* ((plugins (kernel-plugins kernel))
                   (waiting (mapcar #'plugin-id
                                    (remove-if-not
                                     (lambda (plugin)
                                       (eq (plugin-status plugin) :waiting))
                                     plugins)))
                   (degraded (mapcar #'plugin-id
                                     (remove-if-not
                                      (lambda (plugin)
                                        (eq (plugin-status plugin) :degraded))
                                      plugins)))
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
          (setf (%bootstrap-host-loaded-plugin-ids host) loaded
                (bootstrap-host-state host) :failed)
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
             (unless (kernel-running-p kernel)
               (kernel-start kernel))
             (setf (bootstrap-host-state host) :started)
             host)
         (error (condition)
           (setf (bootstrap-host-state host) :failed)
           (error condition)))))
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
          (with-lock ((%bootstrap-host-lock host))
            (setf (bootstrap-host-state host) :shutdown
                  (bootstrap-host-mode host) nil)))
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
        (catalog (bootstrap-host-catalog host)))
    (list :state (bootstrap-host-state host)
          :mode (bootstrap-host-mode host)
          :mode-history (bootstrap-host-mode-history host)
          :kernel-state (kernel-state kernel)
          :profile-path (let ((path (bootstrap-host-profile-path host)))
                          (and path (namestring path)))
          :composition (bootstrap-host-composition host)
          :core-plugin-ids
          (core-plugin-catalog-plugin-ids (bootstrap-host-core-catalog host))
          :core-bundle-ids
          (core-plugin-catalog-bundle-ids (bootstrap-host-core-catalog host))
          :plugin-directories
          (mapcar (lambda (directory)
                    (namestring (uiop:ensure-directory-pathname directory)))
                  (bootstrap-host-plugin-directories host))
          :catalog
          (mapcar (lambda (descriptor)
                    (list :id (plugin-descriptor-id descriptor)
                          :system (plugin-descriptor-system descriptor)
                          :version (plugin-descriptor-version descriptor)))
                  (catalog-descriptors catalog))
          :plugins
          (mapcar (lambda (plugin)
                    (list :id (plugin-id plugin)
                          :status (plugin-status plugin)
                          :version (plugin-version plugin)
                          :dependencies (copy-list (plugin-depends-on plugin))))
                  (kernel-plugins kernel))
          :start-order (copy-list (kernel-snapshot-start-order
                                   (make-kernel-snapshot kernel))))))

(defun bootstrap-host-health (host)
  "Return bootstrap host state, plugin tree, and kernel health for HOST."
  (check-type host bootstrap-host)
  (list :bootstrap-state (bootstrap-host-state host)
        :mode (bootstrap-host-mode host)
        :plugin-tree (bootstrap-plugin-tree host)
        :kernel-health (kernel-health-check (bootstrap-host-kernel host))))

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

(defun bootstrap-register-mode (host mode launcher &key replace)
  "Register LAUNCHER for MODE on HOST and return LAUNCHER.

LAUNCHER is called as (LAUNCHER HOST ARGUMENTS). Existing registrations signal
BOOTSTRAP-MODE-ERROR unless REPLACE is true."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-register-mode)
  (let ((normalized (%normalize-bootstrap-mode mode)))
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
              launcher)))
    launcher))

(defun bootstrap-unregister-mode (host mode)
  "Remove MODE from HOST's mode launchers, returning true when removed."
  (check-type host bootstrap-host)
  (let ((normalized (%normalize-bootstrap-mode mode)))
    (with-lock ((%bootstrap-host-lock host))
      (let ((launchers (%bootstrap-host-mode-launchers host)))
        (when (nth-value 1 (gethash normalized launchers))
          (remhash normalized launchers)
          t)))))

(defun bootstrap-mode-registered-p (host mode)
  "Return true when MODE has a registered launcher on HOST."
  (check-type host bootstrap-host)
  (let ((normalized (%normalize-bootstrap-mode mode)))
    (with-lock ((%bootstrap-host-lock host))
      (and (gethash normalized (%bootstrap-host-mode-launchers host)) t))))

(defun bootstrap-launch-mode (host mode &key launcher arguments)
  "Launch host MODE through HOST and return the launcher's values.

LAUNCHER defaults to the mode registered with BOOTSTRAP-REGISTER-MODE and is
called as (LAUNCHER HOST ARGUMENTS). HOST's current mode and chronological
mode history are updated for the duration of the launch; a failing launcher
restores the previous mode before re-signaling."
  (check-type host bootstrap-host)
  (%bootstrap-require-active host 'bootstrap-launch-mode)
  (%bootstrap-require-not-failed host 'bootstrap-launch-mode)
  (let* ((normalized (%normalize-bootstrap-mode mode))
         (effective-launcher
           (or launcher
               (with-lock ((%bootstrap-host-lock host))
                 (gethash normalized (%bootstrap-host-mode-launchers host)))))
         (previous-mode nil))
    (unless (or (functionp effective-launcher)
                (and (symbolp effective-launcher)
                     (fboundp effective-launcher)))
      (error 'bootstrap-mode-error
             :mode normalized
             :reason "No mode launcher is registered or supplied."))
    (with-lock ((%bootstrap-host-lock host))
      (setf previous-mode (bootstrap-host-mode host)
            (bootstrap-host-mode host) normalized)
      (push normalized (%bootstrap-host-mode-history host)))
    (handler-case
        (funcall effective-launcher host arguments)
      (error (condition)
        (with-lock ((%bootstrap-host-lock host))
          (setf (bootstrap-host-mode host) previous-mode)
          (setf (%bootstrap-host-mode-history host)
                (rest (%bootstrap-host-mode-history host))))
        (error condition)))))
