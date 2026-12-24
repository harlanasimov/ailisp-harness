(in-package #:ailh-tests)

(in-suite :ailh-kernel-v2)

;;; AP1-05: plugin-contribute namespaces and scoped registry resolution

(test plugin-contribute-wires-tool-prompt-provider-and-skill-registries
  (let* ((kernel (make-kernel))
         (tool (make-tool-definition :id :plugin-tool :description "plugin"))
         (prompt (make-prompt-section :name :plugin-prompt
                                      :content "Plugin prompt."))
         (provider (make-fake-provider :id :plugin-provider))
         (skill (make-skill :id :plugin-skill :instructions "Plugin skill."))
         (plugin (make-kernel-v2-plugin
                  :contributor
                  :on-start
                  (lambda (plugin context)
                    (declare (ignore plugin context))
                    (plugin-contribute :tool :plugin-tool tool)
                    (plugin-contribute :prompt :plugin-prompt prompt)
                    (plugin-contribute :provider :plugin-provider provider)
                    (plugin-contribute :skill :plugin-skill skill)))))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (let* ((scope (kernel-plugin-scope kernel :contributor))
           (tools (make-tool-registry :scope scope))
           (prompts (make-prompt-section-registry :scope scope))
           (providers (make-provider-registry :scope scope))
           (skills (make-skill-registry :scope scope))
           (sibling (scope-child (kernel-root-scope kernel) :name :sibling))
           (sibling-tools (make-tool-registry :scope sibling))
           (sibling-prompts (make-prompt-section-registry :scope sibling))
           (sibling-providers (make-provider-registry :scope sibling))
           (sibling-skills (make-skill-registry :scope sibling)))
      (is (eq tool (tool-registry-find tools :plugin-tool)))
      (is (equal '(:plugin-tool) (tool-registry-ids tools)))
      (is (eq prompt (prompt-registry-find prompts :plugin-prompt)))
      (is (equal '(:plugin-prompt)
                 (mapcar #'prompt-section-name
                         (prompt-registry-sections prompts))))
      (let ((snapshot (render-prompt-snapshot prompts)))
        (is (search "Plugin prompt." (prompt-snapshot-text snapshot)))
        (is (member :plugin-prompt
                    (mapcar (lambda (entry) (getf entry :name))
                            (prompt-snapshot-sections snapshot)))))
      (is (eq provider (provider-registry-find providers :plugin-provider)))
      (is (equal '(:plugin-provider) (provider-registry-ids providers)))
      (is (eq skill (skill-registry-find skills :plugin-skill)))
      (is (equal '(:plugin-skill) (skill-registry-ids skills)))
      (is (null (tool-registry-find sibling-tools :plugin-tool)))
      (is (null (prompt-registry-find sibling-prompts :plugin-prompt)))
      (is (null (provider-registry-find sibling-providers :plugin-provider)))
      (is (null (skill-registry-find sibling-skills :plugin-skill)))
      (is (null (prompt-registry-sections sibling-prompts)))
      (kernel-stop-plugin kernel :contributor)
      (is (scope-disposed-p scope))
      (is (null (tool-registry-find tools :plugin-tool)))
      (is (null (prompt-registry-find prompts :plugin-prompt)))
      (is (null (provider-registry-find providers :plugin-provider)))
      (is (null (skill-registry-find skills :plugin-skill)))
      (is (null (prompt-registry-sections prompts)))
      (scope-dispose sibling))
    (kernel-stop kernel)))

(test plugin-contribute-target-scope-cleans-up-on-stop-and-unload
  (let* ((kernel (make-kernel))
         (root-scope (kernel-root-scope kernel))
         (skill (make-skill :id :shared-skill :instructions "Shared."))
         (plugin (make-kernel-v2-plugin
                  :root-contributor
                  :on-start
                  (lambda (plugin context)
                    (declare (ignore plugin context))
                    (plugin-contribute :skill :shared-skill skill
                                       :scope (kernel-root-scope
                                               (current-kernel)))))))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (let* ((root-skills (make-skill-registry :scope root-scope))
           (plugin-scope (kernel-plugin-scope kernel :root-contributor))
           (plugin-skills (make-skill-registry :scope plugin-scope))
           (sibling-scope (scope-child root-scope :name :sibling))
           (sibling-skills (make-skill-registry :scope sibling-scope)))
      (is (eq skill (skill-registry-find root-skills :shared-skill)))
      (is (eq skill (skill-registry-find plugin-skills :shared-skill)))
      (is (eq skill (skill-registry-find sibling-skills :shared-skill)))
      (is (eq plugin (kernel-unload-plugin kernel :root-contributor)))
      (is (null (skill-registry-find root-skills :shared-skill)))
      (is (null (skill-registry-find sibling-skills :shared-skill)))
      (is (null (skill-registry-find plugin-skills :shared-skill)))
      (scope-dispose sibling-scope))
    (kernel-stop kernel)))

(test plugin-contribute-conflict-replace-and-validation
  (let ((tool1 (make-tool-definition :id :same :description "one"))
        (tool2 (make-tool-definition :id :same :description "two"))
        (prompt1 (make-prompt-section :name :same :content "one"))
        (provider1 (make-fake-provider :id :same))
        (skill1 (make-skill :id :same :instructions "one")))
    (is (null (plugin-contribution-validation-error :tool :same tool1)))
    (is (null (plugin-contribution-validation-error :prompt :same prompt1)))
    (is (null (plugin-contribution-validation-error :provider :same provider1)))
    (is (null (plugin-contribution-validation-error :skill :same skill1)))
    (is (stringp (plugin-contribution-validation-error :tool :same 42)))
    (is (stringp (plugin-contribution-validation-error :prompt :same 42)))
    (is (stringp (plugin-contribution-validation-error :provider :same 42)))
    (is (stringp (plugin-contribution-validation-error :skill :same 42)))
    (is (stringp (plugin-contribution-validation-error :tool :other tool1)))
    (is (null (plugin-contribution-validation-error :custom :anything 42)))
    (let* ((kernel (make-kernel))
           (duplicate-signaled nil)
           (replaced-p nil)
           (plugin (make-kernel-v2-plugin
                    :replacer
                    :on-start
                    (lambda (plugin context)
                      (declare (ignore plugin context))
                      (plugin-contribute :tool :same tool1)
                      (handler-case
                          (plugin-contribute :tool :same tool2)
                        (duplicate-scope-contribution ()
                          (setf duplicate-signaled t)))
                      (plugin-contribute :tool :same tool2 :replace t)
                      (setf replaced-p t)))))
      (kernel-register-plugin kernel plugin)
      (kernel-start kernel)
      (is (not (null duplicate-signaled)))
      (is (not (null replaced-p)))
      (let* ((scope (kernel-plugin-scope kernel :replacer))
             (registry (make-tool-registry :scope scope)))
        (is (eq tool2 (tool-registry-find registry :same)))
        (is (equal '(:same) (tool-registry-ids registry)))
        (let ((scope2 (scope-child (kernel-root-scope kernel)
                                   :name :registry-replace)))
          (let ((effect1 (tool-registry-register registry tool1 :scope scope2)))
            (is (eq tool1 (tool-registry-find
                           (make-tool-registry :scope scope2) :same)))
            (signals duplicate-scope-contribution
              (tool-registry-register registry tool2 :scope scope2))
            (let ((effect2 (tool-registry-register registry tool2
                                                   :scope scope2 :replace t)))
              (is (eq tool2 (tool-registry-find
                             (make-tool-registry :scope scope2) :same)))
              (effect-dispose effect2)
              (is (null (tool-registry-find
                         (make-tool-registry :scope scope2) :same)))
              (effect-dispose effect1))
            (scope-dispose scope2))))
      (kernel-stop-plugin kernel :replacer)
      (kernel-stop kernel)))
  (let* ((kernel (make-kernel))
         (plugin (make-kernel-v2-plugin
                  :bad-contributor
                  :on-start
                  (lambda (plugin context)
                    (declare (ignore plugin context))
                    (plugin-contribute :provider :bad 42)))))
    (kernel-register-plugin kernel plugin)
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected INVALID-PLUGIN-CONTRIBUTION."))
      (invalid-plugin-contribution (condition)
        (is (eq :provider (invalid-plugin-contribution-namespace condition)))
        (is (eq :bad (invalid-plugin-contribution-id condition)))
        (is (stringp (invalid-plugin-contribution-reason condition)))))
    (is (eq :failed (plugin-status plugin)))
    (is (null (kernel-plugin-scope kernel :bad-contributor)))
    (is (null (provider-registry-find
               (make-provider-registry :scope (kernel-root-scope kernel))
               :bad)))))

(test kernel-snapshot-exposes-service-graph-plugin-states-and-contributions
  (let* ((kernel (make-kernel))
         (tool (make-tool-definition :id :graph-tool :description "graph"))
         (skill (make-skill :id :graph-skill :instructions "graph"))
         (provider (make-service-activation-plugin
                    :provider
                    :provided-services
                    '((:id :demo/service :value :demo
                      :contract-version "1.2"))))
         (consumer (make-service-activation-plugin
                    :consumer
                    :required-service-injections
                    '((:id :demo/service :contract-version "1.0"))
                    :optional-service-injections '(:optional/service)))
         (waiting (make-service-activation-plugin
                   :waiting
                   :required-service-injections '(:missing/service)))
         (contributor (make-kernel-v2-plugin
                       :contributor
                       :on-start
                       (lambda (plugin context)
                         (declare (ignore plugin context))
                         (plugin-contribute :tool :graph-tool tool)
                         (plugin-contribute
                          :skill :graph-skill skill
                          :scope (kernel-root-scope (current-kernel)))))))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel waiting)
    (kernel-register-plugin kernel contributor)
    (kernel-start kernel)
    (let* ((snapshot (make-kernel-snapshot kernel))
           (graph (kernel-snapshot-service-graph snapshot))
           (states (kernel-snapshot-plugin-states snapshot))
           (contributions (kernel-snapshot-scoped-contributions snapshot))
           (demo-service (find :demo/service (getf graph :services)
                               :key (lambda (entry) (getf entry :id))))
           (missing-service (find :missing/service (getf graph :services)
                                  :key (lambda (entry) (getf entry :id))))
           (consumer-state (find :consumer states
                                 :key (lambda (entry) (getf entry :id))))
           (waiting-state (find :waiting states
                                :key (lambda (entry) (getf entry :id))))
           (root-scope (find ":KERNEL" contributions
                             :key (lambda (entry) (getf entry :name))
                             :test #'string=))
           (plugin-scope (find :contributor contributions
                               :key (lambda (entry) (getf entry :plugin-id)))))
      (is (getf demo-service :available-p))
      (is (string= "1.2" (getf demo-service :contract-version)))
      (is (eq :provider (getf demo-service :provider-id)))
      (is (eq :provider-missing (getf missing-service :reason)))
      (is (find-if (lambda (edge)
                     (and (eq :demo/service (getf edge :from))
                          (eq :consumer (getf edge :to))
                          (eq :requires (getf edge :kind))))
                   (getf graph :edges)))
      (is (not (null (getf graph :missing-required))))
      (is (eq :consumer (getf (first (getf graph :missing-optional))
                              :plugin-id)))
      (is (eq :waiting (getf waiting-state :status)))
      (is (getf waiting-state :waiting-p))
      (is (not (null (getf waiting-state :waiting-reasons))))
      (is (eq :degraded (getf consumer-state :status)))
      (is (getf consumer-state :degraded-p))
      (is (not (null (getf consumer-state :degraded-reasons))))
      (is (find :skill (getf root-scope :contributions)
                :key (lambda (entry) (getf entry :namespace))))
      (is (find :graph-skill (getf root-scope :contributions)
                :key (lambda (entry) (getf entry :id))))
      (is (find :tool (getf plugin-scope :contributions)
                :key (lambda (entry) (getf entry :namespace))))
      (is (find :graph-tool (getf plugin-scope :contributions)
                :key (lambda (entry) (getf entry :id)))))))
