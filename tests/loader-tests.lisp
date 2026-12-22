(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.loader)

(defun plugins-directory ()
  (asdf:system-relative-pathname "lisp-harness-tests" "plugins/"))

(defun call-with-temp-descriptor-file (content function)
  (let ((path (merge-pathnames
               (format nil "lisp-harness-test-~A.sexp" (gensym))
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

(defun example-catalog ()
  (make-plugin-catalog
   :descriptors (discover-plugin-descriptors (plugins-directory))))

(test load-example-descriptor-from-manifest
  (let* ((manifest (merge-pathnames "example/plugin.sexp" (plugins-directory)))
         (descriptor (load-plugin-descriptor manifest)))
    (is (eq :example (plugin-descriptor-id descriptor)))
    (is (string= "lisp-harness-plugin-example"
                 (plugin-descriptor-system descriptor)))
    (is (string= "LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN"
                 (plugin-descriptor-factory descriptor)))
    (is (search "Example plugin" (plugin-descriptor-description descriptor)))
    (is (not (null (plugin-descriptor-source descriptor))))))

(test discover-plugin-descriptors-finds-example
  (is (equal '(:example)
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

(test catalog-loads-example-plugin-without-starting
  (let* ((catalog (example-catalog))
         (kernel (make-kernel))
         (plugin (catalog-load-plugin catalog :example :kernel kernel)))
    (is (typep plugin '<example-plugin>))
    (is (eq :example (plugin-id plugin)))
    (is (eq :registered (plugin-status plugin)))
    (is (eq :created (kernel-state kernel)))
    (is (eq plugin (kernel-find-plugin kernel :example)))
    (is (string= "Hello from the example plugin."
                 (example-plugin-greeting plugin)))))

(test catalog-load-plugin-forwards-initargs
  (let* ((catalog (example-catalog))
         (plugin (catalog-load-plugin catalog :example
                                      :initargs (list :greeting "Hi"))))
    (is (string= "Hi" (example-plugin-greeting plugin)))
    (is (eq :new (plugin-status plugin)))))

(test catalog-load-plugin-registers-in-running-kernel-without-starting
  (let* ((catalog (example-catalog))
         (kernel (make-kernel)))
    (kernel-register-plugin kernel (make-recording-plugin :seed))
    (kernel-start kernel)
    (let ((plugin (catalog-load-plugin catalog :example :kernel kernel)))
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
                      :system "lisp-harness-definitely-missing-system"
                      :factory "CL:IDENTITY"))
         (catalog (make-plugin-catalog :descriptors (list descriptor))))
    (handler-case
        (progn
          (catalog-load-plugin-system catalog :missing)
          (fail "Expected PLUGIN-LOAD-ERROR to be signaled."))
      (plugin-load-error (condition)
        (is (eq :missing (plugin-load-error-plugin-id condition)))
        (is (string= "lisp-harness-definitely-missing-system"
                     (plugin-load-error-system condition)))
        (is (typep (plugin-load-error-cause condition) 'error))))))

(test catalog-load-validates-factory-and-instance
  (let* ((system "lisp-harness-plugin-example")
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
                              (make-example-plugin :id :example)))
                  (make-plugin-descriptor
                   :id :not-fbound
                   :system system
                   :factory 'lisp-harness.tests::missing-factory)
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
        (is (eq :example (plugin-id (plugin-error-plugin condition))))))
    (signals invalid-plugin-descriptor
      (catalog-load-plugin catalog :not-fbound))
    (signals invalid-plugin-descriptor
      (catalog-load-plugin catalog :bad-string))))
