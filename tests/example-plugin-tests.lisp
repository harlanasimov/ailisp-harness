(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.example-plugin)

(test example-plugin-publishes-service-while-started
  (let* ((kernel (make-kernel))
         (plugin (make-example-plugin :greeting "Hello, harness.")))
    (is (typep plugin '<example-plugin>))
    (is (eq :example (plugin-id plugin)))
    (is (string= "Hello, harness." (example-plugin-greeting plugin)))
    (is (equal '(:greeting "Hello, harness.") (plugin-config plugin)))
    (kernel-register-plugin kernel plugin)
    (is (eq :registered (plugin-status plugin)))
    (kernel-start kernel)
    (is (kernel-running-p kernel))
    (is (eq :started (plugin-status plugin)))
    (let ((service (context-get (kernel-context kernel)
                                +greeting-service-key+)))
      (is (typep service '<greeting-service>))
      (is (string= "Hello, harness." (greeting-message service))))
    (kernel-stop kernel)
    (is (eq :stopped (plugin-status plugin)))
    (is (not (context-has-p (kernel-context kernel)
                            +greeting-service-key+)))))

(test example-plugin-default-greeting
  (let ((plugin (make-example-plugin)))
    (is (eq :example (plugin-id plugin)))
    (is (string= "Hello from the example plugin."
                 (example-plugin-greeting plugin)))))
