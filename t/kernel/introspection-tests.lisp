(in-package #:ailh-tests)

(in-suite :ailh-introspection)

(test plugin-info-snapshots-metadata
  (let* ((plugin (make-hello-plugin :greeting "Hi"))
         (info (make-plugin-info plugin)))
    (is (eq :hello (plugin-info-id info)))
    (is (string= "Hello Plugin" (plugin-info-name info)))
    (is (string= "1.0.0" (plugin-info-version info)))
    (is (eq :discovered (plugin-info-status info)))
    (is (equal '(:greeting "Hi" :recipient "AILisp Harness" :punctuation "!")
               (plugin-info-config info)))
    (is (eq 'hello-plugin (plugin-info-class-name info)))
    (is (null (plugin-info-dependencies info)))
    (is (null (plugin-info-optional-dependencies info)))
    (is (null (plugin-info-version-requirements info)))))

(test plugin-info-is-detached
  (let* ((plugin (make-recording-plugin :alpha))
         (info (make-plugin-info plugin)))
    (is (eq :discovered (plugin-info-status info)))
    (kernel-register-plugin (make-kernel) plugin)
    (is (eq :registered (plugin-state plugin)))
    (is (eq :discovered (plugin-info-status info)))))

(test plugin-info-includes-dependency-metadata
  (let* ((plugin
           (make-recording-plugin
            :consumer
            :required-dependencies '(:provider)
            :optional-dependencies '(:optional)
            :dependency-requirements '((:id :provider :min-version "1.0.0"))))
         (info (make-plugin-info plugin)))
    (is (equal '(:provider) (plugin-info-dependencies info)))
    (is (equal '(:optional) (plugin-info-optional-dependencies info)))
    (is (equal '((:id :provider :min-version "1.0.0"))
               (plugin-info-version-requirements info)))))

(test kernel-snapshot-captures-state-plugins-and-context-metadata
  (let* ((context (make-context :runtime-id "runtime-snapshot"
                                :execution-id "exec-snapshot"
                                :trace-id "trace-snapshot"))
         (kernel (make-kernel :context context))
         (provider (make-recording-plugin :provider))
         (consumer (make-recording-plugin :consumer :required-dependencies '(:provider))))
    (kernel-register-plugin kernel consumer)
    (kernel-register-plugin kernel provider)
    (let ((created (make-kernel-snapshot kernel)))
      (is (eq :created (kernel-snapshot-state created)))
      (let ((metadata (kernel-snapshot-context-metadata created)))
        (is (string= "runtime-snapshot" (getf metadata :runtime-id)))
        (is (string= "exec-snapshot" (getf metadata :execution-id)))
        (is (string= "trace-snapshot" (getf metadata :trace-id)))
        (is (stringp (getf metadata :id))))
      (is (equal '(:consumer :provider)
                 (mapcar #'plugin-info-id
                         (kernel-snapshot-plugins created))))
      (is (null (kernel-snapshot-start-order created)))
      (kernel-start kernel)
      (is (eq :created (kernel-snapshot-state created)))
      (let ((running (make-kernel-snapshot kernel)))
        (is (eq :running (kernel-snapshot-state running)))
        (is (equal '(:provider :consumer)
                   (kernel-snapshot-start-order running)))
        (is (equal '(:activated :activated)
                   (mapcar #'plugin-info-status
                           (kernel-snapshot-plugins running))))))))

(test describe-functions-produce-readable-output
  (let* ((kernel (make-kernel))
         (plugin (make-hello-plugin :greeting "Hi"))
         (sink (make-broadcast-stream)))
    (kernel-register-plugin kernel plugin)
    (let ((plugin-text (with-output-to-string (stream)
                         (describe-plugin plugin stream))))
      (is (search ":HELLO" (string-upcase plugin-text)))
      (is (search "REGISTERED" (string-upcase plugin-text))))
    (let ((kernel-text (with-output-to-string (stream)
                         (describe-kernel kernel stream))))
      (is (search ":CREATED" (string-upcase kernel-text)))
      (is (search ":HELLO" (string-upcase kernel-text))))
    (is (eq plugin (describe-plugin plugin sink)))
    (is (eq kernel (describe-kernel kernel sink)))))

(defclass r4-failing-observer ()
  ()
  (:documentation "Observer that always fails for K9 introspection tests."))

(defmethod observe-lifecycle-event ((observer r4-failing-observer) event)
  (declare (ignore observer event))
  (error "r4 observer boom"))

(test r4-kernel-snapshot-captures-active-work
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((kernel (make-kernel))
               (fiber-started nil)
               (handler-started nil)
               (effect nil)
               (worker-result nil)
               (worker nil)
               (worker-joined nil)
               (event-started nil)
               (event-gate nil)
               (event-context nil)
               (fiber
                 (make-fiber
                  :name "r4-snapshot-fiber"
                  :supervisor (kernel-fiber-supervisor kernel)
                  :context (kernel-context kernel)
                  :function
                  (lambda ()
                    (setf fiber-started t)
                    (loop while (not (fiber-cancelled-p (current-fiber)))
                          do (sleep 0.005))
                    :done))))
          (unwind-protect
               (progn
                 (fiber-start fiber)
                 (loop repeat 200 until fiber-started do (sleep 0.005))
                 (is-true fiber-started)
                 (effect-pipeline-register-handler
                  (kernel-effect-pipeline kernel)
                  (make-effect-handler
                   :r4/snapshot
                   (lambda (effect context)
                     (declare (ignore effect context))
                     (setf handler-started t)
                     (let ((token (current-effect-cancellation-token)))
                       (loop while (not (cancellation-token-cancelled-p token))
                             do (sleep 0.005)))
                     :stopped)
                   :id :r4/snapshot-handler))
                 (setf effect (make-effect :r4/snapshot
                                           :context (kernel-context kernel)))
                 (setf worker
                       (spawn-thread
                        (lambda ()
                          (setf worker-result
                                (submit-effect
                                 (kernel-effect-pipeline kernel)
                                 effect)))))
                 (loop repeat 200
                       until (and handler-started
                                  (= 1 (effect-pipeline-active-effect-count
                                        (kernel-effect-pipeline kernel))))
                       do (sleep 0.005))
                 (is-true handler-started)
                 (event-bus-register
                  (kernel-event-bus kernel)
                  :demo/pending
                  (lambda (context)
                    (declare (ignore context))
                    (setf event-started t)
                    (loop while (not event-gate) do (sleep 0.005))
                    :event-done))
                 (setf event-context
                       (dispatch-event
                        (kernel-event-bus kernel)
                        (make-runtime-event :demo/pending)
                        :mode :async
                        :kernel kernel))
                 (loop repeat 200 until event-started do (sleep 0.005))
                 (is-true event-started)
                 (let ((snapshot (make-kernel-snapshot kernel)))
                   (is (>= (length (kernel-snapshot-active-fibers snapshot)) 2))
                   (let ((summary
                           (find "r4-snapshot-fiber"
                                 (kernel-snapshot-active-fibers snapshot)
                                 :key (lambda (entry) (getf entry :name))
                                 :test #'string=)))
                     (is-true summary)
                     (is (eq :running (getf summary :status))))
                   (let ((active (kernel-snapshot-active-effects snapshot)))
                     (is (= 1 (length active)))
                     (is (eq :r4/snapshot (getf (first active) :effect-type)))
                     (is (eq :r4/snapshot-handler
                             (getf (first active) :handler-id))))
                   (let ((pending (kernel-snapshot-pending-events snapshot)))
                     (is (= 1 (length pending)))
                     (is (eq :demo/pending (getf (first pending) :event-type)))
                     (is (eq :async (getf (first pending) :mode)))
                     (is (>= (getf (first pending) :pending-tasks) 1)))
                   (is (eq (length (kernel-snapshot-active-fibers snapshot))
                           (getf (kernel-snapshot-supervisor snapshot)
                                 :active-fiber-count)))
                   (is (stringp (getf (kernel-snapshot-supervisor snapshot)
                                      :id))))
                 (let ((text (with-output-to-string (stream)
                               (describe-kernel kernel stream))))
                   (is (search "ACTIVE FIBERS:" (string-upcase text)))
                   (is (search "ACTIVE EFFECTS:" (string-upcase text)))
                   (is (search "PENDING EVENTS:" (string-upcase text))))
                 (setf event-gate t)
                 (is (eq event-context
                         (event-context-wait event-context :timeout 2)))
                 (is (null (kernel-snapshot-pending-events
                            (make-kernel-snapshot kernel))))
                 (is (= 1 (effect-pipeline-cancel
                           (kernel-effect-pipeline kernel)
                           :effect-id (effect-id effect)
                           :reason "r4 test cleanup")))
                 (join-thread worker)
                 (setf worker-joined t)
                 (is (eq :cancelled (effect-result-status worker-result)))
                 (is (null (kernel-snapshot-active-effects
                            (make-kernel-snapshot kernel))))
                 (fiber-cancel fiber)
                 (fiber-join fiber :timeout 2 :signal-errors nil)
                 (is (fiber-completed-p fiber)))
            (setf event-gate t)
            (when event-context
              (ignore-errors (event-context-wait event-context :timeout 2)))
            (when effect
              (ignore-errors
                (effect-pipeline-cancel
                 (kernel-effect-pipeline kernel)
                 :effect-id (effect-id effect)
                 :reason "r4 unwind cleanup")))
            (when (and worker (not worker-joined))
              (ignore-errors (join-thread worker)))
            (ignore-errors (fiber-cancel fiber))
            (ignore-errors (fiber-join fiber :timeout 2 :signal-errors nil))))))))

(test r4-kernel-bounded-history-cleanup-failures-and-clears
  (signals invalid-kernel-configuration
    (make-kernel :history-limit 0))
  (let* ((kernel (make-kernel
                  :history-limit 2
                  :observers (list (make-instance 'r4-failing-observer))))
         (plugin (make-recording-plugin :alpha)))
    (is (= 2 (kernel-history-limit kernel)))
    (kernel-register-plugin kernel plugin)
    (kernel-start kernel)
    (is (= 2 (length (kernel-observer-errors kernel))))
    (scope-register-cleanup
     (kernel-plugin-scope kernel :alpha)
     (lambda () (error "r4 cleanup boom")))
    (kernel-stop kernel)
    (is (= 2 (length (kernel-observer-errors kernel))))
    (let ((failures (kernel-cleanup-failures kernel)))
      (is (= 1 (length failures)))
      (is (eq :alpha (getf (first failures) :plugin-id)))
      (is (typep (getf (first failures) :condition) 'simple-error)))
    (let ((snapshot (make-kernel-snapshot kernel)))
      (is (= 1 (length (kernel-snapshot-cleanup-failures snapshot))))
      (is (= 2 (length (kernel-snapshot-observer-errors snapshot)))))
    (is (eq kernel (kernel-clear-observer-errors kernel)))
    (is (null (kernel-observer-errors kernel)))
    (is (eq kernel (kernel-clear-cleanup-failures kernel)))
    (is (null (kernel-cleanup-failures kernel)))
    (is (eq kernel (kernel-clear-transactions kernel)))
    (is (eq kernel (kernel-clear-history kernel))))
  (let* ((supervisor (make-fiber-supervisor :id :r4-supervisor
                                            :failure-limit 2))
         (fiber (make-fiber :name "r4-supervisor-failure"
                            :supervisor supervisor
                            :function (lambda () nil)))
         (first-condition (make-condition 'simple-error
                                         :format-control "failure 1"))
         (second-condition (make-condition 'simple-error
                                          :format-control "failure 2"))
         (third-condition (make-condition 'simple-error
                                         :format-control "failure 3")))
    (is (= 2 (fiber-supervisor-failure-limit supervisor)))
    (fiber-supervisor-report-failure supervisor fiber first-condition)
    (fiber-supervisor-report-failure supervisor fiber second-condition)
    (fiber-supervisor-report-failure supervisor fiber third-condition)
    (is (equal (list second-condition third-condition)
               (mapcar (lambda (report) (getf report :condition))
                       (fiber-supervisor-failures supervisor))))
    (is (eq supervisor (fiber-supervisor-clear-failures supervisor)))
    (is (null (fiber-supervisor-failures supervisor)))))
