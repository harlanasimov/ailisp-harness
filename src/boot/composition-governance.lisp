(in-package #:ailh-boot)

;;; R4 — Composition governance validation and lock manifest generation

(defun %composition-policy (manager profile-data governance)
  (%composition-deep-merge
   (%composition-deep-merge
    (composition-manager-governance manager)
    (getf profile-data :governance))
   governance))

(defun %normalize-policy-id-list (value label)
  (cond
    ((null value) nil)
    ((listp value)
     (mapcar (lambda (id)
               (unless (and id (symbolp id))
                 (error 'composition-governance-violation
                        :policy label
                        :reason (format nil "~A entries must be symbols, got ~S."
                                        label id)))
               id)
             value))
    (t
     (error 'composition-governance-violation
            :policy label
            :reason (format nil "~A must be a list, got ~S." label value)))))

(defun %approved-version-satisfies-p (version value)
  (cond
    ((null value) t)
    ((and (listp value) value (every #'stringp value))
     (member version value :test #'string=))
    (t (version-satisfies-constraint-p version value))))

(defun %capability-set (descriptor)
  (remove-duplicates
   (mapcar (lambda (item)
             (if (symbolp item)
                 (intern (string-upcase (symbol-name item)) :keyword)
                 item))
           (append (copy-list (plugin-descriptor-capabilities descriptor))
                   (copy-list (plugin-descriptor-permissions descriptor))))
   :test #'eq))

(defun %validate-composition-governance
    (manager profile-data governance plan-entries rows descriptors
     bundle-ids environment-name approval-hook)
  (let* ((policy (%composition-policy manager profile-data governance))
         (profile-id (getf profile-data :id))
         (active-ids (mapcar (lambda (entry) (getf entry :id)) plan-entries))
         (allowlist (%normalize-policy-id-list
                     (or (getf policy :plugin-allowlist)
                         (getf policy :allowed-plugins))
                     :plugin-allowlist))
         (denylist (%normalize-policy-id-list
                    (or (getf policy :plugin-denylist)
                        (getf policy :denied-plugins))
                    :plugin-denylist))
         (bundle-allowlist (%normalize-policy-id-list
                            (getf policy :bundle-allowlist)
                            :bundle-allowlist))
         (bundle-denylist (%normalize-policy-id-list
                           (or (getf policy :bundle-denylist)
                               (getf policy :denied-bundles))
                           :bundle-denylist))
         (environment-policy
           (getf profile-data :environment-compatibility))
         (allowed-environments
           (or (getf policy :allowed-environments)
               (getf policy :environments)
               (getf policy :allowed-environment-names)
               (getf environment-policy :allowed-environments)
               (getf environment-policy :environments)
               (getf environment-policy :allowed-environment-names)))
         (required-capabilities
           (%normalize-policy-id-list
            (or (getf policy :required-capabilities)
                (getf policy :required-permissions))
            :required-capabilities))
         (approved-versions
           (let ((raw (getf policy :approved-plugin-versions)))
             (cond
               ((or (null raw) (%composition-keyword-plist-p raw)) raw)
               ((listp raw)
                (loop for entry in raw
                      for id = (and (listp entry)
                                    (or (getf entry :id) (getf entry :plugin)))
                      when id
                        append (list id
                                     (or (getf entry :version)
                                         (getf entry :constraint)
                                         (getf entry :min-version)
                                         t))))
               (t raw))))
         (config-permissions
           (or (getf policy :plugin-config-permissions)
               (getf policy :allowed-config-keys))))
    (flet ((violation (policy-key &key plugin-id bundle-id reason details)
             (error 'composition-governance-violation
                    :profile-id profile-id
                    :plugin-id plugin-id
                    :bundle-id bundle-id
                    :policy policy-key
                    :details details
                    :reason reason)))
      (when (and allowlist (not (every (lambda (id) (member id allowlist :test #'eq))
                                       active-ids)))
        (dolist (id active-ids)
          (unless (member id allowlist :test #'eq)
            (violation :plugin-allowlist :plugin-id id
                       :reason (format nil "Plugin ~S is not in the governance allowlist."
                                       id)))))
      (dolist (id active-ids)
        (when (member id denylist :test #'eq)
          (violation :plugin-denylist :plugin-id id
                     :reason (format nil "Plugin ~S is denied by governance policy."
                                     id))))
      (when bundle-allowlist
        (dolist (bundle-id bundle-ids)
          (unless (member bundle-id bundle-allowlist :test #'eq)
            (violation :bundle-allowlist :bundle-id bundle-id
                       :reason (format nil "Bundle ~S is not in the governance allowlist."
                                       bundle-id)))))
      (dolist (bundle-id bundle-ids)
        (when (member bundle-id bundle-denylist :test #'eq)
          (violation :bundle-denylist :bundle-id bundle-id
                     :reason (format nil "Bundle ~S is denied by governance policy."
                                     bundle-id))))
      (when allowed-environments
        (unless (and environment-name
                     (member environment-name allowed-environments :test #'eq))
          (violation :environment
                     :reason (format nil "Environment ~S is not allowed; permitted environments: ~S."
                                     environment-name allowed-environments))))
      (when approved-versions
        (unless (%composition-keyword-plist-p approved-versions)
          (violation :approved-plugin-versions
                     :reason "Governance :APPROVED-PLUGIN-VERSIONS must be a safe plist."))
        (loop for (plugin-id allowed) on approved-versions by #'cddr
              for entry = (find plugin-id plan-entries
                                 :key (lambda (item) (getf item :id)) :test #'eq)
              when entry
                do (let ((version (getf entry :version)))
                     (unless (%approved-version-satisfies-p version allowed)
                       (violation :approved-plugin-versions
                                  :plugin-id plugin-id
                                  :reason (format nil "Plugin ~S version ~A is not approved (allowed ~S)."
                                                  plugin-id version allowed))))))
      (when required-capabilities
        (let ((available (make-hash-table :test #'eq)))
          (maphash (lambda (id descriptor)
                     (declare (ignore id))
                     (dolist (capability (%capability-set descriptor))
                       (setf (gethash capability available) t)))
                   descriptors)
          (dolist (capability required-capabilities)
            (let ((keyword (if (keywordp capability)
                               capability
                               (intern (string-upcase (symbol-name capability)) :keyword))))
              (unless (gethash keyword available)
                (violation :required-capabilities
                           :reason (format nil "Composition lacks required capability ~S."
                                           keyword)))))))
      (when config-permissions
        (unless (%composition-keyword-plist-p config-permissions)
          (violation :plugin-config-permissions
                     :reason "Governance :PLUGIN-CONFIG-PERMISSIONS must be a safe plist."))
        (loop for (plugin-id allowed-keys) on config-permissions by #'cddr
              for row = (find plugin-id rows
                               :key (lambda (item)
                                      (%row-plugin-id item))
                               :test #'eq)
              for config = (and row (getf row :config))
              when (and config (listp allowed-keys))
                do (loop for (key nil) on config by #'cddr
                         do (unless (member key allowed-keys :test #'eq)
                              (violation :plugin-config-permissions
                                         :plugin-id plugin-id
                                         :details (list :key key)
                                         :reason
                                         (format nil "Configuration key ~S is not permitted for plugin ~S."
                                                 key plugin-id))))))
      (let ((approval-required
              (or (getf policy :require-activation-approval)
                  (getf policy :activation-approval)
                  (getf policy :require-approval-p))))
        (when approval-required
          (let ((hook (or approval-hook
                          (composition-manager-approval-hook manager))))
            (unless hook
              (error 'composition-approval-denied
                     :profile-id profile-id
                     :policy :activation-approval
                     :reason "Composition activation requires approval but no approval hook is configured."))
            (let ((report
                    (handler-case
                        (funcall hook
                                 (list :profile-id profile-id
                                       :profile-version (getf profile-data :version)
                                       :plugins (copy-tree plan-entries)
                                       :bundles (copy-list bundle-ids)
                                       :environment-name environment-name
                                       :policy (copy-tree policy)))
                      (error (condition)
                        (error 'composition-approval-denied
                               :profile-id profile-id
                               :policy :activation-approval
                               :reason (format nil "Composition approval hook failed: ~A"
                                               condition))))))
              (unless report
                (error 'composition-approval-denied
                       :profile-id profile-id
                       :policy :activation-approval
                       :reason "Composition activation was denied by the approval hook."))))))
      (list :ok t
            :policy-fingerprint (definition-digest policy)
            :environment-name environment-name
            :plugin-count (length active-ids)
            :bundle-count (length bundle-ids)
            :capabilities (copy-list required-capabilities)))))

(defun %lock-manifest-data
    (manager profile-data bundle-resolution plugin-entries rows layers effective
     environment-name policy governance-report)
  (declare (ignore rows))
  (let* ((profile-id (getf profile-data :id))
         (bundle-entries
           (sort
            (mapcar
             (lambda (entry)
               (let* ((bundle (find-bundle manager (getf entry :id)))
                      (configuration (and bundle (bundle-configuration bundle))))
                 (list :id (getf entry :id)
                       :version (getf entry :version)
                       :description (getf entry :description)
                       :configuration-fingerprint
                       (definition-digest configuration)
                       :compatibility (getf entry :compatibility))))
             (getf bundle-resolution :resolved-bundles))
            #'string< :key (lambda (entry)
                             (symbol-name (getf entry :id)))))
         (sorted-plugins
           (sort (mapcar (lambda (entry)
                           (list :id (getf entry :id)
                                 :version (getf entry :version)
                                 :row-id (getf entry :row-id)
                                 :dependencies
                                 (copy-list (getf entry :dependencies))
                                 :optional-dependencies
                                 (copy-list (getf entry :optional-dependencies))
                                 :configuration-fingerprint
                                 (definition-digest (getf entry :configuration))
                                 :sources (copy-tree (getf entry :sources))))
                         plugin-entries)
                 #'string< :key (lambda (entry)
                                  (symbol-name (getf entry :id)))))
         (dependencies
           (mapcar (lambda (entry)
                     (list :plugin (getf entry :id)
                           :requires (copy-list (getf entry :dependencies))
                           :optional
                           (copy-list (getf entry :optional-dependencies))))
                   sorted-plugins))
         (layer-descriptors
           (mapcar (lambda (layer)
                     (list :kind (if (typep layer 'composition-configuration-layer)
                                     (composition-layer-kind layer)
                                     :configuration)
                           :name (config-layer-name layer)
                           :priority (config-layer-priority layer)
                           :source (config-layer-source layer)
                           :source-id (and (typep layer 'composition-configuration-layer)
                                           (composition-layer-source-id layer))
                           :fingerprint
                           (definition-digest (config-layer-values layer))))
                   layers))
         (configuration
           (list :layers layer-descriptors
                 :effective-fingerprint (definition-digest effective)))
         (compatibility
           (list :kernel-version +ailisp-harness-version+
                 :compatible-p t
                 :environment-name environment-name
                 :required-capabilities
                 (copy-list (getf governance-report :capabilities))))
         (governance
           (list :ok (not (null (getf governance-report :ok)))
                 :policy-fingerprint (definition-digest policy)))
         (body
           (list :schema-version 1
                 :profile
                 (list :id profile-id
                       :name (getf profile-data :name)
                       :version (getf profile-data :version)
                       :description (getf profile-data :description)
                       :source (getf profile-data :source))
                 :bundles bundle-entries
                 :plugins sorted-plugins
                 :dependencies dependencies
                 :configuration configuration
                 :compatibility compatibility
                 :governance governance)))
    (append body (list :digest (definition-digest body)))))
