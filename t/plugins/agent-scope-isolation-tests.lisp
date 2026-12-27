(in-package #:ailh-tests)

(in-suite :ailh-agent-scope-isolation)

(defclass scope-test-prompt-registry (prompt-section-registry)
  ((scoped-count :initform 0 :accessor scope-test-prompt-registry-scoped-count)
   (last-scoped :initform nil :accessor scope-test-prompt-registry-last-scoped)))

(defmethod prompt-registry-for-scope
    ((registry scope-test-prompt-registry) scope)
  (let ((result (make-instance 'scope-test-prompt-registry :scope scope)))
    (dolist (section (prompt-registry-sections registry :include-scoped-p nil))
      (prompt-registry-register result section))
    (incf (scope-test-prompt-registry-scoped-count registry))
    (setf (scope-test-prompt-registry-last-scoped registry) result)
    result))

(defclass scope-test-provider-registry (provider-registry)
  ((scoped-count :initform 0 :accessor scope-test-provider-registry-scoped-count)
   (last-scoped :initform nil :accessor scope-test-provider-registry-last-scoped)))

(defmethod provider-registry-for-scope
    ((registry scope-test-provider-registry) scope)
  (let ((result (make-instance 'scope-test-provider-registry :scope scope)))
    (dolist (provider (provider-registry-providers registry))
      (provider-registry-register result provider))
    (incf (scope-test-provider-registry-scoped-count registry))
    (setf (scope-test-provider-registry-last-scoped registry) result)
    result))

(defclass scope-test-skill-catalog (skill-catalog)
  ((scoped-count :initform 0 :accessor scope-test-skill-catalog-scoped-count)
   (last-scoped :initform nil :accessor scope-test-skill-catalog-last-scoped)))

(defmethod skill-catalog-for-scope
    ((catalog scope-test-skill-catalog) scope)
  (let ((result (make-instance 'scope-test-skill-catalog
                               :scope scope
                               :registry (make-skill-registry :scope scope))))
    (incf (scope-test-skill-catalog-scoped-count catalog))
    (setf (scope-test-skill-catalog-last-scoped catalog) result)
    result))

(defclass scope-test-tool-registry (tool-registry)
  ((scoped-count :initform 0 :accessor scope-test-tool-registry-scoped-count)
   (last-scoped :initform nil :accessor scope-test-tool-registry-last-scoped)))

(defmethod tool-registry-for-scope
    ((registry scope-test-tool-registry) scope)
  (let ((result (make-instance 'scope-test-tool-registry :scope scope)))
    (dolist (definition
             (tool-registry-definitions registry :include-scoped-p nil))
      (tool-registry-register result definition))
    (incf (scope-test-tool-registry-scoped-count registry))
    (setf (scope-test-tool-registry-last-scoped registry) result)
    result))

(defclass scope-test-model-gateway (model-gateway)
  ((scoped-count :initform 0 :accessor scope-test-model-gateway-scoped-count)
   (last-scoped :initform nil :accessor scope-test-model-gateway-last-scoped)))

(defmethod model-gateway-for-context
    ((gateway scope-test-model-gateway) context provider-registry)
  (let ((result (make-instance 'scope-test-model-gateway
                               :name (model-gateway-name gateway)
                               :context context
                               :provider-registry provider-registry)))
    (incf (scope-test-model-gateway-scoped-count gateway))
    (setf (scope-test-model-gateway-last-scoped gateway) result)
    result))

(test runtime-scoped-components-use-capability-interfaces
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (provider (make-fake-provider :id :fake :responses (list "ok")))
           (provider-registry (make-instance 'scope-test-provider-registry))
           (prompt-registry (make-instance 'scope-test-prompt-registry))
           (skill-catalog (make-instance 'scope-test-skill-catalog
                                         :scope nil
                                         :registry (make-skill-registry)))
           (tool-registry (make-instance 'scope-test-tool-registry))
           (model-gateway (make-instance 'scope-test-model-gateway
                                         :name "scope-test-gateway"))
           (runtime nil))
      (ensure-directories-exist workspace)
      (provider-registry-register provider-registry provider)
      (install-provider-registry context provider-registry)
      (unwind-protect
           (let* ((config
                    (make-runtime-config
                     :id "scope-capability-interfaces"
                     :workspace-root (namestring workspace)
                     :workspace-directory (namestring workspace)))
                  (runtime
                    (setf runtime
                          (make-runtime
                           :context context
                           :config config
                           :service-registry
                           (make-test-runtime-services
                            context config
                            :start-managers nil
                            :prompt-registry prompt-registry
                            :tool-registry tool-registry
                            :model-gateway model-gateway
                            :skill-catalog skill-catalog))))
                  (agent
                    (runtime-create-agent
                     runtime
                     :provider-id :fake
                     :model "scoped-model"
                     :event-log (make-session-log)
                     :max-turns 1))
                  (agent-context (agent-context agent)))
             (is (= 1 (scope-test-prompt-registry-scoped-count prompt-registry)))
             (is (= 1 (scope-test-provider-registry-scoped-count provider-registry)))
             (is (= 1 (scope-test-skill-catalog-scoped-count skill-catalog)))
             (is (= 1 (scope-test-tool-registry-scoped-count tool-registry)))
             (is (= 1 (scope-test-model-gateway-scoped-count model-gateway)))
             (is (typep (context-prompt-registry agent-context)
                        'scope-test-prompt-registry))
             (is (typep (context-provider-registry agent-context)
                        'scope-test-provider-registry))
             (is (typep (agent-tool-registry agent)
                        'scope-test-tool-registry))
             (is (typep (context-model-gateway agent-context)
                        'scope-test-model-gateway))
             (is (eq (context-skill-registry agent-context)
                     (skill-catalog-registry
                      (scope-test-skill-catalog-last-scoped skill-catalog)))))
        (when runtime
          (ailh-kernel:with-cleanup-errors-ignored
            (runtime-close runtime)))))))

(test runtime-per-agent-scope-preset-isolation-and-disposal
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (base-provider (make-fake-provider :id :base :responses (list "base")))
           (root-provider
             (make-fake-provider :id :shared
                                 :responses (list "agent-b-answer"
                                                  "agent-b-after-dispose")))
           (scoped-provider
             (make-fake-provider :id :shared
                                 :responses (list "agent-a-answer")))
           (root-tool (make-tool-definition :id :shared-tool
                                            :description "Root shared tool."))
           (override-tool (make-tool-definition :id :shared-tool
                                                :description "Agent A tool override."))
           (tool-a (make-tool-definition :id :tool-a :description "Tool A."))
           (tool-b (make-tool-definition :id :tool-b :description "Tool B."))
           (root-prompt (make-prompt-section :name :shared-prompt
                                             :content "Root shared prompt marker."))
           (override-prompt (make-prompt-section :name :shared-prompt
                                                 :content "Agent A prompt override."))
           (prompt-b (make-prompt-section :name :prompt-b
                                          :content "Agent B prompt marker."))
           (root-skill (make-skill :id :shared-skill
                                   :name "Shared Skill"
                                   :instructions "Shared skill instructions."))
           (skill-a (make-skill :id :skill-a
                                :name "Skill A"
                                :instructions "Skill A instructions."))
           (skill-b (make-skill :id :skill-b
                                :name "Skill B"
                                :instructions "Skill B instructions."))
           (root-scope (make-scope :name :isolation-root))
           (runtime nil)
           (agent-a nil)
           (agent-b nil))
      (ensure-directories-exist workspace)
      (install-provider-registry
       context (make-provider-registry :providers (list base-provider)))
      (scope-register root-scope :tool :shared-tool root-tool)
      (scope-register root-scope :prompt :shared-prompt root-prompt)
      (scope-register root-scope :skill :shared-skill root-skill)
      (scope-register root-scope :provider :shared root-provider)
      (unwind-protect
           (let* ((config
                    (make-runtime-config
                     :id "isolation-runtime"
                     :workspace-root (namestring workspace)
                     :workspace-directory (namestring workspace)))
                  (runtime
                    (setf runtime
                          (make-runtime
                           :context context
                           :scope root-scope
                           :config config
                           :service-registry
                           (make-test-runtime-services
                            context config
                            :services '(:orchestration)
                            :start-managers nil))))
                  (preset-a
                    (ailh-services:make-agent-preset
                     :id :isolation-preset-a
                     :system-prompt "Preset A system prompt."
                     :provider-id :shared
                     :model "model-a"
                     :max-turns 2
                     :temperature 0.2
                     :max-tokens 512
                     :tool-definitions (list override-tool tool-a)
                     :prompt-sections (list override-prompt)
                     :skills (list skill-a)
                     :providers (list scoped-provider)))
                  (preset-b
                    (ailh-services:make-agent-preset
                     :id :isolation-preset-b
                     :system-prompt "Preset B system prompt."
                     :provider-id :shared
                     :model "model-b"
                     :max-turns 4
                     :tool-definitions (list tool-b)
                     :prompt-sections (list prompt-b)
                     :skills (list skill-b))))
             (setf agent-a
                   (runtime-create-agent
                    runtime
                    :provider-id nil
                    :model nil
                    :event-log (make-session-log)
                    :preset preset-a))
             (setf agent-b
                   (runtime-create-agent
                    runtime
                    :event-log (make-session-log)
                    :preset preset-b
                    :preset-overrides (list :system-prompt
                                            "Overridden B system prompt."
                                            :model "explicit-b-model"
                                            :max-turns 3)))
             (is (not (eq root-scope (agent-scope agent-a))))
             (is (not (eq root-scope (agent-scope agent-b))))
             (is (not (eq (agent-scope agent-a) (agent-scope agent-b))))
             (is (eq root-scope (scope-parent (agent-scope agent-a))))
             (is (eq root-scope (scope-parent (agent-scope agent-b))))
             (is (not (eq (agent-context agent-a) (agent-context agent-b))))
             (is (eq context (context-parent (agent-context agent-a))))
             (is (eq context (context-parent (agent-context agent-b))))
             (is (eq :shared (agent-provider-id agent-a)))
             (is (string= "model-a" (agent-model agent-a)))
             (is (string= "explicit-b-model" (agent-model agent-b)))
             (is (= 2 (agent-max-turns agent-a)))
             (is (= 3 (agent-max-turns agent-b)))
             (is (= 0.2 (agent-temperature agent-a)))
             (is (= 512 (agent-max-tokens agent-a)))
             ;; Root and preset contributions resolve in the agent child scope.
             (is (eq root-provider
                     (provider-registry-find
                      (context-provider-registry (agent-context agent-b))
                      :shared)))
             (is (eq scoped-provider
                     (provider-registry-find
                      (context-provider-registry (agent-context agent-a))
                      :shared)))
             (let ((tool-a-def
                     (tool-registry-find (agent-tool-registry agent-a)
                                         :shared-tool))
                   (tool-b-def
                     (tool-registry-find (agent-tool-registry agent-b)
                                         :shared-tool))
                   (tools-a
                     (mapcar #'tool-definition-id
                             (agent-runtime-tool-definitions agent-a)))
                   (tools-b
                     (mapcar #'tool-definition-id
                             (agent-runtime-tool-definitions agent-b))))
               (is (string= "Agent A tool override."
                            (tool-definition-description tool-a-def)))
               (is (string= "Root shared tool."
                            (tool-definition-description tool-b-def)))
               (is (member :tool-a tools-a))
               (is (member :shared-skill
                           (skill-registry-ids
                            (context-skill-registry (agent-context agent-a)))))
               (is (not (member :tool-a tools-b)))
               (is (member :tool-b tools-b))
               (is (not (member :tool-b tools-a))))
             (is (eq skill-a
                     (skill-registry-find
                      (context-skill-registry (agent-context agent-a))
                      :skill-a)))
             (is (null (skill-registry-find
                        (context-skill-registry (agent-context agent-a))
                        :skill-b)))
             (is (eq skill-b
                     (skill-registry-find
                      (context-skill-registry (agent-context agent-b))
                      :skill-b)))
             (is (null (skill-registry-find
                        (context-skill-registry (agent-context agent-b))
                        :skill-a)))
             (let ((result-a nil)
                   (result-b nil))
               (if (platform-threading-supported-p)
                   (let* ((thread-a
                            (spawn-thread (lambda ()
                                            (setf result-a
                                                  (run-agent agent-a :max-turns 2)))))
                          (thread-b
                            (spawn-thread (lambda ()
                                            (setf result-b
                                                  (run-agent agent-b :max-turns 3))))))
                     (join-thread thread-a)
                     (join-thread thread-b))
                   (progn
                     (setf result-a (run-agent agent-a :max-turns 2)
                           result-b (run-agent agent-b :max-turns 3))))
               (is (eq :completed (agent-run-result-stop-reason result-a)))
               (is (eq :completed (agent-run-result-stop-reason result-b)))
               (is (string= "agent-a-answer"
                            (message-content
                             (agent-run-result-final-message result-a))))
               (is (string= "agent-b-answer"
                            (message-content
                             (agent-run-result-final-message result-b))))
               (let* ((request-a (getf (first (fake-provider-calls scoped-provider))
                                       :request))
                      (request-b (getf (first (fake-provider-calls root-provider))
                                       :request))
                      (system-a (e2e-request-system-message request-a))
                      (system-b (e2e-request-system-message request-b)))
                 (is (search "Preset A system prompt."
                             (message-content system-a)))
                 (is (search "Agent A prompt override."
                             (message-content system-a)))
                 (is (not (search "Root shared prompt marker."
                                  (message-content system-a))))
                 (is (not (search "Agent B prompt marker."
                                  (message-content system-a))))
                 (is (search "Overridden B system prompt."
                             (message-content system-b)))
                 (is (not (search "Preset B system prompt."
                                  (message-content system-b))))
                 (is (search "Root shared prompt marker."
                             (message-content system-b)))
                 (is (search "Agent B prompt marker."
                             (message-content system-b)))
                 (is (not (search "Agent A prompt override."
                                  (message-content system-b))))
                 (is (member :tool-a (e2e-request-tool-ids request-a)))
                 (is (not (member :tool-b (e2e-request-tool-ids request-a))))
                 (is (member :tool-b (e2e-request-tool-ids request-b)))
                 (is (not (member :tool-a (e2e-request-tool-ids request-b)))))
             (is (= 2 (length (ailh-services:runtime-agents runtime))))
             (is (not (ailh-agent:agent-disposed-p agent-a)))
             (is (not (ailh-agent:agent-disposed-p agent-b)))
             ;; Disposing one agent releases its owned scope/context only.
             (is (eq agent-a (ailh-agent:dispose-agent agent-a)))
             (is (ailh-agent:agent-disposed-p agent-a))
             (is (scope-disposed-p (agent-scope agent-a)))
             (is (context-disposed-p (agent-context agent-a)))
             (is (not (scope-disposed-p root-scope)))
             (is (not (scope-disposed-p (agent-scope agent-b))))
             (is (not (context-disposed-p (agent-context agent-b))))
             (is (not (ailh-agent:agent-disposed-p agent-b)))
             (is (eq agent-a (ailh-agent:dispose-agent agent-a)))
             (signals ailh-agent:agent-disposed
               (run-agent agent-a :max-turns 1))
             ;; Event history survives disposal.
             (is (plusp (session-log-length (agent-event-log agent-a))))
             (let* ((result-b2 (run-agent agent-b :max-turns 3))
                    (call-b2 (second (fake-provider-calls root-provider))))
               (is (eq :completed (agent-run-result-stop-reason result-b2)))
               (is (string= "agent-b-after-dispose"
                            (message-content
                             (agent-run-result-final-message result-b2))))
               (is (search "Agent B prompt marker."
                           (message-content
                            (e2e-request-system-message
                             (getf call-b2 :request))))))
             ;; Runtime close disposes remaining tracked agents.
             (runtime-close runtime)
             (is (ailh-agent:agent-disposed-p agent-b))
             (is (scope-disposed-p (agent-scope agent-b)))
             (is (context-disposed-p (agent-context agent-b)))
             (is (null (ailh-services:runtime-agents runtime)))
             (setf runtime nil))
        (when agent-a
          (ignore-errors (ailh-agent:dispose-agent agent-a)))
        (when agent-b
          (ignore-errors (ailh-agent:dispose-agent agent-b)))
        (when runtime (ignore-errors (runtime-close runtime)))
        (ignore-errors (scope-dispose root-scope)))))))

(test agent-preset-layering-validation-and-data-roundtrip
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (provider (make-fake-provider :id :fake :responses (list "ok")))
           (tool (make-tool-definition :id :preset-tool
                                       :description "Preset tool."))
           (prompt (make-prompt-section :name :preset-prompt
                                        :content "Preset prompt marker."))
           (skill (make-skill :id :preset-skill
                              :name "Preset Skill"
                              :instructions "Preset skill instructions."))
           (runtime nil))
      (ensure-directories-exist workspace)
      (install-provider-registry
       context (make-provider-registry :providers (list provider)))
      (signals invalid-runtime-config
        (ailh-services:make-agent-preset :max-turns 0))
      (signals invalid-runtime-config
        (ailh-services:make-agent-preset :temperature -1))
      (signals invalid-runtime-config
        (ailh-services:make-agent-preset :tool-definitions (list :not-a-tool)))
      (signals invalid-runtime-config
        (ailh-services:make-agent-preset
         :tool-definitions (list tool tool)))
      (signals invalid-runtime-config
        (ailh-services:make-agent-preset :skills (list skill skill)))
      (let* ((preset
               (ailh-services:make-agent-preset
                :id :isolation-data-preset
                :system-prompt "Preset data prompt."
                :provider-id :fake
                :model "preset-model"
                :max-turns 5
                :temperature 0.4
                :max-tokens 256
                :streaming-p t
                :tool-definitions (list tool)
                :prompt-sections (list prompt)
                :skills (list skill)
                :metadata '(:owner "tests")))
             (data (ailh-services:agent-preset-data preset))
             (restored (ailh-services:agent-preset-from-data data)))
        (is (eq :isolation-data-preset (ailh-services:agent-preset-id restored)))
        (is (string= "Preset data prompt."
                     (ailh-services:agent-preset-system-prompt restored)))
        (is (eq :fake (ailh-services:agent-preset-provider-id restored)))
        (is (string= "preset-model" (ailh-services:agent-preset-model restored)))
        (is (= 5 (ailh-services:agent-preset-max-turns restored)))
        (is (= 0.4 (ailh-services:agent-preset-temperature restored)))
        (is (= 256 (ailh-services:agent-preset-max-tokens restored)))
        (is (ailh-services:agent-preset-streaming-p restored))
        (is (= 1 (length (ailh-services:agent-preset-tool-definitions restored))))
        (is (= 1 (length (ailh-services:agent-preset-prompt-sections restored))))
        (is (= 1 (length (ailh-services:agent-preset-skills restored))))
        (is (equal '(:owner "tests")
                   (ailh-services:agent-preset-metadata restored))))
      (unwind-protect
           (let* ((config
                    (make-runtime-config
                     :id "isolation-preset-runtime"
                     :workspace-root (namestring workspace)
                     :workspace-directory (namestring workspace)))
                  (runtime
                    (setf runtime
                          (make-runtime
                           :context context
                           :config config
                           :service-registry
                           (make-test-runtime-services
                            context config
                            :services '()
                            :start-managers nil)
                           :agent-preset
                           (ailh-services:make-agent-preset
                            :provider-id :fake
                            :model "runtime-preset-model"
                            :system-prompt "Runtime preset prompt."
                            :max-turns 6
                            :temperature 0.1
                            :max-tokens 128)))))
             (let ((inherited
                     (runtime-create-agent
                      runtime
                      :event-log (make-session-log)))
                   (overridden
                     (runtime-create-agent
                      runtime
                      :event-log (make-session-log)
                      :preset-overrides '(:model "agent-override-model"
                                          :max-turns 7)))
                   (explicit
                     (runtime-create-agent
                      runtime
                      :event-log (make-session-log)
                      :model "explicit-model"
                      :max-turns 9)))
               (is (string= "runtime-preset-model" (agent-model inherited)))
               (is (= 6 (agent-max-turns inherited)))
               (is (= 0.1 (agent-temperature inherited)))
               (is (= 128 (agent-max-tokens inherited)))
               (is (string= "agent-override-model" (agent-model overridden)))
               (is (= 7 (agent-max-turns overridden)))
               (is (string= "explicit-model" (agent-model explicit)))
               (is (= 9 (agent-max-turns explicit)))
               (let ((result (run-agent inherited :max-turns 1)))
                 (is (eq :completed (agent-run-result-stop-reason result)))
                 (is (search "Runtime preset prompt."
                             (message-content
                              (e2e-request-system-message
                               (getf (first (fake-provider-calls provider))
                                     :request))))))
               (is (= 3 (length (ailh-services:runtime-agents runtime))))
               (dolist (agent (ailh-services:runtime-agents runtime))
                 (ailh-agent:dispose-agent agent))))
        (when runtime
          (ignore-errors (runtime-close runtime)))))))

(test lifecycle-instance-scope-isolation-and-disposal
  (let* ((context (make-context))
         (provider
           (make-fake-provider :id :fake
                               :responses (list "instance-a-answer"
                                                "instance-b-answer")))
         (manager
           (make-standalone-agent-manager :runtime-id "isolation-lifecycle"))
         (definition
           (make-agent-definition
            :id :isolation-worker
            :name "Scoped Worker"
            :version "1.0.0"
            :instructions "Run lifecycle work."
            :model-policy (list :provider-id :fake :model "fake-model"
                                :max-turns 2)))
         (instance-a nil)
         (instance-b nil))
    (install-provider-registry
     context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (register-managed-agent-definition manager definition)
    (setf instance-a
          (initialize-agent-instance
           manager
           (create-agent-instance manager :isolation-worker
                                  :id "isolation-instance-a"
                                  :runtime-context context))
          instance-b
          (initialize-agent-instance
           manager
           (create-agent-instance manager :isolation-worker
                                  :id "isolation-instance-b"
                                  :runtime-context context)))
    (let ((scope-a (ailh-agent-lifecycle:agent-instance-scope instance-a))
          (scope-b (ailh-agent-lifecycle:agent-instance-scope instance-b))
          (ctx-a (ailh-agent-lifecycle:agent-instance-runtime-context instance-a))
          (ctx-b (ailh-agent-lifecycle:agent-instance-runtime-context instance-b)))
      (is (not (null scope-a)))
      (is (not (null scope-b)))
      (is (not (eq scope-a scope-b)))
      (is (not (eq ctx-a ctx-b)))
      (is (not (eq context ctx-a)))
      (is (eq context (context-parent ctx-a)))
      (is (eq context (context-parent ctx-b)))
      (is (eq scope-a (ailh-agent-lifecycle:ensure-agent-instance-scope instance-a))))
    (let* ((run-a (create-agent-run manager instance-a :run-id "isolation-run-a"))
           (run-b (create-agent-run manager instance-b :run-id "isolation-run-b")))
      (run-agent-run manager run-a :prompt "hello a")
      (run-agent-run manager run-b :prompt "hello b")
      (is (eq :completed (agent-run-status run-a)))
      (is (eq :completed (agent-run-status run-b)))
      (is (string= "instance-a-answer"
                   (message-content
                    (agent-run-result-final-message
                     (agent-run-last-result run-a)))))
      (is (string= "instance-b-answer"
                   (message-content
                    (agent-run-result-final-message
                     (agent-run-last-result run-b)))))
      (let ((scope-a (ailh-agent-lifecycle:agent-instance-scope instance-a))
            (scope-b (ailh-agent-lifecycle:agent-instance-scope instance-b))
            (ctx-a (ailh-agent-lifecycle:agent-instance-runtime-context instance-a))
            (ctx-b (ailh-agent-lifecycle:agent-instance-runtime-context instance-b)))
        (is (eq instance-a
                (ailh-agent-lifecycle:dispose-agent-instance manager instance-a)))
        (is (eq :disposed (agent-instance-state instance-a)))
        (is (scope-disposed-p scope-a))
        (is (context-disposed-p ctx-a))
        (is (not (scope-disposed-p scope-b)))
        (is (not (context-disposed-p ctx-b)))
        (is (eq :completed (agent-run-status run-a)))
        (is (eq run-a (find-agent-run (agent-manager-registry manager)
                                      "isolation-run-a")))
        (is (eq instance-a
                (ailh-agent-lifecycle:dispose-agent-instance manager instance-a)))
        (is (eq instance-b
                (ailh-agent-lifecycle:dispose-agent-instance manager instance-b)))
        (is (eq :disposed (agent-instance-state instance-b)))
        (is (scope-disposed-p scope-b))
        (is (context-disposed-p ctx-b))))))
