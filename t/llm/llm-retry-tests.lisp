(in-package #:ailh-tests)

(in-suite :ailh-llm-retry)

(test retry-policy-defaults-validation-and-delay
  (let ((policy (make-retry-policy)))
    (is (= 3 (retry-policy-max-attempts policy)))
    (is (approx= 0.1 (retry-policy-base-delay policy)))
    (is (approx= 5.0 (retry-policy-max-delay policy)))
    (is (approx= 2.0 (retry-policy-multiplier policy)))
    (is (approx= 0.1 (retry-policy-delay policy 1)))
    (is (approx= 0.2 (retry-policy-delay policy 2)))
    (is (approx= 0.4 (retry-policy-delay policy 3))))
  (let ((policy (make-retry-policy :max-attempts 5
                                   :base-delay 1.0
                                   :max-delay 3.0
                                   :multiplier 2.0)))
    (is (approx= 1.0 (retry-policy-delay policy 1)))
    (is (approx= 2.0 (retry-policy-delay policy 2)))
    (is (approx= 3.0 (retry-policy-delay policy 3)))
    (is (approx= 3.0 (retry-policy-delay policy 4))))
  (signals invalid-retry-policy (make-retry-policy :max-attempts 0))
  (signals invalid-retry-policy (make-retry-policy :base-delay -1))
  (signals invalid-retry-policy (make-retry-policy :max-delay -1))
  (signals invalid-retry-policy (make-retry-policy :multiplier 0.5))
  (signals invalid-retry-policy (retry-policy-delay (make-retry-policy) 0)))

(test retryable-error-classification
  (is (retryable-error-p (make-provider-error :timeout :p)))
  (is (retryable-error-p (make-provider-error :rate-limit :p)))
  (is (retryable-error-p (make-provider-error :transient :p)))
  (is (not (retryable-error-p (make-provider-error :authentication :p))))
  (is (not (retryable-error-p (make-provider-error :invalid-request :p))))
  (is (not (retryable-error-p (make-provider-error :response :p))))
  (is (not (retryable-error-p (make-provider-error :unexpected :p))))
  (is (not (retryable-error-p (make-provider-error :generic :p))))
  (is (not (retryable-error-p (make-condition 'simple-error)))))

(test provider-status-mapping
  (flet ((check (status class &key retry-after)
           (let ((condition (map-provider-status :p status :retry-after retry-after)))
             (is (typep condition class))
             (is (eq :p (provider-error-provider-id condition)))
             (is (= status (provider-error-status-code condition)))
             condition)))
    (check 408 'provider-timeout-error)
    (check 504 'provider-timeout-error)
    (let ((condition (check 429 'provider-rate-limit-error :retry-after 2.5)))
      (is (= 2.5 (provider-rate-limit-error-retry-after condition))))
    (check 500 'provider-transient-error)
    (check 503 'provider-transient-error)
    (check 599 'provider-transient-error)
    (check 401 'provider-authentication-error)
    (check 403 'provider-authentication-error)
    (check 400 'provider-invalid-request-error)
    (check 404 'provider-invalid-request-error)
    (check 422 'provider-invalid-request-error)
    (check 302 'provider-error)
    (let* ((cause (make-condition 'simple-error))
           (condition (map-provider-status :p 503 :message "custom" :cause cause)))
      (is (string= "custom" (provider-error-message condition)))
      (is (eq cause (provider-error-cause condition))))))

(test make-provider-error-kinds
  (loop for (kind class) in '((:timeout provider-timeout-error)
                              (:rate-limit provider-rate-limit-error)
                              (:transient provider-transient-error)
                              (:authentication provider-authentication-error)
                              (:invalid-request provider-invalid-request-error)
                              (:response provider-response-error)
                              (:unexpected provider-unexpected-error)
                              (:custom provider-error))
        for condition = (make-provider-error kind :p :message "detail" :status-code 500)
        do (is (typep condition class))
           (is (eq :p (provider-error-provider-id condition)))
           (is (string= "detail" (provider-error-message condition)))
           (is (= 500 (provider-error-status-code condition))))

  (let ((condition (make-provider-error :rate-limit :p :retry-after 3)))
    (is (= 3 (provider-rate-limit-error-retry-after condition)))))

(test call-with-retry-retries-retryable-errors-with-backoff
  (let* ((attempts 0)
         (retries '())
         (sleeps (make-sleep-log))
         (policy (make-retry-policy :max-attempts 3
                                    :base-delay 0.25
                                    :max-delay 5.0
                                    :multiplier 2.0))
         (result (call-with-retry
                  :p
                  (lambda ()
                    (incf attempts)
                    (if (< attempts 3)
                        (error (make-provider-error :transient :p :message "again"))
                        :ok))
                  :policy policy
                  :sleep-function (lambda (delay)
                                    (log-sleep sleeps delay))
                  :on-retry (lambda (condition attempt delay)
                              (push (list condition attempt delay) retries)))))
    (is (eq :ok result))
    (is (= 3 attempts))
    (is (equal '(0.25 0.5) (coerce sleeps 'list)))
    (let ((recorded (nreverse retries)))
      (is (= 2 (length recorded)))
      (is (every (lambda (entry)
                   (typep (first entry) 'provider-transient-error))
                 recorded))
      (is (equal '(1 2) (mapcar #'second recorded)))
      (is (equal '(0.25 0.5) (mapcar #'third recorded))))))

(test call-with-retry-stops-on-non-retryable-error
  (let ((attempts 0)
        (sleeps (make-sleep-log)))
    (handler-case
        (progn
          (call-with-retry
           :p
           (lambda ()
             (incf attempts)
             (error (make-provider-error :authentication :p :message "denied")))
           :policy (make-retry-policy :max-attempts 3 :base-delay 0.5)
           :sleep-function (lambda (delay) (log-sleep sleeps delay)))
          (fail "Expected PROVIDER-AUTHENTICATION-ERROR to be signaled."))
      (provider-authentication-error (condition)
        (is (eq :p (provider-error-provider-id condition)))))
    (is (= 1 attempts))
    (is (null (coerce sleeps 'list)))))

(test call-with-retry-signals-after-exhausting-attempts
  (let ((attempts 0)
        (sleeps (make-sleep-log)))
    (handler-case
        (progn
          (call-with-retry
           :p
           (lambda ()
             (incf attempts)
             (error (make-provider-error :transient :p :message "still down")))
           :policy (make-retry-policy :max-attempts 2 :base-delay 0.25)
           :sleep-function (lambda (delay) (log-sleep sleeps delay)))
          (fail "Expected PROVIDER-TRANSIENT-ERROR to be signaled."))
      (provider-transient-error (condition)
        (is (string= "still down" (provider-error-message condition)))))
    (is (= 2 attempts))
    (is (equal '(0.25) (coerce sleeps 'list)))))

(test call-with-retry-honors-rate-limit-retry-after
  (let ((attempts 0)
        (sleeps (make-sleep-log)))
    (is (eq :ok
            (call-with-retry
             :p
             (lambda ()
               (incf attempts)
               (if (= attempts 1)
                   (error (make-provider-error :rate-limit :p :retry-after 1.5))
                   :ok))
             :policy (make-retry-policy :max-attempts 2 :base-delay 0.25)
             :sleep-function (lambda (delay) (log-sleep sleeps delay)))))
    (is (= 2 attempts))
    (is (equal '(1.5) (coerce sleeps 'list)))))

(test call-with-retry-maps-unexpected-errors-and-validates-options
  (let ((attempts 0)
        (sleeps (make-sleep-log)))
    (handler-case
        (progn
          (call-with-retry
           :p
           (lambda ()
             (incf attempts)
             (error "boom"))
           :sleep-function (lambda (delay) (log-sleep sleeps delay)))
          (fail "Expected PROVIDER-UNEXPECTED-ERROR to be signaled."))
      (provider-unexpected-error (condition)
        (is (eq :p (provider-error-provider-id condition)))
        (is (typep (provider-error-cause condition) 'simple-error))
        (is (stringp (provider-error-message condition)))))
    (is (= 1 attempts))
    (is (null (coerce sleeps 'list))))
  (signals type-error (call-with-retry nil (lambda () :ok)))
  (signals type-error (call-with-retry :p (lambda () :ok) :timeout 0))
  (signals type-error (call-with-retry :p (lambda () :ok) :policy :not-a-policy)))

(test call-with-retry-enforces-timeout
  (let ((attempts 0))
    (handler-case
        (progn
          (call-with-retry
           :p
           (lambda ()
             (incf attempts)
             (sleep 0.5)
             :late)
           :policy (make-retry-policy :max-attempts 1)
           :timeout 0.05)
          (fail "Expected PROVIDER-TIMEOUT-ERROR to be signaled."))
      (provider-timeout-error (condition)
        (is (eq :p (provider-error-provider-id condition)))
        (is (search "timed out"
                    (string-downcase (provider-error-message condition))))))
    (is (= 1 attempts))))

(test complete-with-context-retries-and-logs-diagnostics
  (let* ((context (make-context))
         (provider (make-fake-provider
                    :id :fake
                    :responses (list (list :kind :transient :message "again")
                                     "ok")))
         (registry (make-provider-registry :providers (list provider)))
         (diagnostics (make-recording-diagnostics))
         (sleeps (make-sleep-log)))
    (install-provider-registry context registry)
    (install-default-model-gateway context)
    (setf (context-diagnostics-sink context) diagnostics)
    (let ((response
            (complete-with-context
             context :fake (make-test-request)
             :retry-policy (make-retry-policy :max-attempts 2 :base-delay 0.5)
             :sleep-function (lambda (delay) (log-sleep sleeps delay)))))
      (is (string= "ok" (message-content (completion-response-message response)))))
    (is (= 2 (length (fake-provider-calls provider))))
    (is (equal '(0.5) (coerce sleeps 'list)))
    (let ((entries (recording-diagnostics-entries diagnostics)))
      (is (some (lambda (entry)
                  (and (eq :warn (getf entry :level))
                       (search "RETRYING"
                               (string-upcase (getf entry :message)))))
                entries)))))

(test complete-with-context-validation-and-errors
  (let* ((context (make-context))
         (provider (make-fake-provider
                    :id :fake
                    :responses (list (list :kind :authentication :message "bad key"))))
         (sleeps (make-sleep-log)))
    (install-provider-registry context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (handler-case
        (progn
          (complete-with-context
           context :fake (make-test-request)
           :retry-policy (make-retry-policy :max-attempts 3 :base-delay 0.5)
           :sleep-function (lambda (delay) (log-sleep sleeps delay)))
          (fail "Expected PROVIDER-AUTHENTICATION-ERROR to be signaled."))
      (provider-authentication-error (condition)
        (is (string= "bad key" (provider-error-message condition)))))
    (is (= 1 (length (fake-provider-calls provider))))
    (is (null (coerce sleeps 'list))))
  (signals model-gateway-missing
    (complete-with-context (make-context) :missing (make-test-request)))
  (let ((context (make-context)))
    (install-default-model-gateway context)
    (signals provider-registry-missing
      (complete-with-context context :missing (make-test-request))))
  (let ((context (make-context)))
    (install-provider-registry context (make-provider-registry))
    (install-default-model-gateway context)
    (signals unknown-provider
      (complete-with-context context :missing (make-test-request))))
  (let* ((context (make-context))
         (provider (make-instance 'bad-complete-provider :id :bad)))
    (install-provider-registry context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (signals provider-response-error
      (complete-with-context context :bad (make-test-request)))))

(test complete-with-context-enforces-timeout
  (let* ((context (make-context))
         (provider (make-fake-provider
                    :id :fake
                    :responses (list (list :delay 0.5 :content "late")))))
    (install-provider-registry context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (handler-case
        (progn
          (complete-with-context
           context :fake (make-test-request)
           :retry-policy (make-retry-policy :max-attempts 1)
           :timeout 0.05)
          (fail "Expected PROVIDER-TIMEOUT-ERROR to be signaled."))
      (provider-timeout-error (condition)
        (is (eq :fake (provider-error-provider-id condition)))))
    (is (= 1 (length (fake-provider-calls provider))))))

(test stream-with-context-retries-setup-errors
  (let* ((context (make-context))
         (provider (make-fake-provider
                    :id :fake
                    :stream-responses (list (list :status 503)
                                            (list :deltas (list "ok")
                                                  :finish-reason :stop))))
         (sleeps (make-sleep-log)))
    (install-provider-registry context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (let ((stream (stream-with-context
                   context :fake (make-test-request)
                   :retry-policy (make-retry-policy :max-attempts 2 :base-delay 0.5)
                   :sleep-function (lambda (delay) (log-sleep sleeps delay)))))
      (multiple-value-bind (text finish) (collect-llm-stream stream)
        (is (string= "ok" text))
        (is (eq :stop finish))))
    (is (= 2 (length (fake-provider-calls provider))))
    (is (equal '(0.5) (coerce sleeps 'list)))))

(test stream-with-context-does-not-retry-mid-stream-errors
  (let* ((context (make-context))
         (provider (make-fake-provider
                    :id :fake
                    :stream-responses
                    (list (list :deltas (list "a" "b")
                                :mid-error (list :kind :transient :message "mid")
                                :after 1))))
         (sleeps (make-sleep-log)))
    (install-provider-registry context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (let ((stream (stream-with-context
                   context :fake (make-test-request)
                   :retry-policy (make-retry-policy :max-attempts 3 :base-delay 0.5)
                   :sleep-function (lambda (delay) (log-sleep sleeps delay)))))
      (is (typep (llm-stream-next stream) 'stream-start))
      (is (typep (llm-stream-next stream) 'block-start))
      (handler-case
          (progn
            (llm-stream-next stream)
            (fail "Expected PROVIDER-TRANSIENT-ERROR to be signaled."))
        (provider-transient-error (condition)
          (is (string= "mid" (provider-error-message condition)))))
      (is (= 1 (length (fake-provider-calls provider))))
      (is (null (coerce sleeps 'list))))))

(test stream-with-context-enforces-timeout-and-validates-result
  (let* ((context (make-context))
         (provider (make-fake-provider
                    :id :fake
                    :stream-responses (list (list :deltas (list "late")
                                                  :chunk-delay 0.5)))))
    (install-provider-registry context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (let ((stream (stream-with-context
                   context :fake (make-test-request)
                   :retry-policy (make-retry-policy :max-attempts 1)
                   :timeout 0.05)))
      (is (typep (llm-stream-next stream) 'stream-start))
      (handler-case
          (progn
            (llm-stream-next stream)
            (fail "Expected PROVIDER-TIMEOUT-ERROR to be signaled."))
        (provider-timeout-error (condition)
          (is (eq :fake (provider-error-provider-id condition)))))))
  (let* ((context (make-context))
         (provider (make-instance 'bad-stream-provider :id :bad)))
    (install-provider-registry context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (signals provider-response-error
      (stream-with-context context :bad (make-test-request)))))

(test k11-model-request-bridges-kernel-context-and-managed-fiber
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((kernel (make-kernel))
               (context (make-context :parent (kernel-context kernel)
                                      :trace-id "k11-trace"
                                      :correlation-id "k11-corr"))
               (request-context (make-model-request-context
                                 :kernel-context context
                                 :stream-p t)))
          (is (eq context (request-context-kernel-context request-context)))
          (is (eq (context-cancellation-token context)
                  (request-context-cancellation-token request-context)))
          (is (string= "k11-trace" (request-context-trace-id request-context)))
          (is (string= "k11-corr" (request-context-correlation-id request-context)))
          (let ((captured-fiber nil)
                (captured-context nil))
            (multiple-value-bind (one two)
                (call-with-model-request-fiber
                 request-context
                 (lambda ()
                   (setf captured-fiber (current-fiber)
                         captured-context (current-context))
                   (values :one :two)))
              (is (eq :one one))
              (is (eq :two two))
              (is (typep captured-fiber 'fiber))
              (is (fiber-completed-p captured-fiber))
              (is (eq kernel (context-kernel captured-context))))))))))
