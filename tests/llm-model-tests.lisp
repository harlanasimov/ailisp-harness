(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.llm.model)

(defclass <list-llm-stream> (<llm-stream>)
  ((events :initarg :events
           :reader list-llm-stream-events)
   (position :initform 0
             :accessor list-llm-stream-position)
   (closed-p :initform nil
             :accessor list-llm-stream-closed-p)
   (error-after :initarg :error-after
                :initform nil
                :reader list-llm-stream-error-after)))

(defmethod llm-stream-next ((stream <list-llm-stream>))
  (when (list-llm-stream-closed-p stream)
    (return-from llm-stream-next nil))
  (let ((position (list-llm-stream-position stream))
        (events (list-llm-stream-events stream)))
    (when (and (list-llm-stream-error-after stream)
               (>= position (list-llm-stream-error-after stream)))
      (error "Synthetic stream failure."))
    (if (< position (length events))
        (prog1 (nth position events)
          (setf (list-llm-stream-position stream) (1+ position)))
        nil)))

(defmethod llm-stream-close ((stream <list-llm-stream>))
  (setf (list-llm-stream-closed-p stream) t)
  nil)

(test message-constructors-and-accessors
  (let ((message (make-message :user "hi")))
    (is (typep message '<message>))
    (is (eq :user (message-role message)))
    (is (string= "hi" (message-content message))))
  (is (eq :system (message-role (make-system-message "s"))))
  (is (eq :user (message-role (make-user-message "u"))))
  (is (eq :assistant (message-role (make-assistant-message "a"))))
  (is (eq :tool (message-role (make-tool-message "t")))))

(test message-validation
  (handler-case
      (progn
        (make-message :invalid "x")
        (fail "Expected INVALID-LLM-MESSAGE to be signaled."))
    (invalid-llm-message (condition)
      (is (stringp (invalid-llm-message-reason condition)))))
  (signals invalid-llm-message (make-message :user 42)))

(test completion-request-validation-and-copy
  (let* ((messages (list (make-user-message "hello")))
         (request (make-completion-request
                   :model "test-model"
                   :messages messages
                   :temperature 0.5
                   :max-tokens 128)))
    (is (string= "test-model" (completion-request-model request)))
    (is (= 1 (length (completion-request-messages request))))
    (is (= 0.5 (completion-request-temperature request)))
    (is (= 128 (completion-request-max-tokens request)))
    (setf (car messages) nil)
    (is (typep (first (completion-request-messages request)) '<message>)))
  (signals invalid-completion-request
    (make-completion-request :model "" :messages (list (make-user-message "x"))))
  (signals invalid-completion-request
    (make-completion-request :model "m" :messages nil))
  (signals invalid-completion-request
    (make-completion-request :model "m" :messages (list "not-a-message")))
  (signals invalid-completion-request
    (make-completion-request :model "m"
                             :messages (list (make-user-message "x"))
                             :temperature -1))
  (signals invalid-completion-request
    (make-completion-request :model "m"
                             :messages (list (make-user-message "x"))
                             :max-tokens 0)))

(test token-usage-computes-total
  (let ((usage (make-token-usage :prompt-tokens 10 :completion-tokens 5)))
    (is (= 10 (token-usage-prompt-tokens usage)))
    (is (= 5 (token-usage-completion-tokens usage)))
    (is (= 15 (token-usage-total-tokens usage))))
  (let ((usage (make-token-usage :prompt-tokens 10
                                 :completion-tokens 5
                                 :total-tokens 20)))
    (is (= 20 (token-usage-total-tokens usage))))
  (let ((usage (make-token-usage :prompt-tokens 10)))
    (is (null (token-usage-total-tokens usage))))
  (signals invalid-completion-response
    (make-token-usage :prompt-tokens -1))
  (signals invalid-completion-response
    (make-token-usage :total-tokens -1)))

(test completion-response-validation
  (let* ((message (make-assistant-message "answer"))
         (usage (make-token-usage :prompt-tokens 1 :completion-tokens 2))
         (response (make-completion-response
                    :message message
                    :finish-reason :length
                    :model "test-model"
                    :usage usage)))
    (is (eq message (completion-response-message response)))
    (is (eq :length (completion-response-finish-reason response)))
    (is (string= "test-model" (completion-response-model response)))
    (is (eq usage (completion-response-usage response))))
  (signals invalid-completion-response
    (make-completion-response :message (make-user-message "wrong role")
                              :model "m"))
  (signals invalid-completion-response
    (make-completion-response :message (make-assistant-message "x")
                              :finish-reason nil
                              :model "m"))
  (signals invalid-completion-response
    (make-completion-response :message (make-assistant-message "x")
                              :model ""))
  (signals invalid-completion-response
    (make-completion-response :message (make-assistant-message "x")
                              :model "m"
                              :usage :invalid)))

(test stream-event-validation
  (let ((delta (make-text-delta "chunk")))
    (is (typep delta '<text-delta>))
    (is (typep delta '<stream-event>))
    (is (string= "chunk" (text-delta-text delta))))
  (let ((finish (make-stream-finish)))
    (is (typep finish '<stream-finish>))
    (is (eq :stop (stream-finish-finish-reason finish)))
    (is (null (stream-finish-usage finish))))
  (signals invalid-stream-event (make-text-delta 42))
  (signals invalid-stream-event (make-stream-finish :finish-reason nil))
  (signals invalid-stream-event (make-stream-finish :usage :invalid)))

(test collect-llm-stream-returns-values-and-closes
  (let* ((usage (make-token-usage :prompt-tokens 2 :completion-tokens 3))
         (stream (make-instance
                  '<list-llm-stream>
                  :events (list (make-text-delta "Hel")
                                (make-text-delta "lo")
                                (make-stream-finish :finish-reason :stop
                                                    :usage usage)))))
    (multiple-value-bind (text finish collected-usage events)
        (collect-llm-stream stream)
      (is (string= "Hello" text))
      (is (eq :stop finish))
      (is (eq usage collected-usage))
      (is (= 3 (length events)))
      (is (typep (first events) '<text-delta>))
      (is (typep (third events) '<stream-finish>)))
    (is (list-llm-stream-closed-p stream))
    (is (null (llm-stream-next stream)))))

(test collect-llm-stream-optionally-keeps-open-and-closes-on-error
  (let ((stream (make-instance
                 '<list-llm-stream>
                 :events (list (make-text-delta "a")))))
    (multiple-value-bind (text finish usage events)
        (collect-llm-stream stream :close nil)
      (is (string= "a" text))
      (is (null finish))
      (is (null usage))
      (is (= 1 (length events))))
    (is (not (list-llm-stream-closed-p stream)))
    (llm-stream-close stream)
    (is (list-llm-stream-closed-p stream)))
  (let ((stream (make-instance
                 '<list-llm-stream>
                 :events (list (make-text-delta "a")
                               (make-text-delta "b"))
                 :error-after 1)))
    (signals error (collect-llm-stream stream))
    (is (list-llm-stream-closed-p stream))))

(test assistant-tool-call-and-tool-observation-messages
  (let* ((call (make-tool-call :id "call-1" :name :echo :arguments (list :text "hi")))
         (assistant (make-assistant-message "" :tool-calls (list call)))
         (tool (make-tool-message "echo:hi"
                                  :tool-call-id "call-1"
                                  :tool-name :echo)))
    (is (equal (list call) (message-tool-calls assistant)))
    (is (string= "" (message-content assistant)))
    (is (null (message-tool-call-id assistant)))
    (is (null (message-tool-name assistant)))
    (is (string= "call-1" (message-tool-call-id tool)))
    (is (eq :echo (message-tool-name tool)))
    (is (null (message-tool-calls tool)))))

(test message-tool-metadata-validation
  (let ((call (make-tool-call :id "c1" :name :echo)))
    (signals invalid-llm-message
      (make-message :user "x" :tool-calls (list call)))
    (signals invalid-llm-message
      (make-message :assistant "x" :tool-calls (list "not-a-call")))
    (signals invalid-llm-message
      (make-message :assistant "x" :tool-call-id "c1"))
    (signals invalid-llm-message
      (make-message :assistant "x" :tool-name :echo))
    (signals invalid-llm-message
      (make-message :tool "x" :tool-call-id ""))
    (signals invalid-llm-message
      (make-message :tool "x" :tool-name "echo"))))

(test completion-request-tools
  (let* ((definition (make-tool-definition
                      :id :echo
                      :description "Echo text."
                      :parameters (list (make-tool-parameter
                                         :name :text
                                         :type 'string
                                         :required-p t))))
         (request (make-completion-request
                   :model "m"
                   :messages (list (make-user-message "hi"))
                   :tools (list definition))))
    (is (equal (list definition) (completion-request-tools request))))
  (signals invalid-completion-request
    (make-completion-request :model "m"
                             :messages (list (make-user-message "hi"))
                             :tools (list :not-a-definition))))
