(in-package #:ailh-tests)

(in-suite :ailh-llm-contract)

(defclass rfc-contract-capability-provider (fake-provider)
  ((capability :initarg :capability
               :reader rfc-contract-provider-capability)))

(defmethod provider-model-capabilities ((provider rfc-contract-capability-provider))
  (list (rfc-contract-provider-capability provider)))

(defmethod provider-model-capability ((provider rfc-contract-capability-provider) model)
  (let ((capability (rfc-contract-provider-capability provider)))
    (and (string= model (model-capability-model capability)) capability)))

(test rfc0006-message-ir-contracts
  (let ((message (make-user-message "hello"
                                    :id "msg-1"
                                    :name :user
                                    :metadata '(:conversation-id "c1")
                                    :extensions '(:vendor (:opaque 1)))))
    (is (string= "msg-1" (message-id message)))
    (is (eq :user (message-role message)))
    (is (eq :user (message-name message)))
    (is (equal '(:conversation-id "c1") (message-metadata message)))
    (is (equal '(:vendor (:opaque 1)) (message-extensions message)))
    (is (string= "hello" (message-content message))))
  (let* ((original (make-user-message "copy"
                                      :metadata '(:nested (:a 1))
                                      :extensions '(:x (:y 2))))
         (copied (freeze-message original)))
    (is (equal (message-metadata original) (message-metadata copied)))
    (is (equal (message-extensions original) (message-extensions copied)))
    (is (not (eq original copied))))
  (signals invalid-llm-message
    (make-message :bogus "content"))
  (signals invalid-llm-message
    (make-user-message "bad" :metadata :not-a-plist)))

(test rfc0006-content-block-contracts
  (let* ((text (make-text-block "hi"
                                :metadata '(:source :prompt)
                                :extensions '(:vendor (:index 2))))
         (copy (copy-content-block text)))
    (is (equal '(:source :prompt) (content-block-metadata text)))
    (is (equal '(:vendor (:index 2)) (content-block-extensions text)))
    (is (equal (content-block-metadata text) (content-block-metadata copy)))
    (is (equal (content-block-extensions text) (content-block-extensions copy)))
    (is (not (eq text copy))))
  (let ((tool-result (make-tool-result-block :tool-call-id "c1" :name :echo
                                             :content "done"
                                             :metadata '(:duration 1)
                                             :extensions '(:provider (:raw t)))))
    (is (equal '(:duration 1) (tool-result-block-metadata tool-result)))
    (is (equal '(:duration 1) (content-block-metadata tool-result)))
    (is (equal '(:provider (:raw t)) (content-block-extensions tool-result))))
  (signals invalid-llm-message
    (make-user-message "bad" :content-blocks (list :not-a-block))))

(test rfc0006-model-request-contracts
  (let* ((tool (make-tool-definition :id :echo :description "Echo."))
         (request (make-model-request
                   :id "req-1"
                   :model "m1"
                   :messages (list (make-user-message "hello"))
                   :tools (list tool)
                   :tool-choice :required
                   :response-format '(:json-schema (:type "object"))
                   :sampling '(:temperature 0.2 :top-p 0.9 :seed 7)
                   :limits '(:max-output-tokens 100 :max-input-tokens 500
                             :timeout 2 :max-retries 1 :max-cost 0.5
                             :max-tool-calls 3)
                   :modalities '(:text)
                   :metadata '(:data-classification :internal)
                   :extensions '(:vendor (:flag t)))))
    (is (typep request 'model-request))
    (is (typep request 'completion-request))
    (is (string= "req-1" (request-id request)))
    (is (string= "m1" (model-request-model request)))
    (is (eq :required (request-tool-choice request)))
    (is (equal '(:json-schema (:type "object")) (request-response-format request)))
    (is (equal '(:temperature 0.2 :top-p 0.9 :seed 7) (request-sampling request)))
    (is (= 100 (getf (request-limits request) :max-output-tokens)))
    (is (equal '(:text) (request-modalities request)))
    (is (equal '(:data-classification :internal) (request-metadata request)))
    (is (equal '(:vendor (:flag t)) (request-extensions request)))
    (let ((frozen (freeze-completion-request request)))
      (is (string= (request-id request) (request-id frozen)))
      (is (equal (request-sampling request) (request-sampling frozen)))
      (is (equal (request-limits request) (request-limits frozen)))
      (is (equal (request-modalities request) (request-modalities frozen)))
      (is (equal (request-metadata request) (request-metadata frozen)))
      (is (equal (request-extensions request) (request-extensions frozen))))))

(test rfc0006-model-request-validation-contracts
  (let ((messages (list (make-user-message "hello"))))
    (signals invalid-completion-request
      (make-model-request :model "m" :messages messages
                          :tool-choice '(:tool)))
    (signals invalid-completion-request
      (make-model-request :model "m" :messages messages
                          :response-format :xml))
    (signals invalid-completion-request
      (make-model-request :model "m" :messages messages
                          :sampling '(:temperature 3)))
    (signals invalid-completion-request
      (make-model-request :model "m" :messages messages
                          :sampling '(:top-p 1.5)))
    (signals invalid-completion-request
      (make-model-request :model "m" :messages messages
                          :sampling '(:unknown-parameter 1)))
    (signals invalid-completion-request
      (make-model-request :model "m" :messages messages
                          :limits '(:max-output-tokens 0)))
    (signals invalid-completion-request
      (make-model-request :model "m" :messages messages
                          :limits '(:timeout 0)))
    (signals invalid-completion-request
      (make-model-request :model "m" :messages messages
                          :modalities '(:hologram)))))

(test rfc0006-model-response-and-usage-contracts
  (let* ((usage (make-token-usage :input-tokens 10
                                  :output-tokens 5
                                  :cached-input-tokens 3
                                  :reasoning-tokens 2
                                  :audio-input-tokens 1
                                  :audio-output-tokens 4
                                  :image-input-tokens 6
                                  :estimated-p nil))
         (response (make-model-response
                    :id "resp-1"
                    :provider :fake
                    :model "m1"
                    :message (make-assistant-message "done")
                    :finish-reason :content-filter
                    :usage usage
                    :latency 0.25
                    :metadata '(:trace "t1")
                    :extensions '(:provider-finish-reason "content_filter"))))
    (is (typep response 'model-response))
    (is (typep response 'completion-response))
    (is (string= "resp-1" (response-id response)))
    (is (eq :fake (response-provider response)))
    (is (eq :fake (model-response-provider-id response)))
    (is (string= "m1" (model-response-model response)))
    (is (eq :content-filter (model-response-finish-reason response)))
    (is (= 10 (token-usage-input-tokens usage)))
    (is (= 5 (token-usage-output-tokens usage)))
    (is (= 3 (token-usage-cached-input-tokens usage)))
    (is (= 2 (token-usage-reasoning-tokens usage)))
    (is (= 1 (token-usage-audio-input-tokens usage)))
    (is (= 4 (token-usage-audio-output-tokens usage)))
    (is (= 6 (token-usage-image-input-tokens usage)))
    (is (eq nil (token-usage-estimated-p usage)))
    (is (= 15 (token-usage-total-tokens usage)))
    (is (= 0.25 (response-latency response)))
    (is (equal '(:trace "t1") (response-metadata response)))
    (is (equal '(:provider-finish-reason "content_filter")
               (response-extensions response))))
  (dolist (reason +model-finish-reasons+)
    (is (eq reason
            (response-finish-reason
             (make-model-response :id "r" :provider :p :model "m"
                                  :message (make-assistant-message "")
                                  :finish-reason reason)))))
  (signals invalid-completion-response
    (make-model-response :message (make-assistant-message "x")
                         :model "m"
                         :finish-reason :max-tokens)))

(test rfc0006-stream-event-contracts
  (let* ((start (make-stream-start :provider-id :fake :model "m1"
                                   :request-id "req-1" :sequence 0 :timestamp 1.0
                                   :metadata '(:attempt 1)))
         (message-start (make-message-start :message-id "msg-1" :role :assistant
                                            :request-id "req-1" :sequence 1))
         (content-start (make-content-start 0 :text :request-id "req-1" :sequence 2))
         (delta (make-text-delta "hi" :block-index 0 :request-id "req-1" :sequence 3))
         (tool-start (make-tool-call-start "c1" :echo :request-id "req-1" :sequence 4))
         (tool-delta (make-tool-call-delta :block-index 1 :tool-call-id "c1"
                                           :tool-call-name :echo
                                           :arguments-delta '(:text "x")
                                           :request-id "req-1" :sequence 5))
         (tool-complete (make-tool-call-complete
                         (make-tool-call :id "c1" :name :echo :arguments '(:text "x"))
                         :request-id "req-1" :sequence 6))
         (audio (make-audio-delta "AQID" :mime-type "audio/mpeg"
                                  :request-id "req-1" :sequence 7))
         (transcript (make-audio-transcript-delta "spoken"
                                                  :request-id "req-1" :sequence 8))
         (frame (make-video-frame-event
                 (make-video-frame 1.0 (make-image-block "artifact://frame"))
                 :request-id "req-1" :sequence 9))
         (message-end (make-message-end :message-id "msg-1" :finish-reason :stop
                                        :request-id "req-1" :sequence 10))
         (content-end (make-content-end 0 :text :request-id "req-1" :sequence 11))
         (usage-update (make-usage-update
                        (make-token-usage :input-tokens 1 :output-tokens 2)
                        :request-id "req-1" :sequence 12))
         (end (make-stream-finish :finish-reason :stop
                                  :request-id "req-1" :sequence 13))
         (error-event (make-stream-finish
                       :finish-reason :error
                       :error (make-provider-error :timeout :fake)
                       :request-id "req-1" :sequence 14))
         (cancelled (make-stream-finish :finish-reason :cancelled
                                        :request-id "req-1" :sequence 15)))
    (is (string= "req-1" (event-request-id start)))
    (is (= 0 (event-sequence start)))
    (is (= 1.0 (event-timestamp start)))
    (is (equal '(:attempt 1) (event-metadata start)))
    (is (equal '(:stream-start :message-start :content-start :text-delta
                 :tool-call-start :tool-call-delta :tool-call-complete
                 :audio-delta :audio-transcript-delta :video-frame :message-end
                 :content-end :usage-update :stream-end :stream-error
                 :stream-cancelled)
               (mapcar #'stream-event-kind
                       (list start message-start content-start delta tool-start
                             tool-delta tool-complete audio transcript frame
                             message-end content-end usage-update end error-event
                             cancelled))))
    (is (typep start 'stream-start))
    (is (typep message-start 'message-start))
    (is (typep content-start 'content-start))
    (is (typep content-start 'block-start))
    (is (typep delta 'text-delta-event))
    (is (string= "hi" (event-text delta)))
    (is (typep tool-start 'tool-call-start))
    (is (typep tool-delta 'tool-call-delta-event))
    (is (string= "c1" (event-tool-call-id tool-delta)))
    (is (typep tool-complete 'tool-call-complete))
    (is (typep audio 'audio-delta))
    (is (typep transcript 'audio-transcript-delta))
    (is (typep frame 'video-frame-event))
    (is (typep usage-update 'usage-update-event))
    (is (= 1 (token-usage-input-tokens (event-usage usage-update))))
    (is (typep end 'stream-end))
    (is (typep error-event 'stream-error-event))
    (is (typep (event-error error-event) 'provider-timeout-error))
    (is (typep cancelled 'stream-cancelled))
    (is (typep content-end 'content-end))
    (is (typep content-end 'block-end)))
  (signals invalid-stream-event
    (make-stream-start :provider-id "not-a-symbol"))
  (signals invalid-stream-event
    (make-message-start :message-id ""))
  (signals invalid-stream-event
    (make-content-start -1 :text))
  (signals invalid-stream-event
    (make-tool-call-start "" :echo))
  (signals invalid-stream-event
    (make-stream-finish :finish-reason :error))
  (signals invalid-stream-event
    (make-stream-finish :finish-reason :stop
                        :error (make-provider-error :timeout :fake))))

(test rfc0006-stream-interface-and-envelope-contracts
  (let* ((provider (make-fake-provider
                    :id :fake
                    :stream-responses (list (list :deltas (list "a" "b")
                                                  :request-id "req-stream"))))
         (stream (provider-stream provider
                                  (make-model-request
                                   :id "req-stream"
                                   :model "m"
                                   :messages (list (make-user-message "go")))))
         (events '()))
    (is (typep stream 'model-stream))
    (loop for event = (stream-next stream)
          while event do (push event events))
    (setf events (nreverse events))
    (is (eq :stream-start (stream-event-kind (first events))))
    (is (typep (car (last events)) 'stream-end))
    (is (equal (loop for index below (length events) collect index)
               (mapcar #'stream-event-sequence events)))
    (is (every (lambda (event)
                 (string= "req-stream" (event-request-id event)))
               events))
    (is (every (lambda (event)
                 (not (null (event-timestamp event))))
               events))
    (close-stream stream))
  (let* ((provider (make-fake-provider
                    :id :fake
                    :stream-responses (list (list :deltas (list "a")))))
         (stream (provider-stream provider (make-test-request))))
    (cancel-stream stream :reason "test")
    (is (null (stream-next stream)))))

(test rfc0006-error-category-and-condition-contracts
  (dolist (entry '((:authentication provider-authentication-error :authentication)
                   (:authorization provider-authorization-error :authorization)
                   (:invalid-request provider-invalid-request-error :invalid-request)
                   (:unsupported-capability provider-unsupported-capability-error :unsupported-capability)
                   (:rate-limit provider-rate-limit-error :rate-limit)
                   (:quota-exceeded provider-quota-exceeded-error :quota-exceeded)
                   (:context-overflow provider-context-overflow-error :context-length)
                   (:transient provider-transient-error :provider-unavailable)
                   (:provider-unavailable provider-unavailable-error :provider-unavailable)
                   (:timeout provider-timeout-error :provider-timeout)
                   (:transport provider-transport-error :transport)
                   (:server-error provider-server-error :server-error)
                   (:content-filter provider-content-filter-error :content-filter)
                   (:parse-error provider-parse-error :parse-error)
                   (:unexpected provider-unexpected-error :internal)))
    (let ((condition (make-provider-error (first entry) :fake)))
      (is (typep condition (second entry)))
      (is (member (model-error-category condition) +model-error-categories+))
      (is (eq (third entry) (model-error-category condition)))
      (is (eq (first entry) (provider-error-kind condition)))))
  (let ((cancelled (make-provider-error :cancelled :fake))
        (quota (make-provider-error :quota-exceeded :fake :retry-after 2.5)))
    (is (eq :cancelled (model-error-category cancelled)))
    (is (= 2.5 (provider-rate-limit-error-retry-after quota)))
    (is (eq :quota-exceeded (model-error-category quota))))
  (is (eq :internal (model-error-category (make-condition 'simple-error)))))

(test rfc0006-http-status-and-retry-contracts
  (flet ((status (code) (map-provider-status :fake code)))
    (is (typep (status 401) 'provider-authentication-error))
    (is (eq :authentication (model-error-category (status 401))))
    (is (typep (status 403) 'provider-authorization-error))
    (is (eq :authorization (model-error-category (status 403))))
    (is (typep (status 402) 'provider-quota-exceeded-error))
    (is (eq :quota-exceeded (model-error-category (status 402))))
    (is (typep (status 408) 'provider-timeout-error))
    (is (typep (status 504) 'provider-timeout-error))
    (is (eq :provider-timeout (model-error-category (status 408))))
    (is (typep (status 429) 'provider-rate-limit-error))
    (is (eq :rate-limit (model-error-category (status 429))))
    (is (typep (status 500) 'provider-server-error))
    (is (eq :server-error (model-error-category (status 500))))
    (is (typep (status 502) 'provider-unavailable-error))
    (is (typep (status 503) 'provider-unavailable-error))
    (is (typep (status 529) 'provider-unavailable-error))
    (is (eq :provider-unavailable (model-error-category (status 503))))
    (is (typep (status 413) 'provider-context-overflow-error))
    (is (eq :context-length (model-error-category (status 413))))
    (is (typep (status 400) 'provider-invalid-request-error))
    (is (typep (status 302) 'provider-error)))
  (let ((default (make-retry-policy))
        (jittered (make-retry-policy :jitter :equal :base-delay 1.0))
        (filtered (make-retry-policy :retryable-errors '(:transient))))
    (is (eq :none (retry-policy-jitter default)))
    (is (eq t (retry-policy-respect-retry-after default)))
    (is (equal '(:transient) (retry-policy-retryable-errors filtered)))
    (is (approx= 1.0 (retry-policy-jittered-delay jittered 1 :random-function (lambda (x) x))))
    (signals invalid-retry-policy (make-retry-policy :jitter :bogus))
    (signals invalid-retry-policy (make-retry-policy :retryable-errors '(:transient 3))))
  (let ((sleeps (make-sleep-log))
        (attempts 0))
    (is (eq :ok
            (call-with-retry
             :fake
             (lambda ()
               (incf attempts)
               (if (= attempts 1)
                   (error (make-provider-error :rate-limit :fake :retry-after 9))
                   :ok))
             :policy (make-retry-policy :max-attempts 2 :base-delay 0.25
                                        :respect-retry-after nil)
             :sleep-function (lambda (delay) (log-sleep sleeps delay)))))
    (is (equal '(0.25) (coerce sleeps 'list)))))

(test rfc0006-capability-negotiation-contracts
  (let* ((capability (make-model-capability
                      :model "m1"
                      :context-window 1000
                      :max-output-tokens 100
                      :supports-tools-p t
                      :supports-tool-choice-p t
                      :supports-structured-output-p t
                      :supports-images-p t
                      :input-modality-support '(:image :transformed)
                      :output-modalities '(:text :image)
                      :output-modality-support '(:image :native)
                      :sampling-parameters '(:temperature :top-p))))
    (is (typep capability 'model-capabilities))
    (is (eq :transformed (model-capability-modality-support capability :image :direction :input)))
    (is (eq :native (model-capability-modality-support capability :image :direction :output)))
    (is (eq :unsupported (model-capability-modality-support capability :audio :direction :output)))
    (is (eq :unsupported (model-capability-modality-support capability :video :direction :input)))
    (is (eq t (capabilities-tool-calling capability)))
    (is (eq t (capabilities-structured-output capability)))
    (is (eq t (capabilities-streaming capability)))
    (is (= 1000 (capabilities-context-window capability)))
    (is (= 100 (capabilities-max-output-tokens capability)))
    (is (equal '(:text :image) (capabilities-output-modalities capability)))
    (is (model-capability-feature-p capability :structured-output))
    (is (eq t (validate-model-request capability (make-test-request)))))
  (let* ((capability (make-model-capability
                      :model "m"
                      :context-window 100
                      :max-output-tokens 10
                      :supports-tools-p t
                      :supports-images-p t
                      :input-modality-support '(:image :unsupported)
                      :sampling-parameters '(:temperature))))
    (flet ((request (&rest keys)
             (apply #'make-model-request :model "m"
                                         :messages (list (make-user-message "hi"))
                                         keys)))
      (signals model-capability-error
        (validate-model-request capability (request :response-format :json)))
      (signals model-capability-error
        (validate-model-request
         capability
         (request :tools (list (make-tool-definition :id :echo :description "Echo."))
                  :tool-choice :required)))
      (signals model-capability-error
        (validate-model-request capability (request :sampling '(:seed 1))))
      (signals model-capability-error
        (validate-model-request capability (request :modalities '(:image))))
      (signals model-capability-error
        (validate-model-request capability (request :limits '(:max-output-tokens 11))))
      (signals model-capability-error
        (validate-model-request capability (request :limits '(:max-input-tokens 101))))
      (signals model-capability-error
        (validate-model-request
         capability
         (make-model-request
          :model "m"
          :messages (list (make-user-message "hi"
                                             :content-blocks
                                             (list (make-image-block "artifact://img")))))))))
  (let* ((capability (make-model-capability
                      :model "m"
                      :supports-structured-output-p t))
         (request (make-model-request
                   :model "m"
                   :messages (list (make-user-message "hi"))
                   :response-format :json)))
    (is (eq t (validate-model-request capability request)))))

(test rfc0006-gateway-capability-validation
  (let* ((capability (make-model-capability
                      :model "m"
                      :context-window 1000
                      :max-output-tokens 100
                      :supports-tools-p nil))
         (provider (make-instance 'rfc-contract-capability-provider
                                  :id :capability-fake
                                  :capability capability
                                  :responses (list "should-not-run")))
         (context (make-context)))
    (install-provider-registry context (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    (let ((condition (handler-case
                         (progn
                           (complete-with-context
                            context :capability-fake
                            (make-model-request
                             :model "m"
                             :messages (list (make-user-message "hi"))
                             :response-format :json))
                           nil)
                       (model-capability-error (c) c))))
      (is (not (null condition)))
      (is (eq :unsupported-capability (provider-error-code condition))))
    (is (null (fake-provider-calls provider))))
  (let* ((provider (make-fake-provider :id :fake))
         (capabilities (provider-capabilities provider)))
    (is (null capabilities))
    (is (eq :healthy (provider-health provider)))))

(test rfc0006-routing-fallback-preserves-request
  (let* ((first (make-fake-provider
                 :id :first
                 :responses (list (make-provider-error :timeout :first))))
         (second (make-fake-provider :id :second :responses (list "ok")))
         (target-registry (make-provider-registry :providers (list first second)))
         (route (make-routing-provider
                 :id :route
                 :registry target-registry
                 :targets (list (make-model-route-target :provider-id :first :model "m1")
                                (make-model-route-target :provider-id :second :model "m2"))
                 :fallback-on '(:timeout)))
         (gateway (make-model-gateway
                   :provider-registry
                   (make-provider-registry :providers (list route first second))
                   :middleware nil))
         (request (make-model-request
                   :request-id "req-fallback"
                   :model "m0"
                   :messages (list (make-user-message "hi"))
                   :tool-choice :required
                   :response-format :json
                   :sampling '(:temperature 0.2 :top-p 0.9)
                   :limits '(:max-output-tokens 50 :timeout 2)
                   :modalities '(:text)
                   :metadata '(:data-classification :internal)
                   :extensions '(:vendor (:mode :fast)))))
    (gateway-complete gateway request :provider-id :route :retry-policy nil)
    (let ((forwarded (getf (first (fake-provider-calls second)) :request)))
      (is (string= "req-fallback" (request-id forwarded)))
      (is (string= "m2" (model-request-model forwarded)))
      (is (eq :required (request-tool-choice forwarded)))
      (is (eq :json (request-response-format forwarded)))
      (is (equal '(:temperature 0.2 :top-p 0.9) (request-sampling forwarded)))
      (is (equal '(:max-output-tokens 50 :timeout 2) (request-limits forwarded)))
      (is (equal '(:text) (request-modalities forwarded)))
      (is (equal '(:data-classification :internal) (request-metadata forwarded)))
      (is (equal '(:vendor (:mode :fast)) (request-extensions forwarded))))))
