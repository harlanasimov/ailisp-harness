(in-package #:ailh-boot)

;;; R4 — Composition resolution, validation, governance, and lock manifest generation

(defun composition-manager-plugin-defaults (manager)
  "Return the manager's default plugin configuration plist."
  (check-type manager composition-manager)
  (copy-tree (%composition-manager-plugin-defaults manager)))

(defun composition-manager-environment (manager)
  "Return the manager's default environment configuration plist."
  (check-type manager composition-manager)
  (copy-tree (%composition-manager-environment manager)))

(defun composition-manager-overrides (manager)
  "Return the manager's default explicit runtime overrides plist."
  (check-type manager composition-manager)
  (copy-tree (%composition-manager-overrides manager)))

(defun composition-manager-governance (manager)
  "Return the manager's default composition governance policy plist."
  (check-type manager composition-manager)
  (copy-tree (%composition-manager-governance manager)))

(defun %composition-safe-config (value label)
  (%composition-validate-config-values value label))

(defun %merge-profile-plugin-entries (base incoming)
  (let ((result (mapcar #'copy-tree base)))
    (dolist (entry incoming result)
      (let* ((id (getf entry :id))
             (existing (find id result
                             :key (lambda (item) (getf item :id)) :test #'eq)))
        (if (null existing)
            (setf result (append result (list (copy-tree entry))))
            (let ((merged (copy-tree existing)))
              (loop for (key value) on entry by #'cddr
                    for old = (when (config-plist-key-p merged key)
                                (getf merged key))
                    do (setf (getf merged key)
                             (if (and key
                                      (member key '(:config :configuration) :test #'eq)
                                      old value
                                      (%composition-keyword-plist-p old)
                                      (%composition-keyword-plist-p value))
                                 (%composition-deep-merge old value)
                                 (copy-tree value))))
              (setf result
                    (mapcar (lambda (item)
                              (if (eq item existing) merged item))
                            result))))))))

(defun %effective-profile-data (manager profile &optional (stack '()))
  (let* ((id (profile-id profile)))
    (when (member id stack :test #'eq)
      (error 'profile-dependency-cycle
             :profile-id id
             :cycle (append (reverse stack) (list id))
             :reason (format nil "Profile inheritance cycle involving ~S." id)))
    (let ((bundles (copy-tree (profile-bundle-references profile)))
          (plugins (copy-tree (profile-plugin-references profile)))
          (configuration (profile-configuration profile))
          (runtime (profile-runtime profile))
          (plugin-defaults (profile-plugin-defaults profile))
          (governance (profile-governance profile))
          (environment (profile-environment-compatibility profile))
          (metadata (profile-metadata profile))
          (new-stack (cons id stack)))
      (dolist (reference (profile-extends profile))
        (let* ((parent-id (getf reference :id))
               (parent (find-profile manager parent-id)))
          (unless parent
            (error 'unknown-profile
                   :profile-id parent-id
                   :reason (format nil "Profile ~S extends missing profile ~S."
                                   id parent-id)))
          (let ((constraint (%reference-constraint-plist reference)))
            (when (and constraint
                       (not (version-satisfies-constraint-p
                             (profile-version parent) constraint)))
              (error 'composition-version-incompatible
                     :profile-id parent-id
                     :required-version (%version-constraint-description constraint)
                     :actual-version (profile-version parent)
                     :reason (format nil "Profile ~S requires ~S version ~A, found ~A."
                                     id parent-id
                                     (%version-constraint-description constraint)
                                     (profile-version parent)))))
          (let ((parent-data (%effective-profile-data manager parent new-stack)))
            (setf bundles (append bundles (copy-tree (getf parent-data :bundles)))
                  plugins (%merge-profile-plugin-entries
                           (getf parent-data :plugins) plugins)
                  configuration (%composition-deep-merge
                                 (getf parent-data :configuration) configuration)
                  runtime (%composition-deep-merge
                           (getf parent-data :runtime) runtime)
                  plugin-defaults (%composition-deep-merge
                                   (getf parent-data :plugin-defaults)
                                   plugin-defaults)
                  governance (%composition-deep-merge
                              (getf parent-data :governance) governance)
                  environment (%composition-deep-merge
                               (getf parent-data :environment-compatibility)
                               environment)
                  metadata (%composition-deep-merge
                            (or (getf parent-data :metadata) '())
                            (or metadata '()))))))
      (list :id id
            :name (profile-name profile)
            :version (profile-version profile)
            :description (profile-description profile)
            :source (profile-source profile)
            :bundles bundles
            :plugins plugins
            :configuration configuration
            :runtime runtime
            :plugin-defaults plugin-defaults
            :governance governance
            :environment-compatibility environment
            :metadata metadata))))

(defun %row-id (row)
  (when (and (listp row) (evenp (length row)))
    (or (getf row :id) (getf row :plugin))))

(defun %row-plugin-id (row)
  (when (and (listp row) (evenp (length row)))
    (or (getf row :plugin) (getf row :id))))

(defun %merge-row-lists-by-id (base incoming)
  (let ((result (mapcar #'copy-tree base)))
    (dolist (row incoming result)
      (let* ((id (%row-id row))
             (existing (and id
                            (find id result
                                  :key #'%row-id :test #'eq))))
        (cond
          ((null existing)
           (setf result (append result (list (copy-tree row)))))
          (t
           (let ((merged (copy-tree existing)))
             (loop for (key value) on row by #'cddr
                   for old = (when (config-plist-key-p merged key)
                               (getf merged key))
                   do (setf (getf merged key)
                            (if (and (eq key :config)
                                     old value
                                     (%composition-keyword-plist-p old)
                                     (%composition-keyword-plist-p value))
                                (%composition-deep-merge old value)
                                (copy-tree value))))
             (setf result
                   (mapcar (lambda (item)
                             (if (eq item existing) merged item))
                           result)))))))))

(defun %profile-entry-to-row (entry)
  (let ((row (list :id (getf entry :id)
                   :plugin (getf entry :plugin))))
    (when (config-plist-key-p entry :configuration)
      (setf (getf row :config) (copy-tree (getf entry :configuration))))
    (when (getf entry :disabled)
      (setf (getf row :disabled) t))
    (when (getf entry :replace)
      (setf (getf row :replace) t))
    (when (config-plist-key-p entry :service-binding)
      (setf (getf row :service-binding)
            (copy-tree (getf entry :service-binding))))
    row))

(defun %bundle-plugin-config-rows (bundle-resolution)
  (let ((rows '()))
    (dolist (reference (getf bundle-resolution :plugin-references))
      (let ((configuration (getf reference :configuration)))
        (when configuration
          (let ((plugin-id (getf reference :id)))
            (setf rows
                  (append rows
                          (list (list :id plugin-id
                                      :plugin plugin-id
                                      :config (copy-tree configuration)))))))))
    rows))

(defun %collect-layer-plugin-rows (layers)
  (let ((rows '()))
    (dolist (layer layers)
      (let ((value (getf (config-layer-values layer) :plugins)))
        (when (listp value)
          (dolist (row value)
            (when (and (listp row) (evenp (length row)))
              (push (copy-tree row) rows))))))
    (nreverse rows)))

(defun %plugin-constraint-conflicts (plugin-id entries)
  "Return conflicting exact version constraints for PLUGIN-ID, or NIL."
  (let ((exact-versions
          (remove-duplicates
           (loop for entry in entries
                 append (loop for constraint in (getf entry :constraints)
                              for version = (getf constraint :version)
                              when version collect version))
           :test #'string=)))
    (when (> (length exact-versions) 1)
      (list :plugin-id plugin-id
            :reason :conflicting-exact-versions
            :versions exact-versions))))

(defun %plugin-entry-constraints (entry)
  (append (getf entry :constraints) '()))

(defun %add-plugin-selection (table plugin-id &key required constraints sources configuration)
  (let ((existing (gethash plugin-id table)))
    (if existing
        (progn
          (setf (getf existing :required)
                (or (getf existing :required) required)
                (getf existing :constraints)
                (append (getf existing :constraints)
                        (remove nil constraints))
                (getf existing :sources)
                (remove-duplicates
                 (append (getf existing :sources) sources)
                 :test #'equal))
          (when configuration
            (let ((old (getf existing :configuration)))
              (setf (getf existing :configuration)
                    (if old
                        (%composition-deep-merge old configuration)
                        (copy-tree configuration)))))
          (setf (gethash plugin-id table) existing)
          existing)
        (let ((entry (list :id plugin-id
                           :required (not (null required))
                           :constraints (copy-tree (remove nil constraints))
                           :sources (copy-tree sources)
                           :configuration (copy-tree configuration))))
          (setf (gethash plugin-id table) entry)
          entry))))

(defun %composition-descriptor (catalog core-catalog plugin-id profile-id)
  (let* ((external (and catalog (catalog-find-descriptor catalog plugin-id)))
         (core (and core-catalog
                    (core-plugin-catalog-find-descriptor core-catalog plugin-id))))
    (when (and core external
               (not (eq core external))
               (not (eq (plugin-descriptor-source-type external)
                        +plugin-source-type-built-in+)))
      (error 'composition-conflict
             :profile-id profile-id
             :plugin-id plugin-id
             :conflicts (list :plugin-id plugin-id
                              :reason :built-in-external-conflict)
             :reason (format nil "Plugin ~S exists in both the built-in catalog and external catalog."
                             plugin-id)))
    (or core external)))

(defun %descriptor-version (descriptor)
  (or (plugin-descriptor-version descriptor) +bundle-default-version+))

(defun %descriptor-required-dependencies (descriptor)
  (copy-list (plugin-descriptor-required-dependencies descriptor)))

(defun %descriptor-optional-dependencies (descriptor)
  (copy-list (plugin-descriptor-optional-dependencies descriptor)))

(defun %dependency-requirement-for (descriptor dependency-id)
  (let ((entry (find dependency-id
                     (plugin-descriptor-dependency-requirements descriptor)
                     :key (lambda (item)
                            (if (and (listp item) (not (symbolp item)))
                                (getf item :id)
                                item))
                     :test #'eq)))
    (when entry
      (if (and (listp entry) (not (symbolp entry)))
          (%normalize-composition-version-fields
           entry
           (format nil "Plugin dependency ~S" dependency-id)
           'invalid-composition)
          nil))))

(defun %descriptor-kernel-compatible-p (descriptor)
  (let ((min (plugin-descriptor-kernel-min-version descriptor))
        (max (plugin-descriptor-kernel-max-version descriptor))
        (runtime +ailisp-harness-version+))
    (and (or (null min) (>= (compare-versions runtime min) 0))
         (or (null max) (<= (compare-versions runtime max) 0)))))

(defun %resolve-selected-plugins (manager profile-id selection-table
                                  catalog core-catalog)
  (declare (ignore manager))
  (let ((changed t))
    (loop while changed
          do (setf changed nil)
             (dolist (plugin-id
                      (sort (loop for key being the hash-keys of selection-table
                                  collect key)
                            #'string< :key #'symbol-name))
               (let* ((entry (gethash plugin-id selection-table))
                      (descriptor
                        (or (%composition-descriptor
                             catalog core-catalog plugin-id profile-id)
                            (error 'composition-missing-plugin
                                   :profile-id profile-id
                                   :plugin-id plugin-id
                                   :reason
                                   (format nil "Plugin ~S is not present in configured catalogs."
                                           plugin-id))))
                      (version (%descriptor-version descriptor)))
                 (setf (getf entry :descriptor) descriptor
                       (getf entry :version) version)
                 (setf (gethash plugin-id selection-table) entry)
                 (unless (%descriptor-kernel-compatible-p descriptor)
                   (error 'composition-version-incompatible
                          :profile-id profile-id
                          :plugin-id plugin-id
                          :required-version
                          (format nil "kernel ~A..~A"
                                  (or (plugin-descriptor-kernel-min-version descriptor)
                                      "any")
                                  (or (plugin-descriptor-kernel-max-version descriptor)
                                      "any"))
                          :actual-version +ailisp-harness-version+
                          :reason
                          (format nil "Plugin ~S is not compatible with kernel version ~A."
                                  plugin-id +ailisp-harness-version+)))
                 (let ((conflict (%plugin-constraint-conflicts plugin-id (list entry))))
                   (when conflict
                     (error 'composition-conflict
                            :profile-id profile-id
                            :plugin-id plugin-id
                            :conflicts (list conflict)
                            :reason
                            (format nil "Plugin ~S has conflicting version constraints."
                                    plugin-id))))
                 (dolist (constraint (%plugin-entry-constraints entry))
                   (unless (version-satisfies-constraint-p version constraint)
                     (error 'composition-version-incompatible
                            :profile-id profile-id
                            :plugin-id plugin-id
                            :required-version
                            (%version-constraint-description constraint)
                            :actual-version version
                            :reason
                            (format nil "Plugin ~S version ~A does not satisfy ~A."
                                    plugin-id version
                                    (%version-constraint-description constraint)))))
                 (dolist (dependency (%descriptor-required-dependencies descriptor))
                   (unless (gethash dependency selection-table)
                     (unless (%composition-descriptor
                              catalog core-catalog dependency profile-id)
                       (error 'composition-missing-dependency
                              :profile-id profile-id
                              :plugin-id plugin-id
                              :dependency dependency
                              :reason
                              (format nil "Plugin ~S requires missing dependency ~S."
                                      plugin-id dependency)))
                     (%add-plugin-selection
                      selection-table dependency
                      :required t
                      :sources (list (list :dependency plugin-id))
                      :constraints nil)
                     (setf changed t))
                   (let* ((dependency-entry (gethash dependency selection-table))
                          (dependency-version
                            (or (getf dependency-entry :version)
                                (let ((dep-descriptor
                                        (%composition-descriptor
                                         catalog core-catalog dependency profile-id)))
                                  (and dep-descriptor
                                       (%descriptor-version dep-descriptor)))))
                          (requirement (%dependency-requirement-for
                                        descriptor dependency)))
                     (when (and requirement dependency-version
                                (not (version-satisfies-constraint-p
                                      dependency-version requirement)))
                       (error 'composition-version-incompatible
                              :profile-id profile-id
                              :plugin-id dependency
                              :required-version
                              (%version-constraint-description requirement)
                              :actual-version dependency-version
                              :reason
                              (format nil "Dependency ~S version ~A required by ~S does not satisfy ~A."
                                      dependency dependency-version plugin-id
                                      (%version-constraint-description requirement)))))))))
    selection-table))

(defun %dependency-cycle-path (graph remaining)
  (labels ((visit (node path)
             (when (member node path :test #'eq)
               (return-from visit
                 (append (reverse (subseq path 0 (position node path :test #'eq)))
                         (list node))))
             (let ((next-path (cons node path)))
               (dolist (dependency (gethash node graph) nil)
                 (when (member dependency remaining :test #'eq)
                   (let ((cycle (visit dependency next-path)))
                     (when cycle (return-from visit cycle))))))))
    (dolist (node (sort (copy-list remaining) #'string< :key #'symbol-name))
      (let ((cycle (visit node nil)))
        (when cycle (return-from %dependency-cycle-path cycle))))
    nil))

(defun %topological-plugin-order (manager selection-table active-ids profile-id
                                 catalog core-catalog)
  (declare (ignore manager))
  (let ((active (sort (copy-list active-ids) #'string< :key #'symbol-name))
        (graph (make-hash-table :test #'eq)))
    (dolist (id active)
      (let* ((descriptor (or (getf (gethash id selection-table) :descriptor)
                             (%composition-descriptor catalog core-catalog id profile-id)))
             (required (%descriptor-required-dependencies descriptor))
             (optional (%descriptor-optional-dependencies descriptor)))
        (setf (gethash id graph)
              (remove-if-not (lambda (dependency)
                               (member dependency active :test #'eq))
                             (append required optional)))))
    (let ((remaining active)
          (order '()))
      (loop while remaining
            for ready = (find-if
                         (lambda (id)
                           (every (lambda (dependency)
                                    (not (member dependency remaining :test #'eq)))
                                  (gethash id graph)))
                         remaining)
            do (if ready
                   (setf order (append order (list ready))
                         remaining (remove ready remaining :test #'eq))
                   (let ((cycle (%dependency-cycle-path graph remaining)))
                     (error 'composition-dependency-cycle
                            :profile-id profile-id
                            :plugin-ids (or cycle remaining)
                            :reason (format nil "Plugin dependency cycle detected: ~{~S~^ -> ~}."
                                            (or cycle remaining))))))
      order)))

(defun %validate-active-plugin-dependencies (selection-table active-ids profile-id)
  (dolist (id active-ids)
    (let* ((descriptor (getf (gethash id selection-table) :descriptor))
           (required (%descriptor-required-dependencies descriptor)))
      (dolist (dependency required)
        (unless (member dependency active-ids :test #'eq)
          (error 'composition-missing-dependency
                 :profile-id profile-id
                 :plugin-id id
                 :dependency dependency
                 :reason (format nil "Active plugin ~S depends on inactive or missing plugin ~S."
                                 id dependency))))))
  t)

(defun %coerce-composition-profile (manager value)
  (cond
    ((profile-p value) value)
    ((and value (symbolp value))
     (or (find-profile manager value)
         (error 'unknown-profile
                :profile-id value
                :reason (format nil "Profile ~S is not registered." value))))
    ((stringp value)
     (let ((id (%normalize-core-bundle-id value)))
       (or (find-profile manager id)
           (error 'unknown-profile
                  :profile-id id
                  :reason (format nil "Profile ~S is not registered." value)))))
    ((and (listp value) (evenp (length value)))
     (parse-profile value))
    (t
     (error 'unknown-profile
            :profile-id value
            :reason (format nil "Profile must be a PROFILE, registered id, or definition plist, got ~S."
                            value)))))

(defun resolve-composition
    (manager profile &key
                     (bundles nil bundles-supplied-p)
                     (environment nil environment-supplied-p)
                     environment-name
                     (overrides nil overrides-supplied-p)
                     (runtime-overrides nil runtime-overrides-supplied-p)
                     (plugin-defaults nil plugin-defaults-supplied-p)
                     (governance nil governance-supplied-p)
                     catalog approval-hook schema-domain)
  "Resolve PROFILE through MANAGER into a validated COMPOSITION with config layers, plan, and lock manifest."
  (check-type manager composition-manager)
  (when bundles-supplied-p
    (dolist (bundle bundles)
      (register-bundle manager bundle :replace t)))
  (let* ((profile-object (%coerce-composition-profile manager profile))
         (profile-data (%effective-profile-data manager profile-object))
         (profile-id (getf profile-data :id))
         (catalog (or catalog (composition-manager-catalog manager)))
         (core-catalog (composition-manager-core-catalog manager))
         (schema-domain (or schema-domain
                            (composition-manager-schema-domain manager)))
         (environment-values
           (%composition-safe-config
            (if environment-supplied-p
                environment
                (composition-manager-environment manager))
            "Environment configuration"))
         (override-values
           (%composition-safe-config
            (cond
              (runtime-overrides-supplied-p runtime-overrides)
              (overrides-supplied-p overrides)
              (t (composition-manager-overrides manager)))
            "Explicit runtime overrides"))
         (plugin-default-values
           (%composition-safe-config
            (let ((base (%composition-deep-merge
                         (composition-manager-plugin-defaults manager)
                         (getf profile-data :plugin-defaults))))
              (if plugin-defaults-supplied-p
                  (%composition-deep-merge base plugin-defaults)
                  base))
            "Plugin defaults"))
         (explicit-governance
           (%composition-safe-config
            (if governance-supplied-p governance nil)
            "Governance policy")))
    (multiple-value-bind (bundle-resolution)
        (let ((result (list :resolved-bundles '()
                            :bundle-order '()
                            :plugin-references '()
                            :configuration-layers '()
                            :compatibility nil)))
          (dolist (reference (getf profile-data :bundles) result)
            (setf result
                  (%merge-resolved-bundle-result
                   result
                   (resolve-bundle manager (getf reference :id)
                                   :constraint
                                   (%reference-constraint-plist reference))))))
      (let* ((bundle-layers
               (loop for layer in (getf bundle-resolution :configuration-layers)
                     for index from 0
                     for bundle-id = (getf layer :bundle-id)
                     collect
                     (%make-composition-layer
                      :bundle-configuration
                      (intern (format nil "BUNDLE-CONFIGURATION-~D" (1+ index)) :keyword)
                      (format nil "bundle ~S" bundle-id)
                      (getf layer :configuration)
                      :source-id bundle-id
                      :priority-offset index)))
             (profile-layer-values
               (let* ((configuration (getf profile-data :configuration))
                      (runtime (getf profile-data :runtime))
                      (merged (%composition-deep-merge configuration runtime))
                      (profile-rows
                        (mapcar #'%profile-entry-to-row
                                (getf profile-data :plugins)))
                      (existing-rows (getf merged :plugins))
                      (rows (if (listp existing-rows)
                                (%merge-row-lists-by-id existing-rows profile-rows)
                                profile-rows)))
                 (when rows
                   (setf merged (config-plist-set merged :plugins rows)))
                 (let ((trusted (getf (getf profile-data :governance) :trusted-plugins)))
                   (when trusted
                     (setf merged (config-plist-set merged :trusted-plugins trusted))))
                 merged))
             (profile-layer
               (%make-composition-layer
                :profile-configuration :profile-configuration
                (format nil "profile ~S@~A"
                        profile-id (getf profile-data :version))
                profile-layer-values
                :source-id profile-id))
             (environment-layer
               (when environment-values
                 (%make-composition-layer
                  :environment-configuration :environment-configuration
                  "environment configuration" environment-values)))
             (overrides-layer
               (when override-values
                 (%make-composition-layer
                  :explicit-runtime-overrides :explicit-runtime-overrides
                  "explicit runtime overrides" override-values)))
             (plugin-defaults-layer
               (%make-composition-layer
                :plugin-defaults :plugin-defaults
                "plugin defaults" plugin-default-values))
             (raw-layers
               (append (list plugin-defaults-layer)
                       bundle-layers
                       (list profile-layer)
                       (when environment-layer (list environment-layer))
                       (when overrides-layer (list overrides-layer))))
             (selection (make-hash-table :test #'eq)))
        (dolist (reference (getf bundle-resolution :plugin-references))
          (%add-plugin-selection
           selection (getf reference :id)
           :required (getf reference :required)
           :constraints (getf reference :constraints)
           :sources (getf reference :sources)
           :configuration (getf reference :configuration)))
        (dolist (entry (getf profile-data :plugins))
          (unless (getf entry :disabled)
            (let ((constraints (%reference-constraint-plist entry))
                  (row-id (getf entry :id))
                  (plugin-id (getf entry :plugin)))
              ;; A replacing row (for example a runtime-selected provider variant)
              ;; supersedes any bundle-selected plugin occupying the same row id.
              (when (and (getf entry :replace)
                         row-id
                         (not (eq row-id plugin-id))
                         (gethash row-id selection))
                (remhash row-id selection))
              (%add-plugin-selection
               selection plugin-id
               :required (getf entry :required)
               :constraints (when constraints (list constraints))
               :sources (list (list :profile profile-id))
               :configuration (getf entry :configuration)))))
        (dolist (row (%collect-layer-plugin-rows raw-layers))
          (let ((plugin-id (%row-plugin-id row)))
            (when (and plugin-id (not (getf row :disabled)))
              (%add-plugin-selection
               selection plugin-id
               :required t
               :sources nil
               :constraints nil))))
        (%resolve-selected-plugins manager profile-id selection catalog core-catalog)
        (let* ((existing-rows (%collect-layer-plugin-rows raw-layers))
               (existing-row-ids
                 (make-hash-table :test #'eq))
               (missing-rows '()))
          (dolist (row existing-rows)
            (let ((plugin-id (%row-plugin-id row))
                  (row-id (%row-id row)))
              (when (and plugin-id row-id)
                (unless (gethash plugin-id existing-row-ids)
                  (setf (gethash plugin-id existing-row-ids) row-id)))))
          (maphash (lambda (plugin-id info)
                     (declare (ignore info))
                     (unless (gethash plugin-id existing-row-ids)
                       (push (list :id plugin-id
                                   :plugin plugin-id)
                             missing-rows)))
                   selection)
          (when missing-rows
            (let* ((base-rows (sort missing-rows #'string<
                                    :key (lambda (row)
                                           (symbol-name (getf row :id)))))
                   (defaults-values (config-layer-values plugin-defaults-layer))
                   (current-rows (getf defaults-values :plugins))
                   (merged-rows
                     (if (listp current-rows)
                         (%merge-row-lists-by-id current-rows base-rows)
                         base-rows)))
              (setf plugin-defaults-layer
                    (%make-composition-layer
                     :plugin-defaults :plugin-defaults
                     "plugin defaults"
                     (config-plist-set defaults-values :plugins merged-rows)))))
          (let* ((bundle-config-rows (%bundle-plugin-config-rows bundle-resolution))
                 (bundle-config-layer
                   (when bundle-config-rows
                     (%make-composition-layer
                      :bundle-configuration :bundle-plugin-configuration
                      "bundle plugin configuration"
                      (list :plugins bundle-config-rows)
                      :priority-offset (length bundle-layers))))
                 (all-layers
                   (stable-sort
                    (append (list plugin-defaults-layer)
                            bundle-layers
                            (when bundle-config-layer
                              (list bundle-config-layer))
                            (list profile-layer)
                            (when environment-layer (list environment-layer))
                            (when overrides-layer (list overrides-layer)))
                    #'< :key #'config-layer-priority))
                 (plugin-tree
                   (compose-bootstrap-plugin-tree all-layers
                                                  :catalog core-catalog
                                                  :default-bundles nil))
                 (active-rows (bootstrap-plugin-tree-active-rows plugin-tree))
                 (active-ids (mapcar (lambda (row) (%row-plugin-id row))
                                     active-rows)))
            (%validate-active-plugin-dependencies selection active-ids profile-id)
            (let* ((activation-order
                     (%topological-plugin-order manager selection active-ids
                                                profile-id catalog core-catalog))
                   (rows-by-plugin (make-hash-table :test #'eq))
                   (descriptors (make-hash-table :test #'eq))
                   (plugin-entries '()))
              (dolist (row active-rows)
                (setf (gethash (%row-plugin-id row) rows-by-plugin) row))
              (maphash (lambda (plugin-id info)
                         (when (member plugin-id active-ids :test #'eq)
                           (setf (gethash plugin-id descriptors)
                                 (getf info :descriptor))))
                       selection)
              (dolist (plugin-id activation-order)
                (let* ((row (gethash plugin-id rows-by-plugin))
                       (descriptor (gethash plugin-id descriptors))
                       (version (or (getf (gethash plugin-id selection) :version)
                                    (%descriptor-version descriptor))))
                  (setf plugin-entries
                        (append plugin-entries
                                (list
                                 (list :id plugin-id
                                       :version version
                                       :row-id (%row-id row)
                                       :config (copy-tree (getf row :config))
                                       :configuration (copy-tree (getf row :config))
                                       :dependencies
                                       (%descriptor-required-dependencies descriptor)
                                       :optional-dependencies
                                       (%descriptor-optional-dependencies descriptor)
                                       :sources (copy-tree (or (getf row :sources)
                                                               (getf (gethash plugin-id selection) :sources)))))))))
              (multiple-value-bind (effective-config normalized-layers)
                  (%composition-resolve-config-layers all-layers
                                                      :schema-domain schema-domain)
                (setf effective-config
                      (config-plist-set
                       effective-config :plugins
                       (bootstrap-plugin-tree-effective-plugin-rows plugin-tree)))
                (let* ((trusted (bootstrap-plugin-tree-trusted-plugins plugin-tree)))
                  (when trusted
                    (setf effective-config
                          (config-plist-set effective-config :trusted-plugins trusted))))
                (let* ((effective-environment-name
                         (or environment-name
                             (getf (%composition-policy manager profile-data
                                                        explicit-governance)
                                   :environment-name)))
                       (governance-report
                         (%validate-composition-governance
                          manager profile-data explicit-governance
                          plugin-entries (bootstrap-plugin-tree-rows plugin-tree)
                          descriptors
                          (getf bundle-resolution :bundle-order)
                          effective-environment-name approval-hook))
                       (policy (%composition-policy manager profile-data
                                                    explicit-governance))
                       (lock-data
                         (%lock-manifest-data
                          manager profile-data bundle-resolution
                          plugin-entries (bootstrap-plugin-tree-rows plugin-tree)
                          normalized-layers effective-config
                          effective-environment-name policy governance-report))
                       (lock-manifest (make-composition-lock-manifest lock-data))
                       (composition
                         (%composition-transition
                          (make-instance 'composition
                                         :id profile-id
                                         :profile profile-object
                                         :profile-version
                                         (getf profile-data :version)
                                         :bundles
                                         (getf bundle-resolution :resolved-bundles)
                                         :plugins plugin-entries
                                         :activation-order activation-order
                                         :plugin-tree plugin-tree
                                         :configuration effective-config
                                         :configuration-layers normalized-layers
                                         :governance-policy policy
                                         :governance-report governance-report
                                         :environment-name
                                         effective-environment-name
                                         :lock-manifest lock-manifest
                                         :plan nil
                                         :state :declared
                                         :schema (composition-manager-schema manager)
                                         :source (getf profile-data :source))
                          :resolved
                          :operation 'resolve-composition)))
                  (let ((plan
                          (make-instance 'composition-plan
                                         :composition composition
                                         :activation-order activation-order
                                         :plugins plugin-entries
                                         :rows (bootstrap-plugin-tree-rows plugin-tree)
                                         :plugin-tree plugin-tree
                                         :configuration effective-config
                                         :configuration-layers normalized-layers
                                         :lock-manifest lock-manifest
                                         :bundle-order
                                         (getf bundle-resolution :bundle-order)
                                         :state :resolved)))
                    (setf (%composition-plan-slot composition) plan)
                    composition))))))))))
