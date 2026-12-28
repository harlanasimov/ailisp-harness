(in-package #:ailh-tests)

(in-suite :ailh-observability)

(test model-event-observability-usage-cost-records-and-estimation
  (let* ((payload
           (list :request-id "req-obs-model"
                 :run-id "run-obs-model"
                 :operation :complete
                 :status :completed
                 :provider-id :fake
                 :model "m"
                 :finish-reason :stop
                 :usage (list :prompt-tokens 100
                              :completion-tokens 50
                              :total-tokens 150
                              :cached-input-tokens 10
                              :reasoning-tokens 5
                              :estimated-p nil)
                 :usage-source :provider
                 :cost (list :available-p t
                             :source :estimated
                             :currency "USD"
                             :input-cost 0.05
                             :output-cost 0.03
                             :total-cost 0.08)
                 :duration-seconds 0.25
                 :trace-id "trace-obs"
                 :correlation-id "corr-obs"))
         (records (ailh-observability:model-event-cost-records
                   :model/request-completed payload)))
    (is (= 2 (length records)))
    (is (eq :model-input (cost-record-type (first records))))
    (is (= 100 (cost-record-quantity (first records))))
    (is (< (abs (- 0.05 (cost-record-amount (first records)))) 1e-9))
    (is (string= "USD" (cost-record-currency (first records))))
    (is (string= "req-obs-model" (cost-record-operation-id (first records))))
    (is (eq :model-output (cost-record-type (second records))))
    (is (= 50 (cost-record-quantity (second records))))
    (is (eq :estimated (cost-record-calculation-source (second records))))
    (is (string= "trace-obs"
                 (getf (cost-record-metadata (second records)) :trace-id)))
    (is (null (ailh-observability:model-event-cost-records
               :model/request-started payload)))
    (signals observability-error
      (ailh-observability:model-event-cost-records :unknown/event payload))
    (let* ((summary
             (ailh-observability:aggregate-model-event-usage-cost
              (list (list :model/request-started
                          (list :request-id "req-obs-model"
                                :run-id "run-obs-model"
                                :operation :complete
                                :status :started))
                    (list :model/request-completed payload)
                    (list :model/stream-cancelled
                          (list :request-id "req-obs-2"
                                :run-id "run-obs-model"
                                :operation :stream
                                :status :cancelled
                                :provider-id :fake
                                :model "m"
                                :usage (list :prompt-tokens 3
                                             :completion-tokens 2
                                             :total-tokens 5
                                             :estimated-p t)
                                :usage-source :estimated
                                :cost (list :available-p nil
                                            :source :unavailable
                                            :estimated-p t))))
              :run-id "run-obs-model"))
           (usage (getf summary :usage))
           (cost (getf summary :cost)))
      (is (= 3 (getf summary :event-count)))
      (is (= 2 (getf summary :terminal-event-count)))
      (is (= 1 (getf summary :completed-count)))
      (is (= 1 (getf summary :cancelled-count)))
      (is (= 103 (getf usage :prompt-tokens)))
      (is (= 52 (getf usage :completion-tokens)))
      (is (= 155 (getf usage :total-tokens)))
      (is (= 10 (getf usage :cached-input-tokens)))
      (is (= 5 (getf usage :reasoning-tokens)))
      (is (getf usage :estimated-p))
      (is (equal '((:estimated . 1) (:provider . 1))
                 (getf summary :usage-source-counts)))
      (is (= 4 (length (getf summary :cost-records))))
      (is (= 4 (getf cost :record-count)))
      (is (< (abs (- 0.08
                     (cdr (assoc "USD" (getf cost :amount-by-currency)
                                 :test #'string=))))
             1e-9))
      (is (equal '((:model-input . 2) (:model-output . 2))
                 (getf cost :count-by-type)))
      (is (= 2 (length (getf summary :requests))))))
  ;; Invalid entries fail closed.
  (signals observability-error
    (ailh-observability:aggregate-model-event-usage-cost '(:not-an-entry)))
  (signals observability-error
    (ailh-observability:aggregate-model-event-usage-cost
     (list (list :model/request-completed :not-a-plist)))))
