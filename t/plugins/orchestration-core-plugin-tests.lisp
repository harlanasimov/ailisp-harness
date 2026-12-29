(in-package #:ailh-tests)

(in-suite :ailh-orchestration-plugins)

(defun orchestration-write-profile (directory name workspace &key (bundles '(:core-base))
                                                       (plugins "()"))
  (let ((path (merge-pathnames name directory)))
    (m24-write-file
     path
     (format nil "(:id ~S :configuration (:workspace-root ~S :workspace-directory ~S) :bundles ~S :plugins ~A)~%"
             name (namestring workspace) (namestring workspace) bundles plugins))
    path))

(defun orchestration-build-host (directory profile &key provider-responses)
  (let* ((resolved
           (test-compose-bootstrap-profile
            :profile-path profile
            :base-directory directory
            :schema-domain :profile))
         (tree (test-bootstrap-profile-plugin-tree resolved))
         (context (make-context))
         (sink (make-recording-diagnostics))
         (provider (and provider-responses
                        (make-fake-provider :id :fake
                                            :responses provider-responses))))
    (setf (context-diagnostics-sink context) sink)
    (when provider
      (install-provider-registry
       context (make-provider-registry :providers (list provider))))
    (list :resolved resolved
          :tree tree
          :context context
          :sink sink
          :provider provider
          :host (test-make-bootstrap-host
                 :context context
                 :profile-plugin-tree tree))))

(defun orchestration-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defun orchestration-write-core-profile (directory workspace)
  (let ((profile (merge-pathnames "orchestration-core.sexp" directory)))
    (m24-write-file
     profile
     (format nil "(:id \"orchestration-core\" :configuration (:workspace-root ~S :workspace-directory ~S) :bundles (:core-base :core-orchestration) :plugins ((:id :core/skills :plugin :core/skills :config (:skill-directories (~S) :layer-name :orchestration :priority 5)) (:id :core/workflow :plugin :core/workflow :config (:workflow-directories (~S))) (:id :core/orchestration-scheduler :plugin :core/orchestration-scheduler :config (:max-concurrent 2 :policy :priority)) (:id :core/subagent-manager :plugin :core/subagent-manager :config (:max-active-subagents 3 :max-depth 1))))~%"
             (namestring workspace)
             (namestring workspace)
             (namestring (uiop:ensure-directory-pathname
                          (merge-pathnames "skills/" directory)))
             (namestring (uiop:ensure-directory-pathname
                          (merge-pathnames "workflows/" directory)))))
    profile))

(test orchestration-core-plugin-catalog-config-and-validation
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog))
         (bundle-ids (ailh-boot:core-plugin-catalog-bundle-ids catalog))
         (base (ailh-boot:core-plugin-bundle-assembly catalog
                                                      :bundles '(:core-base)))
         (assembly (ailh-boot:core-plugin-bundle-assembly
                    catalog :bundles '(:core-base :core-orchestration)))
         (workflow
           (ailh-boot:core-plugin-catalog-find-descriptor catalog
                                                           :core/workflow))
         (scheduler
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/orchestration-scheduler))
         (subagents
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/subagent-manager))
         (orchestration
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :core/orchestration)))
    (is (= 57 (length descriptor-ids)))
    (dolist (id '(:core/workflow :core/orchestration-scheduler
                  :core/subagent-manager :core/orchestration))
      (is (member id descriptor-ids :test #'eq)))
    (is (member :core-orchestration bundle-ids :test #'eq))
    (is (= 36 (length (getf base :plugin-ids))))
    (is (getf assembly :ok))
    (dolist (id '(:core/workflow :core/orchestration-scheduler
                  :core/subagent-manager :core/orchestration))
      (is (member id (getf assembly :plugin-ids) :test #'eq)))
    (is (string= "ailh-workflow"
                 (ailh-kernel:plugin-descriptor-system workflow)))
    (is (string= "AILH-WORKFLOW:MAKE-WORKFLOW-REGISTRY-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory workflow)))
    (is (equal '((:id :workflow-registry :version "1.0")
                 (:id :workflow-service :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services workflow)))
    (is (string= "ailh-orchestration"
                 (ailh-kernel:plugin-descriptor-system scheduler)))
    (is (string= "AILH-ORCHESTRATION:MAKE-ORCHESTRATION-SCHEDULER-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory scheduler)))
    (is (equal '((:id :orchestration-scheduler :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services scheduler)))
    (is (string= "ailh-orchestration"
                 (ailh-kernel:plugin-descriptor-system subagents)))
    (is (string= "AILH-ORCHESTRATION:MAKE-SUBAGENT-MANAGER-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory subagents)))
    (is (equal '((:id :subagent-manager :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services subagents)))
    (is (equal '((:id :session-persistence :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-optional-services
                subagents)))
    (is (equal '((:id :agent-loop :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-services
                subagents)))
    (is (equal '(:core/agent-loop)
               (ailh-kernel:plugin-descriptor-required-dependencies subagents)))
    (is (equal '(:session-persistence)
               (ailh-kernel:plugin-descriptor-permissions subagents)))
    (is (string= "ailh-orchestration-runtime"
                 (ailh-kernel:plugin-descriptor-system orchestration)))
    (is (string= "AILH-ORCHESTRATION-RUNTIME:MAKE-ORCHESTRATION-RUNTIME-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory orchestration)))
    (is (equal '(:core/tool-registry :core/tool-executor :core/skills
                 :core/workflow :core/subagent-manager)
               (ailh-kernel:plugin-descriptor-required-dependencies orchestration)))
    (is (equal '((:id :tool-registry :contract-version "1.0")
                 (:id :tool-executor :contract-version "1.0")
                 (:id :skill-registry :contract-version "1.0")
                 (:id :skill-catalog :contract-version "1.0")
                 (:id :workflow-registry :contract-version "1.0")
                 (:id :subagent-manager :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-required-services
                orchestration)))
    (is (equal '((:id :session-persistence :contract-version "1.0"))
               (ailh-kernel:plugin-descriptor-optional-services
                orchestration)))
    (is (equal '((:id :orchestration-runtime :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services
                orchestration)))
    (is (typep (ailh-workflow:make-workflow-registry-core-plugin)
               'ailh-workflow:workflow-registry-core-plugin))
    (is (typep (ailh-orchestration:make-orchestration-scheduler-core-plugin)
               'ailh-orchestration:orchestration-scheduler-core-plugin))
    (is (typep (ailh-orchestration:make-subagent-manager-core-plugin)
               'ailh-orchestration:subagent-manager-core-plugin))
    (is (typep (ailh-orchestration-runtime:make-orchestration-runtime-core-plugin)
               'ailh-orchestration-runtime:orchestration-runtime-core-plugin))
    (let ((workflow-plugin (ailh-workflow:make-workflow-registry-core-plugin
                            :workflow-directories '()))
          (scheduler-plugin
            (ailh-orchestration:make-orchestration-scheduler-core-plugin
             :max-concurrent 2 :policy :priority))
          (subagent-plugin
            (ailh-orchestration:make-subagent-manager-core-plugin
             :max-active-subagents 3 :max-depth 1))
          (orchestration-plugin
            (ailh-orchestration-runtime:make-orchestration-runtime-core-plugin
             :register-tools-p nil)))
      (is (equal '() (plugin-config-value workflow-plugin :workflow-directories)))
      (is (= 2 (plugin-config-value scheduler-plugin :max-concurrent)))
      (is (eq :priority (plugin-config-value scheduler-plugin :policy)))
      (is (= 3 (plugin-config-value subagent-plugin :max-active-subagents)))
      (is (= 1 (plugin-config-value subagent-plugin :max-depth)))
      (is (null (plugin-config-value orchestration-plugin :register-tools-p))))
    (signals invalid-plugin-config-value
      (ailh-workflow:make-workflow-registry-core-plugin
       :workflow-directories 42))
    (signals invalid-plugin-config-value
      (ailh-orchestration:make-orchestration-scheduler-core-plugin
       :max-concurrent 0))
    (signals invalid-plugin-config-value
      (ailh-orchestration:make-orchestration-scheduler-core-plugin
       :policy :random))
    (signals invalid-plugin-config-value
      (ailh-orchestration:make-subagent-manager-core-plugin
       :max-active-subagents 0))
    (signals invalid-plugin-config-value
      (ailh-orchestration:make-subagent-manager-core-plugin
       :max-depth -1))
    (signals invalid-plugin-config-value
      (ailh-orchestration-runtime:make-orchestration-runtime-core-plugin
       :register-tools-p :maybe))
    (signals invalid-workflow
      (ailh-workflow:make-workflow-registry-core-plugin :registry 42))
    (signals invalid-orchestration-scheduler
      (ailh-orchestration:make-orchestration-scheduler-core-plugin
       :scheduler 42))
    (signals invalid-subagent
      (ailh-orchestration:make-subagent-manager-core-plugin :manager 42))
    (signals invalid-subagent
      (ailh-orchestration:make-subagent-manager-core-plugin :agent-loop 42))
    (signals invalid-subagent
      (make-subagent-manager :agent-loop 42))
    (signals invalid-subagent
      (make-subagent-manager :agent-loop nil))
    (signals ailh-orchestration:orchestration-error
      (ailh-orchestration-runtime:make-orchestration-runtime-core-plugin :runtime 42))))

(test orchestration-core-plugins-services-durable-events-and-runtime
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (skills-root (merge-pathnames "skills/" directory))
           (skill-dir (merge-pathnames "orchestration-skill/" skills-root))
           (workflows-root (merge-pathnames "workflows/" directory))
           (workflow-dir (merge-pathnames "orchestration-flow/" workflows-root))
           (profile nil)
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (ensure-directories-exist skill-dir)
      (ensure-directories-exist workflow-dir)
      (m24-write-file
       (merge-pathnames "skill.sexp" skill-dir)
       "(:id :orchestration-skill :name \"Orchestration Skill\" :description \"Plugin skill.\" :instructions \"Use orchestration skill.\" :keywords (:orchestration))")
      (m24-write-file
       (merge-pathnames "workflow.sexp" workflow-dir)
       "(:id :orchestration-flow :description \"Plugin workflow.\" :steps ((:id :step-one :prompt \"Run {{input}}\" :skill-id :orchestration-skill)))")
      (setf profile (orchestration-write-core-profile directory workspace))
      (unwind-protect
           (let* ((fixture
                    (orchestration-build-host
                     directory profile
                     :provider-responses (list "workflow result")))
                  (context (getf fixture :context))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host)))
                  (report (test-activate-plugin-tree host :start t)))
             (is (getf report :ok))
             (dolist (id '(:core/skills :core/workflow :core/orchestration-scheduler
                           :core/subagent-manager :core/orchestration))
               (is (member id (getf report :loaded-plugin-ids) :test #'eq)))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel))
                    (skill-registry
                      (ailh-kernel:service-registry-resolve
                       services :skill-registry))
                    (skill-catalog
                      (ailh-kernel:service-registry-resolve
                       services :skill-registry))
                    (workflow-registry
                      (ailh-kernel:service-registry-resolve
                       services :workflow-registry))
                    (workflow-service
                      (ailh-kernel:service-registry-resolve
                       services :workflow-service))
                    (scheduler
                      (ailh-kernel:service-registry-resolve
                       services :orchestration-scheduler))
                    (subagent-manager
                      (ailh-kernel:service-registry-resolve
                       services :subagent-manager))
                    (orchestration-runtime
                      (ailh-kernel:service-registry-resolve
                       services :orchestration-runtime))
                    (tools-registry
                      (ailh-kernel:service-registry-resolve
                       services :tool-registry))
                    (tool-executor
                      (ailh-kernel:service-registry-resolve
                       services :tool-executor)))
               (declare (ignore skill-catalog))
               (is (typep skill-registry 'ailh-skills:skill-registry))
               (is (eq skill-registry
                       (ailh-skills:context-skill-registry context)))
               (is (not (null (ailh-skills:skill-registry-find
                               skill-registry :orchestration-skill))))
               (let ((catalog (ailh-skills:context-skill-catalog context)))
                 (is (typep catalog 'ailh-skills:skill-catalog))
                 (is (not (null (ailh-skills:skill-catalog-find
                                 catalog :orchestration-skill)))))
               (is (typep workflow-registry 'ailh-workflow:workflow-registry))
               (is (eq workflow-registry
                       (context-resolve-service context :workflow-registry)))
               (is (not (null (ailh-workflow:workflow-registry-find
                               workflow-registry :orchestration-flow))))
               (is (typep workflow-service 'ailh-workflow:workflow-service))
               (is (eq workflow-service
                       (context-resolve-service context :workflow-service)))
               (is (typep scheduler
                          'ailh-orchestration:orchestration-scheduler))
               (is (eq scheduler
                       (context-resolve-service context :orchestration-scheduler)))
               (is (typep subagent-manager
                          'ailh-orchestration:subagent-manager))
               (is (eq subagent-manager
                       (context-resolve-service context :subagent-manager)))
               (is (= 3 (ailh-orchestration:subagent-manager-max-active-subagents
                         subagent-manager)))
               (is (= 1 (ailh-orchestration:subagent-manager-max-depth
                         subagent-manager)))
               (is (member :local
                           (ailh-orchestration:subagent-provider-ids
                            (ailh-orchestration:subagent-manager-providers
                             subagent-manager))
                           :test #'eq))
               (is (typep orchestration-runtime
                          'ailh-orchestration-runtime:orchestration-runtime))
               (is (eq orchestration-runtime
                       (context-resolve-service context :orchestration-runtime)))
               (let ((catalog (ailh-skills:context-skill-catalog context)))
                 (is (eq catalog
                         (ailh-orchestration-runtime:orchestration-runtime-skill-catalog
                          orchestration-runtime)))
                 (is (eq workflow-registry
                         (ailh-orchestration-runtime:orchestration-runtime-workflow-registry
                          orchestration-runtime)))
                 (is (eq subagent-manager
                         (ailh-orchestration-runtime:orchestration-runtime-subagent-manager
                          orchestration-runtime))))
               (dolist (tool-id (ailh-orchestration-runtime:orchestration-tool-ids))
                 (is (not (null (ailh-tools:tool-registry-find
                                 tools-registry tool-id))))
                 (is (not (null (ailh-tools:tool-executor-find
                                 tool-executor tool-id))))
                 (is (not (null (ailh-tools:tool-executor-find-permission
                                 tool-executor tool-id)))))
               (let ((health (ailh-boot:bootstrap-host-health host)))
                 (is (getf health :ok))
                 (dolist (entry (getf (getf health :kernel-health) :plugins))
                   (is (eq :healthy (getf entry :health)))))
               (let ((entries (recording-diagnostics-entries sink)))
                 (dolist (service-id '(:skill-registry :workflow-registry
                                       :orchestration-scheduler
                                       :subagent-manager
                                       :orchestration-runtime))
                   (is (some (lambda (entry)
                               (let ((data (getf entry :data)))
                                 (or (eq service-id (getf data :service-id))
                                     (member service-id
                                             (getf data :service-ids)
                                             :test #'eq))))
                             entries))))
               ;; Scheduler service runs durable task graphs and projections
               ;; remain readable after reopening the session service handle.
               (let* ((session-service
                        (ailh-kernel:service-registry-resolve
                         services :session-persistence))
                      (handle
                        (ailh-session:session-service-open-handle
                         session-service "orchestration-task-session" :mode :write)))
                 (unwind-protect
                      (let* ((store (ailh-orchestration:make-task-store
                                     :handle handle)))
                        (ailh-orchestration:task-store-create
                         store :id "low" :title "Low priority" :metadata '(:priority 0))
                        (ailh-orchestration:task-store-create
                         store :id "high" :title "High priority" :metadata '(:priority 10))
                        (is (equal '("high" "low")
                                   (mapcar #'ailh-orchestration:task-id
                                           (ailh-orchestration:scheduler-plan
                                            scheduler store))))
                        (let ((summary
                                (ailh-orchestration:scheduler-run-wave
                                 scheduler store
                                 (lambda (task execution-context)
                                   (declare (ignore execution-context))
                                   (format nil "done-~A"
                                           (ailh-orchestration:task-id task))))))
                          (is (= 2 (getf summary :scheduled)))
                          (is (= 1 (length (ailh-orchestration:scheduler-history
                                            scheduler))))
                          (is (equal '("high" "low")
                                     (mapcar (lambda (result)
                                               (getf result :task-id))
                                             (getf summary :results)))))
                        (is (= 2 (length (ailh-orchestration:task-projection handle)))))
                   (ailh-session:session-handle-close handle))
                 (let* ((reader
                          (ailh-session:session-service-open-handle
                           session-service "orchestration-task-session" :mode :read)))
                   (unwind-protect
                        (is (= 2 (length (ailh-orchestration:task-projection
                                          reader))))
                     (ailh-session:session-handle-close reader))))
               ;; Workflow registry workflow executes with durable events through
               ;; the plugin skill registry.
               (let* ((session-service
                        (ailh-kernel:service-registry-resolve
                         services :session-persistence))
                      (handle
                        (ailh-session:session-service-open-handle
                         session-service "orchestration-workflow-session" :mode :write))
                      (workflow
                        (ailh-workflow:workflow-registry-find
                         workflow-registry :orchestration-flow)))
                 (unwind-protect
                      (let ((result
                              (ailh-workflow:run-workflow
                               workflow
                               :input "research"
                               :event-log handle
                               :run-id "orchestration-run"
                               :skill-registry skill-registry
                               :agent-factory
                               (lambda (step prompt)
                                 (declare (ignore step prompt))
                                 (make-standalone-agent :context context
                                             :provider-id :fake
                                             :model "fake-model"
                                             :max-turns 1)))))
                        (is (eq :completed
                                (ailh-workflow:workflow-run-result-stop-reason
                                 result)))
                        (is (string= "workflow result"
                                     (ailh-workflow:workflow-run-result-final-output
                                      result)))
                        (let ((runs
                                (ailh-workflow:project-workflow-runs handle)))
                          (is (= 1 (length runs)))
                          (is (string= "orchestration-run"
                                       (getf (first runs) :run-id)))
                          (is (eq :completed
                                  (getf (first runs) :status)))))
                   (ailh-session:session-handle-close handle))
                 (let* ((reader
                          (ailh-session:session-service-open-handle
                           session-service "orchestration-workflow-session" :mode :read)))
                   (unwind-protect
                        (is (= 1 (length (ailh-workflow:project-workflow-runs
                                          reader))))
                     (ailh-session:session-handle-close reader))))
               ;; Runtime assembly resolves plugin orchestration services.
               (setf runtime
                     (make-runtime
                      :context context
                      :service-registry services
                      :config
                      (make-runtime-config
                       :id "orchestration-runtime"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace))))
               (is (eq orchestration-runtime (runtime-orchestration runtime)))
               (is (eq workflow-registry (ailh-services:runtime-workflow-registry runtime)))
               (is (eq subagent-manager (runtime-subagent-manager runtime)))
               (is (eq skill-registry (ailh-services:runtime-skill-registry runtime)))
               (is (member "ORCHESTRATION-FLOW"
                           (getf (getf (runtime-orchestration-report runtime)
                                       :workflows)
                                 :ids)
                           :test #'string=))
               (runtime-close runtime)
               (setf runtime nil)
               ;; Stopping the orchestration runtime plugin removes only its
               ;; service, binding, and contributed tool registrations.
               (ailh-kernel:kernel-stop-plugin kernel :core/orchestration)
               (is (null (ailh-kernel:service-registry-find
                          services :orchestration-runtime)))
               (is (not (context-service-present-p context :orchestration-runtime)))
               (dolist (tool-id (ailh-orchestration-runtime:orchestration-tool-ids))
                 (is (null (ailh-tools:tool-registry-find tools-registry tool-id)))
                 (is (null (ailh-tools:tool-executor-find tool-executor tool-id)))
                 (is (null (ailh-tools:tool-executor-find-permission
                            tool-executor tool-id))))
               (is (not (null (ailh-kernel:service-registry-find
                               services :workflow-registry))))
               (ailh-kernel:kernel-start-plugin kernel :core/orchestration)
               (is (not (null (ailh-kernel:service-registry-find
                               services :orchestration-runtime))))
               (is (context-service-present-p context :orchestration-runtime))
               ;; Stop/start workflow, subagent manager, and skills plugins.
               (ailh-kernel:kernel-stop-plugin kernel :core/orchestration)
               (ailh-kernel:kernel-stop-plugin kernel :core/workflow)
               (is (null (ailh-kernel:service-registry-find
                          services :workflow-registry)))
               (is (not (context-service-present-p context :workflow-registry)))
               (ailh-kernel:kernel-stop-plugin kernel :core/subagent-manager)
               (is (null (ailh-kernel:service-registry-find
                          services :subagent-manager)))
               (is (not (context-service-present-p context :subagent-manager)))
               (ailh-kernel:kernel-stop-plugin kernel :core/skills)
               (is (null (ailh-kernel:service-registry-find
                          services :skill-registry)))
               (is (not (context-service-present-p context :skill-catalog)))
               (ailh-kernel:kernel-start-plugin kernel :core/skills)
               (ailh-kernel:kernel-start-plugin kernel :core/subagent-manager)
               (ailh-kernel:kernel-start-plugin kernel :core/workflow)
               (ailh-kernel:kernel-start-plugin kernel :core/orchestration)
               (is (not (null (ailh-workflow:workflow-registry-find
                               (ailh-kernel:service-registry-resolve
                                services :workflow-registry)
                               :orchestration-flow))))
               (is (not (null (ailh-skills:skill-catalog-find
                               (ailh-skills:context-skill-catalog context)
                               :orchestration-skill))))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (dolist (id '(:skill-registry :workflow-registry
                             :orchestration-scheduler :subagent-manager
                             :orchestration-runtime))
                 (is (null (ailh-kernel:service-registry-find services id))))
               (dolist (id '(:skill-catalog :workflow-registry
                             :orchestration-scheduler :subagent-manager
                             :orchestration-runtime))
                 (is (not (context-service-present-p context id))))))
        (when runtime (ignore-errors (runtime-close runtime)))
        (orchestration-shutdown-host host)))))

(test orchestration-core-plugin-optional-disable-and-service-driven-runtime
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "orchestration-disabled.sexp" directory))
           (host nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"orchestration-disabled\" :configuration (:workspace-root ~S :workspace-directory ~S) :bundles (:core-base :core-orchestration) :plugins ((:id :core/orchestration-scheduler :plugin :core/orchestration-scheduler :disabled t) (:id :core/orchestration :plugin :core/orchestration :disabled t)))~%"
               (namestring workspace) (namestring workspace)))
      (unwind-protect
           (let* ((fixture (orchestration-build-host directory profile))
                  (context (getf fixture :context))
                  (host (setf host (getf fixture :host)))
                  (report (test-activate-plugin-tree host :start t)))
             (is (getf report :ok))
             (is (not (member :core/orchestration-scheduler
                              (getf report :loaded-plugin-ids) :test #'eq)))
             (is (not (member :core/orchestration
                              (getf report :loaded-plugin-ids) :test #'eq)))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (ailh-kernel:kernel-service-registry kernel)))
               (is (null (ailh-kernel:service-registry-find
                          services :orchestration-scheduler)))
               (is (not (context-service-present-p context :orchestration-scheduler)))
               (is (null (ailh-kernel:service-registry-find
                          services :orchestration-runtime)))
               (is (not (context-service-present-p context :orchestration-runtime)))
               (is (not (null (ailh-kernel:service-registry-find
                               services :skill-registry))))
               ;; Disabling the orchestration plugin removes the
               ;; :ORCHESTRATION-RUNTIME service; runtime assembly remains
               ;; service-driven and does not synthesize an orchestration
               ;; facade or its tool contributions.
               (setf runtime
                     (make-runtime
                      :context context
                      :service-registry services
                      :config
                      (make-runtime-config
                       :id "orchestration-runtime-fallback"
                       :workspace-root (namestring workspace)
                       :workspace-directory (namestring workspace))))
               (is (null (runtime-orchestration runtime)))
               (is (null (ailh-services:runtime-workflow-registry runtime)))
               (is (null (runtime-subagent-manager runtime)))
               (dolist (tool-id (ailh-orchestration-runtime:orchestration-tool-ids))
                 (is (null (ailh-tools:tool-registry-find
                            (runtime-tool-registry runtime) tool-id))))
               (runtime-close runtime)
               (setf runtime nil)
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)))
        (when runtime (ignore-errors (runtime-close runtime)))
        (orchestration-shutdown-host host)))))

(defclass orchestration-plugin-test-mock-runtime ()
  ()
  (:documentation "Protocol-only runtime for subagent manager plugin tests."))

(defmethod agent-runtime-run ((runtime orchestration-plugin-test-mock-runtime)
                              &key max-turns hooks cancellation-token
                                (initial-turn 1))
  (declare (ignore runtime max-turns hooks cancellation-token initial-turn))
  :mock-protocol-result)

(defclass orchestration-plugin-test-mock-agent-loop (ailh-agent-runtime:agent-loop)
  ((build-calls :initform '()
                :accessor orchestration-plugin-test-build-calls)
   (run-calls :initform '()
              :accessor orchestration-plugin-test-run-calls)))

(defmethod ailh-agent-runtime:agent-loop-build-runtime
    ((loop orchestration-plugin-test-mock-agent-loop) &rest arguments)
  (push (copy-list arguments) (orchestration-plugin-test-build-calls loop))
  (make-instance 'orchestration-plugin-test-mock-runtime))

(defmethod ailh-agent-runtime:agent-loop-run
    ((loop orchestration-plugin-test-mock-agent-loop) runtime
     &key max-turns hooks cancellation-token (initial-turn 1))
  (declare (ignore runtime hooks cancellation-token initial-turn))
  (push (list :max-turns max-turns) (orchestration-plugin-test-run-calls loop))
  (make-instance 'agent-run-result
                 :stop-reason :completed
                 :turns 1
                 :final-message (make-assistant-message "plugin mock output")
                 :last-response :mock-response))

(test orchestration-subagent-manager-resolves-agent-loop-service-and-fails-closed
  ;; Missing :agent-loop service leaves the plugin waiting without publishing
  ;; a subagent manager.
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (plugin (ailh-orchestration:make-subagent-manager-core-plugin)))
    (unwind-protect
         (progn
           (ailh-kernel:kernel-register-plugin kernel plugin)
           (ailh-kernel:kernel-start kernel)
           (is (eq :resolved (ailh-kernel:plugin-state plugin)))
           (is (null (ailh-kernel:service-registry-find
                      (ailh-kernel:kernel-service-registry kernel)
                      :subagent-manager)))
           (is (not (context-service-present-p context :subagent-manager))))
      (ignore-errors (ailh-kernel:kernel-stop kernel))))
  ;; A malformed :agent-loop service fails closed during plugin startup.
  (let* ((context (make-context))
         (kernel (make-kernel :context context))
         (plugin (ailh-orchestration:make-subagent-manager-core-plugin)))
    (unwind-protect
         (progn
           (ailh-kernel:service-registry-register
            (ailh-kernel:kernel-service-registry kernel)
            :agent-loop
            :value 42
            :contract-version "1.0")
           (ailh-kernel:kernel-register-plugin kernel plugin)
           (signals invalid-subagent (ailh-kernel:kernel-start kernel))
           (is (null (ailh-kernel:service-registry-find
                      (ailh-kernel:kernel-service-registry kernel)
                      :subagent-manager))))
      (ignore-errors (ailh-kernel:kernel-stop kernel))))
  ;; The resolved :agent-loop service is injected into the manager and drives
  ;; managed subagent execution.
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (kernel (make-kernel :context context))
         (mock-loop (make-instance 'orchestration-plugin-test-mock-agent-loop))
         (loop-plugin
           (ailh-agent-runtime:make-agent-loop-core-plugin :loop mock-loop))
         (subagent-plugin
           (ailh-orchestration:make-subagent-manager-core-plugin)))
    (setf (context-diagnostics-sink context) sink)
    (unwind-protect
         (progn
           (ailh-kernel:kernel-register-plugin kernel loop-plugin)
           (ailh-kernel:kernel-register-plugin kernel subagent-plugin)
           (ailh-kernel:kernel-start kernel)
           (let* ((services (ailh-kernel:kernel-service-registry kernel))
                  (manager (ailh-kernel:service-registry-resolve
                            services :subagent-manager)))
             (is (eq mock-loop
                     (ailh-orchestration::subagent-manager-agent-loop
                      manager)))
             (let* ((spec (make-standalone-subagent
                           :id :worker
                           :provider-id :fake
                           :model "test-model"))
                    (handle (subagent-manager-spawn
                             manager "worker" "work" spec
                             :parent-context context))
                    (result (subagent-wait handle)))
               (is (eq :ok (subagent-run-result-status result)))
               (is (string= "plugin mock output"
                            (subagent-run-result-output result)))
               (is (= 1 (length (orchestration-plugin-test-build-calls
                                 mock-loop))))
               (is (= 1 (length (orchestration-plugin-test-run-calls
                                 mock-loop)))))))
      (ignore-errors (ailh-kernel:kernel-stop kernel)))))

(test replacing-orchestration-dependency-provider-rebuilds-runtime
  (let ((kernel (make-kernel)))
    (unwind-protect
         (let* ((old-registry (ailh-tools:make-tool-registry))
                (old-executor (ailh-tools:make-tool-executor))
                (old-skill-registry (ailh-skills:make-skill-registry))
                (old-skill-catalog (ailh-skills:make-skill-catalog))
                (old-workflow-registry (ailh-workflow:make-workflow-registry))
                (old-subagent-manager
                  (ailh-orchestration:make-subagent-manager))
                (provider
                  (make-service-activation-plugin
                   :dependency-provider
                   :provided-services
                   `((:id :tool-registry :value ,old-registry)
                     (:id :tool-executor :value ,old-executor)
                     (:id :skill-registry :value ,old-skill-registry)
                     (:id :skill-catalog :value ,old-skill-catalog)
                     (:id :workflow-registry :value ,old-workflow-registry)
                     (:id :subagent-manager :value ,old-subagent-manager))))
                (runtime-plugin
                  (ailh-orchestration-runtime:make-orchestration-runtime-core-plugin
                   :id :test/orchestration-runtime))
                (new-executor (ailh-tools:make-tool-executor))
                (new-subagent-manager
                  (ailh-orchestration:make-subagent-manager))
                (replacement
                  (make-service-activation-plugin
                   :dependency-provider
                   :provided-services
                   `((:id :tool-registry :value ,old-registry)
                     (:id :tool-executor :value ,new-executor)
                     (:id :skill-registry :value ,old-skill-registry)
                     (:id :skill-catalog :value ,old-skill-catalog)
                     (:id :workflow-registry :value ,old-workflow-registry)
                     (:id :subagent-manager :value ,new-subagent-manager)))))
           (kernel-register-plugin kernel provider)
           (kernel-register-plugin kernel runtime-plugin)
           (kernel-start kernel)
           (let* ((context (kernel-context kernel))
                  (old-runtime (context-resolve-service
                                context :orchestration-runtime)))
             (is (eq old-registry
                     (ailh-orchestration-runtime:orchestration-runtime-tool-registry
                      old-runtime)))
             (is (eq old-executor
                     (ailh-orchestration-runtime:orchestration-runtime-tool-executor
                      old-runtime)))
             (is (eq old-subagent-manager
                     (ailh-orchestration-runtime:orchestration-runtime-subagent-manager
                      old-runtime)))
             (is (eq replacement
                     (kernel-replace-plugin kernel
                                            :dependency-provider
                                            replacement)))
             (let ((new-runtime (context-resolve-service
                                 context :orchestration-runtime)))
               (is (not (eq old-runtime new-runtime)))
               (is (eq new-executor
                       (ailh-orchestration-runtime:orchestration-runtime-tool-executor
                        new-runtime)))
               (is (eq new-subagent-manager
                       (ailh-orchestration-runtime:orchestration-runtime-subagent-manager
                        new-runtime)))
               (is (member (plugin-state runtime-plugin)
                           '(:activated))))))
      (ignore-errors (kernel-stop kernel)))))
