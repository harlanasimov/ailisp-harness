(in-package #:ailh-tests)

(in-suite :ailh-hello-plugin)

(test hello-plugin-defaults-and-config-validation
  (let ((plugin (make-hello-plugin)))
    (is (typep plugin 'hello-plugin))
    (is (eq :hello (plugin-id plugin)))
    (is (string= "Hello Plugin" (plugin-name plugin)))
    (is (string= "1.0.0" (plugin-version plugin)))
    (is (equal '(:greeting "Hello"
                 :recipient "AILisp Harness"
                 :punctuation "!")
               (plugin-config plugin)))
    (is (string= "Hello, AILisp Harness!" (hello-plugin-greeting plugin)))
    (is (string= "Hello, AILisp Harness!" (format-greeting "Hello" "AILisp Harness")))
    (is (string= "Hello!" (format-greeting "Hello" "")))
    (signals invalid-plugin-config-value
      (make-hello-plugin :greeting 42))))

(test hello-plugin-lifecycle-publishes-service-contribution-and-listener
  (let* ((kernel (make-kernel))
         (context (kernel-context kernel))
         (plugin (make-hello-plugin :greeting "Hi"
                                    :recipient "Ada"
                                    :punctuation "?")))
    (kernel-register-plugin kernel plugin)
    (is (eq :registered (plugin-status plugin)))
    (is (eq :degraded (plugin-health plugin context)))
    (kernel-start kernel)
    (is (kernel-running-p kernel))
    (is (eq :started (plugin-status plugin)))
    (let ((service (context-get context +greeting-service-key+)))
      (is (typep service 'greeting-service))
      (is (string= "Hi, Ada?" (greeting-message service)))
      (is (string= "Hi, Grace?" (greeting-message service "Grace"))))
    (let* ((registry (kernel-service-registry kernel))
           (definition (service-registry-find registry +greeting-service-id+))
           (service (context-get context +greeting-service-key+)))
      (is (not (null definition)))
      (is (string= +greeting-service-contract-version+
                   (service-definition-contract-version definition)))
      (is (eq service (service-registry-resolve registry +greeting-service-id+))))
    (multiple-value-bind (contribution found-p)
        (scope-find (kernel-plugin-scope kernel :hello) :hello :greeting)
      (is (not (null found-p)))
      (is (eq contribution (context-get context +greeting-service-key+))))
    (let ((event-context (kernel-dispatch-event
                          kernel +greet-event-type+
                          :data (list :recipient "Grace"))))
      (is (equal '("Hi, Grace?") (event-context-results event-context))))
    (let ((health (kernel-health-check kernel)))
      (is (getf health :ok))
      (is (eq :healthy
              (getf (first (getf health :plugins)) :health))))
    (kernel-stop kernel)
    (is (eq :stopped (plugin-status plugin)))
    (is (eq :degraded (plugin-health plugin context)))
    (is (not (context-has-p context +greeting-service-key+)))
    (is (null (service-registry-find (kernel-service-registry kernel)
                                     +greeting-service-id+)))
    (is (null (kernel-plugin-scope kernel :hello)))
    (is (= 0 (event-registry-listener-count (kernel-event-registry kernel))))))

(test hello-plugin-stop-and-restart-rebuilds-runtime-state
  (let* ((kernel (make-kernel))
         (context (kernel-context kernel))
         (plugin (make-hello-plugin :recipient "Restart")))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (let ((first-service (context-get context +greeting-service-key+)))
      (kernel-stop-plugin kernel :hello)
      (is (eq :stopped (plugin-status plugin)))
      (is (not (context-has-p context +greeting-service-key+)))
      (kernel-start-plugin kernel :hello)
      (is (eq :started (plugin-status plugin)))
      (let ((second-service (context-get context +greeting-service-key+)))
        (is (typep second-service 'greeting-service))
        (is (not (eq first-service second-service)))
        (is (string= "Hello, Restart!" (greeting-message second-service)))))
    (kernel-stop kernel)
    (is (not (context-has-p context +greeting-service-key+)))))
