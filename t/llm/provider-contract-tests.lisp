(in-package #:ailh-tests)

(in-suite :ailh-llm-provider-contract)

;;; Offline recorded provider contract fixtures

(defun %pc-fixture-path (name)
  (merge-pathnames (format nil "t/fixtures/providers/~A.sexp" name)
                   (m19-repo-root)))

(defun %pc-load-fixture (name)
  (with-open-file (stream (%pc-fixture-path name)
                          :direction :input
                          :external-format :utf-8)
    (let ((*read-eval* nil)
          (*package* (find-package :keyword)))
      (let ((fixture (read stream nil nil)))
        (unless (and (listp fixture) (getf fixture :cases))
          (error "Invalid provider fixture ~A." name))
        fixture))))

(defun %pc-case (fixture name)
  (or (find name (getf fixture :cases)
            :key (lambda (case) (getf case :name))
            :test #'eq)
      (error "Provider fixture is missing case ~S." name)))

(defun %pc-write-case (case stream)
  (let ((status (getf case :status 200))
        (headers (getf case :headers))
        (body (getf case :body))
        (sse (getf case :sse)))
    (if sse
        (progn
          (mock-write-sse-headers stream :status status :headers headers)
          (dolist (payload sse)
            (if (and (consp payload) (getf payload :data))
                (mock-sse-event stream (getf payload :data)
                                :event (getf payload :event))
                (mock-sse-event stream payload))))
        (mock-write-response stream :status status :headers headers
                             :body (or body "")))))

(defun %pc-fixture-handler (case)
  (lambda (request stream)
    (declare (ignore request))
    (%pc-write-case case stream)))

(defun %pc-anthropic-provider (server)
  (make-anthropic-provider
   :id :anthropic-test
   :base-url (mock-server-url server)
   :endpoint "/messages"
   :model "claude-sonnet-4-20250514"
   :credential-reference (%test-credential-reference)
   :credential-provider (%test-credential-provider)
   :transport (make-curl-http-transport)))

(defun %pc-gemini-provider (server &key (model "gemini-2.0-flash") timeout idle-timeout)
  (apply #'make-gemini-provider
         (append
          (list :id :gemini-test
                :base-url (mock-server-url server)
                :endpoint "/models"
                :model model
                :credential-reference (%test-credential-reference)
                :credential-provider (%test-credential-provider)
                :transport (make-curl-http-transport))
          (when timeout (list :timeout timeout))
          (when idle-timeout (list :idle-timeout idle-timeout)))))

(defun %pc-provider-constructors ()
  (list
   (cons "openai-compatible"
         (lambda (server &key timeout idle-timeout)
           (let ((args (list :server server)))
             (when timeout (setf args (append args (list :timeout timeout))))
             (when idle-timeout
               (setf args (append args (list :idle-timeout idle-timeout))))
             (apply #'%openai-provider args))))
   (cons "deepseek"
         (lambda (server &key timeout idle-timeout)
           (let ((args (list :server server)))
             (when timeout (setf args (append args (list :timeout timeout))))
             (when idle-timeout
               (setf args (append args (list :idle-timeout idle-timeout))))
             (apply #'%deepseek-provider args))))
   (cons "anthropic"
         (lambda (server &key timeout idle-timeout)
           (make-anthropic-provider
            :id :anthropic-test
            :base-url (mock-server-url server)
            :endpoint "/messages"
            :model "claude-sonnet-4-20250514"
            :credential-reference (%test-credential-reference)
            :credential-provider (%test-credential-provider)
            :transport (make-curl-http-transport)
            :timeout (or timeout 60)
            :idle-timeout (or idle-timeout 30))))
   (cons "gemini"
         (lambda (server &key timeout idle-timeout)
           (%pc-gemini-provider server :timeout timeout :idle-timeout idle-timeout)))))

(test provider-contract-recorded-complete-fixtures
  ;; OpenAI-compatible recorded fixture.
  (let* ((fixture (%pc-load-fixture "openai-compatible"))
         (case (%pc-case fixture :complete)))
    (with-mock-server (server (%pc-fixture-handler case))
      (let* ((provider (%openai-provider :server server))
             (response (provider-complete
                        provider (%test-request :provider-model "gpt-test")))
             (recorded (first (mock-server-requests server)))
             (wire (%request-json recorded))
             (message (completion-response-message response))
             (blocks (message-content-blocks message)))
        (is (string= "/chat/completions" (getf recorded :path)))
        (is (string= (concatenate 'string "Bearer " (%test-secret))
                     (%find-header (getf recorded :headers) "authorization")))
        (is (string= "gpt-test" (%json-get wire "model")))
        (is (eq :tool-calls (completion-response-finish-reason response)))
        (is (string= "fixture answer" (message-content message)))
        (is (string= "fixture plan" (reasoning-block-text (first blocks))))
        (is (equal '(:reasoning :text :tool-call)
                   (mapcar #'content-block-kind blocks)))
        (is (= 11 (token-usage-prompt-tokens (completion-response-usage response))))
        (is (= 7 (token-usage-completion-tokens (completion-response-usage response))))
        (is (= 18 (token-usage-total-tokens (completion-response-usage response))))
        (let ((call (first (message-tool-calls message))))
          (is (string= "call_fixture_1" (tool-call-id call)))
          (is (eq :echo (tool-call-name call)))
          (is (equal '(:text "hi") (tool-call-arguments call)))))))
  ;; DeepSeek and Anthropic Messages fixtures share the protocol contract.
  (dolist (spec '(("deepseek" "deepseek-chat" "/v1/messages" :deepseek)
                  ("anthropic" "claude-sonnet-4-20250514" "/messages" :anthropic)))
    (destructuring-bind (fixture-name model expected-path expected-kind) spec
      (let* ((fixture (%pc-load-fixture fixture-name))
             (case (%pc-case fixture :complete)))
        (with-mock-server (server (%pc-fixture-handler case))
          (let* ((provider (if (eq expected-kind :deepseek)
                               (%deepseek-provider :server server)
                               (%pc-anthropic-provider server)))
                 (response (provider-complete
                            provider (%test-request :provider-model model)))
                 (recorded (first (mock-server-requests server)))
                 (wire (%request-json recorded))
                 (message (completion-response-message response))
                 (blocks (message-content-blocks message)))
            (is (string= expected-path (getf recorded :path)))
            (is (string= (%test-secret)
                         (%find-header (getf recorded :headers) "x-api-key")))
            (is (string= "2023-06-01"
                         (%find-header (getf recorded :headers) "anthropic-version")))
            (is (string= model (%json-get wire "model")))
            (is (eq expected-kind (getf (provider-config-summary provider) :kind)))
            (is (eq :tool-calls (completion-response-finish-reason response)))
            (is (string= "fixture answer" (message-content message)))
            (is (string= "fixture plan" (reasoning-block-text (first blocks))))
            (is (= 12 (token-usage-prompt-tokens (completion-response-usage response))))
            (is (= 6 (token-usage-completion-tokens (completion-response-usage response))))
            (is (= 18 (token-usage-total-tokens (completion-response-usage response))))
            (let ((call (first (message-tool-calls message))))
              (is (string= "call_fixture_1" (tool-call-id call)))
              (is (eq :echo (tool-call-name call)))
              (is (equal '(:text "hi") (tool-call-arguments call)))))))))
  ;; Gemini recorded fixture.
  (let* ((fixture (%pc-load-fixture "gemini"))
         (case (%pc-case fixture :complete)))
    (with-mock-server (server (%pc-fixture-handler case))
      (let* ((provider (%pc-gemini-provider server))
             (response (provider-complete
                        provider (%test-request :provider-model "gemini-2.0-flash")))
             (recorded (first (mock-server-requests server)))
             (wire (%request-json recorded))
             (message (completion-response-message response))
             (blocks (message-content-blocks message)))
        (is (string= "/models/gemini-2.0-flash:generateContent"
                     (getf recorded :path)))
        (is (string= (%test-secret)
                     (%find-header (getf recorded :headers) "x-goog-api-key")))
        (is (string= "user" (%json-get wire "contents" 0 "role")))
        (is (string= "hello" (%json-get wire "contents" 0 "parts" 0 "text")))
        (is (string= "be brief"
                     (%json-get wire "systemInstruction" "parts" 0 "text")))
        (is (string= "echo"
                     (%json-get wire "tools" 0 "functionDeclarations" 0 "name")))
        (is (= 0.25 (%json-get wire "generationConfig" "temperature")))
        (is (= 128 (%json-get wire "generationConfig" "maxOutputTokens")))
        (is (eq :tool-calls (completion-response-finish-reason response)))
        (is (string= "fixture answer" (message-content message)))
        (is (equal '(:reasoning :text :tool-call)
                   (mapcar #'content-block-kind blocks)))
        (is (string= "fixture plan" (reasoning-block-text (first blocks))))
        (is (= 8 (token-usage-prompt-tokens (completion-response-usage response))))
        (is (= 5 (token-usage-completion-tokens (completion-response-usage response))))
        (is (= 13 (token-usage-total-tokens (completion-response-usage response))))
        (let ((call (first (message-tool-calls message))))
          (is (string= "call_fixture_g1" (tool-call-id call)))
          (is (eq :echo (tool-call-name call)))
          (is (equal '(:text "hi") (tool-call-arguments call))))))))

(test provider-contract-recorded-stream-fixtures
  ;; OpenAI-compatible recorded SSE fixture.
  (let* ((fixture (%pc-load-fixture "openai-compatible"))
         (case (%pc-case fixture :stream)))
    (with-mock-server (server (%pc-fixture-handler case))
      (let* ((provider (%openai-provider :server server))
             (request (%test-request :provider-model "gpt-test"))
             (accumulator (collect-llm-stream-accumulator
                           (provider-stream provider request)))
             (recorded (first (mock-server-requests server)))
             (wire (%request-json recorded))
             (kinds (mapcar #'stream-event-kind
                            (assistant-stream-accumulator-events accumulator))))
        (is (string= "/chat/completions" (getf recorded :path)))
        (is (string= "text/event-stream"
                     (%find-header (getf recorded :headers) "accept")))
        (is (eq :true (%json-get wire "stream")))
        (is (eq :true (%json-get wire "stream_options" "include_usage")))
        (is (assistant-stream-accumulator-terminal-p accumulator))
        (is (string= "Hello"
                     (message-content
                      (assistant-stream-accumulator-message accumulator))))
        (is (eq :stop (assistant-stream-accumulator-finish-reason accumulator)))
        (let ((usage (assistant-stream-accumulator-usage accumulator)))
          (is (= 9 (token-usage-prompt-tokens usage)))
          (is (= 4 (token-usage-completion-tokens usage)))
          (is (= 13 (token-usage-total-tokens usage))))
        (is (member :content-start kinds))
        (is (member :content-end kinds))
        (is (member :text-delta kinds))
        (is (member :usage-update kinds))
        (is (eq :stream-end (car (last kinds)))))))
  ;; DeepSeek and Anthropic recorded Messages SSE fixtures.
  (dolist (spec '(("deepseek" "deepseek-chat" "/v1/messages" :deepseek)
                  ("anthropic" "claude-sonnet-4-20250514" "/messages" :anthropic)))
    (destructuring-bind (fixture-name model expected-path expected-kind) spec
      (let* ((fixture (%pc-load-fixture fixture-name))
             (case (%pc-case fixture :stream)))
        (with-mock-server (server (%pc-fixture-handler case))
          (let* ((provider (if (eq expected-kind :deepseek)
                               (%deepseek-provider :server server)
                               (%pc-anthropic-provider server)))
                 (request (%test-request :provider-model model))
                 (accumulator (collect-llm-stream-accumulator
                               (provider-stream provider request)))
                 (recorded (first (mock-server-requests server)))
                 (wire (%request-json recorded))
                 (message (assistant-stream-accumulator-message accumulator))
                 (blocks (assistant-stream-accumulator-blocks accumulator))
                 (kinds (mapcar #'stream-event-kind
                                (assistant-stream-accumulator-events accumulator))))
            (is (string= expected-path (getf recorded :path)))
            (is (string= "text/event-stream"
                         (%find-header (getf recorded :headers) "accept")))
            (is (eq :true (%json-get wire "stream")))
            (is (assistant-stream-accumulator-terminal-p accumulator))
            (is (string= "Hello" (message-content message)))
            (is (equal '(:text :reasoning :tool-call)
                       (mapcar #'content-block-kind blocks)))
            (is (string= "plan" (reasoning-block-text (second blocks))))
            (is (eq :tool-calls
                    (assistant-stream-accumulator-finish-reason accumulator)))
            (let ((usage (assistant-stream-accumulator-usage accumulator)))
              (is (= 6 (token-usage-prompt-tokens usage)))
              (is (= 5 (token-usage-completion-tokens usage)))
              (is (= 11 (token-usage-total-tokens usage))))
            (let ((call (first (message-tool-calls message))))
              (is (string= "call_fixture_1" (tool-call-id call)))
              (is (eq :echo (tool-call-name call)))
              (is (equal '(:text "hi") (tool-call-arguments call))))
            (is (member :content-start kinds))
            (is (member :content-end kinds))
            (is (member :text-delta kinds))
            (is (member :reasoning-delta kinds))
            (is (member :tool-call-delta kinds))
            (is (member :usage-update kinds))
            (is (eq :stream-end (car (last kinds)))))))))
  ;; Gemini recorded SSE fixture.
  (let* ((fixture (%pc-load-fixture "gemini"))
         (case (%pc-case fixture :stream)))
    (with-mock-server (server (%pc-fixture-handler case))
      (let* ((provider (%pc-gemini-provider server))
             (request (%test-request :provider-model "gemini-2.0-flash"))
             (accumulator (collect-llm-stream-accumulator
                           (provider-stream provider request)))
             (recorded (first (mock-server-requests server)))
             (wire (%request-json recorded))
             (kinds (mapcar #'stream-event-kind
                            (assistant-stream-accumulator-events accumulator))))
        (is (string= "/models/gemini-2.0-flash:streamGenerateContent?alt=sse"
                     (getf recorded :path)))
        (is (string= "text/event-stream"
                     (%find-header (getf recorded :headers) "accept")))
        (is (string= (%test-secret)
                     (%find-header (getf recorded :headers) "x-goog-api-key")))
        (is (string= "hello" (%json-get wire "contents" 0 "parts" 0 "text")))
        (is (assistant-stream-accumulator-terminal-p accumulator))
        (is (string= "Hello"
                     (message-content
                      (assistant-stream-accumulator-message accumulator))))
        (is (eq :stop (assistant-stream-accumulator-finish-reason accumulator)))
        (let ((usage (assistant-stream-accumulator-usage accumulator)))
          (is (= 4 (token-usage-prompt-tokens usage)))
          (is (= 2 (token-usage-completion-tokens usage)))
          (is (= 6 (token-usage-total-tokens usage)))
          (is (= 1 (token-usage-cached-input-tokens usage)))
          (is (= 1 (token-usage-reasoning-tokens usage))))
        (is (member :content-start kinds))
        (is (member :content-end kinds))
        (is (member :text-delta kinds))
        (is (member :usage-update kinds))
        (is (eq :stream-end (car (last kinds)))))))
  ;; Gemini streamed tool call fixture.
  (let* ((fixture (%pc-load-fixture "gemini"))
         (case (%pc-case fixture :stream-tools)))
    (with-mock-server (server (%pc-fixture-handler case))
      (let* ((provider (%pc-gemini-provider server))
             (accumulator (collect-llm-stream-accumulator
                           (provider-stream provider
                                            (%test-request :provider-model "gemini-2.0-flash"))))
             (message (assistant-stream-accumulator-message accumulator))
             (kinds (mapcar #'stream-event-kind
                            (assistant-stream-accumulator-events accumulator))))
        (is (eq :tool-calls (assistant-stream-accumulator-finish-reason accumulator)))
        (let ((call (first (message-tool-calls message))))
          (is (string= "call_fixture_g2" (tool-call-id call)))
          (is (eq :echo (tool-call-name call)))
          (is (equal '(:text "hi") (tool-call-arguments call))))
        (is (member :tool-call-delta kinds))
        (is (eq :stream-end (car (last kinds))))))))

(test provider-contract-recorded-errors-redaction-and-retry-after
  ;; HTTP 429 fixtures preserve Retry-After/request-id and redact secrets.
  (dolist (spec '(("openai-compatible" "gpt-test" "req-openai-429" :openai)
                  ("deepseek" "deepseek-chat" "req-deepseek-429" :deepseek)
                  ("anthropic" "claude-sonnet-4-20250514" "req-anthropic-429" :anthropic)
                  ("gemini" "gemini-2.0-flash" "req-gemini-429" :gemini)))
    (destructuring-bind (fixture-name model expected-request-id kind) spec
      (let* ((fixture (%pc-load-fixture fixture-name))
             (case (%pc-case fixture :rate-limit)))
        (with-mock-server (server (%pc-fixture-handler case))
          (let* ((provider (case kind
                             (:openai (%openai-provider :server server))
                             (:deepseek (%deepseek-provider :server server))
                             (:anthropic (%pc-anthropic-provider server))
                             (:gemini (%pc-gemini-provider server))))
                 (condition (handler-case
                                (provider-complete
                                 provider (%test-request :provider-model model))
                              (provider-error (c) c))))
            (is (typep condition 'provider-rate-limit-error))
            (is (= 5 (provider-rate-limit-error-retry-after condition)))
            (is (string= expected-request-id (provider-error-request-id condition)))
            (is (search "[REDACTED]" (provider-error-message condition)))
            (is (not (search (%test-secret) (provider-error-message condition)))))))))
  ;; SSE in-band errors use the same redaction/error contract.
  (dolist (spec '(("openai-compatible" "gpt-test" :openai provider-authentication-error)
                  ("deepseek" "deepseek-chat" :deepseek provider-rate-limit-error)
                  ("anthropic" "claude-sonnet-4-20250514" :anthropic provider-rate-limit-error)
                  ("gemini" "gemini-2.0-flash" :gemini provider-authentication-error)))
    (destructuring-bind (fixture-name model kind condition-type) spec
      (let* ((fixture (%pc-load-fixture fixture-name))
             (case (%pc-case fixture :stream-error)))
        (with-mock-server (server (%pc-fixture-handler case))
          (let* ((provider (case kind
                             (:openai (%openai-provider :server server))
                             (:deepseek (%deepseek-provider :server server))
                             (:anthropic (%pc-anthropic-provider server))
                             (:gemini (%pc-gemini-provider server))))
                 (condition (handler-case
                                (progn
                                  (collect-llm-stream
                                   (provider-stream
                                    provider (%test-request :provider-model model)))
                                  nil)
                              (condition (c) c))))
            (is (typep condition condition-type))
            (is (search "[REDACTED]" (provider-error-message condition)))
            (is (not (search (%test-secret) (provider-error-message condition)))))))))
  ;; HTTP status mapping matrix across all adapters (401/400/503).
  (dolist (spec '(("openai-compatible" "gpt-test" :openai)
                  ("deepseek" "deepseek-chat" :deepseek)
                  ("anthropic" "claude-sonnet-4-20250514" :anthropic)
                  ("gemini" "gemini-2.0-flash" :gemini)))
    (destructuring-bind (fixture-name model kind) spec
      (declare (ignore fixture-name))
      (labels ((check-status (status body condition-type)
                 (with-mock-server
                     (server
                      (lambda (ignored stream)
                        (declare (ignore ignored))
                        (mock-write-response
                         stream :status status
                         :headers '(("Content-Type" . "application/json"))
                         :body body)))
                   (let* ((provider (case kind
                                      (:openai (%openai-provider :server server))
                                      (:deepseek (%deepseek-provider :server server))
                                      (:anthropic (%pc-anthropic-provider server))
                                      (:gemini (%pc-gemini-provider server))))
                          (condition (handler-case
                                         (progn
                                           (provider-complete
                                            provider
                                            (%test-request :provider-model model))
                                           nil)
                                       (provider-error (c) c))))
                     (is (typep condition condition-type))
                     (is (search "[REDACTED]" (provider-error-message condition)))
                     (is (not (search (%test-secret)
                                      (provider-error-message condition))))))))
        (check-status 401 (format nil "{\"error\":{\"type\":\"authentication_error\",\"message\":\"bad key ~A\"}}"
                         (%test-secret))
             'provider-authentication-error)
        (check-status 400 (format nil "{\"error\":{\"type\":\"invalid_request_error\",\"message\":\"maximum context length exceeded ~A\"}}"
                         (%test-secret))
             'provider-context-overflow-error)
        (check-status 503 (format nil "{\"error\":{\"type\":\"overloaded_error\",\"message\":\"overloaded ~A\"}}"
                         (%test-secret))
             'provider-transient-error)))))

(test provider-contract-stream-cancellation-and-timeouts
  (dolist (entry (%pc-provider-constructors))
    (destructuring-bind (name . constructor) entry
      ;; Idle timeout is normalized across every adapter.
      (with-mock-server
          (server
           (lambda (request stream)
             (declare (ignore request))
             (mock-write-sse-headers stream)
             (sleep 0.35)))
        (let* ((provider (funcall constructor server
                                  :timeout 1.0 :idle-timeout 0.08))
               (condition (handler-case
                              (collect-llm-stream
                               (provider-stream
                                provider
                                (%test-request
                                 :provider-model (if (string= name "anthropic")
                                                     "claude-sonnet-4-20250514"
                                                     (if (string= name "gemini")
                                                         "gemini-2.0-flash"
                                                         (if (string= name "deepseek")
                                                             "deepseek-chat"
                                                             "gpt-test"))))))
                            (provider-timeout-error (c) c))))
          (is (typep condition 'provider-timeout-error) "~A timeout" name)
          (is (eq :idle-timeout (provider-error-code condition)) "~A code" name)))
      ;; Cancellation aborts pending reads cleanly.
      (with-mock-server
          (server
           (lambda (request stream)
             (declare (ignore request))
             (mock-write-sse-headers stream)
             (handler-case
                 (loop repeat 20 do (sleep 0.05))
               (error () nil))))
        (let* ((provider (funcall constructor server))
               (request (%test-request
                         :provider-model (if (string= name "anthropic")
                                             "claude-sonnet-4-20250514"
                                             (if (string= name "gemini")
                                                 "gemini-2.0-flash"
                                                 (if (string= name "deepseek")
                                                     "deepseek-chat"
                                                     "gpt-test")))))
               (stream (provider-stream provider request)))
          (llm-stream-cancel stream)
          (let ((condition (handler-case
                               (llm-stream-next stream)
                             (llm-stream-cancelled (c) c))))
            (is (not (null condition)) "~A cancellation" name))
          (llm-stream-close stream))))))

(defun %pc-flaky-fixture-handler (case &key (delay 0.25))
  (let ((attempt 0)
        (lock (sb-thread:make-mutex :name "provider-contract-flaky")))
    (lambda (request stream)
      (declare (ignore request))
      (let ((current (sb-thread:with-mutex (lock) (incf attempt))))
        (if (= current 1)
            (progn
              (sleep delay)
              (ignore-errors (%pc-write-case case stream)))
            (%pc-write-case case stream))))))

(test provider-contract-idempotency-gateway-retry-and-duplicates
  ;; Duplicate provider ids fail closed unless plugin replacement is explicit.
  (let ((registry (make-provider-registry)))
    (provider-registry-register registry (make-fake-provider :id :dup))
    (signals duplicate-provider
      (provider-registry-register registry (make-fake-provider :id :dup))))
  ;; Gateway retries a timed-out provider request only with an idempotency key.
  (dolist (spec '(("openai-compatible" "gpt-test" :openai)
                  ("deepseek" "deepseek-chat" :deepseek)))
    (destructuring-bind (fixture-name model kind) spec
      (let* ((fixture (%pc-load-fixture fixture-name))
             (case (%pc-case fixture :complete))
             (provider-id (if (eq kind :openai) :openai-test :deepseek-test)))
        (labels ((provider-for (server)
                   (if (eq kind :openai)
                       (%openai-provider :server server)
                       (%deepseek-provider :server server)))
                 (request (&key idempotency-key)
                   (make-model-request
                    :model model
                    :messages (list (make-user-message "hello"))
                    :metadata (when idempotency-key
                                (list :idempotency-key idempotency-key))))
                 (gateway-for (provider)
                   (make-model-gateway
                    :context (make-context)
                    :provider-registry
                    (make-provider-registry :providers (list provider)))))
          ;; Without an idempotency key, timeout is uncertain and not retried.
          (with-mock-server (server (%pc-flaky-fixture-handler case :delay 0.7))
            (let* ((provider (provider-for server))
                   (gateway (gateway-for provider))
                   (request-context
                     (make-model-request-context :provider-id provider-id)))
              (signals provider-timeout-error
                (gateway-complete
                 gateway (request)
                 :provider-id provider-id
                 :timeout 0.35
                 :retry-policy (make-retry-policy :max-attempts 2 :base-delay 0)
                 :sleep-function (lambda (delay) (declare (ignore delay)))
                 :request-context request-context))
              (is (= 1 (length (mock-server-requests server))))
              (is (ailh-llm:request-context-uncertain-execution-p request-context))
              (is (eq :uncertain
                      (ailh-llm:request-context-execution-status request-context)))))
          ;; With an idempotency key, the timed-out request retries once.
          (with-mock-server (server (%pc-flaky-fixture-handler case :delay 0.7))
            (let* ((provider (provider-for server))
                   (gateway (gateway-for provider)))
              (multiple-value-bind (response request-context)
                  (gateway-complete
                   gateway (request :idempotency-key "idem-contract-1")
                   :provider-id provider-id
                   :timeout 0.35
                   :retry-policy (make-retry-policy :max-attempts 2 :base-delay 0)
                   :sleep-function (lambda (delay) (declare (ignore delay))))
                (is (string= "fixture answer"
                             (message-content
                              (completion-response-message response))))
                (is (= 2 (length (mock-server-requests server))))
                (is (= 1 (request-context-retry-count request-context)))
                (is (string= "idem-contract-1"
                             (ailh-llm:request-context-idempotency-key request-context)))
                (is (not (ailh-llm:request-context-uncertain-execution-p
                          request-context)))
                (is (eq :completed
                        (ailh-llm:request-context-execution-status
                         request-context)))))))))))

(test provider-contract-plugin-install-replace-uninstall
  (let ((kernel (make-kernel)))
    (unwind-protect
         (progn
           (kernel-register-plugin
            kernel (ailh-llm:make-model-gateway-core-plugin
                    :id :core/model-gateway))
           (kernel-register-plugin kernel (ailh-llm-providers:make-deepseek-provider-plugin))
           (kernel-register-plugin kernel (ailh-llm-providers:make-openai-compatible-provider-plugin))
           (kernel-register-plugin kernel (make-anthropic-provider-plugin))
           (kernel-register-plugin kernel (make-gemini-provider-plugin))
           (kernel-start kernel)
           (let* ((context (kernel-context kernel))
                  (registry (context-resolve-service context :provider-registry)))
             (dolist (id '(:deepseek :openai-compatible :anthropic :gemini))
               (is (not (null (provider-registry-find registry id))))
               (is (eq :healthy
                       (plugin-health
                        (kernel-find-plugin
                         kernel
                         (ecase id
                           (:deepseek :provider/deepseek)
                           (:openai-compatible :provider/openai-compatible)
                           (:anthropic :provider/anthropic)
                           (:gemini :provider/gemini)))
                        context))))
             (is (typep (provider-registry-find registry :anthropic)
                        'anthropic-provider))
             (is (typep (provider-registry-find registry :gemini)
                        'gemini-provider))
             ;; Stop/uninstall removes provider, restart restores it.
             (kernel-stop-plugin kernel :provider/gemini)
             (is (null (provider-registry-find registry :gemini)))
             (kernel-start-plugin kernel :provider/gemini)
             (is (not (null (provider-registry-find registry :gemini))))
             ;; Uninstall removes provider and plugin registration.
             (kernel-stop-plugin kernel :provider/gemini)
             (kernel-unload-plugin kernel :provider/gemini)
             (is (null (provider-registry-find registry :gemini)))
             (is (null (kernel-find-plugin kernel :provider/gemini)))
             ;; Replace updates provider atomically.
             (let ((replacement
                     (make-anthropic-provider-plugin
                      :id :provider/anthropic
                      :model "claude-3-5-haiku-latest")))
               (is (eq replacement
                       (kernel-replace-plugin kernel
                                              :provider/anthropic
                                              replacement)))
               (let ((provider (provider-registry-find registry :anthropic)))
                 (is (typep provider 'anthropic-provider))
                 (is (string= "claude-3-5-haiku-latest"
                              (http-provider-model provider)))
                 (is (eq :anthropic
                         (getf (provider-config-summary provider) :kind)))))
             ;; Plugin config accepts credential references only.
             (let ((provider-plugin
                     (make-anthropic-provider-plugin
                      :id :provider/anthropic-test
                      :credential-name "anthropic-named-reference")))
               (is (string= "ANTHROPIC_API_KEY"
                            (plugin-config-value provider-plugin :credential-env)))
               (is (not (search "sk-" (princ-to-string
                                       (plugin-config provider-plugin)))))
               (let ((context (make-context)))
                 (plugin-initialize provider-plugin context)
                 (let ((provider
                         (ailh-llm-providers:provider-adapter-plugin-provider
                          provider-plugin)))
                   (is (typep provider 'anthropic-provider))
                   (is (eq :named
                           (getf (credential-reference-description
                                  (http-provider-credential-reference provider))
                                 :kind)))
                   (is (string= "anthropic-named-reference"
                                (getf (credential-reference-description
                                       (http-provider-credential-reference provider))
                                      :name))))))
             (let ((condition (handler-case
                                  (progn
                                    (plugin-initialize
                                     (make-gemini-provider-plugin
                                      :id :provider/gemini-bad-credential
                                      :credential-env "sk-raw-plugin-secret")
                                     (make-context))
                                    nil)
                                (invalid-credential-reference (c) c))))
               (is (not (null condition)))
               (is (not (search "sk-raw-plugin-secret"
                                (princ-to-string condition)))))
             (signals invalid-credential-reference
               (make-provider-from-config
                (list :kind :gemini :credential-env "sk-raw-contract-secret")))
             (let ((condition (handler-case
                                  (progn
                                    (make-provider-from-config
                                     (list :kind :anthropic
                                           :credential-reference "sk-raw-contract-secret"))
                                    nil)
                                (invalid-credential-reference (c) c))))
               (is (not (null condition)))
               (is (not (search "sk-raw-contract-secret"
                                (princ-to-string condition)))))))
      (ignore-errors (kernel-stop kernel)))))

(test provider-contract-adapter-capabilities-and-schema
  (let ((anthropic (make-anthropic-provider))
        (gemini (make-gemini-provider)))
    (is (eq :anthropic (getf (provider-config-summary anthropic) :kind)))
    (is (eq :gemini (getf (provider-config-summary gemini) :kind)))
    (is (not (null (provider-model-capability anthropic
                                             "claude-sonnet-4-20250514"))))
    (is (not (null (provider-model-capability gemini "gemini-2.0-flash"))))
    (is (member :streaming
                (ailh-llm:provider-adapter-features anthropic)))
    (is (member :audio
                (ailh-llm:provider-adapter-features gemini)))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :anthropic :include-stream-usage t)))
    (signals invalid-provider-config
      (make-provider-from-config '(:kind :gemini :api-version "v1")))
    (signals invalid-provider-config
      (make-gemini-provider :model "bad/model/segment"))))
