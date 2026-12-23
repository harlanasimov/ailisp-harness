(in-package #:ailh-tests)

(in-suite :ailh-observability)

;;; R5-01 observability extraction fixtures

(defclass r501-mock-transport (http-transport)
  ((requests :initform nil :accessor r501-transport-requests)
   (status :initarg :status :initform 200 :reader r501-transport-status)
   (body :initarg :body :initform "{}" :reader r501-transport-body)))

(defmethod http-transport-send ((transport r501-mock-transport) request)
  (push request (r501-transport-requests transport))
  (make-instance 'http-response
                 :status (r501-transport-status transport)
                 :headers '(("Content-Type" . "application/json"))
                 :body (r501-transport-body transport)
                 :url (http-request-url request)))

(defun r501-events ()
  (let* ((usage (make-token-usage :prompt-tokens 10
                                  :completion-tokens 5
                                  :total-tokens 15))
         (response (make-completion-response
                    :message (make-assistant-message "done")
                    :finish-reason :stop
                    :model "r501-model"
                    :usage usage))
         (events
           (list
            (make-turn-start-event :turn 1)
            (make-step-start-event :turn 1 :step 1 :kind :model)
            (make-assistant-attempt-end-event
             :turn 1 :step 1 :attempt 1 :status :ok :response response)
            (make-step-end-event :turn 1 :step 1 :kind :model :status :ok)
            (make-step-start-event :turn 1 :step 2 :kind :tool)
            (make-tool-call-event
             :turn 1 :step 2
             :tool-call (make-tool-call :id "r501-call" :name :echo
                                        :arguments '(:text "x")))
            (make-tool-result-event
             :turn 1 :step 2 :tool-call-id "r501-call" :tool-name :echo
             :observation "tool failed" :status :error :outcome :error)
            (make-step-end-event :turn 1 :step 2 :kind :tool :status :ok)
            (make-turn-end-event :turn 1 :status :ok :stop-reason :completed))))
    (session-log-events (make-session-log :events events))))

(defun r501-attribute-value (attributes name)
  (let ((entry (find name attributes
                     :key (lambda (attribute)
                            (json-object-get attribute "key"))
                     :test #'string=)))
    (and entry
         (let ((value (json-object-get entry "value")))
           (or (json-object-get value "stringValue")
               (json-object-get value "intValue")
               (json-object-get value "boolValue"))))))

;;; OTLP export and telemetry bridge

(test r501-otlp-log-trace-and-metric-exports
  (let* ((events (r501-events))
         (transport (make-instance 'r501-mock-transport))
         (exporter (make-otlp-exporter
                    :endpoint "http://collector.invalid/v1/logs"
                    :headers '(("X-R501" . "yes"))
                    :transport transport
                    :service-name "r501-observability"
                    :max-records-per-request 3
                    :timestamp-function
                    (lambda (event)
                      (+ 1000 (* 100 (session-event-sequence event)))))))
    (let ((result (otlp-export-events exporter events :session-id "r501-session")))
      (is (= 9 (getf result :exported-records)))
      (is (= 3 (getf result :requests)))
      (is (string= "http://collector.invalid/v1/logs" (getf result :endpoint)))
      (is (= 3 (length (r501-transport-requests transport))))
      (dolist (request (reverse (r501-transport-requests transport)))
        (is (eq :post (http-request-method request)))
        (is (string= "application/json"
                     (http-header-value (http-request-headers request) "Content-Type")))
        (is (string= "yes"
                     (http-header-value (http-request-headers request) "X-R501"))))
      (let* ((wire (json-decode
                    (http-request-body
                     (first (reverse (r501-transport-requests transport))))))
             (resource-logs (json-array-items (json-object-get wire "resourceLogs")))
             (resource (json-object-get (first resource-logs) "resource"))
             (scope-logs (json-array-items (json-object-get (first resource-logs) "scopeLogs")))
             (records (json-array-items (json-object-get (first scope-logs) "logRecords"))))
        (is (= 1 (length resource-logs)))
        (is (= 3 (length records)))
        (is (string= "r501-observability"
                     (r501-attribute-value
                      (json-array-items (json-object-get resource "attributes"))
                      "service.name")))
        (is (string= "1100" (json-object-get (first records) "timeUnixNano")))))
    (let* ((summary (session-telemetry-summary events))
           (traces (otlp-trace-payload exporter events :session-id "r501-session"))
           (metrics (otlp-metrics-payload exporter events :session-id "r501-session")))
      (is (= 9 (getf summary :events)))
      (is (= 1 (getf summary :turns)))
      (is (= 1 (getf summary :model-steps)))
      (is (= 1 (getf summary :tool-calls)))
      (is (= 1 (getf summary :tool-errors)))
      (is (= 10 (getf summary :prompt-tokens)))
      (is (= 5 (getf summary :completion-tokens)))
      (is (= 15 (getf summary :total-tokens)))
      (is (search "resourceSpans" (json-encode traces)))
      (is (search "turn 1" (json-encode traces)))
      (is (search "model step 1/1" (json-encode traces)))
      (is (search "resourceMetrics" (json-encode metrics))))
    (signals invalid-otlp-config
      (make-otlp-exporter :endpoint "/relative"))
    (signals invalid-otlp-config
      (make-otlp-exporter :endpoint "http://collector.invalid"
                          :headers '((bad))))
    (signals otlp-export-error
      (otlp-export-events
       (make-otlp-exporter
        :endpoint "http://collector.invalid"
        :transport (make-instance 'r501-mock-transport
                                  :status 500 :body "boom"))
       events :session-id "r501-session"))))

(test r501-telemetry-collector-otlp-bridge
  (let* ((transport (make-instance 'r501-mock-transport))
         (otlp (make-otlp-exporter :endpoint "http://localhost:4318"
                                   :transport transport
                                   :service-name "r501-bridge"))
         (bridge (make-otlp-telemetry-exporter :exporter otlp))
         (collector (make-telemetry-collector :exporters (list bridge)))
         (context (make-telemetry-context :correlation-id "r501-corr")))
    (with-telemetry-collector (collector)
      (with-telemetry-context (context)
        (call-with-telemetry-span
         "r501.span" :internal
         (lambda ()
           (record-telemetry-metric
            (make-telemetry-metric :name "r501.metric" :kind :counter
                                   :value 2 :attributes (list :unit :test)))
           (record-telemetry-log
            (make-telemetry-log :level :info :message "r501 log"
                                :attributes (list :unit :test)))
           :ok)
         :attributes (list :unit :test))))
    (let ((summary (telemetry-collector-flush collector)))
      (is (getf summary :ok))
      (is (= 1 (getf summary :span-count)))
      (is (= 1 (getf summary :metric-count)))
      (is (= 1 (getf summary :log-count)))
      (let ((urls (mapcar #'http-request-url
                          (reverse (r501-transport-requests transport))))
            (bodies (mapcar #'http-request-body
                            (reverse (r501-transport-requests transport)))))
        (is (= 3 (length urls)))
        (is (some (lambda (url) (search "/v1/traces" url)) urls))
        (is (some (lambda (url) (search "/v1/metrics" url)) urls))
        (is (some (lambda (url) (search "/v1/logs" url)) urls))
        (is (some (lambda (body) (search "r501.span" body)) bodies))
        (is (some (lambda (body) (search "r501.metric" body)) bodies))
        (is (some (lambda (body) (search "r501 log" body)) bodies))))
    (let ((span-payload (otlp-telemetry-span-payload
                         otlp (telemetry-collector-spans collector)))
          (metric-payload (otlp-telemetry-metrics-payload
                           otlp (telemetry-collector-metrics collector)))
          (log-payload (otlp-telemetry-logs-payload
                        otlp (telemetry-collector-logs collector))))
      (is (search "resourceSpans" (json-encode span-payload)))
      (is (search "resourceMetrics" (json-encode metric-payload)))
      (is (search "resourceLogs" (json-encode log-payload))))
    (let ((health (telemetry-exporter-health bridge)))
      (is (getf health :ok))
      (is (eq :otlp-telemetry-exporter (getf health :type)))
      (is (string= "http://localhost:4318" (getf health :endpoint))))
    (let ((shutdown (telemetry-collector-shutdown collector)))
      (is (getf shutdown :closed-p)))))

;;; Provenance and cost hooks

(test r501-provenance-records-validation-and-roundtrip
  (let* ((record (make-provenance-record
                  :id "prov-1"
                  :run-id "run-1"
                  :source-type :tool-result
                  :source-id "tool-1"
                  :source-version "v1"
                  :content-hash "sha256:abc"
                  :parent-references '("prov-0")
                  :trust-level :trusted
                  :timestamp 123
                  :metadata (list :nested (list :a 1) :tags '(one two)))))
    (is (string= "prov-1" (provenance-record-id record)))
    (is (string= "run-1" (provenance-record-run-id record)))
    (is (eq :tool-result (provenance-record-source-type record)))
    (is (string= "tool-1" (provenance-record-source-id record)))
    (is (string= "v1" (provenance-record-source-version record)))
    (is (string= "sha256:abc" (provenance-record-content-hash record)))
    (is (equal '("prov-0") (provenance-record-parent-references record)))
    (is (eq :trusted (provenance-record-trust-level record)))
    (is (= 123 (provenance-record-timestamp record)))
    (let ((metadata (provenance-record-metadata record)))
      (setf (getf (getf metadata :nested) :a) 99)
      (is (= 1 (getf (getf (provenance-record-metadata record) :nested) :a))))
    (let* ((data (provenance-record-data record))
           (copy (provenance-record-from-data data))
           (attributes (provenance-record-attributes record)))
      (is (string= (provenance-record-id record) (provenance-record-id copy)))
      (is (equal data (provenance-record-data copy)))
      (is (string= "tool-result"
                   (getf attributes :ailisp_harness.provenance.source_type)))
      (is (string= "trusted"
                   (getf attributes :ailisp_harness.provenance.trust_level)))
      (is (= 1 (getf attributes :ailisp_harness.provenance.parent_count)))))
  (signals invalid-provenance-record
    (make-provenance-record :run-id "run-1"
                            :source-type :bogus
                            :source-id "x"))
  (signals invalid-provenance-record
    (make-provenance-record :source-type :prompt
                            :source-id "x"))
  (signals invalid-provenance-record
    (make-provenance-record :run-id "run-1"
                            :source-type :prompt
                            :source-id "x"
                            :metadata (list :bad '(1 . 2)))))

(test r501-provenance-collection-hooks
  (let* ((events (r501-events))
         (collection-hook
           (make-function-provenance-hook
            (lambda (info)
              (when (eq :turn-start (getf info :event-type))
                (list :run-id "run-hook"
                      :source-type :human-input
                      :source-id (format nil "seq-~D" (getf info :sequence))
                      :metadata (list :session (getf info :session-id)))))
            :id :r501-provenance))
         (record (make-provenance-record
                  :id "prov-direct"
                  :run-id "run-direct"
                  :source-type :prompt
                  :source-id "prompt-1"))
         (direct-hook
           (make-function-provenance-hook
            (lambda (info)
              (when (eq :turn-end (getf info :event-type))
                record))
            :id :r501-direct)))
    (let ((records (collect-provenance-records
                    events :hooks (list collection-hook direct-hook)
                    :session-id "session-hook")))
      (is (= 2 (length records)))
      (is (string= "run-hook" (provenance-record-run-id (first records))))
      (is (string= "session-hook"
                   (getf (provenance-record-metadata (first records)) :session)))
      (is (string= "prov-direct" (provenance-record-id (second records)))))
    (signals invalid-observability-hook
      (normalize-provenance-hooks '(:not-callable)))
    (signals invalid-observability-hook
      (collect-provenance-records events
                                  :hooks (list (lambda (info)
                                                 (declare (ignore info))
                                                 :bad-result))))
    (signals observability-error
      (collect-provenance-records events
                                  :hooks (list collection-hook)
                                  :session-id ""))))

(test r501-cost-records-validation-roundtrip-and-aggregation
  (let* ((record (make-cost-record
                  :id "cost-1"
                  :run-id "run-1"
                  :operation-id "op-1"
                  :cost-type :model-input
                  :provider "openai"
                  :quantity 1000
                  :unit "tokens"
                  :amount 0.25
                  :currency "USD"
                  :pricing-version "2026-01"
                  :calculation-source :pricing-table
                  :timestamp 200
                  :metadata (list :model "r501-model"))))
    (is (string= "cost-1" (cost-record-id record)))
    (is (string= "run-1" (cost-record-run-id record)))
    (is (string= "op-1" (cost-record-operation-id record)))
    (is (eq :model-input (cost-record-type record)))
    (is (string= "openai" (cost-record-provider record)))
    (is (= 1000 (cost-record-quantity record)))
    (is (string= "tokens" (cost-record-unit record)))
    (is (= 0.25 (cost-record-amount record)))
    (is (string= "USD" (cost-record-currency record)))
    (is (string= "2026-01" (cost-record-pricing-version record)))
    (is (eq :pricing-table (cost-record-calculation-source record)))
    (is (= 200 (cost-record-timestamp record)))
    (let ((metadata (cost-record-metadata record)))
      (setf (getf metadata :model) "changed")
      (is (string= "r501-model" (getf (cost-record-metadata record) :model))))
    (let* ((data (cost-record-data record))
           (copy (cost-record-from-data data))
           (attributes (cost-record-attributes record)))
      (is (string= (cost-record-id record) (cost-record-id copy)))
      (is (equal data (cost-record-data copy)))
      (is (string= "model-input" (getf attributes :ailisp_harness.cost.type)))
      (is (string= "pricing-table"
                   (getf attributes :ailisp_harness.cost.calculation_source)))))
  (signals invalid-cost-record
    (make-cost-record :run-id "run-1" :cost-type :bogus
                      :quantity 1 :unit "call"
                      :calculation-source :estimated))
  (signals invalid-cost-record
    (make-cost-record :run-id "run-1" :cost-type :tool
                      :quantity -1 :unit "call"
                      :calculation-source :estimated))
  (signals invalid-cost-record
    (make-cost-record :run-id "run-1" :cost-type :tool
                      :quantity 1 :unit "call" :amount -0.5
                      :calculation-source :estimated))
  (let* ((r1 (make-cost-record :run-id "run-1" :cost-type :model-input
                               :quantity 100 :unit "tokens" :amount 1.5
                               :currency "USD" :calculation-source :estimated))
         (r2 (make-cost-record :run-id "run-1" :cost-type :model-input
                               :quantity 50 :unit "tokens" :amount 0.5
                               :currency "USD" :calculation-source :estimated))
         (r3 (make-cost-record :run-id "run-1" :cost-type :tool
                               :quantity 1 :unit "call"
                               :calculation-source :allocated))
         (r4 (make-cost-record :run-id "run-2" :cost-type :external-api
                               :quantity 1 :unit "request" :amount 2.0
                               :currency "EUR" :calculation-source :provider-reported)))
    (let ((aggregate (aggregate-cost-records (list r1 r2 r3 r4)
                                             :run-id "run-1")))
      (is (string= "run-1" (getf aggregate :run-id)))
      (is (= 3 (getf aggregate :record-count)))
      (is (= 1 (length (getf aggregate :amount-by-currency))))
      (is (string= "USD" (caar (getf aggregate :amount-by-currency))))
      (is (= 2.0 (cdar (getf aggregate :amount-by-currency))))
      (is (equal '((:model-input . 2) (:tool . 1))
                 (getf aggregate :count-by-type))))
    (let ((all (aggregate-cost-records (list r1 r4))))
      (is (= 2 (getf all :record-count)))
      (is (equal '("EUR" "USD")
                 (mapcar #'car (getf all :amount-by-currency)))))))

(test r501-cost-collection-hooks
  (let* ((events (r501-events))
         (hook (make-function-cost-hook
                (lambda (info)
                  (when (eq :assistant-attempt-end (getf info :event-type))
                    (list :run-id "run-cost"
                          :cost-type :model-input
                          :quantity 10
                          :unit "tokens"
                          :amount 0.1
                          :currency "USD"
                          :calculation-source :provider-reported
                          :metadata (list :sequence (getf info :sequence)))))
                :id :r501-cost)))
    (let ((records (collect-cost-records
                    events :hooks (list hook) :session-id "session-cost")))
      (is (= 1 (length records)))
      (is (string= "run-cost" (cost-record-run-id (first records))))
      (is (string= "USD" (cost-record-currency (first records))))
      (is (getf (cost-record-metadata (first records)) :sequence)))
    (signals invalid-observability-hook
      (normalize-cost-hooks '(:not-callable)))
    (signals invalid-observability-hook
      (collect-cost-records events
                            :hooks (list (lambda (info)
                                           (declare (ignore info))
                                           :bad-result))))
    (signals observability-error
      (aggregate-cost-records (list :not-a-cost-record)))))

;;; Extension seams documentation

(test r501-observability-extension-seams-are-documented
  (let* ((root (asdf:system-source-directory "ailh"))
         (architecture (uiop:read-file-string
                        (merge-pathnames "docs/architecture.md" root)))
         (guide (uiop:read-file-string
                 (merge-pathnames "docs/developer-guide.md" root)))
         (observability (uiop:read-file-string
                         (merge-pathnames "docs/observability.md" root))))
    (is (search "Future evaluation and quality extension seams (R5-01)"
                architecture))
    (dolist (token '("ailh-observability"
                     "ailh-telemetry"
                     "provenance-record"
                     "cost-record"
                     "future-evaluation"
                     "future-quality"
                     "No new evaluator, model, or exporter"))
      (is (search token architecture)
          "architecture extension-seam section must mention ~A" token))
    (dolist (token '("ailh-observability"
                     "provenance-record"
                     "cost-record"
                     "future-evaluation"
                     "future-quality"))
      (is (search token guide)
          "developer guide must mention extension-seam token ~A" token))
    (dolist (token '("ailh-observability"
                     "provenance-record"
                     "cost-record"
                     "evaluation"
                     "quality"))
      (is (search token observability)
          "observability guide must mention ~A" token))))
