(in-package #:ailh-boot)

;;; R4 — Composition validation, activation, deactivation, diff, and profile switching

(defun %parse-composition-operation-arguments (arguments allowed-keys)
  (let ((positional '())
        (options '())
        (remaining arguments))
    (loop while remaining
          for item = (pop remaining)
          do (if (member item allowed-keys :test #'eq)
                 (progn
                   (unless remaining
                     (error 'invalid-composition
                            :reason (format nil "Option ~S requires a value." item)))
                   (setf (getf options item) (pop remaining)))
                 (push item positional)))
    (values (nreverse positional) options)))

(defun validate-composition (target &optional profile)
  "Validate a COMPOSITION or resolve-and-validate PROFILE through a manager.

Return the validated COMPOSITION. Signals composition conditions on failure."
  (cond
    ((composition-p target)
     (unless (typep (composition-lock-manifest target) 'composition-lock-manifest)
       (error 'invalid-composition
              :composition-id (composition-id target)
              :reason "Composition is missing a valid lock manifest."))
     (unless (typep (composition-plan target) 'composition-plan)
       (error 'invalid-composition
              :composition-id (composition-id target)
              :reason "Composition is missing a valid plan."))
     (case (composition-state target)
       (:resolved
        (%composition-transition target :validated
                                 :operation 'validate-composition)
        (let ((plan (composition-plan target)))
          (when (and plan
                     (eq (composition-plan-state plan) :resolved))
            (%set-composition-plan-state plan :validated))))
       ((:validated :prepared :activated :deactivated) target)
       (otherwise
        (error 'invalid-composition
               :composition-id (composition-id target)
               :profile-id (profile-id (composition-profile target))
               :reason (format nil "Composition cannot be validated from state ~S."
                               (composition-state target)))))
     target)
    ((composition-manager-p target)
     (let ((composition
             (cond
               ((composition-p profile) profile)
               ((profile-p profile) (resolve-composition target profile))
               (t (resolve-composition target profile)))))
       (validate-composition composition)))
    (t
     (error 'invalid-composition
            :reason (format nil "VALIDATE-COMPOSITION expects a COMPOSITION or COMPOSITION-MANAGER, got ~S."
                            target)))))

(defun prepare-composition (composition &key (validate t))
  "Prepare COMPOSITION for activation, validating it first when needed."
  (check-type composition composition)
  (when (and validate (eq (composition-state composition) :resolved))
    (validate-composition composition))
  (case (composition-state composition)
    (:validated
     (%composition-transition composition :prepared
                              :operation 'prepare-composition)
     (when (composition-plan composition)
       (%set-composition-plan-state (composition-plan composition) :prepared)))
    ((:prepared :activated :deactivated) nil)
    (otherwise
     (error 'invalid-composition
            :composition-id (composition-id composition)
            :profile-id (profile-id (composition-profile composition))
            :reason (format nil "Composition cannot be prepared from state ~S."
                            (composition-state composition)))))
  composition)

(defun %composition-or-plan-plugin-entries (value)
  (cond
    ((composition-p value) (composition-plugins value))
    ((composition-plan-p value) (composition-plan-plugins value))
    (t
     (error 'invalid-composition
            :reason (format nil "Expected COMPOSITION or COMPOSITION-PLAN, got ~S."
                            value)))))

(defun %composition-or-plan-activation-order (value)
  (cond
    ((composition-p value) (composition-activation-order value))
    ((composition-plan-p value) (composition-plan-activation-order value))
    (t
     (error 'invalid-composition
            :reason (format nil "Expected COMPOSITION or COMPOSITION-PLAN, got ~S."
                            value)))))

(defun %entry-config (entry)
  (let ((configuration (getf entry :config)))
    (if (config-plist-key-p entry :config)
        configuration
        (getf entry :configuration))))

(defun composition-diff (old-composition-or-plan new-composition-or-plan)
  "Return the deterministic plugin diff between two compositions or plans.

The result contains :SHARED, :ADDED, :REMOVED, :CHANGED-SHARED (all sorted by
plugin id), :ADD-ORDER (new dependency-safe activation order for added
plugins), and :REMOVE-ORDER (reverse old activation order for removed plugins)."
  (let* ((old-entries (%composition-or-plan-plugin-entries old-composition-or-plan))
         (new-entries (%composition-or-plan-plugin-entries new-composition-or-plan))
         (old-order (%composition-or-plan-activation-order old-composition-or-plan))
         (new-order (%composition-or-plan-activation-order new-composition-or-plan))
         (old-map (make-hash-table :test #'eq))
         (new-map (make-hash-table :test #'eq))
         (shared '())
         (added '())
         (removed '())
         (changed '()))
    (dolist (entry old-entries)
      (setf (gethash (getf entry :id) old-map) entry))
    (dolist (entry new-entries)
      (setf (gethash (getf entry :id) new-map) entry))
    (dolist (id (sort (loop for key being the hash-keys of old-map collect key)
                      #'string< :key #'symbol-name))
      (let ((new-entry (gethash id new-map)))
        (if (null new-entry)
            (push id removed)
            (progn
              (push id shared)
              (let ((old-entry (gethash id old-map)))
                (when (or (not (eq (getf old-entry :version)
                                   (getf new-entry :version)))
                          (not (equal (%entry-config old-entry)
                                      (%entry-config new-entry))))
                  (push (list :id id
                              :old-version (getf old-entry :version)
                              :new-version (getf new-entry :version)
                              :old-config (copy-tree (%entry-config old-entry))
                              :new-config (copy-tree (%entry-config new-entry))
                              :config-changed-p
                              (not (equal (%entry-config old-entry)
                                          (%entry-config new-entry)))
                              :version-changed-p
                              (not (eq (getf old-entry :version)
                                       (getf new-entry :version))))
                        changed)))))))
    (dolist (id (sort (loop for key being the hash-keys of new-map collect key)
                      #'string< :key #'symbol-name))
      (unless (gethash id old-map)
        (push id added)))
    (let* ((added (sort added #'string< :key #'symbol-name))
           (removed (sort removed #'string< :key #'symbol-name))
           (shared (sort shared #'string< :key #'symbol-name))
           (changed (sort changed #'string< :key (lambda (entry)
                                                   (symbol-name (getf entry :id)))))
           (add-order (append (remove-if-not (lambda (id) (member id added :test #'eq))
                                             new-order)
                              (remove-if (lambda (id) (member id new-order :test #'eq))
                                         added)))
           (remove-order (append (reverse
                                  (remove-if-not (lambda (id)
                                                   (member id removed :test #'eq))
                                                 old-order))
                                 (remove-if (lambda (id)
                                              (member id old-order :test #'eq))
                                            removed))))
      (list :shared shared
            :added added
            :removed removed
            :changed-shared changed
            :add-order add-order
            :remove-order remove-order
            :shared-count (length shared)
            :added-count (length added)
            :removed-count (length removed)
            :changed-shared-count (length changed)))))

(defun %fiber-plugin-id (fiber)
  (let* ((metadata (fiber-execution-metadata fiber))
         (plugin (or (getf metadata :plugin-id)
                     (getf (getf metadata :metadata) :plugin-id))))
    plugin))

(defun %active-executions-for-plugins (kernel plugin-ids)
  (let ((supervisor (kernel-fiber-supervisor kernel))
        (plugin-ids (remove nil plugin-ids))
        (result '()))
    (dolist (fiber (fiber-supervisor-fibers supervisor))
      (unless (fiber-completed-p fiber)
        (let ((metadata (fiber-execution-metadata fiber))
              (plugin-id (%fiber-plugin-id fiber)))
          (when (and plugin-id (member plugin-id plugin-ids :test #'eq))
            (push (list :plugin-id plugin-id
                        :fiber-id (getf metadata :fiber-id)
                        :name (getf metadata :name)
                        :metadata (copy-tree (getf metadata :metadata)))
                  result)))))
    (nreverse result)))

(defun %composition-manager-for-host (host)
  (or (%bootstrap-host-composition-manager host)
      (let ((manager (make-composition-manager
                      :catalog (bootstrap-host-catalog host)
                      :core-catalog (bootstrap-host-core-catalog host)
                      :host host
                      :seed-core-bundles nil)))
        (setf (%bootstrap-host-composition-manager host) manager)
        manager)))

(defun %resolve-profile-value-for-switch (manager value)
  (declare (ignore manager))
  (cond
    ((composition-p value) value)
    ((profile-p value) value)
    ((and value (symbolp value)) value)
    ((stringp value) value)
    ((and (listp value) (evenp (length value))) value)
    (t
     (error 'unknown-profile
            :profile-id value
            :reason (format nil "Profile switch target must be a PROFILE, composition, id, or definition plist, got ~S."
                            value)))))

(defun plan-profile-switch (source from-profile to-profile
                            &key environment environment-name overrides
                                 runtime-overrides plugin-defaults governance
                                 approval-hook schema-domain)
  "Analyze a profile switch from FROM-PROFILE to TO-PROFILE.

SOURCE may be a BOOTSTRAP-HOST or COMPOSITION-MANAGER. Returns a plist with
:FROM-COMPOSITION, :TO-COMPOSITION, and :DIFF (:SHARED/:ADDED/:REMOVED/
:CHANGED-SHARED/:ADD-ORDER/:REMOVE-ORDER)."
  (let* ((host (cond ((typep source 'bootstrap-host) source)
                     ((composition-manager-p source)
                      (composition-manager-host source))
                     (t (error 'invalid-composition
                               :reason "PLAN-PROFILE-SWITCH requires a bootstrap host or composition manager."))))
         (manager (cond ((composition-manager-p source) source)
                        (t (%composition-manager-for-host source))))
         (from-composition
           (cond
             ((composition-p from-profile) from-profile)
             ((null from-profile)
              (or (and host (bootstrap-host-active-composition host))
                  (error 'invalid-composition
                         :reason "No active composition and no source profile supplied.")))
             (t (resolve-composition manager (%resolve-profile-value-for-switch manager from-profile)
                                     :environment environment
                                     :environment-name environment-name
                                     :overrides overrides
                                     :runtime-overrides runtime-overrides
                                     :plugin-defaults plugin-defaults
                                     :governance governance
                                     :approval-hook approval-hook
                                     :schema-domain schema-domain))))
         (to-composition
           (cond
             ((composition-p to-profile) to-profile)
             (t (resolve-composition manager (%resolve-profile-value-for-switch manager to-profile)
                                     :environment environment
                                     :environment-name environment-name
                                     :overrides overrides
                                     :runtime-overrides runtime-overrides
                                     :plugin-defaults plugin-defaults
                                     :governance governance
                                     :approval-hook approval-hook
                                     :schema-domain schema-domain)))))
    (list :from-composition from-composition
          :to-composition to-composition
          :diff (composition-diff from-composition to-composition))))

(defun %host-row-map-from-tree (tree)
  (let ((table (make-hash-table :test #'eq)))
    (dolist (row (bootstrap-plugin-tree-rows tree))
      (let ((plugin-id (or (getf row :plugin) (getf row :id))))
        (when plugin-id
          (setf (gethash plugin-id table) row))))
    table))

(defun %host-descriptor-for-plugin (manager plugin-id profile-id)
  (let* ((catalog (composition-manager-catalog manager))
         (core-catalog (composition-manager-core-catalog manager)))
    (or (%composition-descriptor catalog core-catalog plugin-id profile-id)
        (error 'composition-missing-plugin
               :profile-id profile-id
               :plugin-id plugin-id
               :reason (format nil "Plugin ~S is not present in configured catalogs."
                               plugin-id)))))

(defun %ensure-host-descriptor-for-row (host manager row profile-id)
  (let* ((plugin-id (or (getf row :plugin) (getf row :id)))
         (host-catalog (bootstrap-host-catalog host))
         (existing (catalog-find-descriptor host-catalog plugin-id)))
    (or existing
        (let ((descriptor (%host-descriptor-for-plugin
                           manager plugin-id profile-id)))
          (catalog-register-descriptor host-catalog descriptor)
          descriptor))))

(defun %validate-row-descriptor-on-host (host manager row tree profile-id)
  (let* ((plugin-id (or (getf row :plugin) (getf row :id)))
         (row-id (or (getf row :id) plugin-id))
         (descriptor (%ensure-host-descriptor-for-row host manager row profile-id))
         (trusted-ids (%tree-trusted-plugin-ids tree))
         (binding (getf row :service-binding))
         (trusted-external-p (and (member plugin-id trusted-ids :test #'eq) t)))
    (%validate-descriptor-protected-services
     descriptor trusted-external-p
     :row-id row-id
     :binding-service-id (and binding (getf binding :service)))
    descriptor))

(defun %host-adopt-composition-slots (host manager composition plan lock)
  (setf (%bootstrap-host-composition-manager host) manager
        (%bootstrap-host-active-composition host) composition
        (%bootstrap-host-composition-plan host) plan
        (%bootstrap-host-composition-lock-manifest host) lock
        (%bootstrap-host-active-plugin-tree host)
        (copy-tree (composition-plugin-tree composition)))
  (let ((trusted (bootstrap-plugin-tree-trusted-plugins
                  (composition-plugin-tree composition))))
    (setf (slot-value host 'trusted-plugins) trusted))
  host)

(defun %record-profile-switch (host entry)
  (setf (%bootstrap-host-profile-switch-history host)
        (cons entry (%bootstrap-host-profile-switch-history host)))
  entry)

(defun %unload-composition-plugins-quietly (kernel plugin-ids)
  (dolist (plugin-id (reverse plugin-ids))
    (when (kernel-find-plugin kernel plugin-id)
      (handler-case (kernel-unload-plugin kernel plugin-id)
        (error () nil)))))

(defun %activate-fresh-host-composition (host manager composition &key (start t) plugin-tree)
  (when (kernel-running-p (bootstrap-host-kernel host))
    (return-from %activate-fresh-host-composition
      (%activate-started-host-composition host manager composition
                                          :start start :plugin-tree plugin-tree)))
  (let* ((plan (composition-plan composition))
         (tree (or plugin-tree (composition-plugin-tree composition)))
         (profile-id (composition-id composition))
         (rows (bootstrap-plugin-tree-active-rows tree))
         (kernel (bootstrap-host-kernel host))
         (old-tree (bootstrap-host-active-plugin-tree host))
         (old-state (bootstrap-host-state host))
         (old-kernel-state (kernel-state kernel))
         (old-loaded (%bootstrap-host-loaded-plugin-ids host))
         (old-running (kernel-running-p kernel)))
    (dolist (row rows)
      (%validate-row-descriptor-on-host host manager row tree profile-id))
    (%bootstrap-adopt-plugin-tree host tree)
    (handler-case
        (%bootstrap-activate-plugin-tree host :plugin-tree tree :start start)
      (error (condition)
        (when (eq (kernel-state kernel) :stopped)
          (setf (kernel-state kernel) :created))
        (%unload-composition-plugins-quietly
         kernel (composition-activation-order composition))
        (handler-case
            (progn
              (setf (kernel-state kernel) old-kernel-state
                    (bootstrap-host-state host) old-state
                    (%bootstrap-host-loaded-plugin-ids host) old-loaded)
              (%bootstrap-adopt-plugin-tree host old-tree))
          (error () nil))
        (when old-running
          (handler-case (kernel-start kernel) (error () nil)))
        (error condition)))
    (%host-adopt-composition-slots
     host manager composition plan (composition-lock-manifest composition))
    (when start
      (when (eq (composition-state composition) :prepared)
        (%composition-transition composition :activated
                                 :operation 'activate-composition)))
    (let ((new-state (if start :activated :prepared)))
      (%set-composition-plan-state plan new-state))
    (%record-profile-switch
     host
     (list :status (if start :activated :prepared)
           :from-profile nil
           :to-profile (composition-id composition)
           :shared '()
           :added (composition-activation-order composition)
           :removed '()
           :changed-shared '()
           :add-order (composition-activation-order composition)
           :remove-order '()
           :lock-digest (composition-lock-manifest-digest
                         (composition-lock-manifest composition))))
    composition))

(defun %host-current-active-plugin-ids (kernel)
  (mapcar #'plugin-id
          (remove-if-not (lambda (plugin)
                           (member (plugin-state plugin)
                                   '(:initialized :activated :deactivating)
                                   :test #'eq))
                         (kernel-plugins kernel))))

(defun %activate-started-host-composition (host manager composition &key (start t) plugin-tree)
  (let* ((plan (composition-plan composition))
         (tree (or plugin-tree (composition-plugin-tree composition)))
         (profile-id (composition-id composition))
         (kernel (bootstrap-host-kernel host))
         (rows (bootstrap-plugin-tree-active-rows tree))
         (row-map (make-hash-table :test #'eq))
         (catalog (bootstrap-host-catalog host))
         (loaded (%bootstrap-host-loaded-plugin-ids host))
         (new-ids '()))
    (dolist (row rows)
      (%validate-row-descriptor-on-host host manager row tree profile-id)
      (setf (gethash (or (getf row :plugin) (getf row :id)) row-map) row))
    (handler-case
        (dolist (plugin-id (composition-activation-order composition))
          (let ((row (gethash plugin-id row-map)))
            (unless (kernel-find-plugin kernel plugin-id)
              (let* ((trusted-ids (%tree-trusted-plugin-ids tree))
                     (trusted-external-p
                       (and (member plugin-id trusted-ids :test #'eq) t)))
                (catalog-load-plugin catalog plugin-id
                                     :kernel kernel
                                     :initargs (copy-tree (getf row :config))
                                     :trusted-p trusted-external-p)
                (push plugin-id new-ids)
                (unless (member plugin-id loaded :test #'eq)
                  (push plugin-id loaded))))
            (when start
              (let ((plugin (kernel-find-plugin kernel plugin-id)))
                (when (and plugin
                           (not (eq (plugin-state plugin) :activated)))
                  (kernel-start-plugin kernel plugin-id))))))
      (error (condition)
        (%unload-composition-plugins-quietly kernel new-ids)
        (setf (%bootstrap-host-loaded-plugin-ids host)
              (remove-if (lambda (id) (member id new-ids :test #'eq))
                         (%bootstrap-host-loaded-plugin-ids host)))
        (error condition)))
    (setf (%bootstrap-host-loaded-plugin-ids host) loaded)
    (%bootstrap-adopt-plugin-tree host tree)
    (%host-adopt-composition-slots
     host manager composition plan (composition-lock-manifest composition))
    (when start
      (setf (bootstrap-host-state host) :started))
    (when (and start (eq (composition-state composition) :prepared))
      (%composition-transition composition :activated
                               :operation 'activate-composition))
    (%set-composition-plan-state plan (if start :activated :prepared))
    composition))

(defun activate-composition (host-or-manager &rest arguments)
  "Validate, prepare, and activate COMPOSITION on HOST.

HOST-OR-MANAGER may be a BOOTSTRAP-HOST or COMPOSITION-MANAGER; :HOST selects
the host when a manager is supplied. Returns the activated COMPOSITION."
  (multiple-value-bind (positional options)
      (%parse-composition-operation-arguments
       arguments '(:host :start :environment :environment-name :overrides
                   :runtime-overrides :plugin-defaults :governance
                   :approval-hook :schema-domain :plugin-tree))
    (let ((composition-value (first positional))
          (host (getf options :host))
          (start (getf options :start t))
          (plugin-tree (getf options :plugin-tree)))
      (when (cdr positional)
        (error 'invalid-composition
               :reason "ACTIVATE-COMPOSITION accepts at most one composition argument."))
  (let* ((manager
           (cond
             ((composition-manager-p host-or-manager) host-or-manager)
             ((typep host-or-manager 'bootstrap-host)
              (or (%bootstrap-host-composition-manager host-or-manager)
                  (%composition-manager-for-host host-or-manager)))
             (t
              (error 'invalid-composition
                     :reason "ACTIVATE-COMPOSITION requires a bootstrap host or composition manager."))))
         (target-host
           (cond
             ((typep host-or-manager 'bootstrap-host) host-or-manager)
             (host host)
             (t (composition-manager-host manager))))
         (target-composition
           (cond
             ((composition-p composition-value) composition-value)
             ((null composition-value)
              (and target-host
                   (bootstrap-host-active-composition target-host)))
             (t
              (resolve-composition
               manager composition-value
               :environment (getf options :environment)
               :environment-name (getf options :environment-name)
               :overrides (getf options :overrides)
               :runtime-overrides (getf options :runtime-overrides)
               :plugin-defaults (getf options :plugin-defaults)
               :governance (getf options :governance)
               :approval-hook (getf options :approval-hook)
               :schema-domain (getf options :schema-domain))))))
    (unless target-host
      (error 'invalid-composition
             :reason "ACTIVATE-COMPOSITION requires a bootstrap host via :HOST or manager binding."))
    (unless target-composition
      (error 'invalid-composition
             :reason "ACTIVATE-COMPOSITION requires a target composition."))
    (validate-composition target-composition)
    (prepare-composition target-composition :validate nil)
    (let ((existing (bootstrap-host-active-composition target-host)))
      (cond
        ((and existing (not (eq existing target-composition)))
         (%switch-host-to-composition target-host manager target-composition
                                      :start start))
        ((and (eq (bootstrap-host-state target-host) :started)
              (kernel-running-p (bootstrap-host-kernel target-host)))
         (%activate-started-host-composition target-host manager target-composition
                                             :start start :plugin-tree plugin-tree))
        (t
         (%activate-fresh-host-composition target-host manager target-composition
                                           :start start :plugin-tree plugin-tree))))))))

(defun %unload-plugin-from-host (host plugin-id)
  (let* ((kernel (bootstrap-host-kernel host))
         (plugin (kernel-find-plugin kernel plugin-id)))
    (when plugin
      (kernel-unload-plugin kernel plugin-id))
    (setf (%bootstrap-host-loaded-plugin-ids host)
          (remove plugin-id (%bootstrap-host-loaded-plugin-ids host) :test #'eq))
    t))

(defun deactivate-composition (source &rest arguments)
  "Deactivate COMPOSITION on its bootstrap host, unloading its active plugins.

SOURCE may be a BOOTSTRAP-HOST or COMPOSITION-MANAGER. Returns the deactivated
COMPOSITION."
  (multiple-value-bind (positional options)
      (%parse-composition-operation-arguments arguments '(:host))
    (let ((composition (first positional))
          (host (getf options :host)))
      (when (cdr positional)
        (error 'invalid-composition
               :reason "DEACTIVATE-COMPOSITION accepts at most one composition argument."))
  (let* ((target-host
           (cond
             ((typep source 'bootstrap-host) source)
             ((composition-manager-p source) (or host (composition-manager-host source)))
             (t nil)))
         (manager
           (cond
             ((composition-manager-p source) source)
             ((typep source 'bootstrap-host)
              (or (%bootstrap-host-composition-manager source)
                  (%composition-manager-for-host source)))
             (t nil)))
         (target-composition
           (cond
             ((composition-p composition) composition)
             (target-host (bootstrap-host-active-composition target-host))
             (t nil))))
    (unless target-host
      (error 'invalid-composition
             :reason "DEACTIVATE-COMPOSITION requires a bootstrap host."))
    (unless target-composition
      (error 'invalid-composition
             :reason "DEACTIVATE-COMPOSITION requires an active composition."))
    (let ((kernel (bootstrap-host-kernel target-host)))
      (dolist (plugin-id (reverse (composition-activation-order target-composition)))
        (when (kernel-find-plugin kernel plugin-id)
          (kernel-unload-plugin kernel plugin-id))
        (setf (%bootstrap-host-loaded-plugin-ids target-host)
              (remove plugin-id
                      (%bootstrap-host-loaded-plugin-ids target-host)
                      :test #'eq))))
    (when (eq (composition-state target-composition) :activated)
      (%composition-transition target-composition :deactivated
                               :operation 'deactivate-composition)
      (when (composition-plan target-composition)
        (%set-composition-plan-state (composition-plan target-composition)
                                     :deactivated)))
    (setf (%bootstrap-host-active-composition target-host) nil
          (%bootstrap-host-composition-plan target-host) nil
          (%bootstrap-host-composition-lock-manifest target-host) nil)
    (when (eq (bootstrap-host-state target-host) :started)
      (setf (bootstrap-host-state target-host) :plugins-loaded))
    (%record-profile-switch
     target-host
     (list :status :deactivated
           :from-profile (composition-id target-composition)
           :to-profile nil
           :shared '() :added '() :removed (composition-activation-order target-composition)
           :changed-shared '() :add-order '() :remove-order
           (reverse (composition-activation-order target-composition))
           :lock-digest nil))
    (when manager
      (setf (composition-manager-host manager) target-host))
    target-composition))))

(defun %switch-host-to-composition (host manager composition
                                   &key force allow-active-executions-p (start t))
  (let* ((old-composition (bootstrap-host-active-composition host))
         (diff (composition-diff old-composition composition))
         (removed (getf diff :removed))
         (added (getf diff :added))
         (add-order (getf diff :add-order))
         (remove-order (getf diff :remove-order))
         (old-tree (composition-plugin-tree old-composition))
         (new-tree (composition-plugin-tree composition))
         (old-rows (%host-row-map-from-tree old-tree))
         (new-rows (%host-row-map-from-tree new-tree))
         (kernel (bootstrap-host-kernel host))
         (old-state (bootstrap-host-state host))
         (old-loaded (%bootstrap-host-loaded-plugin-ids host))
         (profile-id (composition-id composition)))
    (unless start
      (prepare-composition composition :validate nil)
      (return-from %switch-host-to-composition composition))
    (when (and removed (not allow-active-executions-p) (not force))
      (let ((active (%active-executions-for-plugins kernel removed))
            (protector (composition-manager-active-execution-protector manager)))
        (when protector
          (setf active
                (append active
                        (funcall protector
                                 (list :host host
                                       :kernel kernel
                                       :removed-plugins (copy-list removed)
                                       :old-composition old-composition
                                       :new-composition composition)))))
        (when active
          (error 'profile-switch-protected-execution
                 :profile-id profile-id
                 :from-profile (composition-id old-composition)
                 :to-profile profile-id
                 :plugin-ids (remove-duplicates
                              (mapcar (lambda (entry)
                                        (if (and (listp entry) (getf entry :plugin-id))
                                            (getf entry :plugin-id)
                                            entry))
                                      active)
                              :test #'eq)
                 :executions active
                 :reason
                 (format nil "Profile switch would terminate active executions for removed plugin(s) ~{~S~^, ~}."
                         (remove-duplicates
                          (mapcar (lambda (entry)
                                    (if (and (listp entry) (getf entry :plugin-id))
                                        (getf entry :plugin-id)
                                        entry))
                                  active)
                          :test #'eq))))))
    ;; Preflight all target descriptors and governance/protected validation.
    (dolist (row (bootstrap-plugin-tree-active-rows new-tree))
      (%validate-row-descriptor-on-host host manager row new-tree profile-id))
    (when (and (eq (composition-state composition) :resolved))
      (validate-composition composition))
    (prepare-composition composition :validate nil)
    (if (and (eq old-state :started)
             (kernel-running-p kernel))
        (let ((added-done '())
              (removed-done '()))
          (handler-case
              (progn
                (dolist (plugin-id remove-order)
                  (when (kernel-find-plugin kernel plugin-id)
                    (kernel-unload-plugin kernel plugin-id))
                  (setf (%bootstrap-host-loaded-plugin-ids host)
                        (remove plugin-id
                                (%bootstrap-host-loaded-plugin-ids host)
                                :test #'eq))
                  (push plugin-id removed-done))
                (let ((trusted-ids (%tree-trusted-plugin-ids new-tree)))
                  (dolist (plugin-id add-order)
                    (let* ((row (gethash plugin-id new-rows))
                           (trusted-external-p
                             (and (member plugin-id trusted-ids :test #'eq) t)))
                      (catalog-load-plugin
                       (bootstrap-host-catalog host) plugin-id
                       :kernel kernel
                       :initargs (copy-tree (getf row :config))
                       :trusted-p trusted-external-p)
                      (push plugin-id added-done)
                      (unless (member plugin-id
                                      (%bootstrap-host-loaded-plugin-ids host)
                                      :test #'eq)
                        (setf (%bootstrap-host-loaded-plugin-ids host)
                              (append (%bootstrap-host-loaded-plugin-ids host)
                                      (list plugin-id))))
                      (kernel-start-plugin kernel plugin-id))))
                (%host-adopt-composition-slots
                 host manager composition (composition-plan composition)
                 (composition-lock-manifest composition))
                (when (eq (composition-state old-composition) :activated)
                  (%composition-transition old-composition :deactivated
                                           :operation 'switch-profile))
                (when (eq (composition-state composition) :prepared)
                  (%composition-transition composition :activated
                                           :operation 'switch-profile))
                (%set-composition-plan-state
                 (composition-plan old-composition) :deactivated)
                (%set-composition-plan-state
                 (composition-plan composition) :activated)
                (%record-profile-switch
                 host
                 (list :status :switched
                       :from-profile (composition-id old-composition)
                       :to-profile (composition-id composition)
                       :shared (getf diff :shared)
                       :added added
                       :removed removed
                       :changed-shared (getf diff :changed-shared)
                       :add-order add-order
                       :remove-order remove-order
                       :lock-digest (composition-lock-manifest-digest
                                     (composition-lock-manifest composition))))
                composition)
            (error (condition)
              (let ((rollback-errors '()))
                ;; Unload added plugins in reverse addition order.
                (dolist (plugin-id (reverse added-done))
                  (handler-case
                      (progn
                        (when (kernel-find-plugin kernel plugin-id)
                          (kernel-unload-plugin kernel plugin-id))
                        (setf (%bootstrap-host-loaded-plugin-ids host)
                              (remove plugin-id
                                      (%bootstrap-host-loaded-plugin-ids host)
                                      :test #'eq)))
                    (error (rollback-condition)
                      (push (list :operation :unload-added
                                  :plugin-id plugin-id
                                  :condition rollback-condition)
                            rollback-errors))))
                ;; Reload/restart removed plugins in dependency-safe old order.
                (let ((trusted-ids (%tree-trusted-plugin-ids old-tree)))
                  (dolist (plugin-id (composition-activation-order old-composition))
                    (when (member plugin-id removed-done :test #'eq)
                      (handler-case
                          (let* ((row (gethash plugin-id old-rows))
                                 (trusted-external-p
                                   (and (member plugin-id trusted-ids :test #'eq) t)))
                            (catalog-load-plugin
                             (bootstrap-host-catalog host) plugin-id
                             :kernel kernel
                             :initargs (copy-tree (and row (getf row :config)))
                             :trusted-p trusted-external-p)
                            (unless (member plugin-id
                                            (%bootstrap-host-loaded-plugin-ids host)
                                            :test #'eq)
                              (setf (%bootstrap-host-loaded-plugin-ids host)
                                    (append (%bootstrap-host-loaded-plugin-ids host)
                                            (list plugin-id))))
                            (kernel-start-plugin kernel plugin-id))
                        (error (rollback-condition)
                          (push (list :operation :reload-removed
                                      :plugin-id plugin-id
                                      :condition rollback-condition)
                                rollback-errors))))))
                ;; Restore the previous composition and host metadata.
                (setf (%bootstrap-host-active-composition host) old-composition
                      (%bootstrap-host-composition-plan host)
                      (composition-plan old-composition)
                      (%bootstrap-host-composition-lock-manifest host)
                      (composition-lock-manifest old-composition)
                      (%bootstrap-host-loaded-plugin-ids host) old-loaded
                      (bootstrap-host-state host) old-state)
                (%bootstrap-adopt-plugin-tree host old-tree)
                (setf (slot-value host 'trusted-plugins)
                      (%tree-trusted-plugin-ids old-tree)
                      (%bootstrap-host-active-plugin-tree host)
                      (copy-tree old-tree))
                (handler-case
                    (when (and (eq old-state :started)
                               (not (kernel-running-p kernel)))
                      (kernel-start kernel))
                  (error (rollback-condition)
                    (push (list :operation :restart-kernel
                                :condition rollback-condition)
                          rollback-errors)))
                (%record-profile-switch
                 host
                 (list :status :failed
                       :from-profile (composition-id old-composition)
                       :to-profile (composition-id composition)
                       :condition condition
                       :rollback-errors (copy-list rollback-errors)
                       :shared (getf diff :shared)
                       :added added
                       :removed removed
                       :changed-shared (getf diff :changed-shared)
                       :add-order add-order
                       :remove-order remove-order))
                (if rollback-errors
                    (error 'profile-switch-rollback-error
                           :profile-id (composition-id composition)
                           :from-profile (composition-id old-composition)
                           :to-profile (composition-id composition)
                           :cause condition
                           :rollback-errors rollback-errors
                           :reason
                           (format nil "Profile switch failed (~A) and rollback encountered errors: ~{~A~^; ~}."
                                   condition
                                   (mapcar (lambda (entry)
                                             (format nil "~S ~S: ~A"
                                                     (getf entry :operation)
                                                     (getf entry :plugin-id)
                                                     (getf entry :condition)))
                                           rollback-errors)))
                    (error 'profile-switch-error
                           :profile-id (composition-id composition)
                           :from-profile (composition-id old-composition)
                           :to-profile (composition-id composition)
                           :cause condition
                           :rollback-errors nil
                           :reason
                           (format nil "Profile switch failed and was rolled back: ~A"
                                   condition)))))))
        (progn
          ;; Non-running host: deactivate old then activate fresh target.
          (deactivate-composition host old-composition)
          (%activate-fresh-host-composition host manager composition :start start)
          composition))))

(defun switch-profile (source profile-to-switch &key host environment
                                                environment-name overrides
                                                runtime-overrides plugin-defaults
                                                governance approval-hook
                                                schema-domain force
                                                allow-active-executions-p
                                                (start t) dry-run)
  "Switch SOURCE's active profile to PROFILE-TO-SWITCH.

SOURCE may be a BOOTSTRAP-HOST or COMPOSITION-MANAGER. Resolves and validates
the target composition, computes the shared/added/removed diff, protects active
executions of removed plugins, applies lifecycle operations in dependency-safe
order, and rolls back on failure. Returns the new activated COMPOSITION (or the
switch plan plist when :DRY-RUN is true)."
  (let* ((target-host
           (cond
             ((typep source 'bootstrap-host) source)
             ((composition-manager-p source)
              (or host (composition-manager-host source)))
             (t
              (error 'invalid-composition
                     :reason "SWITCH-PROFILE requires a bootstrap host or composition manager."))))
         (manager
           (cond
             ((composition-manager-p source) source)
             ((typep source 'bootstrap-host)
              (or (%bootstrap-host-composition-manager source)
                  (%composition-manager-for-host source)))
             (t nil)))
         (old-composition (and target-host
                               (bootstrap-host-active-composition target-host)))
         (target-composition
           (resolve-composition
            manager (%resolve-profile-value-for-switch manager profile-to-switch)
            :environment environment
            :environment-name environment-name
            :overrides overrides
            :runtime-overrides runtime-overrides
            :plugin-defaults plugin-defaults
            :governance governance
            :approval-hook approval-hook
            :schema-domain schema-domain)))
    (validate-composition target-composition)
    (prepare-composition target-composition :validate nil)
    (when dry-run
      (return-from switch-profile
        (if old-composition
            (list :from-composition old-composition
                  :to-composition target-composition
                  :diff (composition-diff old-composition target-composition))
            (list :from-composition nil
                  :to-composition target-composition
                  :diff nil))))
    (unless target-host
      (error 'invalid-composition
             :reason "SWITCH-PROFILE requires a bootstrap host via :HOST or manager binding."))
    (cond
      ((null old-composition)
       (activate-composition target-host target-composition
                             :start start))
      (t
       (%switch-host-to-composition target-host manager target-composition
                                    :force force
                                    :allow-active-executions-p
                                    allow-active-executions-p
                                    :start start)))))

(defun bootstrap-switch-profile (host profile-to-switch &rest arguments)
  "Switch HOST's active profile to PROFILE-TO-SWITCH using SWITCH-PROFILE."
  (apply #'switch-profile host profile-to-switch arguments))
