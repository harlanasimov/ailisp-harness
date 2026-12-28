(in-package #:ailh-tests)

(in-suite :ailh-agent)

(defun agent-echo-definition ()
  (make-tool-definition
   :id :echo
   :description "Echo text."
   :parameters (list (make-tool-parameter :name :text
                                          :type 'string
                                          :required-p t))))

(defun agent-echo-executor (&optional received-log)
  (make-standalone-tool-executor
   :handlers
   (list :echo
         (lambda (arguments execution-context)
           (when received-log
             (vector-push-extend (list arguments execution-context) received-log))
           (format nil "echo:~A" (getf arguments :text))))))

(defclass reentrant-provider (llm-provider)
  ((agent :initarg :agent
          :initform nil
          :accessor reentrant-provider-agent)))

(defmethod provider-complete ((provider reentrant-provider) request)
  (declare (ignore request))
  (handler-case
      (progn
        (run-agent (reentrant-provider-agent provider))
        (make-completion-response
         :message (make-assistant-message "not-guarded")
         :model "test-model"))
    (agent-already-running ()
      (make-completion-response
       :message (make-assistant-message "guarded")
       :model "test-model"))))

(test conversation-appends-and-copies
  (let* ((first (make-user-message "hello"))
         (second (make-assistant-message "hi"))
         (conversation (make-conversation :messages (list first))))
    (is (= 1 (conversation-length conversation)))
    (is (eq first (conversation-last-message conversation)))
    (is (equal (list first) (conversation-messages conversation)))
    (is (eq second (conversation-append-message conversation second)))
    (is (= 2 (conversation-length conversation)))
    (is (eq second (conversation-last-message conversation)))
    (let ((messages (conversation-messages conversation)))
      (is (equal (list first second) messages))
      (setf (car messages) nil)
      (is (equal (list first second) (conversation-messages conversation)))))
  (let ((conversation (make-conversation)))
    (is (= 0 (conversation-length conversation)))
    (is (null (conversation-messages conversation)))
    (is (null (conversation-last-message conversation)))))

(test standalone-conversation-is-event-backed
  (let* ((conversation (make-conversation
                        :messages (list (make-user-message "hello"))))
         (log (ailh-agent-runtime::%conversation-event-log conversation)))
    (conversation-append-message conversation (make-assistant-message "hi"))
    (is (= 2 (session-log-length log)))
    (is (every (lambda (event)
                 (typep event 'message-event))
               (session-log-events log)))
    (is (equal '(:user :assistant)
               (mapcar #'message-role
                       (mapcar #'message-event-message
                               (session-log-events log)))))
    (is (equal '("hello" "hi")
               (mapcar #'message-content (conversation-messages conversation))))))

(test conversation-system-prompt-and-bulk-append
  (let ((conversation
          (make-conversation
           :system-prompt "be brief"
           :messages (list (make-user-message "hi")))))
    (is (= 2 (conversation-length conversation)))
    (is (equal '(:system :user)
               (mapcar #'message-role (conversation-messages conversation)))))
  (signals invalid-agent-configuration (make-conversation :system-prompt 42))
  (let ((conversation (make-conversation)))
    (is (eq conversation
            (conversation-append-messages
             conversation
             (list (make-user-message "a") (make-user-message "b")))))
    (is (= 2 (conversation-length conversation)))))

(test trace-records-indexed-steps
  (let* ((trace (make-agent-trace))
         (request (make-test-request))
         (response (make-completion-response
                    :message (make-assistant-message "ok")
                    :model "test-model"))
         (model-step (make-model-step :turn 1 :request request :response response))
         (call (make-tool-call :id "c1" :name :echo :arguments (list :text "hi")))
         (tool-step (make-tool-step :turn 1
                                    :tool-call call
                                    :arguments (list :text "hi")
                                    :result "ok")))
    (is (= 0 (agent-trace-length trace)))
    (is (eq model-step (agent-trace-add-step trace model-step)))
    (is (eq tool-step (agent-trace-add-step trace tool-step)))
    (is (= 1 (agent-step-index model-step)))
    (is (= 2 (agent-step-index tool-step)))
    (is (= 1 (agent-step-turn model-step)))
    (is (eq :model-call (agent-step-kind model-step)))
    (is (eq :tool-call (agent-step-kind tool-step)))
    (is (eq :ok (agent-step-status model-step)))
    (is (eq request (model-step-request model-step)))
    (is (eq response (model-step-response model-step)))
    (is (eq call (tool-step-tool-call tool-step)))
    (is (equal '(:text "hi") (tool-step-arguments tool-step)))
    (is (string= "ok" (tool-step-result tool-step)))
    (is (equal (list model-step tool-step) (agent-trace-steps trace)))
    (is (eq trace (agent-trace-clear trace)))
    (is (= 0 (agent-trace-length trace))))
  (let* ((trace (make-agent-trace))
         (condition (make-condition 'simple-error))
         (step (make-model-step :turn 1 :status :error :condition condition)))
    (agent-trace-add-step trace step)
    (is (eq :error (agent-step-status step)))
    (is (eq condition (agent-step-condition step)))))

(test make-agent-validates-configuration
  (let* ((context (make-context))
         (agent (make-standalone-agent :context context :provider-id :fake :model "m")))
    (is (eq context (agent-context agent)))
    (is (eq :fake (agent-provider-id agent)))
    (is (string= "m" (agent-model agent)))
    (is (typep (agent-conversation agent) 'conversation))
    (is (typep (agent-tool-registry agent) 'tool-registry))
    (is (typep (agent-tool-executor agent) 'tool-executor))
    (is (typep (agent-trace agent) 'agent-trace-log))
    (is (= 24 (agent-max-turns agent)))
    (is (typep (agent-retry-policy agent) 'retry-policy))
    (is (null (agent-temperature agent)))
    (is (null (agent-max-tokens agent)))
    (is (null (agent-timeout agent)))
    (is (not (agent-running-p agent))))
  (signals invalid-agent-configuration
    (make-standalone-agent :context nil :provider-id :fake :model "m"))
  (signals invalid-agent-configuration
    (make-standalone-agent :context (make-context) :provider-id nil :model "m"))
  (signals invalid-agent-configuration
    (make-standalone-agent :context (make-context) :provider-id :fake :model ""))
  (signals invalid-agent-configuration
    (make-standalone-agent :context (make-context) :provider-id :fake :model "m" :max-turns 0))
  (signals invalid-agent-configuration
    (make-standalone-agent :context (make-context) :provider-id :fake :model "m" :temperature -1))
  (signals invalid-agent-configuration
    (make-standalone-agent :context (make-context) :provider-id :fake :model "m" :max-tokens 0))
  (signals invalid-agent-configuration
    (make-standalone-agent :context (make-context) :provider-id :fake :model "m" :timeout 0))
  (signals invalid-agent-configuration
    (make-standalone-agent :context (make-context) :provider-id :fake :model "m"
                :conversation (make-conversation)
                :system-prompt "sys")))

(test agent-completes-without-tools
  (let* ((provider (make-fake-provider :id :fake :responses (list "final answer")))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :system-prompt "Be helpful"
                        :messages (list (make-user-message "hello"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :conversation conversation
                            :temperature 0.2
                            :max-tokens 64))
         (result (run-agent agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 1 (agent-run-result-turns result)))
    (is (string= "final answer"
                 (message-content (agent-run-result-final-message result))))
    (is (eq :assistant (message-role (agent-run-result-final-message result))))
    (is (typep (agent-run-result-last-response result) 'completion-response))
    (is (equal '(:system :user :assistant)
               (mapcar #'message-role (conversation-messages conversation))))
    (let ((steps (agent-trace-steps (agent-trace agent))))
      (is (= 1 (length steps)))
      (let* ((step (first steps))
             (request (model-step-request step)))
        (is (typep step 'model-step))
        (is (= 1 (agent-step-index step)))
        (is (= 1 (agent-step-turn step)))
        (is (eq :model-call (agent-step-kind step)))
        (is (eq :ok (agent-step-status step)))
        (is (string= "test-model" (completion-request-model request)))
        (is (approx= 0.2 (completion-request-temperature request)))
        (is (= 64 (completion-request-max-tokens request)))
        (is (= 2 (length (completion-request-messages request))))
        (is (null (completion-request-tools request)))
        (is (eq (agent-run-result-last-response result)
                (model-step-response step)))))
    (let ((calls (fake-provider-calls provider)))
      (is (= 1 (length calls)))
      (is (eq :complete (getf (first calls) :operation))))
    (is (not (agent-running-p agent)))))

(test agent-executes-tool-calls-and-observes
  (let* ((definition (agent-echo-definition))
         (handled (make-array 0 :adjustable t :fill-pointer 0))
         (executor (agent-echo-executor handled))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :content ""
                                   :tool-calls (list (list :id "call-1"
                                                           :name :echo
                                                           :arguments (list :text "hi"))))
                             "done")))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :system-prompt "sys"
                        :messages (list (make-user-message "go"))))
         (registry (make-tool-registry :definitions (list definition)))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :conversation conversation
                            :tool-registry registry
                            :tool-executor executor))
         (result (run-agent agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 2 (agent-run-result-turns result)))
    (is (string= "done" (message-content (agent-run-result-final-message result))))
    (let ((messages (conversation-messages conversation)))
      (is (equal '(:system :user :assistant :tool :assistant)
                 (mapcar #'message-role messages)))
      (let ((assistant-call (third messages))
            (tool-observation (fourth messages)))
        (is (= 1 (length (message-tool-calls assistant-call))))
        (is (string= "call-1"
                     (tool-call-id (first (message-tool-calls assistant-call)))))
        (is (string= "echo:hi" (message-content tool-observation)))
        (is (string= "call-1" (message-tool-call-id tool-observation)))
        (is (eq :echo (message-tool-name tool-observation)))))
    (let ((received (aref handled 0)))
      (is (equal '(:text "hi") (first received)))
      (is (eq context (tool-execution-context-context (second received))))
      (is (eq definition (tool-execution-context-definition (second received)))))
    (let ((steps (agent-trace-steps (agent-trace agent))))
      (is (= 3 (length steps)))
      (is (typep (first steps) 'model-step))
      (is (typep (second steps) 'tool-step))
      (is (typep (third steps) 'model-step))
      (is (equal '(1 2 3) (mapcar #'agent-step-index steps)))
      (is (equal '(1 1 2) (mapcar #'agent-step-turn steps)))
      (is (equal '(:ok :ok :ok) (mapcar #'agent-step-status steps)))
      (let ((tool-step (second steps)))
        (is (equal '(:text "hi") (tool-step-arguments tool-step)))
        (is (string= "echo:hi" (tool-step-result tool-step)))
        (is (eq :echo (tool-call-name (tool-step-tool-call tool-step)))))
      (let* ((second-request (model-step-request (third steps)))
             (request-tools (completion-request-tools second-request))
             (request-messages (completion-request-messages second-request)))
        (is (equal (list definition) request-tools))
        (is (= 4 (length request-messages)))
        (is (eq :tool (message-role (fourth request-messages))))))
    (let ((calls (fake-provider-calls provider)))
      (is (= 2 (length calls)))
      (is (equal (list definition)
                 (completion-request-tools (getf (first calls) :request)))))))

(test agent-handles-multiple-tool-calls-per-turn
  (let* ((definition
           (make-tool-definition
            :id :add
            :description "Add numbers."
            :parameters (list (make-tool-parameter :name :a :type 'integer :required-p t)
                              (make-tool-parameter :name :b :type 'integer :required-p t))))
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :add
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (format nil "~D" (+ (getf arguments :a) (getf arguments :b)))))))
         (provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :tool-calls
                        (list (list :id "c1" :name :add :arguments (list :a 2 :b 3))
                              (list :id "c2" :name :add :arguments (list :a 4 :b 5))))
                  "sums")))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :messages (list (make-user-message "add"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor executor))
         (result (run-agent agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 2 (agent-run-result-turns result)))
    (let ((messages (conversation-messages conversation)))
      (is (equal '(:user :assistant :tool :tool :assistant)
                 (mapcar #'message-role messages)))
      (is (string= "5" (message-content (third messages))))
      (is (string= "9" (message-content (fourth messages))))
      (is (equal '("c1" "c2")
                 (mapcar #'message-tool-call-id
                         (list (third messages) (fourth messages))))))
    (let ((steps (agent-trace-steps (agent-trace agent))))
      (is (= 4 (length steps)))
      (is (equal '(:model-call :tool-call :tool-call :model-call)
                 (mapcar #'agent-step-kind steps)))
      (is (equal '(1 1 1 2) (mapcar #'agent-step-turn steps))))))

(test agent-records-tool-execution-errors-and-continues
  (let* ((definition (make-tool-definition :id :explode :description "Fail."))
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :explode
                  (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    (error "boom")))))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :explode :arguments nil)))
                             "recovered")))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor executor))
         (result (run-agent agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 2 (agent-run-result-turns result)))
    (is (string= "recovered" (message-content (agent-run-result-final-message result))))
    (let* ((messages (conversation-messages conversation))
           (observation (third messages)))
      (is (eq :tool (message-role observation)))
      (is (search "Tool error:" (message-content observation)))
      (is (string= "c1" (message-tool-call-id observation))))
    (let ((tool-step (second (agent-trace-steps (agent-trace agent)))))
      (is (typep tool-step 'tool-step))
      (is (eq :error (agent-step-status tool-step)))
      (is (typep (agent-step-condition tool-step) 'simple-error))
      (is (search "Tool error:" (tool-step-result tool-step))))))

(test agent-records-unknown-tool-and-continues
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :missing :arguments nil)))
                             "handled")))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation))
         (result (run-agent agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (string= "handled" (message-content (agent-run-result-final-message result))))
    (let* ((messages (conversation-messages conversation))
           (observation (third messages)))
      (is (eq :tool (message-role observation)))
      (is (search "Tool error:" (message-content observation))))
    (let ((tool-step (second (agent-trace-steps (agent-trace agent)))))
      (is (eq :error (agent-step-status tool-step)))
      (is (typep (agent-step-condition tool-step) 'unknown-tool))
      (is (eq :missing (unknown-tool-id (agent-step-condition tool-step)))))))

(test agent-records-invalid-tool-arguments-and-continues
  (let* ((definition (agent-echo-definition))
         (called-p nil)
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :echo
                  (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    (setf called-p t)
                    "should not run"))))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :echo
                                               :arguments (list :text 42))))
                             "fixed")))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor executor))
         (result (run-agent agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (not called-p))
    (let ((tool-step (second (agent-trace-steps (agent-trace agent)))))
      (is (eq :error (agent-step-status tool-step)))
      (is (typep (agent-step-condition tool-step) 'invalid-tool-arguments)))))

(test agent-stops-at-max-turns
  (let* ((definition (agent-echo-definition))
         (executor (agent-echo-executor))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :echo
                                               :arguments (list :text "hi")))))))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor executor
                            :max-turns 2))
         (result (run-agent agent)))
    (is (eq :max-turns (agent-run-result-stop-reason result)))
    (is (= 2 (agent-run-result-turns result)))
    (is (typep (agent-run-result-final-message result) 'message))
    (is (= 1 (length (message-tool-calls (agent-run-result-final-message result)))))
    (is (= 2 (length (fake-provider-calls provider))))
    (let ((steps (agent-trace-steps (agent-trace agent))))
      (is (= 4 (length steps)))
      (is (equal '(:model-call :tool-call :model-call :tool-call)
                 (mapcar #'agent-step-kind steps)))
      (is (equal '(1 1 2 2) (mapcar #'agent-step-turn steps))))
    (is (equal '(:user :assistant :tool :assistant :tool)
               (mapcar #'message-role (conversation-messages conversation))))
    (is (not (agent-running-p agent))))
  (let* ((definition (agent-echo-definition))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :echo
                                               :arguments (list :text "hi")))))))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor (agent-echo-executor)
                            :max-turns 4))
         (result (run-agent agent :max-turns 1)))
    (is (eq :max-turns (agent-run-result-stop-reason result)))
    (is (= 1 (agent-run-result-turns result)))
    (is (= 1 (length (fake-provider-calls provider))))
    (is (= 2 (length (agent-trace-steps (agent-trace agent)))))))

(test agent-records-model-failure-and-signals
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses (list (list :kind :authentication :message "bad key"))))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :messages (list (make-user-message "hi"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation)))
    (handler-case
        (progn
          (run-agent agent)
          (fail "Expected PROVIDER-AUTHENTICATION-ERROR to be signaled."))
      (provider-authentication-error (condition)
        (is (string= "bad key" (provider-error-message condition)))))
    (is (not (agent-running-p agent)))
    (is (= 1 (conversation-length conversation)))
    (let* ((steps (agent-trace-steps (agent-trace agent)))
           (step (first steps)))
      (is (= 1 (length steps)))
      (is (typep step 'model-step))
      (is (eq :error (agent-step-status step)))
      (is (typep (agent-step-condition step) 'provider-authentication-error))
      (is (not (null (model-step-request step))))
      (is (null (model-step-response step))))))

(test agent-records-missing-model-gateway-failure
  (let* ((context (make-model-effect-context :gateway-p nil))
         (conversation (make-conversation
                        :messages (list (make-user-message "hi"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation)))
    (signals model-gateway-missing (run-agent agent))
    (is (not (agent-running-p agent)))
    (let ((step (first (agent-trace-steps (agent-trace agent)))))
      (is (eq :error (agent-step-status step)))
      (is (typep (agent-step-condition step) 'model-gateway-missing)))))

(test agent-records-missing-provider-registry-failure
  (let* ((context (make-model-effect-context :provider-registry-p nil
                                              :gateway-p t))
         (conversation (make-conversation
                        :messages (list (make-user-message "hi"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation)))
    (signals provider-registry-missing (run-agent agent))
    (is (not (agent-running-p agent)))
    (let ((step (first (agent-trace-steps (agent-trace agent)))))
      (is (eq :error (agent-step-status step)))
      (is (typep (agent-step-condition step) 'provider-registry-missing)))))

(test agent-runs-again-after-completion
  (let* ((provider (make-fake-provider :id :fake :responses (list "first" "second")))
         (context (make-provider-context provider))
         (conversation (make-conversation
                        :messages (list (make-user-message "one"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation conversation))
         (first-result (run-agent agent)))
    (is (string= "first"
                 (message-content (agent-run-result-final-message first-result))))
    (conversation-append-message conversation (make-user-message "two"))
    (let ((second-result (run-agent agent)))
      (is (string= "second"
                   (message-content (agent-run-result-final-message second-result))))
      (is (= 1 (agent-run-result-turns second-result))))
    (is (equal '(:user :assistant :user :assistant)
               (mapcar #'message-role (conversation-messages conversation))))
    (is (= 2 (agent-trace-length (agent-trace agent))))))

(test run-agent-validates-arguments-and-guards-reentrancy
  (signals type-error (run-agent :not-an-agent))
  (let* ((provider (make-fake-provider :id :fake :responses (list "ok")))
         (context (make-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "m"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "hi"))))))
    (signals invalid-agent-configuration (run-agent agent :max-turns 0)))
  (let* ((provider (make-instance 'reentrant-provider :id :reentrant))
         (context (make-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :reentrant
                            :model "test-model"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "hi"))))))
    (setf (reentrant-provider-agent provider) agent)
    (let ((result (run-agent agent)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (string= "guarded"
                   (message-content (agent-run-result-final-message result)))))
    (is (not (agent-running-p agent)))))
