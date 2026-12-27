(in-package #:ailh-boot)

;;; R4 — Profile, Composition, Composition Plan, Lock Manifest, and Composition Manager

(defparameter +composition-config-precedence+
  '(:plugin-defaults
    :bundle-configuration
    :profile-configuration
    :environment-configuration
    :explicit-runtime-overrides)
  "Fixed configuration precedence from lowest to highest priority.")

(defparameter +composition-layer-tier-priorities+
  '((:plugin-defaults . 0)
    (:bundle-configuration . 1000)
    (:profile-configuration . 2000)
    (:environment-configuration . 3000)
    (:explicit-runtime-overrides . 4000))
  "Base layer priority for each composition configuration tier.")

(defun composition-config-precedence ()
  "Return the fixed configuration precedence list, lowest to highest."
  (copy-list +composition-config-precedence+))

(defun %composition-layer-tier-priority (kind)
  (let ((entry (assoc kind +composition-layer-tier-priorities+ :test #'eq)))
    (unless entry
      (error 'invalid-composition
             :reason (format nil "Unknown composition configuration layer kind ~S." kind)))
    (cdr entry)))

(defclass composition-configuration-layer (config-layer)
  ((kind :initarg :kind :reader composition-layer-kind)
   (source-id :initarg :source-id :initform nil
              :reader composition-layer-source-id))
  (:documentation "One configuration layer with its fixed composition precedence kind."))

(defun composition-layer-p (value)
  "Return true when VALUE is a COMPOSITION-CONFIGURATION-LAYER."
  (typep value 'composition-configuration-layer))

(defun %make-composition-layer (kind name source values &key source-id (priority-offset 0))
  (unless (member kind +composition-config-precedence+ :test #'eq)
    (error 'invalid-composition
           :reason (format nil "Unknown composition layer kind ~S." kind)))
  (make-instance 'composition-configuration-layer
                 :kind kind
                 :name name
                 :priority (+ (%composition-layer-tier-priority kind)
                              priority-offset)
                 :source source
                 :values (copy-tree values)
                 :source-id source-id))

(defun %composition-keyword-plist-p (value)
  (and (config-proper-plist-p value)
       (config-safe-value-p value)
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %composition-deep-merge (base overlay)
  (let ((result (copy-tree base)))
    (loop for (key value) on overlay by #'cddr
          for existing = (when (config-plist-key-p result key)
                           (getf result key))
          for merged =
            (if (and existing value
                     (%composition-keyword-plist-p existing)
                     (%composition-keyword-plist-p value))
                (%composition-deep-merge existing value)
                (copy-tree value))
          do (setf result (config-plist-set result key merged)))
    result))

(defun %composition-validate-config-values (value label)
  (unless (or (null value) (%composition-keyword-plist-p value))
    (error 'invalid-composition
           :reason (format nil "~A must be NIL or a safe property list with keyword keys, got ~S."
                           label value)))
  (copy-tree value))

(defun %composition-resolve-config-layers (layers &key (schema-domain nil))
  (let* ((ordered (stable-sort (copy-list layers) #'<
                               :key #'config-layer-priority))
         (effective '())
         (normalized '()))
    (dolist (layer ordered)
      (let* ((values
               (%composition-validate-config-values
                (config-layer-values layer)
                (format nil "Composition configuration layer ~S"
                        (config-layer-name layer))))
             (values
               (if schema-domain
                   (handler-case
                       (validate-config-plist
                        (default-config-schema-registry) schema-domain values
                        :allow-control-p t
                        :validate-children nil
                        :description "composition configuration"
                        :layer (config-layer-name layer)
                        :source (config-layer-source layer)
                        :error-function
                        (lambda (control &rest arguments)
                          (let ((context (config-current-error-context)))
                            (error 'invalid-composition
                                   :reason (apply #'format nil control arguments)
                                   :composition-id (getf context :layer)))))
                     (invalid-configuration (condition)
                       (error 'invalid-composition
                              :reason (config-error-reason condition))))
                   values)))
        (setf effective (%composition-deep-merge effective values))
        (push (if (typep layer 'composition-configuration-layer)
                  (make-instance 'composition-configuration-layer
                                 :kind (composition-layer-kind layer)
                                 :source-id (composition-layer-source-id layer)
                                 :name (config-layer-name layer)
                                 :priority (config-layer-priority layer)
                                 :source (config-layer-source layer)
                                 :values (copy-tree values))
                  (make-instance 'config-layer
                                 :name (config-layer-name layer)
                                 :priority (config-layer-priority layer)
                                 :source (config-layer-source layer)
                                 :values (copy-tree values)))
              normalized)))
    (values effective (nreverse normalized))))

;;; Profile model

(defclass profile ()
  ((id :initarg :id :reader profile-id)
   (name :initarg :name :initform nil :reader profile-name)
   (version :initarg :version :reader profile-version)
   (description :initarg :description :initform nil :reader profile-description)
   (bundles :initarg :bundles :initform '() :reader %profile-bundle-references)
   (plugins :initarg :plugins :initform '() :reader %profile-plugin-references)
   (configuration :initarg :configuration :initform nil :reader %profile-configuration)
   (runtime :initarg :runtime :initform nil :reader %profile-runtime-config)
   (plugin-defaults :initarg :plugin-defaults :initform nil :reader %profile-plugin-defaults)
   (governance :initarg :governance :initform nil :reader %profile-governance)
   (environment-compatibility :initarg :environment-compatibility :initform nil
                              :reader %profile-environment-compatibility)
   (metadata :initarg :metadata :initform nil :reader %profile-metadata-slot)
   (source :initarg :source :initform nil :reader profile-source)
   (extends :initarg :extends :initform '() :reader %profile-extends-references))
  (:documentation "Declarative Profile definition combining bundles, plugins, configuration, runtime settings, governance, and environment compatibility."))

(defun profile-p (value)
  "Return true when VALUE is a PROFILE."
  (typep value 'profile))

(defun %normalize-profile-reference (raw)
  (cond
    ((or (and raw (symbolp raw))
         (and (stringp raw) (plusp (length raw))))
     (list :id (%composition-name-key raw "Profile reference" 'invalid-composition)
           :required t))
    ((and (listp raw) (evenp (length raw)) raw)
     (let ((allowed '(:id :profile :version :exact-version :min-version :max-version
                      :exclusive-min-version :exclusive-max-version :compatible-major-version :required))
           (seen '()))
       (loop for (key nil) on raw by #'cddr
             do (unless (member key allowed :test #'eq)
                  (error 'invalid-composition
                         :reason (format nil "Unknown profile reference key ~S." key)))
                (when (member key seen :test #'eq)
                  (error 'invalid-composition
                         :reason (format nil "Duplicate profile reference key ~S." key)))
                (push key seen))
       (let* ((id (%composition-name-key
                   (or (getf raw :id) (getf raw :profile))
                   "Profile reference :id" 'invalid-composition))
              (required (let ((value (getf raw :required t)))
                          (unless (member value '(t nil) :test #'eq)
                            (error 'invalid-composition
                                   :reason (format nil "Profile reference :required must be T or NIL, got ~S."
                                                   value)))
                          (not (null value)))))
         (append (list :id id :required required)
                 (%normalize-composition-version-fields
                  raw (format nil "Profile reference ~S" id)
                  'invalid-composition)))))
    (t
     (error 'invalid-composition
            :reason (format nil "Profile reference must be a profile id or property list, got ~S."
                            raw)))))

(defun %normalize-profile-plugin-entry (raw)
  (cond
    ((or (and raw (symbolp raw))
         (and (stringp raw) (plusp (length raw))))
     (let ((id (%composition-plugin-id-key raw "Profile plugin" 'invalid-composition)))
       (list :id id :plugin id :required t)))
    ((and (listp raw) (evenp (length raw)) raw)
     (let ((allowed '(:id :plugin :plugin-id :version :exact-version :min-version
                      :max-version :exclusive-min-version :exclusive-max-version
                      :compatible-major-version :required :configuration :config :disabled :replace
                      :service-binding))
           (seen '()))
       (loop for (key nil) on raw by #'cddr
             do (unless (member key allowed :test #'eq)
                  (error 'invalid-composition
                         :reason (format nil "Unknown profile plugin entry key ~S." key)))
                (when (member key seen :test #'eq)
                  (error 'invalid-composition
                         :reason (format nil "Duplicate profile plugin entry key ~S." key)))
                (push key seen))
       (let* ((plugin-id (%composition-plugin-id-key
                          (or (getf raw :plugin)
                              (getf raw :plugin-id)
                              (getf raw :id))
                          "Profile plugin :plugin" 'invalid-composition))
              (row-id (if (config-plist-key-p raw :id)
                          (%composition-plugin-id-key (getf raw :id)
                                                      "Profile plugin :id" 'invalid-composition)
                          plugin-id))
              (required (let ((value (getf raw :required t)))
                          (unless (member value '(t nil) :test #'eq)
                            (error 'invalid-composition
                                   :reason (format nil "Profile plugin entry :required must be T or NIL, got ~S."
                                                   value)))
                          (not (null value))))
              (disabled (let ((value (getf raw :disabled nil)))
                          (unless (member value '(t nil) :test #'eq)
                            (error 'invalid-composition
                                   :reason (format nil "Profile plugin entry :disabled must be T or NIL, got ~S."
                                                   value)))
                          value))
              (replace (let ((value (getf raw :replace nil)))
                         (unless (member value '(t nil) :test #'eq)
                           (error 'invalid-composition
                                  :reason (format nil "Profile plugin entry :replace must be T or NIL, got ~S."
                                                  value)))
                         value))
              (result
                (append (list :id row-id :plugin plugin-id :required required)
                        (when disabled (list :disabled t))
                        (when replace (list :replace t))
                        (%normalize-composition-version-fields
                         raw (format nil "Profile plugin ~S" plugin-id)
                         'invalid-composition))))
         (let ((config (or (getf raw :configuration) (getf raw :config))))
           (when config
             (setf result
                   (append result
                           (list :configuration
                                 (%composition-validate-config-values
                                  config
                                  (format nil "Profile plugin ~S configuration" plugin-id)))))))
         (when (config-plist-key-p raw :service-binding)
           (let ((binding (getf raw :service-binding)))
             (unless (or (null binding)
                         (symbolp binding)
                         (and (listp binding) (evenp (length binding))))
               (error 'invalid-composition
                      :reason (format nil "Profile plugin ~S :service-binding must be NIL, a service id, or a plist, got ~S."
                                      plugin-id binding)))
             (setf result (append result (list :service-binding (copy-tree binding))))))
         result)))
    (t
     (error 'invalid-composition
            :reason (format nil "Profile plugin entry must be a plugin id or property list, got ~S."
                            raw)))))

(defun make-profile (&key id name (version +bundle-default-version+) description
                          bundles plugins configuration config runtime
                          plugin-defaults governance
                          environment-compatibility metadata source extends)
  "Create and validate a PROFILE definition."
  (let* ((normalized-id (%composition-name-key id "Profile :id" 'invalid-composition))
         (normalized-version
           (%composition-validate-version-string
            version (format nil "Profile ~S :version" normalized-id)
            'invalid-composition))
         (normalized-bundles
           (let ((seen '())
                 (result '()))
             (dolist (raw bundles (nreverse result))
               (let ((reference (%normalize-bundle-reference
                                 raw (format nil "Profile ~S bundle" normalized-id)
                                 'invalid-composition)))
                 (when (member (getf reference :id) seen :test #'eq)
                   (error 'invalid-composition
                          :reason (format nil "Profile ~S contains duplicate bundle reference ~S."
                                          normalized-id (getf reference :id))))
                 (push (getf reference :id) seen)
                 (push reference result)))))
         (normalized-plugins
           (let ((seen '())
                 (result '()))
             (unless (or (null plugins) (listp plugins))
               (error 'invalid-composition
                      :reason (format nil "Profile ~S :plugins must be a list, got ~S."
                                      normalized-id plugins)))
             (dolist (raw plugins (nreverse result))
               (let ((entry (%normalize-profile-plugin-entry raw)))
                 (when (member (getf entry :id) seen :test #'eq)
                   (error 'invalid-composition
                          :reason (format nil "Profile ~S contains duplicate plugin entry ~S."
                                          normalized-id (getf entry :id))))
                 (push (getf entry :id) seen)
                 (push entry result)))))
         (normalized-extends
           (let ((seen '())
                 (result '()))
             (unless (or (null extends) (listp extends))
               (error 'invalid-composition
                      :reason (format nil "Profile ~S :extends must be a list, got ~S."
                                      normalized-id extends)))
             (dolist (raw extends (nreverse result))
               (let ((reference (%normalize-profile-reference raw)))
                 (when (member (getf reference :id) seen :test #'eq)
                   (error 'invalid-composition
                          :reason (format nil "Profile ~S contains duplicate :extends reference ~S."
                                          normalized-id (getf reference :id))))
                 (push (getf reference :id) seen)
                 (push reference result))))))
    (when (and name (not (or (stringp name) (symbolp name))))
      (error 'invalid-composition
             :reason (format nil "Profile name must be NIL, a string, or symbol, got ~S." name)))
    (when (and description (not (stringp description)))
      (error 'invalid-composition
             :reason (format nil "Profile description must be NIL or a string, got ~S." description)))
    (when (and source (not (stringp source)))
      (error 'invalid-composition
             :reason (format nil "Profile source must be NIL or a string, got ~S." source)))
    (let ((merged-configuration (or configuration config)))
      (make-instance 'profile
                     :id normalized-id
                     :name (if name
                               (if (stringp name) name (symbol-name name))
                               (string-downcase (symbol-name normalized-id)))
                     :version normalized-version
                     :description description
                     :bundles normalized-bundles
                     :plugins normalized-plugins
                     :configuration
                     (%composition-validate-config-values
                      merged-configuration
                      (format nil "Profile ~S :configuration" normalized-id))
                     :runtime
                     (%composition-validate-config-values
                      runtime
                      (format nil "Profile ~S :runtime" normalized-id))
                     :plugin-defaults
                     (%composition-validate-config-values
                      plugin-defaults
                      (format nil "Profile ~S :plugin-defaults" normalized-id))
                     :governance
                     (%composition-validate-config-values
                      governance
                      (format nil "Profile ~S :governance" normalized-id))
                     :environment-compatibility
                     (%composition-validate-config-values
                      environment-compatibility
                      (format nil "Profile ~S :environment-compatibility" normalized-id))
                     :metadata
                     (%composition-safe-data metadata
                                             (format nil "Profile ~S :metadata" normalized-id)
                                             'invalid-composition)
                     :source source
                     :extends normalized-extends))))

(defun parse-profile (value &key source)
  "Coerce VALUE (a PROFILE or property list) into a validated PROFILE."
  (cond
    ((typep value 'profile) value)
    ((and (listp value) (evenp (length value)) value)
     (let* ((plist (copy-list value))
            (allowed '(:id :name :version :description :bundles :plugins
                       :configuration :config :runtime :plugin-defaults
                       :governance :environment-compatibility :metadata
                       :source :extends))
            (seen '()))
       (loop for (key nil) on plist by #'cddr
             do (unless (member key allowed :test #'eq)
                  (error 'invalid-composition
                         :reason (format nil "Unknown profile definition key ~S." key)))
                (when (member key seen :test #'eq)
                  (error 'invalid-composition
                         :reason (format nil "Duplicate profile definition key ~S." key)))
                (push key seen))
       (when source (setf (getf plist :source) source))
       (apply #'make-profile plist)))
    (t
     (error 'invalid-composition
            :reason (format nil "Profile definition must be a PROFILE or property list, got ~S."
                            value)))))

(defun profile-bundle-references (profile)
  "Return PROFILE's normalized bundle reference plists."
  (check-type profile profile)
  (copy-tree (%profile-bundle-references profile)))

(defun profile-bundles (profile)
  "Return PROFILE's referenced bundle ids."
  (check-type profile profile)
  (mapcar (lambda (reference) (getf reference :id))
          (%profile-bundle-references profile)))

(defun profile-plugin-references (profile)
  "Return PROFILE's normalized plugin entries."
  (check-type profile profile)
  (copy-tree (%profile-plugin-references profile)))

(defun profile-plugins (profile)
  "Return PROFILE's referenced plugin ids in declaration order."
  (check-type profile profile)
  (remove-duplicates
   (mapcar (lambda (entry) (getf entry :plugin))
           (%profile-plugin-references profile))
   :test #'eq :from-end t))

(defun profile-configuration (profile)
  "Return a fresh copy of PROFILE's configuration plist."
  (check-type profile profile)
  (copy-tree (%profile-configuration profile)))

(defun profile-runtime (profile)
  "Return a fresh copy of PROFILE's runtime configuration plist."
  (check-type profile profile)
  (copy-tree (%profile-runtime-config profile)))

(defun profile-plugin-defaults (profile)
  "Return a fresh copy of PROFILE's plugin defaults plist."
  (check-type profile profile)
  (copy-tree (%profile-plugin-defaults profile)))

(defun profile-governance (profile)
  "Return a fresh copy of PROFILE's governance policy plist."
  (check-type profile profile)
  (copy-tree (%profile-governance profile)))

(defun profile-environment-compatibility (profile)
  "Return a fresh copy of PROFILE's environment compatibility plist."
  (check-type profile profile)
  (copy-tree (%profile-environment-compatibility profile)))

(defun profile-metadata (profile)
  "Return a fresh copy of PROFILE's metadata."
  (check-type profile profile)
  (copy-tree (%profile-metadata-slot profile)))

(defun profile-extends (profile)
  "Return PROFILE's parent profile references."
  (check-type profile profile)
  (copy-tree (%profile-extends-references profile)))

(defclass profile-registry ()
  ((profiles :initform (make-hash-table :test #'eq)
             :reader %profile-registry-table)
   (order :initform '()
          :accessor %profile-registry-order)
   (lock :initform (make-lock :name "profile-registry")
         :reader %profile-registry-lock))
  (:documentation "Registry of named PROFILE definitions keyed by unique profile id."))

(defun make-profile-registry ()
  "Create an empty profile registry."
  (make-instance 'profile-registry))

(defun profile-registry-p (value)
  "Return true when VALUE is a PROFILE-REGISTRY."
  (typep value 'profile-registry))

(defgeneric register-profile (registry profile &key replace)
  (:documentation "Register PROFILE in REGISTRY; existing ids require REPLACE true.")
  (:method ((registry profile-registry) profile &key replace)
    (let ((normalized (parse-profile profile)))
      (with-lock ((%profile-registry-lock registry))
        (let ((existing (gethash (profile-id normalized)
                                 (%profile-registry-table registry))))
          (when (and existing (not replace))
            (error 'duplicate-profile
                   :profile-id (profile-id normalized)
                   :reason (format nil "Profile ~S is already registered."
                                   (profile-id normalized))))
          (unless existing
            (setf (%profile-registry-order registry)
                  (append (%profile-registry-order registry)
                          (list (profile-id normalized)))))
          (setf (gethash (profile-id normalized)
                         (%profile-registry-table registry))
                normalized)))
      normalized)))

(defgeneric unregister-profile (registry profile-id)
  (:documentation "Remove PROFILE-ID from REGISTRY and return true when removed.")
  (:method ((registry profile-registry) profile-id)
    (let ((id (%normalize-core-bundle-id profile-id)))
      (with-lock ((%profile-registry-lock registry))
        (let ((existing (gethash id (%profile-registry-table registry))))
          (when existing
            (remhash id (%profile-registry-table registry))
            (setf (%profile-registry-order registry)
                  (remove id (%profile-registry-order registry) :test #'eq))
            t))))))

(defgeneric find-profile (registry profile-id)
  (:documentation "Return the registered PROFILE for PROFILE-ID, or NIL.")
  (:method ((registry profile-registry) profile-id)
    (with-lock ((%profile-registry-lock registry))
      (gethash (%normalize-core-bundle-id profile-id)
               (%profile-registry-table registry)))))

(defgeneric list-profiles (registry)
  (:documentation "Return registered PROFILE definitions in registration order."))

(defmethod list-profiles ((registry profile-registry))
  (with-lock ((%profile-registry-lock registry))
    (loop for id in (%profile-registry-order registry)
          for profile = (gethash id (%profile-registry-table registry))
          when profile collect profile)))

(defun profile-registry-ids (registry)
  "Return registered profile ids in deterministic registration order."
  (check-type registry profile-registry)
  (with-lock ((%profile-registry-lock registry))
    (copy-list (%profile-registry-order registry))))

;;; Composition Manager

(defclass composition-manager ()
  ((bundle-registry :initarg :bundle-registry :reader composition-manager-bundle-registry)
   (profile-registry :initarg :profile-registry :reader composition-manager-profile-registry)
   (catalog :initarg :catalog :initform nil :accessor composition-manager-catalog)
   (core-catalog :initarg :core-catalog :reader composition-manager-core-catalog)
   (host :initarg :host :initform nil :accessor composition-manager-host)
   (plugin-defaults :initarg :plugin-defaults :initform nil
                    :accessor %composition-manager-plugin-defaults)
   (environment :initarg :environment :initform nil
                :accessor %composition-manager-environment)
   (overrides :initarg :overrides :initform nil
              :accessor %composition-manager-overrides)
   (governance :initarg :governance :initform nil
               :accessor %composition-manager-governance)
   (approval-hook :initarg :approval-hook :initform nil
                  :accessor composition-manager-approval-hook)
   (active-execution-protector :initarg :active-execution-protector
                               :initform nil
                               :accessor composition-manager-active-execution-protector)
   (schema-domain :initarg :schema-domain :initform nil
                  :reader composition-manager-schema-domain)
   (schema :initarg :schema :initform nil
           :reader composition-manager-schema)
   (lock :initform (make-lock :name "composition-manager")
         :reader %composition-manager-lock))
  (:documentation "Composition Manager resolving Profiles and Bundles into deterministic validated plans, lock manifests, activations, and profile switches."))

(defun composition-manager-p (value)
  (typep value 'composition-manager))

(defun %seed-core-bundles (registry core-catalog)
  (dolist (definition (core-plugin-catalog-bundles core-catalog) registry)
    (register-bundle
     registry
     (make-bundle
      :id (getf definition :id)
      :version +bundle-default-version+
      :description (getf definition :description)
      :plugins (copy-list (getf definition :plugin-ids))
      :source "core plugin catalog")
     :replace t)))

(defun make-composition-manager
    (&key (bundles nil) (profiles nil) catalog
          (core-catalog (default-core-plugin-catalog))
          host plugin-defaults environment overrides governance
          approval-hook active-execution-protector schema-domain schema
          (seed-core-bundles t))
  "Create a COMPOSITION-MANAGER with optional preloaded bundles and profiles."
  (check-type core-catalog core-plugin-catalog)
  (let* ((bundle-registry (make-bundle-registry))
         (profile-registry (make-profile-registry))
         (manager
           (make-instance 'composition-manager
                          :bundle-registry bundle-registry
                          :profile-registry profile-registry
                          :catalog (or catalog (make-plugin-catalog))
                          :core-catalog core-catalog
                          :host host
                          :plugin-defaults
                          (%composition-validate-config-values
                           plugin-defaults "Composition manager :plugin-defaults")
                          :environment
                          (%composition-validate-config-values
                           environment "Composition manager :environment")
                          :overrides
                          (%composition-validate-config-values
                           overrides "Composition manager :overrides")
                          :governance
                          (%composition-validate-config-values
                           governance "Composition manager :governance")
                          :approval-hook approval-hook
                          :active-execution-protector active-execution-protector
                          :schema-domain schema-domain
                          :schema schema)))
    (when seed-core-bundles
      (%seed-core-bundles bundle-registry core-catalog))
    (dolist (bundle bundles)
      (register-bundle manager bundle))
    (dolist (profile profiles)
      (register-profile manager profile))
    manager))

(defmethod register-bundle ((manager composition-manager) bundle &key replace)
  (register-bundle (composition-manager-bundle-registry manager) bundle
                   :replace replace))

(defmethod unregister-bundle ((manager composition-manager) bundle-id)
  (unregister-bundle (composition-manager-bundle-registry manager) bundle-id))

(defmethod find-bundle ((manager composition-manager) bundle-id)
  (find-bundle (composition-manager-bundle-registry manager) bundle-id))

(defmethod list-bundles ((manager composition-manager))
  (list-bundles (composition-manager-bundle-registry manager)))

(defmethod resolve-bundle ((manager composition-manager) bundle-or-id
                           &key constraint)
  (resolve-bundle (composition-manager-bundle-registry manager)
                  bundle-or-id :constraint constraint))

(defmethod register-profile ((manager composition-manager) profile &key replace)
  (register-profile (composition-manager-profile-registry manager) profile
                    :replace replace))

(defmethod unregister-profile ((manager composition-manager) profile-id)
  (unregister-profile (composition-manager-profile-registry manager) profile-id))

(defmethod find-profile ((manager composition-manager) profile-id)
  (find-profile (composition-manager-profile-registry manager) profile-id))

(defmethod list-profiles ((manager composition-manager))
  (list-profiles (composition-manager-profile-registry manager)))

(defmacro define-bundle (manager id &rest options)
  "Register a bundle definition on MANAGER; OPTIONS are MAKE-BUNDLE keywords."
  `(register-bundle ,manager
                    (apply #'make-bundle :id ,id (list ,@options))))

(defmacro define-profile (manager id &rest options)
  "Register a profile definition on MANAGER; OPTIONS are MAKE-PROFILE keywords."
  `(register-profile ,manager
                     (apply #'make-profile :id ,id (list ,@options))))

;;; Composition, Composition Plan, and Lock Manifest models

(defparameter +composition-lifecycle-states+
  '(:declared :resolved :validated :prepared :activated :deactivated)
  "Composition lifecycle states.")

(defparameter +composition-state-transitions+
  '((:declared :resolved)
    (:resolved :validated)
    (:validated :prepared)
    (:prepared :activated)
    (:activated :deactivated))
  "Allowed composition lifecycle transitions.")

(defclass composition-lock-manifest ()
  ((data :initarg :data :reader %composition-lock-manifest-data))
  (:documentation "Deterministic composition lock manifest containing profile/bundle/plugin versions, dependencies, compatibility, and configuration fingerprints."))

(defun composition-lock-manifest-p (value)
  "Return true when VALUE is a COMPOSITION-LOCK-MANIFEST."
  (typep value 'composition-lock-manifest))

(defun %normalize-composition-lock-manifest-data (data &key source)
  (unless (%composition-keyword-plist-p data)
    (error 'composition-lock-manifest-error
           :source source
           :reason "Composition lock manifest must be a safe property list with keyword keys."))
  (let ((schema-version (getf data :schema-version)))
    (unless (eql schema-version 1)
      (error 'composition-lock-manifest-error
             :source source
             :reason (format nil "Unsupported composition lock manifest schema version ~S." schema-version))))
  (dolist (key '(:profile :bundles :plugins :dependencies :configuration :compatibility :governance :digest))
    (unless (config-plist-key-p data key)
      (error 'composition-lock-manifest-error
             :source source
             :reason (format nil "Composition lock manifest is missing ~S." key))))
  (copy-tree data))

(defun make-composition-lock-manifest (data &key source)
  "Validate DATA and create a COMPOSITION-LOCK-MANIFEST."
  (make-instance 'composition-lock-manifest
                 :data (%normalize-composition-lock-manifest-data
                        data :source source)))

(defun composition-lock-manifest-to-plist (manifest)
  "Return a detached lock manifest property list."
  (check-type manifest composition-lock-manifest)
  (copy-tree (%composition-lock-manifest-data manifest)))

(defun composition-lock-manifest-digest (manifest)
  "Return the lock manifest's deterministic digest string."
  (check-type manifest composition-lock-manifest)
  (getf (%composition-lock-manifest-data manifest) :digest))

(defun composition-lock-manifest-profile (manifest)
  (check-type manifest composition-lock-manifest)
  (copy-tree (getf (%composition-lock-manifest-data manifest) :profile)))

(defun composition-lock-manifest-bundles (manifest)
  (check-type manifest composition-lock-manifest)
  (copy-tree (getf (%composition-lock-manifest-data manifest) :bundles)))

(defun composition-lock-manifest-plugins (manifest)
  (check-type manifest composition-lock-manifest)
  (copy-tree (getf (%composition-lock-manifest-data manifest) :plugins)))

(defun composition-lock-manifest-dependencies (manifest)
  (check-type manifest composition-lock-manifest)
  (copy-tree (getf (%composition-lock-manifest-data manifest) :dependencies)))

(defun composition-lock-manifest-configuration (manifest)
  (check-type manifest composition-lock-manifest)
  (copy-tree (getf (%composition-lock-manifest-data manifest) :configuration)))

(defun composition-lock-manifest-compatibility (manifest)
  (check-type manifest composition-lock-manifest)
  (copy-tree (getf (%composition-lock-manifest-data manifest) :compatibility)))

(defun composition-lock-manifest-governance (manifest)
  (check-type manifest composition-lock-manifest)
  (copy-tree (getf (%composition-lock-manifest-data manifest) :governance)))

(defun write-composition-lock-manifest (manifest pathname)
  "Write MANIFEST to PATHNAME as a deterministic safe S-expression file."
  (let ((data (if (typep manifest 'composition-lock-manifest)
                  (composition-lock-manifest-to-plist manifest)
                  (%normalize-composition-lock-manifest-data manifest))))
    (let ((path (merge-pathnames pathname)))
      (ensure-directories-exist path)
      (with-open-file (stream path
                              :direction :output
                              :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
        (with-standard-io-syntax
          (let ((*print-readably* nil)
                (*print-pretty* t)
                (*print-length* nil)
                (*print-level* nil))
            (write data :stream stream :pretty t)
            (terpri stream))))
      path)))

(defun read-composition-lock-manifest (pathname)
  "Read and validate a composition lock manifest from PATHNAME."
  (let ((path (merge-pathnames pathname)))
    (handler-case
        (make-composition-lock-manifest
         (read-safe-config-sexp-file path :package '#:common-lisp-user)
         :source (namestring path))
      (invalid-configuration (condition)
        (error 'composition-lock-manifest-error
               :source (namestring path)
               :reason (config-error-reason condition))))))

(defclass composition-plan ()
  ((composition :initarg :composition :reader composition-plan-composition)
   (activation-order :initarg :activation-order :initform '()
                     :reader %composition-plan-activation-order)
   (plugins :initarg :plugins :initform '()
            :reader %composition-plan-plugins)
   (rows :initarg :rows :initform '()
         :reader %composition-plan-rows)
   (plugin-tree :initarg :plugin-tree :initform nil
                :reader %composition-plan-plugin-tree)
   (configuration :initarg :configuration :initform nil
                  :reader %composition-plan-configuration)
   (configuration-layers :initarg :configuration-layers :initform '()
                         :reader %composition-plan-configuration-layers)
   (lock-manifest :initarg :lock-manifest :initform nil
                  :reader %composition-plan-lock-manifest)
   (bundle-order :initarg :bundle-order :initform '()
                 :reader composition-plan-bundle-order)
   (state :initarg :state :initform :resolved
          :accessor %composition-plan-state)
   (state-history :initform '(:resolved)
                  :accessor %composition-plan-state-history))
  (:documentation "Resolved, validated activation plan for a composition."))

(defun composition-plan-p (value)
  "Return true when VALUE is a COMPOSITION-PLAN."
  (typep value 'composition-plan))

(defun composition-plan-activation-order (plan)
  (check-type plan composition-plan)
  (copy-list (%composition-plan-activation-order plan)))

(defun composition-plan-plugins (plan)
  (check-type plan composition-plan)
  (copy-tree (%composition-plan-plugins plan)))

(defun composition-plan-rows (plan)
  (check-type plan composition-plan)
  (copy-tree (%composition-plan-rows plan)))

(defun composition-plan-plugin-tree (plan)
  (check-type plan composition-plan)
  (copy-tree (%composition-plan-plugin-tree plan)))

(defun composition-plan-configuration (plan)
  (check-type plan composition-plan)
  (copy-tree (%composition-plan-configuration plan)))

(defun composition-plan-configuration-layers (plan)
  (check-type plan composition-plan)
  (copy-list (%composition-plan-configuration-layers plan)))

(defun composition-plan-lock-manifest (plan)
  (check-type plan composition-plan)
  (%composition-plan-lock-manifest plan))

(defun composition-plan-state (plan)
  (check-type plan composition-plan)
  (%composition-plan-state plan))

(defun composition-plan-state-history (plan)
  (check-type plan composition-plan)
  (copy-list (%composition-plan-state-history plan)))

(defun %set-composition-plan-state (plan state)
  (check-type plan composition-plan)
  (unless (eq (%composition-plan-state plan) state)
    (setf (%composition-plan-state plan) state
          (%composition-plan-state-history plan)
          (append (%composition-plan-state-history plan) (list state))))
  plan)

(defclass composition ()
  ((id :initarg :id :reader composition-id)
   (profile :initarg :profile :reader composition-profile)
   (profile-version :initarg :profile-version :reader composition-profile-version)
   (bundles :initarg :bundles :initform '() :reader %composition-bundles)
   (plugins :initarg :plugins :initform '() :reader %composition-plugins)
   (activation-order :initarg :activation-order :initform '()
                     :reader %composition-activation-order)
   (plugin-tree :initarg :plugin-tree :initform nil
                :reader %composition-plugin-tree)
   (configuration :initarg :configuration :initform nil
                  :reader %composition-configuration)
   (configuration-layers :initarg :configuration-layers :initform '()
                         :reader %composition-configuration-layers)
   (governance-policy :initarg :governance-policy :initform nil
                      :reader %composition-governance-policy)
   (governance-report :initarg :governance-report :initform nil
                      :reader %composition-governance-report)
   (environment-name :initarg :environment-name :initform nil
                     :reader composition-environment-name)
   (lock-manifest :initarg :lock-manifest :initform nil
                  :accessor %composition-lock-manifest-slot)
   (plan :initarg :plan :initform nil
         :accessor %composition-plan-slot)
   (state :initarg :state :initform :declared
          :accessor %composition-state)
   (state-history :initform '(:declared)
                  :accessor %composition-state-history)
   (source :initarg :source :initform nil
           :reader composition-source)
   (schema :initarg :schema :initform nil
           :reader composition-schema))
  (:documentation "Resolved composition of a Profile and its Bundles with configuration layers, deterministic plan, and lock manifest."))

(defun composition-p (value)
  "Return true when VALUE is a COMPOSITION."
  (typep value 'composition))

(defun composition-bundles (composition)
  (check-type composition composition)
  (copy-tree (%composition-bundles composition)))

(defun composition-plugins (composition)
  (check-type composition composition)
  (copy-tree (%composition-plugins composition)))

(defun composition-activation-order (composition)
  (check-type composition composition)
  (copy-list (%composition-activation-order composition)))

(defun composition-plugin-tree (composition)
  (check-type composition composition)
  (copy-tree (%composition-plugin-tree composition)))

(defmethod kernel-configuration-p ((composition composition))
  (declare (ignore composition))
  t)

(defmethod kernel-configuration-dump ((composition composition))
  (list :schema (or (composition-schema composition)
                    (list :schema-version 1))
        :layers
        (mapcar (lambda (layer)
                  (list :name (if (typep layer 'composition-configuration-layer)
                                  (composition-layer-kind layer)
                                  (config-layer-name layer))
                        :priority (config-layer-priority layer)
                        :source (config-layer-source layer)
                        :values (copy-tree (config-layer-values layer))))
                (composition-configuration-layers composition))
        :effective (composition-configuration composition)
        :plugin-tree (composition-plugin-tree composition)
        :composition (composition-id composition)
        :composition-state (composition-state composition)
        :lock-manifest (and (composition-lock-manifest composition)
                            (composition-lock-manifest-to-plist
                             (composition-lock-manifest composition)))))

(defun composition-configuration (composition)
  (check-type composition composition)
  (copy-tree (%composition-configuration composition)))

(defun composition-configuration-layers (composition)
  (check-type composition composition)
  (copy-list (%composition-configuration-layers composition)))

(defun composition-governance-policy (composition)
  (check-type composition composition)
  (copy-tree (%composition-governance-policy composition)))

(defun composition-governance-report (composition)
  (check-type composition composition)
  (copy-tree (%composition-governance-report composition)))

(defun composition-lock-manifest (composition)
  "Return COMPOSITION's lock manifest object."
  (check-type composition composition)
  (%composition-lock-manifest-slot composition))

(defun composition-plan (composition)
  "Return COMPOSITION's plan object."
  (check-type composition composition)
  (%composition-plan-slot composition))

(defun composition-state (composition)
  (check-type composition composition)
  (%composition-state composition))

(defun composition-status (composition)
  "Alias for COMPOSITION-STATE."
  (composition-state composition))

(defun composition-state-history (composition)
  (check-type composition composition)
  (copy-list (%composition-state-history composition)))

(defun %composition-transition (composition new-state &key operation)
  (check-type composition composition)
  (let ((current (%composition-state composition)))
    (when (eq current new-state)
      (return-from %composition-transition composition))
    (unless (member new-state
                    (cdr (assoc current +composition-state-transitions+ :test #'eq))
                    :test #'eq)
      (error 'invalid-composition
             :composition-id (composition-id composition)
             :profile-id (profile-id (composition-profile composition))
             :reason (format nil "Cannot perform ~S: invalid composition state transition ~S -> ~S."
                             operation current new-state)))
    (setf (%composition-state composition) new-state
          (%composition-state-history composition)
          (append (%composition-state-history composition) (list new-state)))
    composition))
