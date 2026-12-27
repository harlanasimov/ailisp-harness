(in-package #:ailh-management)

;;; Local plugin store: install/list/remove/why/doctor/reload/restart

(defun default-plugin-directory ()
  "Return the preferred per-user plugin directory.

Resolves the plugins/ subdirectory of USER-DATA-DIRECTORY, which uses
$XDG_DATA_HOME/ailisp-harness/ when XDG_DATA_HOME is a valid absolute path and
the default per-user data directory otherwise."
  (merge-pathnames "plugins/"
                   (user-data-directory "ailisp-harness")))

(defun default-plugin-directories ()
  "Return candidate default per-user plugin directories in priority order.

The preferred directory from DEFAULT-PLUGIN-DIRECTORY comes first; existing
XDG fallback and default per-user data directories are also included so plugin
discovery supports both locations."
  (mapcar (lambda (directory)
            (merge-pathnames "plugins/" directory))
          (user-data-directories "ailisp-harness")))

(defclass plugin-store ()
  ((directory :initarg :directory :reader plugin-store-directory)
   (directories :initarg :directories :initform nil
                :accessor %plugin-store-directory-list))
  (:documentation "Local plugin installation directory plus optional read-only discovery directories."))

(defun make-plugin-store (&key (directory (default-plugin-directory))
                               (extra-directories '())
                               (directories nil))
  "Create a validated local plugin store.
DIRECTORY is the primary install/remove directory; EXTRA-DIRECTORIES (or
DIRECTORIES) are additional discovery-only directories."
  (unless (or (stringp directory) (pathnamep directory))
    (error 'invalid-plugin-store
           :reason (format nil "Plugin store directory must be a path, got ~S." directory)))
  (let* ((primary (uiop:ensure-directory-pathname
                   (if (pathnamep directory)
                       directory
                       (merge-pathnames directory (uiop:getcwd)))))
         (extras (mapcar (lambda (item)
                           (unless (or (stringp item) (pathnamep item))
                             (error 'invalid-plugin-store
                                    :reason (format nil "Plugin directory must be a path, got ~S." item)))
                           (uiop:ensure-directory-pathname
                            (if (pathnamep item)
                                item
                                (merge-pathnames item (uiop:getcwd)))))
                         (or directories extra-directories))))
    (make-instance 'plugin-store
                   :directory primary
                   :directories (remove-duplicates
                                 (cons primary extras)
                                 :test (lambda (left right)
                                         (string= (namestring left)
                                                  (namestring right)))))))

(defun %plugin-id-directory-name (id)
  (let ((raw (cond
               ((symbolp id) (symbol-name id))
               ((stringp id) id)
               (t nil))))
    (unless (and raw (plusp (length raw)))
      (error 'invalid-plugin-store
             :reason (format nil "Plugin id must be a non-empty symbol or string, got ~S." id)))
    (let ((name (string-downcase raw)))
      (unless (every (lambda (char)
                       (or (alphanumericp char)
                           (member char '(#\- #\_) :test #'char=)))
                     name)
        (error 'invalid-plugin-store
               :reason (format nil "Plugin id ~S contains unsupported characters." id)))
      name)))

(defun plugin-store-directories (store)
  "Return a fresh copy of STORE's plugin directories."
  (check-type store plugin-store)
  (copy-list (%plugin-store-directory-list store)))

(defun plugin-store-descriptors (store)
  "Return all descriptors discovered in STORE's directories, rejecting duplicate ids."
  (check-type store plugin-store)
  (let ((descriptors '())
        (seen (make-hash-table :test #'eq)))
    (dolist (directory (plugin-store-directories store) (nreverse descriptors))
      (dolist (descriptor (discover-plugin-descriptors directory))
        (let ((id (plugin-descriptor-id descriptor)))
          (when (nth-value 1 (gethash id seen))
            (error 'invalid-plugin-store
                   :reason (format nil "Duplicate plugin descriptor id ~S across plugin directories."
                                   id)))
          (setf (gethash id seen) t)
          (push descriptor descriptors))))))

(defun plugin-store-find-descriptor (store id)
  "Return the descriptor for plugin ID in STORE, or NIL."
  (let ((keyword (cond
                   ((keywordp id) id)
                   ((symbolp id) (intern (string-upcase (symbol-name id)) :keyword))
                   ((stringp id)
                    (intern (string-upcase (substitute #\- #\_ id)) :keyword))
                   (t nil))))
    (and keyword
         (find keyword (plugin-store-descriptors store)
               :key #'plugin-descriptor-id :test #'eq))))

(defun %ensure-plugin-descriptor (store id &key (signal-class 'plugin-store-error))
  (or (plugin-store-find-descriptor store id)
      (error signal-class
             :reason (format nil "Plugin ~S is not installed in ~A."
                             id (namestring (plugin-store-directory store)))
             :plugin-id id)))

(defun %copy-file-tree (source destination)
  (let ((source-dir (uiop:ensure-directory-pathname source))
        (destination-dir (uiop:ensure-directory-pathname destination)))
    (ensure-directories-exist destination-dir)
    (dolist (file (uiop:directory-files source-dir))
      (unless (uiop:directory-pathname-p file)
        (uiop:copy-file file (merge-pathnames (file-namestring file) destination-dir))))
    (dolist (subdirectory (uiop:subdirectories source-dir))
      (%copy-file-tree subdirectory
                       (merge-pathnames
                        (car (last (pathname-directory subdirectory)))
                        destination-dir)))
    destination-dir))

(defun %plugin-source-manifest (source)
  "Resolve SOURCE to an existing plugin.sexp manifest path."
  (unless (or (stringp source) (pathnamep source))
    (error 'invalid-plugin-store
           :reason (format nil "Plugin source must be a path, got ~S." source)))
  (let* ((resolved (if (pathnamep source)
                       source
                       (merge-pathnames source (uiop:getcwd))))
         (true (handler-case (truename resolved)
                 (error ()
                   (error 'plugin-store-error
                          :reason (format nil "Plugin source ~A does not exist."
                                          resolved)))))
         (source-dir
           (cond
             ((uiop:directory-pathname-p true)
              (uiop:ensure-directory-pathname true))
             ((string-equal (file-namestring true) "plugin.sexp")
              (uiop:pathname-directory-pathname true))
             (t
              (error 'plugin-store-error
                     :reason
                     (format nil "Plugin source ~A must be a directory or plugin.sexp file."
                             resolved)))))
         (manifest (merge-pathnames "plugin.sexp" source-dir)))
    (unless (probe-file manifest)
      (error 'plugin-store-error
             :reason (format nil "Plugin source ~A has no plugin.sexp manifest."
                             source-dir)))
    manifest))

(defun plugin-install (store source &key force)
  "Install a local plugin directory or plugin.sexp into STORE.
SOURCE must contain a valid plugin.sexp manifest. Returns the installed descriptor."
  (check-type store plugin-store)
  (unless (or (stringp source) (pathnamep source))
    (error 'invalid-plugin-store
           :reason (format nil "Plugin source must be a path, got ~S." source)))
  (let* ((resolved (if (pathnamep source)
                       source
                       (merge-pathnames source (uiop:getcwd))))
         (true (handler-case (truename resolved)
                 (error ()
                   (error 'plugin-store-error
                          :reason (format nil "Plugin source ~A does not exist." resolved))))))
    (let* ((source-dir
             (cond
               ((uiop:directory-pathname-p true)
                (uiop:ensure-directory-pathname true))
               ((string-equal (file-namestring true) "plugin.sexp")
                (uiop:pathname-directory-pathname true))
               (t (error 'plugin-store-error
                         :reason (format nil "Plugin source ~A must be a directory or plugin.sexp file."
                                         resolved)))))
           (manifest (merge-pathnames "plugin.sexp" source-dir)))
      (unless (probe-file manifest)
        (error 'plugin-store-error
               :reason (format nil "Plugin source ~A has no plugin.sexp manifest." source-dir)))
      (let ((descriptor (load-plugin-descriptor manifest)))
        (let* ((id (plugin-descriptor-id descriptor))
               (name (%plugin-id-directory-name id))
               (store-dir (plugin-store-directory store))
               (target (merge-pathnames (format nil "~A/" name) store-dir)))
          (when (and (probe-file target) (not force))
            (error 'plugin-store-error
                   :plugin-id id
                   :reason (format nil "Plugin ~S is already installed at ~A (use force to replace)."
                                   id target)))
          (ensure-directories-exist store-dir)
          (let ((temp (merge-pathnames
                       (format nil ".installing-~A-~D/" name (random 1000000))
                       store-dir)))
            (unwind-protect
                 (progn
                   (%copy-file-tree source-dir temp)
                   (when (probe-file target)
                     (uiop:delete-directory-tree
                      (uiop:ensure-directory-pathname (truename target))
                      :validate t :if-does-not-exist :ignore))
                   (rename-file temp target)
                   (load-plugin-descriptor
                    (merge-pathnames "plugin.sexp" target)))
              (when (probe-file temp)
                (ailh-kernel:with-cleanup-errors-ignored
       (uiop:delete-directory-tree
                   (uiop:ensure-directory-pathname (truename temp))
                   :validate t :if-does-not-exist :ignore))))))))))

(defun %serialize-descriptor-plist (id system factory description
                                    &key version kernel-compatibility
                                      dependencies lifecycle provides consumes
                                      configuration capabilities permissions
                                      metadata)
  (with-output-to-string (out)
    (with-standard-io-syntax
      (let ((*package* (find-package '#:keyword))
            (data (list :id id
                        :system system
                        :factory factory
                        :description description
                        :manifest-version 2)))
        (when version (setf data (append data (list :version version))))
        (when kernel-compatibility
          (setf data (append data
                             (list :kernel-compatibility kernel-compatibility))))
        (when dependencies
          (setf data (append data (list :dependencies dependencies))))
        (when lifecycle
          (setf data (append data (list :lifecycle lifecycle))))
        (when provides
          (setf data (append data (list :provides provides))))
        (when consumes
          (setf data (append data (list :consumes consumes))))
        (when configuration
          (setf data (append data (list :configuration configuration))))
        (when capabilities
          (setf data (append data (list :capabilities capabilities))))
        (when permissions
          (setf data (append data (list :permissions permissions))))
        (when metadata
          (setf data (append data (list :metadata metadata))))
        (write data :stream out :escape t :readably t)
        (terpri out)))))

(defun plugin-install-system (store &key id system factory description force
                                         version kernel-compatibility
                                         kernel-min-version kernel-max-version
                                         dependencies lifecycle provides consumes
                                         configuration capabilities permissions
                                         metadata
                                         provided-services consumed-services
                                         required-services optional-services
                                         published-events subscribed-events)
  "Install a plugin manifest referencing an existing ASDF SYSTEM local plugin.

ID/SYSTEM/FACTORY are required; DESCRIPTION is optional. The manifest uses R2
packaging fields for Kernel compatibility, dependencies, lifecycle entry
points, provided/consumed services, published/subscribed events,
configuration requirements, capabilities, and permissions."
  (check-type store plugin-store)
  (unless (and id system (stringp system) (plusp (length system))
               (stringp factory) (plusp (length factory)))
    (error 'invalid-plugin-store
           :reason "plugin install --system requires :ID, :SYSTEM, and :FACTORY."))
  (let* ((keyword-id (cond
                       ((keywordp id) id)
                       ((symbolp id) (intern (string-upcase (symbol-name id)) :keyword))
                       ((stringp id)
                        (intern (string-upcase (substitute #\- #\_ id)) :keyword))
                       (t (error 'invalid-plugin-store
                                 :reason (format nil "Invalid plugin id ~S." id)))))
         (name (%plugin-id-directory-name keyword-id))
         (store-dir (plugin-store-directory store))
         (target-dir (merge-pathnames (format nil "~A/" name) store-dir))
         (manifest (merge-pathnames "plugin.sexp" target-dir))
         (compatibility
           (or kernel-compatibility
               (let ((plist '()))
                 (when kernel-min-version
                   (setf plist (append plist (list :min-version kernel-min-version))))
                 (when kernel-max-version
                   (setf plist (append plist (list :max-version kernel-max-version))))
                 plist)))
         (normalize-service-decl (lambda (entry)
                                   (if (symbolp entry)
                                       (list :id entry)
                                       (copy-tree entry))))
         (resolved-provides
           (or provides
               (when (or provided-services published-events)
                 (list :services
                       (mapcar normalize-service-decl provided-services)
                       :events (copy-tree published-events)))))
         (resolved-consumes
           (or consumes
               (when (or consumed-services required-services optional-services
                         subscribed-events)
                 (list
                  :services
                  (append
                   (mapcar normalize-service-decl consumed-services)
                   (mapcar (lambda (entry)
                             (append (funcall normalize-service-decl entry)
                                     (list :required t)))
                           required-services)
                   (mapcar (lambda (entry)
                             (append (funcall normalize-service-decl entry)
                                     (list :required nil)))
                           optional-services))
                  :events (copy-tree subscribed-events))))))
    (when (and (probe-file target-dir) (not force))
      (error 'plugin-store-error
             :plugin-id keyword-id
             :reason (format nil "Plugin ~S is already installed at ~A (use force to replace)."
                             keyword-id target-dir)))
    (ensure-directories-exist target-dir)
    (with-open-file (stream manifest :direction :output :if-exists :supersede
                                        :if-does-not-exist :create :external-format :utf-8)
      (write-string (%serialize-descriptor-plist
                     keyword-id system factory description
                     :version version
                     :kernel-compatibility compatibility
                     :dependencies dependencies
                     :lifecycle lifecycle
                     :provides resolved-provides
                     :consumes resolved-consumes
                     :configuration configuration
                     :capabilities capabilities
                     :permissions permissions
                     :metadata metadata)
                    stream))
    (load-plugin-descriptor manifest)))

(defun plugin-remove (store id)
  "Remove installed plugin ID from STORE's primary directory and return its pathname."
  (check-type store plugin-store)
  (let* ((name (%plugin-id-directory-name id))
         (target (merge-pathnames (format nil "~A/" name)
                                  (plugin-store-directory store))))
    (unless (and (probe-file target)
                 (probe-file (merge-pathnames "plugin.sexp" target)))
      (error 'plugin-store-error
             :plugin-id id
             :reason (format nil "Plugin ~S is not installed in ~A."
                             id (namestring (plugin-store-directory store)))))
    (let ((true (uiop:ensure-directory-pathname (truename target))))
      (uiop:delete-directory-tree true :validate t :if-does-not-exist :ignore)
      true)))

(defun %factory-symbol-status (factory)
  (let ((text (cond
                ((functionp factory) nil)
                ((symbolp factory) (symbol-name factory))
                ((stringp factory) factory)
                (t nil))))
    (if (functionp factory)
        (values :function nil)
        (handler-case
            (with-standard-io-syntax
              (let* ((*read-eval* nil)
                     (symbol (read-from-string text)))
                (if (and symbol (symbolp symbol))
                    (if (fboundp symbol)
                        (values :fbound symbol)
                        (values :unbound symbol))
                    (values :invalid symbol))))
          (error ()
            (values :invalid nil))))))

(defun %format-plugin-reasons (reasons)
  (format nil "~{~A~^, ~}"
          (mapcar
           (lambda (reason)
             (cond
               ((getf reason :service-id)
                (let ((provider-id (getf reason :provider-id))
                      (provider-status (getf reason :provider-status))
                      (service-id (getf reason :service-id))
                      (reason-kind (or (getf reason :reason) :unavailable)))
                  (cond
                    ((and provider-id provider-status)
                     (format nil "service ~S ~A (provider ~S status=~S)"
                             service-id reason-kind provider-id provider-status))
                    (provider-id
                     (format nil "service ~S ~A (provider ~S)"
                             service-id reason-kind provider-id))
                    (t
                     (format nil "service ~S ~A" service-id reason-kind)))))
               ((getf reason :plugin-id)
                (let ((status (getf reason :dependency-status)))
                  (if status
                      (format nil "dependency ~S ~A (status ~S)"
                              (getf reason :plugin-id)
                              (or (getf reason :kind) :unavailable)
                              status)
                      (format nil "dependency ~S ~A"
                              (getf reason :plugin-id)
                              (or (getf reason :kind) :unavailable)))))
               (t (format nil "~S" reason))))
           reasons)))

(defun %plugin-state-issue (plugin-id state &key waiting-reasons degraded-reasons error)
  (let* ((blocked-p (and (eq state :resolved) (not (null waiting-reasons))))
         (degraded-p (and (eq state :activated) (not (null degraded-reasons))))
         (reasons (cond (blocked-p waiting-reasons)
                        (degraded-p degraded-reasons)
                        (t (or waiting-reasons degraded-reasons))))
         (reason-text (and reasons (%format-plugin-reasons reasons)))
         (base
           (cond
             (blocked-p
              (list :issue :waiting-for-services
                    :message
                    (if reason-text
                        (format nil "Kernel is running but plugin ~S is ~S awaiting required services/dependencies (~A)."
                                plugin-id state reason-text)
                        (format nil "Kernel is running but plugin ~S is ~S awaiting required services/dependencies."
                                plugin-id state))))
             (degraded-p
              (list :issue :degraded-services
                    :message
                    (if reason-text
                        (format nil "Kernel is running but plugin ~S is ~S degraded by missing optional services (~A)."
                                plugin-id state reason-text)
                        (format nil "Kernel is running but plugin ~S is ~S degraded by missing optional services."
                                plugin-id state))))
             ((eq state :failed)
              (list :issue :plugin-failed
                    :message
                    (if error
                        (format nil "Plugin ~S failed: ~A." plugin-id error)
                        (format nil "Plugin ~S failed." plugin-id))
                    :error error))
             (t
              (list :issue :not-started
                    :message
                    (format nil "Kernel is running but plugin ~S is ~S."
                            plugin-id state))))))
    (append base
            (list :state state :status state)
            (when (and reasons (or blocked-p degraded-p))
              (list :reasons (copy-tree reasons))))))

(defun %kernel-plugin-health-error (kernel plugin-id)
  (when kernel
    (let* ((health (handler-case (kernel-health-check kernel)
                     (error () nil)))
           (entry (find plugin-id (getf health :plugins)
                        :key (lambda (entry) (getf entry :id))
                        :test #'eq)))
      (getf entry :error))))

(defun %plugin-source-namestring (value)
  (and value
       (handler-case
           (namestring value)
         (error () (princ-to-string value)))))

(defun %plugin-source-directory (source)
  (and source
       (handler-case
           (namestring (uiop:pathname-directory-pathname source))
         (error () nil))))

(defun %plugin-descriptor-why (descriptor &key kernel builtin-catalog external-descriptor)
  (let* ((source-type (plugin-descriptor-source-type descriptor))
         (built-in-p (eq source-type +plugin-source-type-built-in+))
         (system (plugin-descriptor-system descriptor))
         (asdf-system (handler-case (asdf:find-system system nil) (error () nil)))
         (system-path (and asdf-system
                           (handler-case (asdf:system-source-file asdf-system)
                             (error () nil))))
         (system-available-p (not (null asdf-system)))
         (system-loaded-p (handler-case (asdf:component-loaded-p system)
                            (error () nil))))
    (multiple-value-bind (factory-status factory-symbol)
        (%factory-symbol-status (plugin-descriptor-factory descriptor))
      (let* ((kernel-plugin (and kernel
                                 (kernel-find-plugin
                                  kernel (plugin-descriptor-id descriptor))))
             (kernel-info (and kernel-plugin (make-plugin-info kernel-plugin kernel)))
             (compatibility (plugin-descriptor-compatibility-report descriptor))
             (bundle (plugin-bundle-report descriptor))
             (issues '()))
        (when external-descriptor
          (push (list :issue :duplicate-plugin-id
                      :message
                      (format nil "Plugin ~S is provided by both the built-in core catalog and external source ~A."
                              (plugin-descriptor-id descriptor)
                              (or (%plugin-source-namestring
                                   (plugin-descriptor-source external-descriptor))
                                  "unknown"))
                      :sources
                      (list :built-in
                            (%plugin-source-namestring
                             (plugin-descriptor-source external-descriptor))))
                issues))
        (unless system-available-p
          (push (list :issue :asdf-system-missing
                      :message (format nil "ASDF system ~A is not registered." system))
                issues))
        (dolist (compat-issue (getf compatibility :issues))
          (push (list :issue (or (getf compat-issue :issue) :incompatible)
                      :message (getf compat-issue :message))
                issues))
        (let ((permissions (plugin-descriptor-permissions descriptor)))
          (dolist (contract (plugin-descriptor-protected-services descriptor))
            (let ((service-id (getf contract :id))
                  (permission (getf contract :permission)))
              (unless (plugin-permission-satisfies-p permissions permission)
                (push (list :issue :missing-protected-service-permission
                            :service-id service-id
                            :required-permission permission
                            :message
                            (format nil "Plugin ~S lacks required permission ~S for protected service ~S."
                                    (plugin-descriptor-id descriptor)
                                    permission service-id))
                      issues))
              (unless built-in-p
                (push (list :issue :protected-service-authorization-required
                            :service-id service-id
                            :required-permission permission
                            :message
                            (format nil "External plugin ~S provides protected service ~S and requires explicit profile :TRUSTED-PLUGINS authorization."
                                    (plugin-descriptor-id descriptor)
                                    service-id))
                      issues)))))
        (unless (getf bundle :manifest-present-p)
          (push (list :issue :manifest-missing
                      :message "Plugin bundle manifest plugin.sexp is missing.")
                issues))
        (unless (member factory-status '(:fbound :function) :test #'eq)
          (push (list :issue :factory-unbound
                      :message (format nil "Factory ~A is not bound (~A)."
                                       (plugin-descriptor-factory descriptor)
                                       factory-status))
                issues))
        (let ((kernel-info-status (and kernel-info
                                       (plugin-info-status kernel-info))))
          (when (and kernel-plugin
                     (or (eq kernel-info-status :failed)
                         (and (kernel-running-p kernel)
                              (not (eq kernel-info-status :activated)))))
            (push (%plugin-state-issue
                   (plugin-info-id kernel-info)
                   kernel-info-status
                   :waiting-reasons (plugin-info-waiting-reasons kernel-info)
                   :degraded-reasons (plugin-info-degraded-reasons kernel-info)
                   :error (and (eq kernel-info-status :failed)
                               (%kernel-plugin-health-error
                                kernel (plugin-info-id kernel-info))))
                  issues)))
        (let ((dependencies (if kernel-info
                                (copy-list (plugin-info-dependencies kernel-info))
                                '())))
          (when (and kernel-plugin (kernel-running-p kernel)
                     (some (lambda (dependency)
                             (not (kernel-find-plugin kernel dependency)))
                           dependencies))
            (push (list :issue :missing-dependencies
                        :message (format nil "Missing required dependencies: ~{~S~^, ~}."
                                         (remove-if (lambda (dependency)
                                                      (kernel-find-plugin kernel dependency))
                                                    dependencies)))
                  issues)))
        (list :id (plugin-descriptor-id descriptor)
              :source-type source-type
              :built-in-p built-in-p
              :bundles (and built-in-p builtin-catalog
                            (core-plugin-descriptor-bundle-ids
                             builtin-catalog (plugin-descriptor-id descriptor)))
              :system system
              :factory (plugin-descriptor-factory descriptor)
              :factory-status factory-status
              :factory-symbol (and factory-symbol (symbol-name factory-symbol))
              :description (plugin-descriptor-description descriptor)
              :manifest (%plugin-source-namestring (plugin-descriptor-source descriptor))
              :source-directory
              (%plugin-source-directory (plugin-descriptor-source descriptor))
              :system-available-p system-available-p
              :system-loaded-p (not (null system-loaded-p))
              :system-path (and system-path (namestring system-path))
              :descriptor-version (plugin-descriptor-version descriptor)
              :manifest-version (plugin-descriptor-manifest-version descriptor)
              :kernel-compatibility
              (plugin-descriptor-kernel-compatibility descriptor)
              :kernel-min-version (plugin-descriptor-kernel-min-version descriptor)
              :kernel-max-version (plugin-descriptor-kernel-max-version descriptor)
              :required-dependencies
              (copy-list (plugin-descriptor-required-dependencies descriptor))
              :optional-dependencies
              (copy-list (plugin-descriptor-optional-dependencies descriptor))
              :dependency-requirements
              (copy-tree (plugin-descriptor-dependency-requirements descriptor))
              :provided-services
              (copy-tree (plugin-descriptor-provided-services descriptor))
              :consumed-services
              (copy-tree (plugin-descriptor-consumed-services descriptor))
              :published-events
              (copy-tree (plugin-descriptor-published-events descriptor))
              :subscribed-events
              (copy-tree (plugin-descriptor-subscribed-events descriptor))
              :lifecycle-entry-points
              (copy-tree (plugin-descriptor-lifecycle-entry-points descriptor))
              :configuration-requirements
              (copy-tree (plugin-descriptor-configuration-requirements descriptor))
              :capabilities (copy-list (plugin-descriptor-capabilities descriptor))
              :permissions (copy-list (plugin-descriptor-permissions descriptor))
              :protected-services
              (copy-tree (plugin-descriptor-protected-services descriptor))
              :required-services
              (copy-tree
               (plugin-descriptor-required-services descriptor))
              :optional-services
              (copy-tree
               (plugin-descriptor-optional-services descriptor))
              :compatibility compatibility
              :bundle bundle
              :registered-p (not (null kernel-plugin))
              :status (and kernel-info (plugin-info-status kernel-info))
              :version (and kernel-info (plugin-info-version kernel-info))
              :waiting-reasons
              (and kernel-info (copy-tree (plugin-info-waiting-reasons kernel-info)))
              :degraded-reasons
              (and kernel-info (copy-tree (plugin-info-degraded-reasons kernel-info)))
              :service-providers
              (and kernel-info (copy-tree (plugin-info-service-providers kernel-info)))
              :owned-resources
              (and kernel-info (copy-tree (plugin-info-owned-resources kernel-info)))
              :dependencies (and kernel-info
                                 (copy-list (plugin-info-dependencies kernel-info)))
              :optional-dependencies
              (and kernel-info
                   (copy-list (plugin-info-optional-dependencies kernel-info)))
              :version-requirements
              (and kernel-info
                   (copy-tree (plugin-info-version-requirements kernel-info)))
              :config (and kernel-info (copy-tree (plugin-info-config kernel-info)))
              :issues (nreverse issues))))))

(defun plugin-why (store id &key kernel builtin-catalog)
  "Explain descriptor/system/factory/runtime status for plugin ID in STORE.

When BUILTIN-CATALOG is supplied, built-in core plugin descriptors are
resolvable without a local plugin installation and duplicate ids between the
built-in catalog and STORE are reported as diagnostics."
  (check-type store plugin-store)
  (when builtin-catalog
    (check-type builtin-catalog core-plugin-catalog))
  (let* ((external (plugin-store-find-descriptor store id))
         (builtin (and builtin-catalog
                       (core-plugin-catalog-find-descriptor builtin-catalog id)))
         (descriptor (or builtin external)))
    (unless descriptor
      (error 'plugin-store-error
             :reason (format nil "Plugin ~S is not installed in ~A and is not a built-in core plugin."
                             id (namestring (plugin-store-directory store)))
             :plugin-id id))
    (%plugin-descriptor-why descriptor
                           :kernel kernel
                           :builtin-catalog builtin-catalog
                           :external-descriptor (and builtin external))))

(defun plugin-doctor (store &key kernel builtin-catalog)
  "Validate all installed plugins in STORE and return a deterministic report.

When BUILTIN-CATALOG is supplied, built-in core plugins are included in the
report without requiring user plugin directories, and duplicate ids between
the built-in catalog and STORE are reported as diagnostics."
  (check-type store plugin-store)
  (when builtin-catalog
    (check-type builtin-catalog core-plugin-catalog))
  (let* ((external-descriptors (plugin-store-descriptors store))
         (descriptors
           (if builtin-catalog
               (let ((seen (make-hash-table :test #'eq))
                     (result '()))
                 (flet ((add (descriptor)
                          (let ((id (plugin-descriptor-id descriptor)))
                            (unless (nth-value 1 (gethash id seen))
                              (setf (gethash id seen) t)
                              (setf result (append result (list descriptor)))))))
                   (dolist (descriptor
                            (core-plugin-catalog-descriptors builtin-catalog))
                     (add descriptor))
                   (dolist (descriptor external-descriptors)
                     (add descriptor)))
                 result)
               external-descriptors))
         (plugins (mapcar (lambda (descriptor)
                            (plugin-why store (plugin-descriptor-id descriptor)
                                        :kernel kernel
                                        :builtin-catalog builtin-catalog))
                          descriptors))
         (issues '()))
    (dolist (entry plugins)
      (dolist (issue (getf entry :issues))
        (push (append (list :plugin-id (getf entry :id)) issue) issues)))
    ;; Kernel plugins registered but not present in the store are still health-relevant.
    (when kernel
      (dolist (plugin (kernel-plugins kernel))
        (let* ((info (make-plugin-info plugin kernel))
               (status (plugin-info-status info)))
          (when (or (eq status :failed)
                    (and (kernel-running-p kernel)
                         (not (eq status :activated))))
            (push (append
                   (list :plugin-id (plugin-info-id info))
                   (%plugin-state-issue
                    (plugin-info-id info)
                    status
                    :waiting-reasons (plugin-info-waiting-reasons info)
                    :degraded-reasons (plugin-info-degraded-reasons info)
                    :error (and (eq status :failed)
                                (%kernel-plugin-health-error
                                 kernel (plugin-info-id info)))))
                  issues)))))
    (let ((sorted (nreverse issues)))
      (list :ok (null sorted)
            :store-directories (mapcar #'namestring (plugin-store-directories store))
            :builtin-plugin-ids
            (and builtin-catalog
                 (core-plugin-catalog-plugin-ids builtin-catalog))
            :plugins plugins
            :issues sorted))))

(defun plugin-reload (store id &key kernel initargs)
  "Reload plugin ID from its manifest, replacing it transactionally when registered."
  (check-type store plugin-store)
  (let* ((descriptor (%ensure-plugin-descriptor store id))
         (catalog (make-plugin-catalog :descriptors (list descriptor)))
         (plugin-id (plugin-descriptor-id descriptor))
         (new-plugin (catalog-load-plugin catalog plugin-id
                                          :initargs initargs
                                          :governance-kernel kernel))
         (registered-p (and kernel (kernel-find-plugin kernel plugin-id))))
    (cond
      ((null kernel)
       (list :reloaded-p t
             :replaced-p nil
             :plugin-id plugin-id
             :status (plugin-info-status (make-plugin-info new-plugin))
             :transaction-status nil))
      (registered-p
       (kernel-replace-plugin kernel plugin-id new-plugin)
       (let* ((info (make-plugin-info new-plugin))
              (transaction (car (last (kernel-transactions kernel)))))
         (list :reloaded-p t
               :replaced-p t
               :plugin-id plugin-id
               :status (plugin-info-status info)
               :transaction-status (and transaction
                                        (plugin-transaction-status transaction)))))
      (t
       (kernel-register-plugin kernel new-plugin)
       (list :reloaded-p t
             :replaced-p nil
             :plugin-id plugin-id
             :status (plugin-info-status (make-plugin-info new-plugin))
             :transaction-status nil)))))

(defun plugin-restart (kernel id)
  "Restart plugin ID in a running KERNEL (stop then start when active)."
  (check-type kernel kernel)
  (let* ((plugin-id
           (cond
             ((keywordp id) id)
             ((symbolp id) (intern (string-upcase (symbol-name id)) :keyword))
             ((stringp id)
              (intern (string-upcase (substitute #\- #\_ id)) :keyword))
             (t (error 'plugin-store-error
                       :plugin-id id
                       :reason (format nil "Invalid plugin id ~S." id)))))
         (plugin (or (kernel-find-plugin kernel plugin-id)
                     (error 'plugin-store-error
                            :plugin-id plugin-id
                            :reason (format nil "Plugin ~S is not registered in the kernel."
                                            plugin-id)))))
    (let* ((info (make-plugin-info plugin kernel))
           (status (plugin-info-status info))
           (stopped-p nil))
      (when (eq status :activated)
        (kernel-stop-plugin kernel (plugin-info-id info))
        (setf stopped-p t))
      (kernel-start-plugin kernel (plugin-info-id info))
      (let ((after (make-plugin-info plugin kernel)))
        (list :restarted-p t
              :stopped-p stopped-p
              :plugin-id (plugin-info-id after)
              :status (plugin-info-status after))))))

(defun plugin-store-upgrade (store id source &key kernel force from-version)
  "Upgrade installed plugin ID from SOURCE, optionally through KERNEL replacement."
  (check-type store plugin-store)
  (let* ((old-descriptor (%ensure-plugin-descriptor store id))
         (old-id (plugin-descriptor-id old-descriptor))
         (old-version (or from-version (plugin-descriptor-version old-descriptor)))
         (candidate (load-plugin-descriptor (%plugin-source-manifest source)))
         (candidate-id (plugin-descriptor-id candidate))
         (candidate-version (plugin-descriptor-version candidate)))
    (unless (eq candidate-id old-id)
      (error 'plugin-store-error
             :plugin-id candidate-id
             :reason (format nil "Upgrade source id ~S does not match installed plugin id ~S."
                             candidate-id old-id)))
    (unless (> (compare-versions candidate-version old-version) 0)
      (error 'plugin-store-error
             :plugin-id candidate-id
             :reason (format nil "Upgrade version ~A must be greater than ~A."
                             candidate-version old-version)))
    (let* ((new-descriptor (plugin-install store source :force (or force t)))
           (new-version (plugin-descriptor-version new-descriptor)))
      (let ((kernel-result nil))
        (when (and kernel (kernel-find-plugin kernel old-id))
          (let* ((catalog (make-plugin-catalog :descriptors (list new-descriptor)))
                 (new-plugin (catalog-load-plugin catalog old-id
                                                  :governance-kernel kernel)))
            (setf kernel-result
                  (kernel-upgrade-plugin kernel old-id new-plugin
                                         :from-version old-version))))
        (list :ok t
              :upgraded-p t
              :plugin-id old-id
              :from-version old-version
              :to-version new-version
              :kernel-upgraded-p (not (null kernel-result))
              :descriptor new-descriptor)))))

(defun plugin-store-directory-report (store)
  "Return safe metadata for STORE's directories and descriptors."
  (check-type store plugin-store)
  (list :directory (namestring (plugin-store-directory store))
        :directories (mapcar #'namestring (plugin-store-directories store))
        :plugins (mapcar #'plugin-descriptor-id (plugin-store-descriptors store))))
