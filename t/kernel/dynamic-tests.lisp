(in-package #:ailh-tests)

(in-suite :ailh-dynamic)

(test register-during-running-does-not-auto-start
  (let* ((kernel (make-kernel))
         (alpha (make-recording-plugin :alpha))
         (beta (make-recording-plugin :beta)))
    (kernel-register-plugin kernel alpha)
    (kernel-start kernel)
    (is (eq beta (kernel-register-plugin kernel beta)))
    (is (kernel-running-p kernel))
    (is (eq :registered (plugin-state beta)))
    (is (equal '(:alpha) (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (is (eq beta (kernel-start-plugin kernel :beta)))
    (is (eq :activated (plugin-state beta)))
    (is (equal '(:alpha :beta)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))))

(test start-plugin-requires-dependencies-started
  (let* ((kernel (make-kernel))
         (provider (make-recording-plugin :provider))
         (consumer (make-recording-plugin :consumer :required-dependencies '(:provider))))
    (kernel-register-plugin kernel (make-recording-plugin :seed))
    (kernel-start kernel)
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (handler-case
        (progn
          (kernel-start-plugin kernel :consumer)
          (fail "Expected PLUGIN-DEPENDENCY-NOT-STARTED to be signaled."))
      (plugin-dependency-not-started (condition)
        (is (equal '(:provider)
                   (plugin-dependency-not-started-dependencies condition)))
        (is (eq :registered (plugin-state consumer)))))
    (kernel-start-plugin kernel :provider)
    (is (eq consumer (kernel-start-plugin kernel :consumer)))
    (is (eq :activated (plugin-state consumer)))))

(test start-plugin-rejects-missing-dependency
  (let* ((kernel (make-kernel))
         (consumer (make-recording-plugin :consumer :required-dependencies '(:missing))))
    (kernel-register-plugin kernel (make-recording-plugin :seed))
    (kernel-start kernel)
    (kernel-register-plugin kernel consumer)
    (handler-case
        (progn
          (kernel-start-plugin kernel :consumer)
          (fail "Expected PLUGIN-DEPENDENCY-ERROR to be signaled."))
      (plugin-dependency-error (condition)
        (is (equal '(:missing)
                   (plugin-dependency-error-dependencies condition)))
        (is (eq :registered (plugin-state consumer)))))))

(test stop-plugin-rejects-active-dependents
  (let* ((kernel (make-kernel))
         (provider (make-recording-plugin :provider))
         (consumer (make-recording-plugin :consumer :required-dependencies '(:provider))))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (handler-case
        (progn
          (kernel-stop-plugin kernel :provider)
          (fail "Expected PLUGIN-HAS-DEPENDENTS to be signaled."))
      (plugin-has-dependents (condition)
        (is (equal '(:consumer)
                   (plugin-has-dependents-dependent-ids condition)))
        (is (eq :activated (plugin-state provider)))))
    (is (eq consumer (kernel-stop-plugin kernel :consumer)))
    (is (eq provider (kernel-stop-plugin kernel :provider)))
    (is (eq :stopped (plugin-state provider)))
    (is (null (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (is (eq provider (kernel-start-plugin kernel :provider)))
    (is (eq :activated (plugin-state provider)))))

(test dynamic-operations-validate-state-and-status
  (let* ((kernel (make-kernel))
         (alpha (make-recording-plugin :alpha))
         (beta (make-recording-plugin :beta)))
    (signals invalid-kernel-state (kernel-start-plugin kernel :alpha))
    (signals invalid-kernel-state (kernel-stop-plugin kernel :alpha))
    (kernel-register-plugin kernel alpha)
    (signals invalid-kernel-state (kernel-start-plugin kernel :alpha))
    (kernel-start kernel)
    (kernel-register-plugin kernel beta)
    (signals invalid-plugin-state-transition (kernel-stop-plugin kernel :beta))
    (signals unknown-plugin (kernel-start-plugin kernel :missing))
    (signals unknown-plugin (kernel-stop-plugin kernel :missing))
    (signals unknown-plugin (kernel-unload-plugin kernel :missing))
    (kernel-stop kernel)
    (signals invalid-kernel-state (kernel-start-plugin kernel :alpha))
    (signals invalid-kernel-state (kernel-unload-plugin kernel :alpha))))

(test unload-registered-plugin-marks-unregistered
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (plugin (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel plugin)
    (is (eq plugin (kernel-unload-plugin kernel :alpha)))
    (is (eq :unloaded (plugin-state plugin)))
    (is (null (kernel-find-plugin kernel :alpha)))
    (is (equal '(:registered :stopped :unloaded)
               (mapcar #'lifecycle-event-type
                       (recording-observer-events observer))))
    (signals invalid-plugin-state-transition
      (kernel-register-plugin (make-kernel) plugin))))

(test unload-started-plugin-stops-then-removes
  (let* ((kernel (make-kernel))
         (plugin (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (eq plugin (kernel-unload-plugin kernel :alpha)))
    (is (eq :unloaded (plugin-state plugin)))
    (is (kernel-running-p kernel))
    (is (null (kernel-plugin-scope kernel :alpha)))
    (is (null (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (is (null (kernel-plugins kernel)))))

(test unload-rejects-required-dependents
  (let* ((kernel (make-kernel))
         (provider (make-recording-plugin :provider))
         (consumer (make-recording-plugin :consumer :required-dependencies '(:provider))))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (kernel-start kernel)
    (handler-case
        (progn
          (kernel-unload-plugin kernel :provider)
          (fail "Expected PLUGIN-HAS-DEPENDENTS to be signaled."))
      (plugin-has-dependents (condition)
        (is (equal '(:consumer)
                   (plugin-has-dependents-dependent-ids condition)))
        (is (eq :activated (plugin-state provider)))))
    (kernel-unload-plugin kernel :consumer)
    (kernel-unload-plugin kernel :provider)
    (is (null (kernel-plugins kernel)))))

(test optional-dependents-do-not-block-unload
  (let* ((kernel (make-kernel))
         (provider (make-recording-plugin :provider))
         (consumer (make-recording-plugin :consumer
                                          :optional-dependencies '(:provider))))
    (kernel-register-plugin kernel provider)
    (kernel-register-plugin kernel consumer)
    (kernel-unload-plugin kernel :provider)
    (is (null (kernel-find-plugin kernel :provider)))
    (is (eq :registered (plugin-state consumer)))))

(test unload-keeps-plugin-when-stop-fails
  (let* ((kernel (make-kernel))
         (plugin (make-recording-plugin :alpha :fail-on :stop)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (signals error (kernel-unload-plugin kernel :alpha))
    (is (eq plugin (kernel-find-plugin kernel :alpha)))
    (is (eq :activated (plugin-state plugin)))))

(test replace-registered-plugin-in-created-kernel
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (old (make-recording-plugin :alpha))
         (new (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel old)
    (is (eq new (kernel-replace-plugin kernel :alpha new)))
    (is (eq :unloaded (plugin-state old)))
    (is (eq :registered (plugin-state new)))
    (is (eq new (kernel-find-plugin kernel :alpha)))
    (is (eq :created (kernel-state kernel)))
    (is (equal '(:registered :stopped :unloaded :registered :replaced)
               (mapcar #'lifecycle-event-type
                       (recording-observer-events observer))))
    (let ((replaced (find :replaced (recording-observer-events observer)
                          :key #'lifecycle-event-type)))
      (is (not (null replaced)))
      (is (eq new (lifecycle-event-plugin replaced)))
      (is (eq :alpha (getf (lifecycle-event-data replaced) :from-plugin)))
      (is (stringp (getf (lifecycle-event-data replaced) :from-version)))
      (is (stringp (getf (lifecycle-event-data replaced) :to-version))))))

(test replace-active-plugin-in-running-kernel-restarts-new-instance
  (let* ((observer (make-recording-observer))
         (kernel (make-kernel :observers (list observer)))
         (old (make-recording-plugin :alpha))
         (new (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel old)
    (kernel-start kernel)
    (is (eq new (kernel-replace-plugin kernel :alpha new)))
    (is (eq :unloaded (plugin-state old)))
    (is (eq :activated (plugin-state new)))
    (is (kernel-running-p kernel))
    (is (eq new (kernel-find-plugin kernel :alpha)))
    (is (equal '(:alpha)
               (kernel-snapshot-start-order (make-kernel-snapshot kernel))))
    (is (eq :activated (plugin-state (kernel-find-plugin kernel :alpha))))
    (is (equal '(:registered :resolved :initialized :activated
                 :deactivating :stopped
                 :registered :resolved :initialized :activated :unloaded
                 :replaced)
               (mapcar #'lifecycle-event-type
                       (recording-observer-events observer))))))

(test replace-registered-plugin-in-running-kernel-keeps-new-inactive
  (let* ((kernel (make-kernel))
         (old (make-recording-plugin :alpha))
         (new (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel (make-recording-plugin :seed))
    (kernel-start kernel)
    (kernel-register-plugin kernel old)
    (kernel-replace-plugin kernel :alpha new)
    (is (eq :unloaded (plugin-state old)))
    (is (eq :registered (plugin-state new)))
    (is (not (member :alpha
                     (kernel-snapshot-start-order (make-kernel-snapshot kernel)))))))

(test replace-validates-new-plugin
  (let* ((kernel (make-kernel))
         (old (make-recording-plugin :alpha))
         (wrong-id (make-recording-plugin :beta))
         (used (make-recording-plugin :alpha)))
    (kernel-register-plugin kernel old)
    (kernel-register-plugin (make-kernel) used)
    (signals plugin-id-mismatch
      (kernel-replace-plugin kernel :alpha wrong-id))
    (signals invalid-plugin-state-transition
      (kernel-replace-plugin kernel :alpha used))
    (signals unknown-plugin
      (kernel-replace-plugin kernel :missing (make-recording-plugin :missing)))
    (is (eq old (kernel-find-plugin kernel :alpha)))
    (is (eq :registered (plugin-state old)))))

(test replace-rejects-dependents
  (let* ((kernel (make-kernel))
         (old (make-recording-plugin :provider))
         (consumer (make-recording-plugin :consumer :required-dependencies '(:provider))))
    (kernel-register-plugin kernel old)
    (kernel-register-plugin kernel consumer)
    (signals plugin-has-dependents
      (kernel-replace-plugin kernel :provider (make-recording-plugin :provider)))
    (is (eq old (kernel-find-plugin kernel :provider)))))

(test replace-start-failure-rolls-back-to-old-plugin
  (let* ((context (make-context))
         (events (make-event-log))
         (kernel (make-kernel :context context))
         (old (make-recording-plugin :alpha
                                     :events events))
         (new (make-recording-plugin :alpha
                                     :fail-on :start)))
    (kernel-register-plugin kernel old)
    (kernel-start kernel)
    (is (eq :activated (plugin-state old)))
    (handler-case
        (progn
          (kernel-replace-plugin kernel :alpha new)
          (fail "Expected PLUGIN-REPLACE-ERROR to be signaled."))
      (plugin-replace-error (condition)
        (is (eq :replace (plugin-transaction-error-operation condition)))
        (is (eq :alpha (plugin-transaction-error-plugin-id condition)))
        (is (typep (plugin-transaction-error-cause condition) 'error))
        (is (null (plugin-transaction-error-rollback-errors condition)))))
    (is (kernel-running-p kernel))
    (is (eq :activated (plugin-state old)))
    (is (eq :failed (plugin-state new)))
    (is (eq old (kernel-find-plugin kernel :alpha)))
    (is (not (member new (kernel-plugins kernel) :test #'eq)))
    (is (equal '(:initialize :start :stop :initialize :start)
               (loop for entry across events
                     when (eq :alpha (car entry)) collect (cdr entry))))
    (let ((transaction (car (last (kernel-transactions kernel)))))
      (is (eq :replace (plugin-transaction-operation transaction)))
      (is (eq :rolled-back (plugin-transaction-status transaction)))
      (is (eq :alpha (plugin-transaction-plugin-id transaction)))
      (is (typep (plugin-transaction-condition transaction) 'error)))))
