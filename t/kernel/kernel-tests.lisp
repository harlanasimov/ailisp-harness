(in-package #:ailh-tests)

(in-suite :ailh-kernel)

(test registration-preserves-order-and-defaults
  (let* ((kernel (make-kernel))
         (alpha (make-recording-plugin :alpha))
         (beta (make-recording-plugin :beta)))
    (is (eq alpha (kernel-register-plugin kernel alpha)))
    (is (eq beta (kernel-register-plugin kernel beta)))
    (is (equal '(:alpha :beta) (mapcar #'plugin-id (kernel-plugins kernel))))
    (is (eq alpha (kernel-find-plugin kernel :alpha)))
    (is (null (kernel-find-plugin kernel :missing)))
    (is (eq :registered (plugin-state alpha)))
    (is (string= "ALPHA" (plugin-name alpha)))
    (is (string= "0.2.0" (plugin-version alpha)))
    (is (null (plugin-required-dependencies alpha)))))

(test duplicate-plugin-id-is-rejected
  (let ((kernel (make-kernel)))
    (kernel-register-plugin kernel (make-recording-plugin :alpha))
    (signals duplicate-plugin
      (kernel-register-plugin kernel (make-recording-plugin :alpha)))))

(test plugin-instance-cannot-be-registered-twice
  (let ((plugin (make-recording-plugin :alpha)))
    (kernel-register-plugin (make-kernel) plugin)
    (signals invalid-plugin-state-transition
      (kernel-register-plugin (make-kernel) plugin))))

(test kernel-start-and-stop-run-lifecycle-in-order
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (plugin (make-recording-plugin :alpha :events events)))
    (kernel-register-plugin kernel plugin)
    (is (eq kernel (kernel-start kernel)))
    (is (kernel-running-p kernel))
    (is (eq :running (kernel-state kernel)))
    (is (eq :activated (plugin-state plugin)))
    (is (eq kernel (kernel-stop kernel)))
    (is (not (kernel-running-p kernel)))
    (is (eq :stopped (kernel-state kernel)))
    (is (eq :stopped (plugin-state plugin)))
    (is (equal '((:alpha . :initialize) (:alpha . :start) (:alpha . :stop))
               (coerce events 'list)))))

(test kernel-passes-context-to-plugins
  (let* ((context (make-context :runtime-id "runtime-kernel"))
         (kernel (make-kernel :context context))
         (plugin (make-recording-plugin :alpha)))
    (is (eq context (kernel-context kernel)))
    (is (string= "runtime-kernel" (context-runtime-id context)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (eq :activated (plugin-state plugin)))
    (kernel-stop kernel)
    (is (eq :stopped (plugin-state plugin)))))

(test dependencies-start-first-and-stop-last
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (consumer (make-recording-plugin :consumer
                                          :required-dependencies '(:provider)
                                          :events events))
         (provider (make-recording-plugin :provider :events events)))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (kernel-start kernel)
    (is (equal '((:provider . :initialize)
                 (:provider . :start)
                 (:consumer . :initialize)
                 (:consumer . :start))
               (coerce events 'list)))
    (setf (fill-pointer events) 0)
    (kernel-stop kernel)
    (is (equal '((:consumer . :stop) (:provider . :stop))
               (coerce events 'list)))))

(test missing-dependencies-are-reported-together
  (let* ((kernel (make-kernel))
         (plugin (make-recording-plugin :consumer
                                        :required-dependencies '(:missing-a :missing-b))))
    (kernel-register-plugin kernel plugin)
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected PLUGIN-DEPENDENCY-ERROR to be signaled."))
      (plugin-dependency-error (condition)
        (is (equal '(:missing-a :missing-b)
                   (plugin-dependency-error-dependencies condition)))
        (is (eq :missing-a (plugin-dependency-error-dependency condition)))
        (is (eq :created (kernel-state kernel)))
        (is (eq :registered (plugin-state plugin)))))))

(test missing-optional-dependency-does-not-block-start
  (let* ((kernel (make-kernel))
         (plugin (make-recording-plugin :alpha
                                        :optional-dependencies '(:optional))))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (eq :activated (plugin-state plugin)))))

(test registered-optional-dependencies-start-first
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (consumer (make-recording-plugin :consumer
                                          :optional-dependencies '(:provider)
                                          :events events))
         (provider (make-recording-plugin :provider :events events)))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (kernel-start kernel)
    (is (equal '((:provider . :initialize)
                 (:provider . :start)
                 (:consumer . :initialize)
                 (:consumer . :start))
               (coerce events 'list)))))

(test version-requirements-are-enforced
  (let* ((kernel (make-kernel))
         (provider (make-recording-plugin :provider :version "1.2.0"))
         (consumer (make-recording-plugin
                    :consumer
                    :required-dependencies '(:provider)
                    :dependency-requirements
                    '((:id :provider :min-version "1.0.0" :max-version "1.9.0")))))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (kernel-start kernel)
    (is (eq :activated (plugin-state consumer))))

  (let* ((kernel (make-kernel))
         (provider (make-recording-plugin :provider :version "0.9.0"))
         (consumer (make-recording-plugin
                    :consumer
                    :required-dependencies '(:provider)
                    :dependency-requirements
                    '((:id :provider :min-version "1.0.0")))))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected PLUGIN-VERSION-MISMATCH to be signaled."))
      (plugin-version-mismatch (condition)
        (is (eq :provider (plugin-version-mismatch-dependency condition)))
        (is (string= "0.9.0" (plugin-version-mismatch-actual-version condition)))
        (is (string= "1.0.0" (plugin-version-mismatch-min-version condition)))
        (is (null (plugin-version-mismatch-max-version condition)))
        (is (eq :created (kernel-state kernel))))))

  (let* ((kernel (make-kernel))
         (provider (make-recording-plugin :provider :version "2.0.0"))
         (consumer (make-recording-plugin
                    :consumer
                    :required-dependencies '(:provider)
                    :dependency-requirements
                    '((:id :provider :max-version "1.9.0")))))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected PLUGIN-VERSION-MISMATCH to be signaled."))
      (plugin-version-mismatch (condition)
        (is (string= "2.0.0" (plugin-version-mismatch-actual-version condition)))
        (is (null (plugin-version-mismatch-min-version condition)))
        (is (string= "1.9.0" (plugin-version-mismatch-max-version condition))))))

  (let* ((kernel (make-kernel))
         (consumer (make-recording-plugin
                    :consumer
                    :optional-dependencies '(:optional)
                    :dependency-requirements
                    '((:id :optional :min-version "9.0.0")))))
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (is (eq :activated (plugin-state consumer)))))

(test dependency-cycle-is-rejected
  (let ((kernel (make-kernel)))
    (kernel-register-plugin kernel
                            (make-recording-plugin :alpha :required-dependencies '(:beta)))
    (kernel-register-plugin kernel
                            (make-recording-plugin :beta :required-dependencies '(:alpha)))
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected PLUGIN-DEPENDENCY-CYCLE to be signaled."))
      (plugin-dependency-cycle (condition)
        (is (same-elements-p '(:alpha :beta)
                             (plugin-dependency-cycle-plugin-ids condition)))
        (is (eq :created (kernel-state kernel)))))))

(test failed-start-rolls-back-earlier-plugins
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (alpha (make-recording-plugin :alpha
                                       :events events))
         (beta (make-recording-plugin :beta
                                      :events events
                                      :fail-on :start))
         (gamma (make-recording-plugin :gamma :events events)))
    (kernel-register-plugin kernel alpha)
    (kernel-register-plugin kernel beta)
    (kernel-register-plugin kernel gamma)
    (signals error (kernel-start kernel))
    (is (eq :stopped (kernel-state kernel)))
    (is (eq :stopped (plugin-state alpha)))
    (is (eq :failed (plugin-state beta)))
    (is (eq :registered (plugin-state gamma)))
    (is (null (kernel-plugin-scope kernel :alpha)))
    (is (equal '((:alpha . :initialize)
                 (:alpha . :start)
                 (:beta . :initialize)
                 (:beta . :start)
                 (:alpha . :stop))
               (coerce events 'list)))))

(test stop-failure-stops-remaining-plugins-and-signals
  (let* ((kernel (make-kernel))
         (events (make-event-log))
         (alpha (make-recording-plugin :alpha :events events))
         (beta (make-recording-plugin :beta :events events :fail-on :stop)))
    (kernel-register-plugin kernel alpha)
    (kernel-register-plugin kernel beta)
    (kernel-start kernel)
    (setf (fill-pointer events) 0)
    (handler-case
        (progn
          (kernel-stop kernel)
          (fail "Expected KERNEL-STOP-ERROR to be signaled."))
      (kernel-stop-error (condition)
        (is (= 1 (length (kernel-stop-error-errors condition))))
        (is (eq :stopped (kernel-state kernel)))
        (is (eq :stopped (plugin-state alpha)))
        (is (eq :activated (plugin-state beta)))
        (is (equal '((:beta . :stop) (:alpha . :stop))
                   (coerce events 'list)))))))

(test kernel-state-guards
  (let* ((kernel (make-kernel))
         (plugin (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (signals invalid-kernel-state (kernel-start kernel))
    (kernel-stop kernel)
    (signals invalid-kernel-state (kernel-stop kernel))
    (signals invalid-kernel-state (kernel-start kernel))))

(test kernel-stop-before-start
  (let ((kernel (make-kernel)))
    (is (eq kernel (kernel-stop kernel)))
    (is (eq :stopped (kernel-state kernel)))))

(test error-policy-macros-and-restarts
  (is (eq :ok (with-cleanup-errors-ignored :ok)))
  (is (null (with-cleanup-errors-ignored (error "cleanup failed"))))
  (is (eq :ok (with-cleanup-errors-ignored
                (when (find-restart :ignore-cleanup-error) :ok))))
  (is (eq :fallback (with-best-effort-value (:fallback)
                      (error "probe failed"))))
  (is (eq :value (with-best-effort-value (:fallback) :value)))
  (let ((restart-seen nil))
    (is (eq :fallback
            (with-best-effort-value (:fallback)
              (handler-bind ((error
                              (lambda (condition)
                                (declare (ignore condition))
                                (setf restart-seen
                                      (not (null (find-restart :use-best-effort-value)))))))
                (error "probe failed")))))
    (is-true restart-seen)))
