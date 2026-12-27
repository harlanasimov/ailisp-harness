(in-package #:ailh-tests)

(in-suite :ailh-loader)

(defun plugins-directory ()
  (asdf:system-relative-pathname "ailh-tests" "examples/plugins/"))

(defun call-with-temp-descriptor-file (content function)
  (let ((path (merge-pathnames
               (format nil "ailisp-harness-test-~A.sexp" (gensym))
               (uiop:temporary-directory))))
    (unwind-protect
         (progn
           (with-open-file (stream path
                                   :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create)
             (write-string content stream))
           (funcall function path))
      (when (probe-file path)
        (delete-file path)))))

(defun hello-catalog ()
  (make-plugin-catalog
   :descriptors (discover-plugin-descriptors (plugins-directory))))

(test load-hello-descriptor-from-manifest
  (let* ((manifest (merge-pathnames "hello/plugin.sexp" (plugins-directory)))
         (descriptor (load-plugin-descriptor manifest)))
    (is (eq :hello (plugin-descriptor-id descriptor)))
    (is (string= "ailh-plugin-hello"
                 (plugin-descriptor-system descriptor)))
    (is (string= "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
                 (plugin-descriptor-factory descriptor)))
    (is (search "Reference plugin" (plugin-descriptor-description descriptor)))
    (is (string= "1.0.0" (plugin-descriptor-version descriptor)))
    (is (string= "0.3.1" (plugin-descriptor-kernel-min-version descriptor)))
    (is (= 2 (plugin-descriptor-manifest-version descriptor)))
    (is (equal '((:id :hello/greeting :version "1.0"))
               (plugin-descriptor-provided-services descriptor)))
    (is (not (null (plugin-descriptor-source descriptor))))))

(test discover-plugin-descriptors-finds-hello
  (is (equal '(:hello)
             (mapcar #'plugin-descriptor-id
                     (discover-plugin-descriptors (plugins-directory)))))
  (is (null (discover-plugin-descriptors
             (merge-pathnames "no-such-directory/" (plugins-directory))))))

(test invalid-descriptor-files-are-rejected
  (flet ((bad (content)
           (call-with-temp-descriptor-file
            content
            (lambda (path)
              (signals invalid-plugin-descriptor
                (load-plugin-descriptor path))))))
    (bad "")
    (bad "(:id :x :system \"s\" :factory \"f\") (:trailing)")
    (bad "(:id :x :system \"s\" :factory \"f\" :bogus 1)")
    (bad "(:id :x :system \"\" :factory \"f\")")
    (bad "(:id :x :system \"s\" :factory 42)")
    (bad "(:id :x :system \"s\" :factory \"f\" :description 7)")
    (bad "(:id :x :system \"s\" :factory \"f\" :id :y)")
    (bad "(:id :x :system \"s\" :factory \"f\" :runtime-min-version \"0.3.1\")")
    (bad "(:id :x :system \"s\" :factory \"f\" :depends-on (:core))")
    (bad "(:id :x :system \"s\" :factory \"f\" :service-contracts ((:id :x :version \"1.0\")))")
    (bad "(:id :x :system \"s\" :factory \"f\" :required-service-injections (:x))")))

(test make-plugin-descriptor-validates-arguments
  (signals invalid-plugin-descriptor
    (make-plugin-descriptor :id nil :system "s" :factory "f"))
  (signals invalid-plugin-descriptor
    (make-plugin-descriptor :id :x :system "" :factory "f"))
  (signals invalid-plugin-descriptor
    (make-plugin-descriptor :id :x :system "s" :factory nil)))

(test catalog-registers-and-lists-descriptors
  (let* ((alpha (make-plugin-descriptor :id :alpha :system "s1" :factory "f1"))
         (beta (make-plugin-descriptor :id :beta :system "s2" :factory "f2"))
         (catalog (make-plugin-catalog :descriptors (list alpha beta))))
    (is (eq alpha (catalog-find-descriptor catalog :alpha)))
    (is (null (catalog-find-descriptor catalog :missing)))
    (is (equal '(:alpha :beta) (catalog-plugin-ids catalog)))
    (is (equal (list alpha beta) (catalog-descriptors catalog)))
    (signals duplicate-plugin-descriptor
      (catalog-register-descriptor
       catalog
       (make-plugin-descriptor :id :alpha :system "s3" :factory "f3")))))

(test catalog-loads-hello-plugin-without-starting
  (let* ((catalog (hello-catalog))
         (kernel (make-kernel))
         (plugin (catalog-load-plugin catalog :hello :kernel kernel)))
    (is (typep plugin 'hello-plugin))
    (is (eq :hello (plugin-id plugin)))
    (is (eq :registered (plugin-state plugin)))
    (is (eq :created (kernel-state kernel)))
    (is (eq plugin (kernel-find-plugin kernel :hello)))
    (is (string= "Hello, AILisp Harness!"
                 (hello-plugin-greeting plugin)))))

(test catalog-load-plugin-forwards-initargs
  (let* ((catalog (hello-catalog))
         (plugin (catalog-load-plugin catalog :hello
                                      :initargs (list :greeting "Hi"
                                                      :recipient "Ada"
                                                      :punctuation "?"))))
    (is (string= "Hi, Ada?" (hello-plugin-greeting plugin)))
    (is (eq :discovered (plugin-state plugin)))))

(test catalog-load-plugin-registers-in-running-kernel-without-starting
  (let* ((catalog (hello-catalog))
         (kernel (make-kernel)))
    (kernel-register-plugin kernel (make-recording-plugin :seed))
    (kernel-start kernel)
    (let ((plugin (catalog-load-plugin catalog :hello :kernel kernel)))
      (is (eq :registered (plugin-state plugin)))
      (is (kernel-running-p kernel))
      (is (not (context-service-present-p (kernel-context kernel)
                                          :hello/greeting))))))

(test catalog-lookup-errors
  (let ((catalog (make-plugin-catalog)))
    (signals unknown-plugin-descriptor
      (catalog-load-plugin catalog :missing))
    (signals unknown-plugin-descriptor
      (catalog-load-plugin-system catalog :missing))))

(test load-plugin-system-wraps-asdf-errors
  (let* ((descriptor (make-plugin-descriptor
                      :id :missing
                      :system "ailisp-harness-definitely-missing-system"
                      :factory "CL:IDENTITY"))
         (catalog (make-plugin-catalog :descriptors (list descriptor))))
    (handler-case
        (progn
          (catalog-load-plugin-system catalog :missing)
          (fail "Expected PLUGIN-LOAD-ERROR to be signaled."))
      (plugin-load-error (condition)
        (is (eq :missing (plugin-load-error-plugin-id condition)))
        (is (string= "ailisp-harness-definitely-missing-system"
                     (plugin-load-error-system condition)))
        (is (typep (plugin-load-error-cause condition) 'error))))))

(test catalog-load-validates-factory-and-instance
  (let* ((system "ailh-plugin-hello")
         (catalog
           (make-plugin-catalog
            :descriptors
            (list (make-plugin-descriptor
                   :id :not-plugin
                   :system system
                   :factory (lambda () 42))
                  (make-plugin-descriptor
                   :id :mismatch
                   :system system
                   :factory (lambda ()
                              (make-hello-plugin :id :hello)))
                  (make-plugin-descriptor
                   :id :not-fbound
                   :system system
                   :factory 'ailh-tests::missing-factory)
                  (make-plugin-descriptor
                   :id :bad-string
                   :system system
                   :factory "NO-SUCH-PACKAGE-xyz:MAKE")))))
    (signals invalid-plugin-instance
      (catalog-load-plugin catalog :not-plugin))
    (handler-case
        (progn
          (catalog-load-plugin catalog :mismatch)
          (fail "Expected PLUGIN-ID-MISMATCH to be signaled."))
      (plugin-id-mismatch (condition)
        (is (eq :mismatch (plugin-id-mismatch-expected-id condition)))
        (is (eq :hello (plugin-id (plugin-error-plugin condition))))))
    (signals invalid-plugin-descriptor
      (catalog-load-plugin catalog :not-fbound))
    (signals invalid-plugin-descriptor
      (catalog-load-plugin catalog :bad-string))))

(test descriptor-source-types-and-built-in-bundle-reports
  (let* ((manifest (merge-pathnames "hello/plugin.sexp" (plugins-directory)))
         (external (load-plugin-descriptor manifest))
         (built-in
           (make-plugin-descriptor
            :id :built-in-probe
            :system "ailh-plugin-hello"
            :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
            :source-type :built-in
            :version "1.0.0"
            :kernel-min-version "0.3.1"))
         (defaulted
           (make-plugin-descriptor :id :defaulted :system "s" :factory "f")))
    (is (eq :external (ailh-kernel:plugin-descriptor-source-type external)))
    (is (eq :built-in (ailh-kernel:plugin-descriptor-source-type built-in)))
    (is (eq :external (ailh-kernel:plugin-descriptor-source-type defaulted)))
    (let ((report (plugin-bundle-report built-in)))
      (is (eq :built-in (getf report :source-type)))
      (is (getf report :manifest-present-p))
      (is (getf report :ok))
      (is (eq :built-in
              (getf (getf report :compatibility) :source-type))))
    (signals invalid-plugin-descriptor
      (make-plugin-descriptor
       :id :bad-source-type
       :system "s"
       :factory "f"
       :source-type :unknown))))

(test descriptor-permissions-are-normalized-and-validated
  (let* ((descriptor
           (make-plugin-descriptor
            :id :permission-probe
            :system "s"
            :factory "f"
            :permissions '(:security "execution" :approval)))
         (catalog (make-plugin-catalog :descriptors (list descriptor))))
    (is (equal '(:security :execution :approval)
               (ailh-kernel:plugin-descriptor-permissions descriptor)))
    (is (null (ailh-kernel:plugin-descriptor-permissions
               (make-plugin-descriptor :id :no-permissions :system "s" :factory "f"))))
    (signals invalid-plugin-descriptor
      (make-plugin-descriptor :id :bad :system "s" :factory "f"
                              :permissions :security))
    (signals invalid-plugin-descriptor
      (make-plugin-descriptor :id :bad :system "s" :factory "f"
                              :permissions '(:security :security)))
    (signals invalid-plugin-descriptor
      (make-plugin-descriptor :id :bad :system "s" :factory "f"
                              :permissions '(42)))
    (is (eq descriptor (catalog-find-descriptor catalog :permission-probe))))
  (call-with-temp-descriptor-file
   "(:id :perm-manifest :system \"s\" :factory \"f\" :version \"1.0.0\" :permissions (:security \"session-persistence\"))"
   (lambda (path)
     (let ((descriptor (load-plugin-descriptor path)))
       (is (equal '(:security :session-persistence)
                  (ailh-kernel:plugin-descriptor-permissions descriptor)))))))

(test external-manifest-metadata-is-loaded-and-normalized
  (let ((descriptor nil))
    (call-with-temp-descriptor-file
     "(:id :meta-probe :system \"s\" :factory \"f\" :version \"1.0.0\" :metadata (:runtime-config (:bindings ((:config-key :label :constant \"external\")))))"
     (lambda (path)
       (setf descriptor (load-plugin-descriptor path))))
    (is (equal '(:runtime-config
                 (:bindings ((:config-key :label :constant "external"))))
               (ailh-kernel:plugin-descriptor-metadata descriptor))))
  (flet ((bad (content)
           (call-with-temp-descriptor-file
            content
            (lambda (path)
              (signals invalid-plugin-descriptor
                (load-plugin-descriptor path))))))
    (bad "(:id :x :system \"s\" :factory \"f\" :metadata 42)")
    (bad "(:id :x :system \"s\" :factory \"f\" :metadata (:runtime-config))")
    (bad "(:id :x :system \"s\" :factory \"f\" :metadata (1 :value))")
    (bad "(:id :x :system \"s\" :factory \"f\" :metadata (:a . 1))")
    (bad "(:id :x :system \"s\" :factory \"f\" :metadata (:runtime-config 1) (:runtime-config 2))")))

(test protected-services-require-trusted-plugin-and-declared-permission
  (flet ((hello-descriptor (permissions &key (source-type :external))
           (make-plugin-descriptor
            :id :hello
            :system "ailh-plugin-hello"
            :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
            :source-type source-type
            :version "1.0.0"
            :kernel-min-version "0.3.1"
            :permissions permissions))
         (protected-kernel ()
           (let ((kernel (make-kernel)))
             (is (equal '(:id :hello/greeting :permission :security
                          :contract-version "1.0")
                        (ailh-kernel:kernel-register-protected-service
                         kernel :hello/greeting
                         :permission :security
                         :contract-version "1.0")))
             (is (equal '(:id :hello/greeting :permission :security
                          :contract-version "1.0")
                        (ailh-kernel:kernel-protected-service-contract
                         kernel :hello/greeting)))
             (is (null (ailh-kernel:kernel-protected-service-contract
                        kernel :hello/other)))
             kernel)))
    ;; External untrusted plugin cannot provide a protected service.
    (let* ((kernel (protected-kernel))
           (catalog (make-plugin-catalog
                     :descriptors (list (hello-descriptor '(:security))))))
      (catalog-load-plugin catalog :hello :kernel kernel)
      (handler-case
          (progn
            (kernel-start kernel)
            (fail "Expected untrusted protected service violation."))
        (protected-service-violation (condition)
          (is (eq :hello/greeting
                  (protected-service-violation-service-id condition)))
          (is (eq :hello (protected-service-violation-plugin-id condition)))
          (is (eq :security
                  (protected-service-violation-required-permission condition)))
          (is (not (protected-service-violation-trusted-p condition))))
        (error (condition)
          (fail "Unexpected condition: ~A" condition))))
    ;; Trusted external plugin without the declared permission is rejected.
    (let* ((kernel (protected-kernel))
           (catalog (make-plugin-catalog
                     :descriptors (list (hello-descriptor nil)))))
      (catalog-load-plugin catalog :hello :kernel kernel :trusted-p t)
      (handler-case
          (progn
            (kernel-start kernel)
            (fail "Expected missing permission violation."))
        (protected-service-violation (condition)
          (is (eq :security
                  (protected-service-violation-required-permission condition)))
          (is (protected-service-violation-trusted-p condition)))))
    ;; Built-in plugin without permission is rejected even though trusted.
    (let* ((kernel (protected-kernel))
           (catalog (make-plugin-catalog
                     :descriptors (list (hello-descriptor nil
                                                          :source-type :built-in)))))
      (catalog-load-plugin catalog :hello :kernel kernel)
      (handler-case
          (progn
            (kernel-start kernel)
            (fail "Expected built-in missing permission violation."))
        (protected-service-violation (condition)
          (is (eq :security
                  (protected-service-violation-required-permission condition)))
          (is (protected-service-violation-trusted-p condition)))))
    ;; Trusted external plugin with permission can provide the service.
    (let* ((kernel (protected-kernel))
           (catalog (make-plugin-catalog
                     :descriptors (list (hello-descriptor '(:security))))))
      (catalog-load-plugin catalog :hello :kernel kernel :trusted-p t)
      (is (eq kernel (kernel-start kernel)))
      (is (not (null (service-registry-find (kernel-service-registry kernel)
                                            :hello/greeting)))))
    ;; Built-in trusted plugin with permission can provide the service.
    (let* ((kernel (protected-kernel))
           (catalog (make-plugin-catalog
                     :descriptors (list (hello-descriptor '(:security)
                                                          :source-type :built-in)))))
      (catalog-load-plugin catalog :hello :kernel kernel)
      (is (eq kernel (kernel-start kernel)))
      (is (not (null (service-registry-find (kernel-service-registry kernel)
                                            :hello/greeting)))))
    ;; Scope-level local override cannot bypass protection either.
    (let* ((kernel (protected-kernel))
           (events (make-event-log))
           (plugin (make-recording-plugin
                    :scope-probe
                    :events events
                    :provided-service (list :id :hello/greeting
                                            :value :local
                                            :scope-p t))))
      (kernel-register-plugin kernel plugin)
      (handler-case
          (progn
            (kernel-start kernel)
            (fail "Expected scope protected service violation."))
        (protected-service-violation (condition)
          (is (eq :hello/greeting
                  (protected-service-violation-service-id condition)))
          (is (eq :scope-probe
                  (protected-service-violation-plugin-id condition))))))))

(test catalog-load-governance-blocks-before-system-load
  (let* ((descriptor (make-plugin-descriptor
                      :id :blocked-load
                      :system "ailisp-harness-definitely-missing-system"
                      :factory "CL:IDENTITY"))
         (catalog (make-plugin-catalog :descriptors (list descriptor)))
         (kernel (make-kernel
                  :authorize
                  (lambda (request)
                    (if (eq (getf request :operation) :plugin/load)
                        (values nil "denied before load")
                        t)))))
    (handler-case
        (progn
          (catalog-load-plugin catalog :blocked-load :kernel kernel)
          (fail "Expected KERNEL-GOVERNANCE-DENIED."))
      (kernel-governance-denied (condition)
        (is (eq :plugin/load (kernel-governance-denied-operation condition)))
        (is (eq :blocked-load (kernel-governance-denied-plugin-id condition)))
        (is (string= "denied before load"
                     (kernel-governance-denied-reason condition)))
        (is (eq :plugin/load
                (getf (kernel-governance-denied-request condition)
                      :operation)))
        (is (null (kernel-find-plugin kernel :blocked-load)))))))

(test catalog-load-governance-blocks-before-factory-instantiation
  (let* ((catalog (hello-catalog))
         (kernel (make-kernel
                  :authorize
                  (lambda (request)
                    (if (eq (getf request :operation) :plugin/instantiate)
                        (values nil "denied before instantiate")
                        t)))))
    (handler-case
        (progn
          (catalog-load-plugin catalog :hello :kernel kernel)
          (fail "Expected KERNEL-GOVERNANCE-DENIED."))
      (kernel-governance-denied (condition)
        (is (eq :plugin/instantiate
                (kernel-governance-denied-operation condition)))
        (is (eq :hello (kernel-governance-denied-plugin-id condition)))
        (is (null (kernel-find-plugin kernel :hello)))))))

(defclass dsl-test-plugin (plugin)
  ()
  (:documentation "Test plugin class bound through DEFINE-PLUGIN :IMPLEMENTATION."))

(test define-plugin-dsl-builds-manifest-descriptor-and-binds-implementation
  (let* ((factory-called nil)
         (descriptor
           (ailh-kernel:define-plugin dsl-test-plugin
             (:id :test/dsl-probe)
             (:version "2.3.4")
             (:description "DSL probe plugin")
             (:kernel-compatibility (:min-version "0.3.1" :max-version "9.0.0"))
             (:dependencies (:required ((:id :core :min-version "0.2.0"))
                            :optional (:extra)))
             (:lifecycle (:activate "AILH-KERNEL:PLUGIN-ACTIVATE"))
             (:provides (:services ((:id :dsl/service :version "1.0"))
                        :events ((:type :dsl/event))))
             (:consumes (:services ((:id :kernel/demo :contract-version "1.0"))
                        :events nil))
             (:configuration (:optional (:flag)))
             (:capabilities (:dsl-capability))
             (:permissions (:network.outbound))
             (:metadata (:owner "dsl"))
             (:implementation dsl-test-plugin))))
    (is (typep descriptor 'ailh-kernel:plugin-descriptor))
    (is (eq :test/dsl-probe (plugin-descriptor-id descriptor)))
    (is (string= "dsl-test-plugin"
                 (plugin-descriptor-system descriptor)))
    (is (string= "2.3.4" (plugin-descriptor-version descriptor)))
    (is (string= "DSL probe plugin"
                 (plugin-descriptor-description descriptor)))
    (is (equal '(:min-version "0.3.1" :max-version "9.0.0")
               (plugin-descriptor-kernel-compatibility descriptor)))
    (is (equal '(:core)
               (plugin-descriptor-required-dependencies descriptor)))
    (is (equal '(:extra)
               (plugin-descriptor-optional-dependencies descriptor)))
    (is (equal '((:id :dsl/service :version "1.0"))
               (plugin-descriptor-provided-services descriptor)))
    (is (equal '((:type :dsl/event))
               (plugin-descriptor-published-events descriptor)))
    (is (equal '((:id :kernel/demo :contract-version "1.0"))
               (plugin-descriptor-required-services descriptor)))
    (is (equal '(:optional (:flag))
               (plugin-descriptor-configuration-requirements descriptor)))
    (is (equal '(:dsl-capability)
               (plugin-descriptor-capabilities descriptor)))
    (is (equal '(:network.outbound)
               (plugin-descriptor-permissions descriptor)))
    (is (equal '(:owner "dsl")
               (ailh-kernel:plugin-descriptor-metadata descriptor)))
    (is (string= "AILH-KERNEL:PLUGIN-ACTIVATE"
                 (getf (plugin-descriptor-lifecycle-entry-points descriptor)
                       :activate)))
    (is (functionp (plugin-descriptor-factory descriptor)))
    (is (not factory-called))
    (let ((plugin (funcall (plugin-descriptor-factory descriptor)
                           :id :test/dsl-probe :version "2.3.4")))
      (is (typep plugin 'dsl-test-plugin)))
    (is (null factory-called)))
  ;; Named default ID from a keyword name and lazy lambda implementation.
  (let ((descriptor
          (ailh-kernel:define-plugin :test/lazy
            (:version "1.0.0")
            (:implementation (lambda (&rest initargs)
                               (declare (ignore initargs))
                               (error "Factory must not run during macro expansion."))))))
    (is (eq :test/lazy (plugin-descriptor-id descriptor)))
    (is (functionp (plugin-descriptor-factory descriptor))))
  ;; Macro expansion rejects unknown, duplicate, and conflicting clauses.
  (signals invalid-plugin-descriptor
    (macroexpand '(ailh-kernel:define-plugin :bad (:bogus 1))))
  (signals invalid-plugin-descriptor
    (macroexpand '(ailh-kernel:define-plugin :bad
                    (:version "1.0.0") (:version "2.0.0"))))
  (signals invalid-plugin-descriptor
    (macroexpand '(ailh-kernel:define-plugin :bad
                    (:factory "F") (:implementation dsl-test-plugin)))))

(test descriptor-rejects-self-and-plugin-instance-rejects-self-dependency
  (signals invalid-plugin-descriptor
    (make-plugin-descriptor
     :id :self-required :system "s" :factory "f"
     :dependencies '(:required (:self-required))))
  (signals invalid-plugin-descriptor
    (make-plugin-descriptor
     :id :self-optional :system "s" :factory "f"
     :dependencies '(:optional (:self-optional))))
  (signals invalid-plugin-configuration
    (make-instance 'dsl-test-plugin
                   :id :self-instance
                   :version "1.0.0"
                   :required-dependencies '(:self-instance))))

(test discovery-rejects-duplicate-plugin-ids-without-storing-partial-definitions
  (m24-with-temp-dir (directory)
    (let ((first-dir (merge-pathnames "first/" directory))
          (second-dir (merge-pathnames "second/" directory)))
      (ensure-directories-exist first-dir)
      (ensure-directories-exist second-dir)
      (m24-write-file
       (merge-pathnames "plugin.sexp" first-dir)
       "(:id :dup-discovered :system \"s\" :factory \"f\" :version \"1.0.0\")")
      (m24-write-file
       (merge-pathnames "plugin.sexp" second-dir)
       "(:id :dup-discovered :system \"s\" :factory \"f\" :version \"1.0.0\")")
      (signals duplicate-plugin-descriptor
        (discover-plugin-descriptors directory))))
  (let* ((kernel (make-kernel))
         (manager (ailh-kernel:kernel-plugin-manager kernel))
         (one (make-plugin-descriptor
               :id :dup-list :system "s" :factory "f"))
         (two (make-plugin-descriptor
               :id :dup-list :system "s" :factory "f")))
    (signals duplicate-plugin-descriptor
      (ailh-kernel:plugin-manager-discover manager (list one two)))
    (is (null (ailh-kernel:plugin-manager-find manager :dup-list)))))
