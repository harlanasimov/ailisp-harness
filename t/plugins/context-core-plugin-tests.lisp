(in-package #:ailh-tests)

(in-suite :ailh-context-plugins)

(defun ap403-write-profile (directory name workspace &key (plugins "()"))
  (let ((path (merge-pathnames name directory)))
    (m24-write-file
     path
     (format nil "(:id ~S :workspace-root ~S :workspace-directory ~S :plugin-bundles (:core-context) :plugins ~A)~%"
             name (namestring workspace) (namestring workspace) plugins))
    path))

(defun ap403-build-host (directory profile)
  (let* ((resolved
           (ailh-boot:compose-bootstrap-profile
            :profile-path profile
            :base-directory directory
            :schema-domain :profile))
         (tree (ailh-boot:bootstrap-profile-plugin-tree resolved))
         (context (make-context))
         (registry (ailh-runtime:make-runtime-capability-registry))
         (sink (make-recording-diagnostics)))
    (context-set context +diagnostics-context-key+ sink)
    (ailh-runtime:install-runtime-capability-registry context registry)
    (list :resolved resolved
          :tree tree
          :context context
          :registry registry
          :sink sink
          :host (ailh-boot:make-bootstrap-host
                 :context context
                 :profile-plugin-tree tree
                 :plugin-directories nil))))

(defun ap403-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defclass ap403-prompt-contributor-plugin (plugin)
  ((section :initarg :section
            :reader ap403-contributor-section))
  (:documentation "Test plugin contributing one prompt section to the kernel root scope."))

(defun make-ap403-prompt-contributor-plugin (plugin-id section)
  (make-instance 'ap403-prompt-contributor-plugin
                 :id plugin-id
                 :name "AP4-03 prompt contributor"
                 :version "1.0.0"
                 :runtime-min-version ailh-kernel:+ailisp-harness-version+
                 :manifest-version 1
                 :section section))

(defmethod plugin-start ((plugin ap403-prompt-contributor-plugin) context)
  (declare (ignore context))
  (let ((section (ap403-contributor-section plugin)))
    (plugin-contribute :prompt (prompt-section-name section) section
                       :scope (kernel-root-scope (current-kernel))))
  plugin)

(test context-core-plugin-catalog-config-and-validation
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog))
         (base (ailh-boot:core-plugin-bundle-assembly catalog
                                                      :bundles '(:core-base)))
         (context-bundle
           (ailh-boot:core-plugin-bundle-assembly catalog
                                                  :bundles '(:core-context))))
    (is (= 35 (length descriptor-ids)))
    (dolist (id '(:core/prompt-registry
                  :core/workspace-instructions
                  :core/context-budgets
                  :core/context-compaction
                  :core/context-artifacts
                  :core/context))
      (is (member id descriptor-ids :test #'eq)))
    (is (= 27 (length (getf base :plugin-ids))))
    (is (= 10 (length (getf context-bundle :plugin-ids))))
    (dolist (bundle (list base context-bundle))
      (dolist (id '(:core/prompt-registry
                    :core/workspace-instructions
                    :core/context-budgets
                    :core/context-compaction
                    :core/context-artifacts
                    :core/context))
        (is (member id (getf bundle :plugin-ids) :test #'eq))))
    (let ((prompt
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/prompt-registry))
          (workspace
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/workspace-instructions))
          (budgets
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/context-budgets))
          (compaction
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/context-compaction))
          (artifacts
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/context-artifacts))
          (controller
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/context)))
      (is (string= "ailh-context"
                   (ailh-kernel:plugin-descriptor-system prompt)))
      (is (equal '((:id :prompt-registry :version "1.0"))
                 (ailh-kernel:plugin-descriptor-service-contracts prompt)))
      (is (string= "ailh-context"
                   (ailh-kernel:plugin-descriptor-system workspace)))
      (is (equal '((:id :workspace-instructions :version "1.0"))
                 (ailh-kernel:plugin-descriptor-service-contracts workspace)))
      (is (string= "ailh-context"
                   (ailh-kernel:plugin-descriptor-system budgets)))
      (is (equal '((:id :context-budgets :version "1.0"))
                 (ailh-kernel:plugin-descriptor-service-contracts budgets)))
      (is (string= "ailh-context"
                   (ailh-kernel:plugin-descriptor-system compaction)))
      (is (equal '((:id :context-compaction :version "1.0")
                   (:id :context-spill :version "1.0"))
                 (ailh-kernel:plugin-descriptor-service-contracts compaction)))
      (is (equal '((:id :content-store :contract-version "1.0")
                   (:id :context-spill :contract-version "1.0"))
                 (ailh-kernel:plugin-descriptor-required-service-injections
                  artifacts)))
      (is (string= "ailh-context-bridge"
                   (ailh-kernel:plugin-descriptor-system controller)))
      (is (equal '((:id :context-controller :version "1.0"))
                 (ailh-kernel:plugin-descriptor-service-contracts controller)))
      (is (equal '((:id :context-budgets :contract-version "1.0")
                   (:id :context-compaction :contract-version "1.0")
                   (:id :context-spill :contract-version "1.0")
                   (:id :content-store :contract-version "1.0"))
                 (ailh-kernel:plugin-descriptor-required-service-injections
                  controller))))
    (is (typep (ailh-context:make-prompt-registry-core-plugin)
               'prompt-registry-core-plugin))
    (is (typep (ailh-context:make-workspace-instructions-core-plugin
                :root (namestring (uiop:getcwd)))
               'workspace-instructions-core-plugin))
    (is (typep (ailh-context:make-context-budgets-core-plugin)
               'context-budgets-core-plugin))
    (is (typep (ailh-context:make-context-compaction-core-plugin)
               'context-compaction-core-plugin))
    (is (typep (ailh-context:make-context-artifacts-core-plugin)
               'context-artifacts-core-plugin))
    (is (typep (ailh-context-bridge:make-context-core-plugin)
               'context-core-plugin))
    (is (= 32768 (plugin-config-value
                  (ailh-context:make-context-budgets-core-plugin)
                  :context-window)))
    (is (= 1 (plugin-config-value
              (ailh-context:make-context-compaction-core-plugin)
              :keep-recent-turns)))
    (is (string= "default"
                 (plugin-config-value
                  (ailh-context-bridge:make-context-core-plugin)
                  :model)))
    (signals invalid-plugin-config-value
      (ailh-context:make-workspace-instructions-core-plugin
       :root 42))
    (signals invalid-plugin-config-value
      (ailh-context:make-workspace-instructions-core-plugin
       :filenames "AGENTS.md"))
    (signals invalid-plugin-config-value
      (ailh-context:make-workspace-instructions-core-plugin
       :max-file-bytes 0))
    (signals invalid-plugin-config-value
      (ailh-context:make-workspace-instructions-core-plugin
       :role :assistant))
    (signals invalid-plugin-config-value
      (ailh-context:make-context-budgets-core-plugin
       :context-window 0))
    (signals invalid-plugin-config-value
      (ailh-context:make-context-budgets-core-plugin
       :output-reserve -1))
    (signals invalid-plugin-config-value
      (ailh-context:make-context-budgets-core-plugin
       :pressure-threshold 2))
    (signals invalid-plugin-config-value
      (ailh-context:make-context-compaction-core-plugin
       :keep-recent-turns -1))
    (signals invalid-plugin-config-value
      (ailh-context:make-context-compaction-core-plugin
       :spill-enabled-p :maybe))
    (signals invalid-plugin-config-value
      (ailh-context-bridge:make-context-core-plugin
       :model 42))))

(test context-core-plugins-services-runtime-and-scope-unwind
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile nil)
           (host nil)
           (runtime nil)
           (scope-a nil)
           (scope-b nil))
      (ensure-directories-exist workspace)
      (m24-write-file (merge-pathnames "AGENTS.md" workspace)
                      "AP4-03 workspace instruction marker.")
      (setf profile
            (ap403-write-profile
             directory "ap403-context.sexp" workspace
             :plugins
             (format nil "((:id :core/workspace-instructions :config (:root ~S :directory ~S)) (:id :core/context-budgets :config (:context-window 16384 :output-reserve 1024)) (:id :core/context-compaction :config (:keep-recent-turns 2 :spill-max-inline-bytes 1024)) (:id :core/context :config (:model \"test-model\")))"
                     (namestring workspace) (namestring workspace))))
      (unwind-protect
           (let* ((fixture (ap403-build-host directory profile))
                  (context (getf fixture :context))
                  (registry (getf fixture :registry))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (root-scope (kernel-root-scope kernel))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (prompt-registry
                      (service-registry-resolve services :prompt-registry))
                    (workspace-service
                      (service-registry-resolve services :workspace-instructions))
                    (budgets
                      (service-registry-resolve services :context-budgets))
                    (compaction
                      (service-registry-resolve services :context-compaction))
                    (spill
                      (service-registry-resolve services :context-spill))
                    (content-store
                      (service-registry-resolve services :content-store))
                    (artifacts
                      (service-registry-resolve services :context-artifacts))
                    (controller
                      (service-registry-resolve services :context-controller)))
               (is (typep prompt-registry 'prompt-section-registry))
               (is (eq prompt-registry (context-prompt-registry context)))
               (is (eq prompt-registry
                       (context-get context +prompt-registry-context-key+)))
               (is (eq prompt-registry
                       (ailh-runtime:runtime-capability-resolve
                        registry :prompt-registry)))
               (is (eq root-scope (prompt-registry-scope prompt-registry)))
               (is (typep workspace-service 'workspace-instruction-loader))
               (is (eq workspace-service
                       (context-get context
                                    +workspace-instructions-context-key+)))
               (is (string=
                    (namestring (truename workspace))
                    (namestring
                     (workspace-instruction-loader-root workspace-service))))
               (is (typep budgets 'context-budget-registry))
               (is (eq budgets
                       (context-get context +context-budgets-context-key+)))
               (is (= 16384 (context-budget-context-window
                             (context-budget-registry-default budgets))))
               (is (= 1024 (context-budget-output-reserve
                            (context-budget-registry-default budgets))))
               (is (typep compaction 'compaction-policy))
               (is (eq compaction
                       (context-get context +context-compaction-context-key+)))
               (is (= 2 (ailh-context:compaction-policy-keep-recent-turns
                         compaction)))
               (is (typep spill 'spill-policy))
               (is (eq spill
                       (context-get context +context-spill-context-key+)))
               (is (= 1024 (ailh-content:spill-policy-max-inline-bytes spill)))
               (is (typep artifacts 'context-artifact-service))
               (is (eq artifacts
                       (context-get context +context-artifacts-context-key+)))
               (is (eq content-store
                       (context-artifact-service-content-store artifacts)))
               (is (eq spill
                       (context-artifact-service-spill-policy artifacts)))
               (is (typep controller 'context-governor))
               (is (eq controller
                       (context-get context +context-controller-context-key+)))
               (is (string= "test-model"
                            (token-meter-model
                             (context-governor-token-meter controller))))
               (is (= 16384 (context-budget-context-window
                             (token-meter-budget
                              (context-governor-token-meter controller)))))
               (is (eq compaction
                       (context-governor-compaction-policy controller)))
               (is (eq spill (context-governor-spill-policy controller)))
               (is (eq content-store
                       (context-governor-content-store controller)))
               (let* ((chain (refresh-workspace-instructions workspace-service))
                      (instructions
                        (workspace-instruction-chain-instructions chain)))
                 (is (= 1 (length instructions)))
                 (is (search "AP4-03 workspace instruction marker."
                             (workspace-instruction-content
                              (first instructions)))))
               (let* ((log (make-session-log))
                      (events (sync-workspace-instructions
                               workspace-service log)))
                 (is (= 1 (length events)))
                 (is (some (lambda (event)
                             (search "AP4-03 workspace instruction marker."
                                     (message-content
                                      (instruction-event-message event))))
                           events)))
               (multiple-value-bind (artifact observation)
                   (context-artifact-service-spill-tool-output
                    artifacts
                    (make-string 2000 :initial-element #\x)
                    :tool-id :ap403-tool :tool-call-id "call-1")
                 (is (not (null artifact)))
                 (is (search "Oversized content spilled to artifact"
                             observation))
                 (let ((event
                         (context-artifact-service-artifact-to-event
                          artifacts artifact
                          :source-sequence 7 :turn 1 :step 1)))
                   (is (typep event 'artifact-event))
                   (is (equal (artifact-id artifact)
                              (artifact-event-artifact-id event)))
                   (is (= 7 (artifact-event-source-sequence event)))))
               (let ((health (ailh-boot:bootstrap-host-health host)))
                 (is (getf health :ok))
                 (dolist (plugin-health
                          (getf (getf health :kernel-health) :plugins))
                   (is (eq :healthy (getf plugin-health :health)))))
               (let ((entries (recording-diagnostics-entries sink)))
                 (dolist (service-id '(:prompt-registry
                                       :workspace-instructions
                                       :context-budgets
                                       :context-compaction
                                       :context-artifacts
                                       :context-controller))
                   (is (some (lambda (entry)
                               (let ((data (getf entry :data)))
                                 (or (eq service-id
                                         (getf data :service-id))
                                     (member service-id
                                             (getf data :service-ids)
                                             :test #'eq))))
                             entries)))))
             ;; Root-scoped prompt contributions are visible through the core
             ;; prompt registry plugin and unwind when the contributor stops.
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (context (getf fixture :context))
                    (root-scope (kernel-root-scope kernel))
                    (contributor
                      (make-ap403-prompt-contributor-plugin
                       :ap403-root-contributor
                       (make-prompt-section
                        :name :ap403-root-prompt
                        :content "Root scoped prompt marker."))))
               (kernel-register-plugin kernel contributor)
               (kernel-start-plugin kernel :ap403-root-contributor)
               (let ((section-names
                       (mapcar #'prompt-section-name
                               (prompt-registry-sections
                                (service-registry-resolve
                                 (ailh-kernel:kernel-service-registry kernel)
                                 :prompt-registry)))))
                 (is (member :ap403-root-prompt section-names :test #'eq)))
               (install-provider-registry
                context
                (make-provider-registry
                 :providers (list (make-fake-provider
                                   :id :fake :responses (list "ok")))))
               (let* ((config
                        (runtime-config-from-profile-plist
                         (list :id "ap403-runtime"
                               :workspace-root (namestring workspace)
                               :workspace-directory (namestring workspace)
                               :bundles '(:workspace-instructions)
                               :disabled-bundles '(:builtin-tools
                                                   :orchestration
                                                   :mcp :lsp)
                               :context '(:context-window 16384
                                          :output-reserve 1024
                                          :keep-recent-turns 2
                                          :spill-max-inline-bytes 1024))
                         :base-directory directory
                         :id "ap403-runtime"))
                      (runtime (setf runtime
                                     (make-runtime :context context
                                                   :config config
                                                   :start-managers nil)))
                      (services (ailh-kernel:kernel-service-registry kernel))
                      (prompt-registry
                        (service-registry-resolve services :prompt-registry))
                      (workspace-service
                        (service-registry-resolve
                         services :workspace-instructions))
                      (budgets
                        (service-registry-resolve services :context-budgets))
                      (compaction
                        (service-registry-resolve services :context-compaction))
                      (spill
                        (service-registry-resolve services :context-spill))
                      (report (runtime-prompt-report
                               runtime :include-prompt t
                               :include-instructions t)))
                 (is (eq prompt-registry (runtime-prompt-registry runtime)))
                 (is (eq workspace-service
                         (runtime-workspace-instruction-loader runtime)))
                 (is (eq budgets (runtime-budget-registry runtime)))
                 (is (eq compaction (runtime-compaction-policy runtime)))
                 (is (eq spill (runtime-spill-policy runtime)))
                 (is (search "Root scoped prompt marker."
                             (getf report :prompt-text)))
                 (is (member :ap403-root-prompt
                             (mapcar (lambda (entry) (getf entry :name))
                                     (getf report :sections))
                             :test #'eq))
                 (is (= 1 (getf (getf report :instruction-chain)
                                :instruction-count)))
                 (is (member :ap403-root-prompt
                             (getf (runtime-diagnostics runtime)
                                   :prompt-sections)
                             :test #'eq))
                 (is (member :ap403-root-prompt
                             (getf (runtime-effective-config runtime)
                                   :prompt-sections)
                             :test #'eq))
                 (let* ((log (make-session-log))
                        (agent (runtime-create-agent
                                runtime
                                :provider-id :fake
                                :model "test-model"
                                :event-log log
                                :system-prompt "Base system prompt."
                                :max-turns 1))
                        (controller (agent-context-controller agent))
                        (system
                          (find-if (lambda (message)
                                     (eq (message-role message) :system))
                                   (conversation-messages
                                    (agent-conversation agent)))))
                   (is (typep controller 'context-governor))
                   (is (eq compaction
                           (context-governor-compaction-policy controller)))
                   (is (eq spill (context-governor-spill-policy controller)))
                   (is (= 16384
                          (context-budget-context-window
                           (token-meter-budget
                            (context-governor-token-meter controller)))))
                   (is (search "Root scoped prompt marker."
                               (message-content system)))
                   (is (some (lambda (event)
                               (and (typep event 'instruction-event)
                                    (search "AP4-03 workspace instruction marker."
                                            (message-content
                                             (instruction-event-message event)))))
                             (session-log-events log))))
                 ;; Per-agent scopes isolate local prompt contributions while
                 ;; still inheriting root-scoped contributions.
                 (setf scope-a (scope-child root-scope :name :ap403-agent-a)
                       scope-b (scope-child root-scope :name :ap403-agent-b))
                 (scope-register scope-a :prompt :ap403-agent-prompt-a
                                 (make-prompt-section
                                  :name :ap403-agent-prompt-a
                                  :content "Agent A prompt marker."))
                 (scope-register scope-b :prompt :ap403-agent-prompt-b
                                 (make-prompt-section
                                  :name :ap403-agent-prompt-b
                                  :content "Agent B prompt marker."))
                 (let* ((agent-a
                          (runtime-create-agent
                           runtime
                           :scope scope-a
                           :provider-id :fake
                           :model "test-model"
                           :event-log (make-session-log)
                           :system-prompt "Agent A base."
                           :max-turns 1))
                        (agent-b
                          (runtime-create-agent
                           runtime
                           :scope scope-b
                           :provider-id :fake
                           :model "test-model"
                           :event-log (make-session-log)
                           :system-prompt "Agent B base."
                           :max-turns 1))
                        (system-a
                          (find-if (lambda (message)
                                     (eq (message-role message) :system))
                                   (conversation-messages
                                    (agent-conversation agent-a))))
                        (system-b
                          (find-if (lambda (message)
                                     (eq (message-role message) :system))
                                   (conversation-messages
                                    (agent-conversation agent-b)))))
                   (is (search "Root scoped prompt marker."
                               (message-content system-a)))
                   (is (search "Agent A prompt marker."
                               (message-content system-a)))
                   (is (not (search "Agent B prompt marker."
                                    (message-content system-a))))
                   (is (search "Root scoped prompt marker."
                               (message-content system-b)))
                   (is (search "Agent B prompt marker."
                               (message-content system-b)))
                   (is (not (search "Agent A prompt marker."
                                    (message-content system-b)))))
                 (when scope-a
                   (scope-dispose scope-a)
                   (setf scope-a nil))
                 (when scope-b
                   (scope-dispose scope-b)
                   (setf scope-b nil))
                 ;; Stopping the root contributor unwinds prompt assembly.
                 (kernel-stop-plugin kernel :ap403-root-contributor)
                 (let ((section-names
                         (mapcar #'prompt-section-name
                                 (prompt-registry-sections prompt-registry))))
                   (is (not (member :ap403-root-prompt
                                    section-names :test #'eq))))
                 (let* ((agent (runtime-create-agent
                                runtime
                                :provider-id :fake
                                :model "test-model"
                                :event-log (make-session-log)
                                :system-prompt "After stop."
                                :max-turns 1))
                        (system
                          (find-if (lambda (message)
                                     (eq (message-role message) :system))
                                   (conversation-messages
                                    (agent-conversation agent)))))
                   (is (not (search "Root scoped prompt marker."
                                    (message-content system)))))
                 (runtime-close runtime)
                 (setf runtime nil))
               ;; Plugin stop/restart restores services, context bindings, and health.
               (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                      (services (ailh-kernel:kernel-service-registry kernel))
                      (plugin
                        (ailh-kernel:kernel-find-plugin
                         kernel :core/workspace-instructions)))
                 (is (eq :started (plugin-status plugin)))
                 (is (eq :healthy (plugin-health plugin context)))
                 (kernel-stop-plugin kernel :core/workspace-instructions)
                 (is (eq :stopped (plugin-status plugin)))
                 (is (null (service-registry-find
                            services :workspace-instructions)))
                 (is (not (context-has-p
                           context
                           +workspace-instructions-context-key+)))
                 (kernel-start-plugin kernel :core/workspace-instructions)
                 (is (eq :started (plugin-status plugin)))
                 (is (eq :healthy (plugin-health plugin context)))
                 (is (not (null (service-registry-find
                                 services :workspace-instructions)))))
               ;; Clean shutdown disposes services, context keys, and bridges.
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (let ((kernel (ailh-boot:bootstrap-host-kernel
                              (getf fixture :host)))
                     (services
                       (ailh-kernel:kernel-service-registry
                        (ailh-boot:bootstrap-host-kernel
                         (getf fixture :host)))))
                 (declare (ignore kernel))
                 (dolist (id '(:prompt-registry
                               :workspace-instructions
                               :context-budgets
                               :context-compaction
                               :context-spill
                               :context-artifacts
                               :context-controller))
                   (is (null (service-registry-find services id))
                       "service ~S must be unregistered after shutdown" id))
                 (dolist (key (list +prompt-registry-context-key+
                                    +workspace-instructions-context-key+
                                    +context-budgets-context-key+
                                    +context-compaction-context-key+
                                    +context-spill-context-key+
                                    +context-artifacts-context-key+
                                    +context-controller-context-key+))
                   (is (not (context-has-p context key))
                       "context key ~S must be removed after shutdown" key))
                 (is (null (ailh-runtime:runtime-capability-find
                            registry :prompt-registry))))))
        (when runtime
          (handler-case (runtime-close runtime) (error () nil)))
        (when scope-a (handler-case (scope-dispose scope-a) (error () nil)))
        (when scope-b (handler-case (scope-dispose scope-b) (error () nil)))
        (ap403-shutdown-host host)))))

(test context-core-plugin-disable-and-runtime-fallback
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (m24-write-file (merge-pathnames "AGENTS.md" workspace)
                      "AP4-03 fallback instruction marker.")
      (setf profile
            (ap403-write-profile
             directory "ap403-disabled.sexp" workspace
             :plugins
             "((:id :core/context :disabled t) (:id :core/workspace-instructions :disabled t))"))
      (unwind-protect
           (let* ((fixture (ap403-build-host directory profile))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree
                           host :start t)))
             (is (getf report :ok))
             (is (not (member :core/context
                              (getf report :loaded-plugin-ids) :test #'eq)))
             (is (not (member :core/workspace-instructions
                              (getf report :loaded-plugin-ids) :test #'eq)))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (config
                      (runtime-config-from-profile-plist
                       (list :id "ap403-fallback-runtime"
                             :workspace-root (namestring workspace)
                             :workspace-directory (namestring workspace)
                             :bundles '(:workspace-instructions)
                             :disabled-bundles '(:builtin-tools
                                                 :orchestration
                                                 :mcp :lsp))
                       :base-directory directory
                       :id "ap403-fallback-runtime")))
               (is (null (service-registry-find
                          services :context-controller)))
               (is (null (service-registry-find
                          services :workspace-instructions)))
               (is (not (context-has-p
                         context +context-controller-context-key+)))
               (is (not (context-has-p
                         context +workspace-instructions-context-key+)))
               (setf runtime (make-runtime :context context :config config
                                           :start-managers nil))
               (is (typep (runtime-workspace-instruction-loader runtime)
                          'workspace-instruction-loader))
               (is (typep (runtime-compaction-policy runtime)
                          'compaction-policy))
               (is (typep (runtime-spill-policy runtime) 'spill-policy))
               (is (typep (runtime-budget-registry runtime)
                          'context-budget-registry))
               (let ((agent (runtime-create-agent
                             runtime
                             :provider-id :fake
                             :model "test-model"
                             :event-log (make-session-log)
                             :system-prompt "Fallback."
                             :max-turns 1)))
                 (is (typep (agent-context-controller agent)
                            'context-governor)))
               (let ((report (runtime-prompt-report
                              runtime :include-instructions t)))
                 (is (= 1 (getf (getf report :instruction-chain)
                                :instruction-count)))
                 (is (search "AP4-03 fallback instruction marker."
                             (workspace-instruction-content
                              (first
                               (workspace-instruction-chain-instructions
                                (refresh-workspace-instructions
                                 (runtime-workspace-instruction-loader
                                  runtime)))))))))
             (runtime-close runtime)
             (setf runtime nil)
             (ailh-boot:bootstrap-shutdown host)
             (setf host nil))
        (when runtime
          (handler-case (runtime-close runtime) (error () nil)))
        (ap403-shutdown-host host)))))
