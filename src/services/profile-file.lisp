(in-package #:ailh-services)

;;; Profile file loading, schema utilities, and composition resolution facade.
;;; Profiles are declarative RFC-0005 definitions resolved by the R4
;;; Composition Manager in AILH-BOOT; this module only reads bounded safe
;;; profile files, merges inheritance/patches, and exposes host-facing helpers.

(register-default-config-domain :profile-management
  :description "Profile runtime/session settings and plugin selection hints."
  :fields
  (list
   (config-field-spec :id :string :allow-nil t :description "Profile identifier.")
   (config-field-spec :session-directory :path :allow-nil t)
   (config-field-spec :start-plugins :boolean :default nil)
   (config-field-spec :provider-id :symbol :allow-nil t)
   (config-field-spec :model :string :allow-nil t)
   (config-field-spec :system-prompt :string :allow-nil t)
   (config-field-spec :max-turns :positive-integer :default 24)
   (config-field-spec :auth-token :string :allow-nil t :secret-p t)
   (config-field-spec :composition :enum :choices '(:headless :tui :serve) :normalizer :keyword)
   (config-field-spec :plugins :list :element-type :plist :allow-nil t
      :description "Layered plugin rows merged by row id into the effective plugin tree.")
   (config-field-spec :plugin-bundles :list :allow-nil t
      :description "Legacy-friendly core bundle selection mapped to Profile :BUNDLES.")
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
  :extends '(:profile-management :profile-control :profile-runtime)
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

(defparameter +profile-file-model-keys+
  '(:id :name :version :description :source :bundles :plugins :configuration :config
    :runtime :plugin-defaults :governance :environment-compatibility :metadata
    :extends :patches)
  "RFC-0005 Profile definition keys accepted at profile-file top level.")

(defparameter +profile-file-configurable-keys+
  (remove-duplicates
   (append (config-schema-domain-keys (default-config-schema-registry) :profile-management)
           (config-schema-domain-keys (default-config-schema-registry) :runtime))
   :test #'eq)
  "Configuration keys allowed in profile top level or :CONFIGURATION.")

(defparameter +shipped-profile-configurations+
  (list
   (list :name :headless
         :description "Non-interactive CLI profile (workspace-write, interactive approval prompt)."
         :values (list :max-turns 24
                       :sandbox-mode :workspace-write
                       :approval-policy :ask))
   (list :name :tui
         :description "Interactive TUI profile with a larger default turn budget."
         :values (list :max-turns 32
                       :sandbox-mode :workspace-write
                       :approval-policy :ask))
   (list :name :serve
         :description "Long-lived control server profile (read-only sandbox, fail-closed approval)."
         :values (list :max-turns 24
                       :sandbox-mode :read-only
                       :approval-policy :never)))
  "Shipped profile configuration defaults selectable with --composition or :COMPOSITION.")

(defun shipped-profile-configurations ()
  "Return shipped profile configuration definitions as fresh plists."
  (mapcar (lambda (entry)
            (list :name (getf entry :name)
                  :description (getf entry :description)
                  :values (copy-tree (getf entry :values))))
          +shipped-profile-configurations+))

(defun profile-configuration-names ()
  "Return the names of available shipped profile configurations."
  (mapcar (lambda (entry) (getf entry :name))
          +shipped-profile-configurations+))

(defun %profile-error (reason &key layer key source)
  (error 'invalid-management-profile
         :reason reason :layer layer :key key :source source))

(defun %proper-keyword-plist-p (value)
  (and (listp value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr always (keywordp key))))

(defun %keyword-or-clean-symbol (value)
  (cond
    ((keywordp value) value)
    ((and (stringp value) (plusp (length value)))
     (intern (string-upcase (substitute #\- #\_ value)) :keyword))
    ((and (symbolp value) value)
     (intern (string-upcase (symbol-name value)) :keyword))
    (t value)))

(defun read-safe-profile-file (pathname)
  "Read one safe S-expression property list from PATHNAME without evaluation."
  (let ((source (merge-pathnames pathname)))
    (handler-case
        (read-safe-config-sexp-file source :package '#:common-lisp-user)
      (invalid-configuration (condition)
        (%profile-error (config-error-reason condition)
                        :layer :profile :source (namestring source))))))

(defun default-profile-path ()
  "Return the preferred per-user profile path."
  (merge-pathnames "profile.sexp" (user-config-directory "ailisp-harness")))

(defun default-profile-paths ()
  "Return candidate per-user profile paths in priority order."
  (mapcar (lambda (directory)
            (merge-pathnames "profile.sexp" directory))
          (user-config-directories "ailisp-harness")))

(defun profile-directory-value (value base)
  "Resolve a profile path VALUE against BASE as a directory pathname."
  (handler-case
      (let ((resolved
              (cond
                ((null value) nil)
                ((pathnamep value)
                 (if (uiop:absolute-pathname-p value)
                     value
                     (merge-pathnames value base)))
                ((stringp value)
                 (merge-pathnames value base))
                (t (%profile-error
                    (format nil "Profile directory must be a path, got ~S." value)
                    :layer :profile)))))
        (uiop:ensure-directory-pathname resolved))
    (invalid-management-profile (condition)
      (error condition))
    (error (condition)
      (%profile-error (format nil "Invalid profile directory ~S: ~A" value condition)
                      :layer :profile))))

(defun %profile-deep-merge (base overlay)
  (let ((result (copy-tree (or base '()))))
    (loop for (key value) on overlay by #'cddr
          do (let ((existing (and (config-plist-key-p result key)
                                  (getf result key))))
               (setf (getf result key)
                     (if (and existing
                              (config-proper-plist-p existing)
                              (config-proper-plist-p value)
                              (%proper-keyword-plist-p existing)
                              (%proper-keyword-plist-p value))
                         (%profile-deep-merge existing value)
                         (copy-tree value)))))
    result))

(defun %profile-merge-row (base overlay)
  (let ((result (copy-tree base)))
    (loop for (key value) on overlay by #'cddr
          do (let ((existing (and (config-plist-key-p result key)
                                  (getf result key))))
               (setf (getf result key)
                     (if (and (member key '(:config :configuration) :test #'eq)
                              existing
                              (config-proper-plist-p existing)
                              (config-proper-plist-p value)
                              (%proper-keyword-plist-p existing)
                              (%proper-keyword-plist-p value))
                         (%profile-deep-merge existing value)
                         (copy-tree value)))))
    result))

(defun %profile-merge-plugin-rows (base overlay &key layer source)
  (let ((result (mapcar #'copy-tree base)))
    (dolist (row overlay result)
      (let* ((id (or (getf row :id) (getf row :plugin)))
             (existing (find id result
                             :key (lambda (item)
                                    (or (getf item :id) (getf item :plugin)))
                             :test #'eq)))
        (if existing
            (let ((old-plugin (getf existing :plugin))
                  (new-plugin (getf row :plugin)))
              (when (and old-plugin new-plugin
                         (not (eq old-plugin new-plugin))
                         (not (or (getf existing :replace)
                                  (getf row :replace))))
                (%profile-error
                 (format nil "Plugin row ~S changes :PLUGIN from ~S to ~S; set :REPLACE T to authorize replacing an existing row. [layer ~S, source ~A]"
                         id old-plugin new-plugin (or layer :profile) source)
                 :layer (or layer :profile) :key :plugins :source source))
              (setf result
                    (mapcar (lambda (item)
                              (if (eq item existing)
                                  (%profile-merge-row item row)
                                  item))
                            result)))
            (setf result (append result (list (copy-tree row)))))))))

(defun %profile-merge-intermediates (base overlay)
  (list
   :id (or (getf overlay :id) (getf base :id))
   :name (or (getf overlay :name) (getf base :name))
   :version (or (getf overlay :version) (getf base :version) "1.0.0")
   :description (or (getf overlay :description) (getf base :description))
   :source (or (getf overlay :source) (getf base :source))
   :bundles
   (let ((combined (copy-list (getf base :bundles))))
     (dolist (bundle (getf overlay :bundles) combined)
       (unless (member bundle combined :test #'equal)
         (setf combined (append combined (list bundle))))))
   :plugins (%profile-merge-plugin-rows (getf base :plugins)
                                        (getf overlay :plugins))
   :configuration (%profile-deep-merge (getf base :configuration)
                                       (getf overlay :configuration))
   :runtime (%profile-deep-merge (getf base :runtime)
                                 (getf overlay :runtime))
   :plugin-defaults (%profile-deep-merge (getf base :plugin-defaults)
                                         (getf overlay :plugin-defaults))
   :governance (%profile-deep-merge (getf base :governance)
                                    (getf overlay :governance))
   :environment-compatibility
   (%profile-deep-merge (getf base :environment-compatibility)
                        (getf overlay :environment-compatibility))
   :metadata (%profile-deep-merge (getf base :metadata)
                                  (getf overlay :metadata))))

(defun %profile-model-key-p (key)
  (member key +profile-file-model-keys+ :test #'eq))

(defun %validate-profile-config-keys (plist source layer)
  (unless (%proper-keyword-plist-p plist)
    (%profile-error "Profile configuration must be a safe keyword property list."
                    :layer layer :source source))
  (loop for (key value) on plist by #'cddr
        do (unless (member key +profile-file-configurable-keys+ :test #'eq)
             (%profile-error
              (format nil "Unknown profile configuration key ~S. [layer ~S, key ~S, source ~A]"
                      key layer key source)
              :layer layer :key key :source source))
           (unless (config-safe-value-p value)
             (%profile-error
              (format nil "Profile value for ~S is not safe data. [layer ~S, key ~S, source ~A]"
                      key layer key source)
              :layer layer :key key :source source)))
  plist)

(defun validate-profile-plist (plist &key (allow-control-keys t) (source nil)
                                        (layer :profile))
  "Validate a raw profile file PLIST and return a detached copy.

Supports RFC-0005 Profile model keys plus configuration keys from the shared
profile/runtime schema. Unknown keys and unsafe values signal
INVALID-MANAGEMENT-PROFILE with layer/key/source context."
  (unless (%proper-keyword-plist-p plist)
    (%profile-error
     (format nil "Profile must be a safe property list. [layer ~S, source ~A]"
             layer source)
     :layer layer :source source))
  (loop for (key value) on plist by #'cddr
        do (cond
             ((%profile-model-key-p key)
              (unless (or allow-control-keys
                          (not (member key '(:extends :patches) :test #'eq)))
                (%profile-error
                 (format nil "Profile control key ~S is not allowed here. [layer ~S, key ~S, source ~A]"
                         key layer key source)
                 :layer layer :key key :source source))
              (unless (or (member key '(:configuration :config :runtime :plugin-defaults
                                         :governance :environment-compatibility :metadata
                                         :extends :patches)
                                  :test #'eq)
                          (config-safe-value-p value))
                (%profile-error
                 (format nil "Profile value for ~S is not safe data. [layer ~S, key ~S, source ~A]"
                         key layer key source)
                 :layer layer :key key :source source)))
             ((member key +profile-file-configurable-keys+ :test #'eq)
              (unless (config-safe-value-p value)
                (%profile-error
                 (format nil "Profile value for ~S is not safe data. [layer ~S, key ~S, source ~A]"
                         key layer key source)
                 :layer layer :key key :source source)))
             (t (%profile-error
                 (format nil "Unknown profile key ~S. [layer ~S, key ~S, source ~A]"
                         key layer key source)
                 :layer layer :key key :source source))))
  (copy-tree plist))

(defun %profile-default-bundles (core-catalog)
  (copy-list (core-plugin-catalog-default-bundle-ids core-catalog)))

(defun %profile-bundle-disabled-p (bundle disabled)
  (let ((value (if (listp bundle) (or (getf bundle :id) (getf bundle :bundle)) bundle)))
    (member value disabled :test #'eq)))

(defun %validate-profile-configuration-values (configuration source layer)
  (ailh-config:validate-config-plist
   (ailh-config:default-config-schema-registry)
   :profile configuration
   :allow-control-p nil
   :layer layer
   :source source
   :error-function
   (lambda (format-control &rest arguments)
     (let ((context (ailh-config:config-current-error-context)))
       (%profile-error
        (apply #'format nil format-control arguments)
        :layer (or (getf context :layer) layer)
        :key (getf context :key)
        :source (or (getf context :source) source))))))

(defun %profile-raw-to-intermediate (raw source core-catalog &key (layer :profile))
  (validate-profile-plist raw :allow-control-keys t :source source :layer layer)
  (let ((config '())
        (plugins-marker nil)
        (plugins '())
        (nested-config '())
        (runtime '())
        (plugin-defaults '())
        (governance '())
        (environment-compatibility '())
        (metadata '())
        (bundles-supplied-p nil)
        (bundles '())
        (plugin-bundles-supplied-p nil)
        (plugin-bundles '())
        (disabled-bundles '())
        (trusted-plugins-supplied-p nil)
        (trusted-plugins nil))
    (dolist (key '(:id :name :version :description :source)) nil)
    (loop for (key value) on raw by #'cddr
          do (cond
               ((eq key :plugins)
                (setf plugins-marker t plugins value))
               ((eq key :configuration)
                (setf nested-config (%profile-deep-merge nested-config value)))
               ((eq key :config)
                (setf nested-config (%profile-deep-merge nested-config value)))
               ((eq key :runtime) (setf runtime value))
               ((eq key :plugin-defaults) (setf plugin-defaults value))
               ((eq key :governance) (setf governance value))
               ((eq key :environment-compatibility) (setf environment-compatibility value))
               ((eq key :metadata) (setf metadata value))
               ((eq key :bundles) (setf bundles-supplied-p t bundles value))
               ((eq key :plugin-bundles)
                (setf plugin-bundles-supplied-p t plugin-bundles value))
               ((eq key :disabled-plugin-bundles) (setf disabled-bundles value))
               ((eq key :trusted-plugins)
                (setf trusted-plugins-supplied-p t trusted-plugins value))
               ((member key '(:extends :patches :composition :id :name :version
                               :description :source)
                        :test #'eq) nil)
               (t (setf config (append config (list key value))))))
    (when nested-config
      (%validate-profile-config-keys nested-config source :configuration))
    (let* ((base-bundles
             (cond
               (bundles-supplied-p (copy-tree bundles))
               (plugin-bundles-supplied-p (copy-tree plugin-bundles))
               (t (%profile-default-bundles core-catalog))))
           (effective-bundles
             (if disabled-bundles
                 (remove-if (lambda (bundle)
                              (%profile-bundle-disabled-p bundle disabled-bundles))
                            base-bundles)
                 base-bundles))
           (merged-governance (copy-tree governance)))
      (when trusted-plugins-supplied-p
        (setf merged-governance
              (let ((copy merged-governance))
                (setf (getf copy :trusted-plugins) (copy-list trusted-plugins))
                copy)))
      (let ((effective-configuration
              (if nested-config
                  (%profile-deep-merge config nested-config)
                  config)))
        (when effective-configuration
          (%validate-profile-configuration-values
           effective-configuration source layer))
        (list :id (getf raw :id)
            :name (getf raw :name)
            :version (or (getf raw :version) "1.0.0")
            :description (getf raw :description)
            :source (or (getf raw :source) source)
            :bundles effective-bundles
            :plugins (if plugins-marker plugins '())
            :configuration effective-configuration
            :runtime runtime
            :plugin-defaults plugin-defaults
            :governance merged-governance
            :environment-compatibility environment-compatibility
            :metadata metadata)))))

(defun %profile-path-value-list (value label source)
  (cond
    ((null value) '())
    ((or (stringp value) (pathnamep value)) (list value))
    ((and (listp value)
          (every (lambda (item) (or (stringp item) (pathnamep item))) value))
     (copy-list value))
    ((and (listp value)
          (every (lambda (item) (and (listp item) (%proper-keyword-plist-p item)
                                     (or (getf item :path) (getf item :file))))
                 value))
     (mapcar (lambda (item) (or (getf item :path) (getf item :file))) value))
    (t (%profile-error (format nil "Profile ~A must be a path or list of paths, got ~S."
                               label value)
                       :layer :profile :source source))))

(defun %profile-resolve-file (value base source)
  (let ((path (merge-pathnames
               (if (pathnamep value) value (pathname value))
               base)))
    (block file
      (handler-case
          (return-from file (truename path))
        (error ()
          (%profile-error (format nil "Profile file ~A does not exist." path)
                          :layer :profile :source source))))))

(defun %load-profile-intermediate (source &key base-directory visited core-catalog (layer :profile))
  (cond
    ((or (stringp source) (pathnamep source))
     (let* ((base (or base-directory (uiop:getcwd)))
            (path (%profile-resolve-file source base (namestring source)))
            (source-name (namestring path)))
       (when (member path visited :test #'equal)
         (%profile-error (format nil "Cyclic profile :EXTENDS reference ~A." path)
                         :layer :profile :source source-name))
       (let* ((raw (read-safe-profile-file path))
              (directory (uiop:pathname-directory-pathname path))
              (raw-intermediate
                (%profile-raw-to-intermediate raw source-name core-catalog :layer layer))
              (parent-values (%profile-path-value-list
                              (getf raw :extends) ":extends" source-name))
              (merged (list :id (getf raw-intermediate :id)
                            :name nil :version "1.0.0" :description nil
                            :source source-name :bundles '() :plugins '()
                            :configuration '() :runtime '() :plugin-defaults '()
                            :governance '() :environment-compatibility '()
                            :metadata '())))
         (dolist (parent parent-values)
           (let* ((parent-path (%profile-resolve-file parent directory source-name))
                  (parent-intermediate
                    (%load-profile-intermediate
                     parent-path :base-directory directory
                     :visited (cons path visited)
                     :core-catalog core-catalog)))
             (setf merged (%profile-merge-intermediates merged parent-intermediate))))
         (setf merged (%profile-merge-intermediates merged raw-intermediate))
         (dolist (patch-value (%profile-path-value-list
                               (getf raw :patches) ":patches" source-name))
           (let* ((patch-path (%profile-resolve-file patch-value directory source-name))
                  (patch-raw (read-safe-profile-file patch-path))
                  (patch-intermediate
                    (%profile-raw-to-intermediate patch-raw
                                                  (namestring patch-path)
                                                  core-catalog
                                                  :layer :patch)))
             (setf (getf patch-intermediate :id) nil
                   (getf patch-intermediate :version) nil
                   (getf patch-intermediate :source) nil
                   (getf patch-intermediate :bundles) '()
                   (getf patch-intermediate :metadata) '())
             (setf merged (%profile-merge-intermediates merged patch-intermediate))))
         (when (null (getf merged :id))
           (setf (getf merged :id)
                 (pathname-name path)))
         merged)))
    ((%proper-keyword-plist-p source)
     (%profile-raw-to-intermediate source (or (getf source :source) "profile")
                                   core-catalog :layer layer))
    (t (%profile-error (format nil "Profile source must be a file path or property list, got ~S."
                               source)
                       :layer :profile))))

(defun %profile-intermediate-to-plist (intermediate)
  (append
   (list :id (or (getf intermediate :id) "profile")
         :version (or (getf intermediate :version) "1.0.0"))
   (when (getf intermediate :name) (list :name (getf intermediate :name)))
   (when (getf intermediate :description)
     (list :description (getf intermediate :description)))
   (when (getf intermediate :source)
     (list :source (getf intermediate :source)))
   (list :bundles (copy-tree (getf intermediate :bundles))
         :plugins (copy-tree (getf intermediate :plugins))
         :configuration (copy-tree (getf intermediate :configuration)))
   (when (getf intermediate :runtime)
     (list :runtime (copy-tree (getf intermediate :runtime))))
   (when (getf intermediate :plugin-defaults)
     (list :plugin-defaults (copy-tree (getf intermediate :plugin-defaults))))
   (when (getf intermediate :governance)
     (list :governance (copy-tree (getf intermediate :governance))))
   (when (getf intermediate :environment-compatibility)
     (list :environment-compatibility
           (copy-tree (getf intermediate :environment-compatibility))))
   (when (getf intermediate :metadata)
     (list :metadata (copy-tree (getf intermediate :metadata))))))

(defun load-profile (source &key (base-directory (uiop:getcwd)) composition patches
                            (core-catalog (default-core-plugin-catalog)))
  "Load SOURCE into an RFC-0005 PROFILE object.

SOURCE may be a safe profile file path/buffer or a profile plist. Profile
`:extends` file chains and `:patches` overlays are merged deterministically.
COMPOSITION applies shipped profile configuration defaults before profile
values; explicit PATCHES are applied last."
  (when (profile-p source)
    (return-from load-profile source))
  (let* ((intermediate
           (%load-profile-intermediate
            source :base-directory base-directory :visited nil
            :core-catalog core-catalog))
         (composition-name
           (%keyword-or-clean-symbol
            (or composition
                (let ((value (if (or (stringp source) (pathnamep source))
                                 (let ((raw (read-safe-profile-file (merge-pathnames source base-directory))))
                                   (getf raw :composition))
                                 (getf source :composition))))
                  (%keyword-or-clean-symbol value)))))
         (shipped (find composition-name +shipped-profile-configurations+
                        :key (lambda (entry) (getf entry :name)) :test #'eq))
         (configuration (copy-tree (getf intermediate :configuration))))
    (when (and composition-name (null shipped))
      (%profile-error (format nil "Unknown profile composition ~S." composition-name)
                      :layer :profile :key :composition))
    (when shipped
      (setf configuration
            (%profile-deep-merge (copy-tree (getf shipped :values)) configuration)))
    (dolist (patch patches)
      (let* ((patch-intermediate
               (%load-profile-intermediate
                patch :base-directory base-directory :visited nil
                :core-catalog core-catalog :layer :patch)))
        (setf configuration
              (%profile-deep-merge configuration
                                   (getf patch-intermediate :configuration)))
        (when (getf patch-intermediate :plugins)
          (setf (getf intermediate :plugins)
                (%profile-merge-plugin-rows
                 (getf intermediate :plugins)
                 (getf patch-intermediate :plugins))))
        (when (getf patch-intermediate :runtime)
          (setf (getf intermediate :runtime)
                (%profile-deep-merge (getf intermediate :runtime)
                                     (getf patch-intermediate :runtime))))
        (when (getf patch-intermediate :governance)
          (setf (getf intermediate :governance)
                (%profile-deep-merge (getf intermediate :governance)
                                     (getf patch-intermediate :governance))))
        (when (getf patch-intermediate :plugin-defaults)
          (setf (getf intermediate :plugin-defaults)
                (%profile-deep-merge (getf intermediate :plugin-defaults)
                                     (getf patch-intermediate :plugin-defaults))))
        (when (getf patch-intermediate :environment-compatibility)
          (setf (getf intermediate :environment-compatibility)
                (%profile-deep-merge
                 (getf intermediate :environment-compatibility)
                 (getf patch-intermediate :environment-compatibility))))))
    (setf (getf intermediate :configuration) configuration)
    (when patches
      (let ((patch-paths
              (mapcar (lambda (patch)
                        (namestring
                         (handler-case
                             (truename (merge-pathnames patch base-directory))
                           (error () patch))))
                      patches))
            (metadata (copy-list (getf intermediate :metadata))))
        (setf (getf metadata :patch-paths) patch-paths
              (getf intermediate :metadata) metadata)))
    (setf (getf intermediate :configuration) configuration)
    (handler-case
        (apply #'make-profile (%profile-intermediate-to-plist intermediate))
      (invalid-composition (condition)
        (%profile-error (format nil "Invalid profile definition: ~A" condition)
                        :layer :profile
                        :source (getf intermediate :source)))
      (error (condition)
        (if (typep condition 'invalid-management-profile)
            (error condition)
            (%profile-error (format nil "Invalid profile definition: ~A" condition)
                            :layer :profile
                            :source (getf intermediate :source)))))))

(defun %default-external-descriptors ()
  (let ((descriptors '())
        (seen (make-hash-table :test #'eq)))
    (dolist (directory (default-plugin-directories) (nreverse descriptors))
      (when (and directory (probe-file directory))
        (dolist (descriptor (discover-plugin-descriptors directory))
          (let ((id (plugin-descriptor-id descriptor)))
            (unless (nth-value 1 (gethash id seen))
              (setf (gethash id seen) t)
              (push descriptor descriptors))))))))

(defun make-headless-composition-manager (&key host catalog core-catalog)
  "Create the Composition Manager used by headless/CLI/control hosts.

The manager owns the built-in core catalog (seeded core bundles),
external plugin descriptors discovered from user plugin directories, and the
R4 RFC-0005 composition contracts."
  (let* ((resolved-core (or core-catalog (default-core-plugin-catalog)))
         (resolved-catalog
           (or catalog
               (and host (bootstrap-host-catalog host))
               (make-plugin-catalog
                :descriptors (%default-external-descriptors)))))
    (make-composition-manager
     :catalog resolved-catalog
     :core-catalog resolved-core
     :host host
     :schema-domain :profile
     :schema (profile-config-schema))))

(defun profile-config-schema ()
  "Return a capability-free schema summary for profile composition."
  (let ((registry (default-config-schema-registry)))
    (list :schema-version (config-schema-version)
          :domains (config-schema-domain-names registry)
          :configurations (shipped-profile-configurations)
          :compositions (shipped-profile-configurations)
          :profile-model-keys (copy-list +profile-file-model-keys+)
          :profile-bundles
          (core-plugin-catalog-bundles (default-core-plugin-catalog)))))

(defun %composition-id-text (id)
  (cond
    ((stringp id) id)
    ((symbolp id) (string-downcase (symbol-name id)))
    (t (princ-to-string id))))

(defun composition-profile-dump (composition)
  "Return a safe deterministic dump of an RFC-0005 COMPOSITION."
  (check-type composition composition)
  (let* ((effective (copy-tree (composition-configuration composition)))
         (id-text (%composition-id-text (composition-id composition))))
    (unless (loop for (key nil) on effective by #'cddr thereis (eq key :id))
      (setf effective (cons :id (cons id-text effective))))
    (bootstrap-redact-profile-values
   (list :composition (composition-id composition)
         :profile (composition-id composition)
         :profile-version (composition-profile-version composition)
         :source (composition-source composition)
         :state (composition-state composition)
         :state-history (composition-state-history composition)
         :environment-name (composition-environment-name composition)
         :bundles (composition-bundles composition)
         :plugins (composition-plugins composition)
         :activation-order (composition-activation-order composition)
         :layers (mapcar (lambda (layer)
                           (list :kind (composition-layer-kind layer)
                                 :name (config-layer-name layer)
                                 :priority (config-layer-priority layer)
                                 :source (config-layer-source layer)
                                 :source-id (composition-layer-source-id layer)))
                         (composition-configuration-layers composition))
         :plugin-tree (composition-plugin-tree composition)
         :patches (copy-list
                   (or (getf (profile-metadata (composition-profile composition))
                             :patch-paths)
                       '()))
         :effective effective
         :governance (composition-governance-report composition)
         :lock-manifest (composition-lock-manifest-to-plist
                         (composition-lock-manifest composition))))))

(defun profile-configuration-dump (composition)
  "Alias for COMPOSITION-PROFILE-DUMP for host diagnostics surfaces."
  (composition-profile-dump composition))

(defun resolve-profile (source &key manager (core-catalog (default-core-plugin-catalog))
                                 (environment nil environment-supplied-p)
                                 environment-name
                                 (overrides nil overrides-supplied-p)
                                 (runtime-overrides nil runtime-overrides-supplied-p)
                                 (plugin-defaults nil plugin-defaults-supplied-p)
                                 (governance nil governance-supplied-p)
                                 approval-hook schema-domain)
  "Resolve SOURCE (path, plist, PROFILE, or COMPOSITION) into a COMPOSITION."
  (when (composition-p source)
    (return-from resolve-profile source))
  (let* ((manager (or manager
                      (make-headless-composition-manager
                       :core-catalog core-catalog)))
         (profile (if (profile-p source)
                      source
                      (load-profile source :core-catalog core-catalog)))
         (arguments
           (append
            (list :schema-domain (or schema-domain :profile))
            (when environment-supplied-p (list :environment environment))
            (when environment-name (list :environment-name environment-name))
            (when overrides-supplied-p (list :overrides overrides))
            (when runtime-overrides-supplied-p
              (list :runtime-overrides runtime-overrides))
            (when plugin-defaults-supplied-p
              (list :plugin-defaults plugin-defaults))
            (when governance-supplied-p (list :governance governance))
            (when approval-hook (list :approval-hook approval-hook)))))
    (apply #'resolve-composition manager profile arguments)))

(defun default-profile-config-dump (&key (composition :headless) (core-catalog (default-core-plugin-catalog)))
  "Return the default profile composition dump for COMPOSITION."
  (let* ((composition-name (%keyword-or-clean-symbol composition))
         (manager (make-headless-composition-manager :core-catalog core-catalog))
         (profile (load-profile
                   (list :id (if (keywordp composition-name)
                                 (string-downcase (symbol-name composition-name))
                                 (princ-to-string composition-name)))
                   :composition composition-name
                   :core-catalog core-catalog))
         (resolved (resolve-composition manager profile :schema-domain :profile)))
    (composition-profile-dump resolved)))
