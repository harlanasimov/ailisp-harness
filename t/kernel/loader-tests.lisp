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
    (is (string= "0.3.1" (plugin-descriptor-runtime-min-version descriptor)))
    (is (= 1 (plugin-descriptor-manifest-version descriptor)))
    (is (equal '((:id :hello/greeting :version "1.0"))
               (plugin-descriptor-service-contracts descriptor)))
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
    (bad "(:id :x :system \"s\" :factory \"f\" :id :y)")))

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
    (is (eq :registered (plugin-status plugin)))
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
    (is (eq :new (plugin-status plugin)))))

(test catalog-load-plugin-registers-in-running-kernel-without-starting
  (let* ((catalog (hello-catalog))
         (kernel (make-kernel)))
    (kernel-register-plugin kernel (make-recording-plugin :seed))
    (kernel-start kernel)
    (let ((plugin (catalog-load-plugin catalog :hello :kernel kernel)))
      (is (eq :registered (plugin-status plugin)))
      (is (kernel-running-p kernel))
      (is (not (context-has-p (kernel-context kernel)
                              +greeting-service-key+))))))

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
            :runtime-min-version "0.3.1"))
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
