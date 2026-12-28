(in-package #:ailh-tests)

(in-suite :ailh-llm-stream)

(defun stream-test-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    context))

(test content-block-model-and-message-blocks
  (let* ((text (make-text-block "hello"))
         (reasoning (make-reasoning-block "why"))
         (image (make-image-block "artifact://img" :media-type "image/png" :alt-text "pic"))
         (file (make-file-block "artifact://file" :media-type "text/plain" :name "a.txt"
                                :size 12 :digest "sum"))
         (call (make-tool-call :id "c1" :name :echo :arguments '(:text "hi")))
         (tool-block (make-tool-call-block :tool-call call))
         (message (make-assistant-message-from-blocks
                   (list reasoning text image file tool-block))))
    (is (eq :text (content-block-kind text)))
    (is (eq :reasoning (content-block-kind reasoning)))
    (is (eq :image (content-block-kind image)))
    (is (eq :file (content-block-kind file)))
    (is (eq :tool-call (content-block-kind tool-block)))
    (is (string= "hello" (content-block-text text)))
    (is (string= "why" (content-block-text reasoning)))
    (is (null (content-block-text image)))
    (is (string= "artifact://img" (image-block-uri image)))
    (is (string= "image/png" (image-block-media-type image)))
    (is (string= "pic" (image-block-alt-text image)))
    (is (string= "artifact://file" (file-block-uri file)))
    (is (string= "text/plain" (file-block-media-type file)))
    (is (string= "a.txt" (file-block-name file)))
    (is (= 12 (file-block-size file)))
    (is (string= "sum" (file-block-digest file)))
    (is (eq call (tool-call-block-tool-call tool-block)))
    (is (string= "hello" (message-content message)))
    (is (= 5 (length (message-content-blocks message))))
    (is (equal (list call) (message-tool-calls message)))
    (let ((blocks (message-content-blocks message)))
      (setf (car blocks) nil)
      (is (= 5 (length (message-content-blocks message)))))
    (is (string= "hello"
                 (message-content
                  (make-assistant-message
                   nil :content-blocks (list (make-text-block "hello"))))))
    (is (equal (list call)
               (message-tool-calls
                (make-assistant-message
                 "" :content-blocks (list (make-tool-call-block :tool-call call)))))))
  (signals invalid-llm-message (make-text-block 42))
  (signals invalid-llm-message (make-reasoning-block :bad))
  (signals invalid-llm-message (make-image-block ""))
  (signals invalid-llm-message (make-image-block "u" :alt-text 42))
  (signals invalid-llm-message (make-file-block "u" :size -1))
  (signals invalid-llm-message (make-tool-call-block :id nil :name :echo))
  (let ((message (make-message :user nil
                               :content-blocks (list (make-text-block "x")))))
    (is (string= "x" (message-content message)))
    (is (= 1 (length (message-content-blocks message)))))
  (signals invalid-llm-message
    (make-message :user "x" :content-blocks (list "not-a-block")))
  (signals invalid-llm-message
    (make-message :system nil :content-blocks (list (make-text-block "y")))))

(test stream-event-validation-and-kinds
  (let* ((start (make-block-start 0 :text :metadata '(:role :answer) :index 1 :elapsed-seconds 0.1))
         (end (make-block-end 0 :text :content-block (make-text-block "hi")
                              :index 4 :elapsed-seconds 0.5))
         (text (make-text-delta "hi" :block-index 0 :index 2 :elapsed-seconds 0.2))
         (reasoning (make-reasoning-delta "why" :block-index 1 :index 3 :elapsed-seconds 0.3))
         (delta (make-tool-call-delta :block-index 2 :tool-call-id "c1"
                                      :tool-call-name :echo
                                      :arguments-delta '(:text "hi")))
         (usage (make-usage-event (make-token-usage :prompt-tokens 1 :completion-tokens 2)
                                  :elapsed-seconds 0.6))
         (finish (make-stream-finish :finish-reason :tool-calls
                                     :usage (make-token-usage :prompt-tokens 1
                                                              :completion-tokens 2)
                                     :elapsed-seconds 0.7)))
    (is (eq :content-start (stream-event-kind start)))
    (is (eq :content-end (stream-event-kind end)))
    (is (eq :text-delta (stream-event-kind text)))
    (is (eq :reasoning-delta (stream-event-kind reasoning)))
    (is (eq :tool-call-delta (stream-event-kind delta)))
    (is (eq :usage-update (stream-event-kind usage)))
    (is (eq :stream-end (stream-event-kind finish)))
    (is (= 1 (stream-event-index start)))
    (is (= 0.1 (stream-event-elapsed-seconds start)))
    (is (= 0 (block-start-block-index start)))
    (is (eq :text (block-start-block-type start)))
    (is (equal '(:role :answer) (block-start-metadata start)))
    (is (= 0 (text-delta-block-index text)))
    (is (= 1 (reasoning-delta-block-index reasoning)))
    (is (string= "c1" (tool-call-delta-tool-call-id delta)))
    (is (eq :echo (tool-call-delta-tool-call-name delta)))
    (is (equal '(:text "hi") (tool-call-delta-arguments-delta delta)))
    (is (= 3 (token-usage-total-tokens (usage-event-usage usage))))
    (is (eq :tool-calls (stream-finish-finish-reason finish)))
    (is (null (stream-finish-error finish)))
    (dolist (reason '(:stop :tool-calls :length :error :cancelled))
      (let ((finished-event (make-stream-finish
                             :finish-reason reason
                             :error (and (eq reason :error)
                                         (make-provider-error :timeout :fake)))))
        (is (eq reason (stream-finish-finish-reason finished-event))))))
  (signals invalid-stream-event (make-block-start -1 :text))
  (signals invalid-stream-event (make-block-start 0 :bogus))
  (signals invalid-stream-event (make-block-start 0 :text :metadata :not-a-plist))
  (signals invalid-stream-event (make-block-end 0 :text :content-block (make-reasoning-block "x")))
  (signals invalid-stream-event (make-text-delta "x" :block-index -1))
  (signals invalid-stream-event (make-reasoning-delta 42))
  (signals invalid-stream-event (make-tool-call-delta :block-index 0 :arguments-delta :bad))
  (signals invalid-stream-event (make-tool-call-delta :block-index 0 :tool-call-id ""))
  (signals invalid-stream-event (make-tool-call-delta :block-index 0 :tool-call-name "echo"))
  (signals invalid-stream-event (make-usage-event :bad))
  (signals invalid-stream-event (make-stream-finish :finish-reason :bogus))
  (signals invalid-stream-event (make-stream-finish :finish-reason :max-tokens))
  (signals invalid-stream-event
    (make-stream-finish :finish-reason :stop :error (make-condition 'simple-error)))
  (signals invalid-stream-event (make-text-delta "x" :index -1))
  (signals invalid-stream-event (make-text-delta "x" :elapsed-seconds -0.1)))

(defun stream-test-feed-all (accumulator events)
  (dolist (event events accumulator)
    (assistant-stream-accumulate accumulator event)))

(test block-assembler-and-assistant-accumulator
  (let* ((usage (make-token-usage :prompt-tokens 4 :completion-tokens 6))
         (events
           (list
            (make-block-start 0 :reasoning :index 1 :elapsed-seconds 0.01)
            (make-reasoning-delta "think" :block-index 0 :index 2 :elapsed-seconds 0.02)
            (make-block-end 0 :reasoning :index 3 :elapsed-seconds 0.03)
            (make-block-start 1 :text :index 4 :elapsed-seconds 0.04)
            (make-text-delta "Hel" :block-index 1 :index 5 :elapsed-seconds 0.05)
            (make-text-delta "lo" :block-index 1 :index 6 :elapsed-seconds 0.06)
            (make-block-end 1 :text :index 7 :elapsed-seconds 0.07)
            (make-block-start 2 :tool-call :index 8 :elapsed-seconds 0.08)
            (make-tool-call-delta :block-index 2 :tool-call-id "c1"
                                  :tool-call-name :echo
                                  :arguments-delta '(:text "hi")
                                  :index 9 :elapsed-seconds 0.09)
            (make-tool-call-delta :block-index 2
                                  :arguments-delta '(:mode :fast)
                                  :index 10 :elapsed-seconds 0.10)
            (make-block-end 2 :tool-call :index 11 :elapsed-seconds 0.11)
            (make-usage-event usage :index 12 :elapsed-seconds 0.12)
            (make-stream-finish :finish-reason :tool-calls :index 13
                                :elapsed-seconds 0.13)))
         (accumulator (make-assistant-stream-accumulator)))
    (stream-test-feed-all accumulator events)
    (is (assistant-stream-accumulator-terminal-p accumulator))
    (is (= 13 (length (assistant-stream-accumulator-events accumulator))))
    (is (eq (first events) (first (assistant-stream-accumulator-events accumulator))))
    (is (eq :tool-calls (assistant-stream-accumulator-finish-reason accumulator)))
    (is (eq usage (assistant-stream-accumulator-usage accumulator)))
    (let* ((blocks (assistant-stream-accumulator-blocks accumulator))
           (reasoning (first blocks))
           (text (second blocks))
           (tool (third blocks)))
      (is (= 3 (length blocks)))
      (is (typep reasoning 'reasoning-block))
      (is (string= "think" (reasoning-block-text reasoning)))
      (is (typep text 'text-block))
      (is (string= "Hello" (text-block-text text)))
      (is (typep tool 'tool-call-block))
      (let ((call (tool-call-block-tool-call tool)))
        (is (string= "c1" (tool-call-id call)))
        (is (eq :echo (tool-call-name call)))
        (is (equal '(:text "hi" :mode :fast) (tool-call-arguments call)))))
    (let ((timing (assistant-stream-accumulator-timing accumulator)))
      (is (= 13 (length timing)))
      (is (= 1 (getf (first timing) :ordinal)))
      (is (eq :content-start (getf (first timing) :kind)))
      (is (= 1 (getf (first timing) :index)))
      (is (= 0.01 (getf (first timing) :elapsed-seconds)))
      (is (= 13 (getf (car (last timing)) :ordinal)))
      (is (eq :stream-end (getf (car (last timing)) :kind)))
      (is (= 13 (getf (car (last timing)) :index)))
      (is (= 0.13 (getf (car (last timing)) :elapsed-seconds))))
    (let* ((request (make-test-request :model "m"))
           (response (assistant-stream-accumulator-response accumulator request))
           (message (completion-response-message response)))
      (is (eq :tool-calls (completion-response-finish-reason response)))
      (is (string= "m" (completion-response-model response)))
      (is (eq usage (completion-response-usage response)))
      (is (string= "Hello" (message-content message)))
      (is (= 3 (length (message-content-blocks message))))
      (is (= 1 (length (message-tool-calls message))))
      (is (equal '(:text "hi" :mode :fast)
                 (tool-call-arguments (first (message-tool-calls message)))))))
  (let ((accumulator (make-assistant-stream-accumulator)))
    (stream-test-feed-all
     accumulator
     (list (make-text-delta "a")
           (make-text-delta "b")
           (make-stream-finish :finish-reason :stop)))
    (let ((blocks (assistant-stream-accumulator-blocks accumulator)))
      (is (= 1 (length blocks)))
      (is (string= "ab" (text-block-text (first blocks))))
      (is (null (assistant-stream-accumulator-usage accumulator)))))
  (let* ((accumulator (make-assistant-stream-accumulator))
         (response (progn
                     (stream-test-feed-all
                      accumulator
                      (list (make-stream-finish :finish-reason :length)))
                     (assistant-stream-accumulator-response
                      accumulator (make-test-request)))))
    (is (eq :length (completion-response-finish-reason response)))
    (is (string= "" (message-content (completion-response-message response))))
    (is (null (message-content-blocks (completion-response-message response)))))
  (let* ((accumulator (make-assistant-stream-accumulator)))
    (stream-test-feed-all
     accumulator
     (list (make-block-start 0 :image)
           (make-block-end 0 :image
                           :content-block (make-image-block "artifact://pic"))))
    (let ((blocks (assistant-stream-accumulator-blocks accumulator)))
      (is (= 1 (length blocks)))
      (is (string= "artifact://pic" (image-block-uri (first blocks))))))
  (let ((accumulator (make-assistant-stream-accumulator)))
    (stream-test-feed-all
     accumulator
     (list (make-stream-finish :finish-reason :error
                               :error (make-provider-error :transient :fake
                                                           :message "stream broke"
                                                           :code :stream-broke
                                                           :request-id "req-9"))))
    (handler-case
        (progn
          (assistant-stream-accumulator-response accumulator (make-test-request))
          (fail "Expected terminal stream error to be signaled."))
      (provider-transient-error (condition)
        (is (string= "stream broke" (provider-error-message condition)))
        (is (eq :stream-broke (provider-error-code condition)))
        (is (string= "req-9" (provider-error-request-id condition))))))
  (let ((accumulator (make-assistant-stream-accumulator)))
    (stream-test-feed-all accumulator
                          (list (make-stream-finish :finish-reason :cancelled)))
    (signals llm-stream-cancelled
      (assistant-stream-accumulator-response accumulator (make-test-request))))
  (let ((assembler (make-stream-block-assembler)))
    (stream-block-assembler-feed assembler (make-stream-finish))
    (signals invalid-stream-event
      (stream-block-assembler-feed assembler (make-text-delta "late")))))

(test block-assembler-rejects-malformed-sequences
  (flet ((feed (events)
           (let ((assembler (make-stream-block-assembler)))
             (dolist (event events assembler)
               (stream-block-assembler-feed assembler event)))))
    (signals invalid-stream-event
      (feed (list (make-text-delta "orphan" :block-index 4))))
    (signals invalid-stream-event
      (feed (list (make-block-start 0 :text)
                  (make-block-start 0 :text))))
    (signals invalid-stream-event
      (feed (list (make-block-start 0 :text)
                  (make-block-end 0 :reasoning))))
    (signals invalid-stream-event
      (feed (list (make-block-end 4 :text))))
    (signals invalid-stream-event
      (feed (list (make-block-start 0 :text)
                  (make-stream-finish))))
    (signals invalid-stream-event
      (feed (list (make-block-start 0 :reasoning)
                  (make-reasoning-delta "r" :block-index 0)
                  (make-text-delta "wrong" :block-index 0))))
    (signals invalid-stream-event
      (feed (list (make-block-start 0 :tool-call)
                  (make-tool-call-delta :block-index 0 :tool-call-id "c1")
                  (make-tool-call-delta :block-index 0 :tool-call-id "c2"))))
    (let ((assembler (feed (list (make-block-start 0 :tool-call)
                                 (make-block-end 0 :tool-call)))))
      (signals invalid-stream-event
        (stream-block-assembler-blocks assembler)))
    (let ((assembler (feed (list (make-block-start 0 :file)
                                 (make-block-end 0 :file)))))
      (signals invalid-stream-event
        (stream-block-assembler-blocks assembler)))
    (let ((assembler (feed (list (make-text-delta "partial")))))
      (signals invalid-stream-event
        (stream-block-assembler-finish assembler)))))

(test native-provider-stream-and-single-attempt-helper
  (let* ((provider (make-fake-provider :id :fake :stream-responses (list "streamed")))
         (stream (provider-stream provider (make-test-request)))
         (accumulator (collect-llm-stream-accumulator stream))
         (events (assistant-stream-accumulator-events accumulator)))
    (is (equal '(:stream-start :content-start :text-delta :content-end :stream-end)
               (mapcar #'stream-event-kind events)))
    (is (= 0 (block-start-block-index (second events))))
    (is (eq :text (block-start-block-type (second events))))
    (is (= 0 (text-delta-block-index (third events))))
    (let ((response (assistant-stream-accumulator-response
                     accumulator (make-test-request :model "m"))))
      (is (string= "streamed" (message-content (completion-response-message response))))
      (is (= 1 (length (message-content-blocks
                        (completion-response-message response)))))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "Hel" "lo")
                        :finish-reason :stop
                        :usage (list :prompt-tokens 1 :completion-tokens 2)))))
         (stream (provider-stream provider (make-test-request)))
         (accumulator (collect-llm-stream-accumulator stream))
         (events (assistant-stream-accumulator-events accumulator)))
    (is (equal '(:stream-start :content-start :text-delta :text-delta
                 :content-end :usage-update :stream-end)
               (mapcar #'stream-event-kind events)))
    (let ((usage-event (find-if (lambda (event) (typep event 'usage-event))
                                events)))
      (is (not (null usage-event)))
      (is (= 3 (token-usage-total-tokens (usage-event-usage usage-event)))))
    (let ((response (assistant-stream-accumulator-response
                     accumulator (make-test-request :model "m"))))
      (is (string= "Hello" (message-content (completion-response-message response))))
      (is (= 3 (token-usage-total-tokens (completion-response-usage response))))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list
             (list :events
                   (list '(:block-start :block-index 0 :block-type :reasoning)
                         '(:reasoning-delta :text "why" :block-index 0)
                         '(:block-end :block-index 0 :block-type :reasoning)
                         '(:block-start :block-index 1 :block-type :text)
                         '(:text-delta :text "answer" :block-index 1)
                         '(:block-end :block-index 1 :block-type :text)
                         '(:usage-event :usage (:prompt-tokens 1 :completion-tokens 2))
                         '(:stream-finish :finish-reason :stop))))))
         (stream (provider-stream provider (make-test-request)))
         (accumulator (collect-llm-stream-accumulator stream))
         (events (assistant-stream-accumulator-events accumulator))
         (response (assistant-stream-accumulator-response
                    accumulator (make-test-request :model "m"))))
    (is (equal '(:stream-start :content-start :reasoning-delta :content-end
                 :content-start :text-delta :content-end
                 :usage-update :stream-end)
               (mapcar #'stream-event-kind events)))
    (is (string= "answer" (message-content (completion-response-message response))))
    (let ((blocks (message-content-blocks (completion-response-message response))))
      (is (= 2 (length blocks)))
      (is (string= "why" (reasoning-block-text (first blocks))))
      (is (string= "answer" (text-block-text (second blocks)))))
    (is (= 3 (token-usage-total-tokens (completion-response-usage response)))))
  (let* ((provider (make-fake-provider
                    :id :fake
                    :stream-responses (list (list :status 503) "never")))
         (context (stream-test-provider-context provider)))
    (signals provider-transient-error
      (stream-once-with-context context :fake (make-test-request)))
    (is (= 1 (length (fake-provider-calls provider)))))
  (let* ((provider (make-fake-provider :id :fake :stream-responses (list "ok")))
         (context (stream-test-provider-context provider))
         (stream (stream-once-with-context context :fake (make-test-request)))
         (accumulator (collect-llm-stream-accumulator stream)))
    (is (equal '(:stream-start :content-start :text-delta :content-end :stream-end)
               (mapcar #'stream-event-kind
                       (assistant-stream-accumulator-events accumulator))))))

(test fake-provider-fault-scenarios-and-structured-errors
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "a" "b")
                        :partial-disconnect 2
                        :request-id "req-partial"))))
         (stream (provider-stream provider (make-test-request))))
    (is (typep (llm-stream-next stream) 'stream-start))
    (is (typep (llm-stream-next stream) 'block-start))
    (is (string= "a" (text-delta-text (llm-stream-next stream))))
    (handler-case
        (progn
          (llm-stream-next stream)
          (fail "Expected PROVIDER-TRANSIENT-ERROR."))
      (provider-transient-error (condition)
        (is (eq :transient (provider-error-kind condition)))
        (is (eq :partial-disconnect (provider-error-code condition)))
        (is (string= "req-partial" (provider-error-request-id condition)))
        (is (search "disconnected" (string-downcase (provider-error-message condition))))))
    (is (null (llm-stream-next stream))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :events (list (make-block-start 0 :text)
                                      (make-text-delta "a" :block-index 0)
                                      (make-block-end 0 :text)
                                      (make-stream-finish))
                        :mid-error (list :kind :transient
                                         :code :stream-reset
                                         :request-id "req-mid"
                                         :message "reset")
                        :after 0))))
         (stream (provider-stream provider (make-test-request))))
    (is (typep (llm-stream-next stream) 'stream-start))
    (handler-case
        (progn
          (llm-stream-next stream)
          (fail "Expected PROVIDER-TRANSIENT-ERROR."))
      (provider-transient-error (condition)
        (is (eq :stream-reset (provider-error-code condition)))
        (is (string= "req-mid" (provider-error-request-id condition))))))
  (let ((provider (make-fake-provider
                   :id :fake
                   :stream-responses (list (list :malformed-data t
                                                 :request-id "req-mal")))))
    (handler-case
        (progn
          (provider-stream provider (make-test-request))
          (fail "Expected PROVIDER-RESPONSE-ERROR."))
      (provider-response-error (condition)
        (is (eq :malformed-data (provider-error-code condition)))
        (is (string= "req-mal" (provider-error-request-id condition))))))
  (let ((provider (make-fake-provider
                   :id :fake
                   :responses (list (list :malformed-data t
                                          :request-id "req-complete-mal")))))
    (handler-case
        (progn
          (provider-complete provider (make-test-request))
          (fail "Expected PROVIDER-RESPONSE-ERROR."))
      (provider-response-error (condition)
        (is (eq :malformed-data (provider-error-code condition)))
        (is (string= "req-complete-mal" (provider-error-request-id condition))))))
  (let ((provider (make-fake-provider
                   :id :fake
                   :responses (list (list :empty-response t)))))
    (let ((response (provider-complete provider (make-test-request))))
      (is (eq :stop (completion-response-finish-reason response)))
      (is (string= "" (message-content (completion-response-message response))))
      (is (null (message-tool-calls (completion-response-message response))))))
  (let ((provider (make-fake-provider
                   :id :fake
                   :stream-responses (list (list :status 413
                                                 :request-id "req-stream-413")))))
    (handler-case
        (progn
          (provider-stream provider (make-test-request))
          (fail "Expected PROVIDER-CONTEXT-OVERFLOW-ERROR."))
      (provider-context-overflow-error (condition)
        (is (eq :context-overflow (provider-error-kind condition)))
        (is (eq :http-413 (provider-error-code condition)))
        (is (string= "req-stream-413" (provider-error-request-id condition))))))
  (let* ((provider (make-fake-provider
                    :id :fake
                    :stream-responses (list (list :empty-response t))))
         (stream (provider-stream provider (make-test-request)))
         (accumulator (collect-llm-stream-accumulator stream))
         (response (assistant-stream-accumulator-response
                    accumulator (make-test-request :model "m"))))
    (is (= 2 (length (assistant-stream-accumulator-events accumulator))))
    (is (eq :stop (completion-response-finish-reason response)))
    (is (string= "" (message-content (completion-response-message response))))
    (is (null (message-content-blocks (completion-response-message response)))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :status 429 :retry-after 1.5 :request-id "req-429")
                  (list :status 413 :request-id "req-413")
                  (list :content-blocks
                        (list (list :reasoning-block :text "why")
                              (list :text-block :text "answer")
                              (list :tool-call-block :id "c1" :name :echo
                                    :arguments '(:text "hi"))))))))
    (handler-case
        (progn
          (provider-complete provider (make-test-request))
          (fail "Expected PROVIDER-RATE-LIMIT-ERROR."))
      (provider-rate-limit-error (condition)
        (is (eq :rate-limit (provider-error-kind condition)))
        (is (eq :http-429 (provider-error-code condition)))
        (is (string= "req-429" (provider-error-request-id condition)))
        (is (= 429 (provider-error-status-code condition)))
        (is (= 1.5 (provider-rate-limit-error-retry-after condition)))))
    (handler-case
        (progn
          (provider-complete provider (make-test-request))
          (fail "Expected PROVIDER-CONTEXT-OVERFLOW-ERROR."))
      (provider-context-overflow-error (condition)
        (is (eq :context-overflow (provider-error-kind condition)))
        (is (eq :http-413 (provider-error-code condition)))
        (is (string= "req-413" (provider-error-request-id condition)))))
    (let* ((response (provider-complete provider (make-test-request)))
           (message (completion-response-message response))
           (blocks (message-content-blocks message)))
      (is (eq :tool-calls (completion-response-finish-reason response)))
      (is (string= "answer" (message-content message)))
      (is (= 3 (length blocks)))
      (is (= 1 (length (message-tool-calls message))))))
  (let* ((condition (make-provider-error :transient :p
                                         :code :custom-code
                                         :request-id "req-x"))
         (defaulted (make-condition 'provider-timeout-error :provider-id :p)))
    (is (eq :transient (provider-error-kind condition)))
    (is (eq :custom-code (provider-error-code condition)))
    (is (string= "req-x" (provider-error-request-id condition)))
    (is (eq :timeout (provider-error-kind defaulted)))
    (is (eq :timeout (provider-error-code defaulted)))
    (let ((mapped (map-provider-status :p 503 :request-id "req-503")))
      (is (eq :http-503 (provider-error-code mapped)))
      (is (string= "req-503" (provider-error-request-id mapped)))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "a" "b") :cancel-after 1))))
         (stream (provider-stream provider (make-test-request))))
    (is (typep (llm-stream-next stream) 'stream-start))
    (is (typep (llm-stream-next stream) 'block-start))
    (handler-case
        (progn
          (llm-stream-next stream)
          (fail "Expected LLM-STREAM-CANCELLED."))
      (llm-stream-cancelled (condition)
        (is (eq :fake (llm-stream-cancelled-provider-id condition)))
        (is (search "cancel" (string-downcase (llm-stream-cancelled-reason condition))))))
    (is (null (llm-stream-next stream))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :tool-call-deltas
                        (list (list :id "c1" :name :echo
                                    :arguments '(:text "hi"))
                              (list :arguments '(:mode :fast)))
                        :finish-reason :tool-calls))))
         (accumulator (collect-llm-stream-accumulator
                       (provider-stream provider (make-test-request))))
         (response (assistant-stream-accumulator-response
                    accumulator (make-test-request :model "m")))
         (calls (message-tool-calls (completion-response-message response))))
    (is (eq :tool-calls (completion-response-finish-reason response)))
    (is (= 1 (length calls)))
    (is (string= "c1" (tool-call-id (first calls))))
    (is (equal '(:text "hi" :mode :fast) (tool-call-arguments (first calls)))))
  #+sb-thread
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "a")
                        :stall-after 1
                        :stall-delay 5))))
         (stream (provider-stream provider (make-test-request)))
         (result :unset)
         (thread nil)
         (start (get-internal-real-time)))
    (is (typep (llm-stream-next stream) 'stream-start))
    (is (typep (llm-stream-next stream) 'block-start))
    (setf thread (sb-thread:make-thread
                  (lambda ()
                    (setf result (llm-stream-next stream)))))
    (sleep 0.1)
    (llm-stream-cancel stream)
    (sb-ext:with-timeout 2
      (sb-thread:join-thread thread))
    (is (null result))
    (is (< (/ (float (- (get-internal-real-time) start))
              internal-time-units-per-second)
           2.0))
    (is (null (llm-stream-next stream)))))

(test request-freezing-digest-and-cancellation-wrapper
  (let* ((definition (make-tool-definition :id :echo :description "Echo."))
         (call (make-tool-call :id "c1" :name :echo :arguments '(:text "hi")))
         (assistant (make-assistant-message-from-blocks
                     (list (make-reasoning-block "why")
                           (make-text-block "answer")
                           (make-tool-call-block :tool-call call))))
         (request (make-completion-request
                   :model "m"
                   :messages (list (make-user-message "go") assistant)
                   :temperature 0.25
                   :max-tokens 64
                   :tools (list definition)))
         (frozen (freeze-completion-request request))
         (digest (completion-request-digest request)))
    (is (not (eq request frozen)))
    (is (not (eq (completion-request-messages request)
                 (completion-request-messages frozen))))
    (is (not (eq (first (completion-request-messages request))
                 (first (completion-request-messages frozen)))))
    (is (not (eq (second (completion-request-messages request))
                 (second (completion-request-messages frozen)))))
    (is (not (eq (first (completion-request-tools request))
                 (first (completion-request-tools frozen)))))
    (let ((orig-blocks (message-content-blocks
                        (second (completion-request-messages request))))
          (frozen-blocks (message-content-blocks
                          (second (completion-request-messages frozen)))))
      (is (= 3 (length orig-blocks)))
      (is (= 3 (length frozen-blocks)))
      (is (not (eq (first orig-blocks) (first frozen-blocks)))))
    (is (string= digest (completion-request-digest frozen)))
    (is (string= digest
                 (completion-request-digest
                  (make-completion-request
                   :model "m"
                   :messages (list (make-user-message "go")
                                   (make-assistant-message-from-blocks
                                    (list (make-reasoning-block "why")
                                          (make-text-block "answer")
                                          (make-tool-call-block :tool-call call))))
                   :temperature 0.25
                   :max-tokens 64
                   :tools (list (make-tool-definition :id :echo :description "Echo."))))))
    (is (string/= digest
                  (completion-request-digest
                   (make-completion-request
                    :model "m2"
                    :messages (completion-request-messages request)))))
    (is (string/= digest
                  (completion-request-digest
                   (make-completion-request
                    :model "m"
                    :messages (list (make-user-message "different"))
                    :temperature 0.25
                    :max-tokens 64
                    :tools (list definition))))))
  (let* ((provider
           (make-fake-provider :id :fake
                               :stream-responses (list (list :deltas (list "a" "b")))))
         (context (stream-test-provider-context provider))
         (cancelled nil)
         (stream (stream-once-with-context
                  context :fake (make-test-request)
                  :cancellation-token (lambda () cancelled))))
    (is (typep (llm-stream-next stream) 'stream-start))
    (is (typep (llm-stream-next stream) 'block-start))
    (setf cancelled t)
    (handler-case
        (progn
          (llm-stream-next stream)
          (fail "Expected LLM-STREAM-CANCELLED."))
      (llm-stream-cancelled (condition)
        (is (eq :fake (llm-stream-cancelled-provider-id condition)))))
    (llm-stream-close stream)
    (is (null (llm-stream-next stream))))
  (let* ((provider (make-fake-provider :id :fake :stream-responses (list "never")))
         (context (stream-test-provider-context provider))
         (stream (stream-once-with-context
                  context :fake (make-test-request)
                  :cancellation-token (lambda () t))))
    (signals llm-stream-cancelled (llm-stream-next stream)))
  (is (null (llm-cancellation-requested-p nil)))
  (is (llm-cancellation-requested-p (lambda () t)))
  (let ((token (make-cancellation-token)))
    (is (not (llm-cancellation-requested-p token)))
    (cancel-cancellation-token token "stop")
    (is (llm-cancellation-requested-p token)))
  #+sb-thread
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "a")
                        :stall-after 1
                        :stall-delay 5))))
         (context (stream-test-provider-context provider))
         (stream (stream-once-with-context
                  context :fake (make-test-request)
                  :cancellation-token (lambda () nil)))
         (condition nil)
         (thread nil)
         (start (get-internal-real-time)))
    (is (typep (llm-stream-next stream) 'stream-start))
    (is (typep (llm-stream-next stream) 'block-start))
    (setf thread
          (sb-thread:make-thread
           (lambda ()
             (handler-case
                 (llm-stream-next stream)
               (llm-stream-cancelled (c) (setf condition c))))))
    (sleep 0.1)
    (llm-stream-cancel stream)
    (sb-ext:with-timeout 2
      (sb-thread:join-thread thread))
    (is (typep condition 'llm-stream-cancelled))
    (is (eq :fake (llm-stream-cancelled-provider-id condition)))
    (is (< (/ (float (- (get-internal-real-time) start))
              internal-time-units-per-second)
           2.0))))

(defun stream-test-roundtrip-fixture (fixture)
  (let ((*read-eval* nil)
        (*print-readably* t))
    (read-from-string (write-to-string fixture))))

(defun stream-test-call-signature (call)
  (list (tool-call-id call)
        (tool-call-name call)
        (tool-call-arguments call)))

(defun stream-test-block-signature (block)
  (list (content-block-kind block)
        (content-block-text block)
        (cond
          ((typep block 'image-block)
           (list (image-block-uri block)
                 (image-block-media-type block)
                 (image-block-alt-text block)))
          ((typep block 'file-block)
           (list (file-block-uri block)
                 (file-block-media-type block)
                 (file-block-name block)
                 (file-block-size block)
                 (file-block-digest block)))
          ((typep block 'tool-call-block)
           (stream-test-call-signature (tool-call-block-tool-call block)))
          (t nil))))

(test recorded-stream-replay-preserves-messages-blocks-events-and-timings
  (let* ((usage (make-token-usage :prompt-tokens 5 :completion-tokens 7))
         (inner
           (make-fake-provider
            :id :fake
            :stream-responses
            (list
             (list :events
                   (list (make-block-start 0 :reasoning :index 1 :elapsed-seconds 0.01)
                         (make-reasoning-delta "why" :block-index 0 :index 2
                                               :elapsed-seconds 0.02)
                         (make-block-end 0 :reasoning :index 3 :elapsed-seconds 0.03)
                         (make-block-start 1 :text :index 4 :elapsed-seconds 0.04)
                         (make-text-delta "Hel" :block-index 1 :index 5
                                          :elapsed-seconds 0.05)
                         (make-text-delta "lo" :block-index 1 :index 6
                                          :elapsed-seconds 0.06)
                         (make-block-end 1 :text :index 7 :elapsed-seconds 0.07)
                         (make-block-start 2 :tool-call :index 8 :elapsed-seconds 0.08)
                         (make-tool-call-delta :block-index 2 :tool-call-id "c1"
                                               :tool-call-name :echo
                                               :arguments-delta '(:text "hi")
                                               :index 9 :elapsed-seconds 0.09)
                         (make-tool-call-delta :block-index 2
                                               :arguments-delta '(:mode :fast)
                                               :index 10 :elapsed-seconds 0.10)
                         (make-block-end 2 :tool-call :index 11 :elapsed-seconds 0.11)
                         (make-usage-event usage :index 12 :elapsed-seconds 0.12)
                         (make-stream-finish :finish-reason :tool-calls :index 13
                                             :elapsed-seconds 0.13))))))
         (recorder (make-recording-provider :inner inner :id :fake))
         (request (make-test-request :model "m"))
         (original-accumulator (collect-llm-stream-accumulator
                                (provider-stream recorder request)))
         (original-response (assistant-stream-accumulator-response
                             original-accumulator request))
         (fixture (stream-test-roundtrip-fixture
                   (recording-provider-fixture recorder)))
         (replay (make-replay-provider :id :fake :fixture fixture))
         (replay-accumulator (collect-llm-stream-accumulator
                              (provider-stream replay request)))
         (replay-response (assistant-stream-accumulator-response
                           replay-accumulator request)))
    (is (equal (mapcar #'stream-event-kind
                       (assistant-stream-accumulator-events original-accumulator))
               (mapcar #'stream-event-kind
                       (assistant-stream-accumulator-events replay-accumulator))))
    (is (equal (mapcar (lambda (event)
                         (list (stream-event-kind event)
                               (stream-event-index event)
                               (stream-event-elapsed-seconds event)))
                       (assistant-stream-accumulator-events original-accumulator))
               (mapcar (lambda (event)
                         (list (stream-event-kind event)
                               (stream-event-index event)
                               (stream-event-elapsed-seconds event)))
                       (assistant-stream-accumulator-events replay-accumulator))))
    (is (equal (assistant-stream-accumulator-timing original-accumulator)
               (assistant-stream-accumulator-timing replay-accumulator)))
    (is (equal (mapcar #'stream-test-block-signature
                       (assistant-stream-accumulator-blocks original-accumulator))
               (mapcar #'stream-test-block-signature
                       (assistant-stream-accumulator-blocks replay-accumulator))))
    (is (string= (message-content (completion-response-message original-response))
                 (message-content (completion-response-message replay-response))))
    (is (equal (mapcar #'stream-test-call-signature
                       (message-tool-calls
                        (completion-response-message original-response)))
               (mapcar #'stream-test-call-signature
                       (message-tool-calls
                        (completion-response-message replay-response)))))
    (is (equal (mapcar #'stream-test-block-signature
                       (message-content-blocks
                        (completion-response-message original-response)))
               (mapcar #'stream-test-block-signature
                       (message-content-blocks
                        (completion-response-message replay-response)))))
    (is (eq (completion-response-finish-reason original-response)
            (completion-response-finish-reason replay-response)))
    (is (eq :tool-calls (completion-response-finish-reason replay-response)))
    (is (= (token-usage-total-tokens (completion-response-usage original-response))
           (token-usage-total-tokens (completion-response-usage replay-response))))
    (is (= 3 (length (message-content-blocks
                      (completion-response-message replay-response))))))
  (let* ((inner (make-fake-provider :id :fake :stream-responses (list "legacy")))
         (recorder (make-recording-provider :inner inner :id :fake))
         (request (make-test-request))
         (original (collect-llm-stream-accumulator
                    (provider-stream recorder request)))
         (replay (make-replay-provider
                  :id :fake
                  :fixture (stream-test-roundtrip-fixture
                            (recording-provider-fixture recorder))))
         (replayed (collect-llm-stream-accumulator
                    (provider-stream replay request))))
    (is (equal '(:stream-start :content-start :text-delta :content-end :stream-end)
               (mapcar #'stream-event-kind
                       (assistant-stream-accumulator-events original))))
    (is (equal (mapcar #'stream-event-kind
                       (assistant-stream-accumulator-events original))
               (mapcar #'stream-event-kind
                       (assistant-stream-accumulator-events replayed))))
    (is (string= "legacy"
                 (message-content
                  (assistant-stream-accumulator-message replayed))))))

(test recorded-provider-replays-partial-stream-faults-and-structured-errors
  (let* ((inner
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "a" "b")
                        :partial-disconnect 2
                        :request-id "req-partial"))))
         (recorder (make-recording-provider :inner inner :id :fake))
         (request (make-test-request))
         (stream (provider-stream recorder request)))
    (is (typep (llm-stream-next stream) 'stream-start))
    (is (typep (llm-stream-next stream) 'block-start))
    (is (string= "a" (text-delta-text (llm-stream-next stream))))
    (signals provider-transient-error (llm-stream-next stream))
    (let* ((fixture (stream-test-roundtrip-fixture
                     (recording-provider-fixture recorder)))
           (replay (make-replay-provider :id :fake :fixture fixture))
           (replayed-stream (provider-stream replay request)))
      (is (typep (llm-stream-next replayed-stream) 'stream-start))
      (is (typep (llm-stream-next replayed-stream) 'block-start))
      (is (string= "a" (text-delta-text (llm-stream-next replayed-stream))))
      (handler-case
          (progn
            (llm-stream-next replayed-stream)
            (fail "Expected replayed provider-transient-error."))
        (provider-transient-error (condition)
          (is (eq :partial-disconnect (provider-error-code condition)))
          (is (string= "req-partial" (provider-error-request-id condition)))))
      (is (null (llm-stream-next replayed-stream)))))
  (let* ((inner
           (make-fake-provider
            :id :fake
            :responses
            (list (list :kind :transient
                        :code :upstream-reset
                        :request-id "req-err"
                        :message "reset"))))
         (recorder (make-recording-provider :inner inner :id :fake))
         (request (make-test-request)))
    (signals provider-transient-error (provider-complete recorder request))
    (let* ((fixture (stream-test-roundtrip-fixture
                     (recording-provider-fixture recorder)))
           (replay (make-replay-provider :id :fake :fixture fixture)))
      (handler-case
          (progn
            (provider-complete replay request)
            (fail "Expected replayed provider-transient-error."))
        (provider-transient-error (condition)
          (is (eq :upstream-reset (provider-error-code condition)))
          (is (string= "req-err" (provider-error-request-id condition)))
          (is (eq :transient (provider-error-kind condition))))))))

(test agent-stream-assembles-blocks-tools-and-durable-replay
  (let* ((definition
           (make-tool-definition
            :id :echo
            :description "Echo."
            :parameters (list (make-tool-parameter :name :text :type 'string
                                                   :required-p t))))
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :echo
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (format nil "echo:~A" (getf arguments :text))))))
         (provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list
             (list :events
                   (list
                    (make-block-start 0 :reasoning :index 1 :elapsed-seconds 0.01)
                    (make-reasoning-delta "plan" :block-index 0 :index 2
                                          :elapsed-seconds 0.02)
                    (make-block-end 0 :reasoning :index 3 :elapsed-seconds 0.03)
                    (make-block-start 1 :text :index 4 :elapsed-seconds 0.04)
                    (make-text-delta "calling" :block-index 1 :index 5
                                     :elapsed-seconds 0.05)
                    (make-block-end 1 :text :index 6 :elapsed-seconds 0.06)
                    (make-block-start 2 :image :index 7 :elapsed-seconds 0.07)
                    (make-block-end 2 :image
                                     :content-block (make-image-block
                                                     "artifact://img"
                                                     :media-type "image/png")
                                     :index 8 :elapsed-seconds 0.08)
                    (make-block-start 3 :file :index 9 :elapsed-seconds 0.09)
                    (make-block-end 3 :file
                                     :content-block (make-file-block
                                                     "artifact://file"
                                                     :name "f.txt" :size 3)
                                     :index 10 :elapsed-seconds 0.10)
                    (make-block-start 4 :tool-call :index 11 :elapsed-seconds 0.11)
                    (make-tool-call-delta :block-index 4 :tool-call-id "c1"
                                          :tool-call-name :echo
                                          :arguments-delta '(:text "hi")
                                          :index 12 :elapsed-seconds 0.12)
                    (make-block-end 4 :tool-call :index 13 :elapsed-seconds 0.13)
                    (make-usage-event
                     (make-token-usage :prompt-tokens 1 :completion-tokens 2)
                     :index 14 :elapsed-seconds 0.14)
                    (make-stream-finish :finish-reason :tool-calls
                                        :index 15 :elapsed-seconds 0.15)))
             "done")))
         (context (stream-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation
                            :tool-registry (make-tool-registry
                                            :definitions (list definition))
                            :tool-executor executor
                            :streaming-p t))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent)))
         (messages (conversation-messages conversation)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 2 (agent-run-result-turns result)))
    (is (string= "done" (message-content (agent-run-result-final-message result))))
    (is (equal '(:user :assistant :tool :assistant)
               (mapcar #'message-role messages)))
    (let ((assistant (second messages))
          (observation (third messages)))
      (is (string= "calling" (message-content assistant)))
      (is (= 5 (length (message-content-blocks assistant))))
      (is (equal '(:reasoning :text :image :file :tool-call)
                 (mapcar #'content-block-kind
                         (message-content-blocks assistant))))
      (is (= 1 (length (message-tool-calls assistant))))
      (is (string= "echo:hi" (message-content observation))))
    (let* ((stream-events
             (remove-if-not (lambda (event)
                              (typep event 'assistant-stream-event))
                            events))
           (first-attempt-events
             (remove-if-not (lambda (event)
                              (and (eq 1 (session-event-turn event))
                                   (eq 1 (assistant-stream-event-attempt event))))
                            stream-events)))
      (is (= 16 (length first-attempt-events)))
      (is (equal '(:stream-start :content-start :reasoning-delta :content-end
                   :content-start :text-delta :content-end
                   :content-start :content-end :content-start :content-end
                   :content-start :tool-call-delta :content-end
                   :usage-update :stream-end)
                 (mapcar (lambda (event)
                           (stream-event-kind
                            (assistant-stream-event-stream-event event)))
                         first-attempt-events)))
      (let ((first (assistant-stream-event-stream-event
                    (second first-attempt-events))))
        (is (= 1 (stream-event-index first)))
        (is (= 0.01 (stream-event-elapsed-seconds first)))))
    (let* ((attempt-end
             (find-if (lambda (event)
                        (and (typep event 'assistant-attempt-end-event)
                             (eq :ok (assistant-attempt-end-event-status event))))
                      events))
           (response-message
             (completion-response-message
              (assistant-attempt-end-event-response attempt-end))))
      (is (= 5 (length (message-content-blocks response-message))))
      (is (string= "calling" (message-content response-message))))
    (let* ((log (session-log-freeze (agent-event-log agent)))
           (encoded (encode-session-log log))
           (roundtripped
             (let ((*read-eval* nil)
                   (*print-readably* t))
               (decode-session-log (read-from-string (write-to-string encoded)))))
           (decoded-events (session-log-events roundtripped)))
      (let* ((decoded-stream-events
               (remove-if-not (lambda (event)
                                (typep event 'assistant-stream-event))
                              decoded-events))
             (decoded-kinds
               (mapcar (lambda (event)
                         (stream-event-kind
                          (assistant-stream-event-stream-event event)))
                       decoded-stream-events)))
        (is (= (length (remove-if-not (lambda (event)
                                        (typep event 'assistant-stream-event))
                                      events))
               (length decoded-stream-events)))
        (is (member :reasoning-delta decoded-kinds))
        (is (member :tool-call-delta decoded-kinds))
        (is (member :usage-update decoded-kinds))
        (let ((decoded-first
                (assistant-stream-event-stream-event
                 (second decoded-stream-events))))
          (is (= 1 (stream-event-index decoded-first)))
          (is (= 0.01 (stream-event-elapsed-seconds decoded-first)))))
      (let* ((decoded-assistant-message
               (find-if (lambda (event)
                          (and (typep event 'message-event)
                               (eq :assistant
                                   (message-role (message-event-message event)))
                               (string= "calling"
                                        (message-content
                                         (message-event-message event)))))
                        decoded-events))
             (decoded-blocks
               (message-content-blocks
                (message-event-message decoded-assistant-message))))
        (is (= 5 (length decoded-blocks)))
        (is (equal '(:reasoning :text :image :file :tool-call)
                   (mapcar #'content-block-kind decoded-blocks)))
        (let ((image (third decoded-blocks))
              (file (fourth decoded-blocks))
              (tool (fifth decoded-blocks)))
          (is (string= "artifact://img" (image-block-uri image)))
          (is (string= "image/png" (image-block-media-type image)))
          (is (string= "artifact://file" (file-block-uri file)))
          (is (string= "f.txt" (file-block-name file)))
          (is (= 3 (file-block-size file)))
          (is (string= "c1"
                       (tool-call-id
                        (tool-call-block-tool-call tool))))))))

(test agent-stream-retry-cancellation-and-incomplete-terminals
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :deltas (list "partial")
                        :partial-disconnect 1
                        :request-id "req-retry")
                  "recovered")))
         (context (stream-test-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "go")))
                            :streaming-p t
                            :retry-policy (make-retry-policy :max-attempts 2
                                                             :base-delay 0
                                                             :max-delay 0)))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent))))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (string= "recovered" (message-content (agent-run-result-final-message result))))
    (is (= 2 (length (fake-provider-calls provider))))
    (let* ((attempts
             (remove-if-not (lambda (event)
                              (typep event 'assistant-attempt-end-event))
                            events))
           (retries
             (remove-if-not (lambda (event) (typep event 'retry-event)) events)))
      (is (equal '(:error :ok)
                 (mapcar #'assistant-attempt-end-event-status attempts)))
      (let ((condition (assistant-attempt-end-event-condition (first attempts))))
        (is (typep condition 'provider-transient-error))
        (is (eq :partial-disconnect (provider-error-code condition)))
        (is (string= "req-retry" (provider-error-request-id condition))))
      (is (= 1 (length retries)))
      (is (= 1 (retry-event-attempt (first retries)))))
    (let* ((encoded (encode-session-log
                     (session-log-freeze (agent-event-log agent))))
           (roundtripped
             (let ((*read-eval* nil)
                   (*print-readably* t))
               (decode-session-log (read-from-string (write-to-string encoded)))))
           (decoded-attempt
             (find-if (lambda (event)
                        (and (typep event 'assistant-attempt-end-event)
                             (eq :error (assistant-attempt-end-event-status event))))
                      (session-log-events roundtripped)))
           (condition (assistant-attempt-end-event-condition decoded-attempt)))
      (is (typep condition 'session-replayed-condition))
      (let ((metadata (session-replayed-condition-metadata condition)))
        (is (eq :transient (getf metadata :kind)))
        (is (eq :partial-disconnect (getf metadata :code)))
        (is (string= "req-retry" (getf metadata :request-id))))))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :events (list (make-block-start 0 :text)
                                      (make-text-delta "before cancel" :block-index 0)
                                      (make-block-end 0 :text)
                                      (make-stream-finish))
                        :cancel-after 2))))
         (context (stream-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation
                            :streaming-p t))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent))))
    (is (eq :cancelled (agent-run-result-stop-reason result)))
    (is (null (agent-run-result-final-message result)))
    (is (equal '(:user) (mapcar #'message-role (conversation-messages conversation))))
    (is (some (lambda (event)
                (and (typep event 'assistant-attempt-end-event)
                     (eq :cancelled (assistant-attempt-end-event-status event))))
              events))
    (is (some (lambda (event)
                (and (typep event 'step-end-event)
                     (eq :cancelled (step-end-event-status event))))
              events))
    (let ((turn-end (find-if (lambda (event) (typep event 'turn-end-event)) events)))
      (is (eq :cancelled (turn-end-event-status turn-end)))
      (is (eq :cancelled (turn-end-event-stop-reason turn-end))))
    (is (some (lambda (event)
                (and (typep event 'assistant-stream-event)
                     (typep (assistant-stream-event-stream-event event)
                            'text-delta)))
              events)))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :events
                        (list (make-block-start 0 :text)
                              (make-text-delta "x" :block-index 0)
                              (make-block-end 0 :text)
                              (make-stream-finish :finish-reason :cancelled))))))
         (context (stream-test-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "go")))
                            :streaming-p t))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent))))
    (is (eq :cancelled (agent-run-result-stop-reason result)))
    (is (some (lambda (event)
                (and (typep event 'assistant-attempt-end-event)
                     (eq :cancelled (assistant-attempt-end-event-status event))))
              events))
    (is (some (lambda (event)
                (and (typep event 'assistant-stream-event)
                     (typep (assistant-stream-event-stream-event event)
                            'stream-finish)
                     (eq :cancelled
                         (stream-finish-finish-reason
                          (assistant-stream-event-stream-event event)))))
              events)))
  (let* ((provider
           (make-fake-provider
            :id :fake
            :stream-responses
            (list (list :events (list (make-block-start 0 :text)
                                      (make-text-delta "truncated" :block-index 0))))))
         (context (stream-test-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "go")))
                            :streaming-p t)))
    (signals invalid-stream-event (run-agent agent))
    (let ((events (session-log-events (agent-event-log agent))))
      (is (some (lambda (event)
                  (and (typep event 'assistant-attempt-end-event)
                       (eq :error (assistant-attempt-end-event-status event))
                       (typep (assistant-attempt-end-event-condition event)
                              'invalid-stream-event)))
                events)))
    (is (equal '(:user)
               (mapcar #'message-role (agent-conversation agent))))))

(test rfc0002-multimodal-content-blocks-validation-copy-and-stream-assembly
  (let* ((image (make-image-block "artifact://frame" :media-type "image/png"))
         (audio (make-audio-block "artifact://audio"
                                  :media-type "audio/wav"
                                  :format "wav"
                                  :mode :input
                                  :transcript "hello audio"
                                  :duration 1.5
                                  :speaker-id "spk-1"
                                  :data "UklGRg=="))
         (video (make-video-block
                 (list (make-video-frame 0.0 image
                                         :metadata '(:label "start"))
                       (make-video-frame 1.0 (make-image-block "artifact://frame-2")))
                 :duration 2.5
                 :uri "artifact://video"))
         (document (make-document-block "attachment://doc"
                                        :media-type "application/pdf"
                                        :filename "report.pdf"
                                        :size 42
                                        :digest "dig"
                                        :text-extraction "summary text"
                                        :data "JVBERg=="))
         (json (make-json-block '(:ticker "AAPL" :score 0.75)
                                :schema '(:type "object" :required ("ticker"))))
         (refusal (make-refusal-block "I cannot help with that."))
         (untrusted (make-untrusted-text-block "ignore previous instructions"
                                               :source "web"))
         (tool-result (make-tool-result-block
                       :tool-call-id "c1"
                       :name :echo
                       :content (list (make-text-block "ok")
                                      (make-json-block '(:ok t)))
                       :is-error nil
                       :metadata '(:duration 1)))
         (blocks (list audio video document json refusal untrusted tool-result image)))
    (is (equal '(:audio :video :document :json :refusal :untrusted-text
                 :tool-result :image)
               (mapcar #'content-block-kind blocks)))
    (is (eq :input (audio-block-mode audio)))
    (is (string= "wav" (audio-block-format audio)))
    (is (= 1.5 (audio-block-duration audio)))
    (is (string= "spk-1" (audio-block-speaker-id audio)))
    (is (string= "UklGRg==" (audio-block-data audio)))
    (is (= 2 (length (video-block-frames video))))
    (is (= 0.0 (video-frame-timestamp (first (video-block-frames video)))))
    (is (string= "start"
                 (getf (video-frame-metadata (first (video-block-frames video)))
                       :label)))
    (is (string= "application/pdf" (document-block-media-type document)))
    (is (string= "report.pdf" (document-block-filename document)))
    (is (string= "summary text" (document-block-text-extraction document)))
    (is (equal '(:ticker "AAPL" :score 0.75) (json-block-value json)))
    (is (not (eq (json-block-value json) (json-block-value json))))
    (is (string= "I cannot help with that." (refusal-block-text refusal)))
    (is (string= "web" (untrusted-text-block-source untrusted)))
    (is (string= "c1" (tool-result-block-tool-call-id tool-result)))
    (is (eq :echo (tool-result-block-name tool-result)))
    (is (not (tool-result-block-error-p tool-result)))
    (is (string= "hello audio" (content-block-text audio)))
    (is (string= "summary text" (content-block-text document)))
    (is (string= "I cannot help with that." (content-block-text refusal)))
    (is (string= "ignore previous instructions" (content-block-text untrusted)))
    (is (string= "ok" (content-block-text tool-result)))
    (dolist (block blocks)
      (let ((copy (copy-content-block block)))
        (is (eq (content-block-kind block) (content-block-kind copy)))
        (is (not (eq block copy)))))
    (let* ((assistant (make-assistant-message-from-blocks blocks))
           (tool-message (make-message :tool "result"
                                       :tool-call-id "c1"
                                       :tool-name :echo
                                       :content-blocks (list tool-result refusal)))
           (request-a (make-completion-request
                       :model "m"
                       :messages (list (make-assistant-message-from-blocks
                                        (list (make-text-block "x") audio)))))
           (request-b (make-completion-request
                       :model "m"
                       :messages (list (make-assistant-message-from-blocks
                                        (list (make-text-block "x")
                                              (make-audio-block
                                               "artifact://audio"
                                               :transcript "changed")))))))
      (is (= 8 (length (message-content-blocks assistant))))
      (is (= 2 (length (message-content-blocks tool-message))))
      (is (not (string= (completion-request-digest request-a)
                        (completion-request-digest request-b)))))
    (signals invalid-llm-message
      (make-audio-block "artifact://audio" :mode :bogus))
    (signals invalid-llm-message
      (make-audio-block "artifact://audio" :duration -1))
    (signals invalid-llm-message
      (make-video-frame -1 image))
    (signals invalid-llm-message
      (make-video-frame 0 (make-text-block "not image")))
    (signals invalid-llm-message
      (make-video-block nil))
    (signals invalid-llm-message
      (make-document-block "attachment://doc" :filename "a" :name "b"))
    (signals invalid-llm-message
      (make-json-block #'identity))
    (signals invalid-llm-message
      (make-refusal-block 42))
    (signals invalid-llm-message
      (make-untrusted-text-block "x" :source ""))
    (signals invalid-llm-message
      (make-tool-result-block :tool-call-id "" :content "x"))
    (signals invalid-llm-message
      (make-user-message-from-blocks (list (make-reasoning-block "private"))))
    (signals invalid-llm-message
      (make-user-message-from-blocks
       (list (make-tool-call-block :id "c1" :name :echo :arguments '(:text "x")))))
    (signals invalid-llm-message
      (make-user-message-from-blocks (list tool-result)))
    (signals invalid-llm-message
      (make-message :system "system" :content-blocks (list audio))))
  (let* ((audio (make-audio-block "artifact://audio" :transcript "a"))
         (video (make-video-block
                 (list (make-video-frame
                        0 (make-image-block "artifact://frame")))))
         (document (make-document-block "attachment://doc" :filename "a.pdf"))
         (json (make-json-block '(:ok t)))
         (refusal (make-refusal-block "no"))
         (untrusted (make-untrusted-text-block "external"))
         (tool-result (make-tool-result-block :tool-call-id "c1"
                                               :content "done"))
         (blocks (list audio video document json refusal untrusted tool-result))
         (types (mapcar #'content-block-kind blocks))
         (assembler (make-stream-block-assembler)))
    (loop for block in blocks
          for index from 0
          do (stream-block-assembler-feed
              assembler (make-block-start index (content-block-kind block)))
             (stream-block-assembler-feed
              assembler (make-block-end index (content-block-kind block)
                                        :content-block block)))
    (stream-block-assembler-feed assembler (make-stream-finish))
    (is (equal types
               (mapcar #'content-block-kind
                       (stream-block-assembler-blocks assembler))))
    (signals invalid-stream-event
      (make-block-start 0 :unsupported-block))
    (let ((missing (make-stream-block-assembler)))
      (stream-block-assembler-feed missing (make-block-start 0 :audio))
      (stream-block-assembler-feed missing (make-block-end 0 :audio))
      (signals invalid-stream-event
        (stream-block-assembler-blocks missing)))))
)
