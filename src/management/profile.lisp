(in-package #:ailh-management)

(register-default-config-domain :profile-management
  :description "Non-runtime headless profile fields."
  :fields
  (list
        (config-field-spec :id :string :allow-nil t :description "Profile identifier.")
        (config-field-spec :session-directory :path :allow-nil t)
        (config-field-spec :plugin-directory :path :allow-nil t)
        (config-field-spec :plugin-directories :list :element-type :path :allow-nil t)
        (config-field-spec :start-plugins :boolean :default nil)
        (config-field-spec :providers :list :allow-nil t)
        (config-field-spec :model-routes :list :allow-nil t)
        (config-field-spec :provider-id :symbol :allow-nil t)
        (config-field-spec :model :string :allow-nil t)
        (config-field-spec :system-prompt :string :allow-nil t)
        (config-field-spec :max-turns :positive-integer :default 24)
        (config-field-spec :auth-token :string :allow-nil t :secret-p t)
        (config-field-spec :composition :enum :choices '(:headless :tui :serve) :normalizer :keyword)
        (config-field-spec :plugins :list :element-type :plist :allow-nil t
           :description "Layered plugin rows merged by row id into the effective plugin tree.")
        (config-field-spec :plugin-bundles :list :allow-nil t
           :description "Built-in core plugin bundles selected for the effective plugin tree.")
        (config-field-spec :disabled-plugin-bundles :list :allow-nil t
           :description "Built-in core plugin bundles disabled from the effective plugin tree.")
        (config-field-spec :trusted-plugins :list :allow-nil t
           :description "External plugin ids explicitly trusted to provide or replace protected services.")))
(register-default-config-domain :profile-control
  :description "Profile composition control keys removed from effective runtime values."
  :fields
  (list
        (config-field-spec :extends :any :normalizer :path-or-path-list :allow-nil t :control-p t
           :description "Parent safe profile file(s) loaded before this profile.")
        (config-field-spec :patches :list :element-type :path :allow-nil t :control-p t
           :description "Patch overlay files applied after this profile.")))
(register-default-config-domain :profile
  :extends '(:profile-management :profile-control :runtime)
  :description "Complete headless profile schema (management, control, and runtime keys)."
  :fields nil)

(defparameter +management-profile-keys+
  (config-schema-domain-keys (default-config-schema-registry) :profile-management)
  "Non-runtime keys accepted in composed headless profiles.")

(defparameter +profile-composition-control-keys+
  (config-schema-domain-keys (default-config-schema-registry) :profile-control)
  "Profile keys that control composition and are not passed to runtime config.")

(defparameter +profile-keys+
  (config-schema-domain-keys (default-config-schema-registry) :profile)
  "All keys accepted in a profile layer or explicit patch overlay.")

(defparameter +shipped-profile-compositions+
  (ailh-boot:shipped-bootstrap-compositions)
  "Shipped profile compositions selectable with --composition or :composition.")

(defclass profile-layer (config-layer)
  ()
  (:documentation "One ordered safe profile configuration layer."))

(defun profile-layer-name (layer)
  "Return LAYER's keyword name."
  (check-type layer profile-layer)
  (config-layer-name layer))

(defun profile-layer-priority (layer)
  "Return LAYER's numeric priority."
  (check-type layer profile-layer)
  (config-layer-priority layer))

(defun profile-layer-source (layer)
  "Return LAYER's provenance source string."
  (check-type layer profile-layer)
  (config-layer-source layer))

(defun profile-layer-values (layer)
  "Return a fresh copy of LAYER's values plist."
  (check-type layer profile-layer)
  (copy-tree (config-layer-values layer)))

(defclass profile-composition ()
  ((layers :initarg :layers :reader %profile-layers)
   (effective :initarg :effective :reader %profile-effective)
   (path :initarg :path :initform nil :reader profile-composition-path)
   (base-directory :initarg :base-directory
                   :reader profile-composition-base-directory)
   (name :initarg :name :reader profile-composition-name)
   (patch-paths :initarg :patch-paths :initform '()
                :reader profile-composition-patch-paths)
   (plugin-tree :initarg :plugin-tree :initform nil
                :reader %profile-plugin-tree)
   (plugin-tree-explicit-p :initarg :plugin-tree-explicit-p
                           :initform nil
                           :reader %profile-plugin-tree-explicit-p)
   (deprecations :initarg :deprecations :initform nil
                 :reader %profile-deprecations))
  (:documentation "Resolved layered profile with effective plist, plugin tree, and provenance."))

(defmethod kernel-configuration-p ((composition profile-composition))
  (declare (ignore composition))
  t)

(defmethod kernel-configuration-dump ((composition profile-composition))
  (let ((dump (profile-composition-dump composition)))
    (list :layers (getf dump :layers)
          :effective (getf dump :effective)
          :plugin-tree (getf dump :plugin-tree)
          :schema (profile-config-schema))))

(defun profile-composition-layers (composition)
  "Return the ordered layers of COMPOSITION."
  (check-type composition profile-composition)
  (copy-list (%profile-layers composition)))

(defun profile-composition-effective (composition)
  "Return the effective merged profile plist for COMPOSITION."
  (check-type composition profile-composition)
  (copy-tree (%profile-effective composition)))

(defun profile-composition-plugin-tree (composition)
  "Return a detached copy of COMPOSITION's effective plugin tree."
  (check-type composition profile-composition)
  (copy-tree (%profile-plugin-tree composition)))

(defun profile-composition-plugin-tree-explicit-p (composition)
  "Return true when COMPOSITION explicitly configured plugin rows or bundles."
  (check-type composition profile-composition)
  (not (null (%profile-plugin-tree-explicit-p composition))))

(defun shipped-profile-compositions ()
  "Return shipped profile composition definitions as fresh plists."
  (ailh-boot:shipped-bootstrap-compositions))

(defun profile-composition-names ()
  "Return the names of available profile compositions."
  (ailh-boot:bootstrap-profile-names))

(defun %translate-bootstrap-profile-error (condition)
  (error 'invalid-management-profile
         :reason (ailh-boot:bootstrap-error-reason condition)
         :layer (ailh-boot:invalid-bootstrap-profile-layer condition)
         :key (ailh-boot:invalid-bootstrap-profile-key condition)
         :source (ailh-boot:invalid-bootstrap-profile-source condition)))

(defmacro %with-bootstrap-profile-errors ((condition) &body body)
  `(handler-case (progn ,@body)
     (ailh-boot:invalid-bootstrap-profile (,condition)
       (%translate-bootstrap-profile-error ,condition))))

(defun read-safe-profile-file (pathname)
  "Read one safe S-expression property list from PATHNAME without evaluation."
  (%with-bootstrap-profile-errors (condition)
    (ailh-boot:read-safe-bootstrap-profile-file pathname)))

(defun default-profile-path ()
  "Return the preferred per-user profile path."
  (ailh-boot:default-bootstrap-profile-path))

(defun default-profile-paths ()
  "Return candidate per-user profile paths in priority order."
  (ailh-boot:default-bootstrap-profile-paths))

(defun validate-profile-plist (plist &key (allow-control-keys t) (source nil)
                                        (layer :profile))
  "Validate PLIST keys/safety against the declarative profile schema and return PLIST."
  (%with-bootstrap-profile-errors (condition)
    (ailh-boot:validate-bootstrap-profile-plist
     plist
     :allow-control-keys allow-control-keys
     :source source
     :layer layer
     :schema-domain :profile)))

(defun profile-directory-value (value base)
  "Resolve a profile path VALUE against BASE as a directory pathname."
  (%with-bootstrap-profile-errors (condition)
    (ailh-boot:resolve-bootstrap-profile-directory value base)))

(defun %management-layer-from-config-layer (layer)
  (make-instance 'profile-layer
                 :name (config-layer-name layer)
                 :priority (config-layer-priority layer)
                 :source (config-layer-source layer)
                 :values (copy-tree (config-layer-values layer))))

(defun compose-profile (&key profile-path patches composition
                              (base-directory (uiop:getcwd)))
  "Compose shipped defaults, composition, profile chain, and patch overlays.

Delegates profile/bundle/patch resolution and layer merging to the
capability-free bootstrap host, then returns the management COMPOSITION view
used by application/profile diagnostics."
  (%with-bootstrap-profile-errors (condition)
    (let ((resolved
            (ailh-boot:compose-bootstrap-profile
             :profile-path profile-path
             :patches patches
             :composition composition
             :base-directory base-directory
             :default-bundles (copy-list +runtime-default-bundles+)
             :schema-domain :profile)))
      (make-instance 'profile-composition
                     :layers (mapcar #'%management-layer-from-config-layer
                                     (ailh-boot:bootstrap-profile-layers resolved))
                     :effective (ailh-boot:bootstrap-profile-effective resolved)
                     :path (ailh-boot:bootstrap-profile-path resolved)
                     :base-directory
                     (ailh-boot:bootstrap-profile-base-directory resolved)
                     :name (ailh-boot:bootstrap-profile-name resolved)
                     :patch-paths
                     (copy-list
                      (ailh-boot:bootstrap-profile-patch-paths resolved))
                     :plugin-tree
                     (ailh-boot:bootstrap-profile-plugin-tree resolved)
                     :plugin-tree-explicit-p
                     (ailh-boot:bootstrap-profile-plugin-tree-explicit-p
                      resolved)
                     :deprecations
                     (ailh-boot:bootstrap-profile-deprecations resolved)))))

(defun profile-composition-deprecations (composition)
  "Return deprecation diagnostics detected while composing COMPOSITION."
  (check-type composition profile-composition)
  (copy-tree (%profile-deprecations composition)))

(defun profile-composition-dump (composition)
  "Return a safe deterministic dump of COMPOSITION layers and effective values.

Secret values are redacted; profile composition accessors retain real values."
  (check-type composition profile-composition)
  (bootstrap-redact-profile-values
   (list :profile (and (profile-composition-path composition)
                       (namestring (profile-composition-path composition)))
         :base-directory
         (namestring (profile-composition-base-directory composition))
         :composition (profile-composition-name composition)
         :patches (copy-list (profile-composition-patch-paths composition))
         :layers (mapcar (lambda (layer)
                           (list :name (profile-layer-name layer)
                                 :priority (profile-layer-priority layer)
                                 :source (profile-layer-source layer)
                                 :values (profile-layer-values layer)))
                         (profile-composition-layers composition))
         :plugin-tree (profile-composition-plugin-tree composition)
         :effective (profile-composition-effective composition)
         :deprecations (profile-composition-deprecations composition))))

(defun default-profile-config-dump (&key (composition :headless))
  "Return the shipped default profile composition dump."
  (profile-composition-dump (compose-profile :composition composition)))

(defun profile-config-schema ()
  "Return a safe schema report derived from the shared configuration registry."
  (let ((registry (default-config-schema-registry)))
    (list
     :schema-version (ailh-config:config-schema-version)
     :profile
     (append (config-schema-domain-plists registry :profile-management)
             (config-schema-domain-plists registry :profile-control))
     :runtime (runtime-config-schema)
     :bundles (runtime-bundle-definitions)
     :plugin-bundles (ailh-boot:core-plugin-catalog-bundles
                      (ailh-boot:default-core-plugin-catalog))
     :compositions
     (mapcar (lambda (entry)
               (list :name (getf entry :name)
                     :description (getf entry :description)
                     :values (copy-tree (getf entry :values))))
             +shipped-profile-compositions+)
     :domains (config-schema-domain-names registry))))

(defun profile-plugin-directories (composition)
  "Return configured plugin directories resolved against COMPOSITION's base."
  (check-type composition profile-composition)
  (let* ((effective (profile-composition-effective composition))
         (base (profile-composition-base-directory composition))
         (single (getf effective :plugin-directory))
         (multiple (getf effective :plugin-directories))
         (directories '()))
    (when single
      (setf directories
            (append directories
                    (list (profile-directory-value single base)))))
    (dolist (directory multiple)
      (setf directories
            (append directories
                    (list (profile-directory-value directory base)))))
    directories))
