(in-package #:ailh-kernel)

(defclass plugin ()
  ((id :initarg :id
       :reader plugin-id)
   (name :initarg :name
         :reader %plugin-name)
   (version :initarg :version
            :initform +ailisp-harness-version+
            :reader plugin-version)
   (required-dependencies :initarg :required-dependencies
                          :initform '()
                          :reader %plugin-required-dependencies)
   (optional-dependencies :initarg :optional-dependencies
                          :initform '()
                          :reader %plugin-optional-dependencies)
   (dependency-requirements :initarg :dependency-requirements
                            :initform '()
                            :reader %plugin-dependency-requirements)
   (kernel-min-version :initarg :kernel-min-version
                       :initform nil
                       :reader %plugin-kernel-min-version)
   (kernel-max-version :initarg :kernel-max-version
                       :initform nil
                       :reader %plugin-kernel-max-version)
   (manifest-version :initarg :manifest-version
                     :initform +supported-plugin-manifest-version+
                     :reader %plugin-manifest-schema-version)
   (provided-services :initarg :provided-services
                      :initform '()
                      :reader %plugin-provided-services)
   (consumed-services :initarg :consumed-services
                      :initform '()
                      :reader %plugin-consumed-services)
   (required-services :initarg :required-services
                      :initform '()
                      :reader %plugin-required-services)
   (optional-services :initarg :optional-services
                      :initform '()
                      :reader %plugin-optional-services)
   (published-events :initarg :published-events
                     :initform '()
                     :reader %plugin-published-events)
   (subscribed-events :initarg :subscribed-events
                      :initform '()
                      :reader %plugin-subscribed-events)
   (lifecycle-entry-points :initarg :lifecycle-entry-points
                           :initform nil
                           :reader %plugin-lifecycle-entry-points)
   (configuration-requirements :initarg :configuration-requirements
                               :initform nil
                               :reader %plugin-configuration-requirements)
   (capabilities :initarg :capabilities
                 :initform nil
                 :reader %plugin-capabilities)
   (permissions :initarg :permissions
                :initform nil
                :reader %plugin-permissions)
   (metadata :initarg :metadata
             :initform nil
             :reader %plugin-metadata)
   (manifest :initarg :manifest
             :initform nil
             :reader %plugin-manifest-slot)
   (source-type :initarg :source-type
                :initform :external
                :reader %plugin-source-type)
   (trusted-p :initarg :trusted-p
              :initform nil
              :reader %plugin-trusted-p)
   (config :initarg :config
           :initform nil
           :accessor %plugin-config)
   (state :initform :discovered
          :accessor %plugin-state-slot)
   (state-history :initform '(:discovered)
                  :accessor %plugin-state-history-slot)
   (failure-condition :initform nil
                      :accessor %plugin-failure-condition)
   (reported-health :initarg :reported-health
                    :initform nil
                    :accessor %plugin-reported-health)
   (manager :initform nil
            :accessor %plugin-manager-slot))
  (:documentation "Base class for lifecycle-managed harness plugins.

Subclasses specialize PLUGIN-CONFIG-SPEC and lifecycle generic functions as
needed. Lifecycle state is managed exclusively by the plugin manager."))

(defclass plugin-manager ()
  ((kernel :initarg :kernel
           :reader plugin-manager-kernel)
   (instances :initform (make-hash-table :test #'eq)
              :reader %plugin-manager-instances)
   (definitions :initform (make-hash-table :test #'eq)
                :reader %plugin-manager-definitions)
   (definition-order :initform '()
                     :accessor %plugin-manager-definition-order)
   (lock :initform (make-lock :name "plugin-manager")
         :reader %plugin-manager-lock)
   (plugin-locks :initform (make-hash-table :test #'eq)
                 :reader %plugin-manager-plugin-locks)
   (plugin-lock-table-lock :initform (make-lock :name "plugin-manager-locks")
                           :reader %plugin-manager-lock-table-lock))
  (:documentation "Runtime manager owning plugin discovery, registration, resolution, lifecycle, and recovery."))

(defun make-plugin-manager (&key kernel)
  "Create and return a PLUGIN-MANAGER bound to KERNEL."
  (make-instance 'plugin-manager :kernel kernel))

(defun %normalize-plugin-instance-dependencies
    (required optional requirements context)
  (let ((required-entries
          (mapcar (lambda (entry)
                    (%normalize-plugin-dependency-entry
                     entry context "Required dependency"))
                  required))
        (optional-entries
          (mapcar (lambda (entry)
                    (%normalize-plugin-dependency-entry
                     entry context "Optional dependency"))
                  optional)))
    (let ((required-ids (mapcar (lambda (entry) (getf entry :id)) required-entries))
          (optional-ids (mapcar (lambda (entry) (getf entry :id)) optional-entries))
          (seen '()))
      (dolist (id (append required-ids optional-ids))
        (when (member id seen :test #'eq)
          (error 'invalid-plugin-descriptor
                 :source context
                 :reason (format nil "Duplicate declared dependency ~S." id)))
        (push id seen))
      (let ((implicit-requirements
              (remove-if (lambda (entry)
                           (and (null (getf entry :min-version))
                                (null (getf entry :max-version))))
                         (append required-entries optional-entries))))
        (values required-ids
                optional-ids
                (append (copy-tree requirements) implicit-requirements))))))

(defun %normalize-plugin-instance-services
    (provided consumed required optional context &optional plugin)
  (let* ((normalized-provided
           (mapcar (lambda (entry)
                     (%normalize-plugin-service-entry entry context "Provided service" t))
                   provided))
         (normalized-consumed
           (mapcar (lambda (entry)
                     (%normalize-plugin-service-entry entry context "Consumed service" nil))
                   consumed))
         (derived-required
           (mapcar (lambda (entry)
                     (list :id (getf entry :id)
                           :contract-version (getf entry :contract-version)))
                   (remove-if-not (lambda (entry) (getf entry :required))
                                  normalized-consumed)))
         (derived-optional
           (mapcar (lambda (entry)
                     (list :id (getf entry :id)
                           :contract-version (getf entry :contract-version)))
                   (remove-if-not (lambda (entry) (not (getf entry :required)))
                                  normalized-consumed)))
         (effective-required (or required derived-required))
         (effective-optional (or optional derived-optional)))
    (multiple-value-bind (normalized-required normalized-optional)
        (%normalize-plugin-service-injections
         effective-required effective-optional
         (%plugin-provided-service-ids normalized-provided)
         (lambda (reason)
           (if plugin
               (error 'invalid-plugin-configuration
                      :plugin plugin
                      :configuration (%plugin-config plugin)
                      :reason reason)
               (error 'invalid-plugin-descriptor
                      :source context
                      :reason reason))))
      (values normalized-provided
              (or normalized-consumed
                  (append (mapcar (lambda (entry)
                                    (append entry (list :required t)))
                                  normalized-required)
                          (mapcar (lambda (entry)
                                    (append entry (list :required nil)))
                                  normalized-optional)))
              normalized-required
              normalized-optional))))

(defun %copy-plugin-descriptor-to-plugin (plugin descriptor)
  (progn
    (setf (slot-value plugin 'id) (plugin-descriptor-id descriptor)
          (slot-value plugin 'version) (plugin-descriptor-version descriptor)
          (slot-value plugin 'manifest-version)
          (plugin-descriptor-manifest-version descriptor)
          (slot-value plugin 'kernel-min-version)
          (plugin-descriptor-kernel-min-version descriptor)
          (slot-value plugin 'kernel-max-version)
          (plugin-descriptor-kernel-max-version descriptor)
          (slot-value plugin 'required-dependencies)
          (copy-list (plugin-descriptor-required-dependencies descriptor))
          (slot-value plugin 'optional-dependencies)
          (copy-list (plugin-descriptor-optional-dependencies descriptor))
          (slot-value plugin 'dependency-requirements)
          (copy-tree (plugin-descriptor-dependency-requirements descriptor))
          (slot-value plugin 'provided-services)
          (copy-tree (plugin-descriptor-provided-services descriptor))
          (slot-value plugin 'consumed-services)
          (copy-tree (plugin-descriptor-consumed-services descriptor))
          (slot-value plugin 'required-services)
          (copy-tree (plugin-descriptor-required-services descriptor))
          (slot-value plugin 'optional-services)
          (copy-tree (plugin-descriptor-optional-services descriptor))
          (slot-value plugin 'published-events)
          (copy-tree (plugin-descriptor-published-events descriptor))
          (slot-value plugin 'subscribed-events)
          (copy-tree (plugin-descriptor-subscribed-events descriptor))
          (slot-value plugin 'lifecycle-entry-points)
          (copy-tree (plugin-descriptor-lifecycle-entry-points descriptor))
          (slot-value plugin 'configuration-requirements)
          (copy-tree (plugin-descriptor-configuration-requirements descriptor))
          (slot-value plugin 'capabilities)
          (copy-list (plugin-descriptor-capabilities descriptor))
          (slot-value plugin 'permissions)
          (copy-list (plugin-descriptor-permissions descriptor))
          (slot-value plugin 'metadata)
          (copy-tree (plugin-descriptor-metadata descriptor))
          (slot-value plugin 'source-type)
          (plugin-descriptor-source-type descriptor))
    plugin))

(defun %normalize-plugin-instance-lifecycle (plugin)
  (or (and (%plugin-lifecycle-entry-points plugin)
           (copy-tree (%plugin-lifecycle-entry-points plugin)))
      (copy-list +default-plugin-lifecycle-entry-points+)))

(defmethod initialize-instance :after ((plugin plugin) &key)
  (let* ((id (plugin-id plugin))
         (version (plugin-version plugin))
         (context (or (and (slot-boundp plugin 'id) id) :plugin)))
    (check-type id (and symbol (not null)))
    (check-type version string)
    (%validate-version-string version)
    (when (slot-boundp plugin 'manifest)
      (let ((manifest (%plugin-manifest-slot plugin)))
        (when manifest
          (%copy-plugin-descriptor-to-plugin plugin manifest))))
    (multiple-value-bind (required optional requirements)
        (%normalize-plugin-instance-dependencies
         (%plugin-required-dependencies plugin)
         (%plugin-optional-dependencies plugin)
         (%plugin-dependency-requirements plugin)
         context)
      (setf (slot-value plugin 'required-dependencies) required
            (slot-value plugin 'optional-dependencies) optional
            (slot-value plugin 'dependency-requirements) requirements)
      (when (or (member id required :test #'eq)
                (member id optional :test #'eq))
        (error 'invalid-plugin-configuration
               :plugin plugin
               :configuration (plugin-config plugin)
               :reason (format nil "Plugin ~S cannot depend on itself." id))))
    (dolist (bound (list (cons (%plugin-kernel-min-version plugin) "Kernel minimum version")
                         (cons (%plugin-kernel-max-version plugin) "Kernel maximum version")))
      (when (car bound)
        (unless (and (stringp (car bound)) (plusp (length (car bound))))
          (error 'invalid-plugin-configuration
                 :plugin plugin
                 :configuration (plugin-config plugin)
                 :reason (format nil "~A must be a dotted numeric string." (cdr bound))))
        (handler-case (%validate-version-string (car bound))
          (invalid-version-string ()
            (error 'invalid-plugin-configuration
                   :plugin plugin
                   :configuration (plugin-config plugin)
                   :reason (format nil "~A must be a dotted numeric string." (cdr bound)))))))
    (when (and (%plugin-kernel-min-version plugin)
               (%plugin-kernel-max-version plugin)
               (> (compare-versions (%plugin-kernel-min-version plugin)
                                    (%plugin-kernel-max-version plugin)) 0))
      (error 'invalid-plugin-configuration
             :plugin plugin
             :configuration (plugin-config plugin)
             :reason "Kernel minimum version exceeds maximum version."))
    (unless (and (integerp (%plugin-manifest-schema-version plugin))
                 (plusp (%plugin-manifest-schema-version plugin)))
      (error 'invalid-plugin-configuration
             :plugin plugin
             :configuration (plugin-config plugin)
             :reason "Manifest version must be a positive integer."))
    (multiple-value-bind (provided consumed required optional)
        (%normalize-plugin-instance-services
         (%plugin-provided-services plugin)
         (%plugin-consumed-services plugin)
         (%plugin-required-services plugin)
         (%plugin-optional-services plugin)
         context plugin)
      (setf (slot-value plugin 'provided-services) provided
            (slot-value plugin 'consumed-services) consumed
            (slot-value plugin 'required-services) required
            (slot-value plugin 'optional-services) optional))
    (setf (slot-value plugin 'published-events)
          (mapcar (lambda (entry)
                    (%normalize-plugin-event-entry entry context "Published event"))
                  (%plugin-published-events plugin))
          (slot-value plugin 'subscribed-events)
          (mapcar (lambda (entry)
                    (%normalize-plugin-event-entry entry context "Subscribed event"))
                  (%plugin-subscribed-events plugin))
          (slot-value plugin 'lifecycle-entry-points)
          (%normalize-plugin-instance-lifecycle plugin)
          (slot-value plugin 'configuration-requirements)
          (%normalize-plugin-configuration (%plugin-configuration-requirements plugin) context)
          (slot-value plugin 'capabilities)
          (%normalize-plugin-keyword-list (%plugin-capabilities plugin) context "Plugin capability")
          (slot-value plugin 'permissions)
          (%normalize-plugin-keyword-list (%plugin-permissions plugin) context "Plugin permission")
          (slot-value plugin 'metadata)
          (%normalize-plugin-descriptor-metadata (%plugin-metadata plugin) context))
    (%validate-plugin-dependency-requirements plugin)
    (setf (%plugin-config plugin)
          (%validate-plugin-config plugin (%plugin-config plugin))))
  plugin)

(defmethod plugin-name ((plugin plugin))
  "Return the human-readable name of PLUGIN, defaulting to its id string."
  (let ((name (when (slot-boundp plugin 'name)
                (%plugin-name plugin))))
    (or name (symbol-name (plugin-id plugin)))))

(defmethod plugin-state ((plugin plugin))
  (%plugin-state-slot plugin))

(defmethod plugin-state-history ((plugin plugin))
  (copy-list (%plugin-state-history-slot plugin)))

(defmethod plugin-manifest ((plugin plugin))
  (%plugin-manifest-slot plugin))

(defmethod plugin-required-dependencies ((plugin plugin))
  (copy-list (%plugin-required-dependencies plugin)))

(defmethod plugin-optional-dependencies ((plugin plugin))
  (copy-list (%plugin-optional-dependencies plugin)))

(defmethod plugin-dependency-requirements ((plugin plugin))
  (copy-tree (%plugin-dependency-requirements plugin)))

(defmethod plugin-kernel-min-version ((plugin plugin))
  (%plugin-kernel-min-version plugin))

(defmethod plugin-kernel-max-version ((plugin plugin))
  (%plugin-kernel-max-version plugin))

(defmethod plugin-kernel-compatibility ((plugin plugin))
  (append (when (%plugin-kernel-min-version plugin)
            (list :min-version (%plugin-kernel-min-version plugin)))
          (when (%plugin-kernel-max-version plugin)
            (list :max-version (%plugin-kernel-max-version plugin)))))

(defmethod plugin-manifest-schema-version ((plugin plugin))
  (%plugin-manifest-schema-version plugin))

(defmethod plugin-provided-services ((plugin plugin))
  (copy-tree (%plugin-provided-services plugin)))

(defmethod plugin-consumed-services ((plugin plugin))
  (copy-tree (%plugin-consumed-services plugin)))

(defmethod plugin-required-services ((plugin plugin))
  (copy-tree (%plugin-required-services plugin)))

(defmethod plugin-optional-services ((plugin plugin))
  (copy-tree (%plugin-optional-services plugin)))

(defmethod plugin-published-events ((plugin plugin))
  (copy-tree (%plugin-published-events plugin)))

(defmethod plugin-subscribed-events ((plugin plugin))
  (copy-tree (%plugin-subscribed-events plugin)))

(defmethod plugin-lifecycle-entry-points ((plugin plugin))
  (copy-tree (%plugin-lifecycle-entry-points plugin)))

(defmethod plugin-configuration-requirements ((plugin plugin))
  (copy-tree (%plugin-configuration-requirements plugin)))

(defmethod plugin-capabilities ((plugin plugin))
  (copy-list (%plugin-capabilities plugin)))

(defmethod plugin-permissions ((plugin plugin))
  (copy-list (%plugin-permissions plugin)))

(defmethod plugin-metadata ((plugin plugin))
  (copy-tree (%plugin-metadata plugin)))

(defmethod plugin-config ((plugin plugin))
  "Return a copy of the validated configuration plist of PLUGIN."
  (copy-list (%plugin-config plugin)))

(defmethod plugin-config-spec ((plugin plugin))
  (declare (ignore plugin))
  nil)

(defun plugin-config-value (plugin key &optional (default nil default-supplied-p))
  "Return the configuration value for KEY from PLUGIN.

If KEY is absent and DEFAULT was supplied, return DEFAULT. Otherwise signal
MISSING-PLUGIN-CONFIG-KEY."
  (check-type plugin plugin)
  (check-type key (and symbol (not null)))
  (let ((config (plugin-config plugin)))
    (loop for (candidate value) on config by #'cddr
          when (eq candidate key)
            do (return-from plugin-config-value value))
    (if default-supplied-p
        default
        (error 'missing-plugin-config-key :plugin plugin :key key))))

(defmethod plugin-resolve ((plugin plugin) resolver)
  (declare (ignore resolver))
  t)

(defmethod plugin-initialize ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-activate ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-deactivate ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-stop ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-unload ((plugin plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-health ((plugin plugin) context)
  (declare (ignore plugin context))
  :healthy)

(defmethod plugin-migrate ((plugin plugin) from-version context)
  (declare (ignore plugin from-version context))
  t)

(defmethod plugin-upgrade-instance ((plugin plugin) from-version context)
  (plugin-migrate plugin from-version context)
  plugin)
