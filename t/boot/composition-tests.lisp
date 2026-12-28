(in-package #:ailh-tests)

(in-suite :ailh-composition)

(defun r4-recording-descriptor (id &key (version "1.0.0")
                                          (log nil) fail-on
                                          required-dependencies
                                          required-services
                                          provided-services
                                          kernel-min-version
                                          kernel-max-version)
  (ailh-kernel:make-plugin-descriptor
   :id id
   :system "ailh-services"
   :version version
   :kernel-min-version kernel-min-version
   :kernel-max-version kernel-max-version
   :required-dependencies required-dependencies
   :required-services required-services
   :provided-services provided-services
   :factory (lambda (&rest initargs)
              (declare (ignore initargs))
              (make-recording-plugin
               id :events log :fail-on fail-on
               :required-dependencies required-dependencies
               :required-services required-services))))

(defun r4-bare-descriptor (id &key (version "1.0.0")
                                    required-dependencies
                                    required-services
                                    provided-services)
  (ailh-kernel:make-plugin-descriptor
   :id id
   :system "ailh-services"
   :version version
   :required-dependencies required-dependencies
   :required-services required-services
   :provided-services provided-services
   :factory (lambda (&rest initargs)
              (declare (ignore initargs))
              (make-recording-plugin
               id :required-dependencies required-dependencies
               :required-services required-services))))

(defun r4-manager (&rest initargs
                   &key descriptors catalog
                        (core-catalog (ailh-boot:default-core-plugin-catalog))
                   &allow-other-keys)
  (let* ((actual-catalog
           (or catalog
               (ailh-kernel:make-plugin-catalog
                :descriptors (copy-list descriptors))))
         (manager
           (apply #'ailh-boot:make-composition-manager
                  :catalog actual-catalog
                  :core-catalog core-catalog
                  (loop for (key value) on initargs by #'cddr
                        unless (member key '(:descriptors :catalog :core-catalog))
                          append (list key value)))))
    manager))

(defun r4-host (manager)
  (test-make-bootstrap-host
   :composition-manager manager
   :catalog (ailh-boot:composition-manager-catalog manager)
   :core-catalog (ailh-boot:composition-manager-core-catalog manager)))

(test composition-bundles-resolve-recursively-with-constraints-and-digest
  (let* ((registry (ailh-boot:make-bundle-registry))
         (leaf (ailh-boot:make-bundle
                :id :r4/leaf :version "1.2.0"
                :plugins (list (list :id :r4/a :version ">= 1.0.0"
                                     :configuration '(:timeout 1 :nested (:a 1))))
                :configuration '(:shared-config 1 :leaf-only t)))
         (parent (ailh-boot:make-bundle
                  :id :r4/parent :version "2.0.0"
                  :bundles (list (list :id :r4/leaf :version ">= 1.0.0"))
                  :plugins (list :r4/b)
                  :configuration '(:shared-config 2)))
         (root (ailh-boot:make-bundle
                :id :r4/root :version "1.0.0"
                :bundles (list (list :id :r4/parent :version "^2.0.0")))))
    (ailh-boot:register-bundle registry leaf)
    (ailh-boot:register-bundle registry parent)
    (ailh-boot:register-bundle registry root)
    (signals ailh-boot:duplicate-bundle
      (ailh-boot:register-bundle registry leaf))
    (let* ((first (ailh-boot:resolve-bundle registry :r4/root))
           (second (ailh-boot:resolve-bundle registry :r4/root))
           (ids (mapcar (lambda (entry) (getf entry :id))
                        (getf first :resolved-bundles)))
           (refs (getf first :plugin-references))
           (layers (getf first :configuration-layers))
           (a-ref (find :r4/a refs
                        :key (lambda (ref) (getf ref :id)) :test #'eq)))
      (is (equal '(:r4/leaf :r4/parent :r4/root) (getf first :bundle-order)))
      (is (equal '(:r4/leaf :r4/parent :r4/root) ids))
      (is (equal (getf first :digest) (getf second :digest)))
      (is (string= (getf first :digest) (getf second :digest)))
      (is (equal '(:timeout 1 :nested (:a 1))
                 (getf a-ref :configuration)))
      (is (equal '(:r4/leaf :r4/parent)
                 (mapcar (lambda (layer) (getf layer :bundle-id)) layers)))
      (is (equal '(:shared-config 1 :leaf-only t)
                 (getf (first layers) :configuration)))
      (is (equal '(:shared-config 2) (getf (second layers) :configuration))))
    (let ((unknown (ailh-boot:make-bundle
                    :id :r4/unknown-root :bundles '(:r4/missing)))
          (incompatible (ailh-boot:make-bundle
                         :id :r4/incompatible-root
                         :bundles (list (list :id :r4/leaf :version ">= 9.0.0"))))
          (cycle-a (ailh-boot:make-bundle :id :r4/cycle-a :bundles '(:r4/cycle-b)))
          (cycle-b (ailh-boot:make-bundle :id :r4/cycle-b :bundles '(:r4/cycle-a))))
      (signals ailh-boot:unknown-bundle
        (ailh-boot:register-bundle registry unknown)
        (ailh-boot:resolve-bundle registry :r4/unknown-root))
      (signals ailh-boot:bundle-version-incompatible
        (ailh-boot:register-bundle registry incompatible)
        (ailh-boot:resolve-bundle registry :r4/incompatible-root))
      (ailh-boot:register-bundle registry cycle-a)
      (ailh-boot:register-bundle registry cycle-b)
      (signals ailh-boot:bundle-dependency-cycle
        (ailh-boot:resolve-bundle registry :r4/cycle-a)))))

(test composition-resolves-fixed-config-precedence-and-lock-manifest
  (let* ((descriptor (r4-bare-descriptor :r4/config-probe))
         (manager (r4-manager
                   :descriptors (list descriptor)
                   :plugin-defaults
                   '(:plugins ((:id :r4/config-probe
                                    :plugin :r4/config-probe
                                    :config (:timeout 1 :defaults-only t
                                             :nested (:a 1)))))
                   :bundles
                   (list (ailh-boot:make-bundle
                          :id :r4/config-bundle :version "1.0.0"
                          :plugins
                          (list (list :id :r4/config-probe
                                      :configuration '(:timeout 2 :nested (:b 2))))
                          :configuration '(:max-turns 7 :sandbox-mode :read-only
                                           :nested-config (:bundle 1))))
                   :environment '(:max-turns 15 :allow-network-p nil
                                  :nested-config (:environment 1))
                   :overrides '(:max-turns 20 :nested-config (:override 1)))))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile
      :id :r4/config-profile :version "1.0.0"
      :bundles '(:r4/config-bundle)
      :plugins (list (list :id :r4/config-probe
                           :plugin :r4/config-probe
                           :config '(:timeout 12 :nested (:profile 1))))
      :configuration '(:max-turns 12 :approval-policy :ask
                       :nested-config (:profile 1))))
    (let* ((composition (ailh-boot:resolve-composition manager :r4/config-profile))
           (effective (ailh-boot:composition-configuration composition))
           (layers (ailh-boot:composition-configuration-layers composition))
           (row (find :r4/config-probe
                      (getf (ailh-boot:composition-plugin-tree composition) :rows)
                      :key (lambda (entry) (getf entry :id)) :test #'eq)))
      (is (= 20 (getf effective :max-turns)))
      (is (eq :read-only (getf effective :sandbox-mode)))
      (is (eq :ask (getf effective :approval-policy)))
      (is (not (getf effective :allow-network-p)))
      (is (equal '(1 1 1)
                 (list (getf (getf effective :nested-config) :bundle)
                       (getf (getf effective :nested-config) :environment)
                       (getf (getf effective :nested-config) :override))))
      (is (equal '(:plugin-defaults :bundle-configuration :bundle-configuration
                   :profile-configuration :environment-configuration
                   :explicit-runtime-overrides)
                 (mapcar #'ailh-boot:composition-layer-kind layers)))
      (is (= 12 (getf (getf row :config) :timeout)))
      (is (getf (getf row :config) :defaults-only))
      (is (equal '(:a 1 :b 2 :profile 1)
                 (getf (getf row :config) :nested)))
      (let* ((manifest (ailh-boot:composition-lock-manifest composition))
             (plist (ailh-boot:composition-lock-manifest-to-plist manifest)))
        (is (typep manifest 'ailh-boot:composition-lock-manifest))
        (is (= 1 (getf plist :schema-version)))
        (is (string-equal "r4/config-profile"
                          (getf (getf plist :profile) :id)))
        (is (= 1 (length (getf plist :bundles))))
        (is (getf plist :digest))
        (is (string= (getf plist :digest)
                     (ailh-boot:composition-lock-manifest-digest manifest)))))))

(test composition-resolution-validates-dependencies-conflicts-and-versions
  (let* ((base (r4-bare-descriptor :r4/base :version "1.0.0"))
         (mid (r4-bare-descriptor :r4/mid :required-dependencies '(:r4/base)))
         (top (r4-bare-descriptor :r4/top :required-dependencies '(:r4/mid)))
         (dependent (r4-bare-descriptor :r4/dependent
                                        :required-dependencies '(:r4/missing)))
         (cycle-a (r4-bare-descriptor :r4/cycle-a
                                      :required-dependencies '(:r4/cycle-b)))
         (cycle-b (r4-bare-descriptor :r4/cycle-b
                                      :required-dependencies '(:r4/cycle-a)))
         (manager (r4-manager
                   :descriptors (list base mid top dependent cycle-a cycle-b))))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile
      :id :r4/deps :version "1.0.0"
      :plugins '(:r4/top)))
    (let* ((composition (ailh-boot:resolve-composition manager :r4/deps))
           (order (ailh-boot:composition-activation-order composition)))
      (is (equal '(:r4/base :r4/mid :r4/top) order))
      (is (= 3 (length (ailh-boot:composition-plugins composition)))))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/missing :plugins '(:r4/does-not-exist)))
    (signals ailh-boot:composition-missing-plugin
      (ailh-boot:resolve-composition manager :r4/missing))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/missing-dep :plugins '(:r4/dependent)))
    (signals ailh-boot:composition-missing-dependency
      (ailh-boot:resolve-composition manager :r4/missing-dep))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/cycle :plugins '(:r4/cycle-a)))
    (signals ailh-boot:composition-dependency-cycle
      (ailh-boot:resolve-composition manager :r4/cycle))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile
      :id :r4/version-mismatch :version "1.0.0"
      :plugins (list (list :id :r4/base :version ">= 2.0.0"))))
    (signals ailh-boot:composition-version-incompatible
      (ailh-boot:resolve-composition manager :r4/version-mismatch))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile
      :id :r4/conflict :version "1.0.0"
      :plugins (list (list :id :r4/base-a :plugin :r4/base :version "1.0.0")
                     (list :id :r4/base-b :plugin :r4/base :version "2.0.0"))))
    (signals ailh-boot:composition-conflict
      (ailh-boot:resolve-composition manager :r4/conflict))))

(test composition-governance-and-approval-control-resolve
  (let* ((descriptor (r4-bare-descriptor :r4/gov-probe))
         (denied (r4-bare-descriptor :r4/denied))
         (manager (r4-manager
                   :descriptors (list descriptor denied)
                   :governance
                   '(:allowed-environments (:production :staging)
                     :denied-plugins (:r4/denied)
                     :approved-plugin-versions
                     (:r4/gov-probe ">= 1.0.0")))))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/gov-ok :version "1.0.0"
                             :plugins '(:r4/gov-probe)))
    (let ((composition (ailh-boot:resolve-composition
                        manager :r4/gov-ok :environment-name :staging)))
      (is (getf (ailh-boot:composition-governance-report composition) :ok))
      (is (getf (ailh-boot:composition-lock-manifest-governance
                 (ailh-boot:composition-lock-manifest composition))
                :ok)))
    (signals ailh-boot:composition-governance-violation
      (ailh-boot:resolve-composition manager :r4/gov-ok
                                     :environment-name :development))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/gov-denied :plugins '(:r4/denied)))
    (signals ailh-boot:composition-governance-violation
      (ailh-boot:resolve-composition manager :r4/gov-denied
                                     :environment-name :staging))
    (let* ((m2 (r4-manager
                :descriptors (list descriptor)
                :governance '(:require-approval-p t)
                :approval-hook (lambda (context)
                                 (declare (ignore context))
                                 nil)))
           (m3 (r4-manager
                :descriptors (list descriptor)
                :governance '(:require-approval-p t)
                :approval-hook (lambda (context)
                                 (declare (ignore context))
                                 t))))
      (ailh-boot:register-profile
       m2 (ailh-boot:make-profile :id :r4/approval :plugins '(:r4/gov-probe)))
      (ailh-boot:register-profile
       m3 (ailh-boot:make-profile :id :r4/approval :plugins '(:r4/gov-probe)))
      (signals ailh-boot:composition-approval-denied
        (ailh-boot:resolve-composition m2 :r4/approval))
      (is (ailh-boot:composition-p
           (ailh-boot:resolve-composition m3 :r4/approval))))))

(test composition-activates-switches-deactivates-and-records-history
  (let* ((events (make-event-log))
         (a (r4-recording-descriptor :r4/a :log events))
         (b (r4-recording-descriptor :r4/b :log events))
         (c (r4-recording-descriptor :r4/c :log events))
         (manager (r4-manager :descriptors (list a b c)))
         (host (r4-host manager)))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/one :version "1.0.0"
                             :plugins '(:r4/a :r4/b)))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/two :version "1.0.0"
                             :plugins '(:r4/b :r4/c)))
    (let* ((composition (ailh-boot:activate-composition manager :r4/one :host host)))
      (is (eq :activated (ailh-boot:composition-state composition)))
      (is (eq :started (ailh-boot:bootstrap-host-state host)))
      (is (eq :running (kernel-state (ailh-boot:bootstrap-host-kernel host))))
      (is (eq composition (ailh-boot:bootstrap-host-active-composition host)))
      (is (equal '(:r4/a :r4/b)
                 (sort (mapcar #'plugin-id (kernel-plugins
                                            (ailh-boot:bootstrap-host-kernel host)))
                       #'string< :key (lambda (id) (symbol-name id)))))
      (let* ((two (ailh-boot:switch-profile manager :r4/two :host host))
             (history (ailh-boot:bootstrap-host-profile-switch-history host))
             (kernel (ailh-boot:bootstrap-host-kernel host))
             (stop-events (loop for event across events
                                when (eq (cdr event) :stop) collect (car event)))
             (start-events (loop for event across events
                                 when (eq (cdr event) :start) collect (car event))))
        (is (eq :activated (ailh-boot:composition-state two)))
        (is (eq :deactivated (ailh-boot:composition-state composition)))
        (is (eq two (ailh-boot:bootstrap-host-active-composition host)))
        (is (= 2 (length history)))
        (is (eq :switched (getf (car (last history)) :status)))
        (is (equal '(:r4/a) (getf (car (last history)) :removed)))
        (is (equal '(:r4/c) (getf (car (last history)) :added)))
        (is (equal '(:r4/b) (getf (car (last history)) :shared)))
        (is (member :r4/a stop-events))
        (is (not (member :r4/b stop-events)))
        (is (member :r4/c start-events))
        (is (equal '(:r4/b :r4/c)
                   (sort (mapcar #'plugin-id (kernel-plugins kernel))
                         #'string< :key (lambda (id) (symbol-name id)))))
        (ailh-boot:deactivate-composition host)
        (is (null (ailh-boot:bootstrap-host-active-composition host)))
        (is (null (kernel-plugins kernel)))
        (let ((again (ailh-boot:activate-composition manager :r4/one :host host)))
          (is (eq :activated (ailh-boot:composition-state again)))
          (is (eq :started (ailh-boot:bootstrap-host-state host)))
          (is (equal '(:r4/a :r4/b)
                     (sort (mapcar #'plugin-id (kernel-plugins kernel))
                           #'string< :key (lambda (id) (symbol-name id)))))))
      (ailh-boot:bootstrap-shutdown host))))

(test composition-switch-protects-active-executions-and-rolls-back
  (let* ((events (make-event-log))
         (a (r4-recording-descriptor :r4/a :log events))
         (b (r4-recording-descriptor :r4/b :log events))
         (fail (r4-recording-descriptor :r4/fail :log events :fail-on :start))
         (protector-active (list t))
         (manager (r4-manager
                   :descriptors (list a b fail)
                   :active-execution-protector
                   (lambda (context)
                     (when (and (first protector-active)
                                (member :r4/a (getf context :removed-plugins)
                                        :test #'eq))
                       (list (list :plugin-id :r4/a
                                   :execution-id :synthetic-execution))))))
         (host (r4-host manager)))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/one :plugins '(:r4/a :r4/b)))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/two :plugins '(:r4/b)))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/bad :plugins '(:r4/b :r4/fail)))
    (let* ((one (ailh-boot:activate-composition manager :r4/one :host host))
           (kernel (ailh-boot:bootstrap-host-kernel host)))
      (signals ailh-boot:profile-switch-protected-execution
        (ailh-boot:switch-profile manager :r4/two :host host))
      (is (eq one (ailh-boot:bootstrap-host-active-composition host)))
      (is (eq :activated (ailh-boot:composition-state one)))
      (is (equal '(:r4/a :r4/b)
                 (sort (mapcar #'plugin-id (kernel-plugins kernel))
                       #'string< :key (lambda (id) (symbol-name id)))))
      (setf (first protector-active) nil)
      (signals ailh-boot:profile-switch-error
        (ailh-boot:switch-profile manager :r4/bad :host host))
      (is (eq one (ailh-boot:bootstrap-host-active-composition host)))
      (is (eq :started (ailh-boot:bootstrap-host-state host)))
      (is (eq :running (kernel-state kernel)))
      (is (equal '(:r4/a :r4/b)
                 (sort (mapcar #'plugin-id (kernel-plugins kernel))
                       #'string< :key (lambda (id) (symbol-name id)))))
      (let ((history (ailh-boot:bootstrap-host-profile-switch-history host)))
        (is (= 2 (length history)))
        (is (eq :failed (getf (car (last history)) :status)))
        (is (eq :r4/one (getf (car (last history)) :from-profile)))
        (is (eq :r4/bad (getf (car (last history)) :to-profile))))
      (let ((two (ailh-boot:switch-profile
                  manager :r4/two :host host
                  :allow-active-executions-p t)))
        (is (eq two (ailh-boot:bootstrap-host-active-composition host)))
        (is (eq :deactivated (ailh-boot:composition-state one))))
      (ailh-boot:bootstrap-shutdown host))))

(test composition-switch-protects-live-fiber-executions
  (let* ((events (make-event-log))
         (a (r4-recording-descriptor :r4/a :log events))
         (b (r4-recording-descriptor :r4/b :log events))
         (manager (r4-manager :descriptors (list a b)))
         (host (r4-host manager))
         (released nil))
    (ailh-boot:register-profile
     manager (ailh-boot:make-profile :id :r4/live-one :plugins '(:r4/a)))
    (ailh-boot:register-profile
     manager (ailh-boot:make-profile :id :r4/live-two :plugins '(:r4/b)))
    (ailh-boot:activate-composition manager :r4/live-one :host host)
    (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
           (fiber (ailh-kernel:make-fiber
                   :name "r4/live-fiber"
                   :context (ailh-kernel:make-context :plugin-id :r4/a)
                   :supervisor (ailh-kernel:kernel-fiber-supervisor kernel)
                   :function (lambda ()
                               (loop until released do (sleep 0.01))))))
      (ailh-kernel:fiber-start fiber)
      (unwind-protect
           (signals ailh-boot:profile-switch-protected-execution
             (ailh-boot:switch-profile manager :r4/live-two :host host))
        (setf released t)
        (ailh-kernel:fiber-join fiber :timeout 5))
      (is (eq :r4/live-one
              (ailh-boot:composition-id
               (ailh-boot:bootstrap-host-active-composition host))))
      (ailh-boot:bootstrap-shutdown host))))

(test composition-profile-inheritance-macros-and-lock-file-roundtrip
  (m24-with-temp-dir (directory)
    (let* ((descriptor (r4-bare-descriptor :r4/probe))
           (manager (r4-manager :descriptors (list descriptor))))
      (ailh-boot:define-bundle manager :r4/inherit-bundle
        :version "1.0.0"
        :plugins '(:r4/probe)
        :configuration '(:max-turns 5 :sandbox-mode :read-only))
      (ailh-boot:define-profile manager :r4/parent-profile
        :version "1.0.0"
        :bundles '(:r4/inherit-bundle)
        :configuration '(:max-turns 6 :approval-policy :ask))
      (ailh-boot:define-profile manager :r4/child-profile
        :version "1.0.0"
        :extends '(:r4/parent-profile)
        :configuration '(:max-turns 8))
      (let* ((composition
               (ailh-boot:resolve-composition
                manager :r4/child-profile
                :overrides '(:max-turns 9)))
             (effective (ailh-boot:composition-configuration composition))
             (path (merge-pathnames "composition-lock.sexp" directory)))
        (is (= 9 (getf effective :max-turns)))
        (is (eq :read-only (getf effective :sandbox-mode)))
        (is (eq :ask (getf effective :approval-policy)))
        (is (equal '(:r4/probe)
                   (mapcar (lambda (entry) (getf entry :id))
                           (ailh-boot:composition-plugins composition))))
        (let* ((manifest (ailh-boot:composition-lock-manifest composition))
               (written (ailh-boot:write-composition-lock-manifest manifest path))
               (read-back (ailh-boot:read-composition-lock-manifest written)))
          (is (string= (ailh-boot:composition-lock-manifest-digest manifest)
                       (ailh-boot:composition-lock-manifest-digest read-back)))
          (is (equal (ailh-boot:composition-lock-manifest-to-plist manifest)
                     (ailh-boot:composition-lock-manifest-to-plist read-back)))))
      (ailh-boot:define-profile manager :r4/version-parent
        :version "1.0.0"
        :configuration '(:max-turns 3))
      (ailh-boot:define-profile manager :r4/version-child
        :version "1.0.0"
        :extends '((:id :r4/version-parent :version ">= 2.0.0")))
      (signals ailh-boot:composition-version-incompatible
        (ailh-boot:resolve-composition manager :r4/version-child))
      (ailh-boot:define-profile manager :r4/cycle-parent
        :extends '(:r4/cycle-child))
      (ailh-boot:define-profile manager :r4/cycle-child
        :extends '(:r4/cycle-parent))
      (signals ailh-boot:profile-dependency-cycle
        (ailh-boot:resolve-composition manager :r4/cycle-parent)))))

(test composition-legacy-profile-compose-supports-new-precedence-layers
  (let* ((resolved (test-compose-bootstrap-profile
                    :composition :headless
                    :plugin-defaults '(:max-turns 4)
                    :environment '(:max-turns 9 :sandbox-mode :read-only)
                    :overrides '(:max-turns 11 :approval-policy :never)
                    :schema-domain :profile))
         (effective (test-bootstrap-profile-effective resolved))
         (names (mapcar #'ailh-config:config-layer-name
                        (test-bootstrap-profile-layers resolved))))
    (is (= 11 (getf effective :max-turns)))
    (is (eq :read-only (getf effective :sandbox-mode)))
    (is (eq :never (getf effective :approval-policy)))
    (is (equal '(:plugin-defaults :profile-configuration
                 :environment-configuration :explicit-runtime-overrides)
               names))))

(test composition-management-and-runtime-consume-resolutions
  (let* ((profile (load-profile (list :id "r4/composition")
                                :composition :headless))
         (manager (make-headless-composition-manager))
         (composition
           (resolve-profile profile
                            :manager manager
                            :plugin-defaults '(:max-turns 4)
                            :environment '(:sandbox-mode :read-only)
                            :overrides '(:allow-network-p t)))
         (effective (ailh-boot:composition-configuration composition))
         (runtime-config
           (ailh-services:runtime-config-from-composition
            effective :id "r4-composition" :source "composition")))
    (is (ailh-boot:composition-p composition))
    (is (eq :read-only (getf effective :sandbox-mode)))
    (is (eq t (getf effective :allow-network-p)))
    (is (typep runtime-config 'ailh-services:runtime-configuration))
    (is (eq :read-only (ailh-services:runtime-config-sandbox-mode runtime-config)))
    (is (eq t (ailh-services:runtime-config-allow-network-p runtime-config)))))

(test composition-governance-config-permissions-bundles-and-approval-fail-closed
  (let* ((descriptor (r4-bare-descriptor :r4/gov-config-probe))
         (manager (r4-manager
                   :descriptors (list descriptor)
                   :governance
                   '(:plugin-config-permissions
                     (:r4/gov-config-probe (:timeout))
                     :bundle-allowlist (:r4/allowed-bundle)
                     :require-activation-approval t))))
    (ailh-boot:register-bundle
     manager
     (ailh-boot:make-bundle :id :r4/allowed-bundle :version "1.0.0"
                            :plugins '(:r4/gov-config-probe)))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/gov-config-ok
                             :bundles '(:r4/allowed-bundle)
                             :plugins '((:id :r4/gov-config-probe
                                             :plugin :r4/gov-config-probe
                                             :config (:timeout 3)))))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/gov-config-denied
                             :bundles '(:r4/allowed-bundle)
                             :plugins '((:id :r4/gov-config-probe
                                             :plugin :r4/gov-config-probe
                                             :config (:timeout 3 :secret 1)))))
    (signals ailh-boot:composition-approval-denied
      (ailh-boot:resolve-composition manager :r4/gov-config-ok))
    (let ((allowed (r4-manager
                    :descriptors (list descriptor)
                    :governance
                    '(:plugin-config-permissions
                      (:r4/gov-config-probe (:timeout))
                      :bundle-allowlist (:r4/allowed-bundle))
                    :approval-hook (lambda (context)
                                     (declare (ignore context))
                                     t))))
      (ailh-boot:register-bundle
       allowed
       (ailh-boot:make-bundle :id :r4/allowed-bundle :version "1.0.0"
                              :plugins '(:r4/gov-config-probe)))
      (ailh-boot:register-profile
       allowed
       (ailh-boot:make-profile :id :r4/gov-config-ok
                               :bundles '(:r4/allowed-bundle)
                               :plugins '((:id :r4/gov-config-probe
                                               :plugin :r4/gov-config-probe
                                               :config (:timeout 3)))))
      (ailh-boot:register-profile
       allowed
       (ailh-boot:make-profile :id :r4/gov-config-denied
                               :bundles '(:r4/allowed-bundle)
                               :plugins '((:id :r4/gov-config-probe
                                               :plugin :r4/gov-config-probe
                                               :config (:timeout 3 :secret 1)))))
      (is (ailh-boot:composition-p
           (ailh-boot:resolve-composition allowed :r4/gov-config-ok)))
      (signals ailh-boot:composition-governance-violation
        (ailh-boot:resolve-composition allowed :r4/gov-config-denied))
      (ailh-boot:register-bundle
       allowed
       (ailh-boot:make-bundle :id :r4/other-bundle :version "1.0.0"
                              :plugins '(:r4/gov-config-probe)))
      (ailh-boot:register-profile
       allowed
       (ailh-boot:make-profile :id :r4/gov-other-bundle
                               :bundles '(:r4/other-bundle)))
      (signals ailh-boot:composition-governance-violation
        (ailh-boot:resolve-composition allowed :r4/gov-other-bundle)))))

(test composition-fresh-activation-failure-cleans-up-loaded-plugins
  (let* ((events (make-event-log))
         (a (r4-recording-descriptor :r4/a :log events))
         (b (r4-recording-descriptor :r4/b :log events))
         (fail (r4-recording-descriptor :r4/fail :log events :fail-on :start))
         (manager (r4-manager :descriptors (list a b fail)))
         (host (r4-host manager)))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/activate-fail
                             :plugins '(:r4/b :r4/fail :r4/a)))
    (signals error
      (ailh-boot:activate-composition manager :r4/activate-fail :host host))
    (is (null (ailh-boot:bootstrap-host-active-composition host)))
    (is (null (kernel-plugins (ailh-boot:bootstrap-host-kernel host))))
    (is (eq :created (ailh-boot:bootstrap-host-state host)))
    (ailh-boot:bootstrap-shutdown host)))

(test composition-lifecycle-records-declared-through-deactivated-state-history
  (let* ((descriptor (r4-bare-descriptor :r4/state-probe))
         (manager (r4-manager :descriptors (list descriptor)))
         (host (r4-host manager)))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile :id :r4/lifecycle-state
                             :plugins '(:r4/state-probe)))
    (unwind-protect
         (let ((composition (ailh-boot:resolve-composition
                             manager :r4/lifecycle-state)))
           (is (eq :resolved (ailh-boot:composition-state composition)))
           (is (equal '(:declared :resolved)
                      (ailh-boot:composition-state-history composition)))
           (is (eq :resolved
                   (ailh-boot:composition-plan-state
                    (ailh-boot:composition-plan composition))))
           (is (equal '(:resolved)
                      (ailh-boot:composition-plan-state-history
                       (ailh-boot:composition-plan composition))))
           (ailh-boot:validate-composition composition)
           (is (eq :validated (ailh-boot:composition-state composition)))
           (is (equal '(:declared :resolved :validated)
                      (ailh-boot:composition-state-history composition)))
           (is (equal '(:resolved :validated)
                      (ailh-boot:composition-plan-state-history
                       (ailh-boot:composition-plan composition))))
           (ailh-boot:prepare-composition composition :validate nil)
           (is (eq :prepared (ailh-boot:composition-state composition)))
           (is (equal '(:declared :resolved :validated :prepared)
                      (ailh-boot:composition-state-history composition)))
           (is (equal '(:resolved :validated :prepared)
                      (ailh-boot:composition-plan-state-history
                       (ailh-boot:composition-plan composition))))
           (ailh-boot:activate-composition host composition)
           (is (eq :activated (ailh-boot:composition-state composition)))
           (is (equal '(:declared :resolved :validated :prepared :activated)
                      (ailh-boot:composition-state-history composition)))
           (is (equal '(:resolved :validated :prepared :activated)
                      (ailh-boot:composition-plan-state-history
                       (ailh-boot:composition-plan composition))))
           (is (eq composition
                   (ailh-boot:prepare-composition composition :validate nil)))
           (is (eq :activated
                   (ailh-boot:composition-plan-state
                    (ailh-boot:composition-plan composition))))
           (ailh-boot:deactivate-composition host composition)
           (is (eq :deactivated (ailh-boot:composition-state composition)))
           (is (equal '(:declared :resolved :validated :prepared :activated
                        :deactivated)
                      (ailh-boot:composition-state-history composition)))
           (is (equal '(:resolved :validated :prepared :activated :deactivated)
                      (ailh-boot:composition-plan-state-history
                       (ailh-boot:composition-plan composition)))))
      (ailh-boot:bootstrap-shutdown host))))

(test composition-disabled-placeholder-plugin-row-does-not-require-descriptor
  (let* ((manager (r4-manager
                   :descriptors
                   (list (r4-bare-descriptor :r4/active)))))
    (ailh-boot:register-profile
     manager
     (ailh-boot:make-profile
      :id :r4/disabled-placeholder
      :version "1.0.0"
      :plugins (list
                (list :id :third-party/placeholder
                      :plugin :third-party/missing
                      :disabled t
                      :config '(:placeholder t))
                (list :id :r4/active :plugin :r4/active))))
    (let* ((composition
             (ailh-boot:resolve-composition manager :r4/disabled-placeholder))
           (tree (ailh-boot:composition-plugin-tree composition))
           (row (ailh-boot:bootstrap-plugin-tree-find-row
                 tree :third-party/placeholder)))
      (is (equal '(:r4/active)
                 (ailh-boot:composition-activation-order composition)))
      (is (not (null row)))
      (is (getf row :disabled))
      (is (not (getf row :active-p)))
      (is (equal '(:placeholder t) (getf row :config)))
      (is (null (ailh-boot:bootstrap-plugin-tree-find-row
                 tree :third-party/missing))))))
