(in-package #:ailh-boot)

;;; Compatibility adapter deprecation diagnostics and migration policy

(defparameter +bootstrap-deprecation-codes+
  '(:deprecation/profile-field
    :deprecation/plugin-directory
    :deprecation/runtime-capability-plugin)
  "Stable warning codes emitted for deprecated compatibility adapters.")

(defparameter +bootstrap-deprecation-migration-window+
  "AP5-04 through AP6-06 and at least one published minor release after AP5-04"
  "Migration window during which legacy inputs remain accepted with warnings.")

(defparameter +bootstrap-deprecation-removal-conditions+
  '("All shipped examples, templates, and docs use :plugins rows with :plugin-bundles/:disabled-plugin-bundles."
    "Every legacy profile field has a tested replacement plugin row/config or documented runtime field equivalent."
    "A versioned service-contract/plugin replacement exists for runtime-capability-plugin and built-in descriptors do not depend on it."
    "Deprecation diagnostics are zero when booting shipped examples under the new composition model."
    "No supported profile or plugin workflow depends on legacy plugin-directory auto-loading."
    "Removal is recorded in an ADR, compatibility matrix update, release notes, migration guide, and versioned breaking change.")
  "Conditions that must hold before deprecated compatibility adapters are removed.")

(defparameter +bootstrap-deprecation-policy+
  (list :version 1
        :status :deprecated
        :starts-at :ap5-04
        :earliest-removal :ap6-06
        :migration-window +bootstrap-deprecation-migration-window+
        :removal-conditions (copy-list +bootstrap-deprecation-removal-conditions+)
        :documentation "docs/configuration.md#deprecations-and-migration-window")
  "Machine-readable deprecation policy shared by bootstrap profile diagnostics.")

(defun bootstrap-deprecation-code-p (code)
  "Return true when CODE is a stable bootstrap deprecation warning code."
  (not (null (member code +bootstrap-deprecation-codes+ :test #'eq))))

(defun bootstrap-deprecation-policy ()
  "Return a fresh copy of the bootstrap deprecation policy plist."
  (copy-tree +bootstrap-deprecation-policy+))

(defparameter +bootstrap-legacy-profile-field-migrations+
  (list
   (list :key :providers
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         "Declare provider plugin rows under :plugins using :provider/deepseek or :provider/openai-compatible with provider settings in row :config, and select :plugin-bundles (:core-base :core-providers)."
         :migration
         "Move each :providers entry into a :plugins row :config (credential env references only, never raw secrets); keep :provider-id/:model as runtime selection fields or row defaults.")
   (list :key :model-routes
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         "Declare provider plugin rows under :plugins and select model routing through the plugin tree."
         :migration
         "Move provider declarations into :plugins rows; routing configuration continues through the compatibility translation until a routing plugin row replaces :model-routes.")
   (list :key :mcp-servers
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         ":plugins row (:id :core/mcp :plugin :core/mcp :config (:servers (...))) or select :plugin-bundles (:core-base :core-integrations)."
         :migration
         "Move :mcp-servers into the :core/mcp plugin row :config :servers; keep read-only :allow-tools/:deny-tools restrictions.")
   (list :key :lsp-servers
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         ":plugins row (:id :core/lsp :plugin :core/lsp :config (:servers (...))) or select :plugin-bundles (:core-base :core-integrations)."
         :migration
         "Move :lsp-servers into the :core/lsp plugin row :config :servers.")
   (list :key :skill-directories
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         ":plugins row (:id :core/skills :plugin :core/skills :config (:skill-directories (...))) with the :core-skills bundle selected."
         :migration
         "Move :skill-directories into the :core/skills row :config.")
   (list :key :workflow-directories
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         ":plugins row (:id :core/workflow :plugin :core/workflow :config (:workflow-directories (...))) with the :core-orchestration bundle selected."
         :migration
         "Move :workflow-directories into the :core/workflow row :config.")
   (list :key :context
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         ":plugins rows :core/context-budgets and :core/context-compaction with matching :config keys."
         :migration
         "Move context window/compaction/spill settings into the context core plugin row configs.")
   (list :key :web
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         ":plugins row :core/builtin-tools web configuration; the compatibility adapter currently translates :web into the builtin-tools row."
         :migration
         "Keep :web during the migration window or declare an explicit :core/builtin-tools row; provider/search credentials remain environment references only.")
   (list :key :bundles
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         ":plugin-bundles (core bundles) and :plugins rows; use :disabled-plugin-bundles to disable bundles."
         :migration
         "Translate each legacy :bundles entry to the corresponding core plugin bundle selection in :plugin-bundles.")
   (list :key :disabled-bundles
         :code :deprecation/profile-field
         :issue :deprecated-profile-field
         :replacement
         ":disabled-plugin-bundles or a :plugins row with :disabled t."
         :migration
         "Translate :disabled-bundles entries into :disabled-plugin-bundles or disabled plugin rows.")
   (list :key :plugin-directory
         :code :deprecation/plugin-directory
         :issue :deprecated-plugin-directory
         :replacement
         "Declare external plugin descriptors as :plugins rows; keep :plugin-directories only to locate descriptor manifests during migration."
         :migration
         "Convert legacy plugin-directory auto-loading into explicit :plugins rows (with :trusted-plugins for protected services), then remove :plugin-directory.")
   (list :key :plugin-directories
         :code :deprecation/plugin-directory
         :issue :deprecated-plugin-directory
         :replacement
         "Declare external plugin descriptors as :plugins rows; keep :plugin-directories only to locate descriptor manifests during migration."
         :migration
         "Convert legacy plugin-directory auto-loading into explicit :plugins rows and remove :plugin-directories when all descriptors are resolved through the tree."))
  "Legacy profile field mapping to deprecation code and migration guidance.")

(defun %bootstrap-deprecation-key (warning)
  (format nil "~A|~A|~A|~A|~A"
          (or (getf warning :code) "")
          (or (getf warning :field) "")
          (or (getf warning :layer) "")
          (or (getf warning :source) "")
          (or (getf warning :plugin-id) "")))

(defun %bootstrap-deprecation-sort-key (warning)
  (format nil "~A|~A|~A|~A|~A"
          (or (getf warning :code) "")
          (or (getf warning :field) "")
          (or (getf warning :plugin-id) "")
          (or (getf warning :capability-id) "")
          (or (getf warning :message) "")))

(defun %bootstrap-normalize-deprecation-warnings (warnings)
  (let ((seen (make-hash-table :test #'equal))
        (result '()))
    (dolist (warning warnings)
      (let ((key (%bootstrap-deprecation-key warning)))
        (unless (nth-value 1 (gethash key seen))
          (setf (gethash key seen) t)
          (push warning result))))
    (sort result #'string< :key #'%bootstrap-deprecation-sort-key)))

(defun %bootstrap-profile-field-warning (mapping layer source)
  (let* ((key (getf mapping :key))
         (code (getf mapping :code))
         (replacement (getf mapping :replacement)))
    (list :code code
          :issue (getf mapping :issue)
          :severity :warning
          :status :deprecated
          :field key
          :layer layer
          :source source
          :replacement replacement
          :migration (getf mapping :migration)
          :migration-window +bootstrap-deprecation-migration-window+
          :removal-task :ap6-06
          :message
          (format nil "Profile field ~S is deprecated: ~A" key replacement))))

(defun %bootstrap-layer-profile-deprecations (layers)
  (let ((warnings '()))
    (dolist (layer layers)
      (unless (eq (config-layer-name layer) :defaults)
        (let ((values (config-layer-values layer))
              (name (config-layer-name layer))
              (source (config-layer-source layer)))
          (dolist (mapping +bootstrap-legacy-profile-field-migrations+)
            (when (config-plist-key-p values (getf mapping :key))
              (push (%bootstrap-profile-field-warning mapping name source)
                    warnings))))))
    (nreverse warnings)))

(defun %bootstrap-plist-profile-deprecations
    (plist &key (layer :profile) (source "effective profile"))
  (when (listp plist)
    (loop for mapping in +bootstrap-legacy-profile-field-migrations+
          for key = (getf mapping :key)
          when (config-plist-key-p plist key)
            collect (%bootstrap-profile-field-warning mapping layer source))))

(defun %bootstrap-host-plugin-directory-warning (host)
  (declare (ignore host))
  (list :code :deprecation/plugin-directory
        :issue :deprecated-plugin-directory
        :severity :warning
        :status :deprecated
        :field :plugin-directories
        :layer :host
        :source "host plugin directories"
        :replacement
        "Declare external plugin descriptors as :plugins rows on the bootstrap host/profile tree; plugin directories remain a descriptor-discovery compatibility path only."
        :migration
        "Move legacy directory auto-loading into explicit plugin rows and remove host/profile plugin-directory configuration."
        :migration-window +bootstrap-deprecation-migration-window+
        :removal-task :ap6-06
        :message
        "Bootstrap host plugin directory discovery is deprecated; declare external plugins as :plugins rows."))

(defun %bootstrap-plugin-deprecation-warnings (host)
  (let ((kernel (bootstrap-host-kernel host))
        (warnings '()))
    (when kernel
      (dolist (plugin (kernel-plugins kernel))
        (let ((plugin-warnings
                (handler-case (plugin-deprecation-diagnostics plugin)
                  (error () nil))))
          (dolist (warning plugin-warnings)
            (when (and (listp warning) (getf warning :code))
              (setf warning (copy-tree warning))
              (unless (getf warning :severity)
                (setf (getf warning :severity) :warning))
              (unless (getf warning :status)
                (setf (getf warning :status) :deprecated))
              (unless (getf warning :migration-window)
                (setf (getf warning :migration-window)
                      +bootstrap-deprecation-migration-window+))
              (unless (getf warning :removal-task)
                (setf (getf warning :removal-task) :ap6-06))
              (push warning warnings))))))
    (nreverse warnings)))

(defun bootstrap-host-deprecations (host)
  "Return normalized deprecation warning diagnostics for bootstrap HOST."
  (check-type host bootstrap-host)
  (let* ((stored (copy-tree (%bootstrap-host-stored-deprecations host)))
         (directory-warning-p
           (some (lambda (warning)
                   (eq :deprecation/plugin-directory (getf warning :code)))
                 stored))
         (warnings (if (and (not directory-warning-p)
                            (bootstrap-host-plugin-directories host))
                       (append stored
                               (list (%bootstrap-host-plugin-directory-warning host)))
                       stored)))
    (%bootstrap-normalize-deprecation-warnings
     (append warnings (%bootstrap-plugin-deprecation-warnings host)))))

(defun %bootstrap-deprecation-summary (warnings)
  (loop for code in +bootstrap-deprecation-codes+
        for count = (count code warnings
                           :key (lambda (warning)
                                  (getf warning :code)))
        when (plusp count)
          append (list code count)))
