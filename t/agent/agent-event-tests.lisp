(in-package #:ailh-tests)

(in-suite :ailh-agent-events)

(defun event-test-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    context))

(defun event-test-echo-definition ()
  (make-tool-definition
   :id :echo
   :description "Echo text."
   :parameters (list (make-tool-parameter :name :text
                                          :type 'string
                                          :required-p t))))

(defun event-test-echo-executor (&key approval-hook permission handler)
  (make-standalone-tool-executor
   :handlers
   (list :echo
         (or handler
             (lambda (arguments execution-context)
               (declare (ignore execution-context))
               (format nil "echo:~A" (getf arguments :text)))))
   :permissions (list (or permission
                          (make-tool-permission :tool-id :echo)))
   :approval-hook approval-hook))

(defun event-test-request (&optional tools)
  (make-completion-request
   :model "test-model"
   :messages (list (make-user-message "go"))
   :tools tools))

(defun event-test-response (content &key tool-calls usage)
  (make-completion-response
   :message (make-assistant-message content :tool-calls tool-calls)
   :model "test-model"
   :usage usage))

(defun event-test-rich-log ()
  (let* ((definition (event-test-echo-definition))
         (call (make-tool-call :id "c1" :name :echo :arguments (list :text "hi")))
         (assistant-tool-message (make-assistant-message "" :tool-calls (list call)))
         (assistant-tool-response
           (event-test-response "" :tool-calls (list call)))
         (final-message (make-assistant-message "done"))
         (final-response
           (event-test-response "done"
                                :usage (make-token-usage :prompt-tokens 3
                                                         :completion-tokens 2)))
         (transient (make-provider-error :transient :fake :message "again"))
         (cancelled (make-condition 'agent-cancelled :reason "stop"))
         (log (make-session-log)))
    (flet ((record (event) (session-log-append log event)))
      (record (make-turn-start-event :turn 1))
      (record (make-message-event :message (make-user-message "go")
                                  :delivery :normal :turn 1))
      (record (make-step-start-event :turn 1 :step 1 :kind :model
                                     :request (event-test-request (list definition))))
      (record (make-tool-schema-snapshot-event :turn 1 :step 1
                                               :definitions (list definition)))
      (record (make-assistant-attempt-start-event :turn 1 :step 1 :attempt 1))
      (record (make-assistant-attempt-end-event
               :turn 1 :step 1 :attempt 1 :status :error :condition transient))
      (record (make-retry-event :turn 1 :step 1 :attempt 1
                                :delay 0.25 :condition transient))
      (record (make-assistant-attempt-start-event :turn 1 :step 1 :attempt 2))
      (record (make-assistant-attempt-end-event
               :turn 1 :step 1 :attempt 2 :status :ok :response assistant-tool-response))
      (record (make-assistant-stream-event
               :turn 1 :step 1 :attempt 2 :stream-event (make-text-delta "")))
      (record (make-assistant-stream-event
               :turn 1 :step 1 :attempt 2
               :stream-event (make-stream-finish :finish-reason :tool-calls)))
      (record (make-message-event :message assistant-tool-message
                                  :delivery :normal :turn 1 :step 1))
      (record (make-step-end-event :turn 1 :step 1 :kind :model :status :ok))
      (record (make-step-start-event :turn 1 :step 2 :kind :tool))
      (record (make-tool-call-event :turn 1 :step 2 :tool-call call))
      (record (make-permission-event
               :turn 1 :step 2 :tool-call-id "c1" :tool-id :echo
               :arguments (list :text "hi")
               :permission-summary
               (list :present-p t :tool-id :echo :risk-level :low
                     :requires-approval-p t
                     :filesystem-read-roots nil :filesystem-write-roots nil
                     :process-executables nil :process-working-directories nil)))
      (record (make-approval-event :turn 1 :step 2 :tool-call-id "c1" :tool-id :echo
                                   :phase :requested :arguments (list :text "hi")))
      (record (make-approval-event :turn 1 :step 2 :tool-call-id "c1" :tool-id :echo
                                   :phase :decided :approved-p t :reason "ok"
                                   :arguments (list :text "hi")))
      (record (make-tool-intent-event :turn 1 :step 2 :tool-call-id "c1" :tool-id :echo
                                      :arguments (list :text "hi") :side-effect-p t))
      (record (make-tool-result-event :turn 1 :step 2 :tool-call-id "c1" :tool-name :echo
                                      :observation "echo:hi" :status :ok :outcome :completed))
      (record (make-step-end-event :turn 1 :step 2 :kind :tool :status :ok))
      (record (make-turn-end-event :turn 1 :status :ok :stop-reason :continue))
      (record (make-turn-start-event :turn 2))
      (record (make-step-start-event :turn 2 :step 1 :kind :model
                                     :request (event-test-request (list definition))))
      (record (make-tool-schema-snapshot-event :turn 2 :step 1
                                               :definitions (list definition)))
      (record (make-assistant-attempt-start-event :turn 2 :step 1 :attempt 1))
      (record (make-assistant-attempt-end-event
               :turn 2 :step 1 :attempt 1 :status :ok :response final-response))
      (record (make-assistant-stream-event
               :turn 2 :step 1 :attempt 1 :stream-event (make-text-delta "done")))
      (record (make-assistant-stream-event
               :turn 2 :step 1 :attempt 1
               :stream-event (make-stream-finish
                              :finish-reason :stop
                              :usage (make-token-usage :prompt-tokens 3
                                                       :completion-tokens 2))))
      (record (make-message-event :message final-message
                                  :delivery :normal :turn 2 :step 1))
      (record (make-step-end-event :turn 2 :step 1 :kind :model :status :ok))
      (record (make-turn-end-event :turn 2 :status :ok :stop-reason :completed))
      (record (make-turn-start-event :turn 3))
      (record (make-step-start-event :turn 3 :step 1 :kind :model
                                     :request (event-test-request (list definition))))
      (record (make-assistant-attempt-start-event :turn 3 :step 1 :attempt 1))
      (record (make-interruption-event :turn 3 :step 1 :kind :cancel :reason "stop"))
      (record (make-assistant-attempt-end-event
               :turn 3 :step 1 :attempt 1 :status :cancelled :condition cancelled))
      (record (make-step-end-event :turn 3 :step 1 :kind :model
                                   :status :cancelled :condition cancelled))
      (record (make-turn-end-event :turn 3 :status :cancelled
                                   :stop-reason :cancelled :condition cancelled))
      (record (make-closer-event :target :log :status :closed :reason "test closer")))
    log))

(test developer-role-and-event-validation
  (let ((message (make-developer-message "follow policy")))
    (is (eq :developer (message-role message)))
    (is (string= "follow policy" (message-content message))))
  (signals invalid-llm-message (make-message :invalid "x"))
  (signals invalid-session-event (make-turn-start-event :turn nil))
  (signals invalid-session-event
    (make-turn-end-event :turn 1 :status :bogus :stop-reason :completed))
  (signals invalid-session-event
    (make-step-start-event :turn 1 :kind :model))
  (signals invalid-session-event
    (make-step-start-event :turn 1 :step 1 :kind :other))
  (signals invalid-session-event
    (make-assistant-attempt-end-event :turn 1 :step 1 :attempt 1 :status :ok))
  (signals invalid-session-event
    (make-assistant-attempt-end-event :turn 1 :step 1 :attempt 1 :status :error))
  (signals invalid-session-event
    (make-tool-result-event :turn 1 :step 1 :tool-call-id "c1" :tool-name :echo
                            :observation "x" :status :error :outcome :completed))
  (signals invalid-session-event
    (make-permission-event :turn 1 :step 1 :tool-call-id "" :tool-id :echo))
  (signals invalid-session-event
    (make-approval-event :turn 1 :step 1 :tool-call-id "c1" :tool-id :echo
                         :phase :unknown))
  (signals invalid-session-event
    (make-retry-event :turn 1 :step 1 :attempt 1 :delay -1
                      :condition (make-provider-error :transient :fake))))

(test session-log-append-validation-and-freeze
  (let* ((log (make-session-log))
         (start (make-turn-start-event :turn 1))
         (end (make-turn-end-event :turn 1 :stop-reason :completed)))
    (is (eq start (session-log-append log start)))
    (is (= 1 (session-event-sequence start)))
    (is (eq end (session-log-append log end)))
    (is (= 2 (session-event-sequence end)))
    (is (= 2 (session-log-length log)))
    (is (eq end (session-log-last-event log)))
    (is (equal (list start end) (session-log-events log)))
    (is (eq log (session-log-validate log)))
    (is (eq log (session-log-freeze log)))
    (is (session-log-frozen-p log))
    (signals session-log-frozen
      (session-log-append log (make-interruption-event :reason "late")))
    (signals invalid-session-log (session-log-append log "not-an-event")))
  (let ((bad-sequence (make-turn-start-event :turn 1 :sequence 5)))
    (signals invalid-session-log
      (session-log-append (make-session-log) bad-sequence)))
  (let ((log (make-session-log)))
    (session-log-append log (make-turn-start-event :turn 1))
    (let ((event (session-log-last-event log)))
      (setf (session-event-sequence event) 7)
      (signals invalid-session-log (session-log-validate log)))))

(test agent-event-log-projection-matches-views
  (let* ((definition (event-test-echo-definition))
         (executor (event-test-echo-executor))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :echo
                                               :arguments (list :text "hi"))))
                             "done")))
         (context (event-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :conversation conversation
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor executor))
         (result (run-agent agent))
         (log (agent-event-log agent))
         (events (session-log-events log)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (eq log (agent-event-log agent)))
    (is (some (lambda (event) (typep event 'turn-start-event)) events))
    (is (typep (car (last events)) 'turn-end-event))
    (is (some (lambda (event) (typep event 'tool-schema-snapshot-event)) events))
    (is (some (lambda (event) (typep event 'assistant-attempt-end-event)) events))
    (is (some (lambda (event) (typep event 'permission-event)) events))
    (is (some (lambda (event) (typep event 'tool-intent-event)) events))
    (is (some (lambda (event) (typep event 'tool-result-event)) events))
    (let ((derived (session-log-model-messages log))
          (conversation-messages (conversation-messages conversation)))
      (is (= (length derived) (length conversation-messages)))
      (is (equal (mapcar #'message-role derived)
                 (mapcar #'message-role conversation-messages)))
      (is (equal (mapcar #'message-content derived)
                 (mapcar #'message-content conversation-messages))))
    (let* ((projected (session-log-project-trace log))
           (trace (agent-trace agent))
           (projected-steps (agent-trace-steps projected))
           (trace-steps (agent-trace-steps trace)))
      (is (= (length trace-steps) (length projected-steps)))
      (is (equal (mapcar #'agent-step-kind trace-steps)
                 (mapcar #'agent-step-kind projected-steps)))
      (is (equal (mapcar #'agent-step-turn trace-steps)
                 (mapcar #'agent-step-turn projected-steps)))
      (is (equal (mapcar #'agent-step-status trace-steps)
                 (mapcar #'agent-step-status projected-steps)))
      (is (equal (mapcar #'agent-step-index trace-steps)
                 (mapcar #'agent-step-index projected-steps)))
      (is (string= "echo:hi"
                   (tool-step-result (second projected-steps))))
      (is (string= "done"
                   (message-content
                    (completion-response-message
                     (model-step-response (third projected-steps)))))))
    (let* ((replay (replay-session-log log))
           (replay-conversation (session-log-replay-conversation replay))
           (replay-trace (session-log-replay-trace replay)))
      (is (eq log (session-log-replay-log replay)))
      (is (equal (mapcar #'message-role (conversation-messages replay-conversation))
                 '(:user :assistant :tool :assistant)))
      (is (= 3 (agent-trace-length replay-trace)))
      (conversation-append-message replay-conversation (make-user-message "extra"))
      (is (= 5 (conversation-length replay-conversation)))
      (is (= 4 (conversation-length conversation))))
    (is (eq log (session-log-freeze log)))
    (signals session-log-frozen
      (session-log-append log (make-interruption-event :reason "late")))))

(test agent-retries-are-logged-but-excluded-from-messages
  (let* ((provider
           (make-fake-provider
            :id :fake
            :responses (list (list :kind :transient :message "again") "recovered")))
         (context (event-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "hi"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :conversation conversation
                            :retry-policy (make-retry-policy :max-attempts 2
                                                             :base-delay 0
                                                             :max-delay 0)))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent)))
         (attempts (remove-if-not (lambda (event)
                                    (typep event 'assistant-attempt-end-event))
                                  events))
         (retries (remove-if-not (lambda (event) (typep event 'retry-event)) events)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 1 (agent-run-result-turns result)))
    (is (string= "recovered"
                 (message-content (agent-run-result-final-message result))))
    (is (= 2 (length (fake-provider-calls provider))))
    (is (equal '(:user :assistant)
               (mapcar #'message-role (conversation-messages conversation))))
    (is (equal '("hi" "recovered")
               (mapcar #'message-content (conversation-messages conversation))))
    (is (= 2 (length attempts)))
    (is (equal '(:error :ok) (mapcar #'assistant-attempt-end-event-status attempts)))
    (is (typep (assistant-attempt-end-event-condition (first attempts))
               'provider-transient-error))
    (is (= 1 (length retries)))
    (let ((retry (first retries)))
      (is (= 1 (retry-event-attempt retry)))
      (is (approx= 0 (retry-event-delay retry)))
      (is (typep (retry-event-condition retry) 'provider-transient-error)))
    (let ((steps (agent-trace-steps (agent-trace agent))))
      (is (= 1 (length steps)))
      (is (eq :ok (agent-step-status (first steps))))
      (is (string= "recovered"
                   (message-content
                    (completion-response-message
                     (model-step-response (first steps)))))))
    (let* ((calls (fake-provider-calls provider))
           (first-request (getf (first calls) :request))
           (second-request (getf (second calls) :request)))
      (is (eq first-request second-request))))
  (let* ((provider (make-fake-provider
                    :id :fake
                    :responses (list (list :kind :authentication
                                           :message "bad key"))))
         (context (event-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "hi"))))
         (agent (make-standalone-agent :context context :provider-id :fake :model "test-model"
                            :conversation conversation)))
    (signals provider-authentication-error (run-agent agent))
    (is (equal '(:user)
               (mapcar #'message-role (conversation-messages conversation))))
    (let* ((events (session-log-events (agent-event-log agent)))
           (attempt (find-if (lambda (event)
                               (typep event 'assistant-attempt-end-event))
                             events))
           (step-end (find-if (lambda (event)
                                (and (typep event 'step-end-event)
                                     (eq :error (step-end-event-status event))))
                              events))
           (turn-end (find-if (lambda (event)
                                (and (typep event 'turn-end-event)
                                     (eq :error (turn-end-event-status event))))
                              events)))
      (is (typep attempt 'assistant-attempt-end-event))
      (is (eq :error (assistant-attempt-end-event-status attempt)))
      (is (typep step-end 'step-end-event))
      (is (typep (step-end-event-condition step-end) 'provider-authentication-error))
      (is (typep turn-end 'turn-end-event))
      (is (eq :error (turn-end-event-stop-reason turn-end))))))

(test agent-cancellation-is-eventful-and-excluded-from-messages
  (let* ((holder (list nil))
         (hooks (make-agent-hooks
                 :assistant-stream
                 (lambda (info)
                   (when (and (typep (getf info :stream-event) 'text-delta)
                              (car holder))
                     (agent-cancel (car holder) "stop now")))))
         (provider (make-fake-provider :id :fake
                                       :responses (list "must not appear" "second")))
         (context (event-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "hi"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :conversation conversation
                            :hooks hooks)))
    (setf (car holder) agent)
    (let* ((result (run-agent agent))
           (events (session-log-events (agent-event-log agent))))
    (is (eq :cancelled (agent-run-result-stop-reason result)))
    (is (= 0 (agent-run-result-turns result)))
    (is (null (agent-run-result-final-message result)))
    (is (equal '(:user)
               (mapcar #'message-role (conversation-messages conversation))))
    (is (some (lambda (event)
                (and (typep event 'interruption-event)
                     (string= "stop now" (interruption-event-reason event))))
              events))
    (let ((attempt-end (find-if (lambda (event)
                                  (typep event 'assistant-attempt-end-event))
                                events))
          (step-end (find-if (lambda (event)
                               (typep event 'step-end-event))
                             events))
          (turn-end (find-if (lambda (event)
                              (typep event 'turn-end-event))
                            events)))
      (is (eq :cancelled (assistant-attempt-end-event-status attempt-end)))
      (is (typep (assistant-attempt-end-event-condition attempt-end)
                 'agent-cancelled))
      (is (eq :cancelled (step-end-event-status step-end)))
      (is (eq :cancelled (turn-end-event-status turn-end)))
      (is (eq :cancelled (turn-end-event-stop-reason turn-end))))
    (let ((assistant-messages
            (remove-if-not (lambda (event)
                             (and (typep event 'message-event)
                                  (eq :assistant
                                      (message-role (message-event-message event)))))
                           events)))
      (is (null assistant-messages)))
    (let ((step (first (agent-trace-steps (agent-trace agent)))))
      (is (eq :cancelled (agent-step-status step)))
      (is (typep (agent-step-condition step) 'agent-cancelled))
      (is (null (model-step-response step))))
    (is (cancellation-token-cancelled-p (agent-cancellation-token agent)))
    (is (string= "stop now" (cancellation-token-reason (agent-cancellation-token agent))))
    (is (not (cancellation-token-cancelled-p (agent-reset-cancellation agent))))
    (setf (car holder) nil)
    (let ((second-result (run-agent agent)))
      (is (eq :completed (agent-run-result-stop-reason second-result)))
      (is (string= "second"
                   (message-content (agent-run-result-final-message second-result))))))))

(test agent-hooks-cover-step-request-error-stream-and-turn
  (let* ((definition (event-test-echo-definition))
         (executor (event-test-echo-executor))
         (pre-steps '())
         (request-errors '())
         (stream-events '())
         (turn-stops '())
         (request-preparations 0)
         (hooks
           (make-agent-hooks
            :pre-step (lambda (info)
                        (push (list (getf info :kind) (getf info :phase)) pre-steps))
            :prepare-request (lambda (info)
                               (incf request-preparations)
                               (let ((request (getf info :request)))
                                 (make-completion-request
                                  :model (completion-request-model request)
                                  :messages (completion-request-messages request)
                                  :temperature 0.75
                                  :max-tokens 32
                                  :tools (completion-request-tools request))))
            :request-error (lambda (info)
                             (push (list (getf info :attempt)
                                         (getf info :retryable-p)
                                         (getf info :will-retry-p)
                                         (typep (getf info :condition)
                                                'provider-transient-error))
                                   request-errors))
            :assistant-stream (lambda (info)
                                (let ((stream-event (getf info :stream-event)))
                                  (push (cond
                                          ((typep stream-event 'text-delta) :text-delta)
                                          ((typep stream-event 'stream-finish) :stream-finish)
                                          (t :stream-event))
                                        stream-events)))
            :turn-stopping (lambda (info)
                             (push (getf info :stop-reason) turn-stops))))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :kind :transient :message "again")
                             (list :tool-calls
                                   (list (list :id "c1" :name :echo
                                               :arguments (list :text "hi"))))
                             "done")))
         (context (event-test-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :system-prompt "sys"
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor executor
                            :hooks hooks
                            :retry-policy (make-retry-policy :max-attempts 2
                                                             :base-delay 0
                                                             :max-delay 0)))
         (result (run-agent agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 2 request-preparations))
    (is (= 3 (length (fake-provider-calls provider))))
    (is (some (lambda (entry) (eq :model (first entry))) pre-steps))
    (is (some (lambda (entry) (eq :tool (first entry))) pre-steps))
    (is (= 1 (length request-errors)))
    (is (equal '(1 t t t) (first request-errors)))
    (is (member :text-delta stream-events))
    (is (member :stream-finish stream-events))
    (is (equal '(:continue :completed) (reverse turn-stops)))
    (let ((request (getf (first (fake-provider-calls provider)) :request)))
      (is (approx= 0.75 (completion-request-temperature request)))
      (is (= 32 (completion-request-max-tokens request))))
    (let ((model-step (third (agent-trace-steps (agent-trace agent)))))
      (is (typep model-step 'model-step))
      (is (approx= 0.75 (completion-request-temperature
                         (model-step-request model-step))))
      (is (= 32 (completion-request-max-tokens
                 (model-step-request model-step)))))))

(test agent-tool-schema-snapshot-is-stable-across-retries
  (let* ((definition (event-test-echo-definition))
         (extra-definition
           (make-tool-definition :id :extra :description "Added mid-step."))
         (holder (list nil))
         (hooks (make-agent-hooks
                 :request-error
                 (lambda (info)
                   (declare (ignore info))
                   (tool-registry-register
                    (agent-tool-registry (car holder))
                    extra-definition))))
         (provider (make-fake-provider
                    :id :fake
                    :responses (list (list :kind :transient :message "again")
                                     "done")))
         (context (event-test-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :system-prompt "sys"
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor (event-test-echo-executor)
                            :hooks hooks
                            :retry-policy (make-retry-policy :max-attempts 2
                                                             :base-delay 0
                                                             :max-delay 0))))
    (setf (car holder) agent)
    (is (eq :completed (agent-run-result-stop-reason (run-agent agent))))
    (is (= 2 (length (tool-registry-ids (agent-tool-registry agent)))))
    (let* ((calls (fake-provider-calls provider))
           (first-tools (completion-request-tools
                         (getf (first calls) :request)))
           (second-tools (completion-request-tools
                          (getf (second calls) :request)))
           (snapshot
             (find-if (lambda (event)
                        (typep event 'tool-schema-snapshot-event))
                      (session-log-events (agent-event-log agent)))))
      (is (= 1 (length first-tools)))
      (is (= 1 (length second-tools)))
      (is (eq definition (first first-tools)))
      (is (eq definition (first second-tools)))
      (is (equal (list definition)
                 (tool-schema-snapshot-event-definitions snapshot)))
      (is (equal (list definition)
                 (completion-request-tools
                  (model-step-request
                   (first (agent-trace-steps (agent-trace agent))))))))))

(test agent-inbox-inject-steer-and-followup-controls
  (let* ((provider (make-fake-provider :id :fake :responses (list "done")))
         (context (event-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "start"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :conversation conversation))
         (injected (agent-inject-message agent "injected")))
    (is (typep injected 'message))
    (is (equal '(:user :user)
               (mapcar #'message-role (conversation-messages conversation))))
    (is (string= "injected"
                 (message-content (second (conversation-messages conversation)))))
    (let ((result (run-agent agent)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (string= "done"
                   (message-content (agent-run-result-final-message result)))))
    (is (equal '(:user :user :assistant)
               (mapcar #'message-role (conversation-messages conversation))))
    (let* ((messages (fake-provider-calls provider))
           (request (getf (first messages) :request)))
      (is (= 2 (length (completion-request-messages request)))))
    (let ((message-events
            (remove-if-not (lambda (event) (typep event 'message-event))
                           (session-log-events (agent-event-log agent)))))
      (is (eq :inject (message-event-delivery (second message-events))))))
  (let* ((provider (make-fake-provider :id :fake :responses (list "first" "second")))
         (context (event-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "start"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :conversation conversation)))
    (agent-steer-message agent "steer")
    (agent-followup-message agent "followup")
    (is (= 1 (agent-inbox-pending-count (agent-inbox agent) :steer)))
    (is (= 1 (agent-inbox-pending-count (agent-inbox agent) :followup)))
    (is (= 1 (conversation-length conversation)))
    (let ((result (run-agent agent :max-turns 4)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (= 2 (agent-run-result-turns result)))
      (is (string= "second"
                   (message-content (agent-run-result-final-message result)))))
    (is (equal '(:user :user :assistant :user :assistant)
               (mapcar #'message-role (conversation-messages conversation))))
    (is (equal '("start" "steer" "first" "followup" "second")
               (mapcar #'message-content (conversation-messages conversation))))
    (is (= 0 (agent-inbox-pending-count (agent-inbox agent) :steer)))
    (is (= 0 (agent-inbox-pending-count (agent-inbox agent) :followup)))
    (let* ((message-events
             (remove-if-not (lambda (event) (typep event 'message-event))
                            (session-log-events (agent-event-log agent))))
           (deliveries (mapcar #'message-event-delivery message-events)))
      (is (equal '(:normal :steer :normal :followup :normal) deliveries)))))

(test tool-execution-records-intent-and-approval-before-handler
  (let* ((definition (event-test-echo-definition))
         (holder (list nil))
         (events-at-handler nil)
         (permission (make-tool-permission :tool-id :echo :requires-approval-p t))
         (handler
           (lambda (arguments execution-context)
             (declare (ignore execution-context))
             (setf events-at-handler
                   (mapcar #'session-event-type
                           (session-log-events
                            (agent-event-log (car holder)))))
             (format nil "echo:~A" (getf arguments :text))))
         (executor
           (make-standalone-tool-executor
            :handlers (list :echo handler)
            :permissions (list permission)
            :approval-hook
            (make-function-approval-hook
             (lambda (request)
               (declare (ignore request))
               (values t "ok")))))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :echo
                                               :arguments (list :text "hi"))))
                             "done")))
         (context (event-test-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :system-prompt "sys"
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor executor)))
    (setf (car holder) agent)
    (is (eq :completed (agent-run-result-stop-reason (run-agent agent))))
    (is (member :tool-intent events-at-handler))
    (is (not (member :tool-result events-at-handler)))
    (let* ((events (session-log-events (agent-event-log agent)))
           (types (mapcar #'session-event-type events))
           (tool-call-index (position :tool-call types))
           (permission-index (position :permission types))
           (approval-request-index (position :approval types))
           (approval-decision-index (position :approval types :start (1+ approval-request-index)))
           (intent-index (position :tool-intent types))
           (result-index (position :tool-result types)))
      (is (and tool-call-index permission-index approval-request-index
               approval-decision-index intent-index result-index))
      (is (< tool-call-index permission-index))
      (is (< permission-index approval-request-index))
      (is (< approval-request-index approval-decision-index))
      (is (< approval-decision-index intent-index))
      (is (< intent-index result-index))
      (let* ((permission-event (nth permission-index events))
             (summary (permission-event-permission-summary permission-event))
             (request-event (nth approval-request-index events))
             (decision-event (nth approval-decision-index events))
             (intent-event (nth intent-index events)))
        (is (eq :requested (approval-event-phase request-event)))
        (is (eq :decided (approval-event-phase decision-event)))
        (is (eq t (approval-event-approved-p decision-event)))
        (is (string= "ok" (approval-event-reason decision-event)))
        (is (eq t (getf summary :present-p)))
        (is (eq t (getf summary :requires-approval-p)))
        (is (eq :low (getf summary :risk-level)))
        (is (equal '(:text "hi") (permission-event-arguments permission-event)))
        (is (equal '(:text "hi") (tool-intent-event-arguments intent-event)))
        (is (eq t (tool-intent-event-side-effect-p intent-event))))))
  (let* ((definition (event-test-echo-definition))
         (called-p nil)
         (handler
           (lambda (arguments execution-context)
             (declare (ignore arguments execution-context))
             (setf called-p t)
             "should not run"))
         (permission (make-tool-permission :tool-id :echo :requires-approval-p t))
         (executor
           (make-standalone-tool-executor
            :handlers (list :echo handler)
            :permissions (list permission)
            :approval-hook (make-instance 'deny-all-approver)))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "c1" :name :echo
                                               :arguments (list :text "hi"))))
                             "done")))
         (context (event-test-provider-context provider))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :system-prompt "sys"
                            :tool-registry (make-tool-registry :definitions (list definition))
                            :tool-executor executor)))
    (is (eq :completed (agent-run-result-stop-reason (run-agent agent))))
    (is (not called-p))
    (let* ((events (session-log-events (agent-event-log agent)))
           (decision (find-if (lambda (event)
                                (and (typep event 'approval-event)
                                     (eq :decided (approval-event-phase event))))
                              events))
           (result-event (find-if (lambda (event)
                                    (typep event 'tool-result-event))
                                  events)))
      (is (eq nil (approval-event-approved-p decision)))
      (is (stringp (approval-event-reason decision)))
      (is (eq :error (tool-result-event-status result-event)))
      (is (eq :denied (tool-result-event-outcome result-event)))
      (is (typep (tool-result-event-condition result-event)
                 'tool-approval-denied))
      (is (not (some (lambda (event) (typep event 'tool-intent-event)) events))))))

(test session-log-recovery-closes-unknown-outcomes
  (let* ((definition (event-test-echo-definition))
         (call (make-tool-call :id "c1" :name :echo :arguments (list :text "hi")))
         (log (make-session-log)))
    (session-log-append log (make-turn-start-event :turn 1))
    (session-log-append log
                        (make-message-event :message (make-user-message "go")
                                            :delivery :normal :turn 1))
    (session-log-append log
                        (make-step-start-event :turn 1 :step 1 :kind :model
                                               :request (event-test-request
                                                         (list definition))))
    (session-log-append log
                        (make-message-event
                         :message (make-assistant-message "" :tool-calls (list call))
                         :delivery :normal :turn 1 :step 1))
    (session-log-append log (make-step-start-event :turn 1 :step 2 :kind :tool))
    (session-log-append log (make-tool-call-event :turn 1 :step 2 :tool-call call))
    (session-log-append log
                        (make-tool-intent-event :turn 1 :step 2 :tool-call-id "c1"
                                                :tool-id :echo
                                                :arguments (list :text "hi")))
    (is (eq log (session-log-recover log :reason "crash")))
    (is (eq log (session-log-validate log)))
    (let* ((events (session-log-events log))
           (result-event
             (find-if (lambda (event)
                        (and (typep event 'tool-result-event)
                             (eq :unknown (tool-result-event-status event))))
                      events))
           (closers (remove-if-not (lambda (event)
                                     (typep event 'closer-event))
                                   events))
           (trace (session-log-project-trace log))
           (steps (agent-trace-steps trace)))
      (is (typep result-event 'tool-result-event))
      (is (eq :unknown (tool-result-event-outcome result-event)))
      (is (search "unknown" (string-downcase
                             (tool-result-event-observation result-event))))
      (is (some (lambda (event) (eq :tool (closer-event-target event))) closers))
      (is (some (lambda (event) (eq :step (closer-event-target event))) closers))
      (is (some (lambda (event) (eq :turn (closer-event-target event))) closers))
      (is (= 2 (length steps)))
      (is (every (lambda (step) (eq :unknown (agent-step-status step))) steps))
      (is (some (lambda (message)
                  (and (eq :tool (message-role message))
                       (search "unknown"
                               (string-downcase (message-content message)))))
                (session-log-model-messages log))))
    (is (eq log (session-log-freeze log)))
    (signals session-log-frozen
      (session-log-recover log :reason "again"))))

(test agent-streaming-run-logs-assistant-stream-events
  (let* ((seen-stream-events '())
         (hooks (make-agent-hooks
                 :assistant-stream
                 (lambda (info)
                   (push (getf info :stream-event) seen-stream-events))))
         (provider (make-fake-provider :id :fake :stream-responses (list "streamed")))
         (context (event-test-provider-context provider))
         (conversation (make-conversation :messages (list (make-user-message "go"))))
         (agent (make-standalone-agent :context context
                            :provider-id :fake
                            :model "test-model"
                            :conversation conversation
                            :hooks hooks
                            :streaming-p t))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent))))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (string= "streamed"
                 (message-content (agent-run-result-final-message result))))
    (is (equal '(:user :assistant)
               (mapcar #'message-role (conversation-messages conversation))))
    (is (eq :stream (getf (first (fake-provider-calls provider)) :operation)))
    (is (some (lambda (event) (typep event 'text-delta)) seen-stream-events))
    (is (some (lambda (event) (typep event 'stream-finish)) seen-stream-events))
    (let ((stream-events
            (remove-if-not (lambda (event)
                             (typep event 'assistant-stream-event))
                           events)))
      (is (= 5 (length stream-events)))
      (is (equal '(:stream-start :content-start :text-delta :content-end :stream-end)
                 (mapcar (lambda (event)
                           (stream-event-kind
                            (assistant-stream-event-stream-event event)))
                         stream-events))))
    (let ((step (first (agent-trace-steps (agent-trace agent)))))
      (is (typep step 'model-step))
      (is (string= "streamed"
                   (message-content
                    (completion-response-message (model-step-response step))))))))

(test agent-resumes-from-existing-event-log
  (let* ((first-provider (make-fake-provider :id :fake :responses (list "first")))
         (first-context (event-test-provider-context first-provider))
         (first-agent (make-standalone-agent :context first-context
                                  :provider-id :fake
                                  :model "test-model"
                                  :system-prompt "sys"))
         (log nil))
    (conversation-append-message (agent-conversation first-agent)
                                 (make-user-message "one"))
    (is (string= "first"
                 (message-content
                  (agent-run-result-final-message (run-agent first-agent)))))
    (setf log (agent-event-log first-agent))
    (let* ((second-provider (make-fake-provider :id :fake :responses (list "second")))
           (second-context (event-test-provider-context second-provider))
           (second-agent (make-standalone-agent :context second-context
                                     :provider-id :fake
                                     :model "test-model"
                                     :event-log log)))
      (is (eq log (agent-event-log second-agent)))
      (is (equal '("sys" "one" "first")
                 (mapcar #'message-content
                         (conversation-messages (agent-conversation second-agent)))))
      (conversation-append-message (agent-conversation second-agent)
                                   (make-user-message "two"))
      (let ((second-result (run-agent second-agent)))
        (is (eq :completed (agent-run-result-stop-reason second-result)))
        (is (string= "second"
                     (message-content (agent-run-result-final-message second-result)))))
      (is (equal '(:system :user :assistant :user :assistant)
                 (mapcar #'message-role
                         (conversation-messages (agent-conversation second-agent)))))
      (is (= 2 (agent-trace-length (agent-trace second-agent))))
      (is (eq log (session-log-validate log)))
      (is (some (lambda (event)
                  (typep event 'turn-start-event))
                (session-log-events log))))))

(test session-event-and-log-serialization-roundtrip
  (let* ((log (session-log-freeze (event-test-rich-log)))
         (encoded-events (mapcar #'encode-session-event (session-log-events log)))
         (encoded-log (encode-session-log log))
         (roundtripped-log
           (let ((*read-eval* nil)
                 (*print-readably* t))
             (decode-session-log
              (read-from-string (write-to-string encoded-log)))))
         (original-events (session-log-events log))
         (decoded-events (session-log-events roundtripped-log)))
    (is (equal :ailisp-harness-session-log (first encoded-log)))
    (is (every (lambda (form)
                 (and (typep form 'list)
                      (eq :session-event (first form))))
               encoded-events))
    (is (session-log-frozen-p roundtripped-log))
    (is (= (length original-events) (length decoded-events)))
    (is (equal (mapcar #'session-event-type original-events)
               (mapcar #'session-event-type decoded-events)))
    (is (equal (mapcar #'session-event-sequence decoded-events)
               (loop for index from 1 to (length decoded-events) collect index)))
    (is (equal (mapcar #'message-role (session-log-model-messages log))
               (mapcar #'message-role (session-log-model-messages roundtripped-log))))
    (is (equal (mapcar #'message-content (session-log-model-messages log))
               (mapcar #'message-content (session-log-model-messages roundtripped-log))))
    (let* ((original-steps (agent-trace-steps (session-log-project-trace log)))
           (decoded-steps (agent-trace-steps
                           (session-log-project-trace roundtripped-log))))
      (is (= (length original-steps) (length decoded-steps)))
      (is (equal (mapcar #'agent-step-kind original-steps)
                 (mapcar #'agent-step-kind decoded-steps)))
      (is (equal (mapcar #'agent-step-turn original-steps)
                 (mapcar #'agent-step-turn decoded-steps)))
      (is (equal (mapcar #'agent-step-status original-steps)
                 (mapcar #'agent-step-status decoded-steps)))
      (is (equal (mapcar #'tool-step-result
                         (remove-if-not (lambda (step) (typep step 'tool-step))
                                        original-steps))
                 (mapcar #'tool-step-result
                         (remove-if-not (lambda (step) (typep step 'tool-step))
                                        decoded-steps)))))
    (let ((decoded-transient
            (find-if (lambda (event)
                       (and (typep event 'assistant-attempt-end-event)
                            (eq :error (assistant-attempt-end-event-status event))))
                     decoded-events)))
      (is (typep (assistant-attempt-end-event-condition decoded-transient)
                 'session-replayed-condition))
      (is (search "PROVIDER-TRANSIENT-ERROR"
                  (session-replayed-condition-type-name
                   (assistant-attempt-end-event-condition decoded-transient)))))
    (is (= 0
           (length (session-log-events
                    (decode-session-log
                     (encode-session-log (make-session-log)))))))
    (signals invalid-session-data (decode-session-log '(:bad)))
    (signals invalid-session-data (decode-session-event '(:session-event)))
    (signals invalid-session-data
      (decode-session-event
       (list :session-event :sequence 1 :turn 1 :step 1 :type :closer
             :payload (list :turn-start))))))

(test session-event-codecs-register-through-protocol-and-versioning
  (let ((registry (current-event-catalog)))
    (dolist (type '(:message :turn-start :turn-end :step-start :step-end
                    :tool-schema-snapshot :assistant-attempt-start
                    :assistant-attempt-end :assistant-stream :tool-call
                    :permission :approval :tool-intent :tool-result :retry
                    :interruption :closer :tool-guard :sandbox
                    :compaction :artifact :instruction :extension))
      (let ((descriptor (find-event-descriptor registry type)))
        (is (typep descriptor 'event-descriptor))
        (is (= 1 (event-descriptor-version descriptor)))
        (is (eq :session-event
                (getf (event-descriptor-metadata descriptor) :category)))
        (is (eq :agent
                (getf (event-descriptor-metadata descriptor) :owner))))))
  (let* ((registry (ailh-event-catalog:make-event-catalog))
         (upcast-count 0))
    (is (eq registry
            (ailh-agent-codec:register-session-event-codecs registry)))
    (is (= 23 (event-catalog-descriptor-count registry)))
    (let* ((base (find-event-descriptor registry :turn-start))
           (encoder (event-descriptor-encoder base))
           (decoder (event-descriptor-decoder base)))
      (register-event-type registry
                           :type :turn-start
                           :version 2
                           :class-name 'turn-start-event
                           :encoder encoder
                           :decoder decoder
                           :upcasters
                           (list (cons 1
                                       (lambda (payload)
                                         (incf upcast-count)
                                         payload)))
                           :replace t)
      (let ((legacy
              (list :session-event
                    :sequence 1
                    :turn 1
                    :step nil
                    :type :turn-start
                    :payload (list :turn-start))))
        (let ((decoded (decode-session-event legacy :registry registry)))
          (is (= 1 upcast-count))
          (is (typep decoded 'turn-start-event))
          (is (= 1 (session-event-sequence decoded)))
          (is (= 1 (session-event-turn decoded)))))
      (let* ((event (make-turn-start-event :turn 2 :sequence 2))
             (encoded (encode-session-event event :registry registry))
             (decoded (decode-session-event encoded :registry registry)))
        (is (= 2 (getf (rest encoded) :version)))
        (is (typep decoded 'turn-start-event))
        (is (= 2 (session-event-sequence decoded)))
        (is (= 2 (session-event-turn decoded)))
        (is (= 1 upcast-count))))))

(test session-event-datum-and-json-compatibility
  (let* ((event (make-message-event :message (make-user-message "hello")
                                    :delivery :normal :turn 1 :sequence 1))
         (encoded (encode-session-event event)))
    (is (equal '(:session-event
                 :sequence 1
                 :turn 1
                 :step nil
                 :type :message
                 :payload
                 (:message
                  :message
                  (:message :role :user :content "hello"
                            :tool-calls nil :tool-call-id nil :tool-name nil)
                  :delivery :normal))
               encoded))
    (let ((json (lisp-value-to-json encoded)))
      (is (json-array-p json))
      (is (string= "session-event"
                   (first (json-array-items json))))
      (is (string= "sequence"
                   (second (json-array-items json))))))
  (signals invalid-session-data
    (decode-session-event
     (list :session-event :sequence 1 :turn 1 :step nil
           :type :closer :payload (list :turn-start)))))
