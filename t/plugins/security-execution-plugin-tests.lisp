(in-package #:ailh-tests)

(in-suite :ailh-security-execution-plugins)

(defun ap402-build-host (directory profile &optional patches)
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

(defun ap402-write-profile (directory name bundles)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file path
                    (format nil "(:id ~S :plugin-bundles ~S)~%"
                            name bundles))
    path))

(defun ap402-write-form (directory name text)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file path text)
    path))

(defun ap402-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defun ap402-assert-clean-services (kernel context)
  (let ((services (ailh-kernel:kernel-service-registry kernel)))
    (dolist (id '(:security-manager :security-policy :policy-service :policy
                  :capability-service :capability-token
                  :approval-service :approval :audit-service :security-audit
                  :execution-service :execution-usage-ledger
                  :execution-backend-local-process :execution-backend-terminal
                  :execution-backend-browser :execution-backend-computer
                  :execution-backend-worktree :execution))
      (is (null (ailh-kernel:service-registry-find services id))
          "service ~S must be unregistered after shutdown" id))
    (dolist (key (list ailh-security:+security-manager-context-key+
                       ailh-execution-core:+execution-service-context-key+
                       ailh-execution-core:+execution-usage-ledger-context-key+))
      (is (not (context-has-p context key))
          "context key ~S must be removed after shutdown" key))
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
    (is (= 44 (length descriptor-ids)))
    (dolist (id '(:core/security-manager :core/execution-usage-ledger
                  :core/execution-service :core/execution
                  :provider/execution-local-process
                  :provider/execution-terminal
                  :provider/execution-browser
                  :provider/execution-computer
                  :provider/execution-worktree))
      (is (member id descriptor-ids :test #'eq)))
    (is (= 29 (length (getf base :plugin-ids))))
    (is (= 11 (length (getf tools :plugin-ids))))
    (is (= 9 (length (getf execution :plugin-ids))))
    (dolist (bundle (list base tools execution))
      (dolist (id '(:core/security-manager :core/execution-usage-ledger
                    :core/execution-service :provider/execution-local-process
                    :provider/execution-terminal
                    :provider/execution-browser
                    :provider/execution-computer
                    :provider/execution-worktree))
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
                 (:id :security-audit :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts security)))
    (dolist (permission '(:security :policy :approval))
      (is (member permission
                  (ailh-kernel:plugin-descriptor-permissions security)
                  :test #'eq)))
    (is (string= "ailh-execution-core"
                 (ailh-kernel:plugin-descriptor-system execution-service)))
    (is (equal '((:id :security-manager :contract-version "1.0")
                 (:id :execution-usage-ledger :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-service-injections
                execution-service)))
    (is (equal '((:id :execution-usage-ledger :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts ledger)))
    (is (string= "ailh-execution-adapters"
                 (ailh-kernel:plugin-descriptor-system advanced)))
    (is (equal '((:id :execution :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts advanced)))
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
                            :execution-service :execution-usage-ledger
                            :execution-backend-local-process
                            :execution-backend-terminal
                            :execution-backend-browser
                            :execution-backend-computer
                            :execution-backend-worktree))
      (is (ailh-boot:protected-service-p contract)
          "contract ~S must be protected" contract))
    (is (= 23 (length (ailh-boot:protected-service-contracts))))
    (signals invalid-plugin-config-value
      (ailh-security:make-security-core-plugin :approval-policy :bogus))
    (signals invalid-plugin-config-value
      (ailh-execution-core:make-execution-service-core-plugin
       :approval-timeout -1))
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
    (let* ((profile (ap402-write-profile directory "ap402-base.sexp" '(:core-base)))
           (host nil))
      (unwind-protect
           (let* ((fixture (ap402-build-host directory profile))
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
                       (context-get
                        context
                        ailh-security:+security-manager-context-key+)))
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
                       (context-get
                        context
                        ailh-execution-core:+execution-service-context-key+)))
               (is (eq manager
                       (ailh-execution-core:execution-service-security-manager
                        execution-service)))
               (is (eq ledger
                       (ailh-execution-core:execution-service-usage-ledger
                        execution-service)))
               (is (eq ledger
                       (context-get
                        context
                        ailh-execution-core:+execution-usage-ledger-context-key+)))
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
                   :id :ap402-deny
                   :priority 100
                   :function
                   (lambda (manager request)
                     (declare (ignore manager))
                     (when (eq :blocked
                               (ailh-security:security-request-action request))
                       (ailh-security:make-policy-decision
                        :decision :deny
                        :reason "AP4-02 policy denial.")))))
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
                          manager :id "ap402-cap" :subject "agent"
                          :resource :unit :actions '(:execute))))
                   (is (eq capability
                           (ailh-security:find-capability manager "ap402-cap")))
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
                    manager capability :reason "AP4-02 test revocation")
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
                         :id :ap402-echo :name "AP4-02 echo"
                         :operations '(:ap402-echo)
                         :handler
                         (lambda (backend request)
                           (declare (ignore backend))
                           (incf calls)
                           (ailh-execution-core:make-execution-result
                            :execution-id
                            (ailh-execution-core:execution-request-id request)
                            :backend-id :ap402-echo
                            :status :completed
                            :value :ap402-ok
                            :resource-usage
                            '(:executions 1 :tokens 5 :wall-clock-time 0)))))
                      (principal
                        (ailh-security:make-security-principal :id "agent"))
                      (capability
                        (ailh-security:issue-capability
                         manager :id "ap402-exec-cap" :subject "agent"
                         :resource :unit :actions '(:execute)))
                      (revoked-capability
                        (ailh-security:issue-capability
                         manager :id "ap402-revoked-cap" :subject "agent"
                         :resource :unit :actions '(:execute))))
                 (ailh-security:revoke-capability
                  manager revoked-capability :reason "AP4-02 execution revocation")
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
                                 :operation :ap402-echo
                                 :backend-id :ap402-echo
                                 :profile
                                 (ailh-execution-core:make-default-execution-profile)
                                 :principal principal
                                 :capability-token capability
                                 :metadata (list :security-action :execute
                                                 :security-resource :unit)))))
                        (is (eq :ap402-ok
                                (ailh-execution-core:execution-result-value
                                 result)))
                        (is (= 1 calls))
                        (is (> (ailh-security:security-audit-service-count
                                audit-service)
                               before-audit))
                        (let ((usage
                                (ailh-execution-core:execution-usage-ledger-backend-usage
                                 ledger :ap402-echo)))
                          (is (= 1 (getf usage :executions)))
                          (is (= 5 (getf usage :tokens))))
                        ;; A revoked capability must fail closed before backend execution.
                        (signals ailh-security:capability-revoked
                          (ailh-execution-core:execute-with-service
                           execution-service
                           (ailh-execution-core:make-execution-request
                            :operation :ap402-echo
                            :backend-id :ap402-echo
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
                            :operation :ap402-echo
                            :backend-id :ap402-echo
                            :profile
                            (ailh-execution-core:make-default-execution-profile)
                            :principal principal
                            :capability-token "ap402-missing"
                            :metadata (list :security-action :execute
                                            :security-resource :unit))))
                        ;; Policy denial must fail closed before backend execution.
                        (ailh-security:register-policy
                         manager
                         (ailh-security:make-security-policy
                          :id :ap402-deny-exec
                          :priority 200
                          :function
                          (lambda (manager request)
                            (declare (ignore manager))
                            (when (eq :ap402-denied
                                      (ailh-security:security-request-action
                                       request))
                              (ailh-security:make-policy-decision
                               :decision :deny
                               :reason "AP4-02 execution denial.")))))
                        (signals ailh-execution-core:execution-security-denied
                          (ailh-execution-core:execute-with-service
                           execution-service
                           (ailh-execution-core:make-execution-request
                            :operation :ap402-echo
                            :backend-id :ap402-echo
                            :profile
                            (ailh-execution-core:make-default-execution-profile)
                            :principal principal
                            :metadata (list :security-action :ap402-denied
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
                                        :start-managers nil
                                        :config
                                        (make-runtime-config
                                         :id "ap402-runtime"
                                         :workspace-root (namestring directory)
                                         :workspace-directory
                                         (namestring directory)
                                         :bundles '()
                                         :disabled-bundles
                                         '(:builtin-tools
                                           :workspace-instructions
                                           :mcp :lsp :orchestration))))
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
                    execution-service :ap402-echo))))
             (ailh-boot:bootstrap-shutdown host)
             (setf host nil)
             (ap402-assert-clean-services
              (ailh-boot:bootstrap-host-kernel (getf fixture :host))
              context))
        (ap402-shutdown-host host)))))

(test execution-backend-provider-disable-and-fail-closed
  (m24-with-temp-dir (directory)
    (let* ((profile (ap402-write-profile
                     directory "ap402-execution.sexp" '(:core-execution)))
           (patch
             (ap402-write-form
              directory "ap402-disable-local.sexp"
              "(:plugins ((:id :provider/execution-local-process :plugin :provider/execution-local-process :disabled t)))"))
           (host nil))
      (unwind-protect
           (let* ((fixture (ap402-build-host directory profile (list patch)))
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
             (ap402-assert-clean-services
              (ailh-boot:bootstrap-host-kernel (getf fixture :host))
              context))
        (ap402-shutdown-host host)))))
