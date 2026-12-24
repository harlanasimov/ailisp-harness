(in-package #:ailh-tests)

(in-suite :ailh-kernel)

(defun %service-injection-write-manifest (content)
  (let ((path (merge-pathnames
               (format nil "ailisp-harness-service-injection-~A.sexp" (gensym))
               (uiop:temporary-directory))))
    (with-open-file (stream path
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (write-string content stream))
    path))

(defun %service-injection-load-manifest (content)
  (let ((path (%service-injection-write-manifest content)))
    (unwind-protect
         (load-plugin-descriptor path)
      (when (probe-file path)
        (delete-file path)))))

(defun %service-injection-signals-manifest (content reason-fragment)
  (handler-case
      (progn
        (%service-injection-load-manifest content)
        (fail "Expected INVALID-PLUGIN-DESCRIPTOR for ~S." content))
    (invalid-plugin-descriptor (condition)
      (is (search reason-fragment
                  (invalid-plugin-descriptor-reason condition))))))

(test plugin-service-injections-normalize-and-preserve-depends-on
  (let* ((plugin (make-recording-plugin
                  :injector
                  :depends-on '(:provider)
                  :required-service-injections
                  '(:prompt-registry
                    (:id :security-manager :contract-version "1.2"))
                  :optional-service-injections
                  '((:id :diagnostics)))))
    (is (equal '((:id :prompt-registry :contract-version "1.0")
                 (:id :security-manager :contract-version "1.2"))
               (plugin-required-service-injections plugin)))
    (is (equal '((:id :diagnostics :contract-version "1.0"))
               (plugin-optional-service-injections plugin)))
    (is (equal '(:provider) (plugin-depends-on plugin)))
    (let ((plain (make-recording-plugin :plain)))
      (is (null (plugin-required-service-injections plain)))
      (is (null (plugin-optional-service-injections plain))))))

(test plugin-service-injections-reject-duplicates-and-conflicts
  (flet ((bad-required (value reason)
           (handler-case
               (progn
                 (make-recording-plugin
                  :invalid :required-service-injections value)
                 (fail "Expected INVALID-PLUGIN-CONFIGURATION for ~S." value))
             (invalid-plugin-configuration (condition)
               (is (search reason
                           (invalid-plugin-configuration-reason condition)))))))
    (bad-required '(:prompt-registry :prompt-registry)
                  "Duplicate service injection")
    (bad-required '((:id :prompt-registry :contract-version "1.0")
                    (:id :prompt-registry :contract-version "2.0"))
                  "Duplicate service injection")
    (bad-required '((:id :prompt-registry :id :other))
                  "Duplicate key")
    (bad-required '((:id :prompt-registry :bogus t))
                  "Unknown key")
    (bad-required '((:id "not-a-symbol"))
                  ":ID must be a non-nil symbol")
    (bad-required '((:id :prompt-registry :contract-version "1.x"))
                  "dotted numeric string")
    (bad-required 42
                  "must be a list"))
  (handler-case
      (progn
        (make-recording-plugin
         :conflict
         :required-service-injections '(:prompt-registry)
         :optional-service-injections '(:prompt-registry))
        (fail "Expected required/optional conflict."))
    (invalid-plugin-configuration (condition)
      (is (search "both required and optional"
                  (invalid-plugin-configuration-reason condition)))))
  (handler-case
      (progn
        (make-instance 'recording-plugin
                       :id :self-provider
                       :service-contracts '((:id :self/service :version "1.0"))
                       :required-service-injections '(:self/service))
        (fail "Expected self-provided service injection conflict."))
    (invalid-plugin-configuration (condition)
      (is (search "cannot also be injected"
                  (invalid-plugin-configuration-reason condition))))))

(test plugin-service-injections-introspection-and-resolution
  (let* ((plugin (make-recording-plugin
                  :injector
                  :required-service-injections
                  '((:id :security-manager :contract-version "1.0"))
                  :optional-service-injections '(:diagnostics)))
         (info (make-plugin-info plugin))
         (kernel (make-kernel))
         (plan (kernel-resolve-plugin kernel plugin)))
    (is (equal (plugin-required-service-injections plugin)
               (plugin-info-required-service-injections info)))
    (is (equal (plugin-optional-service-injections plugin)
               (plugin-info-optional-service-injections info)))
    (is (equal (plugin-required-service-injections plugin)
               (getf plan :required-service-injections)))
    (is (equal (plugin-optional-service-injections plugin)
               (getf plan :optional-service-injections)))
    (let ((text (with-output-to-string (stream)
                  (describe-plugin plugin stream))))
      (is (search "SECURITY-MANAGER" (string-upcase text)))
      (is (search "DIAGNOSTICS" (string-upcase text))))))

(test plugin-descriptor-manifest-service-injections-and-backward-compatibility
  (let ((descriptor
          (%service-injection-load-manifest
           "(:id :injector :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :version \"1.0.0\" :manifest-version 1 :depends-on (:core) :required-service-injections (:prompt-registry (:id :security-manager :contract-version \"1.5\")) :optional-service-injections ((:id :diagnostics)) :service-contracts ((:id :demo/service :version \"1.0\")))")))
    (is (equal '((:id :prompt-registry :contract-version "1.0")
                 (:id :security-manager :contract-version "1.5"))
               (plugin-descriptor-required-service-injections descriptor)))
    (is (equal '((:id :diagnostics :contract-version "1.0"))
               (plugin-descriptor-optional-service-injections descriptor)))
    (is (equal '(:core) (plugin-descriptor-depends-on descriptor)))
    (let ((compatibility (plugin-descriptor-compatibility-report descriptor)))
      (is (getf compatibility :ok))
      (is (equal (plugin-descriptor-required-service-injections descriptor)
                 (getf compatibility :required-service-injections)))
      (is (equal (plugin-descriptor-optional-service-injections descriptor)
                 (getf compatibility :optional-service-injections)))))
  ;; Existing manifests without service injections remain loadable and keep
  ;; depends-on behavior unchanged.
  (let ((legacy
          (%service-injection-load-manifest
           "(:id :legacy :system \"ailh-plugin-hello\" :factory \"AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN\" :manifest-version 1 :depends-on (:core))")))
    (is (null (plugin-descriptor-required-service-injections legacy)))
    (is (null (plugin-descriptor-optional-service-injections legacy)))
    (is (equal '(:core) (plugin-descriptor-depends-on legacy)))))

(test plugin-descriptor-service-injections-validation
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :required-service-injections (:a :a))"
   "Duplicate service injection")
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :required-service-injections (:a) :optional-service-injections (:a))"
   "both required and optional")
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :service-contracts ((:id :own :version \"1.0\")) :required-service-injections (:own))"
   "cannot also be injected")
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :required-service-injections ((:id :a :contract-version \"bad\")))"
   "dotted numeric string")
  (%service-injection-signals-manifest
   "(:id :x :system \"s\" :factory \"f\" :required-service-injections ((:id :a :unknown t)))"
   "Unknown key")
  (signals invalid-plugin-descriptor
    (make-plugin-descriptor
     :id :x :system "s" :factory "f"
     :required-service-injections '(:svc)
     :optional-service-injections '(:svc))))

(test management-plugin-install-system-preserves-service-injections
  (m24-with-temp-dir (directory)
    (let* ((store (make-plugin-store :directory directory))
           (descriptor
             (plugin-install-system
              store
              :id :svc-plugin
              :system "ailh-plugin-hello"
              :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
              :description "Service injection test"
              :required-service-injections
              '((:id :prompt-registry :contract-version "1.0"))
              :optional-service-injections '(:diagnostics))))
      (is (eq :svc-plugin (plugin-descriptor-id descriptor)))
      (is (equal '((:id :prompt-registry :contract-version "1.0"))
                 (plugin-descriptor-required-service-injections descriptor)))
      (is (equal '((:id :diagnostics :contract-version "1.0"))
                 (plugin-descriptor-optional-service-injections descriptor))))))
