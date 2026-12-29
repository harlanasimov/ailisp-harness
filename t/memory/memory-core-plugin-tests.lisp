(in-package #:ailh-tests)

(in-suite :ailh-memory)

(test core-memory-plugin-catalog-descriptor-and-bundle
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor (ailh-boot:core-plugin-catalog-find-descriptor
                      catalog :core/memory))
         (bundle-ids (ailh-boot:core-plugin-catalog-bundle-ids catalog))
         (memory-bundle (ailh-boot:core-plugin-bundle-assembly
                         catalog :bundles '(:core-memory)))
         (base (ailh-boot:core-plugin-bundle-assembly
                catalog :bundles '(:core-base))))
    (is (not (null descriptor)))
    (is (eq :core/memory (ailh-kernel:plugin-descriptor-id descriptor)))
    (is (string= "ailh-memory"
                 (ailh-kernel:plugin-descriptor-system descriptor)))
    (is (string= "AILH-MEMORY:MAKE-MEMORY-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory descriptor)))
    (is (equal '((:id :memory-service :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services descriptor)))
    (is (member :core-memory bundle-ids :test #'eq))
    (is (getf memory-bundle :ok))
    (is (equal '(:core/memory) (getf memory-bundle :plugin-ids)))
    (is (not (member :core/memory (getf base :plugin-ids) :test #'eq))
        "memory must remain an opt-in bundle")))

(test core-memory-plugin-construction-config-and-health
  (let ((plugin (ailh-memory:make-memory-core-plugin)))
    (is (typep plugin 'ailh-memory:memory-core-plugin))
    (is (eq :core/memory (ailh-kernel:plugin-id plugin)))
    (is (equal '(:memory-service)
               (mapcar (lambda (contract) (getf contract :id))
                       (ailh-kernel:plugin-provided-services plugin))))
    (is (string= "default-memory-service"
                 (ailh-kernel:plugin-config-value plugin :service-name)))
    (is (eq :hybrid (ailh-kernel:plugin-config-value plugin :default-mode)))
    (is (= 20 (ailh-kernel:plugin-config-value plugin :max-results)))
    (is (= 1024
           (ailh-kernel:plugin-config-value plugin :default-token-budget)))
    (is (eq t (ailh-kernel:plugin-config-value plugin :require-provenance)))
    (is (eq :degraded (ailh-kernel:plugin-health plugin nil))))
  (let ((configured (ailh-memory:make-memory-core-plugin
                     :default-mode :keyword :max-results 5
                     :default-token-budget 128 :require-provenance nil
                     :respect-tenant-isolation nil)))
    (is (eq :keyword (ailh-kernel:plugin-config-value configured
                                                      :default-mode)))
    (is (= 5 (ailh-kernel:plugin-config-value configured :max-results)))
    (is (= 128 (ailh-kernel:plugin-config-value configured
                                                :default-token-budget)))
    (is (null (ailh-kernel:plugin-config-value configured
                                               :require-provenance)))
    (is (null (ailh-kernel:plugin-config-value configured
                                               :respect-tenant-isolation))))
  (signals ailh-memory:memory-validation-failed
    (ailh-memory:make-memory-core-plugin :default-mode :unknown))
  (signals ailh-memory:memory-validation-failed
    (ailh-memory:make-memory-core-plugin :max-results 0))
  (signals ailh-memory:memory-validation-failed
    (ailh-memory:make-memory-core-plugin :default-token-budget -1))
  (signals ailh-memory:memory-validation-failed
    (ailh-memory:make-memory-core-plugin :service 42)))

(test core-memory-plugin-service-and-config-domain
  (let* ((service (ailh-memory:make-memory-service))
         (plugin (ailh-memory:make-memory-core-plugin :service service)))
    (is (eq :healthy (ailh-memory:memory-service-health service)))
    (is (eq :healthy (ailh-kernel:plugin-health plugin nil)))
    (is (eq :memory-service
            (getf (first (ailh-kernel:plugin-provided-services plugin)) :id))))
  (let ((keys (ailh-config:config-schema-domain-keys
               (ailh-config:default-config-schema-registry) :memory)))
    (is (member :memory-enabled keys))
    (is (member :memory-default-mode keys))
    (is (member :memory-default-token-budget keys))))
