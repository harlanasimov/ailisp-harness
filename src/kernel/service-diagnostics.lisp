(in-package #:ailh-kernel)

(defun %service-injection-provider-diagnostic (kernel entry provider-map)
  (let* ((service-id (getf entry :id))
         (required-version (%service-injection-contract-version entry))
         (registry (kernel-service-registry kernel))
         (definition (service-registry-find registry service-id))
         (providers (gethash service-id provider-map))
         (base (list :service-id service-id
                     :required-contract-version required-version)))
    (cond
      ((and definition
            (service-contract-version-compatible-p
             (service-definition-contract-version definition)
             required-version))
       (let* ((version (service-definition-contract-version definition))
              (owner (service-definition-owner definition))
              (provider (and owner (kernel-find-plugin kernel owner))))
         (append base
                 (list :available-p t
                       :contract-version version
                       :provider-id owner
                       :provider-status (and provider (plugin-status provider))
                       :provider-contract-version version
                       :reason :available))))
      (definition
       (let* ((version (service-definition-contract-version definition))
              (owner (service-definition-owner definition))
              (provider (and owner (kernel-find-plugin kernel owner))))
         (append base
                 (list :available-p nil
                       :contract-version version
                       :provider-id owner
                       :provider-status (and provider (plugin-status provider))
                       :provider-contract-version version
                       :reason :contract-version-incompatible))))
      ((> (length providers) 1)
       (append base
               (list :available-p nil
                     :contract-version nil
                     :provider-id nil
                     :provider-status nil
                     :provider-contract-version nil
                     :provider-ids (mapcar (lambda (entry)
                                             (plugin-id (car entry)))
                                           providers)
                     :reason :provider-conflict)))
      (providers
       (let* ((provider-entry (first providers))
              (provider (car provider-entry))
              (declared-version (cdr provider-entry))
              (compatible-p
                (service-contract-version-compatible-p
                 declared-version required-version)))
         (append base
                 (list :available-p nil
                       :contract-version nil
                       :provider-id (plugin-id provider)
                       :provider-status (plugin-status provider)
                       :provider-contract-version declared-version
                       :reason (cond
                                 ((not compatible-p)
                                  :contract-version-incompatible)
                                 ((%started-p provider)
                                  :service-not-registered)
                                 (t :provider-not-active))))))
      (t
       (append base
               (list :available-p nil
                     :contract-version nil
                     :provider-id nil
                     :provider-status nil
                     :provider-contract-version nil
                     :reason :provider-missing))))))

(defun %plugin-service-provider-diagnostics (kernel plugin)
  "Return provider diagnostic plists for PLUGIN's service injections."
  (let ((provider-map (%service-provider-map kernel)))
    (append
     (loop for entry in (plugin-required-service-injections plugin)
           collect (append (list :required-p t)
                           (%service-injection-provider-diagnostic
                            kernel entry provider-map)))
     (loop for entry in (plugin-optional-service-injections plugin)
           collect (append (list :required-p nil)
                           (%service-injection-provider-diagnostic
                            kernel entry provider-map))))))

(defun %plugin-waiting-reasons (kernel plugin)
  "Return structured reasons why PLUGIN cannot activate or is waiting."
  (let ((provider-map (%service-provider-map kernel))
        (reasons '()))
    (dolist (entry (plugin-required-service-injections plugin))
      (let ((diagnostic (%service-injection-provider-diagnostic
                         kernel entry provider-map)))
        (unless (getf diagnostic :available-p)
          (push (append (list :kind :missing-required-service)
                        diagnostic)
                reasons))))
    (dolist (dependency-id (plugin-depends-on plugin))
      (let ((dependency (kernel-find-plugin kernel dependency-id)))
        (unless (and dependency (%started-p dependency))
          (push (list :kind (if dependency
                                :dependency-not-active
                                :dependency-missing)
                      :plugin-id dependency-id
                      :dependency-status (and dependency
                                               (plugin-status dependency)))
                reasons))))
    (nreverse reasons)))

(defun %plugin-degraded-reasons (kernel plugin)
  "Return structured reasons for optional services missing from PLUGIN."
  (let ((provider-map (%service-provider-map kernel))
        (reasons '()))
    (dolist (entry (plugin-optional-service-injections plugin))
      (let ((diagnostic (%service-injection-provider-diagnostic
                         kernel entry provider-map)))
        (unless (getf diagnostic :available-p)
          (push (append (list :kind :missing-optional-service)
                        diagnostic)
                reasons))))
    (nreverse reasons)))

(defun %kernel-health-issues (entries)
  "Return actionable issue plists derived from HEALTH-CHECK ENTRIES."
  (let ((issues '()))
    (dolist (entry entries (nreverse issues))
      (let ((plugin-id (getf entry :id))
            (status (getf entry :status))
            (health (getf entry :health)))
        (cond
          ((eq status :waiting)
           (push (list :plugin-id plugin-id
                       :issue :waiting-for-services
                       :status status
                       :health health
                       :message
                       (format nil
                               "Plugin ~S is waiting for required services or dependencies."
                               plugin-id)
                       :waiting-reasons
                       (copy-tree (getf entry :waiting-reasons))
                       :service-providers
                       (copy-tree (getf entry :service-providers)))
                 issues))
          ((eq status :degraded)
           (push (list :plugin-id plugin-id
                       :issue :degraded-services
                       :status status
                       :health health
                       :message
                       (format nil
                               "Plugin ~S is degraded due to missing optional services."
                               plugin-id)
                       :degraded-reasons
                       (copy-tree (getf entry :degraded-reasons))
                       :service-providers
                       (copy-tree (getf entry :service-providers)))
                 issues))
          ((eq status :failed)
           (push (list :plugin-id plugin-id
                       :issue :plugin-failed
                       :status status
                       :health health
                       :message
                       (format nil "Plugin ~S failed~@[: ~A~]."
                               plugin-id (getf entry :error))
                       :error (getf entry :error)
                       :waiting-reasons
                       (copy-tree (getf entry :waiting-reasons))
                       :degraded-reasons
                       (copy-tree (getf entry :degraded-reasons))
                       :service-providers
                       (copy-tree (getf entry :service-providers)))
                 issues))
          ((eq health :unhealthy)
           (push (list :plugin-id plugin-id
                       :issue :unhealthy
                       :status status
                       :health health
                       :message
                       (format nil "Plugin ~S health check failed~@[: ~A~]."
                               plugin-id (getf entry :error))
                       :error (getf entry :error)
                       :waiting-reasons
                       (copy-tree (getf entry :waiting-reasons))
                       :degraded-reasons
                       (copy-tree (getf entry :degraded-reasons))
                       :service-providers
                       (copy-tree (getf entry :service-providers)))
                 issues))
          ((eq health :degraded)
           (push (list :plugin-id plugin-id
                       :issue :degraded-health
                       :status status
                       :health health
                       :message (format nil "Plugin ~S reported degraded health."
                                        plugin-id)
                       :waiting-reasons
                       (copy-tree (getf entry :waiting-reasons))
                       :degraded-reasons
                       (copy-tree (getf entry :degraded-reasons))
                       :service-providers
                       (copy-tree (getf entry :service-providers)))
                 issues)))))))

(defun %plugin-service-rebind-failures (kernel consumers)
  "Return missing service ids and affected consumer ids for CONSUMERS."
  (let ((service-ids '())
        (consumer-ids '()))
    (dolist (consumer consumers)
      (let ((missing (%plugin-missing-required-services kernel consumer)))
        (when missing
          (push (plugin-id consumer) consumer-ids)
          (dolist (entry missing)
            (pushnew (getf entry :id) service-ids :test #'eq)))))
    (values (nreverse service-ids)
            (nreverse consumer-ids))))
