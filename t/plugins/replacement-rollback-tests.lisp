(in-package #:ailh-tests)

(in-suite :ailh-plugin-replacement)

(defclass replacement-failing-replacement-plugin (plugin)
  ((failure-message :initarg :failure-message
                    :initform "Pilot replacement failed."
                    :reader replacement-failing-replacement-plugin-failure-message)
   (leak-key :initarg :leak-key
             :initform nil
             :reader replacement-failing-replacement-plugin-leak-key))
  (:documentation "Test plugin that starts, leaks a context key, then fails."))

(defun make-replacement-failing-replacement-plugin
    (&key id service-contracts required-service-injections leak-key
          (failure-message "Pilot replacement failed."))
  (make-instance 'replacement-failing-replacement-plugin
                 :id id
                 :name "Failing pilot replacement"
                 :version "1.0.0"
                 :runtime-min-version ailh-kernel:+ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts service-contracts
                 :required-service-injections required-service-injections
                 :leak-key leak-key
                 :failure-message failure-message))

(defmethod plugin-start ((plugin replacement-failing-replacement-plugin) context)
  (let ((leak-key (replacement-failing-replacement-plugin-leak-key plugin)))
    (when leak-key
      (let ((marker (list :leaked (plugin-id plugin))))
        (context-set context leak-key marker)
        (plugin-register-effect
         (lambda ()
           (when (eq (context-get context leak-key nil) marker)
             (context-remove context leak-key)))
         :description "clean up replacement replacement leak marker"))))
  (error "~A" (replacement-failing-replacement-plugin-failure-message plugin)))

(defun replacement-write-skill-fixture (directory id instruction)
  (ensure-directories-exist (uiop:ensure-directory-pathname directory))
  (m23-write-skill directory (string-downcase (symbol-name id)) instruction)
  (namestring (uiop:ensure-directory-pathname directory)))

(defun replacement-write-external-plugin
    (plugin-root subdirectory id system factory service-id)
  (let* ((directory
           (merge-pathnames (format nil "~A/" subdirectory) plugin-root))
         (manifest (merge-pathnames "plugin.sexp" directory)))
    (m24-write-file
     manifest
     (format nil "(:id ~S :system ~S :factory ~S :description \"replacement external replacement test plugin.\" :version \"1.0.0\" :runtime-min-version ~S :manifest-version 1 :service-contracts ((:id ~S :version \"1.0\")))~%"
             id system factory ailh-kernel:+ailisp-harness-version+
             service-id))
    directory))

(defun replacement-write-base-profile (directory skills-directory)
  (let ((path (merge-pathnames "replacement-base.sexp" directory)))
    (m24-write-file
     path
     (format nil "(:id \"replacement-base\" :plugin-bundles (:core-base) :plugins ((:id :replacement-provider :plugin :provider/deepseek :config (:provider-id :primary :model \"deepseek-chat\")) (:id :replacement-skills :plugin :core/skills :config (:skill-directories (~S) :layer-name :base-skills :priority 10)) (:id :replacement-observability :plugin :core/observability :config (:service-name \"base-sink\" :otlp-endpoint \"http://127.0.0.1:4318/v1/logs\"))))~%"
             (namestring (uiop:ensure-directory-pathname skills-directory))))
    path))

(defun replacement-write-form (directory name text)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file path text)
    path))

(defun replacement-build-host (directory plugin-root profile &optional patches)
  (let* ((catalog (ailh-kernel:make-plugin-catalog
                   :descriptors
                   (ailh-kernel:discover-plugin-descriptors plugin-root)))
         (resolved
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
                 :catalog catalog
                 :profile-plugin-tree tree))))

(defun replacement-shutdown-host (host)
  (when host
    (handler-case
        (ailh-boot:bootstrap-shutdown host)
      (error () nil))))

(defun replacement-diagnostics-data-p (sink key value)
  (some (lambda (entry)
          (equal (getf (getf entry :data) key) value))
        (recording-diagnostics-entries sink)))

(defun replacement-runtime-model-report (context workspace service-registry)
  (let ((config (make-runtime-config
                 :id "replacement-runtime"
                 :workspace-root (namestring workspace)
                 :workspace-directory (namestring workspace)))
        (runtime nil))
    (unwind-protect
         (progn
           (setf runtime (make-runtime :context context
                                       :config config
                                       :service-registry service-registry))
           (runtime-model-report runtime))
      (when runtime
        (handler-case
            (runtime-close runtime)
          (error () nil))))))

(defun replacement-assert-clean-services (kernel context)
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
    ))

(defun replacement-assert-professional-context-keys-present (context)
  (is (context-has-p
       context
       ailh-observability:+observability-service-context-key+))
  (is (context-has-p context ailh-skills::+skill-registry-context-key+))
  (is (context-has-p context ailh-llm:+model-gateway-context-key+))
  (is (context-has-p context ailh-llm:+provider-registry-context-key+)))

(test profile-patch-swaps-pilot-provider-skills-and-observability
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (replacement-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (skills-b
             (replacement-write-skill-fixture
              (merge-pathnames "skills-b/" directory)
              :skill-b "Skill B instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (workspace (merge-pathnames "workspace/" directory))
           (profile (replacement-write-base-profile directory skills-a))
           (swap-patch
             (replacement-write-form
              directory "replacement-swap.sexp"
              (format nil "(:plugins ((:id :replacement-provider :plugin :provider/openai-compatible :replace t :config (:provider-id :primary :model \"gpt-4o-mini\")) (:id :replacement-skills :plugin :custom/skills :replace t :service-binding :skill-registry :config (:id :custom/skills :skill-directories (~S) :layer-name :patched-skills :priority 20)) (:id :replacement-observability :plugin :custom/observability :replace t :service-binding :observability-hooks :config (:id :custom/observability :service-name \"patched-sink\" :otlp-endpoint \"http://127.0.0.1:4319/v1/logs\" :provenance-enabled nil))))~%"
                      skills-b)))
           (host nil))
      (ensure-directories-exist workspace)
      (replacement-write-external-plugin
       plugin-root "custom-skills" :custom/skills
       "ailh-skills" "AILH-SKILLS::MAKE-SKILLS-CORE-PLUGIN"
       :skill-registry)
      (replacement-write-external-plugin
       plugin-root "custom-observability" :custom/observability
       "ailh-observability" "AILH-OBSERVABILITY:MAKE-OBSERVABILITY-CORE-PLUGIN"
       :observability-hooks)
      (unwind-protect
           (let* ((fixture (replacement-build-host directory plugin-root profile
                                              (list swap-patch)))
                  (context (getf fixture :context))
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
                     (replacement-runtime-model-report
                      context workspace
                      (kernel-service-registry
                       (ailh-boot:bootstrap-host-kernel host)))))
               (is (eq :primary (getf model-report :provider-id)))
               (is (getf model-report :provider-found-p))
               (is (equal '(:primary)
                          (getf model-report :registered-providers)))
               (is (eq :openai-compatible
                       (getf (getf model-report :summary) :kind))))
             (is (replacement-diagnostics-data-p sink :provider-id :primary))
             (is (replacement-diagnostics-data-p
                  sink :plugin-id :custom/observability))
             (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (replacement-assert-clean-services kernel context)))
        (replacement-shutdown-host host)))))

(test profile-patch-disables-and-reenables-pilot-plugins
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (replacement-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (profile (replacement-write-base-profile directory skills-a))
           (disable-patch
             (replacement-write-form
              directory "replacement-disable.sexp"
              "(:plugins ((:id :replacement-provider :disabled t) (:id :replacement-skills :disabled t) (:id :replacement-observability :disabled t)))"))
           (enable-patch
             (replacement-write-form
              directory "replacement-enable.sexp"
              "(:plugins ((:id :replacement-provider :disabled nil) (:id :replacement-skills :disabled nil) (:id :replacement-observability :disabled nil)))"))
           (host nil))
      (unwind-protect
           (progn
             (let* ((fixture (replacement-build-host directory plugin-root profile
                                                (list disable-patch)))
                    (context (getf fixture :context))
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
               (replacement-assert-clean-services kernel context))
             (let* ((fixture (replacement-build-host directory plugin-root profile
                                                (list disable-patch
                                                      enable-patch)))
                    (context (getf fixture :context))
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
                 (replacement-assert-professional-context-keys-present context))
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (replacement-assert-clean-services kernel context)))
        (replacement-shutdown-host host)))))

(test dynamic-pilot-plugin-replacement-consumers-observed
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (replacement-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (skills-b
             (replacement-write-skill-fixture
              (merge-pathnames "skills-b/" directory)
              :skill-b "Skill B instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (profile (replacement-write-base-profile directory skills-a))
           (host nil))
      (unwind-protect
           (let* ((fixture (replacement-build-host directory plugin-root profile))
                  (context (getf fixture :context))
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
               (is (replacement-diagnostics-data-p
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
               (is (replacement-diagnostics-data-p sink :service-id :skill-registry))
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
               (is (replacement-diagnostics-data-p
                    sink :service-id :observability-hooks))
               (replacement-assert-professional-context-keys-present context)
               (ailh-boot:bootstrap-shutdown host)
               (setf host nil)
               (replacement-assert-clean-services kernel context)))
        (replacement-shutdown-host host)))))

(test dynamic-pilot-replacement-failure-rolls-back-and-cleans-effects
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (replacement-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (profile (replacement-write-base-profile directory skills-a))
           (host nil))
      (unwind-protect
           (let* ((fixture (replacement-build-host directory plugin-root profile))
                  (context (getf fixture :context))
                  (sink (getf fixture :sink))
                  (host (setf host (getf fixture :host))))
             (ailh-boot:bootstrap-activate-plugin-tree host :start t)
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (kernel-service-registry kernel)))
               (handler-case
                     (progn
                       (kernel-replace-plugin
                        kernel :provider/deepseek
                        (make-replacement-failing-replacement-plugin
                         :id :provider/deepseek
                         :required-service-injections
                         '((:id :provider-registry :contract-version "1.0"))
                         :leak-key :replacement/provider-leak))
                       (fail "Expected PLUGIN-REPLACE-ERROR."))
                   (plugin-replace-error (condition)
                     (is (eq :replace
                             (plugin-transaction-error-operation condition)))
                     (is (eq :provider/deepseek
                             (plugin-transaction-error-plugin-id condition)))
                     (is (null (plugin-transaction-error-rollback-errors
                                condition)))))
                 (is (not (context-has-p context :replacement/provider-leak)))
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
                          (make-replacement-failing-replacement-plugin
                           :id :core/skills
                           :service-contracts '((:id :skill-registry :version "1.0"))
                           :leak-key :replacement/skills-leak))
                         (fail "Expected PLUGIN-REPLACE-ERROR."))
                     (plugin-replace-error (condition)
                       (is (null (plugin-transaction-error-rollback-errors
                                  condition)))))
                   (is (not (context-has-p context :replacement/skills-leak)))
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
                          (make-replacement-failing-replacement-plugin
                           :id :core/observability
                           :service-contracts
                           '((:id :observability-hooks :version "1.0"))
                           :leak-key :replacement/observability-leak))
                         (fail "Expected PLUGIN-REPLACE-ERROR."))
                     (plugin-replace-error (condition)
                       (is (null (plugin-transaction-error-rollback-errors
                                  condition)))))
                   (is (not (context-has-p context :replacement/observability-leak)))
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
                 (is (replacement-diagnostics-data-p sink :provider-id :primary))
                 (is (equal '(:primary)
                            (provider-registry-ids
                             (service-registry-resolve
                              services :provider-registry))))
                 (replacement-assert-professional-context-keys-present context)
                 (ailh-boot:bootstrap-shutdown host)
                 (setf host nil)
                 (replacement-assert-clean-services kernel context)))
        (replacement-shutdown-host host)))))

(test profile-activation-failure-cleans-started-pilot-plugins
  (m24-with-temp-dir (directory)
    (let* ((skills-a
             (replacement-write-skill-fixture
              (merge-pathnames "skills-a/" directory)
              :skill-a "Skill A instructions."))
           (plugin-root (merge-pathnames "plugins/" directory))
           (profile (replacement-write-base-profile directory skills-a))
           (provider-conflict-patch
             (replacement-write-form
              directory "replacement-provider-conflict.sexp"
              "(:plugins ((:id :replacement-provider-conflict :plugin :provider/openai-compatible :config (:provider-id :primary :replace-provider nil))))"))
           (host nil))
      (unwind-protect
           (let* ((fixture (replacement-build-host directory plugin-root profile
                                              (list provider-conflict-patch)))
                  (context (getf fixture :context))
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
             (is (not (getf (ailh-boot:bootstrap-host-health host) :ok)))
             (setf host nil))
        (replacement-shutdown-host host)))))
