(in-package #:ailh-tests)

(in-suite :ailh-agent-plugins)

(defun ap405-write-profile (directory name workspace &key (bundles '(:core-base))
                                                       (plugins "()"))
  (let ((path (merge-pathnames name directory)))
    (m24-write-file
     path
     (format nil "(:id ~S :workspace-root ~S :workspace-directory ~S :plugin-bundles ~S :plugins ~A)~%"
             name (namestring workspace) (namestring workspace) bundles plugins))
    path))

(defun ap405-build-host (directory profile &key provider-responses
                                             (runtime-capability-registry t))
  (let* ((resolved
           (ailh-boot:compose-bootstrap-profile
            :profile-path profile
            :base-directory directory
            :schema-domain :profile))
         (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
         (context (make-context))
         (capability-registry
           (and runtime-capability-registry
                (ailh-runtime:make-runtime-capability-registry)))
         (sink (make-recording-diagnostics))
         (provider (and provider-responses
                        (make-fake-provider :id :fake
                                            :responses provider-responses))))
    (context-set context +diagnostics-context-key+ sink)
    (when provider
      (install-provider-registry
       context (make-provider-registry :providers (list provider))))
    (when capability-registry
      (ailh-runtime:install-runtime-capability-registry
       context capability-registry))
    (list :resolved resolved
          :tree tree
          :context context
          :registry capability-registry
          :sink sink
          :provider provider
          :host (ailh-boot:make-bootstrap-host
                 :context context
                 :profile-plugin-tree tree
                 :plugin-directories nil))))

(defun ap405-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defclass ap405-mock-runtime ()
  ((run-calls :initform '()
              :accessor ap405-mock-runtime-run-calls))
  (:documentation "Protocol-only runtime used to verify loop delegation."))

(defmethod agent-runtime-run ((runtime ap405-mock-runtime)
                              &key max-turns hooks cancellation-token
                                (initial-turn 1))
  (declare (ignore hooks cancellation-token))
  (push (list :max-turns max-turns :initial-turn initial-turn)
        (ap405-mock-runtime-run-calls runtime))
  :mock-protocol-result)

(defclass ap405-mock-agent-loop (ailh-agent:agent-loop)
  ((build-calls :initform '()
                :accessor ap405-mock-agent-loop-build-calls)
   (run-calls :initform '()
              :accessor ap405-mock-agent-loop-run-calls)
   (last-runtime :initform nil
                 :accessor ap405-mock-agent-loop-last-runtime))
  (:documentation "Alternate agent loop that returns a protocol-only runtime."))

(defmethod ailh-agent:agent-loop-build-runtime ((loop ap405-mock-agent-loop)
                                                &rest arguments)
  (push (copy-list arguments) (ap405-mock-agent-loop-build-calls loop))
  (let ((runtime (make-instance 'ap405-mock-runtime)))
    (setf (ap405-mock-agent-loop-last-runtime loop) runtime)
    runtime))

(defmethod ailh-agent:agent-loop-run ((loop ap405-mock-agent-loop) runtime
                                      &key max-turns hooks cancellation-token
                                        (initial-turn 1))
  (declare (ignore runtime hooks cancellation-token))
  (push (list :max-turns max-turns :initial-turn initial-turn)
        (ap405-mock-agent-loop-run-calls loop))
  (make-instance 'agent-run-result
                 :stop-reason :completed
                 :turns 1
                 :final-message (make-assistant-message "mock loop final")
                 :last-response :mock-response))

(test agent-core-plugin-catalog-config-and-validation
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog))
         (base (ailh-boot:core-plugin-bundle-assembly catalog
                                                      :bundles '(:core-base)))
         (agent-registry
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/agent-registry))
         (agent-loop
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/agent-loop))
         (agent-manager
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/agent-manager)))
    (is (= 44 (length descriptor-ids)))
    (dolist (id '(:core/agent-registry :core/agent-loop :core/agent-manager))
      (is (member id descriptor-ids :test #'eq)))
    (is (= 29 (length (getf base :plugin-ids))))
    (is (equal '(:core/model-gateway :core/agent-registry :core/agent-loop
                 :core/agent-manager)
               (last (getf base :plugin-ids) 4)))
    (is (string= "ailh-agent-lifecycle"
                 (ailh-kernel:plugin-descriptor-system agent-registry)))
    (is (string= "AILH-AGENT-LIFECYCLE:MAKE-AGENT-REGISTRY-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory agent-registry)))
    (is (equal '((:id :agent-registry :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts
                agent-registry)))
    (is (string= "ailh-agent"
                 (ailh-kernel:plugin-descriptor-system agent-loop)))
    (is (string= "AILH-AGENT:MAKE-AGENT-LOOP-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory agent-loop)))
    (is (equal '((:id :agent-loop :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts agent-loop)))
    (is (string= "ailh-agent-lifecycle"
                 (ailh-kernel:plugin-descriptor-system agent-manager)))
    (is (string= "AILH-AGENT-LIFECYCLE:MAKE-AGENT-MANAGER-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory agent-manager)))
    (is (equal '((:id :agent-registry :contract-version "1.0")
                 (:id :agent-loop :contract-version "1.0")
                 (:id :model-gateway :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-service-injections
                agent-manager)))
    (is (equal '((:id :agent-manager :version "1.0"))
               (ailh-kernel:plugin-descriptor-service-contracts
                agent-manager)))
    (is (typep (ailh-agent:make-agent-loop-core-plugin)
               'ailh-agent:agent-loop-core-plugin))
    (is (typep (ailh-agent-lifecycle:make-agent-registry-core-plugin)
               'ailh-agent-lifecycle:agent-registry-core-plugin))
    (is (typep (ailh-agent-lifecycle:make-agent-manager-core-plugin)
               'ailh-agent-lifecycle:agent-manager-core-plugin))
    (let ((loop-plugin (ailh-agent:make-agent-loop-core-plugin))
          (manager-plugin
            (ailh-agent-lifecycle:make-agent-manager-core-plugin)))
      (is (null (plugin-config-value loop-plugin :default-max-turns)))
      (is (string= "agent-lifecycle"
                   (plugin-config-value manager-plugin :runtime-id)))
      (is (eq t (plugin-config-value manager-plugin :persist-p))))
    (signals invalid-plugin-config-value
      (ailh-agent:make-agent-loop-core-plugin :default-max-turns 0))
    (signals invalid-plugin-config-value
      (ailh-agent-lifecycle:make-agent-manager-core-plugin :runtime-id 42))
    (signals invalid-plugin-config-value
      (ailh-agent-lifecycle:make-agent-manager-core-plugin :persist-p :maybe))
    (signals invalid-agent-configuration
      (ailh-agent:make-agent-loop-core-plugin :loop 42))
    (signals invalid-agent-definition
      (ailh-agent-lifecycle:make-agent-registry-core-plugin :registry 42))
    (signals invalid-agent-definition
      (ailh-agent-lifecycle:make-agent-manager-core-plugin :manager 42))))

(defun agent-core-plugin-fake-tool-call-response ()
  (list :content ""
        :finish-reason :tool-calls
        :tool-calls (list (list :id "call-1"
                                :name :missing_tool
                                :arguments nil))))

(test agent-core-plugins-services-runtime-and-lifecycle
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (setf profile
            (ap405-write-profile
             directory "ap405-core.sexp" workspace
             :bundles '(:core-base)
             :plugins
             "((:id :core/agent-manager :plugin :core/agent-manager :config (:runtime-id \"ap405-plugin\" :persist-p t)))"))
      (unwind-protect
           (let* ((fixture
                    (ap405-build-host
                     directory profile
                     :provider-responses (list "plugin done")))
                  (context (getf fixture :context))
                  (capability-registry (getf fixture :registry))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (root-scope (kernel-root-scope kernel))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (agent-loop
                      (ailh-kernel:service-registry-resolve
                       services :agent-loop))
                    (agent-registry
                      (ailh-kernel:service-registry-resolve
                       services :agent-registry))
                    (manager
                      (ailh-kernel:service-registry-resolve
                       services :agent-manager)))
               (declare (ignore root-scope))
               (is (typep agent-loop 'ailh-agent:default-agent-loop))
               (is (typep agent-registry 'ailh-agent-lifecycle:agent-registry))
               (is (typep manager 'ailh-agent-lifecycle:agent-manager))
               (is (string= "ap405-plugin"
                            (ailh-agent-lifecycle:agent-manager-runtime-id
                             manager)))
               (is (eq agent-registry (agent-manager-registry manager)))
               (is (eq agent-loop (ailh-agent-lifecycle:agent-manager-agent-loop
                                   manager)))
               (is (eq agent-loop
                       (context-get context
                                    ailh-agent:+agent-loop-context-key+)))
               (is (eq agent-registry
                       (context-get
                        context
                        ailh-agent-lifecycle:+agent-registry-context-key+)))
               (is (eq manager
                       (context-get
                        context
                        ailh-agent-lifecycle:+agent-manager-context-key+)))
               (is (eq manager
                       (ailh-runtime:runtime-capability-resolve
                        capability-registry :agent-manager)))
               (let ((health (ailh-boot:bootstrap-host-health host)))
                 (is (getf health :ok))
                 (dolist (entry (getf (getf health :kernel-health) :plugins))
                   (is (eq :healthy (getf entry :health)))))
               (let ((entries (recording-diagnostics-entries sink)))
                 (dolist (service-id '(:agent-registry :agent-loop :agent-manager))
                   (is (some (lambda (entry)
                               (let ((data (getf entry :data)))
                                 (or (eq service-id (getf data :service-id))
                                     (member service-id
                                             (getf data :service-ids)
                                             :test #'eq))))
                             entries))))
               ;; Normal managed lifecycle run through plugin services.
               (let* ((definition
                        (make-agent-definition
                         :id :ap405-agent
                         :name "AP405 Agent"
                         :version "1.0.0"
                         :instructions "Run through plugins."
                         :model-policy (list :provider-id :fake
                                             :model "fake-model"
                                             :max-turns 2)))
                      (instance
                        (initialize-agent-instance
                         manager
                         (create-agent-instance
                          manager definition
                          :id "ap405-instance"
                          :runtime-context context)))
                      (run
                        (create-agent-run manager instance
                                          :run-id "ap405-run"
                                          :max-turns 2)))
                 (is (eq run (run-agent-run manager run :prompt "hello")))
                 (is (eq :completed (agent-run-status run)))
                 (is (eq :completed (agent-run-last-stop-reason run)))
                 (is (string= "plugin done"
                              (message-content
                               (agent-run-result-final-message
                                (agent-run-last-result run)))))
                 (is (not (null (agent-run-checkpoint-id run)))))
               ;; Runtime prefers the plugin manager capability and the agent
               ;; loop service when creating a concrete runtime agent.
               (setf runtime
                     (make-runtime
                      :context context
                      :start-managers nil
                      :config
                      (make-runtime-config
                       :id "ap405-runtime"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)
                       :bundles '()
                       :disabled-bundles '(:builtin-tools
                                           :workspace-instructions
                                           :orchestration
                                           :mcp :lsp))))
               (is (eq manager (runtime-agent-manager runtime)))
               (let ((agent (runtime-create-agent
                             runtime
                             :context context
                             :provider-id :fake
                             :model "fake-model"
                             :max-turns 1)))
                 (is (typep agent 'agent)))
               ;; Plugin stop/restart removes and restores service/context/
               ;; capability contributions.
               (kernel-stop-plugin kernel :core/agent-manager)
               (is (null (ailh-kernel:service-registry-find
                          services :agent-manager)))
               (is (not (context-has-p
                         context
                         ailh-agent-lifecycle:+agent-manager-context-key+)))
               (is (null (ailh-runtime:runtime-capability-find
                          capability-registry :agent-manager)))
               (is (not (null (ailh-kernel:service-registry-find
                               services :agent-loop))))
               (is (not (null (ailh-kernel:service-registry-find
                               services :agent-registry))))
               (kernel-start-plugin kernel :core/agent-manager)
               (is (not (null (ailh-kernel:service-registry-find
                               services :agent-manager))))
               (runtime-close runtime)
               (setf runtime nil)
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (dolist (id '(:agent-registry :agent-loop :agent-manager))
                 (is (null (ailh-kernel:service-registry-find services id))))
               (dolist (key (list ailh-agent:+agent-loop-context-key+
                                  ailh-agent-lifecycle:+agent-registry-context-key+
                                  ailh-agent-lifecycle:+agent-manager-context-key+))
                 (is (not (context-has-p context key))))
               (is (null (ailh-runtime:runtime-capability-find
                          capability-registry :agent-manager)))))
        (when runtime (ignore-errors (runtime-close runtime)))
        (ap405-shutdown-host host)))))

(test agent-core-plugin-pause-resume-checkpoint-and-recovery
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile nil)
           (host nil))
      (ensure-directories-exist workspace)
      (setf profile
            (ap405-write-profile directory "ap405-pause.sexp" workspace
                                 :bundles '(:core-base)))
      (unwind-protect
           (let* ((fixture
                    (ap405-build-host
                     directory profile
                     :provider-responses
                     (list (agent-core-plugin-fake-tool-call-response)
                           "resumed final")))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (manager (ailh-kernel:service-registry-resolve
                              services :agent-manager)))
               (register-managed-agent-definition
                manager
                (make-agent-definition
                 :id :ap405-pause-agent
                 :name "AP405 Pause Agent"
                 :version "1.0.0"
                 :instructions "Pause and resume."
                 :model-policy (list :provider-id :fake
                                     :model "fake-model"
                                     :max-turns 3)))
               (let* ((instance
                        (initialize-agent-instance
                         manager
                         (create-agent-instance
                          manager :ap405-pause-agent
                          :id "ap405-pause-instance"
                          :runtime-context context)))
                      (run
                        (create-agent-run manager instance
                                          :run-id "ap405-pause-run"
                                          :max-turns 3))
                      (pause-hook
                        (lambda (info)
                          (when (eq (getf info :kind) :model)
                            (pause-agent-run manager run
                                             :reason "hook pause"))))
                      (hooks (make-agent-hooks :pre-step pause-hook)))
                 (run-agent-run manager run :prompt "start" :hooks hooks)
                 (is (eq :paused (agent-run-status run)))
                 (is (eq :paused (agent-run-last-stop-reason run)))
                 (is (= 2 (agent-run-next-turn run)))
                 (is (= 2 (agent-run-remaining-turns run)))
                 (is (not (null (agent-run-checkpoint-id run))))
                 (let* ((checkpoint
                          (load-checkpoint
                           (ailh-agent-lifecycle:agent-manager-checkpoint-store manager)
                           (agent-run-checkpoint-id run)))
                        (payload (checkpoint-payload checkpoint)))
                   (is (not (null checkpoint)))
                   (is (= 2 (getf payload :next-turn)))
                   (is (not (null (getf payload :messages)))))
                 (let ((recovery
                         (recover-managed-agent-run manager "ap405-pause-run")))
                   (is (getf recovery :restored-p))
                   (is (eq :paused (agent-run-status (getf recovery :run))))
                   (is (= 2 (getf (getf recovery :payload) :next-turn)))
                   (let ((recovered-run (getf recovery :run)))
                     (resume-agent-run manager recovered-run)
                     (is (eq :completed (agent-run-status recovered-run)))
                     (is (eq :completed
                             (agent-run-last-stop-reason recovered-run)))
                     (is (string= "resumed final"
                                  (message-content
                                   (agent-run-result-final-message
                                    (agent-run-last-result recovered-run)))))
                     (is (= 3 (agent-run-next-turn recovered-run)))
                     (let ((again
                             (recover-managed-agent-run
                              manager "ap405-pause-run")))
                       (is (null (getf again :restored-p)))
                       (is (eq :completed (getf again :status))))))))
             (ailh-boot:bootstrap-shutdown host)
             (setf host nil))
        (ap405-shutdown-host host)))))

(test agent-core-plugin-disabled-manager-fallback-and-cleanup
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (setf profile
            (ap405-write-profile
             directory "ap405-disabled.sexp" workspace
             :bundles '(:core-base)
             :plugins
             "((:id :core/agent-manager :plugin :core/agent-manager :disabled t))"))
      (unwind-protect
           (let* ((fixture (ap405-build-host directory profile))
                  (context (getf fixture :context))
                  (capability-registry (getf fixture :registry))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (is (not (member :core/agent-manager
                              (getf report :loaded-plugin-ids)
                              :test #'eq)))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (agent-loop (ailh-kernel:service-registry-resolve
                                 services :agent-loop))
                    (agent-registry (ailh-kernel:service-registry-resolve
                                     services :agent-registry)))
               (is (null (ailh-kernel:service-registry-find
                          services :agent-manager)))
               (is (not (context-has-p
                         context
                         ailh-agent-lifecycle:+agent-manager-context-key+)))
               (is (null (ailh-runtime:runtime-capability-find
                          capability-registry :agent-manager)))
               (setf runtime
                     (make-runtime
                      :context context
                      :start-managers nil
                      :config
                      (make-runtime-config
                       :id "ap405-disabled-runtime"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace)
                       :bundles '()
                       :disabled-bundles '(:builtin-tools
                                           :workspace-instructions
                                           :orchestration
                                           :mcp :lsp))))
               (let ((manager (runtime-agent-manager runtime)))
                 (is (not (null manager)))
                 (is (eq agent-registry (agent-manager-registry manager)))
                 (is (eq agent-loop (ailh-agent-lifecycle:agent-manager-agent-loop
                                     manager)))
                 (is (not (null (getf (runtime-effective-config runtime)
                                      :agent-manager)))))
               (runtime-close runtime)
               (setf runtime nil)
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (dolist (id '(:agent-registry :agent-loop))
                 (is (null (ailh-kernel:service-registry-find services id))))))
        (when runtime (ignore-errors (runtime-close runtime)))
        (ap405-shutdown-host host)))))

(test agent-loop-protocol-and-alternate-loop-mount
  ;; The default loop preserves the stable agent runtime protocol entry.
  (let* ((runtime (make-instance 'ap405-mock-runtime))
         (loop (ailh-agent:make-default-agent-loop :default-max-turns 5)))
    (is (eq :mock-protocol-result
            (ailh-agent:agent-loop-run loop runtime :initial-turn 2)))
    (is (equal '((:max-turns 5 :initial-turn 2))
               (ap405-mock-runtime-run-calls runtime))))
  ;; An alternate loop plugin can build and run a protocol-only runtime
  ;; through the core agent-manager lifecycle without concrete AGENT classes.
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (kernel (make-kernel :context context))
         (mock-loop (make-instance 'ap405-mock-agent-loop))
         (registry-plugin
           (ailh-agent-lifecycle:make-agent-registry-core-plugin))
         (loop-plugin
           (ailh-agent:make-agent-loop-core-plugin :loop mock-loop))
         (gateway-plugin
           (ailh-llm:make-model-gateway-core-plugin))
         (manager-plugin
           (ailh-agent-lifecycle:make-agent-manager-core-plugin
            :runtime-id "ap405-mock-loop"))
         (manager nil))
    (context-set context +diagnostics-context-key+ sink)
    (unwind-protect
         (progn
           (kernel-register-plugin kernel registry-plugin)
           (kernel-register-plugin kernel gateway-plugin)
           (kernel-register-plugin kernel loop-plugin)
           (kernel-register-plugin kernel manager-plugin)
           (kernel-start kernel)
           (let* ((services (kernel-service-registry kernel))
                  (loop-service (service-registry-resolve
                                 services :agent-loop)))
             (is (eq mock-loop loop-service))
             (is (eq mock-loop (context-get
                                context
                                ailh-agent:+agent-loop-context-key+)))
             (setf manager (service-registry-resolve services :agent-manager))
             (is (eq mock-loop (ailh-agent-lifecycle:agent-manager-agent-loop
                                manager)))
             (register-managed-agent-definition
              manager
              (make-agent-definition
               :id :ap405-mock-agent
               :name "AP405 Mock Loop Agent"
               :version "1.0.0"
               :instructions "Mock loop."
               :model-policy (list :provider-id :fake
                                   :model "mock-model"
                                   :max-turns 2)))
             (let* ((instance
                      (initialize-agent-instance
                       manager
                       (create-agent-instance manager :ap405-mock-agent
                                              :id "ap405-mock-instance")))
                    (run
                      (create-agent-run manager instance
                                        :run-id "ap405-mock-run"
                                        :max-turns 2)))
               (run-agent-run manager run :prompt "go")
               (is (eq :completed (agent-run-status run)))
               (is (eq :completed (agent-run-last-stop-reason run)))
               (is (string= "mock loop final"
                            (message-content
                             (agent-run-result-final-message
                              (agent-run-last-result run)))))
               (is (= 1 (length (ap405-mock-agent-loop-build-calls
                                 mock-loop))))
               (is (= 1 (length (ap405-mock-agent-loop-run-calls mock-loop))))
               (is (not (typep (ap405-mock-agent-loop-last-runtime mock-loop)
                               'agent)))
               (let ((build-args (first (ap405-mock-agent-loop-build-calls
                                         mock-loop))))
                 (is (eq :fake (getf build-args :provider-id)))
                 (is (string= "mock-model" (getf build-args :model)))))
             (kernel-stop-plugin kernel :core/agent-manager)
             (kernel-unload-plugin kernel :core/agent-manager)
             (is (null (ailh-kernel:service-registry-find
                        (kernel-service-registry kernel) :agent-manager)))
             (is (not (context-has-p
                       context
                       ailh-agent-lifecycle:+agent-manager-context-key+)))))
      (ignore-errors (kernel-stop kernel))
      (ignore-errors (kernel-unload-plugin kernel :core/agent-loop))
      (ignore-errors (kernel-unload-plugin kernel :core/agent-registry))
      (ignore-errors (kernel-unload-plugin kernel :core/model-gateway)))))
