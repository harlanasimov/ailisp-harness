(in-package #:ailh-tests)

(in-suite :ailh-m31)

;;; M31 test fixtures

(defclass m31-provider (fake-provider)
  ((model-capabilities :initarg :model-capabilities
                       :initform nil
                       :accessor m31-provider-model-capabilities)))

(defmethod provider-model-capability ((provider m31-provider) model)
  (find model (m31-provider-model-capabilities provider)
        :key #'model-capability-model
        :test #'string=))

(defmethod provider-config-summary ((provider m31-provider))
  (let ((capability (first (m31-provider-model-capabilities provider))))
    (list :kind :fake
          :model (and capability (model-capability-model capability)))))

(defun m31-make-provider (&key (id :m31) responses stream-responses capabilities)
  (make-instance 'm31-provider
                 :id id
                 :responses (copy-list responses)
                 :stream-responses (copy-list stream-responses)
                 :model-capabilities (copy-list capabilities)))

(defun m31-context (&rest providers)
  (let ((context (make-effect-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (copy-list providers)))
    (install-default-model-gateway context)
    context))

(defun m31-gateway (context &rest arguments)
  (apply #'make-model-gateway :context context arguments))

(defun m31-metric-by-name (collector name)
  (find name (telemetry-collector-metrics collector)
        :key (lambda (metric) (getf metric :name))
        :test #'string=))

(defun m31-span-by-name (collector name)
  (find name (telemetry-collector-spans collector)
        :key (lambda (span) (getf span :name))
        :test #'string=))

(defclass m31-recording-exporter ()
  ((spans :initform nil :accessor m31-recorder-spans)
   (metrics :initform nil :accessor m31-recorder-metrics)
   (logs :initform nil :accessor m31-recorder-logs)
   (disposed-p :initform nil :accessor m31-recorder-disposed-p)))

(defmethod initialize-telemetry-exporter ((exporter m31-recording-exporter) collector)
  (declare (ignore collector))
  exporter)

(defmethod export-telemetry-spans ((exporter m31-recording-exporter) spans &key collector)
  (declare (ignore collector))
  (setf (m31-recorder-spans exporter) (append (m31-recorder-spans exporter) spans))
  (list :ok t :span-count (length spans)))

(defmethod export-telemetry-metrics ((exporter m31-recording-exporter) metrics &key collector)
  (declare (ignore collector))
  (setf (m31-recorder-metrics exporter) (append (m31-recorder-metrics exporter) metrics))
  (list :ok t :metric-count (length metrics)))

(defmethod export-telemetry-logs ((exporter m31-recording-exporter) logs &key collector)
  (declare (ignore collector))
  (setf (m31-recorder-logs exporter) (append (m31-recorder-logs exporter) logs))
  (list :ok t :log-count (length logs)))

(defmethod telemetry-exporter-health ((exporter m31-recording-exporter))
  (list :ok t :type :m31-recording-exporter :disposed-p (m31-recorder-disposed-p exporter)))

(defmethod dispose-telemetry-exporter ((exporter m31-recording-exporter))
  (setf (m31-recorder-disposed-p exporter) t))

(defclass m31-failing-exporter ()
  ((init-called-p :initform nil :accessor %m31-failing-init-p)))

(defmethod initialize-telemetry-exporter ((exporter m31-failing-exporter) collector)
  (declare (ignore collector))
  (setf (%m31-failing-init-p exporter) t)
  exporter)

(defmethod export-telemetry-spans ((exporter m31-failing-exporter) spans &key collector)
  (declare (ignore exporter spans collector))
  (error "m31 exporter failure"))

(defmethod export-telemetry-metrics ((exporter m31-failing-exporter) metrics &key collector)
  (declare (ignore exporter metrics collector))
  (error "m31 exporter failure"))

(defmethod export-telemetry-logs ((exporter m31-failing-exporter) logs &key collector)
  (declare (ignore exporter logs collector))
  (error "m31 exporter failure"))

(defmethod telemetry-exporter-health ((exporter m31-failing-exporter))
  (declare (ignore exporter))
  (list :ok nil :type :m31-failing-exporter))

(defmethod dispose-telemetry-exporter ((exporter m31-failing-exporter))
  (declare (ignore exporter))
  t)

(defclass m31-mock-transport (http-transport)
  ((requests :initform nil :accessor m31-transport-requests)))

(defmethod http-transport-send ((transport m31-mock-transport) request)
  (push request (m31-transport-requests transport))
  (make-instance 'http-response
                 :status 200
                 :headers '(("Content-Type" . "application/json"))
                 :body "{}"
                 :url (http-request-url request)))

;;; Tests

(test m31-telemetry-context-collector-and-exporter
  (let* ((base (make-telemetry-context
                :correlation-id "corr-1"
                :session-id "session-1"))
         (child (telemetry-context-child
                 base
                 :run-id "run-1"
                 :agent-id "agent-1"
                 :metadata (list :step :one))))
    (is (string= (telemetry-context-trace-id base)
                 (telemetry-context-trace-id child)))
    (is (string= (telemetry-context-span-id base)
                 (telemetry-context-parent-span-id child)))
    (is (string= "corr-1" (telemetry-context-correlation-id child)))
    (is (string= "session-1" (telemetry-context-session-id child)))
    (is (string= "run-1" (telemetry-context-run-id child)))
    (is (string= "agent-1" (telemetry-context-agent-id child)))
    (is (eq :one (getf (telemetry-context-metadata child) :step)))
    (let ((data (telemetry-context-data child)))
      (is (string= "corr-1" (getf data :correlation-id)))
      (is (string= (telemetry-context-trace-id base) (getf data :trace-id))))
    (signals invalid-telemetry-record
      (make-telemetry-context :trace-id "")))
  (let* ((collector (make-telemetry-collector :max-spans 1 :max-metrics 1))
         (context (make-telemetry-context :correlation-id "collector-corr")))
    (multiple-value-bind (first second)
        (with-telemetry-collector (collector)
          (with-telemetry-context (context)
            (call-with-telemetry-span
             "outer" :test
             (lambda () (values :ok 7))
             :attributes (list :kind :unit))))
      (is (eq :ok first))
      (is (= 7 second)))
    (let ((spans (telemetry-collector-spans collector)))
      (is (= 1 (length spans)))
      (let ((span (first spans)))
        (is (string= "outer" (getf span :name)))
        (is (eq :ok (getf span :status)))
        (is (string= "collector-corr" (getf span :correlation-id)))
        (is (string= (telemetry-context-trace-id context)
                     (getf span :trace-id)))))
    (let ((extra (make-telemetry-span
                  :context context
                  :name "dropped"
                  :kind :test)))
      (is (null (telemetry-collector-record-span collector extra)))
      (is (= 1 (getf (telemetry-collector-drop-counts collector) :spans))))
    (let ((metrics (telemetry-collector-metrics collector))
          (health (telemetry-collector-health collector)))
      (is (null metrics))
      (is (getf health :ok))
      (is (= 1 (getf health :span-count)))
      (is (= 1 (getf (getf health :dropped) :spans))))
    (let ((second-metric (make-telemetry-metric
                          :context context
                          :name "unit.metric"
                          :kind :gauge
                          :value 1.5
                          :attributes (list :unit 1))))
      (is (telemetry-collector-record-metric collector second-metric))
      (is (= 1 (length (telemetry-collector-metrics collector))))
      (is (null (telemetry-collector-record-metric
                 collector
                 (make-telemetry-metric :context context :name "dropped.metric"
                                        :value 1))))
      (is (= 1 (getf (telemetry-collector-drop-counts collector) :metrics))))
    (let ((log (make-telemetry-log :context context :level :info :message "hello"
                                   :attributes (list :unit 1))))
      (is (telemetry-collector-record-log collector log))
      (is (= 1 (length (telemetry-collector-logs collector)))))
    (telemetry-collector-clear collector)
    (is (null (telemetry-collector-spans collector)))
    (is (null (telemetry-collector-metrics collector)))
    (is (null (telemetry-collector-logs collector))))
  (let* ((exporter (make-instance 'm31-recording-exporter))
         (collector (make-telemetry-collector :exporters (list exporter))))
    (let ((context (make-telemetry-context :correlation-id "export-corr")))
      (with-telemetry-collector (collector)
        (with-telemetry-context (context)
          (call-with-telemetry-span
           "exported.span" :test
           (lambda ()
             (record-telemetry-metric
              (make-telemetry-metric :name "exported.metric" :value 2))
             (record-telemetry-log
              (make-telemetry-log :level :info :message "exported log"))
             :ok)))))
    (let ((summary (telemetry-collector-flush collector)))
      (is (getf summary :ok))
      (is (getf summary :flushed-p))
      (is (= 1 (getf summary :span-count)))
      (is (= 1 (getf summary :metric-count)))
      (is (= 1 (getf summary :log-count)))
      (is (= 1 (length (m31-recorder-spans exporter))))
      (is (= 1 (length (m31-recorder-metrics exporter))))
      (is (= 1 (length (m31-recorder-logs exporter)))))
    (let ((health (telemetry-exporter-health exporter)))
      (is (getf health :ok)))
    (let ((shutdown (telemetry-collector-shutdown collector)))
      (is (getf shutdown :closed-p))
      (is (m31-recorder-disposed-p exporter))
      (let ((closed-flush (telemetry-collector-flush collector)))
        (is (not (getf closed-flush :flushed-p)))
        (is (eq :collector-closed (getf closed-flush :reason))))))
  (let* ((collector (make-telemetry-collector
                     :exporters (list (make-instance 'm31-failing-exporter)))))
    (with-telemetry-collector (collector)
      (record-telemetry-metric
       (make-telemetry-metric :name "failure.metric" :value 1)))
    (let ((summary (telemetry-collector-flush collector)))
      (is (not (getf summary :ok)))
      (is (= 1 (getf summary :export-errors)))
      (is (= 1 (getf (telemetry-collector-health collector) :export-errors))))))

(test m31-gateway-lifecycle-middleware-and-accounting
  (let* ((collector (make-telemetry-collector))
         (provider (m31-make-provider
                    :id :m31
                    :responses (list (list :content "hello"
                                           :usage (list :prompt-tokens 10
                                                        :completion-tokens 5)))
                    :capabilities (list (make-model-capability
                                         :model "m"
                                         :supports-streaming-p t
                                         :supports-tools-p t
                                         :context-window 1000
                                         :max-output-tokens 100))))
         (context (m31-context provider))
         (platform (make-fake-platform :now 100.0d0
                                       :universal-time 1700000000))
         (order '())
         (first (make-function-middleware
                 (lambda (gateway request context next)
                   (declare (ignore gateway context))
                   (push :first order)
                   (fake-clock-advance
                    (ailh-platform:platform-clock platform) 0.25d0)
                   (funcall next request))
                 :name :first
                 :priority 5))
         (second (make-function-middleware
                  (lambda (gateway request context next)
                    (declare (ignore gateway context))
                    (push :second order)
                    (funcall next request))
                  :name :second
                  :priority 20))
         (gateway (m31-gateway
                   context
                   :name "m31-gateway"
                   :middleware (list second first (make-telemetry-middleware))
                   :telemetry-collector collector
                   :pricing (list
                             (cons (cons :m31 "m")
                                   (list :input-per-million 1000.0
                                         :output-per-million 2000.0))))))
    (with-platform (platform)
      (multiple-value-bind (response request-context)
          (gateway-complete gateway (make-test-request :model "m" :content "hello")
                            :provider-id :m31)
        (is (typep response 'completion-response))
        (is (string= "hello" (message-content (completion-response-message response))))
        (is (typep request-context 'model-request-context))
        (is (equal '(:first :second) (reverse order)))
        (is (eq :m31 (request-context-selected-provider request-context)))
        (is (string= "m" (request-context-selected-model request-context)))
        (is (= 1 (length (request-context-attempts request-context))))
        (is (request-context-ended-p request-context))
        (is (= 0.25d0 (request-context-duration-seconds request-context)))
        (is (eq :provider (request-context-usage-source request-context)))
        (let ((usage (request-context-usage request-context))
              (cost (request-context-cost request-context)))
          (is (= 10 (token-usage-prompt-tokens usage)))
          (is (= 5 (token-usage-completion-tokens usage)))
          (is (getf cost :available-p))
          (is (eq :estimated (getf cost :source)))
          (is (plusp (getf cost :total-cost))))
        (let ((data (model-request-context-data request-context)))
          (is (string= "m" (getf data :selected-model)))
          (is (getf data :usage))
          (is (getf data :cost)))
        (is (getf (request-context-metadata request-context) :gateway.trace-id))))
    (let ((stats (model-gateway-stats gateway)))
      (is (= 1 (getf stats :requests)))
      (is (= 1 (getf stats :attempts)))
      (is (= 10 (getf stats :prompt-tokens)))
      (is (= 5 (getf stats :completion-tokens)))
      (is (= 15 (getf stats :total-tokens)))
      (is (plusp (cdr (assoc "USD" (getf stats :cost-totals) :test #'equal)))))
    (let ((span (m31-span-by-name collector "model.request"))
          (attempt-span (m31-span-by-name collector "model.attempt.complete"))
          (metric (m31-metric-by-name collector "model.tokens.total")))
      (is (not (null span)))
      (is (not (null attempt-span)))
      (is (eq :ok (getf span :status)))
      (is (eq :m31 (getf (getf span :attributes) :model.provider)))
      (is (= 15 (getf (getf span :attributes) :model.total-tokens)))
      (is (not (null metric)))
      (is (= 15 (getf metric :value))))
    (let ((health (gateway-health gateway)))
      (is (getf health :ok))
      (is (string= "m31-gateway" (getf health :name)))
      (is (= 3 (length (getf health :middleware))))
      (is (getf health :telemetry-collector-health)))
    (let ((resolved (gateway-resolve-model gateway :m31)))
      (is (eq :m31 (getf resolved :provider-id)))
      (is (eq provider (getf resolved :provider)))
      (is (null (getf resolved :route-p)))
      (is (typep (getf resolved :capability) 'model-capability)))
    (is (typep (gateway-pricing gateway :m31 "m") 'model-pricing))
    (gateway-close gateway)
    (is (eq :closed (gateway-state gateway)))
    (signals model-gateway-error
      (gateway-complete gateway (make-test-request :model "m" :content "hello")
                        :provider-id :m31))))

(test m31-gateway-capability-budget-validation-and-retry
  (let* ((provider (m31-make-provider
                    :id :limited
                    :responses (list "ok")
                    :capabilities (list (make-model-capability
                                         :model "small"
                                         :supports-tools-p nil
                                         :context-window 10
                                         :max-output-tokens 5))))
         (context (m31-context provider))
         (gateway (m31-gateway context)))
    (let ((request (make-completion-request
                    :model "small"
                    :messages (list (make-user-message "hello"))
                    :tools (list (make-tool-definition
                                  :id :echo :description "Echo.")))))
      (handler-case
          (progn (gateway-complete gateway request :provider-id :limited)
                 (fail "Expected MODEL-CAPABILITY-ERROR."))
        (model-capability-error (condition)
          (is (eq :tools (model-capability-error-feature condition)))
          (is (string= "small" (model-capability-error-model condition)))
          (is (eq :invalid-request (provider-error-kind condition))))))
    (handler-case
        (progn (gateway-complete
                gateway
                (make-completion-request
                 :model "small"
                 :messages (list (make-user-message
                                  "this message is much longer than ten characters")))
                :provider-id :limited)
               (fail "Expected context-window error."))
      (model-capability-error (condition)
        (is (eq :context-window (model-capability-error-feature condition)))
        (is (eq :context-window-exceeded (provider-error-code condition)))))
    (handler-case
        (progn (gateway-complete
                gateway
                (make-completion-request
                 :model "small"
                 :messages (list (make-user-message "hi"))
                 :max-tokens 10)
                :provider-id :limited)
               (fail "Expected max-output error."))
      (model-capability-error (condition)
        (is (eq :max-output-tokens (model-capability-error-feature condition)))
        (is (eq :max-output-tokens-exceeded (provider-error-code condition)))))
    (let ((budget-gateway (m31-gateway context :max-prompt-tokens 1)))
      (handler-case
          (progn (gateway-complete budget-gateway
                                   (make-test-request :model "small"
                                                      :content "some long content here")
                                   :provider-id :limited)
                 (fail "Expected budget error."))
        (model-request-budget-error (condition)
          (is (eq :prompt-tokens (model-request-budget-error-kind condition)))
          (is (= 1 (model-request-budget-error-limit condition)))
          (is (> (model-request-budget-error-observed condition) 1)))))
    (let* ((provider2 (m31-make-provider
                       :id :tokens
                       :responses (list (list :content "ok"
                                              :usage (list :prompt-tokens 1
                                                           :completion-tokens 1)))))
           (ctx2 (m31-context provider2))
           (gateway2 (m31-gateway ctx2 :max-total-tokens 2)))
      (gateway-complete gateway2
                        (make-test-request :model "m" :content "one")
                        :provider-id :tokens)
      (handler-case
          (progn (gateway-complete
                  gateway2
                  (make-test-request :model "m" :content "two")
                  :provider-id :tokens)
                 (fail "Expected cumulative token budget error."))
        (model-request-budget-error (condition)
          (is (eq :total-tokens (model-request-budget-error-kind condition)))
          (is (= 2 (model-request-budget-error-limit condition)))
          (is (>= (model-request-budget-error-observed condition) 2))))))
  (let* ((provider (m31-make-provider
                    :id :retry
                    :responses (list (list :kind :transient :message "try again")
                                     "recovered")))
         (context (m31-context provider))
         (gateway (m31-gateway context))
         (sleeps '()))
    (multiple-value-bind (response request-context)
        (gateway-complete
         gateway
         (make-test-request :model "m" :content "go")
         :provider-id :retry
         :retry-policy (make-retry-policy :max-attempts 2
                                           :base-delay 0.01
                                           :max-delay 0.01
                                           :multiplier 1)
         :sleep-function (lambda (delay) (push delay sleeps)))
      (is (string= "recovered"
                   (message-content (completion-response-message response))))
      (is (= 1 (getf (model-gateway-stats gateway) :retries)))
      (is (= 1 (length sleeps)))
      (is (= 1 (request-context-retry-count request-context)))
      (is (= 2 (length (request-context-attempts request-context))))))
  (let* ((primary (m31-make-provider
                   :id :primary
                   :responses (list (list :kind :timeout :message "slow"))))
         (backup (m31-make-provider
                  :id :backup
                  :responses (list "backup"))))
    (let* ((registry (make-provider-registry :providers (list primary backup)))
           (route (make-routing-provider
                   :id :route
                   :targets '((:provider-id :primary :model "p-model")
                              (:provider-id :backup :model "b-model"))
                   :fallback-on '(:timeout :transient)
                   :registry registry)))
      (provider-registry-register registry route)
      (let* ((context (make-effect-context))
             (gateway (m31-gateway context :provider-registry registry)))
        (install-provider-registry context registry)
        (multiple-value-bind (response request-context)
            (gateway-complete gateway
                              (make-test-request :model "p-model" :content "route")
                              :provider-id :route
                              :retry-policy nil)
          (is (string= "backup"
                       (message-content (completion-response-message response))))
          (is (= 1 (request-context-fallback-count request-context)))
          (is (eq :backup (request-context-selected-provider request-context)))
          (is (= 1 (getf (model-gateway-stats gateway) :fallbacks)))))))
  (signals model-gateway-error
    (make-model-gateway :context (make-effect-context) :name ""))
  (signals model-gateway-error
    (make-model-gateway :context (make-effect-context) :middleware (list 42))))

(test m31-gateway-stream-accounting-and-telemetry
  (let* ((collector (make-telemetry-collector))
         (provider (m31-make-provider
                    :id :stream
                    :stream-responses
                    (list (list :deltas (list "hel" "lo")
                                :usage (make-token-usage :prompt-tokens 4
                                                         :completion-tokens 2)
                                :finish-reason :stop))))
         (context (m31-context provider))
         (gateway (m31-gateway
                   context
                   :telemetry-collector collector
                   :pricing (make-model-pricing :input-per-million 1000.0
                                                :output-per-million 2000.0))))
    (multiple-value-bind (stream request-context)
        (gateway-stream gateway
                        (make-test-request :model "m" :content "stream")
                        :provider-id :stream)
      (is (typep stream 'llm-stream))
      (is (eq request-context (gateway-stream-request-context stream)))
      (let ((text (with-output-to-string (out)
                    (loop for event = (llm-stream-next stream)
                          while event
                          when (typep event 'text-delta)
                            do (write-string (text-delta-text event) out)))))
        (is (string= "hello" text)))
      (llm-stream-close stream)
      (is (request-context-ended-p request-context))
      (is (eq :stop (request-context-finish-reason request-context)))
      (let ((usage (request-context-usage request-context))
            (metrics (request-context-stream-metrics request-context))
            (cost (request-context-cost request-context)))
        (is (= 4 (token-usage-prompt-tokens usage)))
        (is (= 2 (token-usage-completion-tokens usage)))
        (is (eq :provider (request-context-usage-source request-context)))
        (is (plusp (getf metrics :chunk-count)))
        (is (>= (getf metrics :time-to-first-token) 0))
        (is (getf cost :available-p))
        (is (plusp (getf cost :total-cost)))))
    (is (= 1 (getf (model-gateway-stats gateway) :requests)))
    (is (= 6 (getf (model-gateway-stats gateway) :total-tokens)))
    (let ((span (m31-span-by-name collector "model.request"))
          (metric (m31-metric-by-name collector "model.stream.chunks")))
      (is (not (null span)))
      (is (eq :ok (getf span :status)))
      (is (plusp (getf (getf span :attributes) :model.stream.chunk-count)))
      (is (not (null metric)))
      (is (plusp (getf metric :value))))))

(test m31-agent-session-correlation-propagation
  (let* ((collector (make-telemetry-collector))
         (provider (make-fake-provider
                    :id :fake
                    :responses (list (list :content ""
                                           :tool-calls (list (list :id "call-1"
                                                                   :name :echo
                                                                   :arguments (list :text "hi"))))
                                     "done")))
         (context (m31-context provider))
         (definition (make-tool-definition
                      :id :echo
                      :description "Echo."
                      :parameters (list (make-tool-parameter
                                         :name :text :type 'string
                                         :required-p t))))
         (executor (make-standalone-tool-executor
                    :handlers (list :echo
                                    (lambda (arguments execution-context)
                                      (declare (ignore execution-context))
                                      (format nil "echo:~A" (getf arguments :text))))))
         (agent (make-standalone-agent
                 :context context
                 :provider-id :fake
                 :model "m"
                 :conversation (make-conversation
                                :messages (list (make-user-message "go")))
                 :tool-registry (make-tool-registry :definitions (list definition))
                 :tool-executor executor))
         (base (make-telemetry-context :correlation-id "corr-agent"))
         (result (with-telemetry-collector (collector)
                   (with-telemetry-context (base)
                     (run-agent agent)))))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (let ((spans (telemetry-collector-spans collector)))
      (dolist (name '("agent.run" "agent.turn" "agent.model-step"
                      "model.request" "agent.tool-step" "tool.execute"))
        (is (find name spans
                  :key (lambda (span) (getf span :name))
                  :test #'string=)
            "missing telemetry span ~A" name))
      (is (m31-metric-by-name collector "agent.turns"))
      (is (m31-metric-by-name collector "agent.model.steps"))
      (is (m31-metric-by-name collector "tool.executions")))
    (let ((events (session-log-events (agent-event-log agent)))
          (trace-id (telemetry-context-trace-id base)))
      (is (plusp (length events)))
      (let ((run-events (remove-if-not #'session-event-turn events)))
        (is (plusp (length run-events)))
        (dolist (event run-events)
          (is (string= trace-id (session-event-trace-id event)))
          (is (not (null (session-event-span-id event))))
          (is (string= "corr-agent" (session-event-correlation-id event)))))
      (let* ((first (find-if #'session-event-turn events))
             (encoded (encode-session-event first))
             (roundtrip (decode-session-event encoded)))
        (is (string= (session-event-trace-id first)
                     (getf (rest encoded) :trace-id)))
        (is (string= (session-event-span-id first)
                     (getf (rest encoded) :span-id)))
        (is (string= (session-event-correlation-id first)
                     (getf (rest encoded) :correlation-id)))
        (is (string= (session-event-trace-id first)
                     (session-event-trace-id roundtrip)))
        (is (string= (session-event-correlation-id first)
                     (session-event-correlation-id roundtrip))))))
  (let* ((event (make-message-event :message (make-user-message "legacy")))
         (encoded (encode-session-event event)))
    (is (null (session-event-trace-id event)))
    (is (null (getf (rest encoded) :trace-id)))
    (is (null (getf (rest encoded) :span-id)))
    (is (null (getf (rest encoded) :correlation-id)))
    (is (null (session-event-correlation-id (decode-session-event encoded))))))

(test m31-time-based-ids-are-unique-with-frozen-clock
  (let ((platform (make-fake-platform :now 12.5d0 :universal-time 1700000000)))
    (with-platform (platform)
      (let ((first (make-model-request-context))
            (second (make-model-request-context)))
        (is (not (string= (request-context-id first)
                          (request-context-id second)))))
      (let ((first (make-telemetry-context))
            (second (make-telemetry-context)))
        (is (not (string= (telemetry-context-trace-id first)
                          (telemetry-context-trace-id second))))
        (is (not (string= (telemetry-context-span-id first)
                          (telemetry-context-span-id second)))))
      (let ((collector (make-telemetry-collector))
            (base (make-telemetry-context :session-id "frozen-clock-session")))
        (with-telemetry-collector (collector)
          (with-telemetry-context (base)
            (call-with-telemetry-span "same-span" :test (lambda () :first)
                                      :attributes (list :kind :unit))
            (call-with-telemetry-span "same-span" :test (lambda () :second)
                                      :attributes (list :kind :unit))))
        (let ((ids (mapcar (lambda (span) (getf span :span-id))
                           (telemetry-collector-spans collector))))
          (is (= 2 (length ids)))
          (is (= 2 (length (remove-duplicates ids :test #'string=)))))))))

(test m31-mcp-lsp-execution-and-tool-spans
  (let* ((collector (make-telemetry-collector))
         (mcp-config (make-mcp-server-config :id :m31-mcp
                                             :command "/bin/echo"))
         (mcp-client (make-mcp-client mcp-config))
         (lsp-config (make-lsp-server-config :id :m31-lsp
                                             :command "/bin/echo"
                                             :working-directory (uiop:getcwd)))
         (lsp-client (make-lsp-client lsp-config)))
    (let ((mcp-failed-p nil)
          (lsp-failed-p nil))
      (with-telemetry-collector (collector)
        (handler-case
            (progn (mcp-client-request mcp-client "" nil)
                   (fail "Expected MCP protocol error."))
          (error () (setf mcp-failed-p t)))
        (handler-case
            (progn (lsp-client-request lsp-client "" nil)
                   (fail "Expected LSP protocol error."))
          (error () (setf lsp-failed-p t))))
      (is (not (null mcp-failed-p)))
      (is (not (null lsp-failed-p))))
    (let ((mcp-span (m31-span-by-name collector "mcp.request"))
          (lsp-span (m31-span-by-name collector "lsp.request")))
      (is (not (null mcp-span)))
      (is (not (null lsp-span)))
      (is (eq :error (getf mcp-span :status)))
      (is (eq :error (getf lsp-span :status)))
      (is (string= "m31-mcp" (getf (getf mcp-span :attributes) :mcp.server.id)))
      (is (string= "m31-lsp" (getf (getf lsp-span :attributes) :lsp.server.id)))))
  (let* ((collector (make-telemetry-collector))
         (workspace (uiop:getcwd))
         (execution (make-advanced-execution
                     :security-manager (default-security-manager)
                     :workspace-root workspace
                     :browser-adapter
                     (make-function-browser-adapter
                      :functions (list :open
                                       (lambda (arguments)
                                         (declare (ignore arguments))
                                         "browser-session-1"))))))
    (unwind-protect
         (with-telemetry-collector (collector)
           (let ((result (advanced-execution-browser-action
                          execution :open :url "https://example.com")))
             (is (eq :open (getf result :action)))
             (is (string= "browser-session-1" (getf result :session-id)))))
      (advanced-execution-close execution))
    (let ((span (m31-span-by-name collector "execution.browser"))
          (metric (m31-metric-by-name collector "execution.operations")))
      (is (not (null span)))
      (is (eq :ok (getf span :status)))
      (is (string= "browser" (getf (getf span :attributes) :execution.kind)))
      (is (not (null metric)))
      (is (= 1 (getf metric :value)))))
  (let* ((collector (make-telemetry-collector))
         (definition (make-tool-definition
                      :id :echo
                      :description "Echo."
                      :parameters (list (make-tool-parameter
                                         :name :text :type 'string
                                         :required-p t))))
         (executor (make-standalone-tool-executor
                    :handlers (list :echo
                                    (lambda (arguments execution-context)
                                      (declare (ignore execution-context))
                                      (format nil "echo:~A" (getf arguments :text))))))
         (context (make-effect-context))
         (execution-context (make-tool-execution-context
                             :context context
                             :definition definition))
         (call (make-tool-call :id "c1" :name :echo :arguments '(:text "hi"))))
    (with-telemetry-collector (collector)
      (is (string= "echo:hi" (execute-tool-call executor call execution-context))))
    (let ((span (m31-span-by-name collector "tool.execute"))
          (metric (m31-metric-by-name collector "tool.executions")))
      (is (not (null span)))
      (is (eq :ok (getf span :status)))
      (is (string= "echo" (getf (getf span :attributes) :tool.id)))
      (is (not (null metric)))
      (is (= 1 (getf metric :value))))))

(test m31-observability-otlp-telemetry-bridge
  (let* ((transport (make-instance 'm31-mock-transport))
         (otlp (make-otlp-exporter :endpoint "http://localhost:4318"
                                   :transport transport
                                   :service-name "m31-test"))
         (bridge (make-otlp-telemetry-exporter :exporter otlp))
         (collector (make-telemetry-collector :exporters (list bridge)))
         (context (make-telemetry-context :correlation-id "otlp-corr")))
    (with-telemetry-collector (collector)
      (with-telemetry-context (context)
        (call-with-telemetry-span
         "unit.span" :internal
         (lambda ()
           (record-telemetry-metric
            (make-telemetry-metric :name "unit.metric" :kind :counter
                                   :value 2 :attributes (list :unit :test)))
           (record-telemetry-log
            (make-telemetry-log :level :info :message "unit log"
                                :attributes (list :unit :test)))
           :ok)
         :attributes (list :unit :test))))
    (let ((summary (telemetry-collector-flush collector)))
      (is (getf summary :ok))
      (is (= 3 (length (m31-transport-requests transport))))
      (let ((urls (mapcar #'http-request-url (reverse (m31-transport-requests transport))))
            (bodies (mapcar #'http-request-body
                            (reverse (m31-transport-requests transport)))))
        (is (some (lambda (url) (search "/v1/traces" url)) urls))
        (is (some (lambda (url) (search "/v1/metrics" url)) urls))
        (is (some (lambda (url) (search "/v1/logs" url)) urls))
        (is (some (lambda (body) (search "unit.span" body)) bodies))
        (is (some (lambda (body) (search "unit.metric" body)) bodies))
        (is (some (lambda (body) (search "unit log" body)) bodies))))
    (let ((direct-payload (otlp-telemetry-span-payload
                           otlp
                           (telemetry-collector-spans collector)))
          (metric-payload (otlp-telemetry-metrics-payload
                           otlp
                           (telemetry-collector-metrics collector)))
          (log-payload (otlp-telemetry-logs-payload
                        otlp
                        (telemetry-collector-logs collector))))
      (is (search "resourceSpans" (json-encode direct-payload)))
      (is (search "resourceMetrics" (json-encode metric-payload)))
      (is (search "resourceLogs" (json-encode log-payload))))
    (let ((health (telemetry-exporter-health bridge)))
      (is (getf health :ok))
      (is (eq :otlp-telemetry-exporter (getf health :type)))
      (is (string= "http://localhost:4318" (getf health :endpoint))))
    (let ((shutdown (telemetry-collector-shutdown collector)))
      (is (getf shutdown :closed-p)))))

(test m31-runtime-installs-model-gateway
  (let* ((provider (m31-make-provider :id :m31 :responses (list "hello")))
         (context (m31-context provider))
         (config (make-runtime-config
                  :workspace-root (uiop:getcwd)
                  :workspace-directory (uiop:getcwd)))
         (runtime (make-runtime
                   :context context
                   :config config
                   :service-registry
                   (make-test-runtime-services
                    context config :start-managers nil))))
    (unwind-protect
         (progn
           (is (typep (runtime-model-gateway runtime) 'model-gateway))
           (is (eq (runtime-model-gateway runtime) (context-model-gateway context)))
           (is (getf (getf (runtime-diagnostics runtime) :model-gateway) :ok))
           (is (getf (getf (runtime-effective-config runtime) :model-gateway) :ok)))
      (runtime-close runtime))
    (is (eq :closed (gateway-state (runtime-model-gateway runtime))))))

(test m31-gateway-validates-extended-multimodal-block-capabilities
  (let* ((provider (m31-make-provider
                    :id :cap-limited
                    :responses (list "ok")
                    :capabilities
                    (list (make-model-capability
                           :model "m"
                           :supports-images-p t
                           :supports-files-p t
                           :supports-audio-p nil
                           :supports-video-p nil
                           :supports-documents-p nil))))
         (context (m31-context provider))
         (gateway (m31-gateway context)))
    (dolist (pair (list (cons :documents
                              (make-document-block "attachment://doc"
                                                   :filename "doc.pdf"))
                        (cons :audio
                              (make-audio-block "attachment://audio"
                                                :format "wav"))
                        (cons :video
                              (make-video-block
                               (list (make-video-frame
                                      0 (make-image-block "attachment://frame")))))))
      (handler-case
          (progn
            (gateway-complete
             gateway
             (make-completion-request
              :model "m"
              :messages (list (make-user-message-from-blocks
                               (list (cdr pair)))))
             :provider-id :cap-limited)
            (fail "Expected MODEL-CAPABILITY-ERROR for ~S." (car pair)))
        (model-capability-error (condition)
          (is (eq (car pair) (model-capability-error-feature condition)))
          (is (eq :unsupported-capability (provider-error-code condition))))))
    (gateway-close gateway)))

(test m31-context-model-gateway-requires-explicit-installation
  (let ((context (make-effect-context)))
    (signals model-gateway-missing (context-model-gateway context))
    (is (null (context-resolve-service context :model-gateway)))
    (let ((gateway (install-default-model-gateway context :name "standalone-test")))
      (is (typep gateway 'model-gateway))
      (is (eq gateway (context-model-gateway context)))
      (is (string= "standalone-test" (model-gateway-name gateway)))))
  (let ((context (make-effect-context)))
    (ailh-kernel:context-install-service context :model-gateway :not-a-gateway)
    (signals model-gateway-error (context-model-gateway context))))
