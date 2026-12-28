(in-package #:ailh-tests)

(in-suite :ailh-core-plugins)

(test pilot-core-plugin-catalog-config-specs-and-validation
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor-ids (ailh-boot:core-plugin-catalog-plugin-ids catalog)))
    (is (= 56 (length descriptor-ids)))
    (dolist (id '(:core/observability :core/skills
                  :core/credential-provider
                  :provider/deepseek :provider/openai-compatible
                  :provider/anthropic :provider/gemini))
      (is (member id descriptor-ids :test #'eq)))
    (dolist (bundle '(:core-observability :core-skills :core-orchestration
                      :core-providers))
      (is (member bundle (ailh-boot:core-plugin-catalog-bundle-ids catalog)
                  :test #'eq)))
    (let ((observability-descriptor
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/observability))
          (skills-descriptor
            (ailh-boot:core-plugin-catalog-find-descriptor catalog :core/skills))
          (model-descriptor
            (ailh-boot:core-plugin-catalog-find-descriptor catalog :core/model-gateway))
          (credential-descriptor
            (ailh-boot:core-plugin-catalog-find-descriptor
             catalog :core/credential-provider))
          (provider-descriptor
            (ailh-boot:core-plugin-catalog-find-descriptor catalog :provider/deepseek)))
      (is (equal "ailh-observability"
                 (ailh-kernel:plugin-descriptor-system observability-descriptor)))
      (is (equal "ailh-skills"
                 (ailh-kernel:plugin-descriptor-system skills-descriptor)))
      (is (equal "ailh-llm"
                 (ailh-kernel:plugin-descriptor-system model-descriptor)))
      (is (equal "ailh-llm-providers"
                 (ailh-kernel:plugin-descriptor-system credential-descriptor)))
      (is (equal '(:credential-provider)
                 (mapcar (lambda (contract) (getf contract :id))
                         (ailh-kernel:plugin-descriptor-provided-services
                          credential-descriptor))))
      (is (equal "ailh-llm-providers"
                 (ailh-kernel:plugin-descriptor-system provider-descriptor)))
      (is (equal '(:model-gateway :provider-registry)
                 (mapcar (lambda (contract) (getf contract :id))
                         (ailh-kernel:plugin-descriptor-provided-services
                          model-descriptor))))
      (is (equal '((:id :provider-registry :contract-version "1.0"))
                 (ailh-kernel:plugin-descriptor-required-services
                  provider-descriptor)))
      (is (equal '((:id :credential-provider :contract-version "1.0"))
                 (ailh-kernel:plugin-descriptor-optional-services
                  provider-descriptor)))))
  (let ((observability (ailh-observability:make-observability-core-plugin)))
    (is (typep observability 'ailh-observability:observability-plugin))
    (is (equal '(:service-name "ailisp-harness"
                 :provenance-enabled t
                 :cost-enabled t
                 :otlp-endpoint nil)
               (plugin-config observability)))
    (signals invalid-plugin-config-value
      (ailh-observability:make-observability-core-plugin :service-name 42))
    (signals invalid-plugin-config-value
      (ailh-observability:make-observability-core-plugin
       :provenance-enabled :maybe)))
  (let ((gateway-plugin (ailh-llm:make-model-gateway-core-plugin)))
    (is (typep gateway-plugin 'ailh-llm:model-gateway-core-plugin))
    (is (equal '(:name "model-gateway"
                 :max-prompt-tokens nil
                 :max-total-tokens nil
                 :default-timeout nil
                 :request-validation t
                 :access-policy-middleware t
                 :token-estimate-middleware t
                 :budget-middleware t
                 :telemetry-middleware t)
               (plugin-config gateway-plugin)))
    (signals invalid-plugin-config-value
      (ailh-llm:make-model-gateway-core-plugin :max-prompt-tokens "many")))
  (let ((credential-plugin
          (ailh-llm-providers:make-credential-provider-core-plugin)))
    (is (typep credential-plugin
               'ailh-llm-providers:credential-provider-core-plugin))
    (is (equal '(:credential-provider)
               (mapcar (lambda (contract) (getf contract :id))
                       (ailh-kernel:plugin-provided-services credential-plugin)))))
  (let ((provider-plugin
          (ailh-llm-providers:make-deepseek-provider-plugin)))
    (is (typep provider-plugin 'ailh-llm-providers:deepseek-provider-plugin))
    (is (eq :deepseek (plugin-config-value provider-plugin :provider-id)))
    (is (string= "DEEPSEEK_API_KEY"
                 (plugin-config-value provider-plugin :credential-env)))
    (is (not (search "sk-" (princ-to-string (plugin-config provider-plugin)))))
    (signals invalid-plugin-config-value
      (ailh-llm-providers:make-deepseek-provider-plugin :timeout "later")))
  (let ((catalog (make-plugin-catalog))
        (core-catalog (ailh-boot:default-core-plugin-catalog)))
    (catalog-register-descriptor
     catalog
     (ailh-boot:core-plugin-catalog-find-descriptor core-catalog :core/skills))
    (signals invalid-plugin-config-value
      (catalog-load-plugin catalog :core/skills :initargs '(:priority "high")))
    (let ((plugin (catalog-load-plugin catalog :core/skills)))
      (is (equal '(:skill-directories nil :layer-name :plugin :priority 100)
                 (plugin-config plugin))))))

(test pilot-core-plugins-publish-services-effects-health-and-diagnostics
  (let* ((context (make-context))
         (sink (make-recording-diagnostics))
         (host nil))
    (setf (context-diagnostics-sink context) sink)
    (unwind-protect
         (progn
           (setf host (test-make-bootstrap-host :context context))
           (let ((loaded (ailh-boot:bootstrap-load-core-plugin-bundles
                          host
                          :bundles '(:core-base :core-observability
                                     :core-skills :core-providers))))
             (is (= 42 (length loaded)))
             (is (member :core/observability
                         (mapcar #'ailh-kernel:plugin-descriptor-id loaded)
                         :test #'eq))
             (is (member :core/skills
                         (mapcar #'ailh-kernel:plugin-descriptor-id loaded)
                         :test #'eq))
             (is (member :core/credential-provider
                         (mapcar #'ailh-kernel:plugin-descriptor-id loaded)
                         :test #'eq))
             (is (member :provider/deepseek
                         (mapcar #'ailh-kernel:plugin-descriptor-id loaded)
                         :test #'eq))
             (is (member :provider/openai-compatible
                         (mapcar #'ailh-kernel:plugin-descriptor-id loaded)
                         :test #'eq))
             (is (member :provider/anthropic
                         (mapcar #'ailh-kernel:plugin-descriptor-id loaded)
                         :test #'eq))
             (is (member :provider/gemini
                         (mapcar #'ailh-kernel:plugin-descriptor-id loaded)
                         :test #'eq)))
           (ailh-boot:bootstrap-start host)
           (is (eq :started (ailh-boot:bootstrap-host-state host)))
           (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                  (services (kernel-service-registry kernel))
                  (observability
                    (service-registry-resolve services :observability-hooks))
                  (skills (service-registry-resolve services :skill-registry))
                  (gateway (service-registry-resolve services :model-gateway))
                  (credential-provider
                    (service-registry-resolve services :credential-provider))
                  (providers
                    (service-registry-resolve services :provider-registry)))
             (is (typep observability
                        'ailh-observability:observability-service))
             (is (string= "ailisp-harness"
                          (ailh-observability:observability-service-name
                           observability)))
             (is (typep skills 'ailh-skills:skill-registry))
             (is (eq skills (ailh-skills:context-skill-registry context)))
             (is (typep gateway 'ailh-llm:model-gateway))
             (is (eq gateway
                     (context-resolve-service context :model-gateway)))
             (is (eq gateway (context-model-gateway context)))
             (is (= 5 (length (ailh-llm:model-gateway-middleware gateway))))
             (is (typep credential-provider
                        'ailh-llm-providers:environment-credential-provider))
             (is (eq credential-provider
                     (context-resolve-service context :credential-provider)))
             (is (typep providers 'ailh-llm:provider-registry))
             (is (eq providers
                     (context-resolve-service context :provider-registry)))
             (is (equal '(:anthropic :deepseek :gemini :openai-compatible)
                        (sort (provider-registry-ids providers)
                              #'string< :key #'symbol-name)))
             )
           (let ((health (ailh-boot:bootstrap-host-health host)))
             (is (getf health :ok))
             (dolist (plugin-health
                      (getf (getf health :kernel-health) :plugins))
               (is (eq :healthy (getf plugin-health :health)))))
           (let ((entries (recording-diagnostics-entries sink)))
             (flet ((has-data-p (key value)
                      (some (lambda (entry)
                              (eq (getf (getf entry :data) key) value))
                            entries)))
               (is (has-data-p :service-id :observability-hooks))
               (is (has-data-p :service-id :skill-registry))
               (is (has-data-p :service-id :credential-provider))
               (is (has-data-p :plugin-id :core/model-gateway))
               (is (has-data-p :provider-id :deepseek))
               (is (has-data-p :provider-id :openai-compatible))
               (is (has-data-p :provider-id :anthropic))
               (is (has-data-p :provider-id :gemini))))
           (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
             (ailh-boot:bootstrap-shutdown host)
             (let ((services (kernel-service-registry kernel)))
               (dolist (id '(:observability-hooks :skill-registry
                             :model-gateway :credential-provider
                             :provider-registry))
                 (is (null (service-registry-find services id)))))
             (is (not (context-service-present-p context :observability-hooks)))
             (is (not (context-service-present-p context :skill-registry)))
             (is (not (context-service-present-p context :model-gateway)))
             (is (not (context-service-present-p context :credential-provider)))
             (is (not (context-service-present-p context :provider-registry)))
             ))
      (when host
        (ignore-errors (ailh-boot:bootstrap-shutdown host))))))

(test pilot-core-plugins-profile-disable-and-replace
  (m24-with-temp-dir (directory)
    (let* ((skills-directory
             (namestring
              (asdf:system-relative-pathname "ailh" "examples/skills/")))
           (profile (merge-pathnames "pilot-profile.sexp" directory))
           (patch (merge-pathnames "pilot-patch.sexp" directory))
           (plugin-root (merge-pathnames "plugins/" directory))
           (external-dir (merge-pathnames "custom/" plugin-root))
           (external-manifest (merge-pathnames "plugin.sexp" external-dir))
           (host nil))
      (m24-write-file
       external-manifest
       (format nil "(:id :custom/observability :system \"ailh-observability\" :factory \"AILH-OBSERVABILITY:MAKE-OBSERVABILITY-CORE-PLUGIN\" :description \"Replacement observability core plugin.\" :version \"1.0.0\" :kernel-compatibility (:min-version ~S) :manifest-version 2 :dependencies (:required nil :optional nil) :provides (:services ((:id :observability-hooks :version \"1.0\")) :events nil) :consumes (:services nil :events nil) :configuration nil :capabilities nil :permissions nil)~%"
               ailh-kernel:+ailisp-harness-version+))
      (m24-write-file
       profile
       (format nil "(:id \"pilot-profile\" :bundles (:core-base :core-skills :core-providers) :plugins ((:id :custom/observability-row :plugin :core/observability :service-binding :observability-hooks) (:id :provider/openai-compatible :plugin :provider/openai-compatible :disabled t) (:id :core/skills :plugin :core/skills :config (:skill-directories (~S) :layer-name :pilot :priority 7))))~%"
               skills-directory))
      (m24-write-file
       patch
       "(:plugins ((:id :custom/observability-row :plugin :custom/observability :replace t :service-binding :observability-hooks :config (:id :custom/observability :service-name \"replacement-observability\"))))")
      (unwind-protect
           (let* ((catalog (ailh-kernel:make-plugin-catalog
                            :descriptors
                            (ailh-kernel:discover-plugin-descriptors
                             plugin-root)))
                  (resolved (test-compose-bootstrap-profile
                             :profile-path profile
                             :patches (list patch)
                             :base-directory directory
                             :catalog catalog
                             :schema-domain :profile))
                  (tree (test-bootstrap-profile-plugin-tree resolved))
                  (context (make-context))
                  (sink (make-recording-diagnostics)))
             (setf (context-diagnostics-sink context) sink)
             (setf host (test-make-bootstrap-host
                         :context context
                         :catalog catalog
                         :profile-plugin-tree tree))
             (let ((report (test-activate-plugin-tree
                            host :start t)))
               (is (getf report :ok))
               (is (member :custom/observability
                           (getf report :loaded-plugin-ids) :test #'eq))
               (is (member :core/skills
                           (getf report :loaded-plugin-ids) :test #'eq))
               (is (member :provider/deepseek
                           (getf report :loaded-plugin-ids) :test #'eq))
               (is (member :provider/anthropic
                           (getf report :loaded-plugin-ids) :test #'eq))
               (is (member :provider/gemini
                           (getf report :loaded-plugin-ids) :test #'eq))
               (is (not (member :core/observability
                                (getf report :loaded-plugin-ids) :test #'eq)))
               (is (not (member :provider/openai-compatible
                                (getf report :loaded-plugin-ids) :test #'eq))))
             (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                    (services (kernel-service-registry kernel))
                    (observability
                      (service-registry-resolve services :observability-hooks))
                    (providers
                      (service-registry-resolve services :provider-registry))
                    (skills (service-registry-resolve services :skill-registry)))
               (is (typep observability
                          'ailh-observability:observability-service))
               (is (string= "replacement-observability"
                            (ailh-observability:observability-service-name
                             observability)))
               (is (null (kernel-find-plugin kernel :core/observability)))
               (is (eq :activated
                       (plugin-state
                        (kernel-find-plugin kernel :custom/observability))))
               (is (null (kernel-find-plugin kernel
                                             :provider/openai-compatible)))
               (is (equal '(:anthropic :deepseek :gemini)
                          (sort (provider-registry-ids providers)
                                #'string< :key #'symbol-name)))
               (is (eq skills (ailh-skills:context-skill-registry context)))
               (is (not (null (ailh-skills:skill-registry-find
                               skills :equity-research)))))
             (let ((health (ailh-boot:bootstrap-host-health host)))
               (is (getf health :ok)))
             (let ((kernel (ailh-boot:bootstrap-host-kernel host)))
               (ailh-boot:bootstrap-shutdown host)
               (is (null (service-registry-find
                          (kernel-service-registry kernel)
                          :observability-hooks)))))
        (when host
          (ignore-errors (ailh-boot:bootstrap-shutdown host)))))))

(test replacing-model-gateway-provider-rebinds-provider-plugins
  (let ((kernel (make-kernel)))
    (unwind-protect
         (progn
           (kernel-register-plugin
            kernel (ailh-llm:make-model-gateway-core-plugin
                    :id :core/model-gateway))
           (kernel-register-plugin
            kernel (ailh-llm-providers:make-deepseek-provider-plugin
                    :id :provider/deepseek))
           (kernel-start kernel)
           (let* ((context (kernel-context kernel))
                  (old-registry (context-resolve-service
                                 context :provider-registry))
                  (old-gateway (context-resolve-service
                                context :model-gateway))
                  (replacement
                    (ailh-llm:make-model-gateway-core-plugin
                     :id :core/model-gateway
                     :name "replacement-model-gateway")))
             (is (not (null (provider-registry-find old-registry :deepseek))))
             (is (eq replacement
                     (kernel-replace-plugin kernel
                                            :core/model-gateway
                                            replacement)))
             (let* ((new-registry (context-resolve-service
                                   context :provider-registry))
                    (new-gateway (context-resolve-service
                                  context :model-gateway))
                    (provider-plugin
                      (kernel-find-plugin kernel :provider/deepseek)))
               (is (not (eq old-registry new-registry)))
               (is (not (eq old-gateway new-gateway)))
               (is (eq :closed (gateway-state old-gateway)))
               (is (not (eq :closed (gateway-state new-gateway))))
               (is (eq new-registry
                       (ailh-llm:model-gateway-provider-registry
                        new-gateway)))
               (is (not (null (provider-registry-find
                               new-registry :deepseek))))
               (is (member (plugin-state provider-plugin)
                           '(:activated))))))
      (ignore-errors (kernel-stop kernel)))))
