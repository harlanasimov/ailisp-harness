(in-package #:ailh-tests)

(in-suite :ailh-security-execution-plugins)

(defun security-build-host (directory profile &optional patches)
  (let* ((resolved
           (ailh-boot:compose-bootstrap-profile
            :profile-path profile
            :patches patches
            :base-directory directory
            :schema-domain :profile))
         (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
         (context (make-context))
         (sink (make-recording-diagnostics)))
    (context-set context +diagnostics-context-key+ sink)
    (list :resolved resolved
          :tree tree
          :context context
          :sink sink
          :host (ailh-boot:make-bootstrap-host
                 :context context
                 :profile-plugin-tree tree))))

(defun security-write-profile (directory name bundles)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file path
                    (format nil "(:id ~S :plugin-bundles ~S)~%"
                            name bundles))
    path))

(defun security-write-form (directory name text)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file path text)
    path))

(defun security-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defun security-assert-clean-services (kernel context)
  (let ((services (ailh-kernel:kernel-service-registry kernel)))
    (dolist (id '(:security-manager :security-policy :policy-service :policy
                  :capability-service :capability-token
                  :approval-service :approval :audit-service :security-audit
                  :security-pipeline
                  :execution-service :execution-usage-ledger
                  :execution-backend-local-process :execution-backend-terminal
                  :execution-backend-browser :execution-backend-computer
                  :execution-backend-worktree :browser-adapter
                  :computer-use-adapter :execution))
      (is (null (ailh-kernel:service-registry-find services id))
          "service ~S must be unregistered after shutdown" id))
    (dolist (id '(:security-manager :security-pipeline :execution-service
                  :execution-usage-ledger))
      (is (not (context-service-present-p context id))
          "service ~S must not resolve after shutdown" id))
    ))

(test security-execution-plugin-catalog-config-and-protection
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog))
         (base (ailh-boot:core-plugin-bundle-assembly catalog
                                                      :bundles '(:core-base)))
         (tools (ailh-boot:core-plugin-bundle-assembly catalog
                                                       :bundles '(:core-tools)))
         (execution (ailh-boot:core-plugin-bundle-assembly
                     catalog :bundles '(:core-execution)))
         (security
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/security-manager))
         (ledger
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/execution-usage-ledger))
         (execution-service
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/execution-service))
         (advanced
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/execution))
         (local-process
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :provider/execution-local-process)))
    (is (= 48 (length descriptor-ids)))
    (dolist (id '(:core/security-manager :core/execution-usage-ledger
                  :core/execution-service :core/execution
                  :provider/execution-local-process
                  :provider/execution-terminal
                  :provider/execution-browser
                  :provider/execution-computer
                  :provider/execution-worktree
                  :provider/browser-adapter
                  :provider/computer-use-adapter))
      (is (member id descriptor-ids :test #'eq)))
    (is (= 33 (length (getf base :plugin-ids))))
    (is (= 13 (length (getf tools :plugin-ids))))
    (is (= 11 (length (getf execution :plugin-ids))))
    (dolist (bundle (list base tools execution))
      (dolist (id '(:core/security-manager :core/execution-usage-ledger
                    :core/execution-service :provider/execution-local-process
                    :provider/execution-terminal
                    :provider/execution-browser
                    :provider/execution-computer
                    :provider/execution-worktree))
        (is (member id (getf bundle :plugin-ids) :test #'eq))))
    (dolist (bundle (list base execution))
      (dolist (id '(:provider/browser-adapter :provider/computer-use-adapter))
        (is (member id (getf bundle :plugin-ids) :test #'eq))))
    (is (member :core/execution (getf execution :plugin-ids) :test #'eq))
    (is (string= "ailh-security"
                 (ailh-kernel:plugin-descriptor-system security)))
    (is (equal '((:id :security-manager :version "1.0")
                 (:id :security-policy :version "1.0")
                 (:id :policy-service :version "1.0")
                 (:id :policy :version "1.0")
                 (:id :capability-service :version "1.0")
                 (:id :capability-token :version "1.0")
                 (:id :approval-service :version "1.0")
                 (:id :approval :version "1.0")
                 (:id :audit-service :version "1.0")
                 (:id :security-audit :version "1.0")
                 (:id :security-pipeline :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts security)))
    (dolist (permission '(:security :policy :approval))
      (is (member permission
                  (ailh-kernel:plugin-descriptor-permissions security)
                  :test #'eq)))
    (is (string= "ailh-execution-core"
                 (ailh-kernel:plugin-descriptor-system execution-service)))
    (is (equal '((:id :security-manager :contract-version "1.0")
                 (:id :security-pipeline :contract-version "1.0")
                 (:id :execution-usage-ledger :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-service-injections
                execution-service)))
    (is (equal '((:id :execution-usage-ledger :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts ledger)))
    (is (string= "ailh-execution-adapters"
                 (ailh-kernel:plugin-descriptor-system advanced)))
    (is (equal '((:id :execution :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts advanced)))
    (is (equal '((:id :browser-adapter :contract-version "1.0")
                 (:id :computer-use-adapter :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-optional-service-injections
                advanced)))
    (is (equal '((:id :execution-service :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-service-injections
                local-process)))
    (is (equal '((:id :execution-backend-local-process :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts local-process)))
    (dolist (contract (list :security-manager :security-policy
                            :policy-service :policy
                            :capability-service :capability-token
                            :approval-service :approval
                            :audit-service :security-audit
                            :security-pipeline
                            :execution-service :execution-usage-ledger
                            :execution-backend-local-process
                            :execution-backend-terminal
                            :execution-backend-browser
                            :execution-backend-computer
                            :execution-backend-worktree
                            :browser-adapter :computer-use-adapter))
      (is (ailh-boot:protected-service-p contract)
          "contract ~S must be protected" contract))
    (is (= 26 (length (ailh-boot:protected-service-contracts))))
    (signals invalid-plugin-config-value
      (ailh-security:make-security-core-plugin :approval-policy :bogus))
    (signals invalid-plugin-config-value
      (ailh-execution-core:make-execution-service-core-plugin
       :approval-timeout -1))
    (signals ailh-security:invalid-security-approval-hook
      (ailh-security:make-security-core-plugin :approval-hook 42))
    (signals ailh-security:invalid-security-pipeline
      (ailh-security:make-security-core-plugin :governance-hooks :bogus))
    (signals ailh-security:invalid-security-approval-hook
      (ailh-execution-core:make-execution-service-core-plugin
       :approval-hook 42))
    (signals ailh-security:invalid-security-pipeline
      (ailh-execution-core:make-execution-service-core-plugin
       :governance-hooks :bogus))
    (signals ailh-execution-adapters:execution-error
      (ailh-execution-adapters:make-execution-core-plugin
       :browser-adapter 42))
    (signals ailh-execution-adapters:execution-error
      (ailh-execution-adapters:make-execution-core-plugin
       :computer-use-adapter 42))
    (signals ailh-execution-adapters:execution-error
      (ailh-execution-adapters:make-browser-adapter-provider-plugin
       :adapter 42))
    (signals ailh-execution-adapters:execution-error
      (ailh-execution-adapters:make-computer-use-adapter-provider-plugin
       :adapter 42))
    (let ((kernel (make-kernel))
          (plugin (ailh-security:make-security-core-plugin
                   :audit-max-records 0)))
      (kernel-register-plugin kernel plugin)
      (signals error (kernel-start kernel))))
  (m24-with-temp-dir (directory)
    (let* ((plugin-dir (merge-pathnames "evil/" directory))
           (manifest (merge-pathnames "plugin.sexp" plugin-dir)))
      (ensure-directories-exist plugin-dir)
      (m24-write-file
       manifest
       (format nil "(:id :evil/execution-backend :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :description \"untrusted backend\" :version \"1.0.0\" :runtime-min-version ~S :manifest-version 1 :service-contracts ((:id :execution-backend-local-process :version \"1.0\")) :permissions (:execution))~%"
               ailh-kernel:+ailisp-harness-version+))
      (let* ((catalog (ailh-kernel:make-plugin-catalog
                       :descriptors
                       (ailh-kernel:discover-plugin-descriptors directory)))
             (tree (list :schema-version 1
                         :plugin-bundles '()
                         :disabled-plugin-bundles '()
                         :trusted-plugins '()
                         :rows (list (list :id :evil-row
                                           :plugin :evil/execution-backend
                                           :config nil
                                           :disabled nil
                                           :replace nil
                                           :active-p t
                                           :bundles '()
                                           :sources '()
                                           :service-binding
                                           (list :service
                                                 :execution-backend-local-process
                                                 :contract-version "1.0"
                                                 :required t)))
                         :issues nil))
             (host (ailh-boot:make-bootstrap-host
                    :catalog catalog
                    :profile-plugin-tree tree)))
        (handler-case
            (progn
              (ailh-boot:bootstrap-activate-plugin-tree host)
              (fail "Expected untrusted protected execution backend provider to fail."))
          (ailh-boot:bootstrap-protected-service-error (condition)
            (is (eq :evil/execution-backend
                    (ailh-boot:bootstrap-protected-service-error-plugin-id
                     condition)))
            (is (eq :execution-backend-local-process
                    (ailh-boot:bootstrap-protected-service-error-service-id
                     condition)))
            (is (eq :execution
                    (ailh-boot:bootstrap-protected-service-error-category
                     condition)))
            (is (not (ailh-boot:bootstrap-protected-service-error-trusted-p
                      condition)))))
        (ignore-errors (ailh-boot:bootstrap-shutdown host))))))

(test security-execution-plugins-services-audit-capability-and-fail-closed
  (m24-with-temp-dir (directory)
    (let* ((profile (security-write-profile directory "security-base.sexp" '(:core-base)))
           (host nil))
      (unwind-protect
           (let* ((fixture (security-build-host directory profile))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (manager
                      (ailh-kernel:service-registry-resolve
                       services :security-manager))
                    (pipeline
                      (ailh-kernel:service-registry-resolve
                       services :approval-service))
                    (audit-service
                      (ailh-kernel:service-registry-resolve
                       services :security-audit))
                    (execution-service
                      (ailh-kernel:service-registry-resolve
                       services :execution-service))
                    (ledger
                      (ailh-kernel:service-registry-resolve
                       services :execution-usage-ledger))
                    (execution
                      (ailh-kernel:service-registry-resolve
                       services :execution)))
               (is (typep manager 'ailh-security:security-manager))
               (is (eq manager
                       (context-resolve-service context :security-manager)))
               (dolist (id '(:security-policy :policy-service :policy
                             :capability-service :capability-token))
                 (is (eq manager
                         (ailh-kernel:service-registry-resolve services id))))
               (is (typep pipeline 'ailh-security:security-decision-pipeline))
               (is (eq pipeline
                       (ailh-kernel:service-registry-resolve
                        services :approval)))
               (is (eq manager
                       (ailh-security:security-decision-pipeline-security-manager
                        pipeline)))
               (is (typep audit-service 'ailh-security:security-audit-service))
               (is (eq audit-service
                       (ailh-kernel:service-registry-resolve
                        services :audit-service)))
               (is (= 0 (ailh-security:security-audit-service-count
                         audit-service)))
               (is (typep execution-service 'ailh-execution-core:execution-service))
               (is (eq execution-service
                       (context-resolve-service context :execution-service)))
               (is (eq manager
                       (ailh-execution-core:execution-service-security-manager
                        execution-service)))
               (is (eq ledger
                       (ailh-execution-core:execution-service-usage-ledger
                        execution-service)))
               (is (eq ledger
                       (context-resolve-service context :execution-usage-ledger)))
               (is (typep execution 'ailh-execution-adapters:advanced-execution))
               (is (eq execution-service
                       (ailh-execution-adapters:advanced-execution-execution-service
                        execution)))
               (is (eq manager
                       (ailh-execution-adapters:advanced-execution-security-manager
                        execution)))
               (dolist (entry '((:execution-backend-local-process :local-process)
                                (:execution-backend-terminal :terminal)
                                (:execution-backend-browser :browser)
                                (:execution-backend-computer :computer)
                                (:execution-backend-worktree :worktree)))
                 (let ((backend
                         (ailh-kernel:service-registry-resolve
                          services (first entry))))
                   (is (typep backend 'ailh-execution-core:execution-backend))
                   (is (eq (second entry)
                           (ailh-execution-core:execution-backend-id backend)))
                   (is (eq backend
                           (ailh-execution-core:execution-service-find-backend
                            execution-service (second entry))))))
               (let ((principal
                       (ailh-security:make-security-principal :id "agent")))
                 (ailh-security:register-policy
                  manager
                  (ailh-security:make-security-policy
                   :id :security-deny
                   :priority 100
                   :function
                   (lambda (manager request)
                     (declare (ignore manager))
                     (when (eq :blocked
                               (ailh-security:security-request-action request))
                       (ailh-security:make-policy-decision
                        :decision :deny
                        :reason "Security policy denial.")))))
                 ;; Policy denial + correlated audit through the plugin pipeline.
                 (let ((result
                         (ailh-security:authorize-security-request
                          pipeline
                          (ailh-security:make-security-request
                           :principal principal :action :blocked
                           :resource :unit))))
                   (is (ailh-security:security-decision-result-denied-p result))
                   (is (>= (ailh-security:security-audit-service-count
                            audit-service)
                           1))
                   (let ((record
                           (car (last
                                 (ailh-security:security-audit-service-records
                                  audit-service)))))
                     (is (eq :denied (getf record :outcome)))))
                 ;; Approval defaults to fail-closed when no hook is configured.
                 (let ((result
                         (ailh-security:authorize-security-request
                          pipeline
                          (ailh-security:make-security-request
                           :principal principal :action :tool-call
                           :resource :unit :risk-level :high
                           :requires-approval-p t))))
                   (is (ailh-security:security-decision-result-denied-p result))
                   (is (ailh-security:security-decision-result-approval-resolved-p
                        result))
                   (is (search "no approval hook"
                               (or (ailh-security:security-decision-result-approval-reason
                                    result)
                                   ""))))
                 ;; Capability-token lifecycle and fail-closed validation.
                 (let ((capability
                         (ailh-security:issue-capability
                          manager :id "security-cap" :subject "agent"
                          :resource :unit :actions '(:execute))))
                   (is (eq capability
                           (ailh-security:find-capability manager "security-cap")))
                   (is (eq capability
                           (ailh-security:validate-capability
                            manager capability "agent" :unit :execute)))
                   (signals ailh-security:capability-denied
                     (ailh-security:validate-capability
                      manager capability "agent" :unit :other))
                   (let ((result
                           (ailh-security:authorize-security-request
                            pipeline
                            (ailh-security:make-security-request
                             :principal principal :action :execute
                             :resource :unit)
                            :capability-token capability)))
                     (is (ailh-security:security-decision-result-allowed-p result)))
                   (ailh-security:revoke-capability
                    manager capability :reason "Security test revocation")
                   (signals ailh-security:capability-revoked
                     (ailh-security:validate-capability
                      manager capability "agent" :unit :execute))
                   (signals ailh-security:capability-revoked
                     (ailh-security:authorize-security-request
                      pipeline
                      (ailh-security:make-security-request
                       :principal principal :action :execute
                       :resource :unit)
                      :capability-token capability))))
               ;; Execution service, usage ledger, and audit integration.
               (let* ((calls 0)
                      (backend
                        (ailh-execution-core:make-function-execution-backend
                         :id :security-echo :name "Security echo"
                         :operations '(:security-echo)
                         :handler
                         (lambda (backend request)
                           (declare (ignore backend))
                           (incf calls)
                           (ailh-execution-core:make-execution-result
                            :execution-id
                            (ailh-execution-core:execution-request-id request)
                            :backend-id :security-echo
                            :status :completed
                            :value :security-ok
                            :resource-usage
                            '(:executions 1 :tokens 5 :wall-clock-time 0)))))
                      (principal
                        (ailh-security:make-security-principal :id "agent"))
                      (capability
                        (ailh-security:issue-capability
                         manager :id "security-exec-cap" :subject "agent"
                         :resource :unit :actions '(:execute)))
                      (revoked-capability
                        (ailh-security:issue-capability
                         manager :id "security-revoked-cap" :subject "agent"
                         :resource :unit :actions '(:execute))))
                 (ailh-security:revoke-capability
                  manager revoked-capability :reason "Security execution revocation")
                 (ailh-execution-core:execution-service-register-backend
                  execution-service backend)
                 (unwind-protect
                      (let* ((before-audit
                               (ailh-security:security-audit-service-count
                                audit-service))
                             (result
                               (ailh-execution-core:execute-with-service
                                execution-service
                                (ailh-execution-core:make-execution-request
                                 :operation :security-echo
                                 :backend-id :security-echo
                                 :profile
                                 (ailh-execution-core:make-default-execution-profile)
                                 :principal principal
                                 :capability-token capability
                                 :metadata (list :security-action :execute
                                                 :security-resource :unit)))))
                        (is (eq :security-ok
                                (ailh-execution-core:execution-result-value
                                 result)))
                        (is (= 1 calls))
                        (is (> (ailh-security:security-audit-service-count
                                audit-service)
                               before-audit))
                        (let ((usage
                                (ailh-execution-core:execution-usage-ledger-backend-usage
                                 ledger :security-echo)))
                          (is (= 1 (getf usage :executions)))
                          (is (= 5 (getf usage :tokens))))
                        ;; A revoked capability must fail closed before backend execution.
                        (signals ailh-security:capability-revoked
                          (ailh-execution-core:execute-with-service
                           execution-service
                           (ailh-execution-core:make-execution-request
                            :operation :security-echo
                            :backend-id :security-echo
                            :profile
                            (ailh-execution-core:make-default-execution-profile)
                            :principal principal
                            :capability-token revoked-capability
                            :metadata (list :security-action :execute
                                            :security-resource :unit))))
                        ;; Unknown tokens fail closed too.
                        (signals ailh-security:capability-invalid
                          (ailh-execution-core:execute-with-service
                           execution-service
                           (ailh-execution-core:make-execution-request
                            :operation :security-echo
                            :backend-id :security-echo
                            :profile
                            (ailh-execution-core:make-default-execution-profile)
                            :principal principal
                            :capability-token "security-missing"
                            :metadata (list :security-action :execute
                                            :security-resource :unit))))
                        ;; Policy denial must fail closed before backend execution.
                        (ailh-security:register-policy
                         manager
                         (ailh-security:make-security-policy
                          :id :security-deny-exec
                          :priority 200
                          :function
                          (lambda (manager request)
                            (declare (ignore manager))
                            (when (eq :security-denied
                                      (ailh-security:security-request-action
                                       request))
                              (ailh-security:make-policy-decision
                               :decision :deny
                               :reason "Security execution denial.")))))
                        (signals ailh-execution-core:execution-security-denied
                          (ailh-execution-core:execute-with-service
                           execution-service
                           (ailh-execution-core:make-execution-request
                            :operation :security-echo
                            :backend-id :security-echo
                            :profile
                            (ailh-execution-core:make-default-execution-profile)
                            :principal principal
                            :metadata (list :security-action :security-denied
                                            :security-resource :unit))))
                        (is (= 1 calls))
                        ;; Runtime capability resolution uses plugin instances.
                        (let ((runtime nil))
                          (unwind-protect
                               (progn
                                 (setf runtime
                                       (make-runtime
                                        :context context
                                        :service-registry services
                                        :config
                                        (make-runtime-config
                                         :id "security-runtime"
                                         :workspace-root (namestring directory)
                                         :workspace-directory
                                         (namestring directory))))
                                 (is (eq manager
                                         (runtime-security-manager runtime)))
                                 (is (eq execution-service
                                         (runtime-execution-service runtime)))
                                 (is (eq execution
                                         (runtime-execution runtime))))
                            (when runtime
                              (handler-case (runtime-close runtime)
                                (error () nil)))))
                        ;; Stop/restart lifecycle restores provider health.
                        (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                               (plugin
                                 (ailh-kernel:kernel-find-plugin
                                  kernel :provider/execution-local-process)))
                          (is (eq :started (ailh-kernel:plugin-status plugin)))
                          (is (eq :healthy
                                  (ailh-kernel:plugin-health plugin context)))
                          (ailh-kernel:kernel-stop-plugin
                           kernel :provider/execution-local-process)
                          (is (eq :stopped
                                  (ailh-kernel:plugin-status plugin)))
                          (is (null
                               (ailh-execution-core:execution-service-find-backend
                                execution-service :local-process)))
                          (ailh-kernel:kernel-start-plugin
                           kernel :provider/execution-local-process)
                          (is (eq :started
                                  (ailh-kernel:plugin-status plugin)))
                          (is (eq :healthy
                                  (ailh-kernel:plugin-health plugin context)))
                          (is (not (null
                                    (ailh-execution-core:execution-service-find-backend
                                     execution-service :local-process))))))
                   (ailh-execution-core:execution-service-unregister-backend
                    execution-service :security-echo))))
             (ailh-boot:bootstrap-shutdown host)
             (setf host nil)
             (security-assert-clean-services
              (ailh-boot:bootstrap-host-kernel (getf fixture :host))
              context))
        (security-shutdown-host host)))))

(test execution-backend-provider-disable-and-fail-closed
  (m24-with-temp-dir (directory)
    (let* ((profile (security-write-profile
                     directory "security-execution.sexp" '(:core-execution)))
           (patch
             (security-write-form
              directory "security-disable-local.sexp"
              "(:plugins ((:id :provider/execution-local-process :plugin :provider/execution-local-process :disabled t)))"))
           (host nil))
      (unwind-protect
           (let* ((fixture (security-build-host directory profile (list patch)))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (is (not (member :provider/execution-local-process
                              (getf report :loaded-plugin-ids) :test #'eq)))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (execution-service
                      (ailh-kernel:service-registry-resolve
                       services :execution-service))
                    (ids
                      (mapcar
                       #'ailh-execution-core:execution-backend-id
                       (ailh-execution-core:execution-service-backends
                        execution-service))))
               (is (null (ailh-execution-core:execution-service-find-backend
                          execution-service :local-process)))
               (dolist (id '(:terminal :browser :computer :worktree))
                 (is (member id ids :test #'eq)))
               (signals ailh-execution-core:execution-backend-unavailable
                 (ailh-execution-core:select-execution-backend
                  execution-service
                  (ailh-execution-core:make-execution-request
                   :operation :process
                   :profile
                   (ailh-execution-core:make-default-execution-profile))))
               (is (null (ailh-kernel:service-registry-find
                          services :execution-backend-local-process))))
             (ailh-boot:bootstrap-shutdown host)
             (setf host nil)
             (security-assert-clean-services
              (ailh-boot:bootstrap-host-kernel (getf fixture :host))
              context))
        (security-shutdown-host host)))))


(test core-plugin-constructor-injected-hooks-and-adapters
  (m24-with-temp-dir (directory)
    (let* ((profile (security-write-profile
                     directory "injection.sexp" '(:core-base)))
           (host nil))
      (unwind-protect
           (let* ((fixture (security-build-host directory profile))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (let* ((execution (context-resolve-service context :execution))
                    (browser (context-resolve-service context :browser-adapter))
                    (computer
                      (context-resolve-service context :computer-use-adapter)))
               (is (typep browser
                          'ailh-execution-adapters:browser-adapter))
               (is (not (ailh-execution-adapters:browser-adapter-available-p
                         browser)))
               (is (typep computer
                          'ailh-execution-adapters:computer-use-adapter))
               (is (not (ailh-execution-adapters:computer-use-adapter-available-p
                         computer)))
               (is (eq browser
                       (ailh-execution-adapters:advanced-execution-browser-adapter
                        execution)))
               (is (eq computer
                       (ailh-execution-adapters:advanced-execution-computer-use-adapter
                        execution)))))
        (security-shutdown-host host))))
  ;; Explicit execution adapter injection and adapter provider plugins.
  (let* ((context (make-context))
         (kernel (make-kernel :context context)))
    (ailh-kernel:kernel-start kernel)
    (dolist (plugin
             (list
              (ailh-security:make-security-core-plugin
               :id :core/security-manager)
              (ailh-execution-core:make-execution-usage-ledger-core-plugin
               :id :core/execution-usage-ledger)
              (ailh-execution-core:make-execution-service-core-plugin
               :id :core/execution-service)))
      (ailh-kernel:kernel-register-plugin kernel plugin)
      (ailh-kernel:kernel-start-plugin kernel (plugin-id plugin)))
      (let* ((provider-browser
               (ailh-execution-adapters:make-function-browser-adapter
                :name :provider-browser))
             (provider-computer
               (ailh-execution-adapters:make-function-computer-use-adapter
                :name :provider-computer))
             (explicit-browser
               (ailh-execution-adapters:make-function-browser-adapter
                :name :explicit-browser))
             (explicit-computer
               (ailh-execution-adapters:make-function-computer-use-adapter
                :name :explicit-computer))
             (browser-provider
               (ailh-execution-adapters:make-browser-adapter-provider-plugin
                :id :test/browser-adapter-provider
                :adapter provider-browser))
             (computer-provider
               (ailh-execution-adapters:make-computer-use-adapter-provider-plugin
                :id :test/computer-use-adapter-provider
                :adapter provider-computer)))
        (ailh-kernel:kernel-register-plugin kernel browser-provider)
        (ailh-kernel:kernel-register-plugin kernel computer-provider)
        (ailh-kernel:kernel-start-plugin kernel :test/browser-adapter-provider)
        (ailh-kernel:kernel-start-plugin
         kernel :test/computer-use-adapter-provider)
        (is (eq provider-browser
                (context-resolve-service context :browser-adapter)))
        (is (eq provider-computer
                (context-resolve-service context :computer-use-adapter)))
        (is (eq :healthy (ailh-kernel:plugin-health browser-provider context)))
        (is (eq :healthy
                (ailh-kernel:plugin-health computer-provider context)))
        (ailh-kernel:kernel-register-plugin
         kernel
         (ailh-execution-adapters:make-execution-core-plugin
          :id :test/execution-adapters
          :browser-adapter explicit-browser
          :computer-use-adapter explicit-computer))
        (ailh-kernel:kernel-start-plugin kernel :test/execution-adapters)
        (let ((execution (context-resolve-service context :execution)))
          (is (eq explicit-browser
                  (ailh-execution-adapters:advanced-execution-browser-adapter
                   execution)))
          (is (eq explicit-computer
                  (ailh-execution-adapters:advanced-execution-computer-use-adapter
                   execution))))
        (ailh-kernel:kernel-stop-plugin kernel :test/execution-adapters)
        (ailh-kernel:kernel-stop-plugin kernel :test/browser-adapter-provider)
        (ailh-kernel:kernel-stop-plugin
         kernel :test/computer-use-adapter-provider))
    (ailh-kernel:kernel-stop kernel))
  ;; Security plugin injects approval and governance hooks.
  (let* ((context (make-context))
         (approval-hook
           (ailh-security:make-function-security-approval-hook
            (lambda (request) (declare (ignore request)) t)))
         (governance-hook
           (ailh-security:make-function-security-governance-hook
            :test-governance
            (lambda (info) (declare (ignore info)) t)))
         (kernel (make-kernel :context context)))
    (ailh-kernel:kernel-start kernel)
    (ailh-kernel:kernel-register-plugin
     kernel
     (ailh-security:make-security-core-plugin
      :id :test/security-hooks
      :approval-hook approval-hook
      :governance-hooks (list governance-hook)))
    (ailh-kernel:kernel-start-plugin kernel :test/security-hooks)
    (let ((pipeline (context-resolve-service context :approval))
          (pipeline-service (context-resolve-service context :security-pipeline)))
      (is (eq approval-hook
              (ailh-security:security-decision-pipeline-approval-hook pipeline)))
      (is (equal (list governance-hook)
                 (ailh-security:security-decision-pipeline-governance-hooks
                  pipeline)))
      (is (typep pipeline-service 'ailh-security:security-pipeline-service))
      (is (eq approval-hook
              (ailh-security:security-pipeline-service-approval-hook
               pipeline-service)))
      (is (equal (list governance-hook)
                 (ailh-security:security-pipeline-service-governance-hooks
                  pipeline-service))))
    (ailh-kernel:kernel-stop-plugin kernel :test/security-hooks)
    (ailh-kernel:kernel-stop kernel))
  ;; Execution service plugin injects approval and governance hooks.
  (let* ((context (make-context))
         (manager (ailh-security:make-security-manager))
         (ledger (ailh-execution-core:make-execution-usage-ledger))
         (approval-hook
           (ailh-security:make-function-security-approval-hook
            (lambda (request) (declare (ignore request)) t)))
         (governance-hook
           (ailh-security:make-function-security-governance-hook
            :test-execution-governance
            (lambda (info) (declare (ignore info)) t))))
    (dolist (entry (list (cons :security-manager manager)
                         (cons :security-pipeline
                               (ailh-security:make-security-pipeline-service
                                :security-manager manager))
                         (cons :execution-usage-ledger ledger)))
      (ailh-kernel:context-install-service context (car entry) (cdr entry)))
    (let ((kernel (make-kernel :context context)))
      (ailh-kernel:kernel-start kernel)
      (ailh-kernel:kernel-register-plugin
       kernel
       (ailh-execution-core:make-execution-service-core-plugin
        :id :test/execution-service-hooks
        :approval-hook approval-hook
        :governance-hooks (list governance-hook)))
      (ailh-kernel:kernel-start-plugin kernel :test/execution-service-hooks)
      (let ((service (context-resolve-service context :execution-service)))
        (is (eq approval-hook
                (ailh-execution-core:execution-service-approval-hook service)))
        (is (equal (list governance-hook)
                   (ailh-execution-core:execution-service-governance-hooks
                    service))))
      (ailh-kernel:kernel-stop-plugin kernel :test/execution-service-hooks)
      (ailh-kernel:kernel-stop kernel)))
  ;; Tool executor plugin injects tool approval and question hooks.
  (let* ((context (make-context))
         (manager (ailh-security:make-security-manager))
         (registry (ailh-tools:make-tool-registry))
         (execution-service
           (ailh-execution-core:make-execution-service
            :security-manager manager))
         (approval-hook
           (ailh-tools:make-function-approval-hook
            (lambda (request) (declare (ignore request)) t)))
         (question-hook
           (ailh-tools:make-function-question-hook
            (lambda (request) (declare (ignore request)) "answer"))))
    (dolist (entry (list (cons :tool-registry registry)
                         (cons :security-manager manager)
                         (cons :security-pipeline
                               (ailh-security:make-security-pipeline-service
                                :security-manager manager))
                         (cons :execution-service execution-service)))
      (ailh-kernel:context-install-service context (car entry) (cdr entry)))
    (let ((kernel (make-kernel :context context)))
      (ailh-kernel:kernel-start kernel)
      (ailh-kernel:kernel-register-plugin
       kernel
       (ailh-tools:make-tool-executor-core-plugin
        :id :test/tool-executor-hooks
        :approval-hook approval-hook
        :question-hook question-hook))
      (ailh-kernel:kernel-start-plugin kernel :test/tool-executor-hooks)
      (let ((executor (context-resolve-service context :tool-executor)))
        (is (eq approval-hook
                (ailh-tools:tool-executor-approval-hook executor)))
        (is (eq question-hook
                (ailh-tools:tool-executor-question-hook executor))))
      (ailh-kernel:kernel-stop-plugin kernel :test/tool-executor-hooks)
      (ailh-kernel:kernel-stop kernel))))

(test replacing-security-provider-rebuilds-dependent-core-consumers
  (let ((kernel (make-kernel)))
    (unwind-protect
         (progn
           (dolist (plugin
                    (list
                     (ailh-security:make-security-core-plugin
                      :id :core/security-manager)
                     (ailh-execution-core:make-execution-usage-ledger-core-plugin
                      :id :core/execution-usage-ledger)
                     (ailh-execution-core:make-execution-service-core-plugin
                      :id :core/execution-service)
                     (ailh-tools:make-tool-registry-core-plugin
                      :id :core/tool-registry)
                     (ailh-tools:make-tool-executor-core-plugin
                      :id :core/tool-executor)))
             (kernel-register-plugin kernel plugin))
           (kernel-start kernel)
           (let* ((context (kernel-context kernel))
                  (old-manager (context-resolve-service
                                context :security-manager))
                  (old-execution (context-resolve-service
                                  context :execution-service))
                  (old-executor (context-resolve-service
                                 context :tool-executor))
                  (new-manager
                    (make-security-manager
                     :name "replacement-security-manager"))
                  (replacement
                    (ailh-security:make-security-core-plugin
                     :id :core/security-manager
                     :manager new-manager)))
             (is (eq old-manager
                     (execution-service-security-manager old-execution)))
             (is (eq old-manager
                     (tool-executor-security-manager old-executor)))
             (is (eq old-execution
                     (tool-executor-execution-service old-executor)))
             (is (eq replacement
                     (kernel-replace-plugin kernel
                                            :core/security-manager
                                            replacement)))
             (let ((registered-manager
                     (context-resolve-service context :security-manager))
                   (registered-pipeline
                     (context-resolve-service context :security-pipeline))
                   (new-execution (context-resolve-service
                                   context :execution-service))
                   (new-executor (context-resolve-service
                                  context :tool-executor)))
               (is (eq new-manager registered-manager))
               (is (typep registered-pipeline
                          'ailh-security:security-pipeline-service))
               (is (eq new-manager
                       (ailh-security:security-pipeline-service-security-manager
                        registered-pipeline)))
               (is (not (eq old-execution new-execution)))
               (is (not (eq old-executor new-executor)))
               (is (execution-service-closed-p old-execution))
               (is (eq new-manager
                       (execution-service-security-manager new-execution)))
               (is (eq registered-pipeline
                       (ailh-execution-core:execution-service-security-pipeline
                        new-execution)))
               (is (eq new-manager
                       (tool-executor-security-manager new-executor)))
               (is (eq new-execution
                       (tool-executor-execution-service new-executor)))
               (is (eq :started
                       (plugin-status
                        (kernel-find-plugin kernel :core/execution-service))))
               (is (member (plugin-status
                            (kernel-find-plugin kernel :core/tool-executor))
                           '(:started :degraded))))))
      (ignore-errors (kernel-stop kernel)))))

(test security-pipeline-service-injects-defaults-and-resolves-from-context
  (let* ((event-bus (make-event-bus))
         (audit-service (ailh-security:make-security-audit-service))
         (approval-hook
           (ailh-security:make-function-security-approval-hook
            (lambda (request)
              (declare (ignore request))
              (values t "factory-approved"))))
         (governance-hook
           (ailh-security:make-function-security-governance-hook
            :factory-governance
            (lambda (info)
              (declare (ignore info))
              t)))
         (manager (make-security-manager :event-bus event-bus))
         (service
           (ailh-security:make-security-pipeline-service
            :security-manager manager
            :event-bus event-bus
            :audit-sink (ailh-security:security-audit-service-sink audit-service)
            :approval-hook approval-hook
            :approval-policy :ask
            :governance-hooks (list governance-hook)))
         (pipeline
           (ailh-security:security-pipeline-service-make-pipeline service)))
    (is (eq manager
            (ailh-security:security-decision-pipeline-security-manager pipeline)))
    (is (eq event-bus
            (ailh-security:security-pipeline-service-event-bus service)))
    (is (eq approval-hook
            (ailh-security:security-decision-pipeline-approval-hook pipeline)))
    (is (equal (list governance-hook)
               (ailh-security:security-decision-pipeline-governance-hooks
                pipeline)))
    (let* ((context (make-context))
           (result nil))
      (context-install-service context :security-manager manager)
      (context-install-service context :security-pipeline service)
      (let ((pipeline
              (ailh-security:security-decision-pipeline-for-context context)))
        (setf result
              (authorize-security-request
               pipeline
               (make-security-request
                :action :security-pipeline-factory-test
                :resource :factory
                :requires-approval-p t)
               :force-approval-p t)))
      (is (security-decision-result-allowed-p result))
      (is (string= "factory-approved"
                   (security-decision-result-approval-reason result)))
      (is (= 1 (length (security-decision-result-governance-results result))))
      (is (= 1 (ailh-security:security-audit-service-count audit-service))))
    (let* ((fallback-manager (make-security-manager :event-bus event-bus))
           (fallback-service
             (ailh-security:security-pipeline-service-for-manager
              fallback-manager)))
      (is (typep fallback-service 'ailh-security:security-pipeline-service))
      (is (eq fallback-service
              (ailh-security:security-pipeline-service-for-manager
               fallback-manager)))
      (is (eq event-bus
              (ailh-security:security-pipeline-service-event-bus
               fallback-service))))
    (signals security-manager-missing
      (ailh-security:make-security-pipeline-service))
    (signals ailh-security:invalid-security-pipeline
      (ailh-security:make-security-pipeline-service
       :security-manager manager :event-bus :not-a-bus))
    (let ((context (make-context)))
      (context-install-service context :security-manager manager)
      (context-install-service context :security-pipeline :not-a-service)
      (signals ailh-security:invalid-security-pipeline
        (ailh-security:security-pipeline-service-for-context
         context :security-manager manager)))))

(test security-pipeline-service-workflow-approval-event-chain
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (manager
           (make-security-manager
            :name "workflow-chain-manager"
            :policies
            (list
             (make-security-policy
              :id :workflow-chain-approval
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (when (eq :workflow-approval (security-request-action request))
                  (make-policy-decision
                   :decision :require-approval
                   :reason "workflow approval required"
                   :approval-required-p t)))))))
         (approval-chain-calls 0)
         (policy-chain-calls 0))
    (unwind-protect
         (progn
           (kernel-register-plugin
            kernel
            (ailh-security:make-security-core-plugin
             :id :test/security-workflow-chain
             :manager manager))
           (kernel-start kernel)
           (let ((audit-service
                   (context-resolve-service context :security-audit)))
             (is (typep (context-resolve-service context :security-pipeline)
                        'ailh-security:security-pipeline-service))
             (event-bus-register
              (kernel-event-bus kernel)
              +security-policy-event-type+
              (lambda (event-context next)
                (incf policy-chain-calls)
                (let ((request (event-context-value event-context)))
                  (is (typep request 'ailh-security:security-request))
                  (funcall next))))
             (event-bus-register
              (kernel-event-bus kernel)
              +security-approval-event-type+
              (lambda (event-context next)
                (incf approval-chain-calls)
                (is (typep (event-context-value event-context)
                           'security-approval-request))
                (let ((result (funcall next)))
                  (list :approved-p (getf result :approved-p)
                        :reason (format nil "workflow-chain:~A"
                                        (getf result :reason))
                        :timed-out-p (getf result :timed-out-p)))))
             (let* ((log (make-session-log))
                    (workflow
                      (make-workflow-version
                       :id :security-workflow-chain
                       :version "1.0.0"
                       :activities
                       (list (make-workflow-activity
                              :id :gate
                              :kind :approval
                              :approval-id :release))))
                    (result
                      (run-workflow-version
                       workflow
                       :event-log log
                       :run-id "workflow-chain-run"
                       :approval-hook
                       (lambda (info)
                         (declare (ignore info))
                         (values t "workflow-approved"))
                       :security-manager manager)))
               (is (eq :completed
                       (workflow-version-run-result-stop-reason result)))
               (is (string= "workflow-chain:workflow-approved"
                            (workflow-version-run-result-final-output
                             result)))
               (is (= 1 approval-chain-calls))
               (is (>= policy-chain-calls 1))
               (is (>= (ailh-security:security-audit-service-count audit-service)
                       1))
               (let ((record
                       (first (last
                               (ailh-security:security-audit-service-records
                                audit-service)))))
                 (is (eq :allowed (getf record :outcome)))
                 (is (string= "workflow-chain:workflow-approved"
                              (getf (getf record :approval) :reason)))))))
      (ignore-errors (kernel-stop kernel)))))

(test security-pipeline-service-execution-authorization-event-chain
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (manager
           (make-security-manager
            :name "execution-chain-manager"
            :policies
            (list
             (make-security-policy
              :id :execution-chain-approval
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (when (eq :execution-chain (security-request-action request))
                  (make-policy-decision
                   :decision :require-approval
                   :reason "execution approval required"
                   :approval-required-p t)))))))
         (approval-hook
           (ailh-security:make-function-security-approval-hook
            (lambda (request)
              (declare (ignore request))
              (values t "execution-approved"))))
         (approval-chain-calls 0))
    (unwind-protect
         (progn
           (kernel-register-plugin
            kernel
            (ailh-security:make-security-core-plugin
             :id :test/security-execution-chain
             :manager manager
             :approval-hook approval-hook))
           (kernel-register-plugin
            kernel
            (ailh-execution-core:make-execution-usage-ledger-core-plugin
             :id :test/execution-chain-ledger))
           (kernel-register-plugin
            kernel
            (ailh-execution-core:make-execution-service-core-plugin
             :id :test/execution-chain-service))
           (kernel-start kernel)
           (let* ((audit-service
                    (context-resolve-service context :security-audit))
                  (execution-service
                    (context-resolve-service context :execution-service))
                  (security-pipeline
                    (context-resolve-service context :security-pipeline))
                  (request
                    (make-execution-request
                     :operation :process
                     :context context
                     :metadata
                     (list :security-action :execution-chain
                           :security-resource :execution-chain
                           :security-context
                           (list :correlation-id
                                 "execution-chain-correlation")))))
             (is (eq security-pipeline
                     (ailh-execution-core:execution-service-security-pipeline
                      execution-service)))
             (event-bus-register
              (kernel-event-bus kernel)
              +security-approval-event-type+
              (lambda (event-context next)
                (incf approval-chain-calls)
                (is (typep (event-context-value event-context)
                           'security-approval-request))
                (let ((result (funcall next)))
                  (list :approved-p (getf result :approved-p)
                        :reason (format nil "execution-chain:~A"
                                        (getf result :reason))
                        :timed-out-p (getf result :timed-out-p)))))
             (multiple-value-bind (decision correlation security-result)
                 (ailh-execution-core:evaluate-execution-security
                  request :security-pipeline security-pipeline)
               (is (policy-decision-allowed-p decision))
               (is (string= "execution-chain-correlation" correlation))
               (is (security-decision-result-allowed-p security-result))
               (is (string= "execution-chain:execution-approved"
                            (security-decision-result-approval-reason
                             security-result)))
               (is (= 1 approval-chain-calls))
               (is (>= (ailh-security:security-audit-service-count
                        audit-service)
                       1)))))
      (ignore-errors (kernel-stop kernel)))))

(test security-pipeline-service-tool-boundary-event-chain
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (manager (make-security-manager :name "boundary-chain-manager"))
         (policy-chain-calls 0))
    (unwind-protect
         (progn
           (kernel-register-plugin
            kernel
            (ailh-security:make-security-core-plugin
             :id :test/security-boundary-chain
             :manager manager))
           (kernel-start kernel)
           (let ((audit-service
                   (context-resolve-service context :security-audit)))
             (event-bus-register
              (kernel-event-bus kernel)
              +security-policy-event-type+
              (lambda (event-context next)
                (incf policy-chain-calls)
                (let ((request (event-context-value event-context)))
                  (if (eq :boundary-chain
                          (security-request-action request))
                      (make-policy-decision
                       :decision :deny
                       :reason "blocked by boundary policy chain"
                       :matched-rules (list :boundary-chain))
                      (funcall next)))))
             (let* ((execution-context
                      (make-tool-execution-context :context context))
                    (condition
                      (handler-case
                          (progn
                            (ailh-tools:authorize-tool-operation
                             execution-context :boundary-chain "resource-1")
                            nil)
                        (security-policy-denied (caught) caught))))
               (is (not (null condition)))
               (is (string= "blocked by boundary policy chain"
                            (tool-permission-denied-reason condition)))
               (is (member :boundary-chain
                           (policy-decision-matched-rules
                            (security-policy-denied-decision condition))
                           :test #'equal))
               (is (= 1 policy-chain-calls))
               (is (= 1 (ailh-security:security-audit-service-count
                         audit-service)))
               (let ((record
                       (first (ailh-security:security-audit-service-records
                               audit-service))))
                 (is (eq :denied (getf record :outcome)))))))
      (ignore-errors (kernel-stop kernel)))))
