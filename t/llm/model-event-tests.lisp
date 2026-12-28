(in-package #:ailh-tests)

(in-suite :ailh-llm-events)

(defun model-event-test-listen (context)
  (let* ((kernel (context-kernel context))
         (entries (list nil)))
    (dolist (type (ailh-llm:model-lifecycle-event-types))
      (ailh-kernel:kernel-listen-event
       kernel type
       (lambda (event-context)
         (let ((event (ailh-kernel:event-context-event event-context)))
           (push (list :type (ailh-kernel:runtime-event-type event)
                       :event event
                       :payload (ailh-kernel:runtime-event-data event))
                 (car entries))))))
    (lambda () (nreverse (copy-list (car entries))))))

(defun model-event-test-context (&key provider pricing)
  (let ((context (make-effect-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context :pricing pricing)
    context))

(defun model-event-test-request (&key (request-id "req-model-events")
                                      (run-id "run-model-events")
                                      metadata)
  (make-model-request
   :request-id request-id
   :model "test-model"
   :messages (list (make-user-message "hello"))
   :metadata (append (list :run-id run-id
                           :agent-id "agent-model-events"
                           :correlation-id "corr-model-events"
                           :trace-id "trace-model-events"
                           :session-id "session-model-events")
                     metadata)))

(test model-request-events-order-accounting-and-redaction
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content "done"
                        :finish-reason :stop
                        :usage (list :prompt-tokens 10
                                     :completion-tokens 5
                                     :total-tokens 15)))))
         (pricing (make-model-pricing :input-per-million 1000.0
                                      :output-per-million 2000.0))
         (context (model-event-test-context :provider provider :pricing pricing))
         (gateway (context-model-gateway context))
         (events-fn (model-event-test-listen context)))
    (gateway-complete
     gateway
     (model-event-test-request
      :metadata (list :note "Authorization: Bearer sk-secret-123"
                      :api-key "super-secret"
                      :visible "ok"))
     :provider-id :fake)
    (let* ((events (funcall events-fn))
           (types (mapcar (lambda (entry) (getf entry :type)) events))
           (started (getf (getf (first events) :payload) :status))
           (started-payload (getf (first events) :payload))
           (completed (first (last events)))
           (completed-payload (getf completed :payload))
           (completed-event (getf completed :event))
           (metadata (getf completed-payload :metadata))
           (cost (getf completed-payload :cost))
           (entries (mapcar (lambda (entry)
                              (list (getf entry :type) (getf entry :payload)))
                            events)))
      (is (equal '(:model/request-started :model/request-completed) types))
      (is (eq :started started))
      (is (eq :complete (getf started-payload :operation)))
      (is (string= "req-model-events" (getf started-payload :request-id)))
      (is (eq :fake (getf started-payload :provider-id)))
      (is (string= "test-model" (getf started-payload :model)))
      (is (eq :completed (getf completed-payload :status)))
      (is (= 10 (getf (getf completed-payload :usage) :prompt-tokens)))
      (is (= 5 (getf (getf completed-payload :usage) :completion-tokens)))
      (is (= 15 (getf (getf completed-payload :usage) :total-tokens)))
      (is (eq :provider (getf completed-payload :usage-source)))
      (is (getf cost :available-p))
      (is (string= "USD" (getf cost :currency)))
      (is (< (abs (- 0.02 (getf cost :total-cost))) 1e-9))
      (is (string= "trace-model-events" (getf completed-payload :trace-id)))
      (is (string= "corr-model-events" (getf completed-payload :correlation-id)))
      (is (string= "run-model-events" (getf completed-payload :run-id)))
      (is (string= "agent-model-events" (getf completed-payload :agent-id)))
      (is (string= "session-model-events" (getf completed-payload :session-id)))
      (is (getf completed-payload :redaction-applied-p))
      (is (string= "corr-model-events"
                   (ailh-kernel:runtime-event-correlation-id completed-event)))
      (is (not (search "sk-secret-123" (format nil "~S" metadata))))
      (is (not (search "super-secret" (format nil "~S" metadata))))
      (is (search "[REDACTED]" (format nil "~S" metadata)))
      (is (string= "ok" (getf metadata :visible)))
      (let* ((summary
               (ailh-observability:aggregate-model-event-usage-cost
                entries :run-id "run-model-events"))
             (usage (getf summary :usage))
             (aggregate (getf summary :cost)))
        (is (= 2 (getf summary :event-count)))
        (is (= 1 (getf summary :terminal-event-count)))
        (is (= 1 (getf summary :completed-count)))
        (is (= 10 (getf usage :prompt-tokens)))
        (is (= 5 (getf usage :completion-tokens)))
        (is (= 15 (getf usage :total-tokens)))
        (is (equal '((:provider . 1)) (getf summary :usage-source-counts)))
        (is (= 2 (length (getf summary :cost-records))))
        (is (= 2 (getf aggregate :record-count)))
        (is (< (abs (- 0.02 (cdr (assoc "USD"
                                        (getf aggregate :amount-by-currency)
                                        :test #'string=))))
               1e-9))
        (is (equal '((:model-input . 1) (:model-output . 1))
                   (getf aggregate :count-by-type)))))))

(test model-request-failed-event-redacts-errors
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :kind :authentication
                        :message "bad key Authorization: Bearer sk-fail-secret"))))
         (context (model-event-test-context :provider provider))
         (gateway (context-model-gateway context))
         (events-fn (model-event-test-listen context)))
    (handler-case
        (progn
          (gateway-complete gateway
                            (model-event-test-request
                             :request-id "req-model-failed")
                            :provider-id :fake)
          (fail "Expected provider authentication error."))
      (provider-authentication-error () nil))
    (let* ((events (funcall events-fn))
           (types (mapcar (lambda (entry) (getf entry :type)) events))
           (failed-payload (getf (first (last events)) :payload)))
      (is (equal '(:model/request-started :model/request-failed) types))
      (is (eq :failed (getf failed-payload :status)))
      (is (eq :authentication (getf failed-payload :error-category)))
      (is (eq :authentication (getf failed-payload :error-code)))
      (is (search "[REDACTED]" (getf failed-payload :error)))
      (is (not (search "sk-fail-secret" (format nil "~S" (getf failed-payload :error)))))
      (is (getf failed-payload :redaction-applied-p)))))

(test model-stream-events-order-accounting-and-cancellation
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas '("hel" "lo")
                        :usage (list :prompt-tokens 4
                                     :completion-tokens 2
                                     :total-tokens 6)
                        :finish-reason :stop)
                  (list :deltas '("a" "b")
                        :cancel-after 1))))
         (pricing (make-model-pricing :input-per-million 1000.0
                                      :output-per-million 2000.0))
         (context (model-event-test-context :provider provider :pricing pricing))
         (gateway (context-model-gateway context))
         (events-fn (model-event-test-listen context)))
    (multiple-value-bind (stream request-context)
        (gateway-stream gateway
                        (model-event-test-request
                         :request-id "req-model-stream"
                         :metadata (list :note "token=secret-stream-token"))
                        :provider-id :fake)
      (declare (ignore request-context))
      (is (equal '(:model/request-started :model/stream-started)
                 (mapcar (lambda (entry) (getf entry :type))
                         (funcall events-fn))))
      (multiple-value-bind (text finish-reason usage)
          (collect-llm-stream stream)
        (declare (ignore finish-reason usage))
        (is (string= "hello" text)))
      (let* ((events (funcall events-fn))
             (types (mapcar (lambda (entry) (getf entry :type)) events))
             (payload (getf (first (last events)) :payload)))
        (is (equal '(:model/request-started :model/stream-started
                     :model/stream-completed)
                   types))
        (is (eq :completed (getf payload :status)))
        (is (eq :stream (getf payload :operation)))
        (is (= 4 (getf (getf payload :usage) :prompt-tokens)))
        (is (= 2 (getf (getf payload :usage) :completion-tokens)))
        (is (= 6 (getf (getf payload :usage) :total-tokens)))
        (is (getf (getf payload :cost) :available-p))
        (is (not (null (getf payload :stream-metrics))))
        (is (search "[REDACTED]"
                    (format nil "~S" (getf payload :metadata))))
        (is (not (search "secret-stream-token"
                         (format nil "~S" (getf payload :metadata)))))))
    (multiple-value-bind (stream request-context)
        (gateway-stream gateway
                        (model-event-test-request
                         :request-id "req-model-stream-cancel")
                        :provider-id :fake)
      (declare (ignore request-context))
      (handler-case
          (progn
            (loop while (llm-stream-next stream))
            (fail "Expected stream cancellation."))
        (llm-stream-cancelled () nil))
      (let* ((events (funcall events-fn))
             (cancelled (first (last events)))
             (payload (getf cancelled :payload)))
        (let ((all-events (funcall events-fn)))
          (is (equal '(:model/request-started :model/stream-started
                       :model/stream-cancelled)
                     (mapcar (lambda (entry) (getf entry :type))
                             (last all-events 3)))))
        (is (eq :model/stream-cancelled (getf cancelled :type)))
        (is (eq :cancelled (getf payload :status)))
        (is (eq :cancelled (getf payload :error-category)))))))

(test model-event-descriptors-and-aggregation-are-deterministic
  (let ((registry (ailh-event-catalog:current-event-catalog)))
    (dolist (type (ailh-llm:model-lifecycle-event-types))
      (let ((descriptor (ailh-event-catalog:find-event-descriptor registry type)))
        (is (typep descriptor 'ailh-event-catalog:event-descriptor))
        (when descriptor
          (is (eq :emit (ailh-event-catalog:event-descriptor-dispatch-mode
                         descriptor)))
          (is (not (null (ailh-event-catalog:event-descriptor-payload-schema
                          descriptor))))
          (is (eq :runtime-event
                  (getf (ailh-event-catalog:event-descriptor-metadata descriptor)
                        :category)))))))
  (let* ((entries
           (list
            (list :model/request-started
                  (list :request-id "req-agg-1" :run-id "run-agg"
                        :operation :complete :status :started))
            (list :model/request-completed
                  (list :request-id "req-agg-1" :run-id "run-agg"
                        :operation :complete :status :completed
                        :provider-id :fake :model "m"
                        :usage (list :prompt-tokens 10 :completion-tokens 5
                                     :total-tokens 15)
                        :usage-source :provider
                        :cost (list :available-p t :source :estimated
                                    :currency "USD"
                                    :input-cost 0.01 :output-cost 0.01
                                    :total-cost 0.02)))
            (list :model/request-started
                  (list :request-id "req-agg-2" :run-id "run-agg"
                        :operation :complete :status :started))
            (list :model/request-completed
                  (list :request-id "req-agg-2" :run-id "run-agg"
                        :operation :complete :status :completed
                        :provider-id :fake :model "m"
                        :usage (list :prompt-tokens 20 :completion-tokens 10
                                     :total-tokens 30)
                        :usage-source :provider
                        :cost (list :available-p t :source :estimated
                                    :currency "USD"
                                    :input-cost 0.02 :output-cost 0.02
                                    :total-cost 0.04)))
            (list :model/request-completed
                  (list :request-id "req-other" :run-id "run-other"
                        :operation :complete :status :completed
                        :usage (list :prompt-tokens 100 :completion-tokens 50
                                     :total-tokens 150)
                        :usage-source :estimated)))))
    (let ((summary (ailh-observability:aggregate-model-event-usage-cost
                    entries :run-id "run-agg")))
      (is (= 4 (getf summary :event-count)))
      (is (= 2 (getf summary :terminal-event-count)))
      (is (= 2 (getf summary :completed-count)))
      (is (= 30 (getf (getf summary :usage) :prompt-tokens)))
      (is (= 15 (getf (getf summary :usage) :completion-tokens)))
      (is (= 45 (getf (getf summary :usage) :total-tokens)))
      (is (= 2 (length (getf summary :requests))))
      (is (= 4 (length (getf summary :cost-records))))
      (is (= 4 (getf (getf summary :cost) :record-count)))
      (is (< (abs (- 0.06
                     (cdr (assoc "USD"
                                 (getf (getf summary :cost) :amount-by-currency)
                                 :test #'string=))))
             1e-9))
      (is (null (getf (getf summary :usage) :estimated-p))))))
