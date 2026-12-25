(in-package #:ailh-tests)

(in-suite :ailh-context-plugins)

(defun context-write-profile (directory name workspace &key (plugins "()"))
  (let ((path (merge-pathnames name directory)))
    (m24-write-file
     path
     (format nil "(:id ~S :workspace-root ~S :workspace-directory ~S :plugin-bundles (:core-base :core-context) :plugins ~A)~%"
             name (namestring workspace) (namestring workspace) plugins))
    path))

(defun context-build-host (directory profile)
  (let* ((resolved
           (ailh-boot:compose-bootstrap-profile
            :profile-path profile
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

(defun context-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defclass context-prompt-contributor-plugin (plugin)
  ((section :initarg :section
            :reader context-contributor-section))
  (:documentation "Test plugin contributing one prompt section to the kernel root scope."))

(defun make-context-prompt-contributor-plugin (plugin-id section)
  (make-instance 'context-prompt-contributor-plugin
                 :id plugin-id
                 :name "Context prompt contributor"
                 :version "1.0.0"
                 :runtime-min-version ailh-kernel:+ailisp-harness-version+
                 :manifest-version 1
                 :section section))

(defmethod plugin-start ((plugin context-prompt-contributor-plugin) context)
  (declare (ignore context))
  (let ((section (context-contributor-section plugin)))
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
    (is (= 44 (length descriptor-ids)))
    (dolist (id '(:core/prompt-registry
                  :core/workspace-instructions
                  :core/context-budgets
                  :core/context-compaction
                  :core/context-artifacts
                  :core/context))
      (is (member id descriptor-ids :test #'eq)))
    (is (= 29 (length (getf base :plugin-ids))))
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
                      "Context workspace instruction marker.")
      (setf profile
            (context-write-profile
             directory "context-contributor.sexp" workspace
             :plugins
             (format nil "((:id :core/workspace-instructions :config (:root ~S :directory ~S)) (:id :core/context-budgets :config (:context-window 16384 :output-reserve 1024)) (:id :core/context-compaction :config (:keep-recent-turns 2 :spill-max-inline-bytes 1024)) (:id :core/context :config (:model \"test-model\")))"
                     (namestring workspace) (namestring workspace))))
      (unwind-protect
           (let* ((fixture (context-build-host directory profile))
                  (context (getf fixture :context))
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
                 (is (search "Context workspace instruction marker."
                             (workspace-instruction-content
                              (first instructions)))))
               (let* ((log (make-session-log))
                      (events (sync-workspace-instructions
                               workspace-service log)))
                 (is (= 1 (length events)))
                 (is (some (lambda (event)
                             (search "Context workspace instruction marker."
                                     (message-content
                                      (instruction-event-message event))))
                           events)))
               (multiple-value-bind (artifact observation)
                   (context-artifact-service-spill-tool-output
                    artifacts
                    (make-string 2000 :initial-element #\x)
                    :tool-id :context-tool :tool-call-id "call-1")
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
                      (make-context-prompt-contributor-plugin
                       :context-root-contributor
                       (make-prompt-section
                        :name :context-root-prompt
                        :content "Root scoped prompt marker."))))
               (kernel-register-plugin kernel contributor)
               (kernel-start-plugin kernel :context-root-contributor)
               (let ((section-names
                       (mapcar #'prompt-section-name
                               (prompt-registry-sections
                                (service-registry-resolve
                                 (ailh-kernel:kernel-service-registry kernel)
                                 :prompt-registry)))))
                 (is (member :context-root-prompt section-names :test #'eq)))
               (install-provider-registry
                context
                (make-provider-registry
                 :providers (list (make-fake-provider
                                   :id :fake :responses (list "ok")))))
               (let* ((config
                        (make-runtime-config
                         :id "context-runtime"
                         :workspace-root (namestring workspace)
                         :workspace-directory (namestring workspace)))
                      (runtime (setf runtime
                                     (make-runtime
                                      :context context
                                      :config config
                                      :service-registry
                                      (ailh-kernel:kernel-service-registry kernel))))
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
                 (is (member :context-root-prompt
                             (mapcar (lambda (entry) (getf entry :name))
                                     (getf report :sections))
                             :test #'eq))
                 (is (= 1 (getf (getf report :instruction-chain)
                                :instruction-count)))
                 (is (member :context-root-prompt
                             (getf (runtime-diagnostics runtime)
                                   :prompt-sections)
                             :test #'eq))
                 (is (member :context-root-prompt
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
                                    (search "Context workspace instruction marker."
                                            (message-content
                                             (instruction-event-message event)))))
                             (session-log-events log))))
                 ;; Per-agent scopes isolate local prompt contributions while
                 ;; still inheriting root-scoped contributions.
                 (setf scope-a (scope-child root-scope :name :context-agent-a)
                       scope-b (scope-child root-scope :name :context-agent-b))
                 (scope-register scope-a :prompt :context-agent-prompt-a
                                 (make-prompt-section
                                  :name :context-agent-prompt-a
                                  :content "Agent A prompt marker."))
                 (scope-register scope-b :prompt :context-agent-prompt-b
                                 (make-prompt-section
                                  :name :context-agent-prompt-b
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
                 (kernel-stop-plugin kernel :context-root-contributor)
                 (let ((section-names
                         (mapcar #'prompt-section-name
                                 (prompt-registry-sections prompt-registry))))
                   (is (not (member :context-root-prompt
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
                 )))
        (when runtime
          (handler-case (runtime-close runtime) (error () nil)))
        (when scope-a (handler-case (scope-dispose scope-a) (error () nil)))
        (when scope-b (handler-case (scope-dispose scope-b) (error () nil)))
        (context-shutdown-host host)))))

(defclass context-factory-test-controller (context-controller)
  ((marker :initarg :marker :initform :base
           :reader context-factory-test-controller-marker)
   (model :initarg :model :initform nil
          :reader context-factory-test-controller-model)
   (budget :initarg :budget :initform nil
           :reader context-factory-test-controller-budget)))

(defmethod context-controller-for-run
    ((controller context-factory-test-controller) &key model budget)
  (make-instance 'context-factory-test-controller
                 :marker :per-run
                 :model (or model (context-factory-test-controller-model controller))
                 :budget budget))

(test context-controller-service-builds-per-agent-controller
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (runtime nil))
      (ensure-directories-exist workspace)
      (let ((config (runtime-config-from-profile-plist
                     (list :id "context-controller-service"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace))
                     :base-directory directory
                     :id "context-controller-service")))
        (unwind-protect
             (let ((base-controller
                     (make-instance 'context-factory-test-controller :marker :base)))
               (setf runtime
                     (make-runtime
                      :context context :config config
                      :service-registry
                      (make-test-runtime-services
                       context config
                       :start-managers nil
                       :context-controller base-controller)))
               (let ((controller
                       (agent-context-controller
                        (runtime-create-agent
                         runtime
                         :provider-id :fake
                         :model "custom-model"
                         :event-log (make-session-log)
                         :max-turns 1))))
                 (is (typep controller 'context-factory-test-controller))
                 (is (eq :per-run
                         (context-factory-test-controller-marker controller)))
                 (is (string= "custom-model"
                              (context-factory-test-controller-model controller)))
                 (is (= 32768
                        (context-budget-context-window
                         (context-factory-test-controller-budget controller))))))
          (when runtime
            (ailh-kernel:with-cleanup-errors-ignored
              (runtime-close runtime))))))))

(test context-core-plugin-disable-fails-closed-and-workspace-fallback
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (m24-write-file (merge-pathnames "AGENTS.md" workspace)
                      "Context fallback instruction marker.")
      (setf profile
            (context-write-profile
             directory "context-disabled.sexp" workspace
             :plugins
             "((:id :core/context :disabled t) (:id :core/workspace-instructions :disabled t))"))
      (unwind-protect
           (let* ((fixture (context-build-host directory profile))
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
                      (make-runtime-config
                       :id "context-fallback-runtime"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace))))
               (is (null (service-registry-find
                          services :context-controller)))
               (is (null (service-registry-find
                          services :workspace-instructions)))
               (is (not (context-has-p
                         context +context-controller-context-key+)))
               (is (not (context-has-p
                         context +workspace-instructions-context-key+)))
               (signals invalid-runtime-config
                 (make-runtime
                  :context context
                  :config config
                  :service-registry services))
               (setf runtime
                     (make-runtime
                      :context context
                      :config config
                      :service-registry
                      (make-test-runtime-services
                       context config
                       :services '(:workspace-instructions)
                       :start-managers nil)))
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
                 (is (search "Context fallback instruction marker."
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
        (context-shutdown-host host)))))
