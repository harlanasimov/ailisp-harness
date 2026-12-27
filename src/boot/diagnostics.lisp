(in-package #:ailh-boot)

(defparameter +bootstrap-diagnostic-codes+
  '(:bootstrap/missing-service
    :bootstrap/disabled-required-plugin
    :bootstrap/provider-incompatible
    :bootstrap/bundle-error
    :bootstrap/partial-startup
    :bootstrap/missing-required-plugin
    :bootstrap/kernel-failure)
  "Stable diagnostic codes emitted by bootstrap fail-fast checks.")

(defun bootstrap-diagnostic-code-p (code)
  "Return true when CODE is a stable bootstrap diagnostic code."
  (not (null (member code +bootstrap-diagnostic-codes+ :test #'eq))))

(defun %bootstrap-diagnostic-issue-name (code)
  (case code
    (:bootstrap/missing-service :missing-service)
    (:bootstrap/disabled-required-plugin :disabled-required-plugin)
    (:bootstrap/provider-incompatible :provider-incompatible)
    (:bootstrap/bundle-error :bundle-error)
    (:bootstrap/partial-startup :partial-startup)
    (:bootstrap/missing-required-plugin :missing-required-plugin)
    (:bootstrap/kernel-failure :kernel-failure)
    (otherwise code)))

(defun %bootstrap-diagnostic-issue
    (code message &key stage plugin-id service-id bundle-id row-id dependency
                        provider-id provider-ids provider-status reason detail
                        required-contract-version available-contract-version)
  (let ((issue (list :code code
                     :issue (%bootstrap-diagnostic-issue-name code)
                     :severity :error
                     :message message)))
    (flet ((add (key value)
             (when value
               (setf issue (append issue (list key value))))))
      (add :stage stage)
      (add :plugin-id plugin-id)
      (add :service-id service-id)
      (add :bundle-id bundle-id)
      (add :row-id row-id)
      (add :dependency dependency)
      (add :provider-id provider-id)
      (add :provider-ids (copy-list provider-ids))
      (add :provider-status provider-status)
      (add :reason reason)
      (add :detail detail)
      (add :required-contract-version required-contract-version)
      (add :available-contract-version available-contract-version))
    issue))

(defun %bootstrap-diagnostic-key (issue)
  (format nil "~A|~A|~A|~A|~A|~A"
          (or (getf issue :code) "")
          (or (getf issue :plugin-id) "")
          (or (getf issue :service-id) "")
          (or (getf issue :bundle-id) "")
          (or (getf issue :row-id) "")
          (or (getf issue :dependency) "")))

(defun %bootstrap-diagnostic-sort-key (issue)
  (format nil "~A|~A|~A|~A|~A|~A|~A"
          (or (getf issue :code) "")
          (or (getf issue :plugin-id) "")
          (or (getf issue :service-id) "")
          (or (getf issue :bundle-id) "")
          (or (getf issue :row-id) "")
          (or (getf issue :dependency) "")
          (or (getf issue :message) "")))

(defun %bootstrap-normalize-diagnostic-issues (issues)
  (let ((seen (make-hash-table :test #'equal))
        (result '()))
    (dolist (issue issues)
      (let ((key (%bootstrap-diagnostic-key issue)))
        (unless (nth-value 1 (gethash key seen))
          (setf (gethash key seen) t)
          (push issue result))))
    (sort result #'string< :key #'%bootstrap-diagnostic-sort-key)))

(defun %bootstrap-record-failure-diagnostics (host issues)
  "Store normalized failure diagnostic ISSUES on HOST and return them."
  (let ((normalized (%bootstrap-normalize-diagnostic-issues issues)))
    (setf (%bootstrap-host-failure-diagnostics host)
          (copy-tree normalized))
    normalized))

(defun %bootstrap-health-issue->diagnostic (issue stage)
  (let ((service-id (getf issue :service-id))
        (provider-id (getf issue :provider-id))
        (reason (getf issue :reason))
        (required (getf issue :required-contract-version))
        (available (getf issue :contract-version)))
    (cond
      ((and service-id
            (member reason '(:contract-version-incompatible :provider-conflict)
                    :test #'eq))
       (%bootstrap-diagnostic-issue
        :bootstrap/provider-incompatible
        (format nil "Plugin ~S requires service ~S with an incompatible provider (~A)."
                (getf issue :plugin-id) service-id reason)
        :stage stage
        :plugin-id (getf issue :plugin-id)
        :service-id service-id
        :provider-id provider-id
        :provider-ids (getf issue :provider-ids)
        :provider-status (getf issue :provider-status)
        :reason reason
        :required-contract-version required
        :available-contract-version available))
      (service-id
       (%bootstrap-diagnostic-issue
        :bootstrap/missing-service
        (format nil "Plugin ~S requires unavailable service ~S (~A)."
                (getf issue :plugin-id) service-id reason)
        :stage stage
        :plugin-id (getf issue :plugin-id)
        :service-id service-id
        :provider-id provider-id
        :provider-status (getf issue :provider-status)
        :reason (or reason :provider-missing)
        :required-contract-version required
        :available-contract-version available))
      ((getf issue :plugin-id)
       (%bootstrap-diagnostic-issue
        :bootstrap/missing-required-plugin
        (format nil "Plugin ~S requires plugin ~S which is unavailable or inactive."
                (getf issue :plugin-id) (getf issue :plugin-id))
        :stage stage
        :plugin-id (getf issue :plugin-id)
        :dependency (getf issue :plugin-id)
        :reason (or reason :dependency-unavailable))))))

(defun %bootstrap-tree-rows (host)
  (let* ((composition (bootstrap-host-active-composition host))
         (plan (bootstrap-host-composition-plan host))
         (tree (or (and composition
                        (or (and plan (composition-plan-plugin-tree plan))
                            (composition-plugin-tree composition)))
                   (bootstrap-host-active-plugin-tree host))))
    (when (and (listp tree) (listp (getf tree :rows)))
      (copy-tree (getf tree :rows)))))

(defun %bootstrap-row-active-p (row)
  (and (listp row)
       (getf row :plugin)
       (not (getf row :disabled))
       (or (not (config-plist-key-p row :active-p))
           (getf row :active-p))))

(defun %bootstrap-host-descriptor (host plugin-id)
  (or (catalog-find-descriptor (bootstrap-host-catalog host) plugin-id)
      (core-plugin-catalog-find-descriptor (bootstrap-host-core-catalog host)
                                           plugin-id)))

(defun %bootstrap-descriptor-contracts-version (contract)
  (or (getf contract :version) "1.0"))

(defun %bootstrap-view (host plugin-id row descriptor plugin)
  (let ((descriptor-descriptor (or descriptor
                                   (and plugin-id
                                        (%bootstrap-host-descriptor host plugin-id)))))
    (list :id plugin-id
          :row row
          :plugin plugin
          :descriptor descriptor-descriptor
          :version (cond
                     (descriptor-descriptor
                      (plugin-descriptor-version descriptor-descriptor))
                     (plugin (plugin-version plugin))
                     (t nil))
          :depends-on (cond
                        (descriptor-descriptor
                         (copy-list (plugin-descriptor-required-dependencies descriptor-descriptor)))
                        (plugin (copy-list (plugin-required-dependencies plugin)))
                        (t '()))
          :version-requirements
          (if descriptor-descriptor
              (copy-tree (plugin-descriptor-dependency-requirements descriptor-descriptor))
              '())
          :required-services
          (cond
            (descriptor-descriptor
             (copy-tree
              (plugin-descriptor-required-services descriptor-descriptor)))
            (plugin
             (copy-tree (plugin-required-services plugin)))
            (t '()))
          :service-contracts
          (cond
            (descriptor-descriptor
             (copy-tree (plugin-descriptor-provided-services descriptor-descriptor)))
            (plugin (copy-tree (plugin-provided-services plugin)))
            (t '())))))

(defun %bootstrap-diagnostic-views (host)
  (let* ((kernel (bootstrap-host-kernel host))
         (rows (%bootstrap-tree-rows host))
         (active-rows (remove-if-not #'%bootstrap-row-active-p rows))
         (disabled-rows (remove-if #'%bootstrap-row-active-p rows))
         (disabled-map (make-hash-table :test #'eq))
         (active-map (make-hash-table :test #'eq))
         (views '()))
    (dolist (row disabled-rows)
      (unless (gethash (getf row :plugin) disabled-map)
        (setf (gethash (getf row :plugin) disabled-map)
              (getf row :id))))
    (dolist (row active-rows)
      (let* ((plugin-id (getf row :plugin))
             (plugin (kernel-find-plugin kernel plugin-id))
             (view (%bootstrap-view host plugin-id row nil plugin)))
        (unless (gethash plugin-id active-map)
          (setf (gethash plugin-id active-map) view)
          (push view views))))
    (dolist (plugin (kernel-plugins kernel))
      (let ((plugin-id (plugin-id plugin)))
        (unless (or (gethash plugin-id active-map)
                    (gethash plugin-id disabled-map))
          (let ((view (%bootstrap-view host plugin-id nil nil plugin)))
            (setf (gethash plugin-id active-map) view)
            (push view views)))))
    (values (nreverse views) active-map disabled-map active-rows disabled-rows)))

(defun %bootstrap-active-service-provider-map (views)
  (let ((map (make-hash-table :test #'eq)))
    (dolist (view views)
      (let ((plugin-id (getf view :id)))
        (dolist (contract (getf view :service-contracts))
          (let ((service-id (getf contract :id)))
            (when (and service-id (symbolp service-id))
              (setf (gethash service-id map)
                    (append (gethash service-id map)
                            (list (list :plugin-id plugin-id
                                        :contract-version
                                        (%bootstrap-descriptor-contracts-version
                                         contract))))))))))
    map))

(defun %bootstrap-disabled-service-provider-map (host disabled-rows)
  (let ((map (make-hash-table :test #'eq)))
    (dolist (row disabled-rows)
      (let* ((plugin-id (getf row :plugin))
             (descriptor (%bootstrap-host-descriptor host plugin-id)))
        (when descriptor
          (dolist (contract (plugin-descriptor-provided-services descriptor))
            (let ((service-id (getf contract :id)))
              (when (and service-id (symbolp service-id))
                (setf (gethash service-id map)
                      (append (gethash service-id map)
                              (list (list :plugin-id plugin-id
                                          :row-id (getf row :id)
                                          :contract-version
                                          (%bootstrap-descriptor-contracts-version
                                           contract)))))))))))
    map))

(defun %bootstrap-version-satisfies-p (version requirement)
  (let ((min-version (getf requirement :min-version))
        (max-version (getf requirement :max-version)))
    (and (or (null min-version)
             (>= (compare-versions version min-version) 0))
         (or (null max-version)
             (<= (compare-versions version max-version) 0)))))

(defun %bootstrap-descriptor-compatibility-issues (views stage)
  (let ((issues '()))
    (dolist (view views)
      (let ((descriptor (getf view :descriptor)))
        (when descriptor
          (let ((report (plugin-descriptor-compatibility-report descriptor)))
            (dolist (issue (getf report :issues))
              (push (%bootstrap-diagnostic-issue
                     :bootstrap/provider-incompatible
                     (format nil "Plugin ~S is incompatible with this runtime: ~A"
                             (getf view :id) (getf issue :message))
                     :stage stage
                     :plugin-id (getf view :id)
                     :reason (getf issue :issue)
                     :required-contract-version (getf issue :required-version)
                     :available-contract-version (getf issue :actual-version))
                    issues))))))
    (nreverse issues)))

(defun %bootstrap-provider-conflict-issues (views stage)
  (let ((provider-map (%bootstrap-active-service-provider-map views))
        (issues '()))
    (maphash (lambda (service-id entries)
               (let ((plugin-ids (remove-duplicates
                                  (mapcar (lambda (entry) (getf entry :plugin-id))
                                          entries)
                                  :test #'eq)))
                 (when (> (length plugin-ids) 1)
                   (push (%bootstrap-diagnostic-issue
                          :bootstrap/provider-incompatible
                          (format nil "Service ~S is declared by multiple active plugins: ~{~S~^, ~}."
                                  service-id plugin-ids)
                          :stage stage
                          :service-id service-id
                          :provider-ids plugin-ids
                          :reason :provider-conflict)
                         issues))))
             provider-map)
    (nreverse issues)))

(defun %bootstrap-required-service-issues
    (host views active-provider-map disabled-provider-map stage)
  (let ((registry (kernel-service-registry (bootstrap-host-kernel host)))
        (issues '()))
    (dolist (view views)
      (let ((plugin-id (getf view :id)))
        (dolist (entry (getf view :required-services))
          (let* ((service-id (getf entry :id))
                 (required-version (or (getf entry :contract-version) "1.0"))
                 (declared (copy-list (gethash service-id active-provider-map)))
                 (definition (and (symbolp service-id)
                                  (service-registry-find registry service-id)))
                 (registry-provider
                   (and definition
                        (list :plugin-id (service-definition-owner definition)
                              :contract-version
                              (service-definition-contract-version definition))))
                 (providers (remove-duplicates
                             (if registry-provider
                                 (cons registry-provider declared)
                                 declared)
                             :test #'equal))
                 (compatible '())
                 (incompatible '()))
            (dolist (provider providers)
              (if (%bootstrap-service-contract-version-compatible-p
                   (getf provider :contract-version) required-version)
                  (push provider compatible)
                  (push provider incompatible)))
            (cond
              (compatible nil)
              (incompatible
               (dolist (provider incompatible)
                 (push (%bootstrap-diagnostic-issue
                        :bootstrap/provider-incompatible
                        (format nil "Service ~S provider ~S has contract version ~A; plugin ~S requires ~A."
                                service-id (getf provider :plugin-id)
                                (getf provider :contract-version)
                                plugin-id required-version)
                        :stage stage
                        :plugin-id plugin-id
                        :service-id service-id
                        :provider-id (getf provider :plugin-id)
                        :required-contract-version required-version
                        :available-contract-version (getf provider :contract-version)
                        :reason :contract-version-incompatible)
                       issues)))
              (t
               (let ((disabled (gethash service-id disabled-provider-map)))
                 (if disabled
                     (dolist (provider disabled)
                       (push (%bootstrap-diagnostic-issue
                              :bootstrap/disabled-required-plugin
                              (format nil "Plugin ~S requires service ~S whose provider plugin ~S is disabled by row ~S."
                                      plugin-id service-id
                                      (getf provider :plugin-id)
                                      (getf provider :row-id))
                              :stage stage
                              :plugin-id plugin-id
                              :service-id service-id
                              :dependency (getf provider :plugin-id)
                              :row-id (getf provider :row-id)
                              :required-contract-version required-version
                              :available-contract-version
                              (getf provider :contract-version)
                              :reason :service-provider-disabled)
                             issues))
                     (push (%bootstrap-diagnostic-issue
                            :bootstrap/missing-service
                            (format nil "Plugin ~S requires service ~S which has no active provider."
                                    plugin-id service-id)
                            :stage stage
                            :plugin-id plugin-id
                            :service-id service-id
                            :required-contract-version required-version
                            :reason :provider-missing)
                           issues)))))))))
    (nreverse issues)))

(defun %bootstrap-dependency-issues (views active-map disabled-map stage)
  (let ((issues '()))
    (dolist (view views)
      (let ((plugin-id (getf view :id)))
        (dolist (dependency (getf view :depends-on))
          (cond
            ((gethash dependency active-map) nil)
            ((gethash dependency disabled-map)
             (push (%bootstrap-diagnostic-issue
                    :bootstrap/disabled-required-plugin
                    (format nil "Plugin ~S requires disabled plugin ~S (row ~S)."
                            plugin-id dependency (gethash dependency disabled-map))
                    :stage stage
                    :plugin-id plugin-id
                    :dependency dependency
                    :row-id (gethash dependency disabled-map)
                    :reason :dependency-disabled)
                   issues))
            (t
             (push (%bootstrap-diagnostic-issue
                    :bootstrap/missing-required-plugin
                    (format nil "Plugin ~S requires missing plugin ~S."
                            plugin-id dependency)
                    :stage stage
                    :plugin-id plugin-id
                    :dependency dependency
                    :reason :dependency-missing)
                   issues))))
        (let ((descriptor (getf view :descriptor)))
          (when descriptor
            (dolist (requirement (plugin-descriptor-dependency-requirements descriptor))
              (let* ((dependency (getf requirement :id))
                     (dependency-view (gethash dependency active-map))
                     (actual (and dependency-view (getf dependency-view :version))))
                (when (and actual
                           (not (%bootstrap-version-satisfies-p actual requirement)))
                  (push (%bootstrap-diagnostic-issue
                         :bootstrap/provider-incompatible
                         (format nil "Plugin ~S version requirement for ~S is not satisfied by ~A."
                                 plugin-id dependency actual)
                         :stage stage
                         :plugin-id plugin-id
                         :dependency dependency
                         :available-contract-version actual
                         :required-contract-version
                         (or (getf requirement :min-version)
                             (format nil "<= ~A" (getf requirement :max-version)))
                         :reason :version-requirement-incompatible)
                        issues))))))))
    (nreverse issues)))

(defun %bootstrap-runtime-waiting-issues (host disabled-map stage)
  (let ((kernel (bootstrap-host-kernel host))
        (issues '()))
    (when (kernel-running-p kernel)
      (dolist (plugin (kernel-plugins kernel))
        (let* ((plugin-id (plugin-id plugin))
               (info (make-plugin-info plugin kernel)))
          (dolist (reason (plugin-info-waiting-reasons info))
            (let ((kind (getf reason :kind))
                  (service-id (getf reason :service-id))
                  (dependency (getf reason :plugin-id))
                  (reason-kind (getf reason :reason)))
              (cond
                ((and (eq kind :missing-required-service) service-id)
                 (push (%bootstrap-health-issue->diagnostic
                        (list :plugin-id plugin-id
                              :service-id service-id
                              :reason reason-kind
                              :provider-id (getf reason :provider-id)
                              :provider-ids (getf reason :provider-ids)
                              :provider-status (getf reason :provider-status)
                              :contract-version (getf reason :provider-contract-version)
                              :required-contract-version
                              (getf reason :required-contract-version))
                        stage)
                       issues))
                ((eq kind :dependency-missing)
                 (if (gethash dependency disabled-map)
                     (push (%bootstrap-diagnostic-issue
                            :bootstrap/disabled-required-plugin
                            (format nil "Plugin ~S requires disabled dependency ~S."
                                    plugin-id dependency)
                            :stage stage
                            :plugin-id plugin-id
                            :dependency dependency
                            :row-id (gethash dependency disabled-map)
                            :reason :dependency-disabled)
                           issues)
                     (push (%bootstrap-diagnostic-issue
                            :bootstrap/missing-required-plugin
                            (format nil "Plugin ~S requires missing dependency ~S."
                                    plugin-id dependency)
                            :stage stage
                            :plugin-id plugin-id
                            :dependency dependency
                            :reason :dependency-missing)
                           issues)))
                ((eq kind :dependency-not-active)
                 (when (gethash dependency disabled-map)
                   (push (%bootstrap-diagnostic-issue
                          :bootstrap/disabled-required-plugin
                          (format nil "Plugin ~S requires disabled dependency ~S."
                                  plugin-id dependency)
                          :stage stage
                          :plugin-id plugin-id
                          :dependency dependency
                          :row-id (gethash dependency disabled-map)
                          :reason :dependency-disabled)
                         issues)))))))))
    (nreverse issues)))

(defun %bootstrap-bundle-issues (host stage)
  (let ((tree (unless (bootstrap-host-active-composition host)
                (bootstrap-host-active-plugin-tree host))))
    (when (listp tree)
      (handler-case
          (let* ((catalog (bootstrap-host-core-catalog host))
                 (disabled (or (getf tree :disabled-plugin-bundles) '()))
                 (assembly
                   (apply #'core-plugin-bundle-assembly
                          catalog
                          :disabled-bundles disabled
                          (when (config-plist-key-p tree :plugin-bundles)
                            (list :bundles (getf tree :plugin-bundles))))))
            (mapcar
             (lambda (issue)
               (%bootstrap-diagnostic-issue
                :bootstrap/bundle-error
                (or (getf issue :message) "Core plugin bundle error.")
                :stage stage
                :plugin-id (getf issue :plugin-id)
                :bundle-id (getf issue :bundle-id)
                :dependency (getf issue :dependency)
                :reason (getf issue :issue)
                :detail (getf issue :message)))
             (getf assembly :issues)))
        (error (condition)
          (list (%bootstrap-diagnostic-issue
                 :bootstrap/bundle-error
                 (format nil "Core plugin bundle diagnostics failed: ~A" condition)
                 :stage stage
                 :reason :bundle-diagnostic-error
                 :detail (princ-to-string condition))))))))

(defun %bootstrap-partial-startup-issues (host stage)
  (let ((kernel (bootstrap-host-kernel host))
        (issues '()))
    (when (kernel-running-p kernel)
      (dolist (plugin (kernel-plugins kernel))
        (let ((state (plugin-state plugin)))
          (unless (eq state :activated)
            (push (%bootstrap-diagnostic-issue
                   :bootstrap/partial-startup
                   (format nil "Plugin ~S did not activate completely (state ~S)."
                           (plugin-id plugin) state)
                   :stage stage
                   :plugin-id (plugin-id plugin)
                   :reason state)
                  issues)))))
    (when (and (eq (bootstrap-host-state host) :started)
               (not (kernel-running-p kernel)))
      (push (%bootstrap-diagnostic-issue
             :bootstrap/partial-startup
             "Bootstrap host is marked started but its kernel is not running."
             :stage stage
             :reason :kernel-not-running)
            issues))
    (nreverse issues)))

(defun bootstrap-host-diagnostics (host &key (stage :runtime))
  "Return fail-fast diagnostic REPORT for HOST at STAGE.

The report is a plist with :OK, :STAGE, :STATE, :CODE, :ISSUES, and :SUMMARY.
Issues carry stable :CODE keywords, deterministic ordering, and structured
context for missing services, disabled required plugins, provider
incompatibility, bundle errors, and partial startup."
  (check-type host bootstrap-host)
  (multiple-value-bind (views active-map disabled-map active-rows disabled-rows)
      (%bootstrap-diagnostic-views host)
    (declare (ignore active-rows))
    (let* ((active-provider-map
             (%bootstrap-active-service-provider-map views))
           (disabled-provider-map
             (%bootstrap-disabled-service-provider-map host disabled-rows))
           (issues
             (append
              (%bootstrap-bundle-issues host stage)
              (%bootstrap-descriptor-compatibility-issues views stage)
              (%bootstrap-provider-conflict-issues views stage)
              (%bootstrap-required-service-issues
               host views active-provider-map disabled-provider-map stage)
              (%bootstrap-dependency-issues views active-map disabled-map stage)
              (%bootstrap-runtime-waiting-issues host disabled-map stage)
              (%bootstrap-partial-startup-issues host stage)
              (when (eq (bootstrap-host-state host) :failed)
                (or (copy-tree (%bootstrap-host-failure-diagnostics host))
                    (list (%bootstrap-diagnostic-issue
                           :bootstrap/partial-startup
                           "Bootstrap host is in a failed state."
                           :stage stage
                           :reason :host-failed))))))
           (normalized (%bootstrap-normalize-diagnostic-issues issues))
           (summary
             (loop for code in +bootstrap-diagnostic-codes+
                   for count = (count code normalized
                                      :key (lambda (issue)
                                             (getf issue :code)))
                   when (plusp count)
                     append (list code count))))
      (let ((contracts (bootstrap-contract-diagnostics))
            (composition (bootstrap-host-active-composition host))
            (plan (bootstrap-host-composition-plan host))
            (lock (bootstrap-host-composition-lock-manifest host)))
        (list :ok (null normalized)
              :stage stage
              :state (bootstrap-host-state host)
              :code (getf (first normalized) :code)
              :issues normalized
              :summary summary
              :composition
              (when composition
                (list :id (composition-id composition)
                      :state (composition-state composition)
                      :profile-version (composition-profile-version composition)
                      :environment-name (composition-environment-name composition)
                      :activation-order (composition-activation-order composition)
                      :plan-state (and plan (composition-plan-state plan))
                      :lock-digest (and lock (composition-lock-manifest-digest lock))
                      :governance (composition-governance-report composition)))
              :contracts (list :ok (getf contracts :ok)
                               :summary (getf contracts :summary)
                               :issues (copy-tree (getf contracts :issues))))))))

(defun %bootstrap-ensure-diagnostics-ok (host &key (stage :start))
  (let* ((report (bootstrap-host-diagnostics host :stage stage))
         (issues (getf report :issues)))
    (unless (getf report :ok)
      (let ((first-issue (first issues)))
        (error 'bootstrap-fail-fast-error
               :code (getf report :code)
               :stage stage
               :issues (copy-tree issues)
               :plugin-id (getf first-issue :plugin-id)
               :service-id (getf first-issue :service-id)
               :bundle-id (getf first-issue :bundle-id)
               :row-id (getf first-issue :row-id)
               :dependency (getf first-issue :dependency)
               :required-contract-version
               (getf first-issue :required-contract-version)
               :available-contract-version
               (getf first-issue :available-contract-version)
               :reason (format nil "~A: ~A"
                               (getf first-issue :code)
                               (getf first-issue :message)))))
    report))

(defun %bootstrap-condition-issue (condition stage)
  (cond
    ((typep condition 'plugin-compatibility-error)
     (%bootstrap-diagnostic-issue
      :bootstrap/provider-incompatible
      (princ-to-string condition)
      :stage stage
      :plugin-id (plugin-compatibility-error-plugin-id condition)
      :reason :descriptor-incompatible
      :detail (plugin-compatibility-error-reason condition)
      :required-contract-version
      (plugin-compatibility-error-required-version condition)
      :available-contract-version
      (plugin-compatibility-error-actual-version condition)))
    (t
     (let ((code (or (bootstrap-error-code condition)
                     :bootstrap/partial-startup)))
       (%bootstrap-diagnostic-issue
        code
        (or (and (typep condition 'bootstrap-error)
                 (bootstrap-error-reason condition))
            (princ-to-string condition))
        :stage stage
        :plugin-id (and (typep condition 'bootstrap-error)
                        (getf (first (bootstrap-error-issues condition))
                              :plugin-id))
        :reason :startup-failed
        :detail (princ-to-string condition))))))

(defun %bootstrap-condition-issues (condition stage)
  (let ((issues (and (typep condition 'bootstrap-error)
                     (bootstrap-error-issues condition))))
    (if issues
        (mapcar
         (lambda (issue)
           (if (getf issue :code)
               (copy-tree issue)
               (%bootstrap-diagnostic-issue
                (or (bootstrap-error-code condition)
                    :bootstrap/partial-startup)
                (or (getf issue :message) (princ-to-string condition))
                :stage stage
                :plugin-id (getf issue :plugin-id)
                :bundle-id (getf issue :bundle-id)
                :dependency (getf issue :dependency)
                :reason (getf issue :issue)
                :detail (getf issue :message))))
         issues)
        (list (%bootstrap-condition-issue condition stage)))))
