(in-package #:ailh-tests)

(in-suite :ailh-llm-provider)

(test provider-base-class-validates-id
  (let ((provider (make-instance 'llm-provider :id :test)))
    (is (eq :test (provider-id provider))))
  (signals type-error (make-instance 'llm-provider :id nil)))

(test provider-registry-registration-and-lookup
  (let* ((alpha (make-fake-provider :id :alpha))
         (beta (make-fake-provider :id :beta))
         (registry (make-provider-registry :providers (list alpha))))
    (is (eq alpha (provider-registry-find registry :alpha)))
    (is (null (provider-registry-find registry :missing)))
    (is (equal '(:alpha) (provider-registry-ids registry)))
    (is (eq beta (provider-registry-register registry beta)))
    (is (equal '(:alpha :beta) (provider-registry-ids registry)))
    (is (equal (list alpha beta) (provider-registry-providers registry)))
    (handler-case
        (progn
          (provider-registry-register registry (make-fake-provider :id :alpha))
          (fail "Expected DUPLICATE-PROVIDER to be signaled."))
      (duplicate-provider (condition)
        (is (eq :alpha (duplicate-provider-id condition)))))
    (is (provider-registry-remove registry :alpha))
    (is (not (provider-registry-remove registry :alpha)))
    (is (equal '(:beta) (provider-registry-ids registry)))))

(test context-provider-resolution
  (let* ((context (make-context))
         (alpha (make-fake-provider :id :alpha))
         (registry (make-provider-registry :providers (list alpha))))
    (signals provider-registry-missing (context-provider-registry context))
    (signals provider-registry-missing (resolve-provider context :alpha))
    (is (eq registry (install-provider-registry context registry)))
    (is (eq registry (context-resolve-service context :provider-registry)))
    (is (eq alpha (resolve-provider context :alpha)))
    (handler-case
        (progn
          (resolve-provider context :missing)
          (fail "Expected UNKNOWN-PROVIDER to be signaled."))
      (unknown-provider (condition)
        (is (eq :missing (unknown-provider-id condition)))))))

(test fake-provider-completes-from-script
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses (list "first"
                             (list :content "second"
                                   :finish-reason :length
                                   :usage (list :prompt-tokens 3
                                                :completion-tokens 2)))))
         (request (make-test-request :model "m1"))
         (first (provider-complete provider request)))
    (is (typep first 'completion-response))
    (is (string= "first" (message-content (completion-response-message first))))
    (is (eq :stop (completion-response-finish-reason first)))
    (is (string= "m1" (completion-response-model first)))
    (is (null (completion-response-usage first)))
    (let ((second (provider-complete provider request)))
      (is (string= "second" (message-content (completion-response-message second))))
      (is (eq :length (completion-response-finish-reason second)))
      (is (= 5 (token-usage-total-tokens (completion-response-usage second)))))
    (let ((third (provider-complete provider request)))
      (is (string= "second" (message-content (completion-response-message third)))))
    (let ((calls (fake-provider-calls provider)))
      (is (= 3 (length calls)))
      (is (every (lambda (call)
                   (and (eq :complete (getf call :operation))
                        (eq request (getf call :request))))
                 calls)))
    (fake-provider-clear-calls provider)
    (is (null (fake-provider-calls provider)))))

(test fake-provider-returns-prebuilt-response
  (let* ((response (make-completion-response
                    :message (make-assistant-message "prebuilt")
                    :model "m"))
         (provider (make-fake-provider :responses (list response))))
    (is (eq response (provider-complete provider (make-test-request))))))

(test fake-provider-completion-errors
  (let* ((request (make-test-request))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :kind :rate-limit
                                   :message "slow"
                                   :retry-after 1.5)))))
    (handler-case
        (progn
          (provider-complete provider request)
          (fail "Expected PROVIDER-RATE-LIMIT-ERROR to be signaled."))
      (provider-rate-limit-error (condition)
        (is (eq :fake (provider-error-provider-id condition)))
        (is (string= "slow" (provider-error-message condition)))
        (is (= 1.5 (provider-rate-limit-error-retry-after condition)))
        (is (retryable-error-p condition)))))
  (let ((provider (make-fake-provider :id :fake
                                      :responses (list (list :status 503)))))
    (signals provider-transient-error
      (provider-complete provider (make-test-request))))
  (let* ((condition (make-provider-error :timeout :fake :message "timed"))
         (provider (make-fake-provider :id :fake
                                       :responses (list condition))))
    (handler-case
        (progn
          (provider-complete provider (make-test-request))
          (fail "Expected the scripted condition to be signaled."))
      (provider-timeout-error (signaled)
        (is (eq condition signaled)))))
  (signals provider-response-error
    (provider-complete (make-fake-provider :id :fake :responses (list 123))
                       (make-test-request)))
  (signals provider-response-error
    (provider-complete (make-fake-provider :id :fake) (make-test-request))))

(test fake-provider-streams-deltas-and-finish
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "Hel" "lo")
                        :finish-reason :stop
                        :usage (list :prompt-tokens 1
                                     :completion-tokens 2)))))
         (stream (provider-stream provider (make-test-request))))
    (is (typep stream 'llm-stream))
    (multiple-value-bind (text finish usage events)
        (collect-llm-stream stream)
      (is (string= "Hello" text))
      (is (eq :stop finish))
      (is (= 3 (token-usage-total-tokens usage)))
      (is (equal '(:stream-start :content-start :text-delta :text-delta
                   :content-end :usage-update :stream-end)
                 (mapcar #'stream-event-kind events)))
      (is (= 0 (text-delta-block-index (third events))))
      (is (= 0 (text-delta-block-index (fourth events)))))
    (is (null (llm-stream-next stream)))
    (let ((calls (fake-provider-calls provider)))
      (is (= 1 (length calls)))
      (is (eq :stream (getf (first calls) :operation))))))

(test fake-provider-streams-explicit-events-and-strings
  (let* ((provider
           (make-fake-provider
            :stream-responses
            (list "one"
                  (list :events (list (make-block-start 0 :text)
                                      (make-text-delta "explicit" :block-index 0)
                                      (make-block-end 0 :text)
                                      (make-stream-finish
                                       :finish-reason :length)))))))
    (multiple-value-bind (text finish)
        (collect-llm-stream (provider-stream provider (make-test-request)))
      (is (string= "one" text))
      (is (eq :stop finish)))
    (multiple-value-bind (text finish)
        (collect-llm-stream (provider-stream provider (make-test-request)))
      (is (string= "explicit" text))
      (is (eq :length finish)))))

(test fake-provider-stream-errors
  (let ((provider
          (make-fake-provider
           :id :fake
           :stream-responses (list (list :status 429 :retry-after 2)))))
    (handler-case
        (progn
          (provider-stream provider (make-test-request))
          (fail "Expected PROVIDER-RATE-LIMIT-ERROR to be signaled."))
      (provider-rate-limit-error (condition)
        (is (= 429 (provider-error-status-code condition)))
        (is (= 2 (provider-rate-limit-error-retry-after condition))))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "a" "b" "c")
                        :mid-error (list :kind :transient :message "boom")
                        :after 2))))
         (stream (provider-stream provider (make-test-request))))
    (is (typep (llm-stream-next stream) 'stream-start))
    (is (typep (llm-stream-next stream) 'block-start))
    (is (typep (llm-stream-next stream) 'text-delta))
    (handler-case
        (progn
          (llm-stream-next stream)
          (fail "Expected PROVIDER-TRANSIENT-ERROR to be signaled."))
      (provider-transient-error (condition)
        (is (string= "boom" (provider-error-message condition)))))
    (is (null (llm-stream-next stream))))
  (signals provider-response-error
    (provider-stream (make-fake-provider :stream-responses (list 123))
                     (make-test-request))))

(test fake-provider-returns-scripted-tool-calls
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "call-1"
                                               :name :echo
                                               :arguments (list :text "hi")))))))
         (response (provider-complete provider (make-test-request)))
         (calls (message-tool-calls (completion-response-message response))))
    (is (eq :tool-calls (completion-response-finish-reason response)))
    (is (string= "" (message-content (completion-response-message response))))
    (is (= 1 (length calls)))
    (is (string= "call-1" (tool-call-id (first calls))))
    (is (eq :echo (tool-call-name (first calls))))
    (is (equal '(:text "hi") (tool-call-arguments (first calls)))))
  (let* ((prebuilt (make-tool-call :id "call-2" :name :ping))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :content "calling"
                                   :finish-reason :stop
                                   :tool-calls (list prebuilt)))))
         (response (provider-complete provider (make-test-request))))
    (is (eq :stop (completion-response-finish-reason response)))
    (is (string= "calling" (message-content (completion-response-message response))))
    (is (eq prebuilt (first (message-tool-calls (completion-response-message response)))))))
