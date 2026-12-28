(in-package #:ailh-tests)

(in-suite :ailh-agent-model-event-persistence)

(test model-event-persistence-codecs-and-redaction
  (let ((registry (make-persistence-codec-registry)))
    (ailh-agent-runtime:register-agent-runtime-persistence-codecs registry)
    (dolist (type (ailh-llm:model-lifecycle-event-types))
      (let ((codec (find-persistence-event-codec registry type :version 1)))
        (is (not (null codec))
            "missing persistence codec for ~S" type)
        (when codec
          (is (eq :agent-runtime (persistence-codec-owner codec)))
          (is (eq :model-event (getf (persistence-codec-metadata codec)
                                     :category)))))))
  (dolist (type (ailh-llm:model-lifecycle-event-types))
    (is (not (null (find-persistence-event-codec
                    (current-persistence-codec-registry) type :version 1)))))
  (let* ((payload
           (list :request-id "req-redact-persist"
                 :operation :complete
                 :status :completed
                 :usage nil
                 :cost nil
                 :metadata (list :token "Bearer sk-persist-secret"
                                 :api-key "top-secret"
                                 :visible "ok")
                 :error "Authorization: Bearer sk-persist-secret"))
         (event (ailh-agent-runtime:model-event-persistent-event
                 :model/request-completed payload))
         (text (format nil "~S" (persistent-event-payload event))))
    (is (eq :model/request-completed (persistent-event-event-type event)))
    (is (string= "req-redact-persist"
                 (getf (persistent-event-payload event) :request-id)))
    (is (not (search "sk-persist-secret" text)))
    (is (not (search "top-secret" text)))
    (is (search "[REDACTED]" text))
    (is (string= "ok"
                 (getf (getf (persistent-event-payload event) :metadata)
                       :visible)))))

(test model-events-persist-replay-and-enqueue-outbox
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :content "done"
                        :finish-reason :stop
                        :usage (list :prompt-tokens 3
                                     :completion-tokens 2
                                     :total-tokens 5)))))
         (pricing (make-model-pricing :input-per-million 1000.0
                                      :output-per-million 2000.0))
         (context (make-effect-context))
         (event-store (make-memory-event-store))
         (outbox (make-memory-outbox-store)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context :pricing pricing)
    (let ((effects (ailh-agent-runtime:install-model-event-persistence
                    (context-kernel context) event-store :outbox outbox)))
      (unwind-protect
           (progn
             (gateway-complete
              (context-model-gateway context)
              (make-model-request
               :request-id "req-persist-1"
               :model "test-model"
               :messages (list (make-user-message "hello"))
               :metadata (list :run-id "run-persist-1"
                               :agent-id "agent-persist-1"
                               :note "token=secret-persist-value"))
              :provider-id :fake)
             (let* ((events (query-events
                             event-store
                             :aggregate-type :model-request
                             :aggregate-id "req-persist-1"))
                    (completed (second events))
                    (payload (persistent-event-payload completed)))
               (is (= 2 (length events)))
               (is (equal '(:model/request-started :model/request-completed)
                          (mapcar #'persistent-event-event-type events)))
               (is (= 1 (persistent-event-sequence (first events))))
               (is (= 2 (persistent-event-sequence completed)))
               (is (verify-event-chain event-store "req-persist-1"
                                       :aggregate-type :model-request))
               (is (eq :completed (getf payload :status)))
               (is (= 3 (getf (getf payload :usage) :prompt-tokens)))
               (is (= 2 (getf (getf payload :usage) :completion-tokens)))
               (is (getf (getf payload :cost) :available-p))
               (is (not (search "secret-persist-value"
                                (format nil "~S" payload))))
               (let ((replayed (ailh-agent-runtime:replay-model-events
                                event-store "req-persist-1"
                                :from-sequence 2)))
                 (is (= 1 (length replayed)))
                 (is (eq :model/request-completed
                         (persistent-event-event-type (first replayed)))))
               (let* ((portable (persistent-event-data completed))
                      (restored (persistent-event-from-data portable)))
                 (is (eq :model/request-completed
                         (persistent-event-event-type restored)))
                 (is (equal payload (persistent-event-payload restored))))
               (let ((records (outbox-records outbox)))
                 (is (= 2 (length records)))
                 (is (every (lambda (record)
                              (and (eq :pending (outbox-record-status record))
                                   (eq :model-events
                                       (outbox-record-destination record))))
                            records)))))
        (mapc #'scope-resource-dispose effects)))))

(test record-model-event-is-idempotent
  (let ((event-store (make-memory-event-store))
        (outbox (make-memory-outbox-store))
        (payload (list :request-id "req-idem"
                       :operation :complete
                       :status :completed
                       :usage (list :prompt-tokens 1 :completion-tokens 1
                                    :total-tokens 2)
                       :usage-source :provider)))
    (multiple-value-bind (first-event first-record)
        (ailh-agent-runtime:record-model-event
         event-store :model/request-completed payload :outbox outbox)
      (multiple-value-bind (second-event second-record)
          (ailh-agent-runtime:record-model-event
           event-store :model/request-completed payload :outbox outbox)
        (is (eq first-event second-event))
        (is (eq first-record second-record))
        (is (= 1 (length (query-events event-store
                                       :aggregate-type :model-request
                                       :aggregate-id "req-idem"))))
        (is (= 1 (outbox-count outbox)))))))
