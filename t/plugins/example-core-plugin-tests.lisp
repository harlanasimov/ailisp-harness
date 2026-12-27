(in-package #:ailh-tests)

(in-suite :ailh-example-core-plugin)

(test example-core-plugin-model-validation-and-runtime
  (let* ((item (ailh-example:make-example-item
                :id :alpha :label "Alpha" :tags '("x" "y")))
         (runtime (ailh-example:make-example-runtime)))
    (is (eq :alpha (ailh-example:example-item-id item)))
    (is (string= "Alpha" (ailh-example:example-item-label item)))
    (is (equal '("x" "y") (ailh-example:example-item-tags item)))
    (signals ailh-example:invalid-example-item
      (ailh-example:make-example-item :id nil :label "Alpha"))
    (signals ailh-example:invalid-example-item
      (ailh-example:make-example-item :id :alpha :label ""))
    (signals ailh-example:invalid-example-item
      (ailh-example:make-example-item :id :alpha :label "Alpha" :tags '("")))
    (signals ailh-example:example-error
      (ailh-example:make-function-example-adapter :id :bad :function 42))
    (signals ailh-example:example-error
      (ailh-example:example-runtime-render runtime :default item))
    (ailh-example:example-runtime-register
     runtime (ailh-example:make-default-example-adapter))
    (is (string= "alpha/Alpha [x,y]"
                 (ailh-example:example-runtime-render runtime :default item)))
    (is (typep (ailh-example:example-runtime-find runtime :default)
               'ailh-example:function-example-adapter))
    (is (null (ailh-example:example-runtime-find runtime :missing)))))

(test example-core-plugin-lifecycle-publishes-service-and-contribution
  (let* ((kernel (make-kernel))
         (context (kernel-context kernel))
         (plugin (ailh-example:make-example-core-plugin :prefix "demo"))
         (item (ailh-example:make-example-item :id :alpha :label "Alpha")))
    (is (eq :core/example (plugin-id plugin)))
    (is (equal '(:prefix "demo") (plugin-config plugin)))
    (is (equal '((:id :example/service :version "1.0"))
               (plugin-provided-services plugin)))
    (is (equal '(:example-renderer) (plugin-capabilities plugin)))
    (signals invalid-plugin-config-value
      (ailh-example:make-example-core-plugin :prefix 42))
    (kernel-register-plugin kernel plugin)
    (is (eq :degraded (plugin-health plugin context)))
    (kernel-start kernel)
    (is (eq :activated (plugin-state plugin)))
    (let ((runtime (context-resolve-service context :example/service)))
      (is (typep runtime 'ailh-example:example-runtime))
      (is (eq runtime (ailh-example:example-core-plugin-runtime plugin)))
      (is (string= "alpha/Alpha" (ailh-example:example-runtime-render
                                   runtime :default item)))
      (is (string= "demo:Alpha" (ailh-example:example-runtime-render
                                  runtime :prefixed item))))
    (let ((runtime (context-resolve-service context :example/service)))
      (multiple-value-bind (contribution found-p)
          (scope-find (kernel-plugin-scope kernel :core/example)
                      :example :runtime)
        (is (not (null found-p)))
        (is (eq contribution runtime))))
    (let ((health (kernel-health-check kernel)))
      (is (getf health :ok))
      (is (eq :healthy
              (getf (first (getf health :plugins)) :health))))
    (kernel-stop kernel)
    (is (eq :stopped (plugin-state plugin)))
    (is (not (context-service-present-p context :example/service)))
    (is (null (kernel-plugin-scope kernel :core/example)))))

(test example-core-plugin-catalog-bundle-and-bootstrap-host
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor (ailh-boot:core-plugin-catalog-find-descriptor
                      catalog :core/example)))
    (is (not (null descriptor)))
    (is (string= "ailh-example"
                 (ailh-kernel:plugin-descriptor-system descriptor)))
    (is (string= "AILH-EXAMPLE:MAKE-EXAMPLE-CORE-PLUGIN"
                 (ailh-kernel:plugin-descriptor-factory descriptor)))
    (is (equal '((:id :example/service :version "1.0"))
               (ailh-kernel:plugin-descriptor-provided-services descriptor)))
    (is (equal '(:core-example)
               (ailh-boot:core-plugin-descriptor-bundle-ids
                catalog :core/example)))
    (is (not (member :core/example
                     (getf (ailh-boot:core-plugin-bundle-assembly
                            catalog :bundles '(:core-base))
                           :plugin-ids)
                     :test #'eq)))
    (is (member :core/example
                (getf (ailh-boot:core-plugin-bundle-assembly
                       catalog :bundles '(:core-example))
                      :plugin-ids)
                :test #'eq)))
  (let ((host (ailh-boot:make-bootstrap-host)))
    (unwind-protect
         (progn
           (ailh-boot:bootstrap-load-core-plugin-bundles
            host :bundles '(:core-example))
           (ailh-boot:bootstrap-start host)
           (let* ((kernel (ailh-boot:bootstrap-host-kernel host))
                  (context (ailh-boot:bootstrap-host-context host))
                  (runtime (context-resolve-service context :example/service)))
             (is (typep runtime 'ailh-example:example-runtime))
             (is (member :core/example (mapcar #'plugin-id (kernel-plugins kernel))
                         :test #'eq))
             (is (eq :activated
                     (plugin-state
                      (find :core/example (kernel-plugins kernel)
                            :key #'plugin-id))))
             (is (search "Alpha"
                         (ailh-example:example-runtime-render
                          runtime :default
                          (ailh-example:make-example-item
                           :id :alpha :label "Alpha"))))))
      (ailh-boot:bootstrap-shutdown host))))
