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
            (service-definition-available-p definition)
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
                       :provider-status (and provider (plugin-state provider))
                       :provider-contract-version version
                       :reason :available))))
      (definition
       (let* ((version (service-definition-contract-version definition))
              (owner (service-definition-owner definition))
              (provider (and owner (kernel-find-plugin kernel owner)))
              (state (service-definition-state definition)))
         (append base
                 (list :available-p nil
                       :contract-version version
                       :provider-id owner
                       :provider-status (and provider (plugin-state provider))
                       :provider-contract-version version
                       :state state
                       :reason
                       (if (eq state :available)
                           :contract-version-incompatible
                           :service-unavailable)))))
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
                       :provider-status (plugin-state provider)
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
     (loop for entry in (plugin-required-services plugin)
           collect (append (list :required-p t)
                           (%service-injection-provider-diagnostic
                            kernel entry provider-map)))
     (loop for entry in (plugin-optional-services plugin)
           collect (append (list :required-p nil)
                           (%service-injection-provider-diagnostic
                            kernel entry provider-map))))))

(defun %plugin-waiting-reasons (kernel plugin)
  "Return structured reasons why PLUGIN cannot activate or is waiting."
  (let ((provider-map (%service-provider-map kernel))
        (reasons '()))
    (dolist (entry (plugin-required-services plugin))
      (let ((diagnostic (%service-injection-provider-diagnostic
                         kernel entry provider-map)))
        (unless (getf diagnostic :available-p)
          (push (append (list :kind :missing-required-service)
                        diagnostic)
                reasons))))
    (dolist (dependency-id (plugin-required-dependencies plugin))
      (let ((dependency (kernel-find-plugin kernel dependency-id)))
        (unless (and dependency (%started-p dependency))
          (push (list :kind (if dependency
                                :dependency-not-active
                                :dependency-missing)
                      :plugin-id dependency-id
                      :dependency-status (and dependency
                                               (plugin-state dependency)))
                reasons))))
    (nreverse reasons)))

(defun %plugin-degraded-reasons (kernel plugin)
  "Return structured reasons for optional services missing from PLUGIN."
  (let ((provider-map (%service-provider-map kernel))
        (reasons '()))
    (dolist (entry (plugin-optional-services plugin))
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
            (state (getf entry :state))
            (blocked-p (getf entry :blocked-p))
            (health (getf entry :health)))
        (cond
          (blocked-p
           (push (list :plugin-id plugin-id
                       :issue :waiting-for-services
                       :state state
                       :blocked-p t
                       :health health
                       :message
                       (format nil
                               "Plugin ~S is blocked waiting for required services or dependencies."
                               plugin-id)
                       :waiting-reasons
                       (copy-tree (getf entry :waiting-reasons))
                       :service-providers
                       (copy-tree (getf entry :service-providers)))
                 issues))
          ((eq state :failed)
           (push (list :plugin-id plugin-id
                       :issue :plugin-failed
                       :state state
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
                       :state state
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
                       :issue (if (getf entry :degraded-reasons)
                                  :degraded-services
                                  :degraded-health)
                       :state state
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

(defun %plugin-owned-service-ids (kernel plugin)
  (let ((registry (kernel-service-registry kernel))
        (ids '()))
    (dolist (service-id (service-registry-ids registry) (nreverse ids))
      (let ((definition (service-registry-find registry service-id)))
        (when (and definition
                   (eq (service-definition-owner definition) (plugin-id plugin)))
          (push service-id ids))))))

(defun %plugin-requires-any-service-p (plugin service-ids)
  (some (lambda (entry)
          (member (getf entry :id) service-ids :test #'eq))
        (plugin-required-services plugin)))

(defun %plugin-injects-any-service-p (plugin service-ids)
  (some (lambda (entry)
          (member (getf entry :id) service-ids :test #'eq))
        (append (plugin-required-services plugin)
                (plugin-optional-services plugin))))

(defun %service-consumer-plugins (kernel service-ids &key include-optional exclude-plugin)
  (let ((seen '())
        (queue '())
        (dependents '())
        (consumer-p (if include-optional
                        #'%plugin-injects-any-service-p
                        #'%plugin-requires-any-service-p)))
    (when service-ids
      (dolist (candidate (%kernel-plugins kernel))
        (when (and (not (eq candidate exclude-plugin))
                   (%plugin-active-status-p candidate)
                   (funcall consumer-p candidate service-ids))
          (push candidate seen)
          (push candidate dependents)
          (push candidate queue))))
    (loop while queue
          do (let* ((current (pop queue))
                    (owned-ids (%plugin-owned-service-ids kernel current)))
               (when owned-ids
                 (dolist (candidate (%kernel-plugins kernel))
                   (when (and (not (eq candidate exclude-plugin))
                              (not (member candidate seen :test #'eq))
                              (%plugin-active-status-p candidate)
                              (funcall consumer-p candidate owned-ids))
                     (push candidate seen)
                     (push candidate dependents)
                     (push candidate queue))))))
    (let ((order (%kernel-start-order kernel)))
      (sort dependents #'>
            :key (lambda (plugin)
                   (or (position plugin order :test #'eq) -1))))))

(defun %service-dependent-plugins (kernel plugin &key include-optional)
  (%service-consumer-plugins kernel
                             (%plugin-owned-service-ids kernel plugin)
                             :include-optional include-optional
                             :exclude-plugin plugin))

(defun %restart-stopped-service-dependents (kernel stopped-plugins original-order)
  (dolist (plugin (reverse stopped-plugins))
    (when (eq (plugin-state plugin) :stopped)
      (handler-case
          (%with-service-reconcile-suppressed (kernel)
            (let ((manager (kernel-plugin-manager kernel)))
              (plugin-manager-resolve manager plugin)
              (plugin-manager-initialize manager (plugin-id plugin))
              (plugin-manager-activate manager (plugin-id plugin))))
        (error (condition)
          (diagnostics-emit
           (kernel-context kernel)
           :error
           (format nil "Plugin ~S rollback restart failed: ~A"
                   (plugin-id plugin) condition)
           :data (list :plugin-id (plugin-id plugin)
                       :condition condition))))))
  (setf (%kernel-start-order kernel)
        (remove-if-not (lambda (plugin)
                         (%plugin-active-status-p plugin))
                       original-order)))

(defun %call-plugin-stop-with-service-dependents
    (kernel plugin &key include-optional consumers consumers-supplied-p)
  (let* ((context (kernel-context kernel))
         (context-snapshot (%snapshot-context context))
         (original-order (%kernel-start-order kernel))
         (dependents (if consumers-supplied-p
                         consumers
                         (%service-dependent-plugins
                          kernel plugin :include-optional include-optional)))
         (records (mapcar (lambda (dependent)
                            (cons dependent (plugin-state dependent)))
                          dependents))
         (stopped '()))
    (handler-case
        (progn
          (dolist (dependent dependents)
            (%with-service-reconcile-suppressed (kernel)
              (%call-plugin-stop kernel dependent))
            (push dependent stopped))
          (%with-service-reconcile-suppressed (kernel)
            (%call-plugin-stop kernel plugin))
          (list :service-records records
                :original-start-order original-order))
      (error (condition)
        (%restart-stopped-service-dependents kernel stopped original-order)
        (%restore-context context context-snapshot)
        (error condition)))))

(defun %finalize-service-dependent-stops (kernel plugin stop-info)
  (let* ((records (getf stop-info :service-records))
         (original-order (getf stop-info :original-start-order))
         (removed (cons plugin (mapcar #'car records))))
    (setf (%kernel-start-order kernel)
          (remove-if (lambda (candidate)
                       (member candidate removed :test #'eq))
                     original-order))
    (dolist (record records)
      (let ((consumer (car record)))
        (when (eq (plugin-state consumer) :stopped)
          (let ((missing (%plugin-missing-required-services kernel consumer)))
            (if missing
                (%set-plugin-waiting
                 kernel consumer
                 :data (list :missing-required-services (copy-tree missing)
                             :reason :provider-stopped)
                 :emit t)
                (handler-case
                    (progn
                      (%with-service-reconcile-suppressed (kernel)
                        (let ((manager (kernel-plugin-manager kernel)))
                          (plugin-manager-resolve manager consumer)
                          (plugin-manager-initialize manager (plugin-id consumer))
                          (plugin-manager-activate manager (plugin-id consumer))))
                      (setf (%kernel-start-order kernel)
                            (append (%kernel-start-order kernel)
                                    (list consumer))))
                  (error (condition)
                    (diagnostics-emit
                     (kernel-context kernel)
                     :error
                     (format nil "Plugin ~S restart after provider stop failed: ~A"
                             (plugin-id consumer) condition)
                     :data (list :plugin-id (plugin-id consumer)
                                 :condition condition))))))))))
  nil)
