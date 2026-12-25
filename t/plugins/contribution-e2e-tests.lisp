(in-package #:ailh-tests)

(in-suite :ailh-plugin-contributions)

(defclass e2e-contributor-plugin (plugin)
  ((contributions :initarg :contributions
                  :initform nil
                  :reader e2e-contributor-plugin-contributions))
  (:documentation "Test plugin contributing scoped resources into the kernel root scope."))

(defun make-e2e-contributor-plugin (id contributions)
  (make-instance 'e2e-contributor-plugin
                 :id id
                 :name "E2E scoped contributor"
                 :version "1.0.0"
                 :runtime-min-version ailh-kernel:+ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts nil
                 :contributions contributions))

(defmethod plugin-start ((plugin e2e-contributor-plugin) context)
  (declare (ignore context))
  (dolist (contribution (e2e-contributor-plugin-contributions plugin))
    (destructuring-bind (namespace id value &key (root-scope-p t)) contribution
      (if root-scope-p
          (plugin-contribute namespace id value
                             :scope (kernel-root-scope (current-kernel)))
          (plugin-contribute namespace id value))))
  plugin)

(defun e2e-request-system-message (request)
  (find-if (lambda (message) (eq (message-role message) :system))
           (completion-request-messages request)))

(defun e2e-request-tool-ids (request)
  (mapcar #'tool-definition-id (completion-request-tools request)))

(defun e2e-message-contains-p (message text)
  (let ((content (message-content message)))
    (and (stringp content)
         (search (string-downcase text) (string-downcase content)))))

(test runtime-agent-resolves-scoped-plugin-contributions-across-lifecycle
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (base-provider
             (make-fake-provider :id :base
                                 :responses (list "base-one" "base-two" "base-three")))
           (scoped-provider
             (make-fake-provider :id :scoped-provider
                                 :responses (list "scoped-answer")))
           (tool (make-tool-definition :id :scoped-tool
                                       :description "Scoped plugin tool."))
           (prompt (make-prompt-section :name :scoped-prompt
                                        :content "Scoped prompt marker."))
           (skill (make-skill :id :scoped-skill
                              :name "Scoped Skill"
                              :description "Scoped plugin skill."
                              :instructions "Scoped skill instructions."))
           (plugin (make-e2e-contributor-plugin
                    :e2e-contributor
                    (list (list :tool :scoped-tool tool)
                          (list :prompt :scoped-prompt prompt)
                          (list :provider :scoped-provider scoped-provider)
                          (list :skill :scoped-skill skill))))
           (kernel nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (install-provider-registry
       context
       (make-provider-registry :providers (list base-provider)))
      (setf kernel (make-kernel :context context))
      (kernel-register-plugin kernel plugin)
      (unwind-protect
           (let* ((root-scope (kernel-root-scope kernel))
                  (config (make-runtime-config
                           :id "ap303-scoped-runtime"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace)))
                  (runtime (setf runtime
                                 (make-runtime
                                  :context context
                                  :scope root-scope
                                  :config config
                                  :service-registry
                                  (make-test-runtime-services
                                   context config
                                   :services '(:orchestration)
                                   :start-managers nil))))
                  (log (make-session-log))
                  (agent (runtime-create-agent
                          runtime
                          :context context
                          :provider-id :base
                          :model "test-model"
                          :event-log log
                          :system-prompt "Base system prompt."
                          :max-turns 1)))
             (is (not (eq root-scope (agent-scope agent))))
             (is (eq root-scope (scope-parent (agent-scope agent))))
             (is (not (member :scoped-tool
                              (mapcar #'tool-definition-id
                                      (agent-runtime-tool-definitions agent)))))
             (is (null (provider-registry-find
                        (context-provider-registry (agent-context agent))
                        :scoped-provider)))
             (is (null (skill-registry-find
                        (context-skill-registry (agent-context agent))
                        :scoped-skill)))
             (let* ((result (run-agent agent :max-turns 1))
                    (call (first (fake-provider-calls base-provider)))
                    (request (getf call :request))
                    (system (e2e-request-system-message request)))
               (is (eq :completed (agent-run-result-stop-reason result)))
               (is (search "Base system prompt." (message-content system)))
               (is (not (search "Scoped prompt marker." (message-content system))))
               (is (not (member :scoped-tool (e2e-request-tool-ids request)))))
             (kernel-start kernel)
             (is (member :scoped-tool
                         (mapcar #'tool-definition-id
                                 (agent-runtime-tool-definitions agent))))
             (is (eq scoped-provider
                     (provider-registry-find
                      (context-provider-registry (agent-context agent))
                      :scoped-provider)))
             (is (eq skill
                     (skill-registry-find
                      (context-skill-registry (agent-context agent))
                      :scoped-skill)))
             (let ((loaded (agent-runtime-dispatch-tool
                            agent
                            (make-tool-call :id "skill-call"
                                            :name :skill
                                            :arguments (list :id "scoped-skill")))))
               (is (search "Scoped skill instructions."
                           (if (stringp loaded) loaded (princ-to-string loaded)))))
             (let* ((result (run-agent agent :max-turns 1))
                    (call (second (fake-provider-calls base-provider)))
                    (request (getf call :request))
                    (messages (completion-request-messages request))
                    (system (e2e-request-system-message request)))
               (is (eq :completed (agent-run-result-stop-reason result)))
               (is (search "Scoped prompt marker." (message-content system)))
               (is (member :scoped-tool (e2e-request-tool-ids request)))
               (is (some (lambda (message)
                           (e2e-message-contains-p message "scoped-skill"))
                         messages)))
             (let ((scoped-agent
                     (runtime-create-agent
                      runtime
                      :context context
                      :provider-id :scoped-provider
                      :model "test-model"
                      :event-log (make-session-log)
                      :system-prompt "Scoped provider prompt."
                      :max-turns 1)))
               (let* ((result (run-agent scoped-agent :max-turns 1))
                      (call (first (fake-provider-calls scoped-provider)))
                      (request (getf call :request))
                      (system (e2e-request-system-message request)))
                 (is (eq :completed (agent-run-result-stop-reason result)))
                 (is (string= "scoped-answer"
                              (message-content
                               (agent-run-result-final-message result))))
                 (is (search "Scoped prompt marker." (message-content system)))
                 (is (member :scoped-tool (e2e-request-tool-ids request)))))
             (kernel-stop-plugin kernel :e2e-contributor)
             (is (not (member :scoped-tool
                              (mapcar #'tool-definition-id
                                      (agent-runtime-tool-definitions agent)))))
             (is (null (provider-registry-find
                        (context-provider-registry (agent-context agent))
                        :scoped-provider)))
             (is (null (skill-registry-find
                        (context-skill-registry (agent-context agent))
                        :scoped-skill)))
             (let* ((result (run-agent agent :max-turns 1))
                    (call (third (fake-provider-calls base-provider)))
                    (request (getf call :request))
                    (messages (completion-request-messages request))
                    (system (e2e-request-system-message request)))
               (is (eq :completed (agent-run-result-stop-reason result)))
               (is (not (search "Scoped prompt marker."
                                (message-content system))))
               (is (not (member :scoped-tool (e2e-request-tool-ids request))))
               (is (notany (lambda (message)
                             (e2e-message-contains-p message "scoped-skill"))
                           messages)))
             (kernel-start-plugin kernel :e2e-contributor)
             (is (member :scoped-tool
                         (mapcar #'tool-definition-id
                                 (agent-runtime-tool-definitions agent))))
             (is (eq scoped-provider
                     (provider-registry-find
                      (context-provider-registry (agent-context agent))
                      :scoped-provider)))
             (is (eq skill
                     (skill-registry-find
                      (context-skill-registry (agent-context agent))
                      :scoped-skill))))
        (when runtime
          (ignore-errors (runtime-close runtime)))
        (when kernel
          (ignore-errors (kernel-stop kernel)))))))

(test runtime-agent-scopes-isolate-local-contributions
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (context (make-context))
           (base-provider (make-fake-provider :id :base :responses (list "base")))
           (provider-a (make-fake-provider :id :provider-a
                                           :responses (list "answer-a")))
           (provider-b (make-fake-provider :id :provider-b
                                           :responses (list "answer-b")))
           (root-tool (make-tool-definition :id :shared-tool
                                            :description "Root shared tool."))
           (tool-a (make-tool-definition :id :tool-a
                                         :description "Tool A."))
           (tool-b (make-tool-definition :id :tool-b
                                         :description "Tool B."))
           (prompt-a (make-prompt-section :name :prompt-a
                                          :content "Prompt A marker."))
           (prompt-b (make-prompt-section :name :prompt-b
                                          :content "Prompt B marker."))
           (skill-a (make-skill :id :skill-a
                                :name "Skill A"
                                :instructions "Skill A instructions."))
           (skill-b (make-skill :id :skill-b
                                :name "Skill B"
                                :instructions "Skill B instructions."))
           (kernel nil)
           (runtime nil)
           (scope-a nil)
           (scope-b nil))
      (ensure-directories-exist workspace)
      (install-provider-registry
       context
       (make-provider-registry :providers (list base-provider)))
      (setf kernel (make-kernel :context context))
      (let ((root (kernel-root-scope kernel)))
        (setf scope-a (scope-child root :name :agent-a)
              scope-b (scope-child root :name :agent-b))
        (scope-register root :tool :shared-tool root-tool)
        (scope-register scope-a :tool :tool-a tool-a)
        (scope-register scope-a :prompt :prompt-a prompt-a)
        (scope-register scope-a :provider :provider-a provider-a)
        (scope-register scope-a :skill :skill-a skill-a)
        (scope-register scope-b :tool :tool-b tool-b)
        (scope-register scope-b :prompt :prompt-b prompt-b)
        (scope-register scope-b :provider :provider-b provider-b)
        (scope-register scope-b :skill :skill-b skill-b))
      (unwind-protect
           (let* ((config (make-runtime-config
                           :id "ap303-isolation-runtime"
                           :workspace-root (namestring workspace)
                           :workspace-directory (namestring workspace)))
                  (runtime (setf runtime
                                 (make-runtime
                                  :context context
                                  :scope (kernel-root-scope kernel)
                                  :config config
                                  :service-registry
                                  (make-test-runtime-services
                                   context config
                                   :services '(:orchestration)
                                   :start-managers nil))))
                  (agent-a (runtime-create-agent
                            runtime
                            :scope scope-a
                            :provider-id :provider-a
                            :model "test-model"
                            :event-log (make-session-log)
                            :system-prompt "Agent A base."
                            :max-turns 1))
                  (agent-b (runtime-create-agent
                            runtime
                            :scope scope-b
                            :provider-id :provider-b
                            :model "test-model"
                            :event-log (make-session-log)
                            :system-prompt "Agent B base."
                            :max-turns 1)))
             (is (not (eq scope-a (agent-scope agent-a))))
             (is (not (eq scope-b (agent-scope agent-b))))
             (is (eq scope-a (scope-parent (agent-scope agent-a))))
             (is (eq scope-b (scope-parent (agent-scope agent-b))))
             (is (not (eq (agent-scope agent-a) (agent-scope agent-b))))
             (is (not (eq (agent-context agent-a) (agent-context agent-b))))
             (let ((tools-a (mapcar #'tool-definition-id
                                    (agent-runtime-tool-definitions agent-a)))
                   (tools-b (mapcar #'tool-definition-id
                                    (agent-runtime-tool-definitions agent-b))))
               (is (member :shared-tool tools-a))
               (is (member :shared-tool tools-b))
               (is (member :tool-a tools-a))
               (is (not (member :tool-b tools-a)))
               (is (member :tool-b tools-b))
               (is (not (member :tool-a tools-b))))
             (let ((prompts-a
                     (mapcar #'prompt-section-name
                             (prompt-registry-sections
                              (context-prompt-registry (agent-context agent-a)))))
                   (prompts-b
                     (mapcar #'prompt-section-name
                             (prompt-registry-sections
                              (context-prompt-registry (agent-context agent-b))))))
               (is (member :prompt-a prompts-a))
               (is (not (member :prompt-b prompts-a)))
               (is (member :prompt-b prompts-b))
               (is (not (member :prompt-a prompts-b))))
             (is (eq provider-a
                     (provider-registry-find
                      (context-provider-registry (agent-context agent-a))
                      :provider-a)))
             (is (null (provider-registry-find
                        (context-provider-registry (agent-context agent-a))
                        :provider-b)))
             (is (eq provider-b
                     (provider-registry-find
                      (context-provider-registry (agent-context agent-b))
                      :provider-b)))
             (is (null (provider-registry-find
                        (context-provider-registry (agent-context agent-b))
                        :provider-a)))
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
             (let* ((result-a (run-agent agent-a :max-turns 1))
                    (call-a (first (fake-provider-calls provider-a)))
                    (request-a (getf call-a :request))
                    (system-a (e2e-request-system-message request-a)))
               (is (eq :completed (agent-run-result-stop-reason result-a)))
               (is (string= "answer-a"
                            (message-content
                             (agent-run-result-final-message result-a))))
               (is (search "Prompt A marker." (message-content system-a)))
               (is (not (search "Prompt B marker." (message-content system-a))))
               (is (member :tool-a (e2e-request-tool-ids request-a)))
               (is (not (member :tool-b (e2e-request-tool-ids request-a)))))
             (let* ((result-b (run-agent agent-b :max-turns 1))
                    (call-b (first (fake-provider-calls provider-b)))
                    (request-b (getf call-b :request))
                    (system-b (e2e-request-system-message request-b)))
               (is (eq :completed (agent-run-result-stop-reason result-b)))
               (is (string= "answer-b"
                            (message-content
                             (agent-run-result-final-message result-b))))
               (is (search "Prompt B marker." (message-content system-b)))
               (is (not (search "Prompt A marker." (message-content system-b))))
               (is (member :tool-b (e2e-request-tool-ids request-b)))
               (is (not (member :tool-a (e2e-request-tool-ids request-b))))))
        (when runtime
          (ignore-errors (runtime-close runtime)))
        (when scope-a (ignore-errors (scope-dispose scope-a)))
        (when scope-b (ignore-errors (scope-dispose scope-b)))
        (when kernel (ignore-errors (kernel-stop kernel)))))))

(test runtime-agent-scope-validation
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (config nil)
           (runtime nil))
      (ensure-directories-exist workspace)
      (setf config
            (make-runtime-config
             :id "ap303-scope-validation"
             :workspace-root (namestring workspace)
             :workspace-directory (namestring workspace)))
      (let ((context (make-context)))
        (signals invalid-runtime-config
          (make-runtime
           :context context
           :scope 42
           :config config
           :service-registry
           (make-test-runtime-services
            context config :start-managers nil))))
      (let* ((context (make-context))
             (disposed (make-scope :name :disposed-runtime-scope)))
        (scope-dispose disposed)
        (signals invalid-runtime-config
          (make-runtime
           :context context
           :scope disposed
           :config config
           :service-registry
           (make-test-runtime-services
            context config :start-managers nil))))
      (unwind-protect
           (let* ((context (make-context))
                  (runtime (setf runtime
                                 (make-runtime
                                  :context context
                                  :config config
                                  :service-registry
                                  (make-test-runtime-services
                                   context config
                                   :start-managers nil)))))
             (signals invalid-runtime-config
               (runtime-create-agent runtime
                                     :context (runtime-context runtime)
                                     :scope 42
                                     :provider-id :fake
                                     :model "test-model"))
             (let ((disposed (make-scope :name :disposed-agent-scope)))
               (scope-dispose disposed)
               (signals invalid-runtime-config
                 (runtime-create-agent runtime
                                       :context (runtime-context runtime)
                                       :scope disposed
                                       :provider-id :fake
                                       :model "test-model"))))
        (when runtime
          (ignore-errors (runtime-close runtime)))))))
