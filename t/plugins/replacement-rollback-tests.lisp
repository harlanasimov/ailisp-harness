(in-package #:ailh-tests)

(in-suite :ailh-plugin-replacement)

(defclass ap304-failing-replacement-plugin (plugin)
  ((failure-message :initarg :failure-message
                    :initform "Pilot replacement failed."
                    :reader ap304-failing-replacement-plugin-failure-message)
   (leak-key :initarg :leak-key
             :initform nil
             :reader ap304-failing-replacement-plugin-leak-key))
  (:documentation "Test plugin that starts, leaks a context key, then fails."))

(defun make-ap304-failing-replacement-plugin
    (&key id service-contracts required-service-injections leak-key
          (failure-message "Pilot replacement failed."))
  (make-instance 'ap304-failing-replacement-plugin
                 :id id
                 :name "Failing pilot replacement"
                 :version "1.0.0"
                 :runtime-min-version ailh-kernel:+ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts service-contracts
                 :required-service-injections required-service-injections
                 :leak-key leak-key
                 :failure-message failure-message))

(defmethod plugin-start ((plugin ap304-failing-replacement-plugin) context)
  (let ((leak-key (ap304-failing-replacement-plugin-leak-key plugin)))
    (when leak-key
      (let ((marker (list :leaked (plugin-id plugin))))
        (context-set context leak-key marker)
        (plugin-register-effect
         (lambda ()
           (when (eq (context-get context leak-key nil) marker)
             (context-remove context leak-key)))
         :description "clean up AP3-04 replacement leak marker"))))
  (error "~A" (ap304-failing-replacement-plugin-failure-message plugin)))

(defun ap304-write-skill-fixture (directory id instruction)
  (ensure-directories-exist (uiop:ensure-directory-pathname directory))
  (m23-write-skill directory (string-downcase (symbol-name id)) instruction)
  (namestring (uiop:ensure-directory-pathname directory)))

(defun ap304-write-external-plugin
    (plugin-root subdirectory id system factory service-id)
  (let* ((directory
           (merge-pathnames (format nil "~A/" subdirectory) plugin-root))
         (manifest (merge-pathnames "plugin.sexp" directory)))
    (m24-write-file
     manifest
     (format nil "(:id ~S :system ~S :factory ~S :description \"AP3-04 external replacement test plugin.\" :version \"1.0.0\" :runtime-min-version ~S :manifest-version 1 :service-contracts ((:id ~S :version \"1.0\")))~%"
             id system factory ailh-kernel:+ailisp-harness-version+
             service-id))
    directory))

(defun ap304-write-base-profile (directory skills-directory)
  (let ((path (merge-pathnames "ap304-base.sexp" directory)))
    (m24-write-file
     path
     (format nil "(:id \"ap304-base\" :plugin-bundles (:core-base) :plugins ((:id :ap304-provider :plugin :provider/deepseek :config (:provider-id :primary :model \"deepseek-chat\")) (:id :ap304-skills :plugin :core/skills :config (:skill-directories (~S) :layer-name :base-skills :priority 10)) (:id :ap304-observability :plugin :core/observability :config (:service-name \"base-sink\" :otlp-endpoint \"http://127.0.0.1:4318/v1/logs\"))))~%"
             (namestring (uiop:ensure-directory-pathname skills-directory))))
    path))

(defun ap304-write-form (directory name text)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file path text)
    path))

(defun ap304-build-host (directory plugin-root profile &optional patches)
  (let* ((resolved
           (ailh-boot:compose-bootstrap-profile
            :profile-path profile
            :patches patches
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
                 :plugin-directories (list plugin-root)))))

(defun ap304-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defun ap304-diagnostics-data-p (sink key value)
  (some (lambda (entry)
          (equal (getf (getf entry :data) key) value))
        (recording-diagnostics-entries sink)))

(defun ap304-runtime-model-report (context workspace)
  (let ((config (make-runtime-config
                 :id "ap304-runtime"
                 :workspace-root (namestring workspace)
                 :workspace-directory (namestring workspace)
                 :bundles '()
                 :disabled-bundles '(:builtin-tools
                                     :workspace-instructions
                                     :mcp :lsp :orchestration)))
        (runtime nil))
    (unwind-protect
         (progn
           (setf runtime (make-runtime :context context
                                       :config config
                                       :start-managers nil))
           (runtime-model-report runtime))
      (when runtime
        (handler-case
            (runtime-close runtime)
          (error () nil))))))

(defun ap304-assert-clean-services (kernel context registry)
  (let ((services (kernel-service-registry kernel)))
    (dolist (id '(:observability-hooks :skill-registry
                  :model-gateway :provider-registry))
      (is (null (service-registry-find services id))))
    (is (not (context-has-p
              context
              ailh-observability:+observability-service-context-key+)))
    (is (not (context-has-p
              context
              ailh-skills::+skill-registry-context-key+)))
    (is (not (context-has-p context ailh-llm:+model-gateway-context-key+)))
    (is (not (context-has-p context ailh-llm:+provider-registry-context-key+)))
    (is (null (ailh-runtime:runtime-capability-find registry :model-gateway)))))

(defun ap304-assert-professional-context-keys-present (context)
  (is (context-has-p
       context
       ailh-observability:+observability-service-context-key+))
  (is (context-has-p context ailh-skills::+skill-registry-context-key+))
  (is (context-has-p context ailh-llm:+model-gateway-context-key+))
  (is (context-has-p context ailh-llm:+provider-registry-context-key+)))

(test profile-patch-swaps-pilot-provider-skills-and-observability
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (ap304-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (skills-b
             (ap304-write-skill-fixture
              (merge-pathnames "skills-b/" directory)
              :skill-b "Skill B instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (workspace (merge-pathnames "workspace/" directory))
           (profile (ap304-write-base-profile directory skills-a))
           (swap-patch
             (ap304-write-form
              directory "ap304-swap.sexp"
              (format nil "(:plugins ((:id :ap304-provider :plugin :provider/openai-compatible :replace t :config (:provider-id :primary :model \"gpt-4o-mini\")) (:id :ap304-skills :plugin :custom/skills :replace t :service-binding :skill-registry :config (:id :custom/skills :skill-directories (~S) :layer-name :patched-skills :priority 20)) (:id :ap304-observability :plugin :custom/observability :replace t :service-binding :observability-hooks :config (:id :custom/observability :service-name \"patched-sink\" :otlp-endpoint \"http://127.0.0.1:4319/v1/logs\" :provenance-enabled nil))))~%"
                      skills-b)))
           (host nil))
      (ensure-directories-exist workspace)
      (ap304-write-external-plugin
       plugin-root "custom-skills" :custom/skills
       "ailh-skills" "AILH-SKILLS::MAKE-SKILLS-CORE-PLUGIN"
       :skill-registry)
      (ap304-write-external-plugin
       plugin-root "custom-observability" :custom/observability
       "ailh-observability" "AILH-OBSERVABILITY:MAKE-OBSERVABILITY-CORE-PLUGIN"
       :observability-hooks)
      (unwind-protect
           (let* ((fixture (ap304-build-host directory plugin-root profile
                                              (list swap-patch)))
                  (context (getf fixture :context))
                  (registry (getf fixture :registry))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host)))
                  (report (ailh-boot:bootstrap-activate-plugin-tree host :start t)))
             (is (getf report :ok))
             (dolist (id '(:provider/openai-compatible :custom/skills
                           :custom/observability))
               (is (member id (getf report :loaded-plugin-ids) :test #'eq)))
             (dolist (id '(:provider/deepseek :core/skills :core/observability))
               (is (not (member id (getf report :loaded-plugin-ids)
                                :test #'eq))))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (kernel-service-registry kernel))
                    (providers
                      (service-registry-resolve services :provider-registry))
                    (skills (service-registry-resolve services :skill-registry))
                    (observability
                      (service-registry-resolve
                       services :observability-hooks)))
               (is (equal '(:primary) (provider-registry-ids providers)))
               (is (eq :openai-compatible
                       (getf (provider-config-summary
                              (provider-registry-find providers :primary))
                             :kind)))
               (is (string= "gpt-4o-mini"
                            (getf (provider-config-summary
                                   (provider-registry-find providers :primary))
                                  :model)))
               (is (equal '(:skill-b) (skill-registry-ids skills)))
               (is (eq skills (ailh-skills:context-skill-registry context)))
               (is (null (ailh-skills:skill-registry-find skills :skill-a)))
               (is (not (null (ailh-skills:skill-registry-find skills :skill-b))))
               (is (string= "patched-sink"
                            (ailh-observability:observability-service-name
                             observability)))
               (is (not
                    (ailh-observability:observability-service-provenance-enabled-p
                     observability)))
               (is (ailh-observability:observability-service-otlp-configured-p
                    observability))
               (is (eq observability
                       (ailh-observability:context-observability-service
                        context)))
               (is (null (kernel-find-plugin kernel :provider/deepseek)))
               (is (null (kernel-find-plugin kernel :core/skills)))
               (is (null (kernel-find-plugin kernel :core/observability)))
               (dolist (id '(:provider/openai-compatible :custom/skills
                             :custom/observability))
                 (is (eq :started
                         (plugin-status (kernel-find-plugin kernel id))))))
             (let ((model-report
                     (ap304-runtime-model-report context workspace)))
               (is (eq :primary (getf model-report :provider-id)))
               (is (getf model-report :provider-found-p))
               (is (equal '(:primary)
                          (getf model-report :registered-providers)))
               (is (eq :openai-compatible
                       (getf (getf model-report :summary) :kind))))
             (is (ap304-diagnostics-data-p sink :provider-id :primary))
             (is (ap304-diagnostics-data-p
                  sink :plugin-id :custom/observability))
             (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (ap304-assert-clean-services kernel context registry)))
        (ap304-shutdown-host host)))))

(test profile-patch-disables-and-reenables-pilot-plugins
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (ap304-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (profile (ap304-write-base-profile directory skills-a))
           (disable-patch
             (ap304-write-form
              directory "ap304-disable.sexp"
              "(:plugins ((:id :ap304-provider :disabled t) (:id :ap304-skills :disabled t) (:id :ap304-observability :disabled t)))"))
           (enable-patch
             (ap304-write-form
              directory "ap304-enable.sexp"
              "(:plugins ((:id :ap304-provider :disabled nil) (:id :ap304-skills :disabled nil) (:id :ap304-observability :disabled nil)))"))
           (host nil))
      (unwind-protect
           (progn
             (let* ((fixture (ap304-build-host directory plugin-root profile
                                                (list disable-patch)))
                    (context (getf fixture :context))
                    (registry (getf fixture :registry))
                    (host (setf host (getf fixture :host)))
                    (kernel (ailh-boot:bootstrap-host-kernel host))
                    (report
                      (ailh-boot:bootstrap-activate-plugin-tree host :start t)))
               (is (getf report :ok))
               (dolist (id '(:provider/deepseek :core/skills :core/observability))
                 (is (not (member id (getf report :loaded-plugin-ids)
                                  :test #'eq))))
               (let* ((services (kernel-service-registry kernel))
                      (providers
                        (service-registry-resolve services :provider-registry)))
                 (is (null (provider-registry-ids providers)))
                 (signals unknown-provider (resolve-provider context :primary))
                 (is (null (service-registry-find services :skill-registry)))
                 (signals skill-registry-missing
                   (ailh-skills:context-skill-registry context))
                 (is (null (service-registry-find
                            services :observability-hooks)))
                 (signals ailh-observability:observability-error
                   (ailh-observability:context-observability-service context)))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (ap304-assert-clean-services kernel context registry))
             (let* ((fixture (ap304-build-host directory plugin-root profile
                                                (list disable-patch
                                                      enable-patch)))
                    (context (getf fixture :context))
                    (registry (getf fixture :registry))
                    (host (setf host (getf fixture :host)))
                    (kernel (ailh-boot:bootstrap-host-kernel host))
                    (report
                      (ailh-boot:bootstrap-activate-plugin-tree host :start t)))
               (is (getf report :ok))
               (dolist (id '(:provider/deepseek :core/skills :core/observability))
                 (is (member id (getf report :loaded-plugin-ids) :test #'eq)))
               (let* ((services (kernel-service-registry kernel))
                      (providers
                        (service-registry-resolve services :provider-registry))
                      (skills
                        (service-registry-resolve services :skill-registry))
                      (observability
                        (service-registry-resolve
                         services :observability-hooks)))
                 (is (not (null (provider-registry-find providers :primary))))
                 (is (eq :deepseek
                         (getf (provider-config-summary
                                (provider-registry-find providers :primary))
                               :kind)))
                 (is (equal '(:skill-a) (skill-registry-ids skills)))
                 (is (string= "base-sink"
                              (ailh-observability:observability-service-name
                               observability)))
                 (ap304-assert-professional-context-keys-present context))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (ap304-assert-clean-services kernel context registry)))
        (ap304-shutdown-host host)))))

(test dynamic-pilot-plugin-replacement-consumers-observed
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (ap304-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (skills-b
             (ap304-write-skill-fixture
              (merge-pathnames "skills-b/" directory)
              :skill-b "Skill B instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (profile (ap304-write-base-profile directory skills-a))
           (host nil))
      (unwind-protect
           (let* ((fixture (ap304-build-host directory plugin-root profile))
                  (context (getf fixture :context))
                  (registry (getf fixture :registry))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host))))
             (ailh-boot:bootstrap-activate-plugin-tree host :start t)
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (kernel-service-registry kernel))
                    (replacement-provider
                      (ailh-llm-providers:make-deepseek-provider-plugin
                       :id :provider/deepseek
                       :provider-id :replacement-provider
                       :model "replacement-model"))
                    (replacement-skills
                      (ailh-skills::make-skills-core-plugin
                       :id :core/skills
                       :skill-directories (list skills-b)
                       :layer-name :dynamic-skills))
                    (replacement-observability
                      (ailh-observability:make-observability-core-plugin
                       :id :core/observability
                       :service-name "dynamic-sink"
                       :otlp-endpoint "http://127.0.0.1:4320/v1/logs")))
               (is (eq replacement-provider
                       (kernel-replace-plugin kernel :provider/deepseek
                                              replacement-provider)))
               (is (eq :started (plugin-status replacement-provider)))
               (let ((providers
                       (service-registry-resolve services :provider-registry)))
                 (is (equal '(:replacement-provider)
                            (provider-registry-ids providers)))
                 (signals unknown-provider
                   (resolve-provider context :primary))
                 (is (eq :deepseek
                         (getf (provider-config-summary
                                (resolve-provider
                                 context :replacement-provider))
                               :kind)))
                 (is (string= "replacement-model"
                              (getf (provider-config-summary
                                     (resolve-provider
                                      context :replacement-provider))
                                    :model))))
               (is (ap304-diagnostics-data-p
                    sink :provider-id :replacement-provider))
               (let ((transaction (car (last (kernel-transactions kernel)))))
                 (is (eq :replace (plugin-transaction-operation transaction)))
                 (is (eq :committed (plugin-transaction-status transaction))))
               (is (eq replacement-skills
                       (kernel-replace-plugin kernel :core/skills
                                              replacement-skills)))
               (is (eq :started (plugin-status replacement-skills)))
               (let ((skills
                       (service-registry-resolve services :skill-registry)))
                 (is (equal '(:skill-b) (skill-registry-ids skills)))
                 (is (null (ailh-skills:skill-registry-find skills :skill-a)))
                 (is (not (null (ailh-skills:skill-registry-find
                                 skills :skill-b))))
                 (is (eq skills
                         (ailh-skills:context-skill-registry context))))
               (is (ap304-diagnostics-data-p sink :service-id :skill-registry))
               (is (eq replacement-observability
                       (kernel-replace-plugin kernel :core/observability
                                              replacement-observability)))
               (is (eq :started (plugin-status replacement-observability)))
               (let ((observability
                       (service-registry-resolve
                        services :observability-hooks)))
                 (is (string= "dynamic-sink"
                              (ailh-observability:observability-service-name
                               observability)))
                 (is (eq observability
                         (ailh-observability:context-observability-service
                          context))))
               (is (ap304-diagnostics-data-p
                    sink :service-id :observability-hooks))
               (ap304-assert-professional-context-keys-present context)
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (ap304-assert-clean-services kernel context registry)))
        (ap304-shutdown-host host)))))

(test dynamic-pilot-replacement-failure-rolls-back-and-cleans-effects
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (ap304-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (profile (ap304-write-base-profile directory skills-a))
           (host nil))
      (unwind-protect
           (let* ((fixture (ap304-build-host directory plugin-root profile))
                  (context (getf fixture :context))
                  (registry (getf fixture :registry))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host))))
             (ailh-boot:bootstrap-activate-plugin-tree host :start t)
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (kernel-service-registry kernel)))
               (handler-case
                     (progn
                       (kernel-replace-plugin
                        kernel :provider/deepseek
                        (make-ap304-failing-replacement-plugin
                         :id :provider/deepseek
                         :required-service-injections
                         '((:id :provider-registry :contract-version "1.0"))
                         :leak-key :ap304/provider-leak))
                       (fail "Expected PLUGIN-REPLACE-ERROR."))
                   (plugin-replace-error (condition)
                     (is (eq :replace
                             (plugin-transaction-error-operation condition)))
                     (is (eq :provider/deepseek
                             (plugin-transaction-error-plugin-id condition)))
                     (is (null (plugin-transaction-error-rollback-errors
                                condition)))))
                 (is (not (context-has-p context :ap304/provider-leak)))
                 (let* ((old-provider (kernel-find-plugin kernel :provider/deepseek))
                        (providers
                          (service-registry-resolve services :provider-registry))
                        (transaction
                          (car (last (kernel-transactions kernel)))))
                   (is (eq :started (plugin-status old-provider)))
                   (is (eq :rolled-back
                           (plugin-transaction-status transaction)))
                   (is (equal '(:primary) (provider-registry-ids providers)))
                   (is (eq :deepseek
                           (getf (provider-config-summary
                                  (resolve-provider context :primary))
                                 :kind))))
                 (let ((old-skills (kernel-find-plugin kernel :core/skills)))
                   (handler-case
                       (progn
                         (kernel-replace-plugin
                          kernel :core/skills
                          (make-ap304-failing-replacement-plugin
                           :id :core/skills
                           :service-contracts '((:id :skill-registry :version "1.0"))
                           :leak-key :ap304/skills-leak))
                         (fail "Expected PLUGIN-REPLACE-ERROR."))
                     (plugin-replace-error (condition)
                       (is (null (plugin-transaction-error-rollback-errors
                                  condition)))))
                   (is (not (context-has-p context :ap304/skills-leak)))
                   (is (eq :started (plugin-status old-skills)))
                   (is (eq :rolled-back
                           (plugin-transaction-status
                            (car (last (kernel-transactions kernel))))))
                   (let ((skills
                           (service-registry-resolve services :skill-registry)))
                     (is (equal '(:skill-a) (skill-registry-ids skills)))
                     (is (eq skills
                             (ailh-skills:context-skill-registry context)))))
                 (let ((old-observability
                         (kernel-find-plugin kernel :core/observability)))
                   (handler-case
                       (progn
                         (kernel-replace-plugin
                          kernel :core/observability
                          (make-ap304-failing-replacement-plugin
                           :id :core/observability
                           :service-contracts
                           '((:id :observability-hooks :version "1.0"))
                           :leak-key :ap304/observability-leak))
                         (fail "Expected PLUGIN-REPLACE-ERROR."))
                     (plugin-replace-error (condition)
                       (is (null (plugin-transaction-error-rollback-errors
                                  condition)))))
                   (is (not (context-has-p context :ap304/observability-leak)))
                   (is (eq :started (plugin-status old-observability)))
                   (is (eq :rolled-back
                           (plugin-transaction-status
                            (car (last (kernel-transactions kernel))))))
                   (let ((observability
                           (service-registry-resolve
                            services :observability-hooks)))
                     (is (string= "base-sink"
                                  (ailh-observability:observability-service-name
                                   observability)))
                     (is (eq observability
                             (ailh-observability:context-observability-service
                              context)))))
                 (is (ap304-diagnostics-data-p sink :provider-id :primary))
                 (is (equal '(:primary)
                            (provider-registry-ids
                             (service-registry-resolve
                              services :provider-registry))))
                 (ap304-assert-professional-context-keys-present context)
                 (ailh-boot:bootstrap-shutdown host)
                 (setf host nil)
                 (ap304-assert-clean-services kernel context registry)))
        (ap304-shutdown-host host)))))

(test profile-activation-failure-cleans-started-pilot-plugins
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (ap304-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (profile (ap304-write-base-profile directory skills-a))
           (provider-conflict-patch
             (ap304-write-form
              directory "ap304-provider-conflict.sexp"
              "(:plugins ((:id :ap304-provider-conflict :plugin :provider/openai-compatible :config (:provider-id :primary :replace-provider nil))))"))
           (host nil))
      (unwind-protect
           (let* ((fixture (ap304-build-host directory plugin-root profile
                                              (list provider-conflict-patch)))
                  (context (getf fixture :context))
                  (registry (getf fixture :registry))
                  (host (setf host (getf fixture :host)))
                  (condition-seen nil))
             (handler-case
                 (progn
                   (ailh-boot:bootstrap-activate-plugin-tree host :start t)
                   (fail "Expected BOOTSTRAP-FAIL-FAST-ERROR."))
               (ailh-boot:bootstrap-fail-fast-error (condition)
                 (setf condition-seen t)
                 (is (eq :bootstrap/partial-startup
                         (ailh-boot:bootstrap-fail-fast-error-code condition)))
                 (is (eq :start
                         (ailh-boot:bootstrap-fail-fast-error-stage condition)))
                 (is (not (null
                           (ailh-boot:bootstrap-fail-fast-error-issues
                            condition))))))
             (is (not (null condition-seen)))
             (is (eq :failed (ailh-boot:bootstrap-host-state host)))
             (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
               (is (not (ailh-kernel:kernel-running-p kernel)))
               (is (null (service-registry-find
                          (kernel-service-registry kernel) :skill-registry)))
               (is (null (service-registry-find
                          (kernel-service-registry kernel)
                          :observability-hooks)))
               (is (null (service-registry-find
                          (kernel-service-registry kernel)
                          :provider-registry))))
             (is (not (context-has-p
                       context
                       ailh-observability:+observability-service-context-key+)))
             (is (not (context-has-p
                       context
                       ailh-skills::+skill-registry-context-key+)))
             (is (not (context-has-p context ailh-llm:+model-gateway-context-key+)))
             (is (not (context-has-p context ailh-llm:+provider-registry-context-key+)))
             (is (null (ailh-runtime:runtime-capability-find
                        registry :model-gateway)))
             (is (not (getf (ailh-boot:bootstrap-host-health host) :ok)))
             (setf host nil))
        (ap304-shutdown-host host)))))
